pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

// Display brightness: internal panels through brightnessctl (sysfs backlight), external
// monitors through ddcutil (DDC/CI VCP 0x10). ddcutil is slow (~0.3 s a call), so values are
// read on detection and refresh() only, and writes are coalesced: at most one set runs per
// display, and the last requested value is always written.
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

    // Detection runs at startup and when outputs change; it probes every I2C bus (~0.5 s).
    function detect() {
        if (!backlights.running)
            backlights.running = true;
        if (!ddc.running)
            ddc.running = true;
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

    // "card1-DP-4" -> "DP-4"; falls back to matching niri outputs by serial, then model.
    function _outputName(connector: string, model: string, serial: string): string {
        const m = connector.match(/^card\d+-(.+)$/);
        if (m)
            return m[1];
        const outputs = [];
        for (let i = 0; i < Niri.outputs.count; i++)
            outputs.push(Niri.outputs.get(i));
        return (outputs.find(o => serial && o.serial === serial) ?? outputs.find(o => model && o.modelName === model))?.name ?? "";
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

    // ddcutil detect --terse: blank-line separated blocks, "Display N" for usable monitors
    Process {
        id: ddc
        command: ["ddcutil", "detect", "--terse"]
        stdout: StdioCollector {
            onStreamFinished: {
                const found = [];
                for (const block of text.split(/\n\s*\n/)) {
                    if (!/^\s*Display \d+/.test(block))
                        continue;
                    const field = key => block.match(new RegExp(`^\\s*${key}:\\s*(.*)$`, "m"))?.[1].trim() ?? "";
                    const bus = field("I2C bus").match(/i2c-(\d+)/)?.[1];
                    if (!bus)
                        continue;
                    const [mfg, model, serial] = field("Monitor").split(":");
                    found.push({
                        kind: "ddc",
                        device: bus,
                        name: root._outputName(field("DRM connector"), model ?? "", serial ?? ""),
                        label: model || mfg || `i2c-${bus}`
                    });
                }
                root._sync("ddc", found);
            }
        }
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
            reader.running = true;
        }

        function _flush() {
            if (writer.running || _target === _sent)
                return;
            _sent = _target;
            writer.command = root._cmd(kind === "ddc" ? ["ddcutil", "--bus", device, "--noverify", "setvcp", "10", String(_target)] : ["brightnessctl", "-q", "-d", device, "set", String(_target)]);
            writer.running = true;
        }

        function _parse(text: string) {
            // ddc: "VCP 10 C cur max"; backlight: "dev,backlight,cur,pct%,max"
            const f = kind === "ddc" ? text.match(/^VCP 10 C (\d+) (\d+)/m)?.slice(1) : text.trim().split(",").filter((_, i) => i === 2 || i === 4);
            const cur = parseInt(f?.[0]), max = parseInt(f?.[1]);
            if (!(max > 0) || isNaN(cur))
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
            command: d.kind === "ddc" ? ["ddcutil", "--bus", d.device, "getvcp", "10", "--brief"] : ["brightnessctl", "-m", "-d", d.device, "info"]
            stdout: StdioCollector {
                onStreamFinished: d._parse(text)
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
