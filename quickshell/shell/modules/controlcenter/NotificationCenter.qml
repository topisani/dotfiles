pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
// import Quickshell.Services.Notifications
import qs.services
import qs.modules.common
import qs.modules.common.utils as Qsu
import qs.modules.common.widgets

Item {
    id: root
    
    implicitHeight: list.implicitHeight
    implicitWidth: list.implicitWidth
    
    ListView {
        id: list
        anchors.fill: parent
        model: Notifications.notifications
        
        spacing: Config.cc.spacing
        clip: true

        add: Transition {
            NumberAnimation {
                property: "opacity"
                from: 0
                to: 1
                duration: 2 * Config.theme.animationDuration
            }
        }
        displaced: Transition {
            NumberAnimation {
                property: "y"
                duration: 2 * Config.theme.animationDuration
                easing.type: Easing.OutCubic
            }
        }

        delegate: NotificationCard {
            required property Notifications.Notification modelData
            notification: modelData
            dismissOnClick: true

            width: root.width
        }
    }
}
