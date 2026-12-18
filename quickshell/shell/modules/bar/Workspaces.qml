import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.services
import Niri 0.1 as N

Rectangle {
    id: root

    // Niri output (connector) name to show workspaces for; empty shows all.
    property string output

    color: Config.theme.color.background
    width: rowLayout.implicitWidth

    Rectangle {
        anchors {
            leftMargin: 10
            rightMargin: 10
        }

        RowLayout {
            id: rowLayout
            anchors {
                verticalCenter: parent.verticalCenter
            }
            spacing: 5

            Repeater {
                model: N.WorkspaceFilterModel {
                    sourceModel: Niri.workspaces
                    output: root.output
                }

                MouseArea {
                    implicitWidth: Config.workspaces.icon.scale * Config.theme.widget.size
                    implicitHeight: Config.workspaces.icon.scale * Config.theme.widget.size
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Niri.focusWorkspaceById(model.id)
                    Rectangle {
                        anchors.centerIn: parent
                        property bool hasWindows: model.activeWindowId != 0
                        visible: hasWindows || index < 11
                        width: Config.workspaces.icon.scale * Config.theme.widget.size * (hasWindows ? 1 : 0.5)
                        height: width
                        radius: Config.workspaces.icon.scale * Config.theme.widget.size * Config.workspaces.icon.radius
                        color: model.isActive ? Config.theme.color.active : Config.workspaces.inactiveColor
                    }
                }
            }
        }
    }
}
