pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Networking
import qs.modules.common
import qs.services as Services

// Wi-Fi networks, wired status and VPNs. Scans for networks while shown.
ColumnLayout {
    id: root
    spacing: Config.cc.spacing

    // Name of the expanded network row
    property string selected: ""

    readonly property WifiDevice wifi: Services.Network.wifi
    readonly property var networks: (wifi?.networks.values ?? []).filter(n => n.name !== "").sort((a, b) => b.connected - a.connected || b.signalStrength - a.signalStrength)

    // The scanner keeps running until disabled, so track which device we enabled it on
    property WifiDevice scanning: null
    function updateScanner() {
        const want = visible && Services.Network.wifiEnabled ? wifi : null;
        if (scanning === want)
            return;
        if (scanning)
            scanning.scannerEnabled = false;
        scanning = want;
        if (want)
            want.scannerEnabled = true;
    }
    onVisibleChanged: updateScanner()
    onWifiChanged: updateScanner()
    Connections {
        target: Services.Network
        function onWifiEnabledChanged() {
            root.updateScanner();
        }
    }
    Component.onCompleted: {
        updateScanner();
        Services.Network.watchVpn = true;
    }
    Component.onDestruction: {
        if (scanning)
            scanning.scannerEnabled = false;
        Services.Network.watchVpn = false;
    }

    function stateText(network, fallback) {
        switch (network.state) {
        case ConnectionState.Connecting:
            return "Connecting…";
        case ConnectionState.Disconnecting:
            return "Disconnecting…";
        case ConnectionState.Connected:
            return "Connected";
        }
        return fallback;
    }

    PopupHeader {
        readonly property var net: Services.Network
        icon: net.wifi ? net.wifiIcon : net.icon
        title: net.wifi ? "Wi-Fi" : "Network"
        subtitle: net.wifi && !net.wifiEnabled ? "Off" : net.activeWifi?.name ?? (net.wiredConnected ? "Wired" : "Not connected")
        accent: net.connected ? Config.theme.color.active : Config.theme.color.inactive

        CCSwitch {
            visible: root.wifi !== null
            checked: Services.Network.wifiEnabled
            onToggled: Services.Network.setWifiEnabled(!checked)
        }
    }

    // Wi-Fi
    ColumnLayout {
        Layout.fillWidth: true
        visible: root.wifi !== null
        spacing: Config.cc.spacing

        Text {
            visible: Services.Network.wifiEnabled && root.networks.length === 0
            text: "Searching for networks…"
            color: Config.theme.color.textMuted
            font: Config.cc.fontSmall
        }

        Flickable {
            Layout.fillWidth: true
            visible: Services.Network.wifiEnabled && root.networks.length > 0
            implicitHeight: Math.min(contentHeight, 320)
            contentHeight: list.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            ColumnLayout {
                id: list
                width: parent.width
                spacing: 2

                Repeater {
                    // Keeps delegates (and a half-typed password) across re-sorts
                    model: ScriptModel {
                        values: root.networks
                    }

                    ListRow {
                        id: row
                        required property WifiNetwork modelData
                        readonly property bool secured: Services.Network.isSecured(modelData)
                        readonly property string uuid: modelData?.nmSettings[0]?.uuid ?? ""
                        property bool askPassword: false
                        property bool askLogin: false
                        property string failure: ""

                        icon: Services.Network.signalIcon(modelData.signalStrength)
                        text: modelData.name
                        detail: root.stateText(modelData, failure || (modelData.known ? "Saved" : ""))
                        trailingIcons: secured ? ["lock-symbolic"] : []
                        active: modelData.connected
                        busy: modelData.stateChanging
                        selected: root.selected === modelData.name

                        function connect() {
                            failure = "";
                            if (!modelData.known && Services.Network.needsPsk(modelData))
                                askPassword = true;
                            else if (!modelData.known && Services.Network.isEnterprise(modelData))
                                askLogin = true;
                            else
                                modelData.connect();
                        }

                        function submitPassword() {
                            if (password.text === "")
                                return;
                            failure = "";
                            askPassword = false;
                            modelData.connectWithPsk(password.text);
                            password.text = "";
                        }

                        onClicked: {
                            if (selected) {
                                root.selected = "";
                                return;
                            }
                            root.selected = modelData.name;
                            if (!modelData.connected && !modelData.stateChanging)
                                connect();
                        }
                        function submitLogin() {
                            if (identity.text === "" || loginPassword.text === "")
                                return;
                            askLogin = false;
                            Services.Network.connectEnterprise(modelData.name, eap.ttls ? "ttls" : "peap", identity.text, loginPassword.text);
                            loginPassword.text = "";
                        }

                        onSelectedChanged: if (!selected) askPassword = askLogin = false

                        Connections {
                            target: row.modelData
                            function onConnectionFailed(reason) {
                                if (reason === ConnectionFailReason.NoSecrets && Services.Network.needsPsk(row.modelData)) {
                                    row.failure = row.modelData.known ? "Wrong password" : "Password required";
                                    row.askPassword = true;
                                    root.selected = row.modelData.name;
                                } else {
                                    row.failure = ConnectionFailReason.toString(reason);
                                }
                            }
                        }

                        RowLayout {
                            visible: row.askPassword
                            Layout.fillWidth: true
                            spacing: Config.cc.compactPadding

                            CCTextField {
                                id: password
                                Layout.fillWidth: true
                                placeholderText: "Password"
                                echoMode: TextInput.Password
                                onVisibleChanged: if (visible) forceActiveFocus()
                                onAccepted: row.submitPassword()
                            }
                            CCButton {
                                compact: true
                                text: "Connect"
                                onClicked: row.submitPassword()
                            }
                        }

                        // WPA-Enterprise sign-in for a new network
                        ColumnLayout {
                            visible: row.askLogin
                            Layout.fillWidth: true
                            spacing: Config.cc.compactPadding

                            RowLayout {
                                id: eap
                                property bool ttls: false
                                spacing: Config.cc.compactPadding
                                CCButton {
                                    compact: true
                                    text: "PEAP"
                                    state: !eap.ttls
                                    onClicked: eap.ttls = false
                                }
                                CCButton {
                                    compact: true
                                    text: "TTLS"
                                    state: eap.ttls
                                    onClicked: eap.ttls = true
                                }
                            }
                            CCTextField {
                                id: identity
                                Layout.fillWidth: true
                                placeholderText: "Username"
                                onVisibleChanged: if (visible) forceActiveFocus()
                                onAccepted: loginPassword.forceActiveFocus()
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Config.cc.compactPadding
                                CCTextField {
                                    id: loginPassword
                                    Layout.fillWidth: true
                                    placeholderText: "Password"
                                    echoMode: TextInput.Password
                                    onAccepted: row.submitLogin()
                                }
                                CCButton {
                                    compact: true
                                    text: "Connect"
                                    onClicked: row.submitLogin()
                                }
                            }
                        }

                        RowLayout {
                            visible: !row.askPassword && !row.askLogin
                            spacing: Config.cc.compactPadding

                            CCButton {
                                compact: true
                                text: row.modelData.connected || row.modelData.stateChanging ? "Disconnect" : "Connect"
                                onClicked: row.modelData.connected || row.modelData.stateChanging ? row.modelData.disconnect() : row.connect()
                            }
                            CCButton {
                                visible: row.modelData.known
                                compact: true
                                text: "Forget"
                                onClicked: {
                                    row.modelData.forget();
                                    root.selected = "";
                                }
                            }
                            CCButton {
                                visible: row.uuid !== ""
                                compact: true
                                text: "Edit"
                                onClicked: Services.Network.editConnections(row.uuid)
                            }
                        }
                    }
                }
            }
        }
    }

    // Wired
    Repeater {
        model: Services.Network.wiredDevices

        ListRow {
            id: wiredRow
            required property WiredDevice modelData
            readonly property Network network: modelData.network

            icon: modelData.hasLink ? "network-wired-symbolic" : "network-wired-disconnected-symbolic"
            text: Services.Network.wiredDevices.length > 1 ? `Wired (${modelData.name})` : "Wired"
            detail: !modelData.hasLink ? "Cable unplugged"
                : modelData.connected ? `Connected · ${modelData.linkSpeed} Mb/s`
                : root.stateText(modelData, "Disconnected")
            active: modelData.connected
            busy: network?.stateChanging ?? false
            selected: root.selected === modelData.name
            onClicked: root.selected = selected ? "" : modelData.name

            RowLayout {
                spacing: Config.cc.compactPadding
                CCButton {
                    visible: wiredRow.modelData.hasLink
                    compact: true
                    text: wiredRow.modelData.connected ? "Disconnect" : "Connect"
                    onClicked: wiredRow.modelData.connected ? wiredRow.modelData.disconnect() : wiredRow.network?.connect()
                }
                CCButton {
                    readonly property string uuid: wiredRow.network?.nmSettings[0]?.uuid ?? ""
                    visible: uuid !== ""
                    compact: true
                    text: "Edit"
                    onClicked: Services.Network.editConnections(uuid)
                }
            }
        }
    }

    // VPN and WireGuard
    SectionHeader {
        visible: Services.Network.vpns.length > 0
        Layout.topMargin: Config.cc.spacing
        text: "VPN"
    }

    Repeater {
        model: Services.Network.vpns

        ListRow {
            id: vpnRow
            required property var modelData
            readonly property bool up: modelData.state === "activated" || modelData.state === "activating"

            icon: "network-vpn-symbolic"
            text: modelData.name
            detail: ({ activated: "Connected", activating: "Connecting…", deactivating: "Disconnecting…" })[modelData.state]
                ?? (modelData.type === "wireguard" ? "WireGuard" : "")
            active: modelData.state === "activated"
            busy: modelData.state === "activating" || modelData.state === "deactivating"
            selected: root.selected === modelData.uuid

            onClicked: {
                if (selected) {
                    root.selected = "";
                    return;
                }
                root.selected = modelData.uuid;
                if (!up)
                    Services.Network.activate(modelData.uuid);
            }

            RowLayout {
                spacing: Config.cc.compactPadding
                CCButton {
                    compact: true
                    text: vpnRow.up ? "Disconnect" : "Connect"
                    onClicked: vpnRow.up ? Services.Network.deactivate(vpnRow.modelData.uuid) : Services.Network.activate(vpnRow.modelData.uuid)
                }
                CCButton {
                    compact: true
                    text: "Edit"
                    onClicked: Services.Network.editConnections(vpnRow.modelData.uuid)
                }
            }
        }
    }

    SectionHeader {
        Layout.topMargin: Config.cc.spacing
        actionText: "Advanced settings…"
        onAction: Services.Network.editConnections("")
    }
}
