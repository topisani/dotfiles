import QtQuick
import Quickshell.Services.Pipewire
import qs.modules.common
import qs.modules.common.widgets

BarButton {
    id: root

    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink]
    }

    readonly property real volume: Pipewire.defaultAudioSink?.audio.volume || 0.0
    readonly property bool muted: Pipewire.defaultAudioSink?.audio.muted || false

    icon: Config.audioIcon(volume, muted)

    AsyncScrollHandler {
        value: root.volume
        onScrolled: position => {
            if (Pipewire.defaultAudioSink)
                Pipewire.defaultAudioSink.audio.volume = position;
        }
    }
}
