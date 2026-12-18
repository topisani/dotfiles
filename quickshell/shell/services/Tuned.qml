pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// TuneD power profiles, over its D-Bus interface. Follows changes made by other tools.
Singleton {
    id: root

    // { name, description }
    property var profiles: []
    property string active: ""
    // TuneD's pick for this machine
    property string recommended: ""
    // Profile being switched to, "" when idle; switching takes a moment
    property string pending: ""
    readonly property bool available: profiles.length > 0

    // Those that make sense on a desktop or laptop; the rest are for servers and VMs
    readonly property list<string> _common: ["powersave", "balanced-battery", "balanced", "desktop", "throughput-performance", "latency-performance"]
    readonly property var common: profiles.filter(p => _common.includes(p.name) || p.name === active || p.name === recommended)

    function iconFor(name: string): string {
        const kind = /powersave|battery|efficiency/.test(name) ? "powersave" : /performance|latency|throughput/.test(name) ? "performance" : "balanced";
        return `battery-profile-${kind}-symbolic`;
    }

    function setProfile(name: string) {
        if (pending || name === active)
            return;
        pending = name;
        switcher.command = [..._call, "switch_profile", "s", name];
        switcher.running = true;
    }

    function refresh() {
        if (fetch.running)
            _refetch = true;
        else
            fetch.running = true;
    }

    IpcHandler {
        target: "tuned"

        function setProfile(name: string) {
            root.setProfile(name);
        }
        function get(): string {
            return root.active;
        }
    }

    readonly property list<string> _call: ["busctl", "--system", "--json=short", "call", "com.redhat.tuned", "/Tuned", "com.redhat.tuned.control"]
    property bool _refetch: false

    Process {
        id: fetch
        command: ["sh", "-c", 'for m in profiles2 active_profile recommend_profile; do "$@" $m || exit 1; done', "sh", ...root._call]
        stdout: StdioCollector {
            id: fetchOut
        }
        onExited: code => {
            if (code === 0) {
                const [profiles, active, recommended] = fetchOut.text.trim().split("\n").map(l => JSON.parse(l).data[0]);
                root.profiles = profiles.map(([name, description]) => ({ name, description }));
                root.active = active;
                root.recommended = recommended;
            } else {
                root.profiles = [];
            }
            if (root._refetch) {
                root._refetch = false;
                running = true;
            }
        }
    }

    Process {
        id: switcher
        stdout: StdioCollector {
            onStreamFinished: {
                // (bs): success, message
                const [ok, message] = text ? JSON.parse(text).data[0] : [true, ""];
                if (!ok)
                    console.warn("tuned:", message);
            }
        }
        stderr: SplitParser {
            onRead: line => console.warn("tuned:", line)
        }
        onExited: {
            root.pending = "";
            root.refresh();
        }
    }

    // Prints a line at startup, when tuned (re)starts and on profile_changed
    Process {
        id: monitor
        running: true
        command: ["gdbus", "monitor", "--system", "--dest", "com.redhat.tuned"]
        stdout: SplitParser {
            onRead: root.refresh()
        }
        onExited: restartMonitor.start()
    }
    Timer {
        id: restartMonitor
        interval: 5000
        onTriggered: monitor.running = true
    }
}
