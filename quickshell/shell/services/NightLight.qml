pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Night light: a fixed color temperature while enabled, persisted across restarts, optionally
// only on some outputs. scripts/night-light.py sets it and fades between changes.
Singleton {
    id: root

    readonly property bool enabled: state.enabled
    readonly property int temperature: state.temperature
    // Slider range; 6500K is neutral (no tint)
    readonly property int minTemperature: 2500
    readonly property int maxTemperature: 6500
    // Outputs left untinted, by niri output name
    readonly property list<string> excluded: state.excluded
    readonly property string icon: enabled ? "redshift-status-on-symbolic" : "redshift-status-off-symbolic"
    readonly property string label: "Night light"
    readonly property string detail: enabled ? `${temperature}K` : "Off"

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

    function _apply(fade: int) {
        helper.write(JSON.stringify({
            temperature: enabled ? temperature : maxTemperature,
            fade,
            excluded: Array.from(excluded)
        }) + "\n");
    }

    onEnabledChanged: _apply(1000)
    // Short, to smooth the steps of a slider drag
    onTemperatureChanged: _apply(150)
    onExcludedChanged: _apply(1000)

    Process {
        id: helper
        running: true
        command: ["python3", Quickshell.shellPath("scripts/night-light.py")]
        stdinEnabled: true
        onStarted: root._apply(0)
        stderr: SplitParser {
            onRead: line => console.warn("night light:", line)
        }
        onExited: restart.start()
    }
    Timer {
        id: restart
        interval: 5000
        onTriggered: helper.running = true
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
