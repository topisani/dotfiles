pragma Singleton
import QtQuick
import Quickshell
import Niri 0.1

Niri {
    id: niri

    // Quickshell screen of the niri-focused output, falling back to the first screen.
    readonly property ShellScreen focusedScreen: screenFor(focusedOutputName) ?? Quickshell.screens[0] ?? null

    // Quickshell screen for a niri output name, or null.
    function screenFor(name: string): ShellScreen {
        return Quickshell.screens.find(s => s.name === name) ?? null;
    }

    // Niri Output for a Quickshell screen, or null. Reactive in bindings.
    function outputFor(screen: ShellScreen): Output {
        outputs.count; // re-evaluate bindings when outputs come and go
        return screen ? outputs.findByName(screen.name) : null;
    }

    Component.onCompleted: connect()

    onConnected: console.log("Connected to niri")
    onErrorOccurred: function (error) {
        console.error("Niri error:", error);
    }
}
