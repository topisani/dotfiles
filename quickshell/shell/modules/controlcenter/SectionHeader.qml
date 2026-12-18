import QtQuick
import QtQuick.Layouts
import qs.modules.common

// Small uppercase label above a group of controls, with an optional action link on the right.
RowLayout {
    id: root
    property string text
    property string detail
    property string actionText
    signal action

    Layout.fillWidth: true
    spacing: Config.popup.spacing

    Text {
        text: root.text
        color: Config.theme.color.textMuted
        font: Config.cc.fontLabel
    }

    Text {
        visible: root.detail !== ""
        text: root.detail
        color: Config.theme.color.active
        font: Config.cc.fontLabel
    }

    Item {
        Layout.fillWidth: true
    }

    Text {
        visible: root.actionText !== ""
        text: root.actionText
        font: Config.cc.fontSmall
        color: actionArea.containsMouse ? Config.theme.color.active : Config.theme.color.textMuted

        Behavior on color {
            ColorAnimation {
                duration: Config.theme.animationDuration
            }
        }

        MouseArea {
            id: actionArea
            anchors.fill: parent
            anchors.margins: -4
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.action()
        }
    }
}
