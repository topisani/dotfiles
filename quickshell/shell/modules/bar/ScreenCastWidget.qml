import QtQuick
import qs.modules.common
import qs.services

BarButton {
    visible: ScreenCast.active
    icon: "media-record-symbolic"
    // Red while something is actually being streamed
    baseColor: ScreenCast.streaming ? Config.theme.color.errorMuted : "transparent"
    border.color: ScreenCast.streaming ? Config.theme.color.error : Config.theme.color.active
}
