import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.utils
import qs.modules.common.widgets

// Selectable list row for networks and devices: icon, name and status, optional trailing
// icons, and extra content (actions, inputs) shown below while selected.
Rectangle {
    id: root
    property string icon
    property string text
    property string detail
    // Connected/in use: highlights the icon badge and name
    property bool active: false
    property bool selected: false
    property bool busy: false
    property list<string> trailingIcons
    default property alias content: extra.data
    signal clicked

    Layout.fillWidth: true
    implicitHeight: column.implicitHeight + 2 * vpad
    // Vertical padding that makes a plain row Config.cc.rowHeight tall
    readonly property real vpad: (Config.cc.rowHeight - 24) / 2
    radius: Config.theme.radius
    color: selected ? Config.theme.color.surfaceRaised : area.containsMouse ? Config.theme.color.hover : ColorUtils.transparentize(Config.theme.color.surfaceRaised, 1)

    Behavior on color {
        ColorAnimation {
            duration: Config.theme.animationDuration
        }
    }

    MouseArea {
        id: area
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: header.implicitHeight + 2 * root.vpad
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }

    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.leftMargin: root.vpad
        anchors.rightMargin: Config.cc.compactPadding
        anchors.topMargin: root.vpad
        anchors.bottomMargin: root.vpad
        spacing: Config.cc.compactPadding

        RowLayout {
            id: header
            Layout.fillWidth: true
            spacing: Config.cc.compactPadding

            Rectangle {
                implicitWidth: 24
                implicitHeight: 24
                radius: Config.theme.radius
                color: root.active ? Config.theme.color.active : Config.theme.color.inactive

                SystemIcon {
                    anchors.centerIn: parent
                    size: 16
                    source: root.icon
                }

                SequentialAnimation on opacity {
                    running: root.busy
                    loops: Animation.Infinite
                    alwaysRunToEnd: true
                    NumberAnimation { to: 0.4; duration: 500 }
                    NumberAnimation { to: 1; duration: 500 }
                }
            }

            Text {
                Layout.fillWidth: true
                text: root.text
                elide: Text.ElideRight
                color: Config.theme.color.text
                font: Config.cc.fontSmall
            }
            Text {
                Layout.maximumWidth: root.width / 2
                visible: root.detail !== ""
                text: root.detail
                elide: Text.ElideRight
                color: root.active ? Config.theme.color.active : Config.theme.color.textMuted
                font: Config.cc.fontSmall
            }

            Repeater {
                model: root.trailingIcons
                SystemIcon {
                    required property string modelData
                    size: 14
                    source: modelData
                    opacity: 0.7
                }
            }
        }

        ColumnLayout {
            id: extra
            Layout.fillWidth: true
            visible: root.selected && children.length > 0
            spacing: Config.cc.compactPadding
        }
    }
}
