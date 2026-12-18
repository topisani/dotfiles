pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth as QsBl

Singleton {
    id: root
    property QsBl.BluetoothAdapter defaultAdapter: QsBl.Bluetooth.defaultAdapter

    readonly property bool available: defaultAdapter !== null
    readonly property bool enabled: defaultAdapter?.enabled ?? false
    readonly property var devices: defaultAdapter?.devices.values ?? []
    readonly property var connectedDevices: devices.filter(d => d.connected)

    readonly property string icon: !enabled ? "network-bluetooth-inactive-symbolic"
        : connectedDevices.length > 0 ? "network-bluetooth-activated-symbolic"
        : "network-bluetooth-symbolic"

    readonly property string label: connectedDevices.length === 1 ? connectedDevices[0].name
        : connectedDevices.length > 1 ? `${connectedDevices.length} devices`
        : "Bluetooth"

    property string stateString: (() => {
            switch (root.defaultAdapter?.state) {
            case QsBl.BluetoothAdapterState.Blocked:
                return "Blocked";
            case QsBl.BluetoothAdapterState.Enabling:
                return "Enabling";
            case QsBl.BluetoothAdapterState.Enabled:
                return "Enabled";
            case QsBl.BluetoothAdapterState.Disabled:
                return "Disabled";
            case QsBl.BluetoothAdapterState.Disabling:
                return "Disabling";
            }
            return "Unavailable";
        })()

    // bluez can't power a soft-blocked adapter, so unblock it first and power on once bluez sees it
    property bool _enableWhenUnblocked: false

    function setEnabled(on: bool) {
        if (!defaultAdapter)
            return;
        if (on && defaultAdapter.state === QsBl.BluetoothAdapterState.Blocked) {
            _enableWhenUnblocked = true;
            unblock.running = true;
        } else {
            defaultAdapter.enabled = on;
        }
    }

    Process {
        id: unblock
        command: ["rfkill", "unblock", "bluetooth"]
    }

    Connections {
        target: root.defaultAdapter
        enabled: root._enableWhenUnblocked
        function onStateChanged() {
            if (root.defaultAdapter.state === QsBl.BluetoothAdapterState.Disabled) {
                root._enableWhenUnblocked = false;
                root.defaultAdapter.enabled = true;
            } else if (root.defaultAdapter.state === QsBl.BluetoothAdapterState.Enabled) {
                root._enableWhenUnblocked = false;
            }
        }
    }

    function batteryIcon(level: real): string {
        return `battery-${String(Math.round(level * 10) * 10).padStart(3, "0")}-symbolic`;
    }
}
