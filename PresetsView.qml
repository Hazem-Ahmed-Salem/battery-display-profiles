pragma ComponentBehavior: Bound
import QtQuick

import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "PresetModel.js" as PresetModel
import "ProfileModel.js" as ProfileModel

Column {
    id: root

    property bool active: false
    property color fg: Commons.Color.foreground
    property color dimFg: Qt.darker(fg, 1.4)
    property color accentColor: Commons.Color.accent
    property color selectedColor: Commons.Color.accent
    property string uiFontFamily: Style.font.family

    property var presetsList: []
    property var liveMonitors: []
    property string activePresetName: ""
    property bool presetBusy: false
    property string presetNameInput: ""
    property string presetStatusMessage: ""

    property bool cursorActive: false
    property string focusSection: ""
    property int selectedIndex: 0

    signal nameInputChanged(string text)
    signal inputFocusChanged(bool focused)
    signal saveRequested()
    signal applyRequested(string name)
    signal autoApplyToggled(string name, bool enabled)
    signal deleteRequested(string name)
    signal hoveredItem(string section, int index)
    signal cursorItemFocused(Item item)

    function focusNameField() {
        presetNameField.forceActiveFocus()
    }

    function isPresetExactMatch(preset) {
        return PresetModel.resolvePreset(preset, root.liveMonitors, ProfileModel.matchMonitors).exact
    }

    width: parent ? parent.width : 0
    visible: root.active
    spacing: Style.space(10)

    PanelSeparator {
        foreground: root.fg
    }

    PanelSectionHeader {
        text: "SAVE CURRENT LAYOUT"
        foreground: root.fg
        fontFamily: root.uiFontFamily
    }

    Row {
        width: parent.width
        spacing: Style.spacing.xs

        TextField {
            id: presetNameField
            width: parent.width - savePresetBtn.implicitWidth - parent.spacing
            placeholderText: "Preset name (e.g. Desk)"
            text: root.presetNameInput
            maximumLength: PresetModel.MAX_NAME_LENGTH
            foreground: root.fg
            accent: root.accentColor
            onTextChanged: root.nameInputChanged(text)
            onActiveFocusChanged: root.inputFocusChanged(activeFocus)
            onAccepted: root.saveRequested()
        }

        Button {
            id: savePresetBtn
            text: "Save"
            iconText: "󰆓"
            foreground: root.fg
            accent: root.accentColor
            fontFamily: root.uiFontFamily
            fontSize: Style.font.bodySmall
            bordered: true
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.saveRequested()
        }
    }

    Flow {
        width: parent.width
        spacing: Style.spacing.xs

        Repeater {
            model: PresetModel.SUGGESTED_NAMES

            delegate: Button {
                required property string modelData
                text: modelData
                foreground: root.dimFg
                accent: root.accentColor
                fontFamily: root.uiFontFamily
                fontSize: Style.font.caption
                horizontalPadding: Style.space(8)
                verticalPadding: Style.space(4)
                bordered: true
                onClicked: root.nameInputChanged(modelData)
            }
        }
    }

    Text {
        visible: root.presetStatusMessage !== ""
        width: parent.width
        textFormat: Text.PlainText
        text: root.presetStatusMessage
        color: root.selectedColor
        font.family: root.uiFontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
    }

    PanelSeparator {
        foreground: root.fg
    }

    PanelSectionHeader {
        text: "SAVED PRESETS"
        foreground: root.fg
        fontFamily: root.uiFontFamily
    }

    Text {
        visible: root.presetsList.length === 0
        width: parent.width
        textFormat: Text.PlainText
        text: "No layout presets saved yet. Save your current arrangement to switch or auto-apply it later."
        color: root.dimFg
        font.family: root.uiFontFamily
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.WordWrap
    }

    Column {
        width: parent.width
        spacing: Style.space(6)

        Repeater {
            model: root.active ? root.presetsList : []

            delegate: CursorSurface {
                id: savedPresetRow
                required property var modelData
                required property int index

                readonly property bool exactMatch: root.isPresetExactMatch(modelData)
                readonly property bool isActivePreset: root.activePresetName !== "" &&
                    root.activePresetName.toLowerCase() === String(modelData.name || "").toLowerCase()

                width: parent.width
                implicitHeight: savedPresetCol.implicitHeight + Style.space(14)
                foreground: root.fg
                accent: root.accentColor
                current: isActivePreset
                hasCursor: root.cursorActive && root.focusSection === "list" && root.selectedIndex === index
                onHasCursorChanged: if (hasCursor) root.cursorItemFocused(savedPresetRow)

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: savedPresetRow.exactMatch ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onEntered: root.hoveredItem("list", savedPresetRow.index)
                    onClicked: {
                        if (savedPresetRow.exactMatch && !root.presetBusy) {
                            root.applyRequested(savedPresetRow.modelData.name)
                        }
                    }
                }

                Column {
                    id: savedPresetCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: Style.space(10)
                    anchors.rightMargin: Style.space(10)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(6)

                    Item {
                        width: parent.width
                        implicitHeight: Math.max(savedPresetInfo.implicitHeight, savedPresetAutoRow.implicitHeight)

                        Column {
                            id: savedPresetInfo
                            anchors.left: parent.left
                            anchors.right: savedPresetAutoRow.left
                            anchors.rightMargin: Style.space(8)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Style.space(2)

                            Text {
                                width: parent.width
                                textFormat: Text.PlainText
                                text: savedPresetRow.modelData.name
                                color: savedPresetRow.isActivePreset ? root.selectedColor : root.fg
                                font.family: root.uiFontFamily
                                font.pixelSize: Style.font.body
                                font.bold: true
                                elide: Text.ElideRight
                            }

                            Text {
                                width: parent.width
                                textFormat: Text.PlainText
                                text: PresetModel.describePreset(savedPresetRow.modelData) +
                                    (savedPresetRow.exactMatch ? "" : " · Not connected")
                                color: root.dimFg
                                font.family: root.uiFontFamily
                                font.pixelSize: Style.font.caption
                                elide: Text.ElideRight
                            }
                        }

                        Row {
                            id: savedPresetAutoRow
                            spacing: Style.space(6)
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter

                            Text {
                                textFormat: Text.PlainText
                                text: "Auto"
                                color: savedPresetRow.modelData.autoApply ? root.selectedColor : root.dimFg
                                font.family: root.uiFontFamily
                                font.pixelSize: Style.font.caption
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            ToggleSwitch {
                                checked: savedPresetRow.modelData.autoApply === true
                                trackHeight: Math.round(Style.font.caption * 1.25)
                                foreground: root.fg
                                anchors.verticalCenter: parent.verticalCenter
                                onToggled: root.autoApplyToggled(savedPresetRow.modelData.name, !savedPresetRow.modelData.autoApply)
                            }
                        }
                    }

                    Row {
                        spacing: Style.spacing.xs

                        Button {
                            visible: savedPresetRow.exactMatch
                            text: savedPresetRow.isActivePreset ? "Active" : "Apply"
                            selected: savedPresetRow.isActivePreset
                            enabled: !root.presetBusy
                            foreground: root.fg
                            accent: root.accentColor
                            fontFamily: root.uiFontFamily
                            fontSize: Style.font.caption
                            horizontalPadding: Style.space(10)
                            verticalPadding: Style.space(4)
                            bordered: true
                            onClicked: root.applyRequested(savedPresetRow.modelData.name)
                        }

                        Button {
                            text: "Delete"
                            iconText: "󰆴"
                            foreground: Commons.Color.urgent
                            accent: Commons.Color.urgent
                            fontFamily: root.uiFontFamily
                            fontSize: Style.font.caption
                            horizontalPadding: Style.space(10)
                            verticalPadding: Style.space(4)
                            bordered: true
                            onClicked: root.deleteRequested(savedPresetRow.modelData.name)
                        }
                    }
                }
            }
        }
    }

    Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: "j/k move · Enter apply · a auto · d delete · n name · Esc back"
        color: Qt.darker(root.fg, 1.55)
        font.family: root.uiFontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
    }
}
