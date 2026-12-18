pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import "layout.js" as Geometry
import "model.js" as Model

// Drag-and-drop arrangement of the enabled outputs, snapping to each other's edges.
Rectangle {
    id: root

    required property var drafts
    property string selected: ""
    signal selectRequested(string name)
    signal moveRequested(string name, int x, int y)

    readonly property var placed: drafts.filter(d => d.enabled).map(d => Object.assign(Model.rect(d), { draft: d }))
    readonly property var box: Geometry.bounds(placed)
    readonly property real margin: 24
    // Frozen while dragging, so the view doesn't rescale under the pointer.
    property real viewScale: 0.1
    property bool dragging: false

    function fit() {
        viewScale = Math.min((width - 2 * margin) / box.w, (height - 2 * margin) / box.h);
    }

    onBoxChanged: if (!dragging) fit()
    onWidthChanged: fit()
    onHeightChanged: fit()

    color: Config.theme.color.background
    radius: Config.theme.radius
    border.width: Config.theme.borderWidth
    border.color: Config.theme.color.border
    clip: true

    // Centre the layout in the view.
    readonly property real originX: (width - box.w * viewScale) / 2 - box.x * viewScale
    readonly property real originY: (height - box.h * viewScale) / 2 - box.y * viewScale

    Repeater {
        model: root.placed

        Rectangle {
            id: tile
            required property var modelData
            readonly property var d: modelData.draft
            readonly property bool isSelected: d.name === root.selected
            // Logical position while dragging; follows the draft otherwise.
            property var pos: ({ x: modelData.x, y: modelData.y })

            x: root.originX + pos.x * root.viewScale
            y: root.originY + pos.y * root.viewScale
            width: modelData.w * root.viewScale
            height: modelData.h * root.viewScale
            z: drag.pressed ? 1 : 0
            radius: Config.theme.radius
            color: isSelected ? Config.theme.color.inactive : Config.theme.color.surface
            border.width: isSelected ? 2 : Config.theme.borderWidth
            border.color: isSelected ? Config.theme.color.active : Config.theme.color.textMuted

            Column {
                anchors.centerIn: parent
                width: parent.width - 8
                spacing: 2
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: tile.d.name
                    elide: Text.ElideRight
                    color: Config.theme.color.text
                    font: Config.cc.fontHeading
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: `${tile.d.mode.width}×${tile.d.mode.height}` + (tile.d.scale !== 1 ? ` @${tile.d.scale}x` : "")
                    elide: Text.ElideRight
                    color: Config.theme.color.textMuted
                    font: Config.cc.fontSmall
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: tile.d.mirror !== ""
                    text: "mirrors " + tile.d.mirror
                    color: Config.theme.color.active
                    font: Config.cc.fontSmall
                }
            }

            MouseArea {
                id: drag
                anchors.fill: parent
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property point start
                property var startPos

                onPressed: mouse => {
                    root.selectRequested(tile.d.name);
                    root.dragging = true;
                    start = mapToItem(root, mouse.x, mouse.y);
                    startPos = tile.pos;
                }
                onPositionChanged: mouse => {
                    const p = mapToItem(root, mouse.x, mouse.y);
                    const r = {
                        x: startPos.x + (p.x - start.x) / root.viewScale,
                        y: startPos.y + (p.y - start.y) / root.viewScale,
                        w: tile.modelData.w,
                        h: tile.modelData.h,
                    };
                    tile.pos = Geometry.snap(r, tile.others(), 16 / root.viewScale);
                }
                onReleased: {
                    const r = Geometry.resolve(Object.assign({}, tile.pos, { w: tile.modelData.w, h: tile.modelData.h }), tile.others());
                    root.dragging = false;
                    tile.pos = { x: r.x, y: r.y };
                    root.moveRequested(tile.d.name, r.x, r.y);
                }
            }

            function others() {
                return root.placed.filter(p => p.draft.name !== d.name);
            }
        }
    }

    Text {
        anchors.centerIn: parent
        visible: root.placed.length === 0
        text: "No enabled outputs"
        color: Config.theme.color.textMuted
        font: Config.cc.fontSmall
    }
}
