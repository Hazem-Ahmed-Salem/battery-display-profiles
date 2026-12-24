pragma ComponentBehavior: Bound
import QtQuick

import qs.Ui
import qs.Commons
import qs.Commons as Commons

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

    property bool cursorActive: false
    property string focusSection: ""
    property int selectedIndex: 0

    signal showHzBadgeToggled()
    signal barShortcutsToggled()
    signal switchFeedbackSelected(string mode)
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
}
