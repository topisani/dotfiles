pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.controlcenter
import qs.services

ColumnLayout {
    id: root
    spacing: Config.popup.spacing

    signal itemTriggered

    PopupHeader {
        icon: "camera-web-symbolic"
        title: "Webcam"
        subtitle: Webcam.inUse ? "In use by " + Webcam.users.join(", ") : "Idle"
        accent: Webcam.inUse ? Config.theme.color.errorMuted : Config.theme.color.inactive
    }

    SectionHeader {
        Layout.topMargin: Config.popup.padding
        text: "Camera"
    }

    Text {
        visible: Webcam.cameras.length === 0
        color: Config.theme.color.textMuted
        font: Config.cc.fontSmall
        text: "No camera found"
    }

    Repeater {
        model: Webcam.cameras
        delegate: CCButton {
            required property var modelData
            Layout.fillWidth: true
            compact: true
            icon: "camera-web-symbolic"
            text: modelData.description || modelData.name
            state: Webcam.camera === modelData
            onClicked: Webcam.selectCamera(modelData.name)
        }
    }

    SectionHeader {
        Layout.topMargin: Config.popup.padding
        text: "Virtual camera"
    }

    CCButton {
        Layout.fillWidth: true
        compact: true
        icon: Webcam.virtualActive ? "media-playback-stop-symbolic" : "media-playback-start-symbolic"
        text: Webcam.virtualActive ? "Running" : "Start"
        state: Webcam.virtualActive
        onClicked: Webcam.toggleVirtual()
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Config.popup.spacing
        uniformCellSizes: true

        Repeater {
            model: [
                { method: "horizontal-flip", icon: "object-flip-horizontal-symbolic", text: "Mirror" },
                { method: "vertical-flip", icon: "object-flip-vertical-symbolic", text: "Flip" },
                { method: "rotate-180", icon: "object-rotate-right-symbolic", text: "Rotate" },
            ]
            delegate: CCButton {
                required property var modelData
                Layout.fillWidth: true
                compact: true
                icon: modelData.icon
                text: modelData.text
                state: Webcam.method === modelData.method
                onClicked: Webcam.toggleMethod(modelData.method)
            }
        }
    }

    Text {
        color: Config.theme.color.textMuted
        font: Config.cc.fontSmall
        text: "Select “Flipped-Webcam” as the camera in the app"
    }
}
