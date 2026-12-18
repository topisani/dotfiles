pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import qs.modules.common

// Session lock. Locked over IPC (see bin/lockscreen):
//   qs ipc call lock lock       - lock immediately
//   qs ipc call lock lockIdle   - lock with a grace period where any input unlocks
//   qs ipc call lock isLocked   - true once the compositor confirms all outputs are covered
Scope {
    id: root

    readonly property bool locked: sessionLock.locked
    property bool graceActive: false
    property int graceRemaining: 0
    property string password: ""
    readonly property bool authenticating: pam.active
    property string message: ""
    property bool failed: false

    function lock(grace: bool) {
        if (sessionLock.locked) {
            // A hard lock (e.g. before suspend) cancels a pending grace period.
            if (!grace)
                graceActive = false;
            return;
        }
        password = "";
        message = "";
        failed = false;
        graceRemaining = Config.lock.graceSeconds;
        graceActive = grace && graceRemaining > 0;
        sessionLock.locked = true;
    }

    function unlock() {
        if (pam.active)
            pam.abort();
        graceActive = false;
        password = "";
        sessionLock.locked = false;
    }

    function submit() {
        if (graceActive) {
            unlock();
            return;
        }
        if (password === "" || pam.active)
            return;
        failed = false;
        message = "";
        pam.start();
    }

    WlSessionLock {
        id: sessionLock

        LockSurface {
            lock: root
        }
    }

    PamContext {
        id: pam
        configDirectory: "pam"
        config: "password.conf"

        onPamMessage: {
            if (responseRequired)
                respond(root.password);
            else if (messageIsError)
                root.message = message;
        }

        onCompleted: result => {
            root.password = "";
            if (result === PamResult.Success) {
                root.unlock();
            } else {
                root.failed = true;
                root.message = result === PamResult.Failed ? "Incorrect password" : "Authentication error";
            }
        }
    }

    Timer {
        running: root.graceActive
        interval: 1000
        repeat: true
        onTriggered: {
            root.graceRemaining -= 1;
            if (root.graceRemaining <= 0)
                root.graceActive = false;
        }
    }

    // A fresh monitor starts out active, so require one idle period before treating
    // activity as the user coming back. This filters out input that raced the lock.
    IdleMonitor {
        property bool sawIdle: false
        enabled: root.graceActive
        timeout: 1
        respectInhibitors: false
        onEnabledChanged: sawIdle = false
        onIsIdleChanged: {
            if (isIdle)
                sawIdle = true;
            else if (sawIdle && root.graceActive)
                root.unlock();
        }
    }

    IpcHandler {
        target: "lock"

        function lock(): void {
            root.lock(false);
        }

        function lockIdle(): void {
            root.lock(true);
        }

        function isLocked(): bool {
            return sessionLock.secure;
        }
    }
}
