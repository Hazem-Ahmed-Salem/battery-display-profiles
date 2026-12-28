pragma ComponentBehavior: Bound
import QtQuick

import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "DisplayModel.js" as DisplayModel
import "ProfileModel.js" as ProfileModel

Column {
    id: root

    property bool active: false
    property color fg: Commons.Color.foreground
    property color dimFg: Qt.darker(fg, 1.4)
    property color selectedColor: Commons.Color.accent
    property string uiFontFamily: Style.font.family

    property string editingProfileKey: ""
    property var activeConfiguredMonitor: null
    property var activeLiveMonitor: null
    property var editModeList: []
    property int lowBatteryThreshold: ProfileModel.DEFAULT_LOW_BATTERY_THRESHOLD
    property var lowBatteryThresholdPresets: ProfileModel.LOW_BATTERY_THRESHOLD_PRESETS
    property var lowBatteryBrightnessCaps: ProfileModel.LOW_BATTERY_BRIGHTNESS_CAPS

    property bool cursorActive: false
    property string focusSection: ""
    property int selectedIndex: 0

    signal modeSelected(string mode)
    signal vrrSelected(var vrrValue)
    signal thresholdSelected(int percent)
    signal brightnessCapSelected(int capPercent)
    signal hoveredItem(string section, int index)
    signal cursorItemFocused(Item item)

    function currentEditedVrr() {
        var conf = root.activeConfiguredMonitor
        if (!conf) return null
        if (root.editingProfileKey === "ac") return ProfileModel.coerceVrr(conf.acVrr)
        if (root.editingProfileKey === "lowBattery") return ProfileModel.coerceVrr(conf.lowBatteryVrr)
        return ProfileModel.coerceVrr(conf.batteryVrr)
    }

    width: parent ? parent.width : 0
    visible: root.active
    spacing: Style.space(10)

    PanelSeparator {
        foreground: root.fg
    }

    PanelSectionHeader {
        text: "AVAILABLE MODES"
        foreground: root.fg
        fontFamily: root.uiFontFamily
    }

    Column {
        width: parent.width
        spacing: Style.space(4)

        Repeater {
            model: root.active ? root.editModeList : []

            delegate: CursorSurface {
                id: modeRow
                required property var modelData
                required property int index

                readonly property bool isSaved: {
                    if (!root.activeConfiguredMonitor) return false
                    if (root.editingProfileKey === "lowBattery") {
                        if (modelData === "__LOW_OFF__") {
                            return root.activeConfiguredMonitor.lowBatteryMode === ""
                        }
                        return root.activeConfiguredMonitor.lowBatteryMode !== "" &&
                            DisplayModel.modesEquivalent(modelData, root.activeConfiguredMonitor.lowBatteryMode)
                    }
                    var saved = root.editingProfileKey === "ac"
                        ? root.activeConfiguredMonitor.acMode
                        : root.activeConfiguredMonitor.batteryMode
                    return DisplayModel.modesEquivalent(modelData, saved)
                }

                width: parent.width
                implicitHeight: modeRowContent.implicitHeight + Style.space(14)
                foreground: root.fg
                bordered: true
                current: isSaved
                hasCursor: root.cursorActive && root.focusSection === "list" && root.selectedIndex === index
                onHasCursorChanged: if (hasCursor) root.cursorItemFocused(modeRow)

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.hoveredItem("list", modeRow.index)
                    onClicked: root.modeSelected(String(modeRow.modelData))
                }

                Item {
                    id: modeRowContent
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.space(12)
                    anchors.rightMargin: Style.space(12)
                    implicitHeight: Math.max(modeRowGlyph.implicitHeight, modeRowText.implicitHeight)

                    Text {
                        id: modeRowGlyph
                        textFormat: Text.PlainText
                        text: modeRow.isSaved ? "󰄬" : (modeRow.modelData === "__LOW_OFF__" ? "󰅖" : "󰍹")
                        color: modeRow.isSaved ? root.selectedColor : root.dimFg
                        font.family: root.uiFontFamily
                        font.pixelSize: Style.font.body
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        id: modeRowText
                        textFormat: Text.PlainText
                        text: modeRow.modelData === "__LOW_OFF__" ? "Same as Battery (off)" : DisplayModel.modeLabel(String(modeRow.modelData))
                        color: modeRow.isSaved ? root.selectedColor : root.fg
                        font.family: root.uiFontFamily
                        font.pixelSize: Style.font.body
                        font.bold: modeRow.isSaved
                        elide: Text.ElideRight
                        anchors.left: modeRowGlyph.right
                        anchors.leftMargin: Style.space(10)
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
        }
    }

    PanelSeparator {
        foreground: root.fg
    }

    Item {
        width: parent.width
        implicitHeight: Math.max(vrrHeader.implicitHeight, vrrMetaText.implicitHeight)

        PanelSectionHeader {
            id: vrrHeader
            text: "ADAPTIVE SYNC (VRR)"
            foreground: root.fg
            fontFamily: root.uiFontFamily
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            id: vrrMetaText
            textFormat: Text.PlainText
            text: {
                var hd = root.activeLiveMonitor ? root.activeLiveMonitor.hardwareDetails : null
                if (hd && hd.vrrCapable === false) return "Not supported"
                return ProfileModel.vrrLabel(root.currentEditedVrr())
            }
            color: root.dimFg
            font.family: root.uiFontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
            anchors.right: parent.right
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    Grid {
        id: vrrGrid
        width: parent.width
        columns: 3
        spacing: Style.spacing.xs

        readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

        Repeater {
            model: ProfileModel.VRR_OPTIONS

            Button {
                id: vrrPill
                required property var modelData
                required property int index

                width: vrrGrid.cellWidth
                text: modelData.label
                fontSize: Style.font.caption
                foreground: root.fg
                fontFamily: root.uiFontFamily
                horizontalPadding: Style.spacing.sm
                verticalPadding: Style.spacing.controlPaddingY
                bordered: true
                active: root.currentEditedVrr() === modelData.value
                hasCursor: root.cursorActive && root.focusSection === "vrr" && root.selectedIndex === index
                onHasCursorChanged: if (hasCursor) root.cursorItemFocused(vrrPill)
                onHovered: function(h) { if (h) root.hoveredItem("vrr", index) }
                onClicked: root.vrrSelected(modelData.value)
            }
        }
    }

    PanelSeparator {
        visible: root.editingProfileKey === "lowBattery"
        foreground: root.fg
    }

    Item {
        visible: root.editingProfileKey === "lowBattery"
        width: parent.width
        implicitHeight: Math.max(threshHeader.implicitHeight, threshValueText.implicitHeight)

        PanelSectionHeader {
            id: threshHeader
            text: "LOW-BATTERY THRESHOLD"
            foreground: root.fg
            fontFamily: root.uiFontFamily
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            id: threshValueText
            textFormat: Text.PlainText
            text: root.lowBatteryThreshold > 0 ? (root.lowBatteryThreshold + "%") : "Off"
            color: root.dimFg
            font.family: root.uiFontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
            anchors.right: parent.right
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    Grid {
        id: thresholdGrid
        visible: root.editingProfileKey === "lowBattery"
        width: parent.width
        columns: Math.max(1, root.lowBatteryThresholdPresets.length)
        spacing: Style.spacing.xs

        readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

        Repeater {
            model: root.lowBatteryThresholdPresets

            Button {
                id: threshPill
                required property int modelData
                required property int index

                width: thresholdGrid.cellWidth
                text: modelData + "%"
                fontSize: Style.font.caption
                foreground: root.fg
                fontFamily: root.uiFontFamily
                horizontalPadding: Style.spacing.sm
                verticalPadding: Style.spacing.controlPaddingY
                bordered: true
                active: root.lowBatteryThreshold === modelData
                hasCursor: root.cursorActive && root.focusSection === "threshold" && root.selectedIndex === index
                onHasCursorChanged: if (hasCursor) root.cursorItemFocused(threshPill)
                onHovered: function(h) { if (h) root.hoveredItem("threshold", index) }
                onClicked: root.thresholdSelected(modelData)
            }
        }
    }

    Item {
        visible: root.editingProfileKey === "lowBattery"
        width: parent.width
        implicitHeight: Math.max(capHeader.implicitHeight, capValueText.implicitHeight)

        PanelSectionHeader {
            id: capHeader
            text: "ECO BRIGHTNESS CAP"
            foreground: root.fg
            fontFamily: root.uiFontFamily
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            id: capValueText
            textFormat: Text.PlainText
            text: {
                var c = root.activeConfiguredMonitor ? ProfileModel.sanitizeBrightnessCap(root.activeConfiguredMonitor.lowBatteryBrightnessCap) : 0
                return c > 0 ? ("≤ " + c + "%") : "Off"
            }
            color: root.dimFg
            font.family: root.uiFontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
            anchors.right: parent.right
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    Grid {
        id: capGrid
        visible: root.editingProfileKey === "lowBattery"
        width: parent.width
        columns: Math.max(1, root.lowBatteryBrightnessCaps.length)
        spacing: Style.spacing.xs

        readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

        Repeater {
            model: root.lowBatteryBrightnessCaps

            Button {
                id: capPill
                required property int modelData
                required property int index

                width: capGrid.cellWidth
                text: modelData > 0 ? (modelData + "%") : "Off"
                fontSize: Style.font.caption
                foreground: root.fg
                fontFamily: root.uiFontFamily
                horizontalPadding: Style.spacing.sm
                verticalPadding: Style.spacing.controlPaddingY
                bordered: true
                active: (root.activeConfiguredMonitor
                    ? ProfileModel.sanitizeBrightnessCap(root.activeConfiguredMonitor.lowBatteryBrightnessCap)
                    : 0) === modelData
                hasCursor: root.cursorActive && root.focusSection === "brightnessCap" && root.selectedIndex === index
                onHasCursorChanged: if (hasCursor) root.cursorItemFocused(capPill)
                onHovered: function(h) { if (h) root.hoveredItem("brightnessCap", index) }
                onClicked: root.brightnessCapSelected(modelData)
            }
        }
    }
}
