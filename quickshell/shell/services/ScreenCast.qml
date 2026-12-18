pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // Active casts as reported by `niri msg casts`
    property var casts: []
    readonly property bool active: casts.length > 0
    readonly property bool streaming: casts.some(c => c.is_active)
    readonly property var dynamicCast: casts.find(c => c.is_dynamic_target) ?? null

    // Emitted when a new dynamic cast session appears. Sessions that already
    // exist when the shell starts are not announced.
    signal dynamicCastStarted

    property var _lastSession: null
    property bool _seeded: false
    onDynamicCastChanged: {
        const id = dynamicCast?.session_id ?? null;
        if (_seeded && id !== null && id !== _lastSession) dynamicCastStarted();
        _lastSession = id;
    }

    function msg(...args) {
        Quickshell.execDetached(["niri", "msg", "action", ...args]);
    }
    function targetWindow(id) { msg("set-dynamic-cast-window", "--id", String(id)); }
    function targetMonitor(output) { output ? msg("set-dynamic-cast-monitor", output) : msg("set-dynamic-cast-monitor"); }
    function targetNothing() { msg("clear-dynamic-cast-target"); }
    function stop(sessionId) { msg("stop-cast", "--session-id", String(sessionId)); }

    function pickTarget() { if (!picker.running) picker.running = true; }

    function refresh() { query.running = true; }

    Process {
        id: picker
        command: ["niri", "msg", "--json", "pick-window"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const w = JSON.parse(text);
                    if (w && w.id !== undefined) root.targetWindow(w.id);
                } catch (e) {}
            }
        }
    }

    Process {
        id: query
        command: ["niri", "msg", "--json", "casts"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    // Skip the shell's own captures (output mirroring)
                    root.casts = JSON.parse(text).filter(c => c.pid !== Quickshell.processId);
                } catch (e) {
                    root.casts = [];
                }
                root._seeded = true;
            }
        }
    }

    Connections {
        target: Niri
        function onRawEventReceived(event) {
            for (const k in event) {
                if (k.indexOf("Cast") >= 0) {
                    root.refresh();
                    return;
                }
            }
        }
        function onConnected() { root.refresh(); }
    }

    Component.onCompleted: refresh()
}
