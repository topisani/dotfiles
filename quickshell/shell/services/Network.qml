pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking

// NetworkManager state for the control center and bar. VPNs, which Quickshell.Networking
// doesn't cover, come from nmcli; secrets are asked for by modules/network/SecretAgent.qml.
Singleton {
    id: root

    readonly property var devices: Networking.devices.values
    readonly property WifiDevice wifi: devices.find(d => d.type === DeviceType.Wifi) ?? null
    readonly property var wiredDevices: devices.filter(d => d.type === DeviceType.Wired)
    readonly property WiredDevice wired: wiredDevices.find(d => d.connected) ?? wiredDevices.find(d => d.hasLink) ?? wiredDevices[0] ?? null

    readonly property bool wifiEnabled: Networking.wifiEnabled
    readonly property WifiNetwork activeWifi: wifi?.networks.values.find(n => n.connected) ?? null
    readonly property bool wiredConnected: wired?.connected ?? false
    readonly property bool connected: wiredConnected || activeWifi !== null

    // Wifi is shown when connected over it, wired otherwise
    readonly property string icon: activeWifi ? signalIcon(activeWifi.signalStrength)
        : wiredConnected ? "network-wired-symbolic"
        : wifi && wifiEnabled ? "network-wireless-signal-none-symbolic"
        : wired ? "network-wired-disconnected-symbolic"
        : "network-wireless-disconnected-symbolic"

    readonly property string wifiIcon: activeWifi ? signalIcon(activeWifi.signalStrength)
        : wifiEnabled ? "network-wireless-symbolic"
        : "network-wireless-disconnected-symbolic"

    readonly property string label: activeWifi?.name ?? (wiredConnected ? "Wired" : "Disconnected")

    function setWifiEnabled(enabled: bool) {
        Networking.wifiEnabled = enabled;
    }

    function signalIcon(strength: real): string {
        const level = strength > 0.8 ? "excellent" : strength > 0.6 ? "good" : strength > 0.4 ? "ok" : strength > 0.2 ? "weak" : "none";
        return `network-wireless-signal-${level}-symbolic`;
    }

    function isSecured(network: WifiNetwork): bool {
        return network.security !== WifiSecurityType.Open && network.security !== WifiSecurityType.Owe;
    }

    function isEnterprise(network: WifiNetwork): bool {
        return network.security === WifiSecurityType.WpaEap || network.security === WifiSecurityType.Wpa2Eap;
    }

    // Secured with a password we can prompt for
    function needsPsk(network: WifiNetwork): bool {
        switch (network.security) {
        case WifiSecurityType.WpaPsk:
        case WifiSecurityType.Wpa2Psk:
        case WifiSecurityType.Sae:
        case WifiSecurityType.StaticWep:
            return true;
        }
        return false;
    }

    // VPN and WireGuard connections, { name, uuid, type, state } with state "", "activating",
    // "activated" or "deactivating". Kept up to date while watchVpn is set.
    property bool watchVpn: false
    property var vpns: []
    onWatchVpnChanged: if (watchVpn) vpnRefresh.start()

    // Activated over D-Bus rather than with nmcli, which would answer secret requests itself
    readonly property string _activate: 'activate() { p=$(busctl --system call org.freedesktop.NetworkManager /org/freedesktop/NetworkManager/Settings org.freedesktop.NetworkManager.Settings GetConnectionByUuid s "$1" | cut -d\\" -f2) && busctl --system call org.freedesktop.NetworkManager /org/freedesktop/NetworkManager org.freedesktop.NetworkManager ActivateConnection ooo "$p" / / >/dev/null; }; '

    function activate(uuid: string) {
        Quickshell.execDetached(["sh", "-c", _activate + 'activate "$1"', "sh", uuid]);
    }

    function deactivate(uuid: string) {
        Quickshell.execDetached(["nmcli", "connection", "down", "uuid", uuid]);
    }

    // Adds and connects a WPA-Enterprise network: PEAP with MSCHAPv2 or TTLS with PAP.
    // Other setups (certificates, TLS) go through the connection editor.
    function connectEnterprise(ssid: string, eap: string, identity: string, password: string) {
        const script = 'u=$(cat /proc/sys/kernel/random/uuid) && nmcli connection add type wifi con-name "$1" ssid "$1" connection.uuid "$u" '
            + 'wifi-sec.key-mgmt wpa-eap 802-1x.eap "$2" 802-1x.phase2-auth "$3" 802-1x.identity "$4" 802-1x.password "$5" >/dev/null && activate "$u"';
        Quickshell.execDetached(["sh", "-c", _activate + script, "sh", ssid, eap, eap === "ttls" ? "pap" : "mschapv2", identity, password]);
    }

    // nm-connection-editor, for everything the shell doesn't cover; spawned by niri for its environment
    function editConnections(uuid: string) {
        Quickshell.execDetached(["niri", "msg", "action", "spawn", "--", "nm-connection-editor"].concat(uuid ? ["--edit", uuid] : []));
    }

    Process {
        id: vpnList
        command: ["nmcli", "-t", "-f", "NAME,UUID,TYPE,STATE", "connection", "show"]
        stdout: StdioCollector {
            // Only the name can contain (escaped) colons
            onStreamFinished: root.vpns = text.split("\n").map(line => {
                const f = line.split(":");
                const state = f.pop(), type = f.pop(), uuid = f.pop();
                return { name: f.join(":").replace(/\\(.)/g, "$1"), uuid, type, state };
            }).filter(c => c.type === "vpn" || c.type === "wireguard")
        }
    }

    // Any change NetworkManager reports triggers a debounced refresh
    Process {
        running: root.watchVpn
        command: ["nmcli", "monitor"]
        stdout: SplitParser {
            onRead: vpnRefresh.restart()
        }
    }

    Timer {
        id: vpnRefresh
        interval: 200
        onTriggered: {
            if (vpnList.running)
                restart();
            else
                vpnList.running = true;
        }
    }
}
