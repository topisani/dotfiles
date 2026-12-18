import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

// Base for all bar widgets: an optional icon and text with a shared hover style.
// Set baseColor/border.color to show a status indicator.
Rectangle {
    id: root
    property real size: Config.bar.size
    property string icon
    property string text
    property color baseColor: "transparent"
    readonly property alias hovered: hover.hovered

    signal clicked

    implicitWidth: Math.max(size, row.implicitWidth + 2 * Config.bar.padding)
    // Inset slightly so hover and indicator frames don't touch the bar edges
    implicitHeight: size - 2
    radius: Config.bar.radius
    color: hovered ? Config.theme.color.inactive : baseColor
    border.width: Config.theme.borderWidth
    border.color: "transparent"

    Behavior on color {
        ColorAnimation {
            duration: Config.theme.animationDuration
        }
    }

    // Reach back over the inset, so the bar's edges (and screen corners) stay clickable.
    readonly property real hitMargin: (Config.bar.size - implicitHeight) / 2

    HoverHandler {
        id: hover
        margin: root.hitMargin
    }

    TapHandler {
        margin: root.hitMargin
        onTapped: root.clicked()
    }

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: Config.bar.padding
        SystemIcon {
            visible: root.icon !== ""
            size: Config.bar.iconSize
            source: root.icon
        }
        Text {
            visible: root.text !== ""
            text: root.text
            font: Config.bar.font
            color: Config.theme.color.text
        }
    }
}
