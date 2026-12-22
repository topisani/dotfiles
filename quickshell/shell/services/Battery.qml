pragma Singleton

import Quickshell
import Quickshell.Services.UPower
import QtQuick
import Quickshell.Io
import qs.services
import qs.modules.common

Singleton {
    id: root
    property bool available: UPower.displayDevice.isLaptopBattery
    property var chargeState: UPower.displayDevice.state
    property bool isCharging: chargeState == UPowerDeviceState.Charging
    property bool isPluggedIn: isCharging || chargeState == UPowerDeviceState.PendingCharge
    property real percentage: UPower.displayDevice?.percentage ?? 1
    readonly property bool allowAutomaticSuspend: Config.battery.automaticSuspend

    property bool isLow: available && (percentage <= Config.battery.low / 100)
    property bool isCritical: available && (percentage <= Config.battery.critical / 100)
    property bool isSuspending: available && (percentage <= Config.battery.suspend / 100)

    property bool isLowAndNotCharging: isLow && !isCharging
    property bool isCriticalAndNotCharging: isCritical && !isCharging
    property bool isSuspendingAndNotCharging: allowAutomaticSuspend && isSuspending && !isCharging

    property real energyRate: UPower.displayDevice.changeRate
    property real timeToEmpty: UPower.displayDevice.timeToEmpty
    property real timeToFull: UPower.displayDevice.timeToFull

    // Low/critical battery notification, via our own notification server. Replaced in place as the
    // level changes, and closed again when charging starts.
    // 0 = none, 1 = low, 2 = critical
    readonly property int warnLevel: !available ? 0 : isCriticalAndNotCharging ? 2 : isLowAndNotCharging ? 1 : 0
    property int _notifId: 0
    property int _notifLevel: 0

    onWarnLevelChanged: syncNotification()
    Component.onCompleted: syncNotification()

    function syncNotification() {
        if (warnLevel === _notifLevel || notifier.running)
            return;
        _notifLevel = warnLevel;
        if (warnLevel === 0) {
            if (_notifId)
                execDetachedBus(["CloseNotification", "u", String(_notifId)]);
            _notifId = 0;
            return;
        }
        const critical = warnLevel === 2;
        const pct = Math.round(percentage * 100);
        notifier.command = ["busctl", "--user", "--json=short", "call", "org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "Notify", "susssasa{sv}i",
            "Battery", String(_notifId), iconSource, critical ? "Battery critically low" : "Battery low", `${pct}% remaining. ${critical ? "Please charge!" : "Consider plugging in your device."}`,
            "0", "2", "urgency", "y", critical ? "2" : "1", "transient", "b", "true", "0"];
        notifier.running = true;
    }

    function execDetachedBus(args: var) {
        Quickshell.execDetached(["busctl", "--user", "call", "org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications", ...args]);
    }

    Process {
        id: notifier
        stdout: StdioCollector {
            id: notifierOut
        }
        onExited: code => {
            if (code === 0) {
                try {
                    root._notifId = JSON.parse(notifierOut.text).data[0];
                } catch (e) {}
            }
            // The level may have changed while we were busy
            root.syncNotification();
        }
    }

    // Charge limit (stop charging at 80%), through UPower's charge threshold support.
    property bool chargeLimitSupported: false
    property bool chargeLimit: false
    property bool chargeLimitBusy: false

    function setChargeLimit(enabled: bool) {
        if (!chargeLimitSupported || chargeLimitBusy)
            return;
        chargeLimitBusy = true;
        limitSet.command = ["sh", "-c", 'p=$(busctl --system --json=short call org.freedesktop.UPower /org/freedesktop/UPower org.freedesktop.UPower EnumerateDevices | grep -o "/[^\\"]*battery_[^\\"]*" | head -n1); busctl --system call org.freedesktop.UPower "$p" org.freedesktop.UPower.Device EnableChargeThreshold b "$1"', "sh", enabled ? "true" : "false"];
        limitSet.running = true;
    }

    function refreshChargeLimit() {
        limitGet.running = true;
    }

    Process {
        id: limitGet
        running: true
        command: ["sh", "-c", 'p=$(busctl --system --json=short call org.freedesktop.UPower /org/freedesktop/UPower org.freedesktop.UPower EnumerateDevices | grep -o "/[^\\"]*battery_[^\\"]*" | head -n1); [ -n "$p" ] || exit 1; for k in ChargeThresholdSupported ChargeThresholdEnabled; do busctl --system --json=short get-property org.freedesktop.UPower "$p" org.freedesktop.UPower.Device $k || exit 1; done']
        stdout: StdioCollector {
            id: limitOut
        }
        onExited: code => {
            if (code !== 0) {
                root.chargeLimitSupported = false;
                root.chargeLimit = false;
                return;
            }
            const [supported, enabled] = limitOut.text.trim().split("\n").map(l => JSON.parse(l).data);
            root.chargeLimitSupported = supported;
            root.chargeLimit = enabled;
        }
    }

    Process {
        id: limitSet
        onExited: {
            root.chargeLimitBusy = false;
            root.refreshChargeLimit();
        }
    }

    // onIsSuspendingAndNotChargingChanged: {
    //     if (available && isSuspendingAndNotCharging) {
    //         Quickshell.execDetached(["sh", "-c", `systemctl suspend || loginctl suspend`]);
    //     }
    // }
    
    readonly property string iconSource: (() =>{
        return UPower.displayDevice.iconName
                            
        // return `battery-0${Math.round(percentage * 10)}0-${isCharging ? "-charging" : ""}`
    })()
}
