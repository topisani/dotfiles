pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services

// Output mirroring: covers each mirror target with a live capture of its source.
Variants {
    model: Displays.mirrors

    Scope {
        id: mirror
        required property var modelData
        readonly property var source: Quickshell.screens.find(s => s.name === modelData.source) ?? null
        readonly property var target: Quickshell.screens.find(s => s.name === modelData.target) ?? null

        LazyLoader {
            active: mirror.source !== null && mirror.target !== null

            PanelWindow {
                screen: mirror.target
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.namespace: "quickshell-mirror"
                exclusionMode: ExclusionMode.Ignore
                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }
                color: "black"

                ScreencopyView {
                    anchors.centerIn: parent
                    captureSource: mirror.source
                    live: true
                    paintCursor: true
                    constraintSize: Qt.size(parent.width, parent.height)
                }
            }
        }
    }
}
