import QtQuick
import qs.modules.common

// On/off switch.
Rectangle {
    id: root
    property bool checked: false
    signal toggled

    implicitWidth: 36
    implicitHeight: 20
    radius: height / 2
    color: checked ? Config.theme.color.active : Config.theme.color.inactive
    border.width: Config.theme.borderWidth
    border.color: checked ? Config.theme.color.active : Config.theme.color.border

    Behavior on color {
        ColorAnimation {
            duration: Config.theme.animationDuration
        }
    }

    Rectangle {
        x: root.checked ? root.width - width - 3 : 3
        anchors.verticalCenter: parent.verticalCenter
        width: root.height - 6
        height: width
        radius: width / 2
        color: Config.theme.color.text

        Behavior on x {
            NumberAnimation {
                duration: Config.theme.animationDuration
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled()
    }
}
