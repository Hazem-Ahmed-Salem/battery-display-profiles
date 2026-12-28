pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "DisplayModel.js" as DisplayModel

// Flashes a numbered badge, connector name, model label, and mode on each
// active monitor so physical screens match the LayoutMap tile numbers.
Item {
    id: root

    property var displays: []
    property var monitorNumbers: ({})
    property bool showing: false
    property color foreground: Commons.Color.foreground
    property color accent: Commons.Color.accent
    property string fontFamily: Style.font.family

    function flash() {
        root.showing = true
        hideTimer.restart()
    }

    function hide() {
        hideTimer.stop()
        root.showing = false
    }

    // One-shot non-repeating auto-hide timer for the Identify overlay.
    Timer {
        id: hideTimer
        interval: 2600
        repeat: false
        onTriggered: root.showing = false
    }

    readonly property var activeScreens: {
        if (!root.showing) return []
        var list = []
        var screens = Quickshell.screens
        for (let i = 0; i < screens.length; i++) {
            let s = screens[i]
            if (s && s.name && s.name !== "FALLBACK" && s.width > 0 && s.height > 0) {
                list.push(s)
            }
        }
        return list
    }

    Variants {
        model: root.activeScreens

        PanelWindow {
            id: win
            required property var modelData

            readonly property var info: {
                var list = root.displays || []
                for (let i = 0; i < list.length; i++) {
                    if (list[i] && list[i].name === win.modelData.name) return list[i]
                }
                return null
            }
            readonly property int screenNum: {
                var map = root.monitorNumbers || {}
                var n = Number(map[win.modelData.name])
                return (isFinite(n) && n > 0) ? n : 0
            }
            readonly property string modelLabel: win.info ? DisplayModel.displayTitle(win.info, "Built-in Display") : ""
            readonly property string modeLabel: win.info
                ? (win.info.width + " × " + win.info.height + " @ " + DisplayModel.formatRefreshRate(win.info.refreshRate))
                : ""

            screen: modelData
            visible: true
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "hazem-display-identify"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region {}
            implicitWidth: card.width
            implicitHeight: card.height

            Rectangle {
                id: card
                width: Math.max(Style.space(230), cardRow.implicitWidth + Style.space(36))
                height: Style.space(104)
                radius: Style.cornerRadius
                color: Qt.rgba(0.05, 0.06, 0.09, 0.92)
                border.width: Math.max(2, Style.space(2))
                border.color: root.accent
                opacity: root.showing ? 1 : 0
                scale: root.showing ? 1 : 0.96

                Behavior on opacity {
                    NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
                }
                Behavior on scale {
                    NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
                }

                Row {
                    id: cardRow
                    anchors.centerIn: parent
                    spacing: Style.space(16)

                    Rectangle {
                        visible: win.screenNum > 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: Style.space(52)
                        height: Style.space(52)
                        radius: Style.cornerRadius > 0 ? Style.space(6) : 0
                        color: root.accent

                        Text {
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: String(win.screenNum)
                            color: Commons.Color.background
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.displayLarge
                            font.bold: true
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Style.space(3)

                        Text {
                            textFormat: Text.PlainText
                            text: win.modelData.name
                            color: "white"
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.heading
                            font.bold: true
                        }

                        Text {
                            visible: win.modelLabel !== ""
                            textFormat: Text.PlainText
                            text: win.modelLabel
                            color: Qt.rgba(1, 1, 1, 0.78)
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.bodySmall
                        }

                        Text {
                            visible: win.modeLabel !== ""
                            textFormat: Text.PlainText
                            text: win.modeLabel
                            color: Qt.rgba(1, 1, 1, 0.65)
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                        }
                    }
                }
            }
        }
    }
}
