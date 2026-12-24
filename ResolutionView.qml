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
    property color accentColor: Commons.Color.accent
    property color selectedColor: Commons.Color.accent
    property string uiFontFamily: Style.font.family

    property var activeResolutions: []
    property bool cursorActive: false
    property string focusSection: ""
    property int selectedIndex: 0

    signal resolutionSelected(var resItem)
    signal hoveredItem(string section, int index)
    signal cursorItemFocused(Item item)

    width: parent ? parent.width : 0
    visible: root.active
    spacing: Style.space(10)

    PanelSeparator {
        foreground: root.fg
    }

    PanelSectionHeader {
        text: "ALL RESOLUTIONS"
        foreground: root.fg
        fontFamily: root.uiFontFamily
    }

    Column {
        width: parent.width
        spacing: Style.space(4)

        Repeater {
            model: root.active ? root.activeResolutions : []

            delegate: CursorSurface {
                id: resListRow
                required property var modelData
                required property int index

                width: parent.width
                implicitHeight: resListContent.implicitHeight + Style.space(16)
                foreground: root.fg
                bordered: true
                current: modelData.isCurrent
                hasCursor: root.cursorActive && root.focusSection === "list" && root.selectedIndex === index
                onHasCursorChanged: if (hasCursor) root.cursorItemFocused(resListRow)

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.hoveredItem("list", resListRow.index)
                    onClicked: root.resolutionSelected(resListRow.modelData)
                }

                Item {
                    id: resListContent
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.space(12)
                    anchors.rightMargin: Style.space(12)
                    implicitHeight: Math.max(resListGlyph.implicitHeight, resListLabels.implicitHeight, resListState.implicitHeight)

                    Text {
                        id: resListGlyph
                        textFormat: Text.PlainText
                        text: resListRow.modelData.isCurrent ? "󰄬" : "󰍹"
                        color: resListRow.modelData.isCurrent ? root.selectedColor : root.dimFg
                        font.family: root.uiFontFamily
                        font.pixelSize: Style.font.body
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Column {
                        id: resListLabels
                        anchors.left: resListGlyph.right
                        anchors.leftMargin: Style.space(10)
                        anchors.right: resListState.left
                        anchors.rightMargin: Style.space(8)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Style.space(2)

                        Row {
                            spacing: Style.space(6)

                            Text {
                                textFormat: Text.PlainText
                                text: resListRow.modelData.label
                                color: resListRow.modelData.isCurrent ? root.selectedColor : root.fg
                                font.family: root.uiFontFamily
                                font.pixelSize: Style.font.body
                                font.bold: true
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            BorderSurface {
                                visible: resListRow.modelData.aspect !== ""
                                implicitHeight: listAspectText.implicitHeight + Style.space(4)
                                implicitWidth: listAspectText.implicitWidth + Style.space(8)
                                radius: Style.cornerRadius
                                color: Style.normalFillFor(root.fg, root.accentColor)
                                borderSpec: Border.controlSpec("normal", root.fg, root.accentColor)
                                anchors.verticalCenter: parent.verticalCenter

                                Text {
                                    id: listAspectText
                                    anchors.centerIn: parent
                                    textFormat: Text.PlainText
                                    text: resListRow.modelData.aspect
                                    color: root.dimFg
                                    font.family: root.uiFontFamily
                                    font.pixelSize: Style.font.caption
                                    font.bold: true
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            textFormat: Text.PlainText
                            text: resListRow.modelData.refreshRates.map(function(r) { return DisplayModel.formatRefreshRate(r) }).join(", ")
                            color: root.dimFg
                            font.family: root.uiFontFamily
                            font.pixelSize: Style.font.caption
                            elide: Text.ElideRight
                        }
                    }

                    Text {
                        id: resListState
                        textFormat: Text.PlainText
                        text: resListRow.modelData.isCurrent ? "Active" : "Apply"
                        color: resListRow.modelData.isCurrent ? root.selectedColor : root.dimFg
                        font.family: root.uiFontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: true
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
        }
    }
}
