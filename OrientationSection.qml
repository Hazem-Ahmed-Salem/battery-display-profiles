pragma ComponentBehavior: Bound
import QtQuick

import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "DisplayModel.js" as DisplayModel

// Visual 4-pill orientation selector (0°, 90°, 180°, 270°) usable on both
// single-monitor laptops and multi-monitor desktops.
Column {
    id: root

    property int currentTransform: 0
    property bool busy: false
    property bool verticalWallpaperEnabled: false
    property int verticalImageCount: 0
    property string verticalFolderPath: ""

    property color fg: Commons.Color.foreground
    property color dimFg: Qt.darker(fg, 1.4)
    property color accentColor: Commons.Color.accent
    property string uiFontFamily: Style.font.family

    property bool cursorActive: false
    property string focusSection: ""
    property int selectedIndex: 0

    signal rotationSelected(int degrees)
    signal hoveredItem(string section, int index)
    signal cursorItemFocused(Item item)

    readonly property bool isVertical: (Math.abs(Math.round(root.currentTransform)) % 2) === 1

    width: parent ? parent.width : 0
    spacing: Style.space(6)

    PanelSectionHeader {
        text: "ORIENTATION"
        foreground: root.fg
        fontFamily: root.uiFontFamily
    }

    Grid {
        id: orientationGrid
        width: parent.width
        columns: 4
        spacing: Style.spacing.xs
        readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

        Repeater {
            model: DisplayModel.ORIENTATIONS

            delegate: CursorSurface {
                id: pill
                required property var modelData
                required property int index

                readonly property bool portrait: modelData.transform % 2 === 1
                readonly property bool isSelected: (root.currentTransform % 4) === modelData.transform

                width: orientationGrid.cellWidth
                height: Style.space(58)
                foreground: root.fg
                accent: root.accentColor
                outline: true
                hasCursor: root.cursorActive && root.focusSection === "orientation" && root.selectedIndex === index
                onHasCursorChanged: if (hasCursor) root.cursorItemFocused(pill)

                Rectangle {
                    anchors.fill: parent
                    radius: Style.cornerRadius > 0 ? Style.space(3) : 0
                    color: pill.isSelected
                        ? Style.selectedFillFor(root.fg, root.accentColor)
                        : (pillMouse.containsMouse ? Style.hoverFillFor(root.fg, root.accentColor) : "transparent")
                    border.width: pill.isSelected ? 1.5 : 1
                    border.color: pill.isSelected ? root.accentColor : Util.alpha(root.fg, 0.25)
                }

                Column {
                    anchors.centerIn: parent
                    spacing: Style.space(4)

                    Item {
                        width: Style.space(30)
                        height: Style.space(30)
                        anchors.horizontalCenter: parent.horizontalCenter

                        Rectangle {
                            id: screenOutline
                            anchors.centerIn: parent
                            width: pill.portrait ? Style.space(16) : Style.space(28)
                            height: pill.portrait ? Style.space(28) : Style.space(16)
                            color: "transparent"
                            border.width: Math.max(1.5, Math.round(Style.space(1.8)))
                            border.color: pill.isSelected ? root.accentColor : root.fg
                            opacity: pill.isSelected ? 1 : 0.72
                        }

                        // Thick edge bar representing the top of the image.
                        Rectangle {
                            readonly property int t: pill.modelData.transform
                            readonly property real thick: Math.max(3, Math.round(Style.space(4.5)))
                            color: pill.isSelected ? root.accentColor : root.fg
                            x: t === 1 ? screenOutline.x + screenOutline.width - thick : screenOutline.x
                            y: t === 2 ? screenOutline.y + screenOutline.height - thick : screenOutline.y
                            width: t % 2 === 1 ? thick : screenOutline.width
                            height: t % 2 === 1 ? screenOutline.height : thick
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        textFormat: Text.PlainText
                        text: pill.modelData.degrees + "°"
                        color: pill.isSelected ? root.accentColor : root.fg
                        font.family: root.uiFontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: pill.isSelected
                    }
                }

                MouseArea {
                    id: pillMouse
                    anchors.fill: parent
                    enabled: !root.busy
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.hoveredItem("orientation", pill.index)
                    onClicked: if (!pill.isSelected) root.rotationSelected(pill.modelData.degrees)
                }
            }
        }
    }

    Text {
        visible: root.isVertical && root.verticalWallpaperEnabled &&
            root.verticalImageCount === 0 && root.verticalFolderPath !== ""
        width: parent.width
        textFormat: Text.PlainText
        text: "Portrait wallpaper folder is empty: " + root.verticalFolderPath
        color: root.dimFg
        font.family: root.uiFontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WrapAnywhere
    }
}
