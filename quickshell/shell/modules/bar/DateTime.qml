import QtQuick
import Quickshell
import qs.modules.common

BarButton {
    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    text: Qt.formatDateTime(clock.date, Config.datetime.time.format || "hh:mm")
}
