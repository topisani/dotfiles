pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import qs.modules.common
import qs.services as Services

// Paired devices, and discovery of new ones while "Add device" is on.
ColumnLayout {
    id: root
    spacing: Config.cc.spacing

    property var adapter: Services.Bluetooth.defaultAdapter
    readonly property bool powered: adapter?.enabled ?? false
    readonly property var devices: adapter?.devices.values ?? []
    readonly property var paired: devices.filter(d => d.paired).sort((a, b) => b.connected - a.connected || a.name.localeCompare(b.name))
    // Unnamed devices are mostly BLE beacons nobody wants to pair with
    readonly property var available: devices.filter(d => !d.paired && d.deviceName !== "")

    property string selected: ""
    property bool discover: false
    // Device being paired from here; trusted and connected once pairing succeeds
    property var pairingDevice: null

    Connections {
        target: root.pairingDevice
        function onPairedChanged() {
            const device = root.pairingDevice;
            if (!device.paired)
                return;
            root.pairingDevice = null;
            device.trusted = true;
            device.connect();
        }
    }

    // Discovery keeps running until stopped, so stop it when hidden or destroyed
    readonly property bool shouldDiscover: discover && visible && powered
    onShouldDiscoverChanged: if (adapter && adapter.discovering !== shouldDiscover) adapter.discovering = shouldDiscover
    Component.onDestruction: {
        if (discover && adapter?.discovering)
            adapter.discovering = false;
    }

    function stateText(device) {
        switch (device.state) {
        case BluetoothDeviceState.Connecting:
            return "Connecting…";
        case BluetoothDeviceState.Disconnecting:
            return "Disconnecting…";
        case BluetoothDeviceState.Connected:
            return "Connected";
        }
        return device.pairing ? "Pairing…" : "";
    }

    PopupHeader {
        icon: Services.Bluetooth.icon
        title: "Bluetooth"
        subtitle: root.adapter === null ? "No adapter" : !root.powered ? "Off" : Services.Bluetooth.connectedDevices.length > 0 ? `Connected to ${Services.Bluetooth.label}` : "On"
        accent: Services.Bluetooth.connectedDevices.length > 0 ? Config.theme.color.active : Config.theme.color.inactive

        CCSwitch {
            visible: root.adapter !== null
            checked: root.powered
            onToggled: Services.Bluetooth.setEnabled(!checked)
        }
    }

    SectionHeader {
        visible: root.powered
        text: "Devices"
        detail: root.adapter?.discovering ? "scanning" : ""
        actionText: root.discover ? "Done" : "Add device"
        onAction: root.discover = !root.discover
    }

    Text {
        visible: root.powered && root.paired.length === 0
        text: "No paired devices"
        color: Config.theme.color.textMuted
        font: Config.cc.fontSmall
    }

    Component {
        id: deviceRow

        ListRow {
            id: row
            required property var modelData
            readonly property var device: modelData
            readonly property bool working: device.pairing || device.state === BluetoothDeviceState.Connecting || device.state === BluetoothDeviceState.Disconnecting

            icon: device.icon || "network-bluetooth-symbolic"
            text: device.name || device.address
            detail: [root.stateText(device), device.batteryAvailable ? `${Math.round(device.battery * 100)}%` : ""].filter(s => s).join(" · ")
            trailingIcons: device.batteryAvailable ? [Services.Bluetooth.batteryIcon(device.battery)] : []
            active: device.connected
            busy: working
            selected: root.selected === device.address

            onClicked: {
                if (!device.paired) {
                    root.pairingDevice = device;
                    device.pair();
                    return;
                }
                if (selected) {
                    root.selected = "";
                    return;
                }
                root.selected = device.address;
                if (!device.connected && !working)
                    device.connect();
            }

            RowLayout {
                spacing: Config.cc.compactPadding

                CCButton {
                    compact: true
                    text: row.device.connected ? "Disconnect" : "Connect"
                    onClicked: row.device.connected ? row.device.disconnect() : row.device.connect()
                }
                CCButton {
                    compact: true
                    icon: Config.checkboxIcon(row.device.trusted)
                    text: "Trusted"
                    onClicked: row.device.trusted = !row.device.trusted
                }
                CCButton {
                    compact: true
                    text: "Forget"
                    onClicked: {
                        root.selected = "";
                        row.device.forget();
                    }
                }
            }
        }
    }

    Flickable {
        Layout.fillWidth: true
        visible: root.powered
        implicitHeight: Math.min(contentHeight, 360)
        contentHeight: list.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        ColumnLayout {
            id: list
            width: parent.width
            spacing: 2

            Repeater {
                model: ScriptModel {
                    values: root.paired
                }
                delegate: deviceRow
            }

            SectionHeader {
                visible: root.discover
                Layout.topMargin: Config.cc.spacing
                text: "Available"
            }

            Text {
                visible: root.discover && root.available.length === 0
                text: "Searching for devices…"
                color: Config.theme.color.textMuted
                font: Config.cc.fontSmall
            }

            Repeater {
                model: ScriptModel {
                    values: root.discover ? root.available : []
                }
                delegate: deviceRow
            }
        }
    }
}
