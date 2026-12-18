import QtQuick
import qs.modules.common
import qs.services

// Network status; opens the network menu.
BarButton {
    icon: Network.icon
    baseColor: Network.connected ? "transparent" : Config.theme.color.errorMuted
}
