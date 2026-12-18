import QtQuick
import QtQuick.Controls
import qs.modules.common

TextField {
    id: root
    color: Config.theme.color.text
    placeholderTextColor: Config.theme.color.textMuted
    selectionColor: Config.theme.color.active
    font: Config.cc.font
    selectByMouse: true
    leftPadding: Config.cc.padding
    rightPadding: Config.cc.padding
    implicitHeight: Config.cc.compactIconSize + 2 * Config.cc.compactPadding

    background: Rectangle {
        radius: Config.theme.radius
        color: Config.theme.color.background2
        border.width: Config.theme.borderWidth
        border.color: root.activeFocus ? Config.theme.color.active : Config.theme.color.border

        Behavior on border.color {
            ColorAnimation {
                duration: Config.theme.animationDuration
            }
        }
    }
}
