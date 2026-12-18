pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.modules.common
import qs.services as Services

// Launcher / command center: windows, applications, system commands and a calculator in
// one ranked list. Opened through IPC (see the "launcher" target below).
Scope {
    id: root

    property bool open: false
    property var screen: null

    function show(mode: string, query: string) {
        engine.menu = null;
        engine.mode = mode;
        engine.query = query;
        if (open)
            return;
        engine.currentWindow = Services.Niri.focusedWindow?.id ?? null;
        screen = Services.Niri.focusedScreen;
        open = true;
    }

    function close() {
        open = false;
        engine.query = "";
    }

    function toggle(mode: string) {
        if (open && engine.mode === mode)
            close();
        else
            show(mode, "");
    }

    Search {
        id: engine
        active: root.open
    }

    IpcHandler {
        target: "launcher"

        function toggle() {
            root.toggle("all");
        }
        // mode: "all" or "windows"
        function toggleMode(mode: string) {
            root.toggle(mode);
        }
        function search(query: string) {
            root.show("all", query);
        }
    }

    LazyLoader {
        active: root.open

        PanelWindow {
            id: window
            screen: root.screen
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-launcher"
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            readonly property var current: engine.results[list.currentIndex] ?? null

            function activate(item, alt: bool) {
                if (item && !engine.activate(item, alt))
                    root.close();
            }

            function move(delta: int) {
                if (list.count)
                    list.currentIndex = (list.currentIndex + delta + list.count) % list.count;
            }

            // Dimmed backdrop; click outside to close.
            Rectangle {
                anchors.fill: parent
                color: Config.theme.color.scrim
                opacity: 0
                Component.onCompleted: opacity = 1
                Behavior on opacity {
                    NumberAnimation {
                        duration: Config.theme.animationDuration
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.close()
                }
            }

            Rectangle {
                id: box
                readonly property int maxRows: 9
                readonly property real rowHeight: 48
                // Height with a full list. The top edge stays put (centred for a full list) so
                // the input never moves; the height animates as results come and go.
                readonly property real fullHeight: header.implicitHeight + 2 * Config.popup.padding + 1 + maxRows * rowHeight + 2 * Config.popup.spacing + hintBar.implicitHeight

                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.round((parent.height - fullHeight) / 2)
                width: 640
                height: content.implicitHeight
                clip: true
                Behavior on height {
                    NumberAnimation {
                        duration: 120
                        easing.type: Easing.OutCubic
                    }
                }
                color: Config.theme.color.surface
                radius: Config.theme.radiusLarge
                border.width: Config.theme.borderWidth
                border.color: Config.theme.color.border
                layer.enabled: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: Config.theme.color.shadow
                    shadowBlur: 1
                }

                // Swallow clicks inside the box.
                MouseArea {
                    anchors.fill: parent
                }

                ColumnLayout {
                    id: content
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: 0

                    RowLayout {
                        id: header
                        Layout.margins: Config.popup.padding
                        spacing: Config.theme.spacing

                        Text {
                            visible: text !== ""
                            text: engine.menu?.entry.name ?? (engine.mode === "windows" ? "windows" : "")
                            color: Config.theme.color.active
                            font: Config.cc.fontLabel
                        }

                        TextInput {
                            id: input
                            Layout.fillWidth: true
                            focus: true
                            clip: true
                            text: engine.query
                            onTextChanged: engine.query = text
                            color: Config.theme.color.text
                            selectionColor: Config.theme.color.active
                            selectByMouse: true
                            font.family: Config.theme.font.family
                            font.pointSize: 14

                            Text {
                                visible: !input.text
                                text: engine.menu ? "Filter actions…" : engine.mode === "windows" ? "Switch to window…" : "Search apps, windows, commands, or calculate…"
                                color: Config.theme.color.textMuted
                                font: input.font
                            }

                            Keys.onPressed: event => {
                                const ctrl = event.modifiers & Qt.ControlModifier;
                                if (event.key === Qt.Key_Escape)
                                    engine.menu ? engine.closeMenu() : root.close();
                                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                    window.activate(window.current, event.modifiers & Qt.ShiftModifier);
                                else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab || (ctrl && (event.key === Qt.Key_N || event.key === Qt.Key_J)))
                                    window.move(1);
                                else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (ctrl && (event.key === Qt.Key_P || event.key === Qt.Key_K)))
                                    window.move(-1);
                                else if (event.key === Qt.Key_PageDown)
                                    window.move(Math.min(8, list.count - 1 - list.currentIndex));
                                else if (event.key === Qt.Key_PageUp)
                                    window.move(-Math.min(8, list.currentIndex));
                                else if (event.key === Qt.Key_Backspace && !input.text && engine.menu)
                                    engine.closeMenu();
                                else if (event.key === Qt.Key_Backspace && !input.text && engine.mode !== "all")
                                    engine.mode = "all";
                                else
                                    return;
                                event.accepted = true;
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        visible: list.count > 0 || engine.trimmed !== ""
                        color: Config.theme.color.border
                    }

                    ListView {
                        id: list
                        Layout.fillWidth: true
                        Layout.margins: list.count ? Config.popup.spacing : 0
                        // Layouts size a 0-height item by its old height; hide it instead.
                        visible: count > 0
                        implicitHeight: Math.min(contentHeight, box.maxRows * box.rowHeight)
                        clip: true
                        model: engine.results
                        boundsBehavior: Flickable.StopAtBounds
                        highlightMoveDuration: 0
                        property var lastHover: null
                        // New results: select the best one.
                        onModelChanged: currentIndex = 0

                        delegate: ResultRow {
                            required property int index
                            width: list.width
                            selected: ListView.isCurrentItem
                            onHovered: pos => {
                                // Rows moving under a resting pointer also report hover; only
                                // follow real pointer motion.
                                if (list.lastHover && !pos.fuzzyEquals(list.lastHover))
                                    list.currentIndex = index;
                                list.lastHover = pos;
                            }
                            onClicked: alt => window.activate(engine.results[index], alt)
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.margins: Config.popup.padding
                        visible: list.count === 0 && engine.trimmed !== ""
                        horizontalAlignment: Text.AlignHCenter
                        text: "No results"
                        color: Config.theme.color.textMuted
                        font: Config.cc.fontSmall
                    }

                    // Key hints for the selected row.
                    Rectangle {
                        id: hintBar
                        Layout.fillWidth: true
                        implicitHeight: hints.implicitHeight + 2 * Config.popup.spacing
                        visible: window.current !== null
                        color: Config.theme.color.background2
                        bottomLeftRadius: box.radius
                        bottomRightRadius: box.radius

                        Text {
                            id: hints
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right
                            anchors.rightMargin: Config.popup.padding
                            color: Config.theme.color.textMuted
                            font: Config.cc.fontSmall
                            text: {
                                const item = window.current;
                                const hint = item?.kind === "window" ? "↵ focus" + (item.entry ? "   ⇧↵ new window" : "")
                                    : item?.kind === "app" ? "↵ launch" + (!engine.menu && item.entry.actions.length ? "   ⇧↵ actions" : "")
                                    : item?.kind === "calc" ? "↵ copy   ⇧↵ open in Qalculate"
                                    : "↵ run";
                                return hint + (engine.menu ? "   esc back" : "   esc close");
                            }
                        }
                    }
                }
            }
        }
    }
}
