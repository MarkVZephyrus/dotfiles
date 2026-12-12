//@ pragma UseQApplication
import Quickshell

Scope {
    readonly property var target: {
        const screens = Quickshell.screens;
        return screens.find(s => s.name === "HDMI-A-1")
            ?? screens.find(s => s.name.startsWith("eDP"))
            ?? screens[0]
            ?? null;
    }

    Variants {
        model: target ? [target] : []
        Bar {}
    }
}
