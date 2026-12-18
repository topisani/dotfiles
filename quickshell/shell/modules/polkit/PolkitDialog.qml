pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Polkit
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.controlcenter
import qs.services as Services

// Polkit authentication agent. Replaces polkit-mate-authentication-agent; only one
// agent can be registered per session.
Scope {
    id: root

    // Not in nested test sessions (run.sh nested): they share the login session with the real shell.
    // Overridable so the dialog can be previewed with a mock agent
    property var agent: agentLoader.item

    LazyLoader {
        id: agentLoader
        active: !Quickshell.env("QS_NESTED")

        PolkitAgent {
            onIsRegisteredChanged: console.info("Polkit agent registered:", isRegistered)
        }
    }

    LazyLoader {
        active: root.agent?.isActive ?? false

        PanelWindow {
            id: window
            readonly property var flow: root.agent?.flow ?? null
            screen: Services.Niri.focusedScreen

            function submit() {
                if (!flow?.isResponseRequired)
                    return;
                flow.submit(input.text);
                input.text = "";
            }

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-polkit"
            exclusionMode: ExclusionMode.Ignore
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            color: Config.theme.color.scrim

            Connections {
                target: root.agent
                function onFlowChanged() {
                    input.text = "";
                }
            }

            Rectangle {
                anchors.centerIn: parent
                implicitWidth: 460
                implicitHeight: content.implicitHeight + 2 * content.anchors.margins
                color: Config.theme.color.surface
                radius: Config.theme.radiusLarge
                border.width: Config.cc.borderWidth
                border.color: window.flow?.failed ? Config.cc.borderColorUrgent : Config.cc.borderColor

                ColumnLayout {
                    id: content
                    anchors.fill: parent
                    anchors.margins: Config.popup.padding + 4
                    spacing: Config.popup.spacing

                    PopupHeader {
                        large: true
                        icon: window.flow?.iconName || "dialog-password"
                        title: "Authentication required"
                        subtitle: window.flow?.actionId ?? ""
                        accent: window.flow?.failed ? Config.theme.color.errorMuted : Config.theme.color.inactive
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.topMargin: Config.popup.spacing
                        text: window.flow?.message ?? ""
                        wrapMode: Text.Wrap
                        color: Config.theme.color.text
                        font: Config.cc.font
                    }

                    // Usually a single identity (yourself, or root); offer a choice otherwise.
                    Flow {
                        Layout.fillWidth: true
                        spacing: Config.popup.spacing
                        visible: (window.flow?.identities.length ?? 0) > 1

                        Repeater {
                            model: window.flow?.identities ?? []
                            CCButton {
                                required property var modelData
                                text: modelData.displayName
                                icon: modelData.isGroup ? "system-users" : "user-identity"
                                compact: true
                                state: window.flow?.selectedIdentity === modelData
                                onClicked: if (window.flow) window.flow.selectedIdentity = modelData
                            }
                        }
                    }

                    SectionHeader {
                        Layout.topMargin: Config.popup.spacing
                        text: {
                            const id = window.flow?.selectedIdentity;
                            const prompt = (window.flow?.inputPrompt || "Password").replace(/:\s*$/, "");
                            return id ? `${prompt} for ${id.displayName}` : prompt;
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: Config.cc.compactIconSize + 2 * Config.cc.compactPadding
                        radius: Config.theme.radius
                        color: Config.theme.color.background2
                        border.width: Config.cc.borderWidth
                        border.color: input.activeFocus ? Config.theme.color.active : Config.cc.borderColor

                        TextInput {
                            id: input
                            anchors.fill: parent
                            anchors.leftMargin: Config.cc.padding
                            anchors.rightMargin: Config.cc.padding
                            verticalAlignment: TextInput.AlignVCenter
                            focus: true
                            clip: true
                            readOnly: !window.flow?.isResponseRequired
                            echoMode: window.flow?.responseVisible ? TextInput.Normal : TextInput.Password
                            color: Config.theme.color.text
                            font: Config.cc.font
                            onAccepted: window.submit()
                            Keys.onEscapePressed: window.flow?.cancelAuthenticationRequest()
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        readonly property string supplementary: window.flow?.supplementaryMessage ?? ""
                        visible: text !== ""
                        text: supplementary || (window.flow?.failed ? "Authentication failed, try again" : "")
                        wrapMode: Text.Wrap
                        color: window.flow?.supplementaryIsError || (!supplementary && window.flow?.failed) ? Config.theme.color.error : Config.theme.color.textMuted
                        font: Config.cc.fontSmall
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignRight
                        Layout.topMargin: Config.popup.spacing
                        spacing: Config.popup.spacing
                        CCButton {
                            text: "Cancel"
                            compact: true
                            onClicked: window.flow?.cancelAuthenticationRequest()
                        }
                        CCButton {
                            text: window.flow?.isResponseRequired ? "Authenticate" : "Authenticating…"
                            compact: true
                            state: true
                            onClicked: window.submit()
                        }
                    }
                }
            }
        }
    }
}
