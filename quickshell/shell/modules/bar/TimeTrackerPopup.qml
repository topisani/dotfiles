pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.utils
import qs.modules.common.widgets
import qs.modules.controlcenter
import qs.services

ColumnLayout {
    id: root
    spacing: Config.popup.spacing

    signal itemTriggered

    readonly property real contentWidth: 440

    Component.onCompleted: TimeTracker.refresh()

    // New entry form
    property string selClient: TimeTracker.recent[0]?.clientKey ?? TimeTracker.clients[0]?.key ?? ""
    property string selProject: TimeTracker.recent[0]?.project ?? ""
    readonly property var selClientObj: TimeTracker.clients.find(c => c.key === selClient) ?? null
    readonly property var projectOptions: {
        const c = selClientObj;
        if (!c || !c.projects.length) return [];
        const opts = c.projects.map(p => ({ key: p.key, label: p.label }));
        if (c.price !== null) opts.push({ key: "default", label: "Default" });
        return opts;
    }
    readonly property real logHours: TimeTracker.parseHours(hoursField.text)

    function selectClient(key: string) {
        selClient = key;
        selProject = projectOptions[0]?.key ?? "";
    }

    function submit(hours: real) {
        if (!selClient) return;
        TimeTracker.track(selClient, projectOptions.length ? selProject : "", descField.text, hours);
        descField.clear();
        hoursField.clear();
    }

    component Heading: Text {
        Layout.topMargin: Config.popup.padding
        color: Config.theme.color.textMuted
        font: Config.cc.fontLabel
    }

    component RowButton: Rectangle {
        id: btn
        property string icon
        property string text
        property string detail
        property bool active
        signal clicked

        Layout.preferredWidth: root.contentWidth
        implicitHeight: Config.cc.compactIconSize + 2 * Config.cc.compactPadding
        radius: Config.cc.radius
        color: ColorUtils.mix(Config.theme.color.inactive, Config.theme.color.active, active ? (1 - 0.25 * area.containsMouse) : 0.25 * area.containsMouse)

        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            onClicked: btn.clicked()
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Config.cc.compactPadding
            anchors.rightMargin: Config.cc.compactPadding
            spacing: Config.cc.compactPadding
            SystemIcon {
                source: btn.icon
                size: Config.cc.compactIconSize
            }
            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                color: Config.theme.color.text
                font: Config.cc.font
                text: btn.text
            }
            Text {
                visible: btn.detail !== ""
                color: Config.theme.color.textMuted
                font: Config.cc.fontSmall
                text: btn.detail
            }
        }
    }

    component Chip: Rectangle {
        id: chip
        property string text
        property bool active
        signal clicked

        implicitWidth: label.implicitWidth + 16
        implicitHeight: 26
        radius: Config.cc.radius
        color: ColorUtils.mix(Config.theme.color.inactive, Config.theme.color.active, active ? (1 - 0.25 * area.containsMouse) : 0.25 * area.containsMouse)

        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            onClicked: chip.clicked()
        }
        Text {
            id: label
            anchors.centerIn: parent
            color: Config.theme.color.text
            font: Config.cc.fontSmall
            text: chip.text
        }
    }

    component Field: CCTextField {}

    // Status

    PopupHeader {
        Layout.preferredWidth: root.contentWidth
        icon: TimeTracker.running ? "chronometer-start-symbolic" : "chronometer-symbolic"
        title: TimeTracker.running ? TimeTracker.label(TimeTracker.running) : "No timer running"
        subtitle: (TimeTracker.running ? TimeTracker.formatHours(TimeTracker.runningHours) + " running · " : "") + "today " + TimeTracker.formatHours(TimeTracker.todayHours)
        accent: TimeTracker.running ? Config.theme.color.active : Config.theme.color.inactive
    }

    RowButton {
        visible: TimeTracker.running !== null
        icon: "media-playback-stop-symbolic"
        text: "Stop"
        onClicked: TimeTracker.stop()
    }

    // New entry

    Heading { text: "New" }

    Flow {
        Layout.preferredWidth: root.contentWidth
        spacing: 4
        Repeater {
            model: TimeTracker.clients
            delegate: Chip {
                required property var modelData
                text: modelData.key
                active: root.selClient === modelData.key
                onClicked: root.selectClient(modelData.key)
            }
        }
    }

    Flow {
        Layout.preferredWidth: root.contentWidth
        visible: root.projectOptions.length > 0
        spacing: 4
        Repeater {
            model: root.projectOptions
            delegate: Chip {
                required property var modelData
                text: modelData.label
                active: root.selProject === modelData.key
                onClicked: root.selProject = modelData.key
            }
        }
    }

    RowLayout {
        Layout.preferredWidth: root.contentWidth
        spacing: 4
        Field {
            id: descField
            Layout.fillWidth: true
            placeholderText: "Description"
            onAccepted: root.submit(root.logHours > 0 ? root.logHours : 0)
        }
        Field {
            id: hoursField
            Layout.preferredWidth: 70
            placeholderText: "hours"
            onAccepted: root.submit(root.logHours > 0 ? root.logHours : 0)
        }
    }

    RowLayout {
        Layout.preferredWidth: root.contentWidth
        spacing: 4
        RowButton {
            Layout.preferredWidth: -1
            Layout.fillWidth: true
            icon: "chronometer-start-symbolic"
            text: "Start timer"
            onClicked: root.submit(0)
        }
        RowButton {
            Layout.preferredWidth: -1
            Layout.fillWidth: true
            opacity: root.logHours > 0 ? 1 : 0.5
            icon: "list-add-symbolic"
            text: root.logHours > 0 ? "Log " + TimeTracker.formatHours(root.logHours) : "Log hours"
            onClicked: if (root.logHours > 0) root.submit(root.logHours)
        }
    }

    // Quick start

    Heading {
        visible: TimeTracker.tasks.length > 0
        text: "Tasks"
    }

    Repeater {
        model: TimeTracker.tasks
        delegate: RowButton {
            required property var modelData
            icon: "chronometer-start-symbolic"
            text: modelData.name
            detail: modelData.remaining !== null ? TimeTracker.shortHours(modelData.remaining) + " left" : ""
            active: TimeTracker.running?.task?.id === modelData.id
            onClicked: TimeTracker.startTask(modelData)
        }
    }

    Heading {
        visible: TimeTracker.recent.length > 0
        text: "Recent"
    }

    Repeater {
        model: TimeTracker.recent
        delegate: RowButton {
            required property var modelData
            icon: "chronometer-start-symbolic"
            text: TimeTracker.label(modelData)
            onClicked: TimeTracker.resume(modelData)
        }
    }

    // Unbilled

    Heading {
        visible: TimeTracker.unbilled.length > 0
        text: "Unbilled"
    }

    Repeater {
        model: TimeTracker.unbilled
        delegate: RowLayout {
            id: unbilledRow
            required property var modelData
            Layout.preferredWidth: root.contentWidth
            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                color: Config.theme.color.text
                font: Config.cc.font
                text: unbilledRow.modelData.companyName
            }
            Text {
                color: Config.theme.color.textMuted
                font: Config.cc.font
                text: TimeTracker.shortHours(unbilledRow.modelData.hours) + "  "
                    + Math.round(unbilledRow.modelData.amount).toLocaleString(Qt.locale(), "f", 0) + " " + unbilledRow.modelData.currency
            }
        }
    }

    RowButton {
        Layout.topMargin: 4
        icon: "internet-web-browser-symbolic"
        text: "Open in browser"
        onClicked: {
            root.itemTriggered();
            TimeTracker.openBrowser();
        }
    }
}
