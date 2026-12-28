pragma ComponentBehavior: Bound
import QtQuick

import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "ProfileModel.js" as ProfileModel
import "DimModel.js" as DimModel

Column {
    id: root

    property bool active: false
    property color fg: Commons.Color.foreground
    property color dimFg: Qt.darker(fg, 1.4)
    property color accentColor: Commons.Color.accent
    property string uiFontFamily: Style.font.family

    property bool showHzBadge: false
    property bool shortcutsOn: true
    property string switchFeedback: "off"
    property var feedbackOptions: [
        { value: "off", label: "Off" },
        { value: "osd", label: "OSD" },
        { value: "notification", label: "Notification" }
    ]
    property string fullscreenBoost: "off"
    property var fullscreenBoostVrr: 3
    property bool fullscreenBoostOnBattery: true
    property var boostOptions: ProfileModel.FULLSCREEN_BOOST_OPTIONS
    property string nightlightAuto: "off"
    property var nightlightOptions: ProfileModel.NIGHTLIGHT_AUTO_OPTIONS

    property bool cursorEdgeCrossing: false
    property bool verticalOrientationRules: true
    property bool verticalWallpaper: false
    property string verticalWallpaperFolder: ""
    property bool autoIdentifyOnOpen: false
    property bool inactiveDimEnabled: false
    property int inactiveDimMinutes: DimModel.DEFAULT_DIM_MINUTES
    property int inactiveDimLevel: DimModel.DEFAULT_DIM_LEVEL

    property bool cursorActive: false
    property string focusSection: ""
    property int selectedIndex: 0

    signal showHzBadgeToggled()
    signal barShortcutsToggled()
    signal switchFeedbackSelected(string mode)
    signal fullscreenBoostSelected(string mode)
    signal fullscreenBoostVrrSelected(var vrrValue)
    signal fullscreenBoostOnBatteryToggled()
    signal nightlightAutoSelected(string mode)
    signal cursorEdgeCrossingToggled()
    signal verticalOrientationRulesToggled()
    signal verticalWallpaperToggled()
    signal autoIdentifyOnOpenToggled()
    signal inactiveDimEnabledToggled()
    signal inactiveDimMinutesSelected(int minutes)
    signal inactiveDimLevelSelected(int level)
    signal hoveredItem(string section, int index)
    signal cursorItemFocused(Item item)

    width: parent ? parent.width : 0
    visible: root.active
    spacing: Style.space(12)

    PanelSeparator {
        foreground: root.fg
    }

    PanelSectionHeader {
        text: "BAR WIDGET"
        foreground: root.fg
        fontFamily: root.uiFontFamily
    }

    CursorSurface {
        id: hzBadgeRow
        width: parent.width
        implicitHeight: hzBadgeContent.implicitHeight + Style.space(14)
        foreground: root.fg
        accent: root.accentColor
        hasCursor: root.cursorActive && root.focusSection === "badge"
        onHasCursorChanged: if (hasCursor) root.cursorItemFocused(hzBadgeRow)

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.hoveredItem("badge", 0)
            onClicked: root.showHzBadgeToggled()
        }

        Item {
            id: hzBadgeContent
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: Math.max(hzBadgeLabels.implicitHeight, hzBadgeToggle.implicitHeight)

            Column {
                id: hzBadgeLabels
                anchors.left: parent.left
                anchors.right: hzBadgeToggle.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                    textFormat: Text.PlainText
                    text: "Show refresh rate badge"
                    color: root.fg
                    font.family: root.uiFontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                }

                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: "Display the active Hz next to the bar icon."
                    color: root.dimFg
                    font.family: root.uiFontFamily
                    font.pixelSize: Style.font.caption
                    wrapMode: Text.WordWrap
                }
            }

            ToggleSwitch {
                id: hzBadgeToggle
                checked: root.showHzBadge
                foreground: root.fg
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                onToggled: root.showHzBadgeToggled()
            }
        }
    }

    CursorSurface {
        id: shortcutsRow
        width: parent.width
        implicitHeight: shortcutsContent.implicitHeight + Style.space(14)
        foreground: root.fg
        accent: root.accentColor
        hasCursor: root.cursorActive && root.focusSection === "shortcuts"
        onHasCursorChanged: if (hasCursor) root.cursorItemFocused(shortcutsRow)

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.hoveredItem("shortcuts", 0)
            onClicked: root.barShortcutsToggled()
        }

        Item {
            id: shortcutsContent
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: Math.max(shortcutsLabels.implicitHeight, shortcutsToggle.implicitHeight)

            Column {
                id: shortcutsLabels
                anchors.left: parent.left
                anchors.right: shortcutsToggle.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                    textFormat: Text.PlainText
                    text: "Bar mouse shortcuts"
                    color: root.fg
                    font.family: root.uiFontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                }

                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: "Right-click toggles AC/Battery · Scroll steps Hz."
                    color: root.dimFg
                    font.family: root.uiFontFamily
                    font.pixelSize: Style.font.caption
                    wrapMode: Text.WordWrap
                }
            }

            ToggleSwitch {
                id: shortcutsToggle
                checked: root.shortcutsOn
                foreground: root.fg
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                onToggled: root.barShortcutsToggled()
            }
        }
    }

    PanelSeparator {
        foreground: root.fg
    }

    PanelSectionHeader {
        text: "POWER-SWITCH FEEDBACK"
        foreground: root.fg
        fontFamily: root.uiFontFamily
    }

    Grid {
        id: feedbackGrid
        width: parent.width
        columns: 3
        spacing: Style.spacing.xs
        readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

        Repeater {
            model: root.feedbackOptions

            delegate: Button {
                id: fbPill
                required property var modelData
                required property int index

                width: feedbackGrid.cellWidth
                text: modelData.label
                selected: root.switchFeedback === modelData.value
                foreground: root.fg
                accent: root.accentColor
                fontFamily: root.uiFontFamily
                fontSize: Style.font.bodySmall
                bordered: true
                hasCursor: root.cursorActive && root.focusSection === "feedback" && root.selectedIndex === index
                onHasCursorChanged: if (hasCursor) root.cursorItemFocused(fbPill)
                onHovered: function(h) { if (h) root.hoveredItem("feedback", index) }
                onClicked: root.switchFeedbackSelected(modelData.value)
            }
        }
    }

    Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "Automatic power switches use the selected style. Manual shortcuts and IPC show a brief OSD whenever feedback is not Off."
        color: root.dimFg
        font.family: root.uiFontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
    }

    PanelSeparator {
        foreground: root.fg
    }

    PanelSectionHeader {
        text: "FULLSCREEN & GAME BOOST"
        foreground: root.fg
        fontFamily: root.uiFontFamily
    }

    Grid {
        id: boostGrid
        width: parent.width
        columns: 3
        spacing: Style.spacing.xs
        readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

        Repeater {
            model: root.boostOptions

            delegate: Button {
                id: boostPill
                required property var modelData
                required property int index

                width: boostGrid.cellWidth
                text: modelData.label
                selected: root.fullscreenBoost === modelData.value
                foreground: root.fg
                accent: root.accentColor
                fontFamily: root.uiFontFamily
                fontSize: Style.font.caption
                bordered: true
                hasCursor: root.cursorActive && root.focusSection === "boost" && root.selectedIndex === index
                onHasCursorChanged: if (hasCursor) root.cursorItemFocused(boostPill)
                onHovered: function(h) { if (h) root.hoveredItem("boost", index) }
                onClicked: root.fullscreenBoostSelected(modelData.value)
            }
        }
    }

    Column {
        visible: root.fullscreenBoost !== "off"
        width: parent.width
        spacing: Style.space(8)

        Text {
            textFormat: Text.PlainText
            text: "Boost VRR mode"
            color: root.dimFg
            font.family: root.uiFontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
        }

        Grid {
            id: boostVrrGrid
            width: parent.width
            columns: 3
            spacing: Style.spacing.xs
            readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

            Repeater {
                model: ProfileModel.VRR_OPTIONS

                delegate: Button {
                    id: boostVrrPill
                    required property var modelData
                    required property int index

                    width: boostVrrGrid.cellWidth
                    text: modelData.label
                    selected: ProfileModel.coerceVrr(root.fullscreenBoostVrr) === modelData.value
                    foreground: root.fg
                    accent: root.accentColor
                    fontFamily: root.uiFontFamily
                    fontSize: Style.font.caption
                    bordered: true
                    hasCursor: root.cursorActive && root.focusSection === "boostVrr" && root.selectedIndex === index
                    onHasCursorChanged: if (hasCursor) root.cursorItemFocused(boostVrrPill)
                    onHovered: function(h) { if (h) root.hoveredItem("boostVrr", index) }
                    onClicked: root.fullscreenBoostVrrSelected(modelData.value)
                }
            }
        }

        CursorSurface {
            id: boostBatteryRow
            width: parent.width
            implicitHeight: boostBatteryContent.implicitHeight + Style.space(14)
            foreground: root.fg
            accent: root.accentColor
            hasCursor: root.cursorActive && root.focusSection === "boostBattery"
            onHasCursorChanged: if (hasCursor) root.cursorItemFocused(boostBatteryRow)

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.hoveredItem("boostBattery", 0)
                onClicked: root.fullscreenBoostOnBatteryToggled()
            }

            Item {
                id: boostBatteryContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: Math.max(boostBatteryLabels.implicitHeight, boostBatteryToggle.implicitHeight)

                Column {
                    id: boostBatteryLabels
                    anchors.left: parent.left
                    anchors.right: boostBatteryToggle.left
                    anchors.rightMargin: Style.space(8)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(2)

                    Text {
                        textFormat: Text.PlainText
                        text: "Also boost on battery"
                        color: root.fg
                        font.family: root.uiFontFamily
                        font.pixelSize: Style.font.bodySmall
                        font.bold: true
                    }

                    Text {
                        width: parent.width
                        textFormat: Text.PlainText
                        text: "Paused automatically in Low Battery tier."
                        color: root.dimFg
                        font.family: root.uiFontFamily
                        font.pixelSize: Style.font.caption
                        wrapMode: Text.WordWrap
                    }
                }

                ToggleSwitch {
                    id: boostBatteryToggle
                    checked: root.fullscreenBoostOnBattery
                    foreground: root.fg
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    onToggled: root.fullscreenBoostOnBatteryToggled()
                }
            }
        }
    }

    Text {
        visible: root.fullscreenBoost !== "off"
        width: parent.width
        textFormat: Text.PlainText
        text: "Event-driven via Hyprland IPC (zero polling). Temporarily raises refresh rate to max at the current resolution while active."
        color: root.dimFg
        font.family: root.uiFontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
    }

    PanelSeparator {
        foreground: root.fg
    }

    PanelSectionHeader {
        text: "AUTO NIGHT LIGHT"
        foreground: root.fg
        fontFamily: root.uiFontFamily
    }

    Grid {
        id: nightlightAutoGrid
        width: parent.width
        columns: Math.max(1, root.nightlightOptions.length)
        spacing: Style.spacing.xs
        readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

        Repeater {
            model: root.nightlightOptions

            delegate: Button {
                id: nlAutoPill
                required property var modelData
                required property int index

                width: nightlightAutoGrid.cellWidth
                text: modelData.label
                selected: root.nightlightAuto === modelData.value
                foreground: root.fg
                accent: root.accentColor
                fontFamily: root.uiFontFamily
                fontSize: Style.font.caption
                bordered: true
                hasCursor: root.cursorActive && root.focusSection === "nightlightAuto" && root.selectedIndex === index
                onHasCursorChanged: if (hasCursor) root.cursorItemFocused(nlAutoPill)
                onHovered: function(h) { if (h) root.hoveredItem("nightlightAuto", index) }
                onClicked: root.nightlightAutoSelected(modelData.value)
            }
        }
    }

    Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "Automatically enables Omarchy Night Light when entering the selected power tier, and restores daylight when leaving it."
        color: root.dimFg
        font.family: root.uiFontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
    }

    PanelSeparator {
        foreground: root.fg
    }

    PanelSectionHeader {
        text: "MULTI-MONITOR & ORIENTATION"
        foreground: root.fg
        fontFamily: root.uiFontFamily
    }

    CursorSurface {
        id: edgesRow
        width: parent.width
        implicitHeight: edgesContent.implicitHeight + Style.space(14)
        foreground: root.fg
        accent: root.accentColor
        hasCursor: root.cursorActive && root.focusSection === "edges"
        onHasCursorChanged: if (hasCursor) root.cursorItemFocused(edgesRow)

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.hoveredItem("edges", 0)
            onClicked: root.cursorEdgeCrossingToggled()
        }

        Item {
            id: edgesContent
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: Math.max(edgesLabels.implicitHeight, edgesToggle.implicitHeight)

            Column {
                id: edgesLabels
                anchors.left: parent.left
                anchors.right: edgesToggle.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                    textFormat: Text.PlainText
                    text: "Cursor crosses mismatched edges"
                    color: root.fg
                    font.family: root.uiFontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                }

                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: "Let the pointer cross overhanging borders between differently sized monitors (pauses in fullscreen)."
                    color: root.dimFg
                    font.family: root.uiFontFamily
                    font.pixelSize: Style.font.caption
                    wrapMode: Text.WordWrap
                }
            }

            ToggleSwitch {
                id: edgesToggle
                checked: root.cursorEdgeCrossing
                foreground: root.fg
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                onToggled: root.cursorEdgeCrossingToggled()
            }
        }
    }

    CursorSurface {
        id: verticalRulesRow
        width: parent.width
        implicitHeight: verticalRulesContent.implicitHeight + Style.space(14)
        foreground: root.fg
        accent: root.accentColor
        hasCursor: root.cursorActive && root.focusSection === "verticalRules"
        onHasCursorChanged: if (hasCursor) root.cursorItemFocused(verticalRulesRow)

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.hoveredItem("verticalRules", 0)
            onClicked: root.verticalOrientationRulesToggled()
        }

        Item {
            id: verticalRulesContent
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: Math.max(verticalRulesLabels.implicitHeight, verticalRulesToggle.implicitHeight)

            Column {
                id: verticalRulesLabels
                anchors.left: parent.left
                anchors.right: verticalRulesToggle.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                    textFormat: Text.PlainText
                    text: "Vertical workspace & touch rules"
                    color: root.fg
                    font.family: root.uiFontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                }

                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: "Stack new windows top-to-bottom on portrait monitors and rotate bound tablet/touch inputs."
                    color: root.dimFg
                    font.family: root.uiFontFamily
                    font.pixelSize: Style.font.caption
                    wrapMode: Text.WordWrap
                }
            }

            ToggleSwitch {
                id: verticalRulesToggle
                checked: root.verticalOrientationRules
                foreground: root.fg
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                onToggled: root.verticalOrientationRulesToggled()
            }
        }
    }

    CursorSurface {
        id: verticalWallRow
        width: parent.width
        implicitHeight: verticalWallContent.implicitHeight + Style.space(14)
        foreground: root.fg
        accent: root.accentColor
        hasCursor: root.cursorActive && root.focusSection === "verticalWallpaper"
        onHasCursorChanged: if (hasCursor) root.cursorItemFocused(verticalWallRow)

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.hoveredItem("verticalWallpaper", 0)
            onClicked: root.verticalWallpaperToggled()
        }

        Item {
            id: verticalWallContent
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: Math.max(verticalWallLabels.implicitHeight, verticalWallToggle.implicitHeight)

            Column {
                id: verticalWallLabels
                anchors.left: parent.left
                anchors.right: verticalWallToggle.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                    textFormat: Text.PlainText
                    text: "Vertical portrait wallpapers"
                    color: root.fg
                    font.family: root.uiFontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                }

                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: root.verticalWallpaperFolder !== ""
                        ? ("Loads images from " + root.verticalWallpaperFolder)
                        : "Loads images from ~/.config/omarchy/backgrounds/<theme>/vertical/"
                    color: root.dimFg
                    font.family: root.uiFontFamily
                    font.pixelSize: Style.font.caption
                    wrapMode: Text.WrapAnywhere
                }
            }

            ToggleSwitch {
                id: verticalWallToggle
                checked: root.verticalWallpaper
                foreground: root.fg
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                onToggled: root.verticalWallpaperToggled()
            }
        }
    }

    CursorSurface {
        id: autoIdRow
        width: parent.width
        implicitHeight: autoIdContent.implicitHeight + Style.space(14)
        foreground: root.fg
        accent: root.accentColor
        hasCursor: root.cursorActive && root.focusSection === "autoIdentify"
        onHasCursorChanged: if (hasCursor) root.cursorItemFocused(autoIdRow)

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.hoveredItem("autoIdentify", 0)
            onClicked: root.autoIdentifyOnOpenToggled()
        }

        Item {
            id: autoIdContent
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: Math.max(autoIdLabels.implicitHeight, autoIdToggle.implicitHeight)

            Column {
                id: autoIdLabels
                anchors.left: parent.left
                anchors.right: autoIdToggle.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                    textFormat: Text.PlainText
                    text: "Auto-identify on panel open"
                    color: root.fg
                    font.family: root.uiFontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                }

                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: "Briefly flash monitor numbers when opening the panel with 2+ screens."
                    color: root.dimFg
                    font.family: root.uiFontFamily
                    font.pixelSize: Style.font.caption
                    wrapMode: Text.WordWrap
                }
            }

            ToggleSwitch {
                id: autoIdToggle
                checked: root.autoIdentifyOnOpen
                foreground: root.fg
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                onToggled: root.autoIdentifyOnOpenToggled()
            }
        }
    }

    PanelSeparator {
        foreground: root.fg
    }

    PanelSectionHeader {
        text: "INACTIVE MONITOR DIMMING"
        foreground: root.fg
        fontFamily: root.uiFontFamily
    }

    CursorSurface {
        id: dimRow
        width: parent.width
        implicitHeight: dimContent.implicitHeight + Style.space(14)
        foreground: root.fg
        accent: root.accentColor
        hasCursor: root.cursorActive && root.focusSection === "inactiveDim"
        onHasCursorChanged: if (hasCursor) root.cursorItemFocused(dimRow)

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.hoveredItem("inactiveDim", 0)
            onClicked: root.inactiveDimEnabledToggled()
        }

        Item {
            id: dimContent
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: Math.max(dimLabels.implicitHeight, dimToggle.implicitHeight)

            Column {
                id: dimLabels
                anchors.left: parent.left
                anchors.right: dimToggle.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                    textFormat: Text.PlainText
                    text: "Dim unfocused monitors"
                    color: root.fg
                    font.family: root.uiFontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                }

                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: "Event-driven (zero polling). Dims idle secondary monitors and restores on focus. Pauses during fullscreen boost."
                    color: root.dimFg
                    font.family: root.uiFontFamily
                    font.pixelSize: Style.font.caption
                    wrapMode: Text.WordWrap
                }
            }

            ToggleSwitch {
                id: dimToggle
                checked: root.inactiveDimEnabled
                foreground: root.fg
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                onToggled: root.inactiveDimEnabledToggled()
            }
        }
    }

    Column {
        visible: root.inactiveDimEnabled
        width: parent.width
        spacing: Style.space(8)

        Text {
            textFormat: Text.PlainText
            text: "Dim after"
            color: root.dimFg
            font.family: root.uiFontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
        }

        Grid {
            id: dimMinGrid
            width: parent.width
            columns: DimModel.DIM_MINUTE_OPTIONS.length
            spacing: Style.spacing.xs
            readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

            Repeater {
                model: DimModel.DIM_MINUTE_OPTIONS

                delegate: Button {
                    id: dimMinPill
                    required property int modelData
                    required property int index

                    width: dimMinGrid.cellWidth
                    text: modelData + "m"
                    selected: root.inactiveDimMinutes === modelData
                    foreground: root.fg
                    accent: root.accentColor
                    fontFamily: root.uiFontFamily
                    fontSize: Style.font.caption
                    bordered: true
                    hasCursor: root.cursorActive && root.focusSection === "inactiveDimMinutes" && root.selectedIndex === index
                    onHasCursorChanged: if (hasCursor) root.cursorItemFocused(dimMinPill)
                    onHovered: function(h) { if (h) root.hoveredItem("inactiveDimMinutes", index) }
                    onClicked: root.inactiveDimMinutesSelected(modelData)
                }
            }
        }

        Text {
            textFormat: Text.PlainText
            text: "Dim to"
            color: root.dimFg
            font.family: root.uiFontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
        }

        Grid {
            id: dimLvlGrid
            width: parent.width
            columns: DimModel.DIM_LEVEL_OPTIONS.length
            spacing: Style.spacing.xs
            readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

            Repeater {
                model: DimModel.DIM_LEVEL_OPTIONS

                delegate: Button {
                    id: dimLvlPill
                    required property int modelData
                    required property int index

                    width: dimLvlGrid.cellWidth
                    text: modelData + "%"
                    selected: root.inactiveDimLevel === modelData
                    foreground: root.fg
                    accent: root.accentColor
                    fontFamily: root.uiFontFamily
                    fontSize: Style.font.caption
                    bordered: true
                    hasCursor: root.cursorActive && root.focusSection === "inactiveDimLevel" && root.selectedIndex === index
                    onHasCursorChanged: if (hasCursor) root.cursorItemFocused(dimLvlPill)
                    onHovered: function(h) { if (h) root.hoveredItem("inactiveDimLevel", index) }
                    onClicked: root.inactiveDimLevelSelected(modelData)
                }
            }
        }
    }
}
