import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.modules.common

// One launcher result: icon, title, subtitle and a tag naming the kind of result.
Rectangle {
    id: root
    required property var modelData
    property bool selected: false
    readonly property bool isCalc: modelData.kind === "calc"

    // Pointer moved over the row, at this scene position.
    signal hovered(point pos)
    signal clicked(alt: bool)

    readonly property var tags: ({ window: "window", app: "app", action: "action", command: "system", calc: "copy" })

    implicitHeight: 48
    radius: Config.theme.radius
    color: selected ? Config.theme.color.inactive : "transparent"

    // Accent marker on the selected row.
    Rectangle {
        visible: root.selected
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: 3
        height: parent.height - 16
        radius: 1.5
        color: Config.theme.color.active
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Config.theme.padding + 2
        anchors.rightMargin: Config.theme.padding
        spacing: Config.theme.spacing + 2

        IconImage {
            implicitSize: 28
            source: {
                const icon = root.modelData.icon ?? "";
                return icon.startsWith("/") ? "file://" + icon : Quickshell.iconPath(icon, "application-x-executable");
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1

            Text {
                Layout.fillWidth: true
                text: root.modelData.title
                elide: Text.ElideRight
                color: root.isCalc ? Config.theme.color.active : Config.theme.color.text
                font.family: Config.theme.font.family
                font.pointSize: root.isCalc ? 13 : 11
                font.bold: root.isCalc
            }
            Text {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.modelData.subtitle ?? ""
                elide: Text.ElideRight
                color: Config.theme.color.textMuted
                font: Config.cc.fontSmall
            }
        }

        Text {
            text: root.tags[root.modelData.kind] ?? ""
            color: root.selected ? Config.theme.color.active : Config.theme.color.textMuted
            font: Config.cc.fontLabel
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPositionChanged: mouse => root.hovered(mapToItem(null, mouse.x, mouse.y))
        onClicked: mouse => root.clicked(mouse.modifiers & Qt.ShiftModifier)
    }
}
