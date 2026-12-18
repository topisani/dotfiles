pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: root
    spacing: Config.cc.spacing

    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink]
    }

    // Monitors exist only while the mixer is shown (control center or bar popup). Quickshell
    // can't meter nodes with AUX channel positions (pro-audio profiles), so for those the
    // meter follows the playback streams instead.
    readonly property bool sinkMeterable: !(Pipewire.defaultAudioSink?.audio.channels ?? []).some(c => c >= PwAudioChannel.AuxRangeStart)
    readonly property real peak: {
        let max = 0;
        for (let i = 0; i < meters.count; i++)
            max = Math.max(max, meters.objectAt(i)?.peak ?? 0);
        return max;
    }

    Instantiator {
        id: meters
        model: root.sinkMeterable ? [Pipewire.defaultAudioSink] : Pipewire.nodes.values.filter(n => n.isStream && !n.isSink && n.audio)
        delegate: PwNodePeakMonitor {
            required property PwNode modelData
            node: modelData
            enabled: root.shown
        }
    }

    // Peak amplitude on a -60..0 dB scale
    function meterLevel(amplitude: real): real {
        return amplitude > 0 ? Math.max(0, 1 + Math.log10(amplitude) / 3) : 0;
    }

    // Meters run only while the mixer is on screen. The control center sets this itself, as
    // its window stays mapped while closed.
    property bool shown: visible && (QsWindow.window?.visible ?? false)
    readonly property real volume: Pipewire.defaultAudioSink?.audio.volume || 0.0
    readonly property bool muted: Pipewire.defaultAudioSink?.audio.muted || false
    property alias expanded: devices.visible
    property bool alwaysShowOutputSelector: false
    // The control center shows the output list in its tile menu: the chevron requests it
    property bool externalMenu: false
    property bool menuOpen: false
    signal menuRequested

    function sinkName(node): string {
        return node?.nickname || node?.description || "No output";
    }

    RowLayout {
        spacing: Config.cc.spacing
        CCButton {
            compact: true
            Layout.preferredWidth: Config.cc.tileHeight
            Layout.preferredHeight: Config.cc.tileHeight
            icon: Config.audioIcon(root.volume, root.muted)
            state: !root.muted
            onClicked: {
                if (Pipewire.defaultAudioSink)
                    Pipewire.defaultAudioSink.audio.muted = !root.muted;
            }
        }

        CCSlider {
            Layout.fillWidth: true
            disabled: root.muted
            level: root.meterLevel(root.peak)

            text: root.sinkName(Pipewire.defaultAudioSink)
            rightText: root.muted ? "Muted" : `${Math.round(root.volume * 100)}%`

            value: root.volume
            onValueChanged: {
                if (Pipewire.defaultAudioSink)
                    Pipewire.defaultAudioSink.audio.volume = value;
            }
        }

        CCButton {
            compact: true
            Layout.preferredWidth: Config.cc.tileHeight
            Layout.preferredHeight: Config.cc.tileHeight
            visible: !root.alwaysShowOutputSelector
            readonly property bool open: root.externalMenu ? root.menuOpen : devices.visible
            icon: open ? "arrow-up" : "arrow-down"
            state: open
            onClicked: root.externalMenu ? root.menuRequested() : devices.visible = !devices.visible
        }
    }

    AudioOutputList {
        id: devices
        visible: root.alwaysShowOutputSelector
        Layout.fillWidth: true
    }
}
