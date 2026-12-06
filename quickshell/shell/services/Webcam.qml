pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

Singleton {
    id: root

    readonly property string virtualName: "flipped-webcam"
    readonly property string internalName: "flipped-webcam-input"

    PwObjectTracker {
        objects: Pipewire.nodes.values
    }

    function nodeName(node): string { return node?.name ?? ""; }
    function isCameraName(name: string): bool { return name.startsWith("v4l2_input.") || name.startsWith("libcamera_input."); }

    // Real camera sources (excluding our virtual one)
    readonly property var cameras: Pipewire.nodes.values.filter(n => isCameraName(nodeName(n)))
    property string selectedCamera: ""
    readonly property var camera: cameras.find(n => nodeName(n) === selectedCamera) ?? cameras[0] ?? null

    // Application names currently reading from a camera (real or virtual)
    readonly property var users: {
        const out = [];
        for (const lg of Pipewire.linkGroups.values) {
            const sn = nodeName(lg.source);
            if (!isCameraName(sn) && sn !== virtualName) continue;
            const t = lg.target;
            if (!t || nodeName(t) === internalName) continue;
            const name = t.properties["application.name"] || t.nickname || t.name;
            if (out.indexOf(name) < 0) out.push(name);
        }
        return out;
    }
    readonly property bool inUse: users.length > 0

    signal usageStarted

    onInUseChanged: if (inUse) usageStarted()

    // Virtual camera. The flip method can be changed live while it runs.
    property string method: "none"
    readonly property bool virtualActive: proc.running

    function startVirtual() {
        if (camera && !proc.running) proc.running = true;
    }
    function stopVirtual() {
        restartPending = false;
        proc.signal(15);
    }
    function toggleVirtual() { proc.running ? stopVirtual() : startVirtual(); }

    // Selecting the active method again turns flipping off
    function toggleMethod(m: string) { setMethod(method === m ? "none" : m); }
    function setMethod(m: string) {
        method = m;
        if (proc.running) proc.write(m + "\n");
    }

    function selectCamera(name: string) {
        selectedCamera = name;
        if (proc.running) {
            restartPending = true;
            proc.signal(15);
        }
    }

    property bool restartPending: false

    Process {
        id: proc
        stdinEnabled: true
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) console.warn("virtualcam stderr: " + text)
        }
        onExited: (code, status) => console.warn("virtualcam exited code=" + code + " status=" + status + " cmd=" + command.join(" "))
        command: ["python3", Quickshell.shellPath("scripts/virtualcam.py"), root.nodeName(root.camera), root.virtualName, root.internalName, root.method]
        onRunningChanged: {
            if (!running && root.restartPending) {
                root.restartPending = false;
                running = true;
            }
        }
    }
}
