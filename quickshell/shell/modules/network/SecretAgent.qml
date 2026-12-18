pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.modules.common
import qs.modules.controlcenter
import qs.services as Services

// NetworkManager secret agent, replacing nm-applet's: asks for Wi-Fi, 802.1x and VPN
// secrets. scripts/nm-secret-agent.py registers with NetworkManager and forwards requests
// here as JSON lines; answers go back on its stdin.
Scope {
    id: root

    // Pending requests, oldest first: { id, type, connection, title, message, fields: [{ key, label, secret, value }] }
    property var requests: []
    readonly property var request: requests[0] ?? null

    function respond(accept: bool, values: var) {
        if (!request)
            return;
        agent.write(JSON.stringify({ id: request.id, accept, values }) + "\n");
        requests = requests.slice(1);
    }

    Process {
        id: agent
        // Not in nested test sessions, which share NetworkManager with the real shell, unless
        // pointed at a mock on the session bus.
        readonly property bool wanted: !Quickshell.env("QS_NESTED") || Quickshell.env("NM_AGENT_BUS") === "session"
        running: wanted
        command: ["python3", Quickshell.shellPath("scripts/nm-secret-agent.py")]
        stdinEnabled: true

        stdout: SplitParser {
            onRead: line => {
                let msg;
                try {
                    msg = JSON.parse(line);
                } catch (e) {
                    return console.warn("nm-secret-agent:", line);
                }
                if (msg.type === "ready")
                    console.info("NetworkManager secret agent registered");
                else if (msg.type === "cancel")
                    root.requests = root.requests.filter(r => r.id !== msg.id);
                else
                    root.requests = root.requests.concat([msg]);
            }
        }
        stderr: SplitParser {
            onRead: line => console.warn("nm-secret-agent:", line)
        }
        onExited: {
            root.requests = [];
            if (wanted)
                restart.start();
        }
    }

    Timer {
        id: restart
        interval: 5000
        onTriggered: agent.running = true
    }

    LazyLoader {
        active: root.request !== null

        PanelWindow {
            id: window
            readonly property var request: root.request
            screen: Services.Niri.focusedScreen

            function accept() {
                const values = {};
                for (let i = 0; i < fields.count; i++) {
                    const f = fields.itemAt(i);
                    values[f.modelData.key] = f.text;
                }
                root.respond(true, values);
            }

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-network"
            exclusionMode: ExclusionMode.Ignore
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            color: Config.theme.color.scrim

            Rectangle {
                anchors.centerIn: parent
                implicitWidth: 420
                implicitHeight: content.implicitHeight + 2 * content.anchors.margins
                color: Config.theme.color.surface
                radius: Config.theme.radiusLarge
                border.width: Config.cc.borderWidth
                border.color: Config.cc.borderColor

                ColumnLayout {
                    id: content
                    anchors.fill: parent
                    anchors.margins: Config.popup.padding + 4
                    spacing: Config.popup.spacing

                    PopupHeader {
                        large: true
                        icon: window.request?.type === "vpn" ? "network-vpn-symbolic"
                            : window.request?.type === "other" ? "dialog-password" : "network-wireless-symbolic"
                        title: window.request?.title ?? ""
                        subtitle: window.request?.connection ?? ""
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.topMargin: Config.popup.spacing
                        visible: text !== ""
                        text: window.request?.message ?? ""
                        wrapMode: Text.Wrap
                        color: Config.theme.color.text
                        font: Config.cc.font
                    }

                    Repeater {
                        id: fields
                        model: window.request?.fields ?? []

                        ColumnLayout {
                            id: fieldItem
                            required property var modelData
                            required property int index
                            readonly property alias text: input.text
                            Layout.fillWidth: true
                            Layout.topMargin: Config.popup.spacing
                            spacing: Config.popup.spacing

                            SectionHeader {
                                text: fieldItem.modelData.label.replace(/:\s*$/, "")
                            }
                            CCTextField {
                                id: input
                                Layout.fillWidth: true
                                text: fieldItem.modelData.value
                                echoMode: fieldItem.modelData.secret ? TextInput.Password : TextInput.Normal
                                focus: fieldItem.index === 0
                                onAccepted: {
                                    const next = fields.itemAt(fieldItem.index + 1);
                                    if (next)
                                        next.forceInput();
                                    else
                                        window.accept();
                                }
                                Keys.onEscapePressed: root.respond(false, {})
                            }

                            function forceInput() {
                                input.forceActiveFocus();
                            }
                        }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignRight
                        Layout.topMargin: Config.popup.spacing
                        spacing: Config.popup.spacing

                        CCButton {
                            text: "Cancel"
                            compact: true
                            onClicked: root.respond(false, {})
                        }
                        CCButton {
                            text: "Connect"
                            compact: true
                            state: true
                            onClicked: window.accept()
                        }
                    }
                }
            }
        }
    }
}
