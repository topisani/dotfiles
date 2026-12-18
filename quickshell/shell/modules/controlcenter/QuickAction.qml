import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.utils
import qs.modules.common.widgets

// Compact tile in the control center's grid: icon, label and an optional status line.
// Set `checked` for toggles, `hasMenu` for tiles that open a menu below the grid.
Rectangle {
    id: root
    property string icon
    property string text
    property string detail
    property bool checked: false
    property bool hasMenu: false
    property bool expanded: false
    signal clicked
    signal middleClicked
    signal doubleClicked
    signal scrolled(real delta)

    Layout.fillWidth: true
    implicitWidth: 64
    implicitHeight: Config.cc.tileHeight
    radius: Config.theme.radius
    color: ColorUtils.mix(Config.theme.color.inactive, Config.theme.color.active, checked ? (1 - 0.25 * area.containsMouse) : 0.25 * area.containsMouse)
    border.width: Config.theme.borderWidth
    border.color: expanded ? Config.theme.color.active : "transparent"
    // Other tiles fade while one's menu is open; hover brings them back
    property bool dimmed: parent?.menuOpen ?? false
    // Cell in the control center's grid, which leaves a row free for the open menu
    readonly property var cell: parent?.cellOf?.(root) ?? null
    Layout.row: cell?.row ?? -1
    Layout.column: cell?.column ?? -1
    opacity: dimmed && !expanded && !area.containsMouse ? 0.5 : 1

    Behavior on opacity {
        NumberAnimation {
            duration: Config.theme.animationDuration
        }
    }

    Behavior on color {
        ColorAnimation {
            duration: Config.theme.animationDuration
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        onClicked: mouse => mouse.button === Qt.MiddleButton ? root.middleClicked() : root.clicked()
        onDoubleClicked: mouse => {
            if (mouse.button === Qt.LeftButton)
                root.doubleClicked();
        }
        onWheel: wheel => root.scrolled(wheel.angleDelta.y)
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Config.cc.compactPadding + 2
        anchors.rightMargin: Config.cc.compactPadding
        spacing: Config.cc.compactPadding

        SystemIcon {
            size: Config.cc.compactIconSize
            source: root.icon
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.text
                color: Config.theme.color.text
                font: Config.cc.fontSmall
            }
            Text {
                Layout.fillWidth: true
                visible: root.detail !== ""
                elide: Text.ElideRight
                text: root.detail
                color: root.checked ? Config.theme.color.text : Config.theme.color.textMuted
                opacity: root.checked ? 0.75 : 1
                font.family: Config.cc.fontSmall.family
                font.pointSize: Config.cc.fontSmall.pointSize - 1
            }
        }

        SystemIcon {
            visible: root.hasMenu
            size: 12
            opacity: 0.6
            source: root.expanded ? "arrow-up" : "arrow-down"
        }
    }
}
