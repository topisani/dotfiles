import QtQuick
import QtQuick.Layouts

// Full-row tile in the control center's grid, for sliders. Set `expanded` while its menu is
// open; fades like QuickAction while another tile's menu is open.
RowLayout {
    id: root
    property bool expanded: false
    // Columns taken in the grid
    readonly property int span: parent?.columns ?? 1

    readonly property bool dimmed: parent?.menuOpen ?? false
    readonly property var cell: parent?.cellOf?.(root) ?? null
    Layout.row: cell?.row ?? -1
    Layout.column: cell?.column ?? -1
    Layout.columnSpan: span
    Layout.fillWidth: true
    Layout.preferredWidth: 0
    opacity: dimmed && !expanded && !hover.hovered ? 0.5 : 1

    Behavior on opacity {
        NumberAnimation {
            duration: 150
        }
    }

    HoverHandler {
        id: hover
    }
}
