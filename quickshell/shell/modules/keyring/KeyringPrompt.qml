pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.modules.common
import qs.modules.controlcenter
import qs.services as Services

// Password prompts from the Secret Service (oo7, gnome-keyring), ssh-askpass and the like,
// replacing gcr-prompter. scripts/keyring-prompter.py owns the prompter D-Bus names and forwards
// prompts here as JSON lines; answers go back on its stdin. If this shell isn't running, the
// names are free and gcr-prompter, if installed, takes over.
Scope {
    id: root

    // Pending prompts, oldest first: { id, kind: "password"|"confirm", title, message, description,
    // warning, passwordNew, choiceLabel, choiceChosen, continueLabel, cancelLabel }
    property var requests: []
    readonly property var request: requests[0] ?? null

    function respond(accept: bool, password: string, choice: bool) {
        if (!request)
            return;
        prompter.write(JSON.stringify({ id: request.id, accept, password, choice }) + "\n");
        requests = requests.slice(1);
    }

    Process {
        id: prompter
        // Nested test sessions share the session bus with the real shell
        running: !Quickshell.env("QS_NESTED")
        command: ["python3", Quickshell.shellPath("scripts/keyring-prompter.py")]
        stdinEnabled: true

        stdout: SplitParser {
            onRead: line => {
                let msg;
                try {
                    msg = JSON.parse(line);
                } catch (e) {
                    return console.warn("keyring-prompter:", line);
                }
                if (msg.type === "ready")
                    console.info("Keyring prompter owns", msg.name);
                else if (msg.type === "cancel")
                    root.requests = root.requests.filter(r => r.id !== msg.id);
                else if (msg.type === "prompt")
                    root.requests = root.requests.concat([msg]);
            }
        }
        stderr: SplitParser {
            onRead: line => console.warn("keyring-prompter:", line)
        }
        onExited: {
            root.requests = [];
            if (!Quickshell.env("QS_NESTED"))
                restart.start();
        }
    }

    Timer {
        id: restart
        interval: 5000
        onTriggered: prompter.running = true
    }

    LazyLoader {
        active: root.request !== null

        PanelWindow {
            id: window
            readonly property var request: root.request
            readonly property bool password: request?.kind === "password"
            readonly property bool fresh: password && request?.passwordNew
            readonly property bool mismatch: fresh && confirm.text !== "" && confirm.text !== input.text
            readonly property bool valid: !password || (input.text !== "" && (!fresh || confirm.text === input.text))
            readonly property int strength: {
                const t = input.text;
                if (t === "")
                    return 0;
                const classes = [/[a-z]/, /[A-Z]/, /[0-9]/, /[^a-zA-Z0-9]/].filter(r => r.test(t)).length;
                return Math.min(4, Math.floor(t.length / 4) + classes - 1);
            }
            screen: Services.Niri.focusedScreen

            function accept() {
                if (valid)
                    root.respond(true, input.text, choice.checked);
            }
            function cancel() {
                root.respond(false, "", choice.checked);
            }

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-keyring"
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
                implicitWidth: 440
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
                        icon: window.password ? "dialog-password-symbolic" : "dialog-question-symbolic"
                        title: window.request?.title || window.request?.message || "Authentication"
                        // The title is often the question itself; show the message under it only if they differ
                        subtitle: window.request?.title ? (window.request?.message ?? "") : ""
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.topMargin: Config.popup.spacing
                        visible: text !== ""
                        text: window.request?.description ?? ""
                        wrapMode: Text.Wrap
                        color: Config.theme.color.text
                        font: Config.cc.font
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: text !== ""
                        text: window.request?.warning ?? ""
                        wrapMode: Text.Wrap
                        color: Config.theme.color.warning
                        font: Config.cc.font
                    }

                    CCTextField {
                        id: input
                        Layout.fillWidth: true
                        Layout.topMargin: Config.popup.spacing
                        visible: window.password
                        focus: true
                        echoMode: TextInput.Password
                        placeholderText: window.fresh ? "New password" : "Password"
                        onAccepted: window.fresh ? confirm.forceActiveFocus() : window.accept()
                        Keys.onEscapePressed: window.cancel()
                    }

                    // Strength of a new password
                    RowLayout {
                        Layout.fillWidth: true
                        visible: window.fresh
                        spacing: 4

                        Repeater {
                            model: 4

                            Rectangle {
                                required property int index
                                Layout.fillWidth: true
                                implicitHeight: 3
                                radius: 2
                                color: index < window.strength
                                    ? (window.strength < 2 ? Config.theme.color.error : window.strength < 3 ? Config.theme.color.warning : Config.theme.color.ok)
                                    : Config.theme.color.inactive
                            }
                        }
                    }

                    CCTextField {
                        id: confirm
                        Layout.fillWidth: true
                        visible: window.fresh
                        echoMode: TextInput.Password
                        placeholderText: "Confirm password"
                        onAccepted: window.accept()
                        Keys.onEscapePressed: window.cancel()
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: window.mismatch
                        text: "The passwords don't match."
                        color: Config.theme.color.error
                        font: Config.cc.font
                    }

                    RowLayout {
                        id: choice
                        Layout.fillWidth: true
                        Layout.topMargin: Config.popup.spacing
                        visible: (window.request?.choiceLabel ?? "") !== ""
                        spacing: Config.popup.spacing
                        property bool checked: window.request?.choiceChosen ?? false

                        CCSwitch {
                            checked: choice.checked
                            onToggled: choice.checked = !choice.checked
                        }
                        Text {
                            Layout.fillWidth: true
                            text: window.request?.choiceLabel ?? ""
                            wrapMode: Text.Wrap
                            color: Config.theme.color.text
                            font: Config.cc.font
                        }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignRight
                        Layout.topMargin: Config.popup.spacing
                        spacing: Config.popup.spacing

                        CCButton {
                            text: window.request?.cancelLabel || "Cancel"
                            compact: true
                            onClicked: window.cancel()
                        }
                        CCButton {
                            text: window.request?.continueLabel || (window.fresh ? "Set password" : window.password ? "Unlock" : "OK")
                            compact: true
                            state: window.valid
                            opacity: window.valid ? 1 : 0.5
                            onClicked: window.accept()
                        }
                    }
                }
            }
        }
    }
}
