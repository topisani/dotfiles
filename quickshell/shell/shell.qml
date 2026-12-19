//@ pragma UseQApplication

pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.bar
import qs.modules.osd
import qs.modules.controlcenter
import qs.modules.common
import qs.modules.notifications
import qs.modules.lock
import qs.modules.polkit
import qs.modules.bluetooth
import qs.modules.network
import qs.modules.keyring
import qs.modules.displays
import qs.modules.launcher
import qs.services

ShellRoot {
    id: root
    signal showPopup(anchor: Item, widget: var, props: var)
    signal popupClosed()
    property bool barHidden: false
    property alias ccOpen: cc.shouldShow
    // Starts the drives service (automounting) at startup rather than on first use
    readonly property bool automount: Drives.automount
    // Restores persisted inhibitors at startup.
    readonly property bool stayAwake: StayAwake.idle || StayAwake.sleep
    readonly property bool nightLight: NightLight.enabled
    // Detects displays early, so brightness sliders are ready on the first open
    readonly property int brightnessDisplays: Brightness.displays.length

    BarPopupWindow {
        id: barPopup
        onPopupOpenChanged: {
            if (!popupOpen) root.popupClosed();
        }
        Connections {
            target: root
            function onShowPopup(anchor, widget, props) {
                barPopup.showPopup(anchor, widget, props);
            }
        }
    }

    Variants {
        model: Quickshell.screens

        LazyLoader {
            active: true
            required property var modelData;
            Bar {
                id: bar
                size: Config.bar.size
                color: Config.theme.color.background
                hidden: root.barHidden
                screen: modelData
                ccOpen: root.ccOpen && cc.screen === modelData
                onShowPopup: (anchor, widget, properties) => {
                    root.showPopup(anchor, widget, properties);
                }

                onSetCcOpen: (open) => {
                    if (open) cc.screen = modelData;
                    root.ccOpen = open
                }

                Connections {
                    target: root
                    function onPopupClosed() {
                        bar.popupOpen = false;
                    }
                }
            }
        }
    }

    ControlCenter {
        id: cc
        onShouldShowChanged: {
            Notifications.showPopups = !cc.shouldShow
        }
    }

    Osd {}

    Lock {}

    PolkitDialog {}

    BluetoothAgent {}

    SecretAgent {}

    KeyringPrompt {}

    DisplaySettings {}

    Mirrors {}

    Launcher {
        id: launcher
    }

    NotificationPopup {
        id: notificationPopup
    }

    // Fast path for keybinds: one command per line, skipping the ~100ms startup of the
    // quickshell binary that `quickshell ipc` needs.
    SocketServer {
        active: true
        path: Quickshell.env("XDG_RUNTIME_DIR") + (Quickshell.env("QS_NESTED") ? "/quickshell-keys-nested.sock" : "/quickshell-keys.sock")
        handler: Socket {
            parser: SplitParser {
                onRead: line => {
                    const [cmd, arg] = line.split(" ");
                    switch (cmd) {
                    case "launcher":
                        launcher.toggle(arg);
                        break;
                    case "bar":
                        shellIpc.toggleBar();
                        break;
                    case "cc":
                        shellIpc.toggleCC();
                        break;
                    case "brightness":
                        Brightness.adjust(Number(arg) / 100);
                        Brightness.changed();
                        break;
                    }
                }
            }
        }
    }

    IpcHandler {
        id: shellIpc
        target: "shell"

        function toggleBar() {
            root.barHidden = !root.barHidden
        }

        function toggleCC() {
            if (!root.ccOpen) cc.screen = Niri.focusedScreen;
            root.ccOpen = !root.ccOpen
        }

        // Opens the control center with a tile's menu: "network", "bluetooth", "drives" or "tray:<id>"
        function openCCMenu(panel: string) {
            cc.screen = Niri.focusedScreen;
            root.ccOpen = true;
            cc.panel = panel;
        }
    }
}
