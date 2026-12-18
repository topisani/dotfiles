pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Night light: runs wlsunset at a fixed color temperature while enabled, persisted across
// restarts, optionally only on some outputs.
Singleton {
    id: root

    readonly property bool enabled: state.enabled
    readonly property int temperature: state.temperature
    // Slider range; 6500K is neutral (no tint)
    readonly property int minTemperature: 2500
    readonly property int maxTemperature: 6500
    // Outputs left untinted, by niri output name
    readonly property list<string> excluded: state.excluded
    // Outputs to tint; empty means all
    readonly property var _outputs: {
        if (excluded.length === 0)
            return [];
        const names = [];
        for (let i = 0; i < Niri.outputs.count; i++)
            names.push(Niri.outputs.get(i).name);
        return names.filter(n => !excluded.includes(n));
    }
    readonly property bool _active: enabled && (excluded.length === 0 || _outputs.length > 0)
    readonly property string icon: enabled ? "redshift-status-on-symbolic" : "redshift-status-off-symbolic"
    readonly property string label: "Night light"
    readonly property string detail: enabled ? `${temperature}K` : "Off"
    // Logs the wlsunset command instead of running it, for testing
    readonly property bool dryRun: Quickshell.env("QS_NIGHT_LIGHT_DRY_RUN") === "1"

    function setEnabled(on: bool) {
        state.enabled = on;
    }
    function toggle() {
        state.enabled = !state.enabled;
    }
    function setTemperature(kelvin: int) {
        state.temperature = Math.max(minTemperature, Math.min(maxTemperature, kelvin));
    }
    function outputEnabled(name: string): bool {
        return !excluded.includes(name);
    }
    function setOutputEnabled(name: string, on: bool) {
        const rest = state.excluded.filter(n => n !== name);
        state.excluded = on ? rest : [...rest, name];
    }

    IpcHandler {
        target: "nightLight"

        function toggle() {
            root.toggle();
        }
        function setEnabled(on: bool) {
            root.setEnabled(on);
        }
        function setTemperature(kelvin: int) {
            root.setTemperature(kelvin);
        }
    }

    // Other wlsunset instances on this Wayland display (e.g. from the old tray script) would
    // hold gamma control and keep tinting the screen, so they are stopped before starting ours
    // and at startup while disabled. Instances on other displays (nested sessions) are left alone.
    readonly property string _killOthers: 'for p in $(pgrep -x -u "$(id -u)" wlsunset); do
            tr "\\0" "\\n" <"/proc/$p/environ" 2>/dev/null | grep -qx "WAYLAND_DISPLAY=$WAYLAND_DISPLAY" && kill "$p" && echo "night light: stopped wlsunset $p"
        done
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            pgrep -x -u "$(id -u)" wlsunset >/dev/null || break; sleep 0.1
        done'

    function _wlsunset(): string {
        // A fixed temperature: day and night 1K apart
        const outputs = _outputs.map(n => ` -o '${n}'`).join("");
        const args = `wlsunset -T ${temperature + 1} -t ${temperature}${outputs}`;
        return dryRun ? `echo "[night light dry run] ${args}"; exec sleep infinity` : `exec ${args}`;
    }

    on_ActiveChanged: _apply()
    // Restarts once a slider drag settles
    onTemperatureChanged: reconfigure.restart()
    on_OutputsChanged: reconfigure.restart()
    Component.onCompleted: _apply()

    Timer {
        id: reconfigure
        interval: 250
        onTriggered: if (wlsunset.running) {
            root._restarting = true;
            wlsunset.running = false;
        }
    }

    property bool _restarting: false

    function _apply() {
        restart.stop();
        wlsunset.running = _active;
        cleanup.running = !_active && !dryRun;
    }

    Process {
        id: wlsunset
        command: ["sh", "-c", (root.dryRun ? "" : root._killOthers + "\n") + root._wlsunset()]
        stdout: SplitParser {
            onRead: line => console.log(line)
        }
        onExited: code => {
            if (!root._active)
                return;
            if (!root._restarting)
                console.warn("night light: wlsunset exited with", code, "- restarting in 5 s");
            restart.interval = root._restarting ? 0 : 5000;
            root._restarting = false;
            restart.start();
        }
    }
    Timer {
        id: restart
        onTriggered: wlsunset.running = root._active
    }

    Process {
        id: cleanup
        command: ["sh", "-c", root._killOthers]
        stdout: SplitParser {
            onRead: line => console.log(line)
        }
    }

    FileView {
        path: Quickshell.statePath("night-light.json")
        blockLoading: true
        atomicWrites: true
        printErrors: false
        onAdapterUpdated: writeAdapter()

        adapter: JsonAdapter {
            id: state
            property bool enabled: false
            property int temperature: 5500
            property list<string> excluded: []
        }
    }
}
