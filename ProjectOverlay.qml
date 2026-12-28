pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell.Wayland
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// Full-screen Win+P style display projection picker. Triggered by IPC
// `project` (e.g. Super+P) or from the Layout tab. Uses Omarchy's OverlayWindow
// so the surface maps cleanly onto the focused output at the right scale.
Item {
    id: ov

    property bool opened: false
    property string current: "single"
    property string side: "right"
    property bool canSwitch: false
    property color foreground: Commons.Color.foreground
    property color accent: Commons.Color.accent
    property string fontFamily: Style.font.family

    signal chosen(string mode, string side)

    readonly property var modes: ["extend", "mirror", "internal", "external"]
    property int index: 0
    property string pendingSide: "right"
    property bool cycled: false

    readonly property int idleMs: 10000
    property real remaining: 1

    function touch() {
        if (!ov.opened) return
        idleTimer.restart()
        countdown.restart()
    }

    // One-shot non-repeating auto-close timer when the overlay is open and idle.
    Timer {
        id: idleTimer
        interval: ov.idleMs
        repeat: false
        onTriggered: ov.close()
    }

    NumberAnimation {
        id: countdown
        target: ov
        property: "remaining"
        from: 1
        to: 0
        duration: ov.idleMs
    }

    function usable(i) {
        return ov.canSwitch || ov.modes[i] === "internal"
    }

    function open() {
        var at = ov.modes.indexOf(ov.current)
        ov.index = at >= 0 ? at : (ov.canSwitch ? 0 : 2)
        ov.pendingSide = ov.side
        ov.cycled = false
        ov.opened = true
        ov.touch()
    }

    function close() {
        ov.opened = false
        ov.cycled = false
        idleTimer.stop()
        countdown.stop()
    }

    function toggle() {
        if (ov.opened) ov.close()
        else ov.open()
    }

    function press() {
        if (!ov.opened) {
            ov.open()
            return
        }
        ov.step(1)
        ov.cycled = true
    }

    function commit() {
        if (ov.opened) ov.apply()
    }

    function step(dir) {
        ov.touch()
        for (let n = 1; n <= ov.modes.length; n++) {
            let i = (ov.index + dir * n + ov.modes.length * 4) % ov.modes.length
            if (ov.usable(i)) {
                ov.index = i
                return
            }
        }
    }

    function apply() {
        var mode = ov.modes[ov.index]
        ov.close()
        if (!ov.usable(ov.index)) return
        if (mode !== ov.current || mode === "extend") {
            ov.chosen(mode, ov.pendingSide)
        }
    }

    function nextSide() {
        ov.touch()
        var order = ["right", "down", "left", "up"]
        ov.pendingSide = order[(order.indexOf(ov.pendingSide) + 1) % order.length]
    }

    Loader {
        id: overlayLoader
        active: ov.opened
        sourceComponent: Component {
            OverlayWindow {
                id: win
                shown: true
                shownLayer: WlrLayer.Overlay
                shownKeyboardFocus: WlrKeyboardFocus.Exclusive
                WlrLayershell.namespace: "hazem-display-project"

                Item {
                    id: backdrop
                    anchors.fill: parent
                    property bool ready: false
                    property bool gaveUp: false

                    // One-shot fallback scrim timer if ScreencopyView has no frame yet.
                    Timer {
                        running: !backdrop.ready
                        interval: 700
                        repeat: false
                        onTriggered: backdrop.gaveUp = true
                    }

                    ScreencopyView {
                        id: shot
                        anchors.fill: parent
                        captureSource: win.targetScreen || win.screen
                        live: false
                        paintCursor: false
                        onHasContentChanged: if (hasContent) backdrop.ready = true
                    }

                    MultiEffect {
                        anchors.fill: parent
                        source: shot
                        autoPaddingEnabled: false
                        blurEnabled: true
                        blur: 1.0
                        blurMax: 64
                        blurMultiplier: 1.4
                        brightness: -0.1
                        saturation: -0.15
                        opacity: backdrop.ready ? 1 : 0
                        Behavior on opacity {
                            NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: Qt.rgba(0.03, 0.04, 0.07, 0.5)
                        opacity: backdrop.ready ? 1 : 0
                        Behavior on opacity {
                            NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: Qt.rgba(0.02, 0.02, 0.04, 0.86)
                        opacity: (backdrop.gaveUp && !backdrop.ready) ? 1 : 0
                        Behavior on opacity {
                            NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: ov.close()
                        onPositionChanged: ov.touch()
                    }
                }

                Item {
                    id: keys
                    anchors.fill: parent
                    focus: true
                    Component.onCompleted: Qt.callLater(function() { keys.forceActiveFocus() })

                    Keys.onPressed: function(e) {
                        ov.touch()
                        switch (e.key) {
                        case Qt.Key_Escape:
                            ov.close()
                            break
                        case Qt.Key_P:
                        case Qt.Key_Tab:
                        case Qt.Key_Right:
                        case Qt.Key_Down:
                        case Qt.Key_L:
                        case Qt.Key_J:
                            ov.step(e.key === Qt.Key_P && (e.modifiers & Qt.ShiftModifier) ? -1 : 1)
                            if (e.key === Qt.Key_P) ov.cycled = true
                            break
                        case Qt.Key_Backtab:
                        case Qt.Key_Left:
                        case Qt.Key_Up:
                        case Qt.Key_H:
                        case Qt.Key_K:
                            ov.step(-1)
                            break
                        case Qt.Key_S:
                            ov.nextSide()
                            break
                        case Qt.Key_Return:
                        case Qt.Key_Enter:
                        case Qt.Key_Space:
                            ov.apply()
                            break
                        case Qt.Key_1:
                        case Qt.Key_2:
                        case Qt.Key_3:
                        case Qt.Key_4:
                            let i = e.key - Qt.Key_1
                            if (ov.usable(i)) ov.index = i
                            break
                        default:
                            return
                        }
                        e.accepted = true
                    }

                    Keys.onReleased: function(e) {
                        if (!ov.cycled) return
                        if (e.key === Qt.Key_Super_L || e.key === Qt.Key_Super_R || e.key === Qt.Key_Meta) {
                            ov.apply()
                            e.accepted = true
                        }
                    }

                    Column {
                        anchors.centerIn: parent
                        width: Math.min(parent.width * 0.88, Style.space(940))
                        spacing: Style.space(18)

                        Column {
                            width: parent.width
                            spacing: Style.space(4)

                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                textFormat: Text.PlainText
                                text: "PROJECT"
                                color: Qt.rgba(1, 1, 1, 0.6)
                                font.family: ov.fontFamily
                                font.pixelSize: Style.font.caption
                                font.bold: true
                                font.letterSpacing: 3
                            }

                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                textFormat: Text.PlainText
                                text: ov.canSwitch ? "Choose how to use your screens" : "Connect a second screen to see more options"
                                color: "white"
                                font.family: ov.fontFamily
                                font.pixelSize: Style.font.heading
                                font.bold: true
                            }
                        }

                        LayoutCards {
                            width: parent.width
                            big: true
                            canSwitch: ov.canSwitch
                            current: ov.current
                            side: ov.pendingSide
                            sideHighlight: ov.modes[ov.index] === "extend"
                            cursorIndex: ov.index
                            foreground: "white"
                            accent: ov.accent
                            fontFamily: ov.fontFamily
                            onCardHovered: ov.touch()
                            onSideHovered: ov.touch()
                            onLayoutChosen: function(mode) {
                                ov.index = ov.modes.indexOf(mode)
                                ov.apply()
                            }
                            onSideChosen: function(s) {
                                ov.pendingSide = s
                                ov.index = 0
                            }
                        }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            textFormat: Text.PlainText
                            text: "Super+P or arrows to cycle  ·  Enter to apply  ·  S to switch side  ·  Esc to cancel"
                            color: Qt.rgba(1, 1, 1, 0.62)
                            font.family: ov.fontFamily
                            font.pixelSize: Style.font.bodySmall
                        }

                        Item {
                            width: parent.width
                            height: Math.max(2, Style.space(2))
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.min(parent.width, Style.space(260)) * ov.remaining
                                height: parent.height
                                color: Qt.rgba(1, 1, 1, 0.35)
                            }
                        }
                    }
                }
            }
        }
    }
}
