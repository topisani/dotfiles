import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services

BarButton {
    id: root
    visible: Webcam.cameras.length > 0
    implicitWidth: size
    icon: "camera-web-symbolic"

    Rectangle {
        anchors.fill: parent
        anchors.margins: 4
        z: -1
        radius: 3
        color: Webcam.inUse ? Config.theme.color.errorMuted : "transparent"
        border.color: Webcam.inUse ? Config.theme.color.error : Config.theme.color.active
        border.width: (Webcam.inUse || Webcam.virtualActive) ? 1 : 0
    }
}
