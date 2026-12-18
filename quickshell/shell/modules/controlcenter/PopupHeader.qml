import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

// Title block for popups and dialogs: icon badge, title and a one-line status.
RowLayout {
    id: root
    property string icon
    property string title
    property string subtitle
    // Tints the icon badge, e.g. to show an active or alert state
    property color accent: Config.theme.color.inactive
    // Bigger, for dialogs
    property bool large: false

    Layout.fillWidth: true
    spacing: large ? Config.cc.padding : Config.cc.compactPadding

    Rectangle {
        visible: root.icon !== ""
        implicitWidth: root.large ? 36 : 28
        implicitHeight: root.large ? 36 : 28
        radius: Config.theme.radius
        color: root.accent

        SystemIcon {
            anchors.centerIn: parent
            size: root.large ? 20 : 16
            source: root.icon
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0

        Text {
            Layout.fillWidth: true
            text: root.title
            elide: Text.ElideRight
            color: Config.theme.color.text
            font: root.large ? Config.cc.fontTitle : Config.cc.fontHeading
        }
        Text {
            Layout.fillWidth: true
            visible: root.subtitle !== ""
            text: root.subtitle
            elide: Text.ElideRight
            color: Config.theme.color.textMuted
            font: Config.cc.fontSmall
        }
    }
}
