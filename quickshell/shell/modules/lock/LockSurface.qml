import QtQuick
import Quickshell.Wayland

WlSessionLockSurface {
    id: surface
    required property var lock

    color: "black"

    LockContent {
        anchors.fill: parent
        lock: surface.lock
    }
}
