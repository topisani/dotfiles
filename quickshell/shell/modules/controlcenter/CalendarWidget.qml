pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.common

ColumnLayout {
    id: root
    spacing: Config.popup.spacing

    SystemClock {
        id: clock
        precision: SystemClock.Seconds
    }

    // Month shown in the grid, as an offset from the current month
    property int monthOffset: 0
    readonly property date shown: new Date(clock.date.getFullYear(), clock.date.getMonth() + monthOffset, 1)

    RowLayout {
        Layout.fillWidth: true
        spacing: Config.cc.padding

        Text {
            text: Qt.formatDateTime(clock.date, "hh:mm:ss")
            color: Config.theme.color.text
            font.family: Config.theme.font.family
            font.pointSize: 22
            font.features: { "tnum": 1 }
            font.bold: true
        }
        ColumnLayout {
            Layout.alignment: Qt.AlignBottom
            Layout.bottomMargin: 3
            spacing: 0
            Text {
                text: Qt.formatDateTime(clock.date, "dddd")
                color: Config.theme.color.active
                font: Config.cc.fontHeading
            }
            Text {
                text: Qt.formatDateTime(clock.date, "d MMMM yyyy")
                color: Config.theme.color.textMuted
                font: Config.cc.fontSmall
            }
        }
    }

    // Month navigation
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Config.popup.padding

        Text {
            Layout.fillWidth: true
            text: Qt.formatDate(root.shown, "MMMM yyyy")
            color: Config.theme.color.text
            font: Config.cc.fontHeading
        }
        NavButton {
            text: "‹"
            onClicked: root.monthOffset--
        }
        NavButton {
            text: "•"
            visible: root.monthOffset !== 0
            onClicked: root.monthOffset = 0
        }
        NavButton {
            text: "›"
            onClicked: root.monthOffset++
        }
    }

    GridLayout {
        Layout.fillWidth: true
        columns: 2
        columnSpacing: Config.popup.spacing
        rowSpacing: 0

        DayOfWeekRow {
            locale: grid.locale
            Layout.column: 1
            Layout.fillWidth: true

            delegate: Text {
                required property string shortName
                text: shortName
                font: Config.cc.fontLabel
                color: Config.theme.color.textMuted
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }

        WeekNumberColumn {
            month: grid.month
            year: grid.year
            locale: grid.locale
            Layout.fillHeight: true

            delegate: Text {
                required property int weekNumber
                text: weekNumber
                font: Config.cc.fontSmall
                color: Config.theme.color.textMuted
                opacity: 0.6
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }

        MonthGrid {
            id: grid
            month: root.shown.getMonth()
            year: root.shown.getFullYear()
            Layout.fillWidth: true
            spacing: 2

            delegate: Rectangle {
                id: day
                required property var model
                readonly property bool today: model.today
                readonly property bool inMonth: model.month === grid.month

                implicitWidth: 34
                implicitHeight: 30
                radius: Config.theme.radius
                color: today ? Config.theme.color.active : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: day.model.day
                    font: day.today ? Config.cc.fontHeading : Config.cc.font
                    color: day.inMonth ? Config.theme.color.text : Config.theme.color.textMuted
                    opacity: day.inMonth ? 1 : 0.5
                }
            }
        }
    }

    component NavButton: Rectangle {
        id: nav
        property string text
        signal clicked
        implicitWidth: 28
        implicitHeight: 24
        radius: Config.theme.radius
        color: navArea.containsMouse ? Config.theme.color.hover : Config.theme.color.inactive

        Text {
            anchors.centerIn: parent
            text: nav.text
            color: Config.theme.color.text
            font: Config.cc.fontHeading
        }
        MouseArea {
            id: navArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: nav.clicked()
        }
    }
}
