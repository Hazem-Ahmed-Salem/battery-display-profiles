pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "DisplayModel.js" as DisplayModel
import "ProfileModel.js" as ProfileModel
import "PresetModel.js" as PresetModel

Panel {
    id: root
    moduleName: "hazem.battery.display"
    ipcTarget: "hazem.battery.display"
    manageIpc: false

    implicitWidth: iconButton.implicitWidth
    implicitHeight: iconButton.implicitHeight

    // Array of configured monitor entries (ProfileModel schema)
    property var configuredMonitors: []
    property var matchedLiveById: ({})
    property string activeMonitorId: ""
    readonly property string activeMonitorName: activeConfiguredMonitor
        ? activeConfiguredMonitor.name
        : (activeLiveMonitor ? activeLiveMonitor.name : "")
    property int lowBatteryThreshold: ProfileModel.DEFAULT_LOW_BATTERY_THRESHOLD
    property bool hasDiscoveredMonitors: false
    property var pluginService: null

    // Sub-views: "main", "editMode", "addMonitor", "selectResolution", "presets", "preferences"
    property string currentView: "main"
    // When editing mode: "ac", "battery", or "lowBattery"
    property string editingProfileKey: ""

    // Presets & UX shortcut state
    property string presetNameInput: ""
    property string presetStatusMessage: ""
    property real wheelAccumulator: 0
    property bool presetInputFocused: false

    // Safety revert properties for resolution changes
    property string preChangeMode: ""
    property string revertMonitorId: ""
    property string revertMonitorName: ""
    property int revertCountdown: 15
    property bool awaitingRevertConfirmation: false

    // Shared keyboard + mouse cursor state
    property bool cursorActive: false
    property string focusSection: ""
    property int selectedIndex: 0

    // Text size slider state (curated notches in px matching omarchy-display-text-size)
    readonly property var textSizeStops: [9, 10, 11, 12, 14, 16, 20]
    property int textSizePreviewIndex: -1
    property int pendingTextSize: -1
    property bool reflowingText: false

    // Scale presets matching omarchy-hyprland-monitor-scaling
    readonly property var scalePresets: ["1", "1.25", "1.6", "2", "3", "4"]

    // Sequential queue for Omarchy monitor CLI actions (scale, layout, mirror, rotate)
    property var queuedActions: []
    property bool awaitingFreshDiscovery: false
    readonly property bool actionBusy: actionProc.running || queuedActions.length > 0 || awaitingFreshDiscovery
    property var pendingRects: null
    property string pendingMirror: ""

    // Rotate context menu state
    property string rotateMenuName: ""
    property int rotateMenuIndex: 0
    property real rotateMenuX: 0
    property real rotateMenuY: 0

    // Theme helpers
    readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
    readonly property color dimFg: Qt.darker(fg, 1.4)
    readonly property color accentColor: Commons.Color.accent
    readonly property color selectedColor: Style.selectedStateColor(fg, accentColor)
    readonly property string uiFontFamily: root.bar ? root.bar.fontFamily : Style.font.family
    readonly property string chevronGlyph: Commons.I18n.rightToLeft ? "󰄽" : "󰄾"
    readonly property string backGlyph: Commons.I18n.rightToLeft ? "󰁔" : "󰁍"

    Timer {
        id: revertTimer
        interval: 1000
        repeat: true
        running: root.awaitingRevertConfirmation && root.revertCountdown > 0
        onTriggered: {
            root.revertCountdown--
            if (root.revertCountdown <= 0) {
                root.revertResolution()
            }
        }
    }

    // Clears hover suppression briefly after a text-size reflow lands.
    Timer {
        id: reflowSettle
        interval: 300
        repeat: false
        onTriggered: root.reflowingText = false
    }

    Connections {
        target: Style
        function onFontBaseSizeChanged() {
            root.markReflowing()
            if (root.textSizePreviewIndex >= 0 &&
                root.nearestTextStop(Style.font.baseSize) === root.textSizePreviewIndex) {
                root.textSizePreviewIndex = -1
            }
        }
    }

    readonly property real batteryPercent:
        (UPower.displayDevice && UPower.displayDevice.isPresent)
            ? Number(UPower.displayDevice.percentage) * 100
            : -1

    readonly property string activePowerTier: {
        if (root.pluginService && root.pluginService.powerTier) {
            return String(root.pluginService.powerTier)
        }
        return ProfileModel.resolvePowerTier(
            UPower.onBattery,
            root.batteryPercent,
            root.lowBatteryThreshold,
            "ac"
        )
    }

    readonly property string powerState: {
        if (activePowerTier === "lowBattery") return "Low Battery"
        if (activePowerTier === "battery") return "Battery"
        return "AC"
    }

    readonly property var activeConfiguredMonitor: {
        for (let i = 0; i < configuredMonitors.length; i++) {
            if (configuredMonitors[i].id === activeMonitorId) {
                return configuredMonitors[i]
            }
        }
        return null
    }

    readonly property var activeLiveMonitor: {
        var _m = displayController.monitors
        if (activeMonitorId !== "" && matchedLiveById[activeMonitorId]) {
            return matchedLiveById[activeMonitorId]
        }
        return activeMonitorName !== "" ? displayController.findMonitor(activeMonitorName) : null
    }

    readonly property var activeManualOverride: {
        if (!root.pluginService || !root.pluginService.manualOverrides || activeMonitorId === "") {
            return null
        }
        var ov = root.pluginService.manualOverrides[activeMonitorId]
        if (!ov || ov.tier !== root.activePowerTier) return null
        return ov
    }

    readonly property bool hasActiveManualOverride: activeManualOverride !== null

    readonly property bool isActiveConnected: activeLiveMonitor !== null

    readonly property string activeCurrentMode: {
        var _m = displayController.monitors
        return displayController.currentMode(activeLiveMonitor)
    }

    readonly property var activeRefreshModes: {
        var _m = displayController.monitors
        if (!activeLiveMonitor) return []
        var curModes = displayController.modesForCurrentResolution(activeLiveMonitor)
        return curModes.slice().sort(function(a, b) {
            return a.parsed.refreshRate - b.parsed.refreshRate
        }).map(function(m) { return m.raw })
    }

    readonly property var activeResolutions: {
        var _m = displayController.monitors
        if (!activeLiveMonitor) return []
        return displayController.availableResolutions(activeLiveMonitor)
    }

    readonly property var activeResolutionPills: {
        var _m = displayController.monitors
        if (!activeLiveMonitor) return []
        return DisplayModel.resolutionOptions(
            activeLiveMonitor.availableModes,
            activeLiveMonitor.width,
            activeLiveMonitor.height
        )
    }

    readonly property var activeScales: {
        var _m = displayController.monitors
        if (!activeLiveMonitor) return []
        return DisplayModel.availableScales(
            scalePresets,
            activeLiveMonitor.width,
            activeLiveMonitor.height
        )
    }

    readonly property int activeScaleIndex: {
        var _m = displayController.monitors
        if (!activeLiveMonitor) return -1
        return DisplayModel.matchingScaleIndex(
            activeScales,
            activeLiveMonitor.scale,
            activeLiveMonitor.width,
            activeLiveMonitor.height
        )
    }

    readonly property var editModeList: {
        var _m = displayController.monitors
        if (!activeLiveMonitor) return []
        var curModes = displayController.modesForCurrentResolution(activeLiveMonitor)
        var base = curModes.length > 0
            ? curModes.map(function(m) { return m.raw })
            : (activeLiveMonitor.availableModes || [])
        if (root.editingProfileKey === "lowBattery") {
            return ["__LOW_OFF__"].concat(base)
        }
        return base
    }

    readonly property var lowBatteryThresholdPresets: [15, 20, 30, 40, 50]

    readonly property var unconfiguredDiscoveredMonitors: {
        var _m = displayController.monitors
        var _c = configuredMonitors
        var res = ProfileModel.matchMonitors(_c, _m)
        return res.unmatched
    }

    // ---- Layout & Mirror derived state ----

    readonly property var layoutDisplays: {
        var list = displayController.monitors || []
        if (pendingMirror !== "on") return list
        var internal = ""
        for (let i = 0; i < list.length; i++) {
            if (list[i] && DisplayModel.isBuiltInName(list[i].name)) {
                internal = list[i].name
                break
            }
        }
        if (!internal) return list
        var out = []
        for (let j = 0; j < list.length; j++) {
            let entry = list[j]
            if (entry && !DisplayModel.isBuiltInName(entry.name)) {
                let copy = {}
                for (let key in entry) copy[key] = entry[key]
                copy.mirrorOf = internal
                entry = copy
            }
            out.push(entry)
        }
        return out
    }

    readonly property var layoutRects: {
        var list = []
        for (let i = 0; i < layoutDisplays.length; i++) {
            let display = layoutDisplays[i]
            if (!display || !(display.width > 0)) continue
            if (display.mirrorOf && display.mirrorOf !== "none") continue
            list.push(DisplayModel.logicalRect(display))
        }
        return list
    }

    readonly property var shownRects: pendingRects || layoutRects

    readonly property var mirroredBy: {
        var map = {}
        for (let i = 0; i < layoutDisplays.length; i++) {
            let display = layoutDisplays[i]
            if (!display || !display.mirrorOf || display.mirrorOf === "none") continue
            if (!map[display.mirrorOf]) map[display.mirrorOf] = []
            map[display.mirrorOf].push(display.name)
        }
        return map
    }

    readonly property bool mirroredNow: {
        var list = displayController.monitors || []
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].mirrorOf && list[i].mirrorOf !== "none") return true
        }
        return false
    }

    readonly property bool mirrorEnabled: pendingMirror !== "" ? pendingMirror === "on" : mirroredNow

    readonly property bool mirrorAvailable: {
        var list = displayController.monitors || []
        var hasInternal = false
        var hasExternal = false
        for (let i = 0; i < list.length; i++) {
            if (!list[i]) continue
            if (DisplayModel.isBuiltInName(list[i].name)) hasInternal = true
            else hasExternal = true
        }
        return hasInternal && hasExternal
    }

    readonly property bool layoutMovable: layoutRects.length > 1
    readonly property bool layoutShown: layoutMovable || mirrorAvailable
    readonly property var mirrorModes: ["mirror", "extend"]

    readonly property int rotateMenuTransform: {
        var list = displayController.monitors || []
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].name === rotateMenuName) return Number(list[i].transform) || 0
        }
        return 0
    }

    readonly property bool showDisplayPicker:
        configuredMonitors.length > 1 || unconfiguredDiscoveredMonitors.length > 0

    readonly property bool showResolutionSection:
        activeConfiguredMonitor !== null && isActiveConnected &&
        (activeResolutionPills.length > 1 || activeResolutions.length > 1)

    // ---- Preferences & Layout Presets derived state ----

    readonly property bool showHzBadge: root.pluginService
        ? Boolean(root.pluginService.showHzBadge)
        : (root.setting("showHzBadge", false) === true)

    readonly property bool shortcutsOn: root.pluginService
        ? Boolean(root.pluginService.barShortcuts)
        : (root.setting("barShortcuts", true) !== false)

    readonly property string switchFeedback: root.pluginService
        ? String(root.pluginService.switchFeedback || "off")
        : ProfileModel.sanitizeFeedback(root.setting("switchFeedback", "off"))

    readonly property var presetsList: root.pluginService
        ? (root.pluginService.presets || [])
        : PresetModel.parsePresetList(root.settings)

    readonly property var liveForPresets: {
        if (root.pluginService && Array.isArray(root.pluginService.liveMonitors) && root.pluginService.liveMonitors.length > 0) {
            return root.pluginService.liveMonitors
        }
        return displayController.monitors || []
    }

    readonly property bool mirroredForPresets: root.pluginService
        ? Boolean(root.pluginService.mirroredNow)
        : root.mirroredNow

    readonly property var matchingPresets: {
        var out = []
        var list = root.presetsList || []
        for (let i = 0; i < list.length; i++) {
            if (PresetModel.resolvePreset(list[i], root.liveForPresets, ProfileModel.matchMonitors).exact) {
                out.push(list[i])
            }
        }
        return out
    }

    readonly property string activePresetName:
        PresetModel.activePresetName(root.presetsList, root.liveForPresets, root.mirroredForPresets, ProfileModel.matchMonitors)

    readonly property bool presetBusy: root.pluginService ? Boolean(root.pluginService.presetBusy) : false
    readonly property string runningPresetName: root.pluginService ? String(root.pluginService.runningPresetName || "") : ""

    readonly property string barScreenName: (iconButton.QsWindow && iconButton.QsWindow.window && iconButton.QsWindow.window.screen)
        ? String(iconButton.QsWindow.window.screen.name || "")
        : ""

    readonly property var barLiveMonitor: {
        var list = root.liveForPresets || []
        if (root.barScreenName !== "") {
            for (let i = 0; i < list.length; i++) {
                if (list[i] && list[i].name === root.barScreenName) return list[i]
            }
        }
        return root.activeLiveMonitor
    }

    readonly property string computedHzBadgeText: (root.showHzBadge && root.barLiveMonitor)
        ? formatChipRate(displayController.currentMode(root.barLiveMonitor))
        : ""

    // Non-readonly so `omarchy agent look plugin --set hzBadgeText=165` can preview it cleanly.
    property string hzBadgeText: root.computedHzBadgeText

    readonly property var feedbackOptions: [
        { value: "off", label: "Off" },
        { value: "osd", label: "OSD" },
        { value: "notification", label: "Notification" }
    ]

    readonly property string barTooltipText: {
        var base = "Display Profiles · " + powerState
        if (activeCurrentMode !== "") {
            base += " · " + modeLabel(activeCurrentMode)
        }
        if (hasActiveManualOverride) {
            base += " · Override"
        }
        if (root.shortcutsOn) {
            base += " · Right-click: AC/Battery · Scroll: Hz"
        }
        return PresetModel.neutralizeMarkup(base)
    }

    Commons.ShellIpc {
        target: "hazem.battery.display"

        function open(): void { root.open() }
        function close(): void { root.close() }
        function show(): void { root.open() }
        function hide(): void { root.close() }
        function toggle(): void { root.toggle() }
        function state(): string { return root.svc("stateJson") }
        function cycleHz(monitor: string): string { return root.svc("cycleHz", monitor) }
        function stepHz(monitor: string, delta: int): string { return root.svc("stepHz", monitor, delta, false) }
        function toggleHz(monitor: string): string { return root.svc("toggleTierRate", monitor) }
        function resetHz(monitor: string): string { return root.svc("resetHz", monitor) }
        function applyProfile(tier: string): string { return root.svc("applyTierProfile", tier) }
        function toggleMirror(): string { return root.svc("toggleMirror") }
        function applyPreset(name: string): string { return root.svc("applyPresetByName", name) }
        function savePreset(name: string): string { return root.svc("saveCurrentAsPreset", name) }
        function listPresets(): string { return root.svc("presetsJson") }
    }

    Connections {
        target: root.pluginService
        function onProfileApplied(entryId, monitorName, mode) {
            if (root.opened) {
                displayController.discoverMonitors()
            }
        }
        function onPresetApplied(name) {
            root.presetStatusMessage = "Applied \"" + name + "\""
            if (root.opened) {
                displayController.discoverMonitors()
            }
        }
        function onPresetFailed(name, reason) {
            root.presetStatusMessage = "Failed \"" + name + "\": " + reason
            if (root.opened) {
                displayController.discoverMonitors()
            }
        }
    }

    DisplayController {
        id: displayController

        onDiscoveryCompleted: function(monitors) {
            root.hasDiscoveredMonitors = true
            root.syncConfiguration()
            if (root.awaitingFreshDiscovery) {
                root.placeQueuedLayout()
            } else if (!root.actionBusy) {
                root.pendingRects = null
                root.pendingMirror = ""
            }
            root.clampCursor()
        }

        onDiscoveryFailed: function(error) {
            if (root.awaitingFreshDiscovery) {
                root.awaitingFreshDiscovery = false
                root.pendingRects = null
                root.pendingMirror = ""
                root.runNextAction()
            }
        }

        onModeApplied: function(monitorName, mode) {
            console.log(
                "[Battery Display Profiles] Mode applied manually:",
                monitorName,
                mode
            )
        }

        onModeApplyFailed: function(monitorName, mode) {
            console.warn(
                "[Battery Display Profiles] Manual mode change failed:",
                monitorName,
                mode
            )
        }
    }

    Process {
        id: actionProc
        stdout: StdioCollector { waitForEnd: true }
        onRunningChanged: {
            if (!running) {
                Qt.callLater(root.runNextAction)
            }
        }
    }

    Process {
        id: textScaleProc
        stdout: StdioCollector { waitForEnd: true }
        onExited: function(exitCode) {
            if (exitCode !== 0 && root.pendingTextSize < 0) root.textSizePreviewIndex = -1
        }
        onRunningChanged: {
            if (running) return
            if (root.pendingTextSize >= 0) {
                let next = root.pendingTextSize
                root.pendingTextSize = -1
                root.setTextSize(next)
            } else if (root.textSizePreviewIndex >= 0 &&
                       root.nearestTextStop(Style.font.baseSize) === root.textSizePreviewIndex) {
                root.textSizePreviewIndex = -1
            }
        }
    }

    // React to monitor hotplug events without polling
    readonly property int screenCount: Quickshell.screens.length
    onScreenCountChanged: {
        displayController.discoverMonitors()
    }

    /*
     * ---------------------------------------------------------
     * Helpers & Configuration sync
     * ---------------------------------------------------------
     */

    function resolvePluginService() {
        if (root.bar && root.bar.shell && typeof root.bar.shell.serviceFor === "function") {
            let svcObj = root.bar.shell.serviceFor(root.moduleName || "hazem.battery.display")
            if (svcObj && svcObj !== root.pluginService) {
                root.pluginService = svcObj
            }
        }
    }

    function svc(methodName) {
        root.resolvePluginService()
        if (!root.pluginService || typeof root.pluginService[methodName] !== "function") {
            return "error: service unavailable"
        }
        var args = Array.prototype.slice.call(arguments, 1)
        return root.pluginService[methodName].apply(root.pluginService, args)
    }

    function barTarget() {
        if (root.barScreenName !== "") return root.barScreenName
        if (root.activeMonitorName !== "") return root.activeMonitorName
        return "focused"
    }

    function savePresetFromUi() {
        var clean = PresetModel.sanitizeName(root.presetNameInput)
        if (clean === "") {
            root.presetStatusMessage = "Enter a preset name first"
            return
        }
        var res = root.svc("saveCurrentAsPreset", clean)
        if (res.indexOf("updated:") === 0) {
            root.presetStatusMessage = "Updated \"" + clean + "\""
            root.presetNameInput = ""
        } else if (res.indexOf("saved:") === 0) {
            root.presetStatusMessage = "Saved \"" + clean + "\""
            root.presetNameInput = ""
        } else {
            root.presetStatusMessage = res
        }
    }

    function applyPresetFromUi(name) {
        var res = root.svc("applyPresetByName", name)
        if (res.indexOf("error:") === 0 || res.indexOf("busy:") === 0) {
            root.presetStatusMessage = res
        } else {
            root.presetStatusMessage = "Applying \"" + name + "\"…"
        }
    }

    function isPresetExactMatch(preset) {
        return PresetModel.resolvePreset(preset, root.liveForPresets, ProfileModel.matchMonitors).exact
    }

    function preferencesSummaryText() {
        var parts = []
        if (root.showHzBadge) parts.push("Hz badge")
        if (root.switchFeedback === "osd") parts.push("OSD")
        else if (root.switchFeedback === "notification") parts.push("Notify")
        return parts.length > 0 ? parts.join(" · ") : "Off"
    }

    onBarChanged: {
        resolvePluginService()
    }

    function displayGlyph(name) {
        if (!name || name === "") return Quickshell.screens.length > 1 ? "󰍺" : "󰍹"
        return DisplayModel.isBuiltInName(name) ? "󰌢" : "󰍹"
    }

    function monitorDisplayTitle(entryOrName) {
        if (entryOrName && typeof entryOrName === "object") {
            let liveById = root.matchedLiveById[entryOrName.id]
            if (liveById) return DisplayModel.displayTitle(liveById, "Built-in Display")
            if (ProfileModel.hasIdentity(entryOrName)) {
                return DisplayModel.displayTitle(entryOrName, "Built-in Display")
            }
            return entryOrName.name || "Display Profiles"
        }
        var live = displayController.findMonitor(entryOrName)
        if (live) return DisplayModel.displayTitle(live, "Built-in Display")
        return entryOrName || "Display Profiles"
    }

    function heroTitleText() {
        if (currentView === "addMonitor") return "Add Monitor"
        if (currentView === "selectResolution") return "Change Resolution"
        if (currentView === "presets") return "Layout Presets"
        if (currentView === "preferences") return "Preferences"
        if (currentView === "editMode") {
            if (editingProfileKey === "ac") return "Power Profile"
            if (editingProfileKey === "lowBattery") return "Low Battery Profile"
            return "Battery Profile"
        }
        if (activeLiveMonitor) return DisplayModel.displayTitle(activeLiveMonitor, "Built-in Display")
        if (activeConfiguredMonitor && ProfileModel.hasIdentity(activeConfiguredMonitor)) {
            return DisplayModel.displayTitle(activeConfiguredMonitor, "Built-in Display")
        }
        if (activeMonitorName !== "") return activeMonitorName
        return "Display Profiles"
    }

    function heroMetaText() {
        if (currentView === "addMonitor") return "SELECT AN OUTPUT TO CONFIGURE"
        if (currentView === "selectResolution") return "CHOOSE RESOLUTION · " + activeMonitorName.toUpperCase()
        if (currentView === "presets") {
            if (root.presetBusy) return "APPLYING " + root.runningPresetName.toUpperCase() + "…"
            if (root.presetStatusMessage !== "") return root.presetStatusMessage.toUpperCase()
            return root.activePresetName !== ""
                ? (root.activePresetName.toUpperCase() + " ACTIVE")
                : "SAVE OR APPLY MULTI-MONITOR LAYOUTS"
        }
        if (currentView === "preferences") return "BAR BADGE, SHORTCUTS & FEEDBACK"
        if (currentView === "editMode") {
            let tierMeta = editingProfileKey === "ac"
                ? "WHEN ON POWER"
                : (editingProfileKey === "lowBattery"
                    ? ("WHEN BATTERY ≤ " + root.lowBatteryThreshold + "%")
                    : "WHEN ON BATTERY")
            return tierMeta + " · " + activeMonitorName.toUpperCase()
        }
        if (activeLiveMonitor) {
            return DisplayModel.displaySpecs(activeLiveMonitor) +
                (activePowerTier === "lowBattery" ? " · LOW BATTERY" : "")
        }
        if (activeConfiguredMonitor && !isActiveConnected) {
            return activeMonitorName.toUpperCase() + " · DISCONNECTED"
        }
        return powerState.toUpperCase() + " POWER ACTIVE"
    }

    function formatChipRate(modeStr) {
        return DisplayModel.formatChipRate(modeStr)
    }

    function formatProfileRate(modeStr) {
        if (!modeStr) return "Unset"
        var p = DisplayModel.parseMode(modeStr)
        return p ? DisplayModel.formatRefreshRate(p.refreshRate) : modeStr
    }

    function formatProfilePillText(label, modeStr, vrrVal, unsetLabel) {
        if (!modeStr) return label + " · " + (unsetLabel || "Unset")
        var vrrCoerced = ProfileModel.coerceVrr(vrrVal)
        var rate = vrrCoerced !== null ? formatChipRate(modeStr) : formatProfileRate(modeStr)
        return label + " · " + rate + (vrrCoerced !== null ? " · VRR" : "")
    }

    function formatProfileTooltip(title, modeStr, vrrVal, fallbackMsg) {
        if (!modeStr) return title + " · " + (fallbackMsg || "Not configured")
        return title + " · " + formatProfileRate(modeStr) + " · VRR: " + ProfileModel.vrrLabel(vrrVal)
    }

    function currentEditedVrr() {
        var conf = activeConfiguredMonitor
        if (!conf) return null
        if (editingProfileKey === "ac") return ProfileModel.coerceVrr(conf.acVrr)
        if (editingProfileKey === "lowBattery") return ProfileModel.coerceVrr(conf.lowBatteryVrr)
        return ProfileModel.coerceVrr(conf.batteryVrr)
    }

    function powerHintText() {
        var conf = activeConfiguredMonitor
        if (!conf) return ""
        var batRate = formatProfileRate(conf.batteryMode) + (conf.batteryVrr !== null ? " (" + ProfileModel.vrrShortLabel(conf.batteryVrr) + ")" : "")
        var acRate = formatProfileRate(conf.acMode) + (conf.acVrr !== null ? " (" + ProfileModel.vrrShortLabel(conf.acVrr) + ")" : "")
        var lowText = conf.lowBatteryMode !== ""
            ? (formatProfileRate(conf.lowBatteryMode) + (conf.lowBatteryVrr !== null ? " (" + ProfileModel.vrrShortLabel(conf.lowBatteryVrr) + ")" : ""))
            : ""
        if (conf.enabled) {
            return "On power, switches to " + acRate +
                " · On battery, " + batRate +
                (lowText !== "" ? (" · Below " + root.lowBatteryThreshold + "%, " + lowText) : "") + "."
        }
        return "Auto-switch is paused (Power: " + acRate +
            " · Battery: " + batRate +
            (lowText !== "" ? (" · ≤" + root.lowBatteryThreshold + "%: " + lowText) : "") + ")."
    }

    function syncConfiguration() {
        var reconciled = ProfileModel.reconcileConfiguration(
            settings,
            displayController.monitors,
            DisplayModel,
            {
                hasDiscoveredMonitors: root.hasDiscoveredMonitors,
                skipEntryId: root.awaitingRevertConfirmation ? root.revertMonitorId : ""
            }
        )
        root.lowBatteryThreshold = reconciled.threshold

        if (!root.hasDiscoveredMonitors) {
            root.configuredMonitors = reconciled.entries
            if (reconciled.entries.length > 0 && root.activeMonitorId === "") {
                root.activeMonitorId = reconciled.entries[0].id || reconciled.entries[0].name
            }
            return
        }

        var parsed = reconciled.entries
        var byId = reconciled.byId
        var needsPersist = reconciled.needsPersist

        root.matchedLiveById = byId
        root.configuredMonitors = parsed

        if (parsed.length > 0) {
            let found = false
            for (let k = 0; k < parsed.length; k++) {
                if (parsed[k].id === root.activeMonitorId) {
                    found = true
                    break
                }
            }
            if (!found) {
                let preferred = displayController.autoDetectMonitor()
                let preferredId = ""
                if (preferred) {
                    for (let m = 0; m < parsed.length; m++) {
                        if (byId[parsed[m].id] === preferred) {
                            preferredId = parsed[m].id
                            break
                        }
                    }
                }
                root.activeMonitorId = preferredId !== "" ? preferredId : parsed[0].id
            }
        } else {
            root.activeMonitorId = ""
        }

        if (needsPersist) {
            root.persistSettings()
        }
    }

    onSettingsChanged: {
        root.syncConfiguration()
    }

    Component.onCompleted: {
        root.resolvePluginService()
        root.syncConfiguration()
        displayController.discoverMonitors()
    }

    function persistSettings() {
        var entry = {}
        if (root.settings && typeof root.settings === "object") {
            for (let key in root.settings) {
                if (key !== "id" && key !== "monitors" && key !== "monitor" && key !== "acMode" && key !== "batteryMode" && key !== "lowBatteryThreshold") {
                    entry[key] = root.settings[key]
                }
            }
        }

        entry.monitors = root.configuredMonitors
        entry.lowBatteryThreshold = ProfileModel.sanitizeThreshold(root.lowBatteryThreshold)

        if (root.configuredMonitors.length > 0) {
            entry.monitor = root.configuredMonitors[0].name
            entry.acMode = root.configuredMonitors[0].acMode
            entry.batteryMode = root.configuredMonitors[0].batteryMode
        } else {
            entry.monitor = ""
            entry.acMode = ""
            entry.batteryMode = ""
        }

        root.settings = entry

        var modName = root.moduleName || "hazem.battery.display"
        if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
            root.bar.shell.updateEntryInline(modName, entry)
        }
    }

    function open() {
        root.resolvePluginService()
        root.closeRotateMenu()
        root.currentView = "main"
        root.editingProfileKey = ""
        root.cursorActive = false
        root.focusSection = landingSection()
        root.selectedIndex = sectionFirstIndex(root.focusSection)
        displayController.discoverMonitors()
        root.controller.show()
    }

    function close() {
        root.closeRotateMenu()
        root.currentView = "main"
        root.editingProfileKey = ""
        root.cursorActive = false
        if (!textScaleProc.running) root.textSizePreviewIndex = -1
        root.controller.hide()
    }

    function navigateTo(view, profileKey) {
        root.closeRotateMenu()
        root.currentView = view
        root.editingProfileKey = profileKey || ""
        root.presetStatusMessage = ""
        root.presetInputFocused = false
        root.cursorActive = false
        if (view === "main") {
            root.focusSection = landingSection()
            root.selectedIndex = sectionFirstIndex(root.focusSection)
        } else if (view === "presets") {
            root.focusSection = "list"
            root.selectedIndex = 0
        } else if (view === "preferences") {
            root.focusSection = "badge"
            root.selectedIndex = 0
        } else {
            root.focusSection = "list"
            root.selectedIndex = 0
        }
    }

    function modeLabel(mode) {
        return DisplayModel.modeLabel(mode)
    }

    function isCurrentMode(mode) {
        return displayController.modesEquivalent(mode, root.activeCurrentMode)
    }

    function selectMode(mode) {
        if (isCurrentMode(mode) || !root.isActiveConnected) return
        root.resolvePluginService()
        if (root.pluginService && typeof root.pluginService.setManualOverride === "function" &&
            root.activeConfiguredMonitor && root.activeConfiguredMonitor.enabled) {
            root.pluginService.setManualOverride(root.activeMonitorId, mode)
        } else {
            displayController.applyMode(root.activeMonitorName, mode)
        }
    }

    function clearActiveOverride() {
        root.resolvePluginService()
        if (root.pluginService && typeof root.pluginService.clearManualOverride === "function") {
            root.pluginService.clearManualOverride(root.activeMonitorId)
        }
    }

    function updateConfiguredEntry(entryId, mutator) {
        var list = []
        var updated = false
        for (let i = 0; i < root.configuredMonitors.length; i++) {
            let copy = ProfileModel.cloneEntry(root.configuredMonitors[i])
            if (copy.id === entryId) {
                mutator(copy)
                updated = true
            }
            list.push(copy)
        }
        if (updated) {
            root.configuredMonitors = list
        }
        return updated
    }

    function applyResolutionDims(targetW, targetH) {
        if (!root.activeConfiguredMonitor || !root.activeLiveMonitor) return

        var targetMode = ProfileModel.powerSource(root.activePowerTier) === "battery"
            ? displayController.lowestModeForResolution(root.activeLiveMonitor, targetW, targetH)
            : displayController.highestModeForResolution(root.activeLiveMonitor, targetW, targetH)

        if (!targetMode || isCurrentMode(targetMode)) {
            if (root.currentView !== "main") root.navigateTo("main")
            return
        }

        root.preChangeMode = root.activeCurrentMode
        root.revertMonitorId = root.activeMonitorId
        root.revertMonitorName = root.activeMonitorName
        root.revertCountdown = 15
        root.awaitingRevertConfirmation = true

        displayController.applyMode(root.activeMonitorName, targetMode)

        var newAcMode = displayController.highestModeForResolution(root.activeLiveMonitor, targetW, targetH)
        var newBatMode = displayController.lowestModeForResolution(root.activeLiveMonitor, targetW, targetH)

        root.updateConfiguredEntry(root.activeMonitorId, function(copy) {
            copy.acMode = newAcMode
            copy.batteryMode = newBatMode
            if (copy.lowBatteryMode !== "") {
                copy.lowBatteryMode = newBatMode
            }
        })
        if (root.currentView !== "main") root.navigateTo("main")
    }

    function selectResolution(resItem) {
        if (!resItem) return
        applyResolutionDims(resItem.width, resItem.height)
    }

    function selectResolutionString(resStr) {
        var match = /^(\d+)x(\d+)$/.exec(String(resStr || ""))
        if (!match) return
        applyResolutionDims(Number(match[1]), Number(match[2]))
    }

    function confirmKeepResolution() {
        root.awaitingRevertConfirmation = false
        root.preChangeMode = ""
        root.revertMonitorId = ""
        root.revertMonitorName = ""
        root.persistSettings()
    }

    function revertResolution() {
        var targetId = root.revertMonitorId
        var targetMon = root.revertMonitorName
        var targetMode = root.preChangeMode

        root.awaitingRevertConfirmation = false
        root.preChangeMode = ""
        root.revertMonitorId = ""
        root.revertMonitorName = ""

        if (targetMon !== "" && targetMode !== "") {
            displayController.applyMode(targetMon, targetMode)

            let parsed = displayController.parseMode(targetMode)
            if (parsed) {
                let live = (targetId !== "" && root.matchedLiveById[targetId])
                    ? root.matchedLiveById[targetId]
                    : displayController.findMonitor(targetMon)
                if (live) {
                    let oldAc = displayController.highestModeForResolution(live, parsed.width, parsed.height)
                    let oldBat = displayController.lowestModeForResolution(live, parsed.width, parsed.height)

                    let updated = root.updateConfiguredEntry(targetId, function(copy) {
                        copy.acMode = oldAc
                        copy.batteryMode = oldBat
                        if (copy.lowBatteryMode !== "") {
                            copy.lowBatteryMode = oldBat
                        }
                    })
                    if (updated) {
                        root.persistSettings()
                    }
                }
            }
        }
    }

    function toggleActiveMonitorEnabled() {
        if (!root.activeConfiguredMonitor) return
        if (root.updateConfiguredEntry(root.activeMonitorId, function(copy) {
            copy.enabled = !copy.enabled
        })) {
            root.persistSettings()
        }
    }

    function toggleActiveBrightnessMemory() {
        if (!root.activeConfiguredMonitor) return
        if (root.updateConfiguredEntry(root.activeMonitorId, function(copy) {
            copy.brightnessMemory = !copy.brightnessMemory
        })) {
            root.persistSettings()
        }
    }

    function removeActiveMonitor() {
        if (!root.activeConfiguredMonitor) return
        var list = []
        for (let i = 0; i < root.configuredMonitors.length; i++) {
            if (root.configuredMonitors[i].id !== root.activeMonitorId) {
                list.push(root.configuredMonitors[i])
            }
        }
        root.configuredMonitors = list
        root.activeMonitorId = list.length > 0 ? list[0].id : ""
        root.persistSettings()
    }

    function addDiscoveredMonitor(mon) {
        if (!mon || !mon.name) return
        var list = []
        for (let i = 0; i < root.configuredMonitors.length; i++) {
            list.push(ProfileModel.cloneEntry(root.configuredMonitors[i]))
        }
        var newEntry = ProfileModel.createEntryFromMonitor(
            mon,
            displayController.highestMode(mon),
            displayController.lowestMode(mon)
        )
        list.push(newEntry)
        var idRes = ProfileModel.ensureIds(list)
        var addedEntry = idRes.entries[idRes.entries.length - 1]
        root.configuredMonitors = idRes.entries
        root.activeMonitorId = addedEntry.id
        root.navigateTo("main")
        root.persistSettings()
    }

    function saveEditedMode(mode) {
        if (!root.activeConfiguredMonitor || root.editingProfileKey === "") return
        var norm = (mode === "__LOW_OFF__") ? "" : displayController.normalizeMode(mode)
        if (root.updateConfiguredEntry(root.activeMonitorId, function(copy) {
            if (root.editingProfileKey === "ac") copy.acMode = norm
            else if (root.editingProfileKey === "battery") copy.batteryMode = norm
            else if (root.editingProfileKey === "lowBattery") copy.lowBatteryMode = norm
        })) {
            root.navigateTo("main")
            root.persistSettings()
        }
    }

    function saveEditedVrr(vrrVal) {
        if (!root.activeConfiguredMonitor || root.editingProfileKey === "") return
        var coerced = ProfileModel.coerceVrr(vrrVal)
        if (root.updateConfiguredEntry(root.activeMonitorId, function(copy) {
            if (root.editingProfileKey === "ac") copy.acVrr = coerced
            else if (root.editingProfileKey === "battery") copy.batteryVrr = coerced
            else if (root.editingProfileKey === "lowBattery") copy.lowBatteryVrr = coerced
        })) {
            root.persistSettings()
        }
    }

    function saveLowBatteryThreshold(pct) {
        var next = ProfileModel.sanitizeThreshold(pct)
        if (next === root.lowBatteryThreshold) return
        root.lowBatteryThreshold = next
        root.persistSettings()
    }

    /*
     * ---------------------------------------------------------
     * Text size, Scale & Layout Actions (Omarchy CLIs)
     * ---------------------------------------------------------
     */

    function markReflowing() {
        root.reflowingText = true
        reflowSettle.restart()
    }

    function nearestTextStop(px) {
        var best = 0
        var bestDist = 1e9
        for (let i = 0; i < textSizeStops.length; i++) {
            let d = Math.abs(textSizeStops[i] - px)
            if (d < bestDist) {
                bestDist = d
                best = i
            }
        }
        return best
    }

    function currentTextIndex() {
        return textSizePreviewIndex >= 0 ? textSizePreviewIndex : nearestTextStop(Style.font.baseSize)
    }

    function displayedTextPx() {
        return textSizePreviewIndex >= 0 ? textSizeStops[textSizePreviewIndex] : Style.font.baseSize
    }

    function setTextSize(px) {
        if (textScaleProc.running) {
            pendingTextSize = px
            return
        }
        pendingTextSize = -1
        textScaleProc.command = ["omarchy-display-text-size", String(px)]
        textScaleProc.running = true
    }

    function applyTextSizeStop(idx) {
        idx = Math.max(0, Math.min(textSizeStops.length - 1, Math.round(idx)))
        markReflowing()
        textSizePreviewIndex = idx
        setTextSize(textSizeStops[idx])
    }

    function adjustTextSize(deltaSteps) {
        applyTextSizeStop(currentTextIndex() + deltaSteps)
    }

    function runAction(command) {
        if (actionBusy) {
            queuedActions = queuedActions.concat([{ command: command }])
            return
        }
        actionProc.command = command
        actionProc.running = true
    }

    function runNextAction() {
        if (actionProc.running || awaitingFreshDiscovery) return
        if (queuedActions.length === 0) {
            displayController.discoverMonitors()
            return
        }
        var next = queuedActions[0]
        if (next.layout) {
            awaitingFreshDiscovery = true
            displayController.discoverMonitors()
            return
        }
        queuedActions = queuedActions.slice(1)
        actionProc.command = next.command
        actionProc.running = true
    }

    function placeQueuedLayout() {
        awaitingFreshDiscovery = false
        var next = queuedActions[0]
        queuedActions = queuedActions.slice(1)
        var rects = next.layout()
        if (rects && !DisplayModel.sameLayout(rects, DisplayModel.normalizeLayout(DisplayModel.copyRects(layoutRects)))) {
            pendingRects = rects
            actionProc.command = layoutCommand(rects)
            actionProc.running = true
        } else {
            runNextAction()
        }
    }

    function setScale(name, scale) {
        runAction(["omarchy-hyprland-monitor-scaling", "--monitor", name, String(scale)])
    }

    function setMirror(enabled) {
        if (enabled === mirrorEnabled) return
        pendingMirror = enabled ? "on" : "off"
        runAction(["omarchy-hyprland-monitor-internal-mirror", enabled ? "on" : "off"])
    }

    function setRotation(name, degrees) {
        runAction(["omarchy-hyprland-monitor-rotate", "--monitor", name, String(degrees)])
    }

    function layoutCommand(rects) {
        var args = ["omarchy-hyprland-monitor-layout"]
        for (let i = 0; i < rects.length; i++) {
            args.push(rects[i].name + "=" + rects[i].x + "x" + rects[i].y)
        }
        return args
    }

    function applyLayout(place) {
        var rects = place()
        if (!rects || DisplayModel.sameLayout(rects, DisplayModel.normalizeLayout(DisplayModel.copyRects(layoutRects)))) return
        pendingRects = rects
        if (actionBusy) queuedActions = queuedActions.concat([{ layout: place }])
        else runAction(layoutCommand(rects))
    }

    function placeShown(side) {
        if (!activeLiveMonitor || !layoutMovable) return
        var name = activeLiveMonitor.name
        applyLayout(function() { return DisplayModel.placeDisplay(layoutRects, name, side) })
    }

    function openRotateMenu(name, item, x, y) {
        var content = panel.loadedContent
        if (!content || !item) return
        var spot = item.mapToItem(content, x, y)
        rotateMenuName = name
        rotateMenuX = spot.x
        rotateMenuY = spot.y
        rotateMenuIndex = rotateMenuTransform % 4
    }

    function openRotateMenuForShown() {
        var content = panel.loadedContent
        if (!activeLiveMonitor || !content) return
        var map = content.layoutMap
        if (map && map.visible) openRotateMenu(activeLiveMonitor.name, map, map.width / 2, map.height / 2)
        else openRotateMenu(activeLiveMonitor.name, content, content.width / 2, Style.space(60))
    }

    function applyRotateMenu() {
        if (rotateMenuName !== "") {
            setRotation(rotateMenuName, rotateMenuIndex * 90)
            closeRotateMenu()
        }
    }

    function closeRotateMenu() {
        rotateMenuName = ""
    }

    /*
     * ---------------------------------------------------------
     * Unified keyboard + mouse cursor navigation
     * ---------------------------------------------------------
     */

    readonly property var mainSections: {
        var list = []
        if (showDisplayPicker) list.push("displays")
        list.push("textsize")
        if (activeConfiguredMonitor !== null) {
            if (isActiveConnected && activeScales.length > 0) list.push("scale")
            if (showResolutionSection) list.push("resolution")
            if (awaitingRevertConfirmation) list.push("revert")
            if (isActiveConnected && activeRefreshModes.length > 0) {
                list.push("refresh")
                if (hasActiveManualOverride) list.push("override")
            }
            list.push("profiles")
            if (layoutShown) {
                if (mirrorAvailable) list.push("mirror")
                if (layoutMovable) list.push("layout")
            }
            list.push("presets")
        } else {
            list.push("empty")
        }
        list.push("preferences")
        return list
    }

    function sectionItemCount(section) {
        if (section === "displays") {
            return configuredMonitors.length + (unconfiguredDiscoveredMonitors.length > 0 ? 1 : 0)
        }
        if (section === "textsize") return 0
        if (section === "scale") return activeScales.length
        if (section === "resolution") {
            return activeResolutionPills.length > 1 ? activeResolutionPills.length : 1
        }
        if (section === "revert") return 2
        if (section === "refresh") return activeRefreshModes.length
        if (section === "override") return 1
        if (section === "profiles") return 5
        if (section === "mirror") return mirrorModes.length
        if (section === "layout") return 1
        if (section === "presets") return matchingPresets.length + 1
        if (section === "preferences") return 1
        if (section === "empty") return 1
        return 0
    }

    function sectionFirstIndex(section) {
        if (section === "textsize") return -1
        if (section === "displays") {
            for (let i = 0; i < configuredMonitors.length; i++) {
                if (configuredMonitors[i].id === activeMonitorId) return i
            }
            return 0
        }
        if (section === "mirror") return mirrorEnabled ? 1 : 0
        return 0
    }

    function landingSection() {
        var sections = mainSections
        var preferred = ["scale", "refresh", "textsize"]
        for (let i = 0; i < preferred.length; i++) {
            if (sections.indexOf(preferred[i]) >= 0) return preferred[i]
        }
        return sections.length > 0 ? sections[0] : ""
    }

    function clampCursor() {
        if (currentView !== "main") return
        var sections = mainSections
        if (!sections || sections.length === 0) return
        if (sections.indexOf(focusSection) < 0) {
            focusSection = sections[0]
            selectedIndex = sectionFirstIndex(focusSection)
            return
        }
        if (focusSection === "textsize") {
            selectedIndex = -1
        } else {
            let count = sectionItemCount(focusSection)
            if (selectedIndex < 0 || selectedIndex >= count) selectedIndex = 0
        }
    }

    function subViewItemCount() {
        if (currentView === "editMode") return editModeList.length
        if (currentView === "selectResolution") return activeResolutions.length
        if (currentView === "addMonitor") return unconfiguredDiscoveredMonitors.length
        if (currentView === "presets") return presetsList.length
        if (currentView === "preferences") return 3
        return 0
    }

    function pointAt(section, index) {
        if (root.reflowingText) return
        root.cursorActive = true
        root.focusSection = section
        root.selectedIndex = index
    }

    function moveCursor(dx, dy) {
        if (rotateMenuName !== "") {
            if (dy !== 0) rotateMenuIndex = Math.max(0, Math.min(3, rotateMenuIndex + dy))
            return
        }

        if (currentView === "editMode") {
            if (!cursorActive) {
                cursorActive = true
                focusSection = editModeList.length > 0 ? "list" : "vrr"
                selectedIndex = 0
                return
            }
            if (dy !== 0) {
                if (focusSection === "list") {
                    if (selectedIndex + dy >= 0 && selectedIndex + dy < editModeList.length) {
                        selectedIndex += dy
                    } else if (dy > 0) {
                        focusSection = "vrr"
                        selectedIndex = 0
                    }
                } else if (focusSection === "vrr") {
                    if (dy < 0 && editModeList.length > 0) {
                        focusSection = "list"
                        selectedIndex = editModeList.length - 1
                    } else if (dy > 0 && editingProfileKey === "lowBattery") {
                        focusSection = "threshold"
                        selectedIndex = 0
                    }
                } else if (focusSection === "threshold") {
                    if (dy < 0) {
                        focusSection = "vrr"
                        selectedIndex = 0
                    }
                }
            } else if (dx !== 0) {
                if (focusSection === "vrr") {
                    selectedIndex = Math.max(0, Math.min(ProfileModel.VRR_OPTIONS.length - 1, selectedIndex + dx))
                } else if (focusSection === "threshold") {
                    selectedIndex = Math.max(0, Math.min(lowBatteryThresholdPresets.length - 1, selectedIndex + dx))
                }
            }
            return
        }

        if (currentView === "preferences") {
            if (!cursorActive) {
                cursorActive = true
                focusSection = "badge"
                selectedIndex = 0
                return
            }
            let prefOrder = ["badge", "shortcuts", "feedback"]
            let pIdx = prefOrder.indexOf(focusSection)
            if (pIdx < 0) pIdx = 0
            if (dy !== 0) {
                let nextPref = Math.max(0, Math.min(prefOrder.length - 1, pIdx + dy))
                focusSection = prefOrder[nextPref]
                selectedIndex = focusSection === "feedback"
                    ? Math.max(0, root.feedbackOptions.map(function(o) { return o.value }).indexOf(root.switchFeedback))
                    : 0
            } else if (dx !== 0 && focusSection === "feedback") {
                selectedIndex = Math.max(0, Math.min(root.feedbackOptions.length - 1, selectedIndex + dx))
            }
            return
        }

        if (currentView !== "main") {
            let total = subViewItemCount()
            if (total <= 0) return
            if (!cursorActive) {
                cursorActive = true
                focusSection = "list"
                selectedIndex = 0
                return
            }
            if (dy !== 0) {
                selectedIndex = Math.max(0, Math.min(total - 1, selectedIndex + dy))
            }
            return
        }

        var sections = mainSections
        if (!sections || sections.length === 0) return

        if (!cursorActive || sections.indexOf(focusSection) < 0) {
            cursorActive = true
            focusSection = landingSection()
            selectedIndex = sectionFirstIndex(focusSection)
            return
        }

        if (dy !== 0) {
            let sIdx = sections.indexOf(focusSection)
            let nextIdx = Math.max(0, Math.min(sections.length - 1, sIdx + dy))
            if (nextIdx !== sIdx) {
                focusSection = sections[nextIdx]
                selectedIndex = sectionFirstIndex(focusSection)
            }
            return
        }

        if (dx !== 0) {
            if (focusSection === "textsize") {
                adjustTextSize(dx)
                return
            }
            if (focusSection === "displays") {
                let countDisp = sectionItemCount("displays")
                let nextDisp = Math.max(0, Math.min(countDisp - 1, selectedIndex + dx))
                selectedIndex = nextDisp
                if (nextDisp < configuredMonitors.length) {
                    root.activeMonitorId = configuredMonitors[nextDisp].id
                }
                return
            }
            let count = sectionItemCount(focusSection)
            if (count > 1) {
                selectedIndex = Math.max(0, Math.min(count - 1, selectedIndex + dx))
            }
        }
    }

    function activateCursor() {
        if (rotateMenuName !== "") {
            applyRotateMenu()
            return
        }
        if (!cursorActive) return

        if (currentView === "editMode") {
            if (focusSection === "list" && selectedIndex >= 0 && selectedIndex < editModeList.length) {
                saveEditedMode(editModeList[selectedIndex])
            } else if (focusSection === "vrr" && selectedIndex >= 0 && selectedIndex < ProfileModel.VRR_OPTIONS.length) {
                saveEditedVrr(ProfileModel.VRR_OPTIONS[selectedIndex].value)
            } else if (focusSection === "threshold" && selectedIndex >= 0 && selectedIndex < lowBatteryThresholdPresets.length) {
                saveLowBatteryThreshold(lowBatteryThresholdPresets[selectedIndex])
            }
            return
        }
        if (currentView === "selectResolution") {
            if (selectedIndex >= 0 && selectedIndex < activeResolutions.length) {
                selectResolution(activeResolutions[selectedIndex])
            }
            return
        }
        if (currentView === "addMonitor") {
            if (selectedIndex >= 0 && selectedIndex < unconfiguredDiscoveredMonitors.length) {
                addDiscoveredMonitor(unconfiguredDiscoveredMonitors[selectedIndex])
            }
            return
        }

        if (currentView === "presets") {
            if (selectedIndex >= 0 && selectedIndex < presetsList.length) {
                let chosen = presetsList[selectedIndex]
                if (root.isPresetExactMatch(chosen)) {
                    root.applyPresetFromUi(chosen.name)
                }
            }
            return
        }
        if (currentView === "preferences") {
            if (focusSection === "badge") {
                root.svc("setShowHzBadge", !root.showHzBadge)
            } else if (focusSection === "shortcuts") {
                root.svc("setBarShortcuts", !root.shortcutsOn)
            } else if (focusSection === "feedback" && selectedIndex >= 0 && selectedIndex < root.feedbackOptions.length) {
                root.svc("setSwitchFeedback", root.feedbackOptions[selectedIndex].value)
            }
            return
        }

        if (focusSection === "displays") {
            if (selectedIndex >= 0 && selectedIndex < configuredMonitors.length) {
                root.activeMonitorId = configuredMonitors[selectedIndex].id
            } else if (unconfiguredDiscoveredMonitors.length > 0 && selectedIndex === configuredMonitors.length) {
                root.navigateTo("addMonitor")
            }
        } else if (focusSection === "scale") {
            if (activeLiveMonitor && selectedIndex >= 0 && selectedIndex < activeScales.length) {
                setScale(activeLiveMonitor.name, activeScales[selectedIndex])
            }
        } else if (focusSection === "resolution") {
            if (activeResolutionPills.length > 1 && selectedIndex >= 0 && selectedIndex < activeResolutionPills.length) {
                selectResolutionString(activeResolutionPills[selectedIndex])
            } else {
                navigateTo("selectResolution")
            }
        } else if (focusSection === "revert") {
            if (selectedIndex === 0) confirmKeepResolution()
            else if (selectedIndex === 1) revertResolution()
        } else if (focusSection === "refresh") {
            if (selectedIndex >= 0 && selectedIndex < activeRefreshModes.length) {
                selectMode(activeRefreshModes[selectedIndex])
            }
        } else if (focusSection === "override") {
            clearActiveOverride()
        } else if (focusSection === "profiles") {
            if (selectedIndex === 0) navigateTo("editMode", "ac")
            else if (selectedIndex === 1) navigateTo("editMode", "battery")
            else if (selectedIndex === 2) navigateTo("editMode", "lowBattery")
            else if (selectedIndex === 3) toggleActiveMonitorEnabled()
            else if (selectedIndex === 4) toggleActiveBrightnessMemory()
        } else if (focusSection === "mirror") {
            if (selectedIndex >= 0 && selectedIndex < mirrorModes.length) {
                setMirror(mirrorModes[selectedIndex] === "mirror")
            }
        } else if (focusSection === "presets") {
            if (selectedIndex >= 0 && selectedIndex < matchingPresets.length) {
                root.applyPresetFromUi(matchingPresets[selectedIndex].name)
            } else {
                root.navigateTo("presets")
            }
        } else if (focusSection === "preferences") {
            root.navigateTo("preferences")
        } else if (focusSection === "empty") {
            navigateTo("addMonitor")
        }
    }

    function ensureCursorVisible(item) {
        var scrollArea = panel.loadedContent ? panel.loadedContent.scrollArea : null
        if (!item || !scrollArea) return
        var flick = scrollArea.contentItem
        if (!flick || flick.contentY === undefined) return
        var pt = item.mapToItem(flick.contentItem || flick, 0, 0)
        var top = pt.y
        var bottom = top + (item.height || 0)
        var viewTop = flick.contentY
        var viewBottom = viewTop + flick.height
        var margin = Style.space(6)
        var maxY = Math.max(0, flick.contentHeight - flick.height)
        if (top < viewTop + margin) flick.contentY = Math.max(0, top - margin)
        else if (bottom > viewBottom - margin) flick.contentY = Math.min(maxY, bottom + margin - flick.height)
    }

    /*
     * ---------------------------------------------------------
     * Bar button
     * ---------------------------------------------------------
     */

    BarIconButton {
        id: iconButton

        anchors.fill: parent
        bar: root.bar

        text: Quickshell.screens.length > 1 ? "󰍺" : "󰍹"
        labelText: root.hzBadgeText
        tooltipText: root.barTooltipText

        onPressed: function(button) {
            if (button === Qt.RightButton && root.shortcutsOn) {
                root.svc("toggleTierRate", root.barTarget())
            } else {
                root.toggle()
            }
        }

        onWheelMoved: function(delta) {
            if (!root.shortcutsOn) return
            var w = Util.wheelSteps(root.wheelAccumulator, delta)
            root.wheelAccumulator = w.remainder
            if (w.steps !== 0) {
                root.svc("stepHz", root.barTarget(), w.steps, false)
            }
        }
    }

    /*
     * ---------------------------------------------------------
     * Panel
     * ---------------------------------------------------------
     */

    KeyboardPanel {
        id: panel

        anchorItem: iconButton
        owner: root
        bar: root.bar
        open: root.opened
        focusTarget: panel.loadedContent

        contentWidth: panel.fittedContentWidth(Style.space(380))
        contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(860))

        content: PanelKeyCatcher {
            id: keyCatcher
            property alias scrollArea: scrollArea
            property alias layoutMap: layoutMap
            property alias presetsView: presetsViewItem
            anchors.fill: parent
            implicitHeight: panelColumn.implicitHeight

            reorderable: root.rotateMenuName === "" && root.cursorActive && root.focusSection === "layout"
            reorderableSideways: reorderable
            onReorderRequested: function(dy) { root.placeShown(dy < 0 ? "above" : "below") }
            onReorderSidewaysRequested: function(dx) { root.placeShown(dx < 0 ? "left" : "right") }
            onTextKey: function(t) {
                if (root.presetInputFocused) return
                if ((t === "r" || t === "R") && root.currentView === "main" && root.rotateMenuName === "") {
                    root.openRotateMenuForShown()
                    return
                }
                if (root.currentView === "presets") {
                    if (t === "n" || t === "N") {
                        presetsView.focusNameField()
                    } else if ((t === "a" || t === "A") && root.selectedIndex >= 0 && root.selectedIndex < root.presetsList.length) {
                        let pAuto = root.presetsList[root.selectedIndex]
                        root.svc("setPresetAutoApply", pAuto.name, !pAuto.autoApply)
                    } else if ((t === "d" || t === "D") && root.selectedIndex >= 0 && root.selectedIndex < root.presetsList.length) {
                        let pDel = root.presetsList[root.selectedIndex]
                        root.svc("deletePreset", pDel.name)
                    }
                }
            }
            onMoveRequested: function(dx, dy) {
                if (root.presetInputFocused) return
                root.moveCursor(dx, dy)
            }
            onActivateRequested: {
                if (root.presetInputFocused) {
                    root.savePresetFromUi()
                    return
                }
                root.activateCursor()
            }
            onCloseRequested: {
                if (root.presetInputFocused) {
                    keyCatcher.forceActiveFocus()
                } else if (root.rotateMenuName !== "") {
                    root.closeRotateMenu()
                } else if (root.currentView !== "main") {
                    root.navigateTo("main")
                } else {
                    root.close()
                }
            }
            onTabRequested: function(direction) { root.switchPanel(direction) }

            ScrollView {
                id: scrollArea
                anchors.fill: parent
                clip: true

                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                ScrollBar.vertical.policy: panelColumn.implicitHeight > height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                Binding {
                    target: scrollArea.contentItem
                    property: "interactive"
                    value: panelColumn.implicitHeight > scrollArea.height
                }

                Column {
                    id: panelColumn
                    width: scrollArea.availableWidth
                    spacing: Style.space(14)

                    readonly property real sliderInset: Math.round((textSizeRow.height - textSizeSlider.trackHeight) / 2)

                    /*
                     * -------------------------------------------------
                     * Hero Header (Display title, specs, icon picker)
                     * -------------------------------------------------
                     */

                    Item {
                        width: parent.width
                        implicitHeight: Math.max(
                            heroIcon.implicitHeight,
                            heroLabels.implicitHeight,
                            heroTrailing.implicitHeight
                        )

                        PlainText {
                            id: heroIcon
                            text: root.currentView === "main"
                                ? root.displayGlyph(root.activeMonitorName)
                                : (root.currentView === "editMode"
                                    ? (root.editingProfileKey === "ac" ? "󰚥" : (root.editingProfileKey === "lowBattery" ? "󰂃" : "󰂁"))
                                    : (root.currentView === "addMonitor" ? "󰐕"
                                        : (root.currentView === "presets" ? "󰍺"
                                            : (root.currentView === "preferences" ? "󰒓" : "󰍹"))))
                            font.pixelSize: Style.font.display
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Column {
                            id: heroLabels
                            anchors.left: heroIcon.right
                            anchors.leftMargin: Style.heroTitleInset(heroIcon.width)
                            anchors.right: heroTrailing.visible ? heroTrailing.left : parent.right
                            anchors.rightMargin: Style.space(8)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Style.space(2)

                            PlainText {
                                width: parent.width
                                text: root.heroTitleText()
                                font.pixelSize: Style.font.title
                                font.bold: true
                                elide: Text.ElideRight
                            }

                            PlainText {
                                width: parent.width
                                visible: text !== ""
                                text: root.heroMetaText()
                                color: root.dimFg
                                font.pixelSize: Style.font.caption
                                font.bold: true
                                font.letterSpacing: 1.2
                                elide: Text.ElideRight
                            }
                        }

                        Item {
                            id: heroTrailing
                            visible: root.currentView !== "main" || root.showDisplayPicker
                            anchors.right: parent.right
                            anchors.rightMargin: root.currentView === "main" ? Style.space(6) : 0
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: root.currentView === "main" ? pickerRow.implicitWidth : heroBackBtn.implicitWidth
                            implicitHeight: root.currentView === "main" ? pickerRow.implicitHeight : heroBackBtn.implicitHeight

                            // Sleek icon switcher matching omarchy.monitor
                            Row {
                                id: pickerRow
                                visible: root.currentView === "main" && root.showDisplayPicker
                                spacing: Style.space(14)

                                Repeater {
                                    model: root.configuredMonitors

                                    Item {
                                        id: pickSlot
                                        required property var modelData
                                        required property int index

                                        readonly property bool isSelected: modelData.id === root.activeMonitorId
                                        readonly property bool isConn: {
                                            var _m = displayController.monitors
                                            return !!root.matchedLiveById[modelData.id]
                                        }
                                        readonly property bool picked: root.cursorActive && root.focusSection === "displays" && root.selectedIndex === index
                                        readonly property bool hot: pickMouse.containsMouse || picked
                                        onPickedChanged: if (picked) root.ensureCursorVisible(pickSlot)

                                        implicitWidth: pickGlyph.implicitWidth
                                        implicitHeight: pickGlyph.implicitHeight

                                        PlainText {
                                            id: pickGlyph
                                            text: root.displayGlyph(pickSlot.modelData.name)
                                            color: pickSlot.isSelected
                                                ? root.accentColor
                                                : (pickSlot.hot ? root.fg : Qt.darker(root.fg, pickSlot.isConn ? 1.55 : 2.1))
                                            font.pixelSize: Style.font.icon
                                        }

                                        MouseArea {
                                            id: pickMouse
                                            anchors.fill: parent
                                            anchors.margins: -Style.space(6)
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.activeMonitorId = pickSlot.modelData.id
                                            onContainsMouseChanged: if (containsMouse) root.pointAt("displays", pickSlot.index)
                                        }

                                        PanelToolTip {
                                            visible: pickMouse.containsMouse
                                            fontFamily: root.uiFontFamily
                                            text: root.monitorDisplayTitle(pickSlot.modelData) +
                                                " · " + pickSlot.modelData.name +
                                                (pickSlot.isConn ? "" : " (Disconnected)")
                                        }
                                    }
                                }

                                // Compact "+" glyph when an unconfigured external display is plugged in
                                Item {
                                    id: addPickSlot
                                    visible: root.unconfiguredDiscoveredMonitors.length > 0
                                    readonly property bool picked: root.cursorActive && root.focusSection === "displays" && root.selectedIndex === root.configuredMonitors.length
                                    readonly property bool hot: addPickMouse.containsMouse || picked
                                    onPickedChanged: if (picked) root.ensureCursorVisible(addPickSlot)

                                    implicitWidth: addPickGlyph.implicitWidth
                                    implicitHeight: addPickGlyph.implicitHeight

                                    PlainText {
                                        id: addPickGlyph
                                        text: "󰐕"
                                        color: addPickSlot.hot ? root.accentColor : root.dimFg
                                        font.pixelSize: Style.font.icon
                                    }

                                    MouseArea {
                                        id: addPickMouse
                                        anchors.fill: parent
                                        anchors.margins: -Style.space(6)
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.navigateTo("addMonitor")
                                        onContainsMouseChanged: if (containsMouse) root.pointAt("displays", root.configuredMonitors.length)
                                    }

                                    PanelToolTip {
                                        visible: addPickMouse.containsMouse
                                        fontFamily: root.uiFontFamily
                                        text: "Add discovered display"
                                    }
                                }
                            }

                            // Back action button on sub-views
                            PanelActionButton {
                                id: heroBackBtn
                                visible: root.currentView !== "main"
                                iconText: root.backGlyph
                                tooltipText: "Back (Esc)"
                                foreground: root.fg
                                fontFamily: root.uiFontFamily
                                bordered: true
                                onClicked: root.navigateTo("main")
                            }
                        }
                    }

                    /*
                     * =================================================
                     * MAIN VIEW
                     * =================================================
                     */

                    Column {
                        width: parent.width
                        visible: root.currentView === "main"
                        spacing: Style.space(14)

                        // ---------- Text Size ----------
                        PanelSeparator {
                            foreground: root.fg
                        }

                        Column {
                            width: parent.width
                            spacing: Style.space(6)

                            Item {
                                width: parent.width
                                implicitHeight: Math.max(textSizeHeader.implicitHeight, textSizePx.implicitHeight)

                                PanelSectionHeader {
                                    id: textSizeHeader
                                    text: "TEXT SIZE"
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                PlainText {
                                    id: textSizePx
                                    text: (textSizeSlider.dragging
                                        ? root.textSizeStops[Math.round(textSizeSlider.liveValue)]
                                        : root.displayedTextPx()) + "px"
                                    color: root.dimFg
                                    font.pixelSize: Style.font.caption
                                    font.bold: true
                                    anchors.right: parent.right
                                    anchors.rightMargin: Style.space(6)
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            CursorSurface {
                                id: textSizeRow
                                width: parent.width
                                height: textSizeSlider.implicitHeight + Style.spacing.controlGap
                                hasCursor: root.cursorActive && root.focusSection === "textsize" && root.selectedIndex === -1
                                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(textSizeRow)
                                foreground: root.fg
                                outline: true

                                PanelSlider {
                                    id: textSizeSlider
                                    bar: root.bar
                                    anchors.fill: parent
                                    anchors.leftMargin: Style.space(6)
                                    anchors.rightMargin: Style.space(6)
                                    minimum: 0
                                    maximum: root.textSizeStops.length - 1
                                    step: 1
                                    integer: true
                                    tickCount: root.textSizeStops.length
                                    value: root.currentTextIndex()
                                    onReleased: function(v) { root.applyTextSizeStop(v) }
                                }

                                HoverHandler {
                                    onHoveredChanged: if (hovered) root.pointAt("textsize", -1)
                                }
                            }
                        }

                        // ---------- Scale ----------
                        PanelSeparator {
                            visible: root.activeConfiguredMonitor !== null && root.isActiveConnected && root.activeScales.length > 0
                            foreground: root.fg
                        }

                        Column {
                            visible: root.activeConfiguredMonitor !== null && root.isActiveConnected && root.activeScales.length > 0
                            width: parent.width
                            spacing: Style.space(6) + panelColumn.sliderInset
                            bottomPadding: panelColumn.sliderInset

                            PanelSectionHeader {
                                text: "SCALE"
                                foreground: root.fg
                                fontFamily: root.uiFontFamily
                            }

                            Grid {
                                id: scaleGrid
                                width: parent.width
                                columns: Math.max(1, root.activeScales.length)
                                spacing: Style.spacing.xs

                                readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

                                Repeater {
                                    model: root.activeScales

                                    Button {
                                        id: scalePill
                                        required property string modelData
                                        required property int index

                                        width: scaleGrid.cellWidth
                                        text: root.activeLiveMonitor
                                            ? DisplayModel.cleanScale(modelData, root.activeLiveMonitor.width, root.activeLiveMonitor.height) + "x"
                                            : modelData + "x"
                                        fontSize: Style.font.caption
                                        foreground: root.fg
                                        fontFamily: root.uiFontFamily
                                        horizontalPadding: Style.spacing.sm
                                        verticalPadding: Style.spacing.controlPaddingY
                                        bordered: true
                                        active: root.activeScaleIndex === index
                                        hasCursor: root.cursorActive && root.focusSection === "scale" && root.selectedIndex === index
                                        onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(scalePill)

                                        onClicked: if (root.activeLiveMonitor) root.setScale(root.activeLiveMonitor.name, modelData)
                                        onHovered: function(h) { if (h) root.pointAt("scale", index) }
                                    }
                                }
                            }
                        }

                        // ---------- Resolution ----------
                        PanelSeparator {
                            visible: root.showResolutionSection
                            foreground: root.fg
                        }

                        Column {
                            visible: root.showResolutionSection
                            width: parent.width
                            spacing: Style.space(6) + panelColumn.sliderInset
                            bottomPadding: panelColumn.sliderInset

                            Item {
                                width: parent.width
                                implicitHeight: Math.max(resHeader.implicitHeight, resTrailingRow.implicitHeight)

                                PanelSectionHeader {
                                    id: resHeader
                                    text: "RESOLUTION"
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Row {
                                    id: resTrailingRow
                                    anchors.right: parent.right
                                    anchors.rightMargin: Style.space(6)
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Style.space(8)

                                    PlainText {
                                        text: root.activeLiveMonitor
                                            ? (root.activeLiveMonitor.width + "×" + root.activeLiveMonitor.height)
                                            : ""
                                        color: root.dimFg
                                        font.pixelSize: Style.font.caption
                                        font.bold: true
                                        anchors.verticalCenter: parent.verticalCenter
                                    }

                                    PlainText {
                                        visible: root.activeResolutions.length > root.activeResolutionPills.length || root.activeResolutionPills.length <= 1
                                        text: "All " + root.chevronGlyph
                                        color: allResMouse.containsMouse ? root.accentColor : root.dimFg
                                        font.pixelSize: Style.font.caption
                                        font.bold: true
                                        anchors.verticalCenter: parent.verticalCenter

                                        MouseArea {
                                            id: allResMouse
                                            anchors.fill: parent
                                            anchors.margins: -Style.space(4)
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.navigateTo("selectResolution")
                                        }
                                    }
                                }
                            }

                            Grid {
                                id: resolutionGrid
                                visible: root.activeResolutionPills.length > 1
                                width: parent.width
                                columns: Math.max(1, root.activeResolutionPills.length)
                                spacing: Style.spacing.xs

                                readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

                                Repeater {
                                    model: root.activeResolutionPills

                                    Button {
                                        id: resPill
                                        required property string modelData
                                        required property int index

                                        readonly property string curRes: root.activeLiveMonitor
                                            ? (root.activeLiveMonitor.width + "x" + root.activeLiveMonitor.height)
                                            : ""

                                        width: resolutionGrid.cellWidth
                                        text: DisplayModel.resolutionLabel(modelData)
                                        fontSize: Style.font.caption
                                        foreground: root.fg
                                        fontFamily: root.uiFontFamily
                                        horizontalPadding: Style.spacing.sm
                                        verticalPadding: Style.spacing.controlPaddingY
                                        bordered: true
                                        active: curRes === modelData
                                        hasCursor: root.cursorActive && root.focusSection === "resolution" && root.selectedIndex === index
                                        onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(resPill)

                                        onClicked: root.selectResolutionString(modelData)
                                        onHovered: function(h) { if (h) root.pointAt("resolution", index) }
                                    }
                                }
                            }
                        }

                        // ---------- 15-Second Safety Revert Banner (smooth collapse) ----------
                        Item {
                            id: revertBannerClip
                            width: parent.width
                            clip: height < revertBannerSurface.implicitHeight
                            visible: height > 0
                            height: root.awaitingRevertConfirmation ? revertBannerSurface.implicitHeight : 0
                            opacity: root.awaitingRevertConfirmation ? 1 : 0

                            Behavior on height {
                                NumberAnimation {
                                    duration: Style.duration(180)
                                    easing.type: Easing.Bezier
                                    easing.bezierCurve: Style.easeOut
                                }
                            }
                            Behavior on opacity {
                                NumberAnimation {
                                    duration: Style.duration(160)
                                    easing.type: Easing.OutCubic
                                }
                            }

                            BorderSurface {
                                id: revertBannerSurface
                                width: parent.width
                                implicitHeight: revertBannerCol.implicitHeight + Style.space(20)
                                radius: Style.cornerRadius
                                color: Util.alpha(Commons.Color.warning, 0.12)
                                borderSpec: Border.controlSpec("normal", Commons.Color.warning, Commons.Color.warning)

                                Column {
                                    id: revertBannerCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: Style.space(10)
                                    spacing: Style.space(10)

                                    Row {
                                        width: parent.width
                                        spacing: Style.space(8)

                                        PlainText {
                                            id: revertWarnGlyph
                                            text: "󰀦"
                                            color: Commons.Color.warning
                                            font.pixelSize: Style.font.title
                                            anchors.verticalCenter: parent.verticalCenter
                                        }

                                        Column {
                                            width: parent.width - revertWarnGlyph.implicitWidth - parent.spacing
                                            spacing: Style.space(2)

                                            PlainText {
                                                width: parent.width
                                                text: "Keep new resolution?"
                                                font.pixelSize: Style.font.body
                                                font.bold: true
                                            }

                                            PlainText {
                                                width: parent.width
                                                text: "Reverting in " + root.revertCountdown + "s if not confirmed..."
                                                color: Commons.Color.warning
                                                font.pixelSize: Style.font.caption
                                            }
                                        }
                                    }

                                    Row {
                                        anchors.right: parent.right
                                        spacing: Style.spacing.md

                                        Button {
                                            id: keepResBtn
                                            text: "Keep Changes"
                                            fontSize: Style.font.caption
                                            foreground: root.fg
                                            fontFamily: root.uiFontFamily
                                            bordered: true
                                            selected: true
                                            hasCursor: root.cursorActive && root.focusSection === "revert" && root.selectedIndex === 0
                                            onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(keepResBtn)
                                            onHovered: function(h) { if (h) root.pointAt("revert", 0) }
                                            onClicked: root.confirmKeepResolution()
                                        }

                                        Button {
                                            id: revertResBtn
                                            text: "Revert"
                                            fontSize: Style.font.caption
                                            foreground: Commons.Color.urgent
                                            accent: Commons.Color.urgent
                                            fontFamily: root.uiFontFamily
                                            bordered: true
                                            hasCursor: root.cursorActive && root.focusSection === "revert" && root.selectedIndex === 1
                                            onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(revertResBtn)
                                            onHovered: function(h) { if (h) root.pointAt("revert", 1) }
                                            onClicked: root.revertResolution()
                                        }
                                    }
                                }
                            }
                        }

                        // ---------- Refresh Rate ----------
                        PanelSeparator {
                            visible: root.activeConfiguredMonitor !== null && root.isActiveConnected && root.activeRefreshModes.length > 0
                            foreground: root.fg
                        }

                        Column {
                            visible: root.activeConfiguredMonitor !== null && root.isActiveConnected && root.activeRefreshModes.length > 0
                            width: parent.width
                            spacing: Style.space(6) + panelColumn.sliderInset
                            bottomPadding: panelColumn.sliderInset

                            Item {
                                width: parent.width
                                implicitHeight: Math.max(refreshHeader.implicitHeight, refreshLiveValue.implicitHeight)

                                PanelSectionHeader {
                                    id: refreshHeader
                                    text: "REFRESH RATE"
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                PlainText {
                                    id: refreshLiveValue
                                    text: {
                                        var p = displayController.parseMode(root.activeCurrentMode)
                                        return p ? displayController.formatRefreshRate(p.refreshRate) : ""
                                    }
                                    color: root.dimFg
                                    font.pixelSize: Style.font.caption
                                    font.bold: true
                                    anchors.right: parent.right
                                    anchors.rightMargin: Style.space(6)
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            Grid {
                                id: refreshGrid
                                width: parent.width
                                columns: Math.max(1, Math.min(4, root.activeRefreshModes.length))
                                spacing: Style.spacing.xs

                                readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

                                Repeater {
                                    model: root.activeRefreshModes

                                    Button {
                                        id: hzPill
                                        required property var modelData
                                        required property int index

                                        width: refreshGrid.cellWidth
                                        text: root.formatChipRate(modelData)
                                        fontSize: Style.font.caption
                                        foreground: root.fg
                                        fontFamily: root.uiFontFamily
                                        horizontalPadding: Style.spacing.sm
                                        verticalPadding: Style.spacing.controlPaddingY
                                        bordered: true
                                        active: root.isCurrentMode(modelData)
                                        hasCursor: root.cursorActive && root.focusSection === "refresh" && root.selectedIndex === index
                                        onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(hzPill)

                                        onClicked: root.selectMode(modelData)
                                        onHovered: function(h) { if (h) root.pointAt("refresh", index) }
                                    }
                                }
                            }

                            // Manual override banner (smooth collapse)
                            Item {
                                id: overrideBannerClip
                                width: parent.width
                                clip: height < overrideBannerSurface.implicitHeight
                                visible: height > 0
                                height: root.hasActiveManualOverride ? overrideBannerSurface.implicitHeight : 0
                                opacity: root.hasActiveManualOverride ? 1 : 0

                                Behavior on height {
                                    NumberAnimation {
                                        duration: Style.duration(180)
                                        easing.type: Easing.Bezier
                                        easing.bezierCurve: Style.easeOut
                                    }
                                }
                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: Style.duration(160)
                                        easing.type: Easing.OutCubic
                                    }
                                }

                                BorderSurface {
                                    id: overrideBannerSurface
                                    width: parent.width
                                    implicitHeight: overrideBannerRow.implicitHeight + Style.space(12)
                                    radius: Style.cornerRadius
                                    color: Style.selectedFillFor(root.fg, root.accentColor)
                                    borderSpec: Border.controlSpec("selected", root.fg, root.accentColor)

                                    Row {
                                        id: overrideBannerRow
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: Style.space(10)
                                        anchors.rightMargin: Style.space(6)
                                        spacing: Style.space(8)

                                        PlainText {
                                            id: overrideIcon
                                            text: "󰒲"
                                            color: root.accentColor
                                            font.pixelSize: Style.font.body
                                            anchors.verticalCenter: parent.verticalCenter
                                        }

                                        PlainText {
                                            width: parent.width - overrideIcon.implicitWidth - overrideResetBtn.implicitWidth - parent.spacing * 2
                                            text: "Manual override · resets on next power change"
                                            color: root.fg
                                            font.pixelSize: Style.font.caption
                                            wrapMode: Text.WordWrap
                                            anchors.verticalCenter: parent.verticalCenter
                                        }

                                        PanelActionButton {
                                            id: overrideResetBtn
                                            iconText: "󰑓"
                                            tooltipText: "Reset to active profile"
                                            foreground: root.fg
                                            hoverColor: root.accentColor
                                            fontFamily: root.uiFontFamily
                                            anchors.verticalCenter: parent.verticalCenter
                                            hasCursor: root.cursorActive && root.focusSection === "override" && root.selectedIndex === 0
                                            onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(overrideResetBtn)
                                            onHovered: function(h) { if (h) root.pointAt("override", 0) }
                                            onClicked: root.clearActiveOverride()
                                        }
                                    }
                                }
                            }
                        }

                        // ---------- Power Profiles & Auto-Switch Hint ----------
                        PanelSeparator {
                            visible: root.activeConfiguredMonitor !== null
                            foreground: root.fg
                        }

                        Column {
                            visible: root.activeConfiguredMonitor !== null
                            width: parent.width
                            spacing: Style.space(8)

                            Item {
                                width: parent.width
                                implicitHeight: Math.max(profilesHeader.implicitHeight, profileHeaderControls.implicitHeight)

                                PanelSectionHeader {
                                    id: profilesHeader
                                    text: "POWER PROFILES"
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Row {
                                    id: profileHeaderControls
                                    anchors.right: parent.right
                                    anchors.rightMargin: Style.space(4)
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Style.space(8)

                                    ToggleSwitch {
                                        id: autoSwitchToggle
                                        checked: root.activeConfiguredMonitor ? root.activeConfiguredMonitor.enabled : false
                                        trackHeight: Math.round(Style.font.caption * 1.25)
                                        cursorPad: Style.space(3)
                                        hasCursor: root.cursorActive && root.focusSection === "profiles" && root.selectedIndex === 3
                                        onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(autoSwitchToggle)
                                        foreground: root.fg
                                        anchors.verticalCenter: parent.verticalCenter
                                        onHovered: function(h) { if (h) root.pointAt("profiles", 3) }
                                        onToggled: root.toggleActiveMonitorEnabled()
                                    }

                                    PanelActionButton {
                                        id: removeMonBtn
                                        visible: !root.isActiveConnected || root.configuredMonitors.length > 1
                                        iconText: "󰆴"
                                        tooltipText: "Remove " + root.activeMonitorName
                                        foreground: root.dimFg
                                        hoverColor: Commons.Color.urgent
                                        fontFamily: root.uiFontFamily
                                        anchors.verticalCenter: parent.verticalCenter
                                        onClicked: root.removeActiveMonitor()
                                    }
                                }
                            }

                            Grid {
                                id: profilePillRow
                                width: parent.width
                                columns: 3
                                spacing: Style.spacing.xs

                                readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

                                Button {
                                    id: acProfileBtn
                                    width: profilePillRow.cellWidth
                                    iconText: "󰚥"
                                    iconSize: Style.font.body
                                    text: root.formatProfilePillText(
                                        "Power",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.acMode : "",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.acVrr : null,
                                        "Unset"
                                    )
                                    fontSize: Style.font.caption
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    horizontalPadding: Style.spacing.sm
                                    verticalPadding: Style.spacing.controlPaddingY
                                    bordered: true
                                    active: root.activePowerTier === "ac" && (root.activeConfiguredMonitor && root.activeConfiguredMonitor.enabled)
                                    hasCursor: root.cursorActive && root.focusSection === "profiles" && root.selectedIndex === 0
                                    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(acProfileBtn)
                                    tooltipText: root.formatProfileTooltip(
                                        "Power (AC)",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.acMode : "",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.acVrr : null,
                                        "Unset"
                                    )
                                    onHovered: function(h) { if (h) root.pointAt("profiles", 0) }
                                    onClicked: root.navigateTo("editMode", "ac")
                                }

                                Button {
                                    id: batteryProfileBtn
                                    width: profilePillRow.cellWidth
                                    iconText: "󰂁"
                                    iconSize: Style.font.body
                                    text: root.formatProfilePillText(
                                        "Battery",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.batteryMode : "",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.batteryVrr : null,
                                        "Unset"
                                    )
                                    fontSize: Style.font.caption
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    horizontalPadding: Style.spacing.sm
                                    verticalPadding: Style.spacing.controlPaddingY
                                    bordered: true
                                    active: root.activePowerTier === "battery" && (root.activeConfiguredMonitor && root.activeConfiguredMonitor.enabled)
                                    hasCursor: root.cursorActive && root.focusSection === "profiles" && root.selectedIndex === 1
                                    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(batteryProfileBtn)
                                    tooltipText: root.formatProfileTooltip(
                                        "Battery",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.batteryMode : "",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.batteryVrr : null,
                                        "Unset"
                                    )
                                    onHovered: function(h) { if (h) root.pointAt("profiles", 1) }
                                    onClicked: root.navigateTo("editMode", "battery")
                                }

                                Button {
                                    id: lowBatteryProfileBtn
                                    width: profilePillRow.cellWidth
                                    iconText: "󰂃"
                                    iconSize: Style.font.body
                                    text: root.formatProfilePillText(
                                        root.lowBatteryThreshold > 0 ? ("≤" + root.lowBatteryThreshold + "%") : "Low",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.lowBatteryMode : "",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.lowBatteryVrr : null,
                                        "Off"
                                    )
                                    fontSize: Style.font.caption
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    horizontalPadding: Style.spacing.sm
                                    verticalPadding: Style.spacing.controlPaddingY
                                    bordered: true
                                    active: root.activePowerTier === "lowBattery" &&
                                        root.activeConfiguredMonitor !== null &&
                                        root.activeConfiguredMonitor.enabled &&
                                        root.activeConfiguredMonitor.lowBatteryMode !== ""
                                    hasCursor: root.cursorActive && root.focusSection === "profiles" && root.selectedIndex === 2
                                    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(lowBatteryProfileBtn)
                                    tooltipText: root.formatProfileTooltip(
                                        "Low Battery (≤" + root.lowBatteryThreshold + "%)",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.lowBatteryMode : "",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.lowBatteryVrr : null,
                                        "Same as Battery"
                                    )
                                    onHovered: function(h) { if (h) root.pointAt("profiles", 2) }
                                    onClicked: root.navigateTo("editMode", "lowBattery")
                                }
                            }

                            // Explanatory hint text for battery vs. power refresh rate switching
                            PlainText {
                                width: parent.width
                                text: root.powerHintText()
                                color: root.dimFg
                                font.pixelSize: Style.font.caption
                                wrapMode: Text.WordWrap
                            }

                            Toggle {
                                id: brightnessMemoryToggle
                                width: parent.width
                                label: "Remember brightness"
                                description: "Restore last brightness per power source"
                                checked: root.activeConfiguredMonitor ? root.activeConfiguredMonitor.brightnessMemory : false
                                foreground: root.fg
                                accent: root.accentColor
                                fontFamily: root.uiFontFamily
                                titleSize: Style.font.caption
                                hasCursor: root.cursorActive && root.focusSection === "profiles" && root.selectedIndex === 4
                                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(brightnessMemoryToggle)
                                onHovered: function(h) { if (h) root.pointAt("profiles", 4) }
                                onClicked: root.toggleActiveBrightnessMemory()
                            }

                            // Disconnected notice when viewing an unplugged monitor
                            PlainText {
                                visible: !root.isActiveConnected
                                width: parent.width
                                text: "Display is disconnected. Profiles will apply automatically when reconnected."
                                color: Commons.Color.warning
                                font.pixelSize: Style.font.caption
                                wrapMode: Text.WordWrap
                            }
                        }

                        // ---------- Layout ----------
                        PanelSeparator {
                            visible: root.activeConfiguredMonitor !== null && root.layoutShown
                            foreground: root.fg
                        }

                        Column {
                            visible: root.activeConfiguredMonitor !== null && root.layoutShown
                            width: parent.width
                            spacing: Style.space(6)

                            Item {
                                width: parent.width
                                implicitHeight: Math.max(layoutHeader.implicitHeight, mirrorRow.visible ? mirrorRow.implicitHeight : 0)

                                PanelSectionHeader {
                                    id: layoutHeader
                                    text: "LAYOUT"
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Row {
                                    id: mirrorRow
                                    visible: root.mirrorAvailable
                                    spacing: Style.space(14)
                                    anchors.right: parent.right
                                    anchors.rightMargin: Style.space(6)
                                    anchors.verticalCenter: parent.verticalCenter

                                    MirrorLink { mode: "mirror"; modeIndex: 0 }
                                    MirrorLink { mode: "extend"; modeIndex: 1 }
                                }
                            }

                            Item {
                                id: layoutRow
                                readonly property bool hasCursor: root.layoutMovable && root.cursorActive && root.focusSection === "layout"
                                width: parent.width
                                height: layoutMap.implicitHeight + panelColumn.sliderInset * 2
                                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(layoutRow)

                                LayoutMap {
                                    id: layoutMap
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: Style.space(6)
                                    anchors.rightMargin: Style.space(6)
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: implicitHeight
                                    hasCursor: layoutRow.hasCursor
                                    shownRects: root.shownRects
                                    mirroredBy: root.mirroredBy
                                    layoutMovable: root.layoutMovable
                                    hasPendingRects: !!root.pendingRects
                                    activeMonitorName: root.activeLiveMonitor ? root.activeLiveMonitor.name : ""
                                    fg: root.fg
                                    accentColor: root.accentColor
                                    uiFontFamily: root.uiFontFamily
                                    onRotateRequested: function(name, sourceItem, x, y) {
                                        root.openRotateMenu(name, sourceItem, x, y)
                                    }
                                    onLayoutDropped: function(name, x, y, snap) {
                                        root.applyLayout(function() { return DisplayModel.dropDisplay(root.layoutRects, name, x, y, snap) })
                                    }
                                    onMonitorClicked: function(name) {
                                        for (let c = 0; c < root.configuredMonitors.length; c++) {
                                            let entry = root.configuredMonitors[c]
                                            let live = root.matchedLiveById[entry.id]
                                            if ((live && live.name === name) || entry.name === name) {
                                                root.activeMonitorId = entry.id
                                                break
                                            }
                                        }
                                    }
                                }

                                HoverHandler {
                                    enabled: root.layoutMovable
                                    onHoveredChanged: if (hovered) root.pointAt("layout", 0)
                                }

                                HoverHandler { id: layoutHover }
                            }

                            PlainText {
                                readonly property bool shown: layoutHover.hovered || (root.cursorActive &&
                                    (root.focusSection === "layout" || (!root.layoutMovable && root.focusSection === "mirror")))
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: root.layoutMovable
                                    ? "Drag to arrange · Right-click to rotate · Ctrl+arrows"
                                    : "Right-click or press R to rotate"
                                color: Qt.darker(root.fg, 1.55)
                                font.pixelSize: Style.font.caption
                                opacity: shown ? 1 : 0
                            }
                        }

                        // ---------- Empty state if no monitor configured ----------
                        PanelSeparator {
                            visible: root.configuredMonitors.length === 0
                            foreground: root.fg
                        }

                        Column {
                            width: parent.width
                            visible: root.configuredMonitors.length === 0
                            spacing: Style.space(10)

                            PlainText {
                                width: parent.width
                                text: "No monitors currently configured."
                                color: root.dimFg
                                font.pixelSize: Style.font.bodySmall
                            }

                            Button {
                                id: emptyAddBtn
                                width: parent.width
                                iconText: "󰐕"
                                text: "Add Discovered Monitor"
                                foreground: root.fg
                                fontFamily: root.uiFontFamily
                                bordered: true
                                hasCursor: root.cursorActive && root.focusSection === "empty" && root.selectedIndex === 0
                                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(emptyAddBtn)
                                onHovered: function(h) { if (h) root.pointAt("empty", 0) }
                                onClicked: root.navigateTo("addMonitor")
                            }
                        }

                        // ---------- Layout Presets ----------
                        PanelSeparator {
                            visible: root.activeConfiguredMonitor !== null
                            foreground: root.fg
                        }

                        Column {
                            visible: root.activeConfiguredMonitor !== null
                            width: parent.width
                            spacing: Style.space(6)

                            Item {
                                width: parent.width
                                implicitHeight: Math.max(presetsHeader.implicitHeight, presetsMetaText.implicitHeight)

                                PanelSectionHeader {
                                    id: presetsHeader
                                    text: "PRESETS"
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                PlainText {
                                    id: presetsMetaText
                                    text: root.presetBusy
                                        ? "APPLYING…"
                                        : (root.activePresetName !== ""
                                            ? (root.activePresetName.toUpperCase() + " ACTIVE")
                                            : "UNSAVED LAYOUT")
                                    color: root.presetBusy
                                        ? root.dimFg
                                        : (root.activePresetName !== "" ? root.selectedColor : root.dimFg)
                                    font.pixelSize: Style.font.caption
                                    font.bold: true
                                    font.letterSpacing: 1.0
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            Flow {
                                id: presetsFlow
                                width: parent.width
                                spacing: Style.spacing.xs
                                opacity: root.presetBusy ? 0.55 : 1.0

                                Repeater {
                                    model: root.matchingPresets

                                    delegate: Button {
                                        id: presetChip
                                        required property var modelData
                                        required property int index

                                        text: modelData.name
                                        selected: root.activePresetName !== "" &&
                                            root.activePresetName.toLowerCase() === String(modelData.name || "").toLowerCase()
                                        foreground: root.fg
                                        accent: root.accentColor
                                        fontFamily: root.uiFontFamily
                                        fontSize: Style.font.bodySmall
                                        horizontalPadding: Style.space(10)
                                        verticalPadding: Style.space(5)
                                        bordered: true
                                        enabled: !root.presetBusy
                                        hasCursor: root.cursorActive && root.focusSection === "presets" && root.selectedIndex === index
                                        onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(presetChip)
                                        onHovered: function(h) { if (h) root.pointAt("presets", index) }
                                        onClicked: root.applyPresetFromUi(modelData.name)
                                    }
                                }

                                Button {
                                    id: managePresetsBtn
                                    text: "Manage"
                                    iconText: "󰒓"
                                    foreground: root.dimFg
                                    accent: root.accentColor
                                    fontFamily: root.uiFontFamily
                                    fontSize: Style.font.bodySmall
                                    horizontalPadding: Style.space(10)
                                    verticalPadding: Style.space(5)
                                    bordered: true
                                    hasCursor: root.cursorActive && root.focusSection === "presets" && root.selectedIndex === root.matchingPresets.length
                                    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(managePresetsBtn)
                                    onHovered: function(h) { if (h) root.pointAt("presets", root.matchingPresets.length) }
                                    onClicked: root.navigateTo("presets")
                                }
                            }
                        }

                        // ---------- Preferences Link ----------
                        PanelSeparator {
                            foreground: root.fg
                        }

                        CursorSurface {
                            id: prefsRow
                            width: parent.width
                            implicitHeight: prefsRowContent.implicitHeight + Style.space(12)
                            foreground: root.fg
                            accent: root.accentColor
                            hasCursor: root.cursorActive && root.focusSection === "preferences" && root.selectedIndex === 0
                            onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(prefsRow)

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.pointAt("preferences", 0)
                                onClicked: root.navigateTo("preferences")
                            }

                            Item {
                                id: prefsRowContent
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: Style.space(8)
                                anchors.rightMargin: Style.space(8)
                                anchors.verticalCenter: parent.verticalCenter
                                implicitHeight: Math.max(prefsLabel.implicitHeight, prefsTrailing.implicitHeight)

                                Row {
                                    spacing: Style.space(8)
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter

                                    PlainText {
                                        text: "󰒓"
                                        font.pixelSize: Style.font.body
                                        color: root.dimFg
                                        anchors.verticalCenter: parent.verticalCenter
                                    }

                                    PlainText {
                                        id: prefsLabel
                                        text: "Preferences"
                                        font.pixelSize: Style.font.bodySmall
                                        font.bold: true
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }

                                Row {
                                    id: prefsTrailing
                                    spacing: Style.space(6)
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter

                                    PlainText {
                                        text: root.preferencesSummaryText()
                                        color: root.dimFg
                                        font.pixelSize: Style.font.caption
                                        anchors.verticalCenter: parent.verticalCenter
                                    }

                                    PlainText {
                                        text: root.chevronGlyph
                                        color: root.dimFg
                                        font.pixelSize: Style.font.bodySmall
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                            }
                        }
                    }

                    /*
                     * =================================================
                     * EXTRACTED SUB-VIEWS
                     * =================================================
                     */

                    PresetsView {
                        id: presetsViewItem
                        active: root.currentView === "presets"
                        fg: root.fg
                        dimFg: root.dimFg
                        accentColor: root.accentColor
                        selectedColor: root.selectedColor
                        uiFontFamily: root.uiFontFamily
                        presetsList: root.presetsList
                        liveMonitors: root.liveForPresets
                        activePresetName: root.activePresetName
                        presetBusy: root.presetBusy
                        presetNameInput: root.presetNameInput
                        presetStatusMessage: root.presetStatusMessage
                        cursorActive: root.cursorActive
                        focusSection: root.focusSection
                        selectedIndex: root.selectedIndex
                        onNameInputChanged: function(text) { root.presetNameInput = text }
                        onInputFocusChanged: function(focused) { root.presetInputFocused = focused }
                        onSaveRequested: root.savePresetFromUi()
                        onApplyRequested: function(name) { root.applyPresetFromUi(name) }
                        onAutoApplyToggled: function(name, enabled) { root.svc("setPresetAutoApply", name, enabled) }
                        onDeleteRequested: function(name) {
                            root.svc("deletePreset", name)
                            root.presetStatusMessage = "Deleted \"" + name + "\""
                        }
                        onHoveredItem: function(section, index) { root.pointAt(section, index) }
                        onCursorItemFocused: function(item) { root.ensureCursorVisible(item) }
                    }

                    PreferencesView {
                        active: root.currentView === "preferences"
                        fg: root.fg
                        dimFg: root.dimFg
                        accentColor: root.accentColor
                        uiFontFamily: root.uiFontFamily
                        showHzBadge: root.showHzBadge
                        shortcutsOn: root.shortcutsOn
                        switchFeedback: root.switchFeedback
                        feedbackOptions: root.feedbackOptions
                        cursorActive: root.cursorActive
                        focusSection: root.focusSection
                        selectedIndex: root.selectedIndex
                        onShowHzBadgeToggled: root.svc("setShowHzBadge", !root.showHzBadge)
                        onBarShortcutsToggled: root.svc("setBarShortcuts", !root.shortcutsOn)
                        onSwitchFeedbackSelected: function(mode) { root.svc("setSwitchFeedback", mode) }
                        onHoveredItem: function(section, index) { root.pointAt(section, index) }
                        onCursorItemFocused: function(item) { root.ensureCursorVisible(item) }
                    }

                    EditModeView {
                        active: root.currentView === "editMode"
                        fg: root.fg
                        dimFg: root.dimFg
                        selectedColor: root.selectedColor
                        uiFontFamily: root.uiFontFamily
                        editingProfileKey: root.editingProfileKey
                        activeConfiguredMonitor: root.activeConfiguredMonitor
                        activeLiveMonitor: root.activeLiveMonitor
                        editModeList: root.editModeList
                        lowBatteryThreshold: root.lowBatteryThreshold
                        lowBatteryThresholdPresets: root.lowBatteryThresholdPresets
                        cursorActive: root.cursorActive
                        focusSection: root.focusSection
                        selectedIndex: root.selectedIndex
                        onModeSelected: function(mode) { root.saveEditedMode(mode) }
                        onVrrSelected: function(vrrValue) { root.saveEditedVrr(vrrValue) }
                        onThresholdSelected: function(percent) { root.saveLowBatteryThreshold(percent) }
                        onHoveredItem: function(section, index) { root.pointAt(section, index) }
                        onCursorItemFocused: function(item) { root.ensureCursorVisible(item) }
                    }

                    AddMonitorView {
                        active: root.currentView === "addMonitor"
                        fg: root.fg
                        dimFg: root.dimFg
                        selectedColor: root.selectedColor
                        uiFontFamily: root.uiFontFamily
                        unconfiguredMonitors: root.unconfiguredDiscoveredMonitors
                        cursorActive: root.cursorActive
                        focusSection: root.focusSection
                        selectedIndex: root.selectedIndex
                        onMonitorSelected: function(monitor) { root.addDiscoveredMonitor(monitor) }
                        onHoveredItem: function(section, index) { root.pointAt(section, index) }
                        onCursorItemFocused: function(item) { root.ensureCursorVisible(item) }
                    }

                    ResolutionView {
                        active: root.currentView === "selectResolution"
                        fg: root.fg
                        dimFg: root.dimFg
                        accentColor: root.accentColor
                        selectedColor: root.selectedColor
                        uiFontFamily: root.uiFontFamily
                        activeResolutions: root.activeResolutions
                        cursorActive: root.cursorActive
                        focusSection: root.focusSection
                        selectedIndex: root.selectedIndex
                        onResolutionSelected: function(resItem) { root.selectResolution(resItem) }
                        onHoveredItem: function(section, index) { root.pointAt(section, index) }
                        onCursorItemFocused: function(item) { root.ensureCursorVisible(item) }
                    }
                }
            }

            // Right-click / 'R' rotation context menu
            RotateMenu {
                monitorName: root.rotateMenuName
                currentTransform: root.rotateMenuTransform
                menuIndex: root.rotateMenuIndex
                menuX: root.rotateMenuX
                menuY: root.rotateMenuY
                onDismissed: root.closeRotateMenu()
                onHoveredIndexChanged: function(index) { root.rotateMenuIndex = index }
                onRotationSelected: function(monitorName, degrees) {
                    root.setRotation(monitorName, degrees)
                    root.closeRotateMenu()
                }
            }
        }
    }

    /*
     * ---------------------------------------------------------
     * Local Reusable Components
     * ---------------------------------------------------------
     */

    component PlainText: Text {
        textFormat: Text.PlainText
        color: root.fg
        font.family: root.uiFontFamily
    }

    component MirrorLink: PlainText {
        id: mirrorLink
        property string mode: ""
        property int modeIndex: 0
        readonly property bool isCurrent: root.mirrorEnabled === (mode === "mirror")
        readonly property bool picked: root.cursorActive && root.focusSection === "mirror" && root.selectedIndex === modeIndex
        readonly property bool hot: linkMouse.containsMouse || picked
        onPickedChanged: if (picked) root.ensureCursorVisible(mirrorLink)

        text: mode === "mirror" ? "Mirror" : "Extend"
        color: isCurrent ? root.accentColor : (hot ? root.fg : Qt.darker(root.fg, 1.55))
        font.pixelSize: Style.font.caption
        font.bold: isCurrent || hot
        font.underline: isCurrent && picked

        MouseArea {
            id: linkMouse
            anchors.fill: parent
            anchors.margins: -Style.space(4)
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.setMirror(mirrorLink.mode === "mirror")
            onContainsMouseChanged: if (containsMouse) root.pointAt("mirror", mirrorLink.modeIndex)
        }
    }

}
