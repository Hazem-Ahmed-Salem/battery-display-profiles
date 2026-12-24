pragma ComponentBehavior: Bound
import QtQuick

import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "DisplayModel.js" as DisplayModel

Column {
    id: root

    property bool active: false
    property color fg: Commons.Color.foreground
    property color dimFg: Qt.darker(fg, 1.4)
    property color selectedColor: Commons.Color.accent
    property string uiFontFamily: Style.font.family

    property var unconfiguredMonitors: []
    property bool cursorActive: false
    property string focusSection: ""
    property int selectedIndex: 0

    signal monitorSelected(var monitor)
    signal hoveredItem(string section, int index)
    signal cursorItemFocused(Item item)

    width: parent ? parent.width : 0
    visible: root.active
    spacing: Style.space(10)

    PanelSeparator {
        foreground: root.fg
    }

    PanelSectionHeader {
        text: "DISCOVERED DISPLAYS"
        foreground: root.fg
        fontFamily: root.uiFontFamily
    }

    Column {
        width: parent.width
        spacing: Style.space(4)

        Repeater {
            model: root.active ? root.unconfiguredMonitors : []

            delegate: CursorSurface {
                id: addMonRow
                required property var modelData
                required property int index

                width: parent.width
                implicitHeight: addMonRowContent.implicitHeight + Style.space(16)
                foreground: root.fg
                bordered: true
                hasCursor: root.cursorActive && root.focusSection === "list" && root.selectedIndex === index
                onHasCursorChanged: if (hasCursor) root.cursorItemFocused(addMonRow)

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.hoveredItem("list", addMonRow.index)
                    onClicked: root.monitorSelected(addMonRow.modelData)
                }

                Item {
                    id: addMonRowContent
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.space(12)
                    anchors.rightMargin: Style.space(12)
                    implicitHeight: Math.max(addMonIcon.implicitHeight, addMonLabels.implicitHeight, addMonAction.implicitHeight)

                    Text {
                        id: addMonIcon
                        textFormat: Text.PlainText
                        text: DisplayModel.isBuiltInName(addMonRow.modelData.name) ? "󰌢" : "󰍹"
                        color: root.fg
                        font.family: root.uiFontFamily
                        font.pixelSize: Style.font.icon
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Column {
                        id: addMonLabels
                        anchors.left: addMonIcon.right
                        anchors.leftMargin: Style.space(10)
                        anchors.right: addMonAction.left
                        anchors.rightMargin: Style.space(8)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Style.space(1)

                        Text {
                            width: parent.width
                            textFormat: Text.PlainText
                            text: addMonRow.modelData.name + (addMonRow.modelData.description ? (" · " + addMonRow.modelData.description) : "")
                            color: root.fg
                            font.family: root.uiFontFamily
                            font.pixelSize: Style.font.body
                            font.bold: true
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            textFormat: Text.PlainText
                            text: addMonRow.modelData.width + "×" + addMonRow.modelData.height + " · " + DisplayModel.formatRefreshRate(addMonRow.modelData.refreshRate)
                            color: root.dimFg
                            font.family: root.uiFontFamily
                            font.pixelSize: Style.font.caption
                            elide: Text.ElideRight
                        }
                    }

                    Text {
                        id: addMonAction
                        textFormat: Text.PlainText
                        text: "+ Add"
                        color: root.selectedColor
                        font.family: root.uiFontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: true
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
        }

        Text {
            visible: root.unconfiguredMonitors.length === 0
            width: parent.width
            textFormat: Text.PlainText
            text: "All discovered displays are already configured."
            color: root.dimFg
            font.family: root.uiFontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
        }
    }
}
