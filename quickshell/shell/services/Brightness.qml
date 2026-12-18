pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

// Display brightness: internal panels through brightnessctl (sysfs backlight), external
// monitors through DDC/CI, by scripts/ddc-brightness.py. Values are read on detection and
// refresh() only. Writes are coalesced, and the last requested value is always written.
Singleton {
    id: root

    // Display objects: { kind, device, name, label, value (0..1), available, set(value) }
    property var displays: []
    readonly property var available: displays.filter(d => d.available)
    // Logs set commands instead of running them, for testing
    readonly property bool dryRun: Quickshell.env("QS_BRIGHTNESS_DRY_RUN") === "1"

    // The display shown in the OSD: the one on the focused output, else the first
    readonly property var primary: available.find(d => d.name === Niri.focusedScreen?.name) ?? available[0] ?? null

    // After a change through IPC (the brightness keys), for the OSD
    signal changed

    // Steps every display by `delta` (-1..1).
    function adjust(delta: real) {
        for (const d of available)
            d.set(d.value + delta);
    }

    function setAll(value: real) {
        for (const d of available)
            d.set(value);
    }

    // Re-reads values (other tools may change them).
    function refresh() {
        for (const d of displays)
            d.read();
    }

    IpcHandler {
        target: "brightness"

        // Relative change in percent, e.g. 5 or -5
        function adjust(percent: int) {
            root.adjust(percent / 100);
            root.changed();
        }
        function set(percent: int) {
            root.setAll(percent / 100);
            root.changed();
        }
        function get(): int {
            return Math.round((root.primary?.value ?? 0) * 100);
        }
    }

    // Detection runs at startup and when outputs change; it probes the GPU's I2C buses (~0.1 s).
    function detect() {
        if (!backlights.running)
            backlights.running = true;
        ddc.write("detect\n");
    }

    Component.onCompleted: detect()

    // Re-detect when niri's outputs change; monitors need a moment before DDC answers.
    Connections {
        target: Niri.outputs
        function onCountChanged() {
            redetect.restart();
        }
    }
    Timer {
        id: redetect
        interval: 2000
        onTriggered: root.detect()
    }

    function _cmd(args: list<string>): list<string> {
        return root.dryRun ? ["sh", "-c", "sleep 0.3; echo \"[brightness dry run] $*\"", "sh", ...args] : args;
    }

    function _internalOutputName(): string {
        for (let i = 0; i < Niri.outputs.count; i++) {
            const name = Niri.outputs.get(i).name;
            if (/^(eDP|LVDS|DSI)-/.test(name))
                return name;
        }
        return "";
    }

    // found: [{ kind, device, name, label }] for one kind; keeps existing objects for the rest
    function _sync(kind: string, found) {
        const keep = displays.filter(d => d.kind !== kind || found.some(f => f.device === d.device));
        for (const d of displays)
            if (!keep.includes(d))
                d.destroy();
        for (const f of found) {
            let d = keep.find(d => d.kind === kind && d.device === f.device);
            if (d) {
                d.name = f.name;
                d.label = f.label;
            } else {
                d = displayComponent.createObject(root, f);
                keep.push(d);
            }
            d.read();
        }
        // Internal panel first, then by output name
        displays = keep.sort((a, b) => (a.kind === "backlight" ? 0 : 1) - (b.kind === "backlight" ? 0 : 1) || a.name.localeCompare(b.name));
    }

    // brightnessctl -m: "intel_backlight,backlight,cur,pct%,max" per line
    Process {
        id: backlights
        command: ["brightnessctl", "-m", "-l", "-c", "backlight"]
        stdout: StdioCollector {
            onStreamFinished: {
                const devices = text.split("\n").map(l => l.split(",")).filter(f => f.length >= 5 && f[1] === "backlight");
                const name = root._internalOutputName();
                root._sync("backlight", devices.map(f => ({
                    kind: "backlight",
                    device: f[0],
                    name,
                    label: "Built-in display"
                })));
            }
        }
    }

    Process {
        id: ddc
        running: true
        command: ["python3", Quickshell.shellPath("scripts/ddc-brightness.py")]
        stdinEnabled: true
        onStarted: write("detect\n")
        stdout: SplitParser {
            onRead: line => {
                const msg = JSON.parse(line);
                if (msg.displays)
                    root._sync("ddc", msg.displays.map(d => ({
                        kind: "ddc",
                        device: d.device,
                        name: d.name,
                        label: d.label
                    })));
                else
                    root.displays.find(d => d.kind === "ddc" && d.device === msg.device)?._update(msg.value, msg.max);
            }
        }
        stderr: SplitParser {
            onRead: line => console.warn("ddc-brightness:", line)
        }
        onExited: restartDdc.start()
    }
    Timer {
        id: restartDdc
        interval: 5000
        onTriggered: ddc.running = true
    }

    Component {
        id: displayComponent
        Display {}
    }

    component Display: QtObject {
        id: d
        required property string kind // "backlight" or "ddc"
        required property string device // backlight device, or i2c bus number
        property string name // niri output name, "" if unknown
        property string label
        property real value: 0
        property bool available: false

        property int _max: 100
        property int _target: -1 // raw value to write
        property int _sent: -1 // raw value last written (or read)
        property int _sets: 0
        property int _readAt: 0

        function set(v: real) {
            if (!available)
                return;
            v = Math.max(0, Math.min(1, v));
            // A backlight at 0 turns some panels off entirely
            const raw = Math.max(kind === "backlight" ? 1 : 0, Math.round(v * _max));
            value = v;
            _sets++;
            _target = raw;
            _flush();
        }

        function read() {
            if (reader.running)
                return;
            _readAt = _sets;
            if (kind === "ddc")
                ddc.write(`read ${device}\n`);
            else
                reader.running = true;
        }

        function _flush() {
            if (writer.running || _target === _sent)
                return;
            _sent = _target;
            if (kind === "ddc" && !root.dryRun) {
                ddc.write(`set ${device} ${_target}\n`);
                return;
            }
            writer.command = root._cmd(kind === "ddc" ? ["ddc-brightness", device, String(_target)] : ["brightnessctl", "-q", "-d", device, "set", String(_target)]);
            writer.running = true;
        }

        function _update(cur: int, max: int) {
            if (!(max > 0))
                return;
            available = true;
            // Values set since the read started win over the read
            if (writer.running || _sets !== _readAt)
                return;
            _max = max;
            _sent = _target = cur;
            value = cur / max;
        }

        readonly property Process reader: Process {
            command: ["brightnessctl", "-m", "-d", d.device, "info"]
            stdout: StdioCollector {
                onStreamFinished: {
                    const f = text.trim().split(",");
                    d._update(parseInt(f[2]), parseInt(f[4]));
                }
            }
            onExited: code => {
                if (code !== 0)
                    d.available = false;
            }
        }

        readonly property Process writer: Process {
            stdout: StdioCollector {
                onStreamFinished: if (root.dryRun && text)
                    console.log(text.trim())
            }
            onExited: d._flush()
        }
    }
}
