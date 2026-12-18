import QtQuick
import Quickshell
import Quickshell.Io

// Bluetooth pairing agent: scripts/bluetooth-agent.py registers with BlueZ and asks for
// confirmations, PINs and passkeys through notifications. It exits when its stdin closes,
// i.e. with this process.
Scope {
    Process {
        id: agent
        // Not in nested test sessions: they share the real BlueZ with the real shell.
        readonly property bool wanted: !Quickshell.env("QS_NESTED") || Quickshell.env("BT_AGENT_BUS") === "session"
        running: wanted
        command: ["python3", Quickshell.shellPath("scripts/bluetooth-agent.py")]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => console.info("bluetooth-agent:", line)
        }
        stderr: SplitParser {
            onRead: line => console.warn("bluetooth-agent:", line)
        }
        onExited: if (wanted) restart.start()
    }

    Timer {
        id: restart
        interval: 5000
        onTriggered: agent.running = true
    }
}
