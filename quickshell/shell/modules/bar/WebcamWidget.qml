import QtQuick
import qs.modules.common
import qs.services

BarButton {
    visible: Webcam.cameras.length > 0
    icon: "camera-web-symbolic"
    baseColor: Webcam.inUse ? Config.theme.color.errorMuted : "transparent"
    border.color: Webcam.inUse ? Config.theme.color.error : Webcam.virtualActive ? Config.theme.color.active : "transparent"
}
