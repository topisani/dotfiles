import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services

BarButton {
    id: root
    visible: ScreenCast.active
    implicitWidth: size
    icon: "media-record-symbolic"

    Rectangle {
        anchors.fill: parent
        anchors.margins: 4
        z: -1
        radius: 3
        color: Config.theme.color.errorMuted
        border.color: Config.theme.color.error
        border.width: 1
    }
}
