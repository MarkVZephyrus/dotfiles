import QtQuick
import Quickshell
import Quickshell.Io

// Equivalent of a Waybar "custom" module: runs a command every `interval` ms
// and exposes the trimmed stdout as `text`.
Item {
    id: root

    property var command: []
    property int interval: 1000
    property string text: ""

    function refresh() {
        if (!proc.running) proc.running = true;
    }

    // Fire-and-forget command (click/scroll actions), then re-poll shortly after.
    function run(cmd) {
        Quickshell.execDetached(cmd);
        settle.restart();
    }

    Process {
        id: proc
        command: root.command
        stdout: StdioCollector {
            onStreamFinished: root.text = this.text.trim()
        }
    }

    Timer {
        interval: root.interval
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Timer {
        id: settle
        interval: 150
        onTriggered: root.refresh()
    }
}
