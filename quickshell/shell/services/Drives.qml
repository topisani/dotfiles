pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Removable drives from UDisks2, replacing udiskie: lists user-mountable volumes, automounts
// new ones and mounts, unlocks and ejects through udisksctl (polkit prompts as needed).
Singleton {
    id: root

    // Volumes shown to the user, sorted by drive then device
    property var volumes: []
    // Persisted across restarts
    readonly property bool automount: settings.automount

    function setAutomount(on: bool) {
        settings.automount = on;
    }

    FileView {
        path: Quickshell.statePath("drives.json")
        blockLoading: true
        atomicWrites: true
        printErrors: false
        onAdapterUpdated: writeAdapter()

        adapter: JsonAdapter {
            id: settings
            property bool automount: true
        }
    }
    // Logs commands instead of running them, for testing
    readonly property bool dryRun: Quickshell.env("QS_DRIVES_DRY_RUN") === "1"

    // Object paths seen in the previous snapshot; null until the first one
    property var _known: null
    property bool _refetch: false

    function refresh() {
        if (fetch.running)
            _refetch = true;
        else
            fetch.running = true;
    }

    Process {
        id: fetch
        command: ["busctl", "--system", "--json=short", "call", "org.freedesktop.UDisks2", "/org/freedesktop/UDisks2", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects"]
        stdout: StdioCollector {
            id: fetchOut
        }
        onExited: code => {
            if (code === 0) {
                try {
                    root.update(JSON.parse(fetchOut.text).data[0]);
                } catch (e) {
                    console.warn("Drives: failed to read UDisks2 objects:", e);
                }
            }
            if (root._refetch) {
                root._refetch = false;
                running = true;
            }
        }
    }

    // Any UDisks2 signal (devices added or removed, property changes) triggers a debounced refetch
    Process {
        id: monitor
        running: !root.dryRun
        command: ["gdbus", "monitor", "--system", "--dest", "org.freedesktop.UDisks2"]
        stdout: SplitParser {
            onRead: debounce.restart()
        }
        onExited: restartMonitor.start()
    }
    Timer {
        id: restartMonitor
        interval: 5000
        onTriggered: monitor.running = true
    }
    Timer {
        id: debounce
        interval: 300
        onTriggered: root.refresh()
    }
    Component.onCompleted: refresh()

    // Converts busctl's {type, data} values; byte arrays are NUL-terminated strings
    function _value(v) {
        if (!v)
            return undefined;
        const bytes = a => String.fromCharCode(...a.filter(c => c !== 0));
        if (v.type === "ay")
            return bytes(v.data);
        if (v.type === "aay")
            return v.data.map(bytes);
        return v.data;
    }

    // `objects` is the a{oa{sa{sv}}} result of GetManagedObjects
    function update(objects) {
        const get = (path, iface, prop) => _value(objects[path]?.[`org.freedesktop.UDisks2.${iface}`]?.[prop]);
        const has = (path, iface) => objects[path]?.[`org.freedesktop.UDisks2.${iface}`] !== undefined;
        const blocks = Object.keys(objects).filter(p => has(p, "Block"));

        const result = [];
        for (const path of blocks) {
            const crypto = has(path, "Encrypted");
            if (!has(path, "Filesystem") && !crypto)
                continue;
            const backing = get(path, "Block", "CryptoBackingDevice");
            const hasBacking = backing && backing !== "/";
            // Cleartext devices inherit hints from their encrypted container
            const hintsFrom = hasBacking ? backing : path;
            if (get(hintsFrom, "Block", "HintIgnore") || get(hintsFrom, "Block", "HintSystem"))
                continue;
            // Unlocked containers are represented by their cleartext filesystem
            if (crypto && get(path, "Encrypted", "CleartextDevice") !== "/")
                continue;

            const drive = get(path, "Block", "Drive");
            const hasDrive = drive && drive !== "/";
            const driveName = hasDrive ? [get(drive, "Drive", "Vendor"), get(drive, "Drive", "Model")].filter(s => s).join(" ") : "";
            const size = get(path, "Block", "Size");
            // Whole-disk block device of the drive, for power-off
            const driveBlock = hasDrive ? blocks.find(b => get(b, "Block", "Drive") === drive && !has(b, "Partition")) : undefined;
            const device = get(path, "Block", "Device");
            result.push({
                path: path,
                device: device,
                name: get(path, "Block", "HintName") || get(path, "Block", "IdLabel") || get(hintsFrom, "Block", "IdLabel") || driveName || device,
                icon: get(hintsFrom, "Block", "HintSymbolicIconName") || "drive-removable-media-symbolic",
                size: size,
                fsType: get(path, "Block", "IdType"),
                mountPoints: has(path, "Filesystem") ? get(path, "Filesystem", "MountPoints") : [],
                locked: crypto,
                backingDevice: hasBacking ? get(backing, "Block", "Device") : "",
                hintAuto: get(hintsFrom, "Block", "HintAuto"),
                drive: hasDrive ? drive : path,
                driveName: driveName,
                driveDevice: driveBlock ? get(driveBlock, "Block", "Device") : "",
                canPowerOff: hasDrive && get(drive, "Drive", "CanPowerOff") === true,
                ejectable: hasDrive && get(drive, "Drive", "Ejectable") === true
            });
        }
        result.sort((a, b) => a.drive.localeCompare(b.drive) || a.device.localeCompare(b.device));

        if (_known !== null) {
            for (const v of result) {
                if (_known.has(v.path) || !v.hintAuto)
                    continue;
                if (v.locked)
                    notify(`Encrypted drive ${v.name}`, "Unlock it from the control center", []);
                else if (automount && v.mountPoints.length === 0)
                    mount(v, true);
            }
        }
        _known = new Set(result.map(v => v.path));
        volumes = result;
    }

    function formatSize(bytes: real): string {
        const units = ["B", "kB", "MB", "GB", "TB"];
        let i = 0;
        while (bytes >= 1000 && i < units.length - 1) {
            bytes /= 1000;
            i++;
        }
        return `${bytes < 10 && i > 0 ? bytes.toFixed(1) : Math.round(bytes)} ${units[i]}`;
    }

    Component {
        id: job
        Process {
            property var callback
            running: true
            stdinEnabled: true
            stdout: StdioCollector {
                id: out
            }
            stderr: StdioCollector {
                id: err
            }
            onExited: code => {
                callback?.(code, out.text, err.text);
                destroy();
            }
        }
    }

    // Runs commands in order, stopping at the first failure. `done(ok, stdout)` gets the last output.
    function _run(commands, done, stdin) {
        if (commands.length === 0) {
            done?.(true, "");
            return;
        }
        if (dryRun) {
            console.info("Drives (dry run):", JSON.stringify(commands));
            done?.(true, "Mounted /dev/fake at /run/media/fake\n");
            return;
        }
        const proc = job.createObject(root, {
            command: commands[0],
            callback: (code, stdout, stderr) => {
                if (code !== 0) {
                    // Another automounter got there first; not worth a notification
                    if (!/AlreadyMounted|NotMounted/.test(stderr))
                        notify("Drive operation failed", stderr.trim().replace(/^.*?Error\.[\w.]+: /, ""), []);
                    done?.(false, stdout);
                } else if (commands.length > 1) {
                    _run(commands.slice(1), done);
                } else {
                    done?.(true, stdout);
                }
            }
        });
        // udisksctl reads the key file to EOF, so close stdin after writing
        if (stdin !== undefined)
            proc.write(stdin);
        proc.stdinEnabled = false;
    }

    function mount(volume, notifyResult: bool) {
        _run([["udisksctl", "mount", "-b", volume.device]], (ok, stdout) => {
            // "Mounted /dev/sdb1 at /run/media/user/LABEL"
            const at = stdout.match(/ at (.*?)\.?\s*$/)?.[1];
            if (ok && notifyResult && at)
                notify(`Mounted ${volume.name}`, at, ["open", "Open folder"], () => open(at));
        });
    }

    function unmount(volume) {
        _run([["udisksctl", "unmount", "-b", volume.device]]);
    }

    // The unlocked filesystem shows up as a new volume and is automounted
    function unlock(volume, passphrase: string, done) {
        _run([["udisksctl", "unlock", "-b", volume.device, "--key-file", "/dev/stdin"]], ok => done?.(ok), passphrase);
    }

    function lock(volume) {
        _run([["udisksctl", "lock", "-b", volume.backingDevice]]);
    }

    // Unmounts and locks everything on the volume's drive, then powers it off or ejects the media
    function eject(volume) {
        const commands = [];
        for (const v of volumes.filter(v => v.drive === volume.drive)) {
            if (v.mountPoints.length > 0)
                commands.push(["udisksctl", "unmount", "-b", v.device]);
            if (v.backingDevice)
                commands.push(["udisksctl", "lock", "-b", v.backingDevice]);
        }
        if (volume.canPowerOff && volume.driveDevice)
            commands.push(["udisksctl", "power-off", "-b", volume.driveDevice]);
        else if (volume.ejectable)
            commands.push(["gdbus", "call", "--system", "--dest", "org.freedesktop.UDisks2", "--object-path", volume.drive, "--method", "org.freedesktop.UDisks2.Drive.Eject", "{}"]);
        _run(commands, ok => {
            if (ok)
                notify(`${volume.driveName || volume.name} can be removed`, "", []);
        });
    }

    function open(mountPoint: string) {
        Quickshell.execDetached(["xdg-open", mountPoint]);
    }

    // notify-send waits for the notification to close when given an action, and prints the
    // invoked action's key
    function notify(summary: string, body: string, action: var, onAction: var) {
        const args = ["notify-send", "-a", "Drives", "-i", "drive-removable-media"];
        if (action.length > 0)
            args.push("-A", `${action[0]}=${action[1]}`);
        args.push(summary, body);
        if (dryRun) {
            console.info("Drives (dry run):", JSON.stringify(args));
            return;
        }
        job.createObject(root, {
            command: args,
            callback: (code, stdout) => {
                if (action.length > 0 && stdout.trim() === action[0])
                    onAction?.();
            }
        });
    }
}
