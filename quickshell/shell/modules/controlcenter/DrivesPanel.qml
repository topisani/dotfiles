pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.services as Services

// Removable drives: mount, open, unlock and eject.
ColumnLayout {
    id: root
    spacing: Config.cc.spacing

    property var volumes: Services.Drives.volumes
    // Object path of the expanded row
    property string selected: ""

    PopupHeader {
        icon: "drive-removable-media-symbolic"
        title: "Drives"
        subtitle: {
            const mounted = root.volumes.filter(v => v.mountPoints.length > 0).length;
            const auto = Services.Drives.automount ? "automount on" : "automount off";
            return root.volumes.length === 0 ? `No drives · ${auto}` : mounted > 0 ? `${mounted} of ${root.volumes.length} mounted · ${auto}` : `${root.volumes.length} not mounted · ${auto}`;
        }

        CCSwitch {
            checked: Services.Drives.automount
            onToggled: Services.Drives.setAutomount(!checked)
        }
    }


    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2

        Repeater {
            // Matched by path, so a half-typed passphrase survives refreshes
            model: ScriptModel {
                values: root.volumes
                objectProp: "path"
            }

            ListRow {
                id: row
                required property var modelData
                // modelData keeps the first snapshot of a volume
                readonly property var volume: root.volumes.find(v => v.path === modelData.path) ?? modelData
                readonly property string mountPoint: volume.mountPoints[0] ?? ""
                property bool unlocking: false

                icon: volume.icon
                text: volume.name
                detail: [Services.Drives.formatSize(volume.size), volume.locked ? "Locked" : mountPoint || "Not mounted"].join(" · ")
                trailingIcons: volume.locked || volume.backingDevice ? [volume.locked ? "object-locked-symbolic" : "object-unlocked-symbolic"] : []
                active: mountPoint !== ""
                busy: unlocking
                selected: root.selected === volume.path
                onClicked: root.selected = selected ? "" : volume.path

                function unlock() {
                    if (passphrase.text === "")
                        return;
                    unlocking = true;
                    Services.Drives.unlock(volume, passphrase.text, () => row.unlocking = false);
                    passphrase.text = "";
                }

                RowLayout {
                    visible: row.volume.locked
                    Layout.fillWidth: true
                    spacing: Config.cc.compactPadding

                    CCTextField {
                        id: passphrase
                        Layout.fillWidth: true
                        placeholderText: "Passphrase"
                        echoMode: TextInput.Password
                        onVisibleChanged: if (visible) forceActiveFocus()
                        onAccepted: row.unlock()
                    }
                    CCButton {
                        compact: true
                        text: "Unlock"
                        onClicked: row.unlock()
                    }
                }

                RowLayout {
                    spacing: Config.cc.compactPadding

                    CCButton {
                        visible: row.mountPoint !== ""
                        compact: true
                        text: "Open"
                        onClicked: Services.Drives.open(row.mountPoint)
                    }
                    CCButton {
                        visible: !row.volume.locked
                        compact: true
                        text: row.mountPoint ? "Unmount" : "Mount"
                        onClicked: row.mountPoint ? Services.Drives.unmount(row.volume) : Services.Drives.mount(row.volume, false)
                    }
                    CCButton {
                        visible: row.volume.backingDevice !== "" && row.mountPoint === ""
                        compact: true
                        text: "Lock"
                        onClicked: Services.Drives.lock(row.volume)
                    }
                    CCButton {
                        visible: row.volume.canPowerOff || row.volume.ejectable
                        compact: true
                        text: "Eject"
                        onClicked: {
                            root.selected = "";
                            Services.Drives.eject(row.volume);
                        }
                    }
                }
            }
        }
    }
}
