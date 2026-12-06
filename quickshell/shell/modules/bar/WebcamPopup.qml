pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.controlcenter
import qs.services

ColumnLayout {
    id: root
    spacing: 6

    signal itemTriggered

    Text {
        color: Config.theme.color.text
        font.bold: true
        text: Webcam.inUse ? "Webcam in use: " + Webcam.users.join(", ") : "Webcam idle"
    }

    Text {
        color: Config.theme.color.textMuted
        text: Webcam.cameras.length ? "Source camera" : "No camera found"
    }

    Repeater {
        model: Webcam.cameras
        delegate: CCButton {
            required property var modelData
            Layout.fillWidth: true
            icon: "camera-web-symbolic"
            text: modelData.description || modelData.name
            state: Webcam.camera === modelData
            onClicked: Webcam.selectCamera(modelData.name)
        }
    }

    CCButton {
        Layout.fillWidth: true
        icon: "camera-web-symbolic"
        text: Webcam.virtualActive ? "Virtual camera: on" : "Virtual camera: off"
        state: Webcam.virtualActive
        onClicked: Webcam.toggleVirtual()
    }

    Text {
        color: Config.theme.color.textMuted
        text: "Select \"Flipped-Webcam\" in the app"
    }

    CCButton {
        Layout.fillWidth: true
        icon: "object-flip-horizontal-symbolic"
        text: "Mirror"
        state: Webcam.method === "horizontal-flip"
        onClicked: Webcam.toggleMethod("horizontal-flip")
    }
    CCButton {
        Layout.fillWidth: true
        icon: "object-flip-vertical-symbolic"
        text: "Flip vertically"
        state: Webcam.method === "vertical-flip"
        onClicked: Webcam.toggleMethod("vertical-flip")
    }
    CCButton {
        Layout.fillWidth: true
        icon: "object-rotate-right-symbolic"
        text: "Rotate 180°"
        state: Webcam.method === "rotate-180"
        onClicked: Webcam.toggleMethod("rotate-180")
    }
}
