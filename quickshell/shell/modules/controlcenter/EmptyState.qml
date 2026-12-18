import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

// Placeholder shown when a list has nothing to show.
ColumnLayout {
    id: root
    property string icon
    property string text

    spacing: Config.popup.spacing
    opacity: 0.6

    SystemIcon {
        Layout.alignment: Qt.AlignHCenter
        visible: root.icon !== ""
        size: 32
        source: root.icon
    }
    Text {
        Layout.alignment: Qt.AlignHCenter
        text: root.text
        color: Config.theme.color.textMuted
        font: Config.cc.fontSmall
    }
}
