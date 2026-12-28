pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons

// Four projection mode cards (Extend, Mirror, Laptop only, Screen only) plus
// side selector chips. Used compact in BarWidget Layout tab and large in ProjectOverlay.
Column {
    id: root

    property string current: "single"
    property string side: "right"
    property bool canSwitch: false
    property bool showSides: true
    property bool big: false
    property string hoverMode: ""
    property bool sideHighlight: current === "extend"
    property int cursorIndex: -1
    property int sideCursorIndex: -1
    property color foreground: Commons.Color.foreground
    property color accent: Commons.Color.accent
    property string fontFamily: Style.font.family

    signal layoutChosen(string mode)
    signal sideChosen(string side)
    signal cardHovered(int index)
    signal sideHovered(int index)

    readonly property var cards: [
        { mode: "extend", title: "Extend", shortTitle: "Extend", caption: "Use the second screen as extra desktop" },
        { mode: "mirror", title: "Mirror", shortTitle: "Mirror", caption: "Show the same picture on both" },
        { mode: "internal", title: "Laptop only", shortTitle: "Laptop", caption: "Laptop screen only, external turns off" },
        { mode: "external", title: "Screen only", shortTitle: "Screen", caption: "External only, laptop screen turns off" }
    ]
    readonly property var sides: [
        { side: "left", glyph: "󰁍", label: "Left" },
        { side: "right", glyph: "󰁔", label: "Right" },
        { side: "up", glyph: "󰁝", label: "Above" },
        { side: "down", glyph: "󰁅", label: "Below" }
    ]

    spacing: Style.space(root.big ? 12 : 8)

    Grid {
        id: grid
        width: parent.width
        columns: 4
        spacing: Style.space(root.big ? 12 : 6)
        readonly property real cardW: (width - spacing * (columns - 1)) / columns

        Repeater {
            model: root.cards

            Rectangle {
                id: card
                required property var modelData
                required property int index

                readonly property bool isCurrent: root.current === modelData.mode
                readonly property bool usable: root.canSwitch || modelData.mode === "internal"
                readonly property bool cursor: root.cursorIndex === index

                width: grid.cardW
                height: root.big ? Style.space(140) : Style.space(66)
                color: isCurrent
                    ? Style.selectedFillFor(root.foreground, root.accent)
                    : ((mouse.containsMouse || cursor) && usable
                        ? Style.hoverFillFor(root.foreground, root.accent)
                        : (root.big ? Qt.rgba(0.04, 0.05, 0.08, 0.5) : Util.alpha(root.foreground, 0.035)))
                border.width: (isCurrent || cursor) ? Math.max(2, Style.space(2)) : Math.max(1, Style.space(1))
                border.color: (isCurrent || cursor)
                    ? root.accent
                    : Util.alpha(root.foreground, mouse.containsMouse && usable ? 0.42 : 0.22)
                radius: Style.cornerRadius > 0 ? Style.space(4) : 0
                opacity: usable ? 1 : 0.42

                Behavior on color {
                    ColorAnimation { duration: Style.duration(110) }
                }

                Column {
                    anchors.fill: parent
                    anchors.margins: Style.space(root.big ? 14 : 7)
                    spacing: Style.space(root.big ? 10 : 5)

                    LayoutIcon {
                        kind: card.modelData.mode
                        color: (card.isCurrent || card.cursor) ? root.accent : root.foreground
                        unit: Style.space(root.big ? 1.7 : 0.78)
                    }

                    Text {
                        width: parent.width
                        textFormat: Text.PlainText
                        text: root.big ? card.modelData.title : card.modelData.shortTitle
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: root.big ? Style.font.title : Style.font.caption
                        font.bold: true
                        elide: Text.ElideRight
                    }

                    Text {
                        visible: root.big
                        width: parent.width
                        textFormat: Text.PlainText
                        text: card.modelData.caption
                        color: Qt.rgba(1, 1, 1, 0.65)
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.bodySmall
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }

                Text {
                    visible: card.isCurrent
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: Style.space(root.big ? 8 : 4)
                    textFormat: Text.PlainText
                    text: "󰄬"
                    color: root.accent
                    font.family: root.fontFamily
                    font.pixelSize: root.big ? Style.font.subtitle : Style.font.caption
                }

                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: card.usable ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onEntered: root.cardHovered(card.index)
                    onClicked: if (card.usable) root.layoutChosen(card.modelData.mode)
                    onContainsMouseChanged: {
                        root.hoverMode = containsMouse
                            ? card.modelData.mode
                            : (root.hoverMode === card.modelData.mode ? "" : root.hoverMode)
                    }
                }
            }
        }
    }

    Text {
        visible: !root.big
        width: parent.width
        textFormat: Text.PlainText
        text: {
            var m = root.hoverMode !== "" ? root.hoverMode : (root.current === "single" ? "internal" : root.current)
            for (let i = 0; i < root.cards.length; i++) {
                if (root.cards[i].mode === m) return root.cards[i].caption
            }
            return ""
        }
        color: Qt.darker(root.foreground, 1.4)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.Wrap
    }

    Item {
        visible: root.showSides && root.canSwitch
        width: parent.width
        height: sideRow.implicitHeight

        Text {
            anchors.left: root.big ? undefined : parent.left
            anchors.right: root.big ? sideRow.left : undefined
            anchors.rightMargin: Style.space(14)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "SECOND SCREEN SIDE"
            color: root.big ? Qt.rgba(1, 1, 1, 0.65) : Qt.darker(root.foreground, 1.4)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 1
        }

        Row {
            id: sideRow
            anchors.right: root.big ? undefined : parent.right
            anchors.horizontalCenter: root.big ? parent.horizontalCenter : undefined
            anchors.horizontalCenterOffset: root.big ? Style.space(76) : 0
            spacing: Style.space(4)

            Repeater {
                model: root.sides

                Rectangle {
                    id: chip
                    required property var modelData
                    required property int index

                    readonly property bool on: root.side === modelData.side && root.sideHighlight
                    readonly property bool cursor: root.sideCursorIndex === index

                    width: chipText.implicitWidth + Style.space(14)
                    height: Style.space(24)
                    color: on
                        ? Style.selectedFillFor(root.foreground, root.accent)
                        : ((chipMouse.containsMouse || cursor)
                            ? Style.hoverFillFor(root.foreground, root.accent)
                            : "transparent")
                    border.width: (on || cursor) ? Math.max(1.5, Style.space(1.5)) : Math.max(1, Style.space(1))
                    border.color: (on || cursor) ? root.accent : Util.alpha(root.foreground, 0.3)
                    radius: Style.cornerRadius > 0 ? Style.space(3) : 0

                    Text {
                        id: chipText
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: chip.modelData.glyph
                        color: (chip.on || chip.cursor) ? root.accent : (root.big ? "white" : root.foreground)
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.subtitle
                    }

                    MouseArea {
                        id: chipMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.sideHovered(chip.index)
                        onClicked: root.sideChosen(chip.modelData.side)
                    }
                }
            }
        }
    }
}
