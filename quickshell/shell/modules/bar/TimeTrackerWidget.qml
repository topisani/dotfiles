import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services

BarButton {
    id: root
    readonly property bool active: TimeTracker.running !== null

    visible: TimeTracker.reachable
    icon: active ? "chronometer-start-symbolic" : "chronometer-symbolic"
    text: active ? TimeTracker.formatHours(TimeTracker.runningHours) : ""
    border.color: active ? Config.theme.color.active : "transparent"

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: TimeTracker.openBrowser()
    }

    PopupToolTip {
        text: (TimeTracker.running ? TimeTracker.label(TimeTracker.running) + "\n" : "") + "Today: " + TimeTracker.formatHours(TimeTracker.todayHours)
    }
}
