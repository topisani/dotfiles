import QtQuick
import qs.services

// Bluetooth status; opens the Bluetooth menu.
BarButton {
    visible: Bluetooth.available
    icon: Bluetooth.icon
}
