import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.controlcenter

// Create a virtual (headless) output, e.g. for streaming or VNC.
RowLayout {
    id: root
    signal createRequested(string name, int width, int height, int refresh)

    spacing: 6

    Text {
        text: "New virtual output"
        color: Config.theme.color.textMuted
        font: Config.cc.fontSmall
        Layout.rightMargin: Config.theme.spacing
    }

    NumberField {
        id: name
        implicitWidth: 150
        placeholder: "name (optional)"
        validator: RegularExpressionValidator {
            regularExpression: /[A-Za-z0-9_-]*/
        }
    }
    NumberField {
        id: w
        value: 1920
    }
    Text {
        text: "×"
        color: Config.theme.color.textMuted
        font: Config.cc.fontSmall
    }
    NumberField {
        id: h
        value: 1080
    }
    Text {
        text: "@"
        color: Config.theme.color.textMuted
        font: Config.cc.fontSmall
    }
    NumberField {
        id: r
        implicitWidth: 50
        to: 1000
        value: 60
    }
    Item {
        Layout.fillWidth: true
    }
    CCButton {
        compact: true
        text: "Create"
        icon: "list-add"
        iconSize: 16
        onClicked: root.createRequested(name.text, +w.text || 1920, +h.text || 1080, +r.text || 60)
    }
}
