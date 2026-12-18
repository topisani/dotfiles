pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.services as Services

// Per-monitor brightness and night light, and the night light temperature.
ColumnLayout {
    id: root
    spacing: Config.cc.spacing

    readonly property var nightLight: Services.NightLight

    PopupHeader {
        icon: "monitor-symbolic"
        title: "Displays"
        subtitle: root.nightLight.enabled ? `Night light · ${root.nightLight.temperature}K` : "Night light off"

        CCSwitch {
            checked: root.nightLight.enabled
            onToggled: root.nightLight.setEnabled(!checked)
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2

        Repeater {
            model: Quickshell.screens

            RowLayout {
                id: output
                required property ShellScreen modelData
                readonly property string name: modelData.name
                readonly property var display: Services.Brightness.available.find(d => d.name === name) ?? null
                readonly property bool tinted: !root.nightLight.excluded.includes(name)
                spacing: Config.popup.spacing

                CCButton {
                    compact: true
                    Layout.preferredWidth: Config.cc.rowHeight
                    Layout.preferredHeight: Config.cc.rowHeight
                    icon: output.tinted ? "redshift-status-on-symbolic" : "redshift-status-off-symbolic"
                    state: output.tinted && root.nightLight.enabled
                    onClicked: root.nightLight.setOutputEnabled(output.name, !output.tinted)
                }

                CCSlider {
                    Layout.fillWidth: true
                    size: Config.cc.rowHeight
                    disabled: output.display === null
                    text: output.name
                    rightText: output.display ? `${Math.round(output.display.value * 100)}%` : "No control"
                    value: output.display?.value ?? 0
                    onMoved: output.display?.set(value)
                }
            }
        }
    }

    CCSlider {
        Layout.fillWidth: true
        size: Config.cc.rowHeight
        readonly property int range: root.nightLight.maxTemperature - root.nightLight.minTemperature
        disabled: !root.nightLight.enabled
        text: "Night light temperature"
        rightText: `${root.nightLight.temperature}K`
        // Left is warm
        value: (root.nightLight.temperature - root.nightLight.minTemperature) / range
        onMoved: root.nightLight.setTemperature(Math.round((root.nightLight.minTemperature + value * range) / 100) * 100)
    }
}
