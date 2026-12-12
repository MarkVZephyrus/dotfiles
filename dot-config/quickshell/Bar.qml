import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.SystemTray
import Quickshell.Widgets

PanelWindow {
    id: bar

    required property var modelData
    screen: modelData

    anchors { top: true; left: true; right: true }
    implicitHeight: 36
    color: "transparent"

    // "layer": "bottom"
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "quickshell-bar"

    // ── State ───────────────────────────────────────────────
    property string submap: ""
    property string layoutName: "en"

    readonly property var workspaces:
        Hyprland.workspaces.values.filter(w => w.id > 0).sort((a, b) => a.id - b.id)

    // media
    readonly property var player: {
        const ps = Mpris.players.values;
        return ps.find(p => p.isPlaying) ?? ps[0] ?? null;
    }
    readonly property bool mediaActive:
        player !== null && player.playbackState !== MprisPlaybackState.Stopped

    // audio
    readonly property var sink: Pipewire.defaultAudioSink
    PwObjectTracker { objects: bar.sink ? [bar.sink] : [] }

    // battery
    readonly property var bat: UPower.displayDevice
    readonly property real batPct: bat.energyCapacity > 0
        ? Math.round(bat.energy / bat.energyCapacity * 100) : 0
    readonly property bool batCharging: bat.state === UPowerDeviceState.Charging
    readonly property bool batFull: bat.state === UPowerDeviceState.FullyCharged

    readonly property var batIcons: ["󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂"]

    // ── Helpers ─────────────────────────────────────────────
    function cut(s, n) {
        s = s ?? "";
        return s.length > n ? s.slice(0, n - 1) + "…" : s;
    }
    function mmss(sec) {
        sec = Math.max(0, Math.floor(sec));
        return String(Math.floor(sec / 60)).padStart(2, "0") + ":" + String(sec % 60).padStart(2, "0");
    }
    function hm(sec) {
        const m = Math.round(sec / 60);
        return Math.floor(m / 60) + ":" + String(m % 60).padStart(2, "0");
    }
    function batText() {
        if (bar.batFull) return "󱟢 " + bar.batPct + "%";
        const icon = bar.batIcons[Math.min(8, Math.floor(bar.batPct / 100 * 8.99))];
        const w = Math.abs(bar.bat.changeRate).toFixed(1);
        if (bar.batCharging) return icon + " 󱐋 " + bar.batPct + "% · " + w + "W";
        let s = icon + " " + bar.batPct + "% · " + w + "W";
        if (bar.bat.timeToEmpty > 0) s += " · " + hm(bar.bat.timeToEmpty);
        return s;
    }
    function batColor() {
        if (bar.batCharging) return Theme.color4;
        if (bar.batFull) return Theme.color2;
        if (bar.batPct <= 10) return Theme.color1;
        if (bar.batPct <= 30) return Theme.color11;
        return Theme.color3;
    }

    // ── Hyprland events: submap + keyboard layout ───────────
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "submap") {
                bar.submap = event.data;
            } else if (event.name === "activelayout") {
                const n = event.data.split(",").slice(1).join(",").toLowerCase();
                bar.layoutName = n.includes("german") ? "de"
                               : n.includes("english") ? "en"
                               : n.slice(0, 2);
            }
        }
    }

    // keep player position ticking
    Timer {
        running: bar.player !== null && bar.player.isPlaying
        interval: 1000
        repeat: true
        onTriggered: bar.player.positionChanged()
    }

    SystemClock { id: clock; precision: SystemClock.Seconds }

    // ── Custom script modules ───────────────────────────────
    ExecText {
        id: powerExec
        command: ["sh", "-c", "~/.config/scripts/polybar/power.sh"]
        interval: 1000
    }
    ExecText {
        id: kdeExec
        command: ["sh", "-c", "~/.config/scripts/polybar/kdeconnect.sh"]
        interval: 10000
    }
    ExecText {
        id: backlightExec
        command: ["sh", "-c", "brightnessctl -m | awk -F, '{print $4}'"]
        interval: 20000
    }

    // ════════════════════════════════════════════════════════
    // LEFT
    // ════════════════════════════════════════════════════════
    Row {
        id: left
        x: 8
        y: 4
        spacing: 4

        // media: icon + track + progress
        Row {
            visible: bar.player !== null
            spacing: 0

            Pill {
                text: bar.player === null ? ""
                    : bar.player.isPlaying ? "󰎈"
                    : bar.player.playbackState === MprisPlaybackState.Paused ? "󰌪" : "󰓛"
                textColor: Theme.color0
                color: Theme.color1
                leftRadius: 8
                rightRadius: 0
                onLeftClicked: bar.player?.togglePlaying()
            }
            Pill {
                visible: bar.mediaActive
                text: bar.player === null ? ""
                    : bar.cut(bar.player.trackArtist, 20) + " - " + bar.cut(bar.player.trackTitle, 20)
                color: Theme.bg
                leftRadius: 0
                rightRadius: 0
                onLeftClicked: bar.player?.togglePlaying()
            }
            Pill {
                visible: bar.mediaActive
                text: bar.player === null ? ""
                    : bar.mmss(bar.player.position) + "/" + bar.mmss(bar.player.length)
                textColor: Theme.color0
                color: Qt.alpha(Theme.color15, 0.5)
                border { width: 1; color: Theme.bg }
                leftRadius: 0
                rightRadius: 8
                onLeftClicked: bar.player?.previous()
                onRightClicked: bar.player?.next()
            }
        }

        // audio (wireplumber)
        Pill {
            text: !bar.sink?.audio ? "" :
                  bar.sink.audio.muted ? "󰝟"
                  : "󰕾 " + Math.round(bar.sink.audio.volume * 100) + "%"
            textColor: Theme.accent4
            color: Qt.alpha(Theme.accent1, 0.6)
            border { width: 1; color: Theme.accent4 }
            onLeftClicked: Quickshell.execDetached(["pavucontrol"])
            onMiddleClicked: if (bar.sink?.audio) bar.sink.audio.muted = !bar.sink.audio.muted
            onScrollUp: if (bar.sink?.audio) bar.sink.audio.volume = Math.min(1.5, bar.sink.audio.volume + 0.02)
            onScrollDown: if (bar.sink?.audio) bar.sink.audio.volume = Math.max(0, bar.sink.audio.volume - 0.02)
        }

        // power + kdeconnect + tray, joined
        Row {
            spacing: 0

            Pill {
                visible: powerExec.text !== ""
                text: powerExec.text
                textColor: Theme.accent2
                color: Qt.alpha(Theme.accent4, 0.7)
                border { width: 1; color: Theme.color7 }
                leftRadius: 8
                rightRadius: 0
                onLeftClicked: powerExec.run(["sh", "-c", "~/.config/scripts/polybar/power.sh next"])
            }
            Pill {
                visible: kdeExec.text !== ""
                text: kdeExec.text
                textColor: Theme.accent2
                color: Qt.alpha(Theme.accent4, 0.7)
                border { width: 1; color: Theme.color7 }
                padRight: 12
                leftRadius: 0
                rightRadius: 0
                onLeftClicked: Quickshell.execDetached(["kdeconnect-app"])
            }
            Rectangle {
                visible: SystemTray.items.values.length > 0
                height: Theme.pillHeight
                width: trayRow.implicitWidth + 16
                color: Qt.alpha(Theme.color8, 0.5)
                border { width: 1; color: Theme.color7 }
                topLeftRadius: 0
                bottomLeftRadius: 0
                topRightRadius: 10
                bottomRightRadius: 10

                Row {
                    id: trayRow
                    anchors.centerIn: parent
                    spacing: 10

                    Repeater {
                        model: SystemTray.items
                        delegate: MouseArea {
                            id: trayItem
                            required property var modelData
                            width: 14
                            height: 14
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            onClicked: m => {
                                if (m.button === Qt.LeftButton) modelData.activate();
                                else if (m.button === Qt.MiddleButton) modelData.secondaryActivate();
                                else if (modelData.hasMenu) {
                                    const p = trayItem.mapToItem(null, 0, trayItem.height);
                                    modelData.display(bar, p.x, p.y);
                                }
                            }
                            IconImage {
                                anchors.fill: parent
                                source: trayItem.modelData.icon
                            }
                        }
                    }
                }
            }
        }
    }

    // ════════════════════════════════════════════════════════
    // CENTER: workspaces
    // ════════════════════════════════════════════════════════
    Rectangle {
        id: wsPill
        anchors.horizontalCenter: parent.horizontalCenter
        y: 4
        height: Theme.pillHeight
        width: wsRow.implicitWidth + 14
        radius: 25
        color: Qt.alpha(Theme.bg, 0.7)
        border { width: 1; color: wsHover.hovered ? Theme.fg : "transparent" }
        Behavior on border.color { ColorAnimation { duration: 200 } }

        HoverHandler { id: wsHover }

        Row {
            id: wsRow
            anchors.centerIn: parent
            spacing: -5
            Repeater {
                model: bar.workspaces
                delegate: Item {
                    id: wsItem
                    required property var modelData
                    readonly property bool focused: modelData.focused
                    readonly property bool visibleOnly: modelData.active && !modelData.focused
                    readonly property bool urgent: modelData.urgent

                    width: glyph.implicitWidth + 12
                    height: Theme.pillHeight
                    opacity: wsMouse.containsMouse ? 0.5 : 1
                    Behavior on opacity { NumberAnimation { duration: 200 } }

                    Text {
                        id: glyph
                        anchors.centerIn: parent
                        text: wsItem.urgent ? "󰀨" : wsItem.visibleOnly ? "" : ""
                        font.family: Theme.font
                        font.pixelSize: (wsItem.focused || wsItem.urgent) ? 15
                                      : wsItem.visibleOnly ? 10 : 8
                        color: wsItem.urgent ? Theme.color1
                             : (wsItem.focused || wsItem.visibleOnly) ? Theme.color2
                             : Theme.color5
                        Behavior on font.pixelSize { NumberAnimation { duration: 200 } }
                        Behavior on color { ColorAnimation { duration: 200 } }
                    }
                    MouseArea {
                        id: wsMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: wsItem.modelData.activate()
                    }
                }
            }
        }
    }

    // ════════════════════════════════════════════════════════
    // RIGHT
    // ════════════════════════════════════════════════════════
    Row {
        id: right
        anchors.right: parent.right
        anchors.rightMargin: 8
        y: 4
        spacing: 4
        layoutDirection: Qt.LeftToRight

        // submap
        Pill {
            visible: bar.submap !== ""
            y: 2
            height: Theme.pillHeight - 2
            text: bar.submap
            fontSize: 15
            textColor: Theme.accent4
            color: Theme.color1
            border { width: 1; color: Theme.accent4 }
            leftRadius: 15
            rightRadius: 15
            padRight: 8
        }

        // keyboard layout
        Pill {
            text: "󰌌 " + bar.layoutName
            textColor: Theme.accent5
        }

        // backlight + battery, joined
        Row {
            spacing: 0

            Pill {
                text: "󰃠 " + backlightExec.text
                textColor: Theme.accent1
                color: Qt.alpha(Theme.accent7, 0.5)
                border { width: 1; color: Theme.bg }
                leftRadius: 8
                rightRadius: 0
                onScrollUp: backlightExec.run(["brightnessctl", "set", "1%+"])
                onScrollDown: backlightExec.run(["brightnessctl", "set", "1%-"])
            }
            Pill {
                visible: bar.bat.isPresent
                text: bar.batText()
                textColor: Theme.bg
                color: bar.batColor()
                border { width: 1; color: Theme.bg }
                leftRadius: 0
                rightRadius: 8
            }
        }

        // date + clock
        Row {
            spacing: 3

            Pill {
                text: Qt.formatDateTime(clock.date, "dd.MM.yyyy")
                textColor: Theme.accent4
                hoverTextColor: Theme.color8
                color: Theme.color5
                border { width: 1; color: Qt.alpha(Theme.bg, 0.7) }
                leftRadius: 8
                rightRadius: 0
            }
            Pill {
                text: Qt.formatDateTime(clock.date, "HH:mm:ss")
                textColor: Theme.color0
                hoverTextColor: Theme.color8
                color: Qt.alpha(Theme.color7, 0.9)
                border { width: 1; color: Qt.alpha(Theme.bg, 0.7) }
                leftRadius: 0
                rightRadius: 8
            }
        }

        // logo
        Pill {
            x: 0
            y: 0
            height: Theme.pillHeight - 2
            text: "󰣇"
            fontSize: 15
            textColor: Theme.bg
            color: "#1793d1"
            border { width: 1; color: Theme.bg }
            leftRadius: 30
            rightRadius: 30
            padLeft: 7
            padRight: 6
        }
    }
}
