import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Pipewire
import qs.modules.common

// Output device picker for the control center's audio tile.
ColumnLayout {
    spacing: Config.cc.spacing

    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink]
    }

    PopupHeader {
        readonly property var audio: Pipewire.defaultAudioSink?.audio ?? null
        icon: Config.audioIcon(audio?.volume ?? 0, audio?.muted ?? false)
        title: "Sound"
        subtitle: Pipewire.defaultAudioSink?.nickname || Pipewire.defaultAudioSink?.description || "No output"
    }

    AudioOutputList {
        Layout.fillWidth: true
    }
}
