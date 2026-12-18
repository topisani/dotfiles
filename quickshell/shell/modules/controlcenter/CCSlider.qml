import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets

ClippingRectangle {
    id: root
    property string icon: ""
    property string text: ""
    property string rightText: ""

    radius: Config.cc.radius
    // Height: a grid tile's, or Config.cc.rowHeight in menus
    property real size: Config.cc.tileHeight
    height: size
    implicitHeight: size
    implicitWidth: row.implicitWidth
    color: "transparent"
    property bool disabled: false
    // Live signal level from 0 to 1, drawn as a thin meter along the bottom; negative hides it
    property real level: -1

    property alias value: slider.value
    // Only on user input (drag, wheel), unlike valueChanged
    signal moved
    // margin: 15

    SliderBar {
        id: slider
        anchors.fill: parent
        trackColor: Config.theme.color.inactive
        highlightColor: root.disabled ? Config.theme.color.hover : Config.theme.color.active 
        radius: 0
        onMoved: root.moved()
    }

    Rectangle {
        visible: root.level >= 0
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        height: 3
        width: parent.width * Math.max(0, root.level)
        color: Config.theme.color.text
        opacity: root.disabled ? 0.2 : 0.5

        Behavior on width {
            NumberAnimation {
                duration: 60
            }
        }
    }

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.leftMargin: Config.cc.compactPadding + 4
        anchors.rightMargin: Config.cc.compactPadding + 4
        SystemIcon {
            source: root.icon
            size: Config.cc.compactIconSize
            visible: root.icon
        }
        Text {
            color: Config.theme.color.text
            font: Config.cc.fontSmall
            text: root.text
            Layout.fillWidth: true
        }
        Text {
            color: Config.theme.color.text
            font: Config.cc.fontSmall
            text: root.rightText
        }
    }
}
