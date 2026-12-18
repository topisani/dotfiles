import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.utils
import qs.modules.common.widgets

WrapperMouseArea {
    id: root
    property string icon: ""
    property string text: ""
    // Muted text at the right end of the button
    property string detail: ""
    property bool state: false
    // Smaller icon and padding, for popups and dialogs
    property bool compact: false
    // No background until hovered or checked; for list rows
    property bool flat: false
    property var font: Config.cc.font
    property real radius: Config.cc.radius
    property real iconSize: compact ? Config.cc.compactIconSize : Config.cc.iconSize
    property real padding: compact ? Config.cc.compactPadding : Config.cc.padding
    acceptedButtons: Qt.LeftButton
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor

    readonly property color baseColor: flat ? ColorUtils.transparentize(Config.theme.color.inactive, 1) : Config.theme.color.inactive

    WrapperRectangle {
        radius: root.radius
        margin: root.padding
        color: root.state
            ? ColorUtils.mix(Config.theme.color.active, Config.theme.color.inactive, 0.25 * root.containsMouse)
            : root.containsMouse ? Config.theme.color.hover : root.baseColor
        opacity: root.enabled ? 1 : 0.5

        Behavior on color {
            ColorAnimation {
                duration: Config.theme.animationDuration
            }
        }

        // Content is left aligned when the button is stretched; a lone icon or text is centered.
        RowLayout {
            spacing: root.padding
            SystemIcon {
                id: icon
                Layout.alignment: Qt.AlignCenter
                visible: isValid
                source: root.icon
                size: root.iconSize
            }
            Text {
                Layout.fillWidth: true
                visible: root.text != ""
                horizontalAlignment: icon.visible || root.detail ? Text.AlignLeft : Text.AlignHCenter
                elide: Text.ElideRight
                color: Config.theme.color.text
                font: root.font
                text: root.text
            }
            Text {
                visible: root.detail != ""
                color: Config.theme.color.textMuted
                font: Config.cc.fontSmall
                text: root.detail
            }
        }
    }
}
