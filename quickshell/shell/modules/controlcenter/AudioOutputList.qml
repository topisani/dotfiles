pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Pipewire
import qs.modules.common

// Output device picker
ColumnLayout {
    id: root
    spacing: 2

    SectionHeader {
        text: "Output device"
    }

    Repeater {
        model: Pipewire.nodes.values.filter(n => n.audio && !n.isStream && n.isSink && (n.audio.isAvailable ?? true)).sort((a, b) => (a.description ?? "").localeCompare(b.description ?? ""))

        ListRow {
            required property PwNode modelData
            // Preferred and actual default differ when the preferred device is unavailable
            // (e.g. HDMI audio with nothing plugged in).
            readonly property bool isSelected: modelData.id == (Pipewire.preferredDefaultAudioSink ?? Pipewire.defaultAudioSink)?.id
            readonly property bool isActive: modelData.id == Pipewire.defaultAudioSink?.id

            active: isSelected
            icon: "audio-speakers-symbolic"
            text: modelData.nickname || modelData.description || "Unknown"
            detail: isSelected && !isActive ? "Unavailable" : ""
            trailingIcons: isSelected ? ["checkmark-symbolic"] : []
            onClicked: Pipewire.preferredDefaultAudioSink = modelData
        }
    }
}
