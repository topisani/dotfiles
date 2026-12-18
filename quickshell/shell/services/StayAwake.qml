pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Two independent toggles, persisted across restarts:
// - idle: no screen blank/lock (Wayland idle inhibitor for swayidle + logind idle lock)
// - sleep: no suspend (logind sleep lock)
Singleton {
    id: root

    readonly property bool idle: state.idle
    readonly property bool sleep: state.sleep

    function setIdle(on: bool) {
        state.idle = on;
    }
    function setSleep(on: bool) {
        state.sleep = on;
    }

    IpcHandler {
        target: "stayAwake"

        function setIdle(on: bool) {
            root.setIdle(on);
        }
        function setSleep(on: bool) {
            root.setSleep(on);
        }
        function toggleIdle() {
            root.setIdle(!root.idle);
        }
        function toggleSleep() {
            root.setSleep(!root.sleep);
        }
    }

    // The Wayland inhibitor needs a mapped surface: an invisible, click-through 1px layer.
    LazyLoader {
        active: root.idle

        PanelWindow {
            id: anchor
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.namespace: "quickshell-stay-awake"
            exclusionMode: ExclusionMode.Ignore
            implicitWidth: 1
            implicitHeight: 1
            color: "transparent"
            mask: Region {}

            IdleInhibitor {
                window: anchor
            }
        }
    }

    // Active logind inhibitors that block idle or sleep (including ours):
    // { what: ["idle", ...], who, why }. Refreshed by refresh(), e.g. while a menu shows them.
    property var inhibitors: []

    function refresh() {
        if (!lister.running)
            lister.running = true;
    }

    Process {
        id: lister
        command: ["busctl", "--system", "--json=short", "call", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "ListInhibitors"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    // a(ssssuu): what, who, why, mode, uid, pid
                    root.inhibitors = JSON.parse(text).data[0].filter(i => i[3] === "block").map(i => ({
                                what: i[0].split(":"),
                                who: i[1],
                                why: i[2]
                            })).filter(i => i.what.includes("idle") || i.what.includes("sleep"));
                } catch (e) {
                    console.warn("stay awake: cannot list inhibitors:", e);
                }
            }
        }
    }

    component Inhibit: Process {
        property string what
        command: ["systemd-inhibit", "--what=" + what, "--who=Quickshell", "--why=Requested from the control center", "--mode=block", "sleep", "infinity"]
    }

    Inhibit {
        what: "idle"
        running: root.idle
    }
    Inhibit {
        what: "sleep"
        running: root.sleep
    }

    FileView {
        path: Quickshell.statePath("stay-awake.json")
        blockLoading: true
        atomicWrites: true
        printErrors: false
        onAdapterUpdated: writeAdapter()

        adapter: JsonAdapter {
            id: state
            property bool idle: false
            property bool sleep: false
        }
    }
}
