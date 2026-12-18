import QtQuick
import qs.services

BarButton {
    icon: Battery.iconSource
    text: `${Math.round(Battery.percentage * 100)}%`
}
