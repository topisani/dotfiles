pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.SystemTray
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.controlcenter

// Chooses which tray items are shown in the bar, and in which order.
// Rows can be dragged, moved with the arrow buttons or Ctrl+Up/Down, and toggled by clicking or Space.
ColumnLayout {
    id: root
    spacing: Config.popup.spacing
    focus: true

    signal itemTriggered

    // Rows in bar order. Items without a saved position sit right after "Other items",
    // which stands for every item that isn't listed yet (see SystemTrayWidget).
    readonly property var entries: {
        const order = Config.state.systrayBarOrder;
        const othersIdx = order.indexOf("");
        const rank = id => {
            const i = order.indexOf(id);
            return i >= 0 ? i : othersIdx >= 0 ? othersIdx + 0.5 : order.length;
        };
        const list = SystemTray.items.values.filter(it => it.status !== Status.Passive).map((it, i) => ({
            id: it.id,
            title: it.tooltipTitle || it.title || it.id,
            icon: it.icon,
            others: false,
            i
        }));
        list.push({ id: "", title: "Other items", icon: "", others: true, i: -1 });
        return list.sort((a, b) => rank(a.id) - rank(b.id) || a.i - b.i);
    }

    property int currentIndex: -1

    // Drag state. Rows stay in model order while dragging; the dragged row follows the
    // pointer and the rows it passes shift by one slot to open a gap at the drop position.
    property int dragIndex: -1
    property real dragOffset: 0
    property bool animateShift: true
    readonly property real rowHeight: Config.cc.compactIconSize + 2 * Config.cc.compactPadding
    readonly property real rowPitch: rowHeight + rows.spacing
    readonly property int dropIndex: dragIndex < 0 ? -1 : Math.max(0, Math.min(entries.length - 1, dragIndex + Math.round(dragOffset / rowPitch)))

    function shiftFor(i: int): real {
        if (dragIndex < 0 || i === dragIndex) return 0;
        if (dragIndex < dropIndex && i > dragIndex && i <= dropIndex) return -rowPitch;
        if (dragIndex > dropIndex && i < dragIndex && i >= dropIndex) return rowPitch;
        return 0;
    }

    function move(from: int, to: int) {
        if (from === to || from < 0 || to < 0 || from >= entries.length || to >= entries.length) return;
        const ids = entries.map(e => e.id);
        ids.splice(to, 0, ids.splice(from, 1)[0]);
        Config.state.setSystrayBarOrder(ids);
        if (currentIndex === from) currentIndex = to;
    }

    function beginDrag(i: int) {
        currentIndex = i;
        dragOffset = 0;
        dragIndex = i;
    }

    function endDrag() {
        if (dragIndex < 0) return;
        const from = dragIndex, to = dropIndex;
        // Drop without animating: the rows snap back as the model is reordered underneath them.
        animateShift = false;
        dragIndex = -1;
        dragOffset = 0;
        move(from, to);
        Qt.callLater(() => root.animateShift = true);
    }

    function toggle(i: int) {
        if (i >= 0 && i < entries.length) Config.state.toggleSystrayItemInBar(entries[i].id);
    }

    onActiveFocusChanged: if (activeFocus && currentIndex < 0) currentIndex = 0
    Keys.onUpPressed: event => {
        if (event.modifiers & Qt.ControlModifier) move(currentIndex, currentIndex - 1);
        else currentIndex = Math.max(0, currentIndex - 1);
    }
    Keys.onDownPressed: event => {
        if (event.modifiers & Qt.ControlModifier) move(currentIndex, currentIndex + 1);
        else currentIndex = Math.min(entries.length - 1, currentIndex + 1);
    }
    Keys.onSpacePressed: toggle(currentIndex)
    Keys.onReturnPressed: toggle(currentIndex)
    Keys.onEnterPressed: toggle(currentIndex)

    PopupHeader {
        icon: "view-list-details-symbolic"
        title: "Tray items"
        subtitle: "Drag to reorder · click to show or hide"
    }

    Column {
        id: rows
        Layout.fillWidth: true
        Layout.topMargin: Config.popup.spacing
        spacing: 2

        // Indexed by count rather than bound to the array, so delegates survive reorders
        // and tray icon updates instead of being recreated (which would cancel a drag).
        Repeater {
            model: root.entries.length

            delegate: Rectangle {
                id: row
                required property int index
                readonly property var modelData: root.entries[index] ?? ({ id: "", title: "", icon: "" })
                readonly property bool dragging: root.dragIndex === index
                readonly property bool shown: !Config.state.isSystrayItemHiddenInBar(modelData.id)
                readonly property bool highlighted: dragging || (root.dragIndex < 0 && (area.containsMouse || root.currentIndex === index))

                width: rows.width
                height: root.rowHeight
                z: dragging ? 1 : 0
                radius: Config.theme.radius
                color: dragging ? Config.theme.color.surfaceRaised : highlighted ? Config.theme.color.hover : "transparent"
                border.width: dragging ? Config.theme.borderWidth : 0
                border.color: Config.theme.color.active

                transform: Translate {
                    y: row.dragging ? root.dragOffset : root.shiftFor(row.index)
                    Behavior on y {
                        enabled: root.animateShift && !row.dragging
                        NumberAnimation {
                            duration: Config.theme.animationDuration
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                // A MouseArea rather than pointer handlers: it holds the grab from press to
                // release, so the hosting popup window can't take the drag over.
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: row.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    property real pressY
                    property bool dragged

                    // In root coordinates, which don't move with the dragged row.
                    function rootY(mouse): real {
                        return mapToItem(root, mouse.x, mouse.y).y;
                    }

                    onPressed: mouse => {
                        pressY = rootY(mouse);
                        dragged = false;
                    }
                    onPositionChanged: mouse => {
                        if (!pressed)
                            return;
                        const dy = rootY(mouse) - pressY;
                        if (!dragged && Math.abs(dy) >= 6) {
                            dragged = true;
                            root.beginDrag(row.index);
                        }
                        if (dragged)
                            root.dragOffset = dy;
                    }
                    onReleased: if (dragged) root.endDrag()
                    onCanceled: root.endDrag()
                    onClicked: if (!dragged) {
                        root.currentIndex = row.index;
                        root.toggle(row.index);
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Config.cc.compactPadding
                    anchors.rightMargin: Config.popup.spacing
                    spacing: Config.cc.compactPadding

                    SystemIcon {
                        size: 16
                        source: "drag-handle-symbolic"
                        opacity: row.highlighted ? 0.8 : 0.3
                    }

                    SystemIcon {
                        size: Config.cc.compactIconSize
                        source: row.modelData.others ? "view-more-horizontal-symbolic" : row.modelData.icon
                        opacity: row.shown ? 1 : 0.4
                    }

                    Text {
                        Layout.fillWidth: true
                        text: row.modelData.title
                        elide: Text.ElideRight
                        font.family: Config.cc.font.family
                        font.pointSize: Config.cc.font.pointSize
                        font.italic: row.modelData.others
                        color: row.shown ? Config.theme.color.text : Config.theme.color.textMuted
                    }

                    IconButton {
                        visible: row.highlighted && root.dragIndex < 0
                        enabled: row.index > 0
                        icon: "go-up-symbolic"
                        onClicked: root.move(row.index, row.index - 1)
                    }
                    IconButton {
                        visible: row.highlighted && root.dragIndex < 0
                        enabled: row.index < root.entries.length - 1
                        icon: "go-down-symbolic"
                        onClicked: root.move(row.index, row.index + 1)
                    }
                    IconButton {
                        icon: row.shown ? "view-visible-symbolic" : "view-hidden-symbolic"
                        opacity: row.shown ? 1 : 0.5
                        onClicked: {
                            root.currentIndex = row.index;
                            root.toggle(row.index);
                        }
                    }
                }
            }
        }
    }

    component IconButton: Rectangle {
        id: btn
        property string icon
        signal clicked

        implicitWidth: 24
        implicitHeight: 24
        radius: Config.theme.radius
        color: area.containsMouse && enabled ? Config.theme.color.inactive : "transparent"

        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            enabled: btn.enabled
            onClicked: btn.clicked()
        }
        SystemIcon {
            anchors.centerIn: parent
            size: 16
            source: btn.icon
            opacity: btn.enabled ? 1 : 0.3
        }
    }
}
