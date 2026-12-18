pragma ComponentBehavior: Bound
import QtQuick.Effects
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire
import Quickshell.Widgets
import Quickshell.Wayland
import qs.modules.common
import qs.modules.common.widgets
import qs.services as Services

Scope {
    id: root

    // Bind the pipewire node so its volume will be tracked
    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink]
    }

    function show(what: string) {
        kind = what;
        shouldShowOsd = true;
        hideTimer.restart();
    }

    Connections {
        target: Pipewire.defaultAudioSink?.audio ?? null

        function onVolumeChanged() {
            root.show("volume");
        }

        function onMutedChanged() {
            root.show("volume");
        }
    }

    Connections {
        target: Services.Brightness

        function onChanged() {
            root.show("brightness");
        }
    }

    // "volume" or "brightness"
    property string kind: "volume"
    readonly property bool isVolume: kind === "volume"
    readonly property real volume: Pipewire.defaultAudioSink?.audio.volume || 0
    readonly property bool muted: Pipewire.defaultAudioSink?.audio.muted || false
    readonly property real brightness: Services.Brightness.primary?.value ?? 0

    readonly property real value: isVolume ? volume : brightness
    readonly property bool dimmed: isVolume && muted
    readonly property string iconSource: isVolume ? Config.audioIcon(volume, muted) : brightness < 0.5 ? "brightness-low-symbolic" : "brightness-high-symbolic"
    readonly property string label: isVolume ? Pipewire.defaultAudioSink?.nickname || Pipewire.defaultAudioSink?.description || "" : "Brightness"

    property bool shouldShowOsd: false
    property real panelOpacity: root.shouldShowOsd ? 1.0 : 0

    Behavior on panelOpacity {
        NumberAnimation {
            duration: Config.theme.animationDuration
        }
    }

    Timer {
        id: hideTimer
        interval: 1000
        onTriggered: root.shouldShowOsd = false
    }

    // The OSD window will be created and destroyed based on shouldShowOsd.
    // PanelWindow.visible could be set instead of using a loader, but using
    // a loader will reduce the memory overhead when the window isn't open.
    LazyLoader {
        active: root.shouldShowOsd || root.panelOpacity > 0

        PanelWindow {
            screen: Services.Niri.focusedScreen

            anchors.right: true
            anchors.bottom: true
            margins.bottom: 0
            exclusiveZone: 0
            WlrLayershell.layer: WlrLayer.Overlay

            implicitHeight: panel.height + 100
            implicitWidth: panel.width + 100

            color: "transparent"

            // An empty click mask prevents the window from blocking mouse events.
            mask: Region {}

            Rectangle {
                id: panel
                anchors.centerIn: parent
                radius: Config.theme.radiusLarge
                color: Config.osd.backgroundColor
                border.width: Config.theme.borderWidth
                border.color: Config.theme.color.border
                width: Config.osd.width
                implicitHeight: content.implicitHeight + 2 * Config.popup.padding
                opacity: root.panelOpacity

                layer.enabled: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowBlur: 1
                    blurMultiplier: 1
                    shadowColor: Config.theme.color.shadowSoft
                }

                RowLayout {
                    id: content
                    anchors.fill: parent
                    anchors.margins: Config.popup.padding
                    spacing: Config.popup.padding

                    Rectangle {
                        implicitWidth: 40
                        implicitHeight: 40
                        radius: Config.theme.radius
                        color: root.dimmed ? Config.theme.color.inactive : Config.theme.color.active

                        SystemIcon {
                            anchors.centerIn: parent
                            size: Config.cc.iconSize
                            source: root.iconSource
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        RowLayout {
                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: root.label
                                color: Config.osd.textColor
                                font: Config.osd.font
                            }
                            Text {
                                text: root.dimmed ? "Muted" : `${Math.round(root.value * 100)}%`
                                color: root.dimmed ? Config.theme.color.textMuted : Config.osd.textColor
                                font: Config.osd.font
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 6
                            radius: 3
                            color: Config.osd.progressTrackColor

                            Rectangle {
                                width: Math.min(root.value, 1.0) * parent.width
                                height: parent.height
                                radius: parent.radius
                                color: root.dimmed ? Config.theme.color.hover : Config.osd.progressBarColor

                                Behavior on width {
                                    NumberAnimation {
                                        duration: Config.theme.animationDuration
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
