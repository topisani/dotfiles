pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.utils

// Compact select: shows the current entry, opens a list on click.
Item {
    id: root

    // Display strings; `currentIndex` indexes into them.
    property var model: []
    property int currentIndex: -1
    signal activated(int index)

    implicitWidth: 200
    implicitHeight: 30
    enabled: model.length > 0
    opacity: enabled ? 1 : 0.5

    Rectangle {
        anchors.fill: parent
        radius: Config.theme.radius
        color: mouse.containsMouse ? Config.theme.color.hover : Config.theme.color.inactive
        border.width: Config.theme.borderWidth
        border.color: popup.opened ? Config.theme.color.active : Config.theme.color.border

        Behavior on color {
            ColorAnimation {
                duration: Config.theme.animationDuration
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Config.cc.compactPadding
            anchors.rightMargin: Config.cc.compactPadding
            Text {
                Layout.fillWidth: true
                text: root.model[root.currentIndex] ?? ""
                elide: Text.ElideRight
                color: Config.theme.color.text
                font: Config.cc.fontSmall
            }
            Text {
                text: "▾"
                color: Config.theme.color.textMuted
                font: Config.cc.fontSmall
            }
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: popup.opened ? popup.close() : popup.open()
        }
    }

    Popup {
        id: popup
        y: root.height + 2
        width: root.width
        height: Math.min(list.contentHeight + 2 * padding, 300)
        padding: Config.theme.borderWidth

        background: Rectangle {
            radius: Config.theme.radius
            color: Config.theme.color.surface
            border.width: Config.theme.borderWidth
            border.color: Config.theme.color.border
        }

        contentItem: ListView {
            id: list
            clip: true
            model: root.model
            boundsBehavior: Flickable.StopAtBounds
            currentIndex: root.currentIndex

            delegate: Rectangle {
                id: entry
                required property int index
                required property var modelData
                width: ListView.view.width
                height: 26
                color: entryMouse.containsMouse ? Config.theme.color.hover
                     : index === root.currentIndex ? Config.theme.color.inactive : "transparent"

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Config.cc.compactPadding
                    text: entry.modelData
                    color: entry.index === root.currentIndex ? Config.theme.color.active : Config.theme.color.text
                    font: Config.cc.fontSmall
                }

                MouseArea {
                    id: entryMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: {
                        popup.close();
                        if (entry.index !== root.currentIndex)
                            root.activated(entry.index);
                    }
                }
            }
        }
    }
}
