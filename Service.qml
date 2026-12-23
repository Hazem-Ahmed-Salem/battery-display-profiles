import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import "DisplayModel.js" as DisplayModel
import "ProfileModel.js" as ProfileModel
import "PresetModel.js" as PresetModel

Item {
    id: root

    property string shellConfigPath:
        Quickshell.env("HOME") + "/.config/omarchy/shell.json"

    property string stateDirPath:
        (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) +
        "/hazem.battery.display"

    property string brightnessStatePath:
        stateDirPath + "/brightness.json"

    property bool configLoaded: false
    property bool configValid: false
    property bool hasDiscoveredMonitors: false

    // Array of configured monitor entries (ProfileModel schema)
    property var configuredMonitors: []
    property int lowBatteryThreshold: ProfileModel.DEFAULT_LOW_BATTERY_THRESHOLD

    // Layout presets & UX preferences (single-writer owned by Service via omarchy bar set)
    property var presets: []
    property bool showHzBadge: false
    property string switchFeedback: "off" // "off" | "osd" | "notification"
    property bool barShortcuts: true

    // Live monitor snapshot exposed for the bar Hz badge and preset matching
    readonly property var liveMonitors: displayController.monitors
    readonly property bool mirroredNow: {
        var list = displayController.monitors || []
        for (var i = 0; i < list.length; i++) {
            var m = list[i]
            if (m && m.mirrorOf && m.mirrorOf !== "none") return true
        }
        return false
    }
    readonly property string activePresetName:
        PresetModel.activePresetName(root.presets, root.liveMonitors, root.mirroredNow, ProfileModel.matchMonitors)
    readonly property bool presetBusy: presetController.busy
    readonly property string runningPresetName: presetController.runningPreset

    // Auto-apply topology tracking (one-shot settle timer, never periodic)
    property string lastTopologySignature: ""
    property bool autoApplyArmed: false
    property string pendingPresetName: ""

    // Coalesced feedback report for automatic power-tier switches
    property var switchReport: null
    property var pendingFeedbackCmd: null

    // Reactive power state from Quickshell UPower. No polling.
    property bool onBattery: UPower.onBattery
    readonly property real batteryPercent:
        (UPower.displayDevice && UPower.displayDevice.isPresent)
            ? Number(UPower.displayDevice.percentage) * 100
            : -1
    property string powerTier: "ac"

    // React to monitor hotplug events without polling
    readonly property int screenCount: Quickshell.screens.length
    onScreenCountChanged: {
        console.log("[Battery Display Profiles] Screen count changed to:", screenCount)
        displayController.discoverMonitors()
    }

    // Matched live hyprctl monitor objects keyed by entry.id
    property var matchedLiveById: ({})

    // Per-monitor applied state: { [entryId]: { tier: string, mode: string, vrr: var } }
    property var appliedState: ({})

    // Runtime-only manual overrides: { [entryId]: { mode: string, tier: string } }
    property var manualOverrides: ({})

    // Queue of pending profile applications: [ { entryId, monitorName, mode, vrr, tier } ]
    property var pendingQueue: []
    property bool processingQueue: false

    // Brightness memory state: { [entryId]: { ac?: int, battery?: int } }
    property var brightnessState: ({})
    property bool brightnessLoaded: false
    property var pendingBrightnessRestores: ({})

    // Queued settings persistence shell commands if cliPersistProcess is busy
    property var pendingPersistQueue: []
    property bool pendingConfigReload: false

    signal profileApplied(string entryId, string monitorName, string mode)
    signal presetApplied(string name)
    signal presetFailed(string name, string reason)

    DisplayController {
        id: displayController

        onDiscoveryCompleted: function(monitors) {
            console.log(
                "[Battery Display Profiles] Service monitor discovery completed (" +
                (Array.isArray(monitors) ? monitors.length : 0) + " monitors discovered)"
            )
            root.hasDiscoveredMonitors = true

            if (presetController.busy && presetController.waitingForDiscovery) {
                return
            }

            root.loadConfiguration()

            var sig = PresetModel.topologySignature(monitors)
            if (sig !== root.lastTopologySignature) {
                root.lastTopologySignature = sig
                if (!presetController.busy) {
                    root.autoApplyArmed = false
                    settleTimer.restart()
                }
            } else if (root.autoApplyArmed && !presetController.busy && !root.processingQueue && !displayController.busy) {
                root.autoApplyArmed = false
                root.maybeAutoApplyPreset(monitors)
            }

            if (!presetController.busy) {
                root.tryApplyProfiles()
            }
        }

        onDiscoveryFailed: function(error) {
            console.warn(
                "[Battery Display Profiles] Service monitor discovery failed:",
                error
            )
        }

        onModeApplied: function(monitorName, mode) {
            console.log(
                "[Battery Display Profiles] Profile applied successfully:",
                monitorName,
                mode
            )

            if (root.pendingQueue.length > 0 && root.pendingQueue[0].monitorName === monitorName) {
                var item = root.pendingQueue[0]
                var nextState = Object.assign({}, root.appliedState)
                nextState[item.entryId] = {
                    tier: item.tier,
                    mode: mode,
                    vrr: item.vrr
                }
                root.appliedState = nextState
                root.pendingQueue.shift()
                if (root.switchReport && item.tier === root.switchReport.tier && !item.manual) {
                    var replaced = false
                    for (var si = 0; si < root.switchReport.items.length; si++) {
                        if (root.switchReport.items[si].name === monitorName) {
                            root.switchReport.items[si].mode = mode
                            replaced = true
                            break
                        }
                    }
                    if (!replaced) {
                        root.switchReport.items.push({ name: monitorName, mode: mode })
                    }
                }
                root.profileApplied(item.entryId, monitorName, mode)
            }

            root.processingQueue = false
            root.processNextQueueItem()
        }

        onModeApplyFailed: function(monitorName, mode) {
            console.warn(
                "[Battery Display Profiles] Mode application failed for:",
                monitorName,
                mode
            )

            if (root.pendingQueue.length > 0 && root.pendingQueue[0].monitorName === monitorName) {
                root.pendingQueue.shift()
            }

            root.processingQueue = false
            root.processNextQueueItem()
        }
    }

    BrightnessController {
        id: brightnessController

        onBrightnessRead: function(entryId, source, percent) {
            var nextMap = Object.assign({}, root.brightnessState)
            var entryMap = Object.assign({}, nextMap[entryId] || {})
            entryMap[source] = percent
            nextMap[entryId] = entryMap
            root.saveBrightnessState(nextMap)
        }

        onQueueDrained: {
            root.flushPendingBrightnessRestores()
        }
    }

    PresetController {
        id: presetController
        displayController: displayController

        onPresetApplied: function(name) {
            root.presetApplied(name)
            if (root.pendingPresetName === name) {
                root.pendingPresetName = ""
            }
            if (root.switchFeedback !== "off") {
                root.showManualOsd(name, "󰍺")
            }
            root.tryApplyProfiles()
        }

        onPresetFailed: function(name, reason) {
            root.presetFailed(name, reason)
            if (root.pendingPresetName === name) {
                root.pendingPresetName = ""
            }
            if (root.switchFeedback !== "off") {
                root.showManualOsd("Layout failed", "󰍺")
            }
            root.tryApplyProfiles()
        }
    }

    // One-shot non-repeating settle timer so docks finish enumerating before auto-apply.
    // Never polls power state or displays; only restarted on a topology signature change.
    Timer {
        id: settleTimer
        interval: 1500
        repeat: false
        onTriggered: {
            root.autoApplyArmed = true
            if (!presetController.busy) {
                displayController.discoverMonitors()
            }
        }
    }

    // One-shot non-repeating debounce timer to coalesce bursty shell.json inotify events
    // (including trailing writes arriving right after cliPersistProcess exits).
    Timer {
        id: configReloadDebounce
        interval: 120
        repeat: false
        onTriggered: {
            if (cliPersistProcess.running || root.pendingPersistQueue.length > 0) {
                root.pendingConfigReload = true
                return
            }
            console.log(
                "[Battery Display Profiles] shell.json changed; reloading configuration"
            )
            shellConfig.reload()
        }
    }

    function scheduleConfigReload() {
        configReloadDebounce.restart()
    }

    Process {
        id: feedbackProc
        onRunningChanged: {
            if (!running && root.pendingFeedbackCmd) {
                var nextCmd = root.pendingFeedbackCmd
                root.pendingFeedbackCmd = null
                feedbackProc.command = nextCmd
                feedbackProc.running = true
            }
        }
    }

    Process {
        id: mirrorProc
        onExited: function(exitCode) {
            if (exitCode === 0) {
                root.showManualOsd("Mirror toggled", "󰍺")
                displayController.discoverMonitors()
            } else {
                root.showManualOsd("Mirror failed", "󰍺")
            }
        }
    }

    FileView {
        id: shellConfig

        path: root.shellConfigPath
        watchChanges: true
        printErrors: true

        onLoaded: {
            root.loadConfiguration()
        }

        onFileChanged: {
            if (cliPersistProcess.running || root.pendingPersistQueue.length > 0) {
                if (!root.pendingConfigReload) {
                    console.log(
                        "[Battery Display Profiles] shell.json changed during persist; deferring reload"
                    )
                }
                root.pendingConfigReload = true
                return
            }
            root.scheduleConfigReload()
        }

        onLoadFailed: function(error) {
            console.warn(
                "[Battery Display Profiles] Failed to load shell.json:",
                error
            )
            root.configLoaded = false
            root.configValid = false
        }
    }

    FileView {
        id: brightnessFile

        path: root.brightnessStatePath
        watchChanges: false
        atomicWrites: true
        printErrors: false

        onLoaded: {
            root.loadBrightnessState()
        }

        onLoadFailed: {
            root.brightnessState = ({})
            root.brightnessLoaded = true
        }
    }

    Process {
        id: stateDirProcess
    }

    Process {
        id: cliPersistProcess
        onRunningChanged: {
            if (running) return
            if (root.pendingPersistQueue.length > 0) {
                root.runNextPersistCommand()
                return
            }
            if (root.pendingConfigReload) {
                root.pendingConfigReload = false
                root.scheduleConfigReload()
            }
        }
    }

    function loadBrightnessState() {
        var raw = brightnessFile.text()
        if (typeof raw !== "string" || raw.trim() === "") {
            root.brightnessState = ({})
            root.brightnessLoaded = true
            return
        }
        try {
            var parsed = JSON.parse(raw)
            root.brightnessState = (parsed && typeof parsed === "object" && !Array.isArray(parsed)) ? parsed : ({})
        } catch (e) {
            console.warn("[Battery Display Profiles] Failed to parse brightness.json:", e)
            root.brightnessState = ({})
        }
        root.brightnessLoaded = true
    }

    function saveBrightnessState(nextMap) {
        root.brightnessState = nextMap
        brightnessFile.setText(JSON.stringify(nextMap, null, 2) + "\n")
    }

    function ensureStateDir() {
        if (!stateDirProcess.running) {
            stateDirProcess.command = ["mkdir", "-p", root.stateDirPath]
            stateDirProcess.running = true
        }
    }

    function desiredPowerState() {
        return ProfileModel.powerSource(root.powerTier)
    }

    function setManualOverride(entryId, mode) {
        var targetEntry = null
        for (var i = 0; i < root.configuredMonitors.length; i++) {
            if (root.configuredMonitors[i].id === entryId) {
                targetEntry = root.configuredMonitors[i]
                break
            }
        }
        if (!targetEntry || !targetEntry.enabled) {
            return false
        }

        var live = root.matchedLiveById[entryId] || displayController.findMonitor(targetEntry.name)
        if (!live || !displayController.modeExists(live, mode)) {
            return false
        }

        var normalizedMode = displayController.normalizeMode(mode)
        var nextOverrides = Object.assign({}, root.manualOverrides)
        nextOverrides[entryId] = {
            mode: normalizedMode,
            tier: root.powerTier
        }
        root.manualOverrides = nextOverrides

        var nextApplied = Object.assign({}, root.appliedState)
        delete nextApplied[entryId]
        root.appliedState = nextApplied

        console.log(
            "[Battery Display Profiles] Manual override set for",
            targetEntry.name + ":",
            normalizedMode,
            "(tier=" + root.powerTier + ")"
        )

        root.tryApplyProfiles()
        return true
    }

    function clearManualOverride(entryId) {
        if (!root.manualOverrides[entryId]) {
            return false
        }

        var nextOverrides = Object.assign({}, root.manualOverrides)
        delete nextOverrides[entryId]
        root.manualOverrides = nextOverrides

        var nextApplied = Object.assign({}, root.appliedState)
        delete nextApplied[entryId]
        root.appliedState = nextApplied

        console.log(
            "[Battery Display Profiles] Manual override cleared for",
            entryId
        )

        root.tryApplyProfiles()
        return true
    }

    function loadConfiguration() {
        var raw = shellConfig.text()

        if (typeof raw !== "string" || raw.trim() === "") {
            console.warn(
                "[Battery Display Profiles] shell.json is empty"
            )
            root.configLoaded = false
            root.configValid = false
            return
        }

        var parsed
        try {
            parsed = JSON.parse(raw)
        } catch (error) {
            console.warn(
                "[Battery Display Profiles] Invalid shell.json:",
                error
            )
            root.configLoaded = false
            root.configValid = false
            return
        }

        var entry = root.findPluginBarEntry(parsed)

        if (!entry) {
            console.warn(
                "[Battery Display Profiles] Plugin is not configured in shell.json"
            )
            root.configuredMonitors = []
            root.matchedLiveById = ({})
            root.configLoaded = true
            root.configValid = false
            root.appliedState = ({})
            root.manualOverrides = ({})
            return
        }

        root.presets = PresetModel.parsePresetList(entry)
        root.showHzBadge = entry.showHzBadge === true
        root.barShortcuts = entry.barShortcuts !== false
        root.switchFeedback = ProfileModel.sanitizeFeedback(entry.switchFeedback)

        var reconciled = ProfileModel.reconcileConfiguration(
            entry,
            displayController.monitors,
            DisplayModel,
            { hasDiscoveredMonitors: root.hasDiscoveredMonitors }
        )
        var nextThreshold = reconciled.threshold

        // Defer identity matching and persistence until initial monitor discovery completes
        if (!root.hasDiscoveredMonitors) {
            root.lowBatteryThreshold = nextThreshold
            root.configuredMonitors = reconciled.entries
            root.configLoaded = true
            root.configValid = reconciled.entries.length > 0
            displayController.discoverMonitors()
            return
        }

        var parsedMonitors = reconciled.entries
        var byId = reconciled.byId
        var configNeedsPersist = reconciled.needsPersist

        for (var ci = 0; ci < reconciled.changes.length; ci++) {
            console.log("[Battery Display Profiles]", reconciled.changes[ci])
        }

        // Detect per-monitor configuration changes and invalidate appliedState + stale overrides
        var nextAppliedState = Object.assign({}, root.appliedState)
        var nextOverrides = Object.assign({}, root.manualOverrides)
        var presentIds = {}

        for (var p = 0; p < parsedMonitors.length; p++) {
            var newMon = parsedMonitors[p]
            presentIds[newMon.id] = true

            var oldMon = null
            for (var o = 0; o < root.configuredMonitors.length; o++) {
                if (root.configuredMonitors[o].id === newMon.id) {
                    oldMon = root.configuredMonitors[o]
                    break
                }
            }

            if (!oldMon || ProfileModel.entryProfileChanged(oldMon, newMon)) {
                delete nextAppliedState[newMon.id]
                if (nextOverrides[newMon.id]) {
                    delete nextOverrides[newMon.id]
                    console.log(
                        "[Battery Display Profiles] Profile changed for",
                        newMon.name + "; cleared manual override"
                    )
                }
                console.log(
                    "[Battery Display Profiles] Profile changed for",
                    newMon.name + "; invalidated applied state for immediate re-application"
                )
            } else if (nextOverrides[newMon.id]) {
                var matchedLive = byId[newMon.id]
                if (matchedLive && !displayController.modeExists(matchedLive, nextOverrides[newMon.id].mode)) {
                    delete nextOverrides[newMon.id]
                    delete nextAppliedState[newMon.id]
                    console.log(
                        "[Battery Display Profiles] Overridden mode no longer available on",
                        newMon.name + "; cleared manual override"
                    )
                }
            }
        }

        // Prune removed entries from runtime maps
        for (var appId in nextAppliedState) {
            if (nextAppliedState.hasOwnProperty(appId) && !presentIds[appId]) {
                delete nextAppliedState[appId]
            }
        }
        for (var ovId in nextOverrides) {
            if (nextOverrides.hasOwnProperty(ovId) && !presentIds[ovId]) {
                delete nextOverrides[ovId]
            }
        }

        root.lowBatteryThreshold = nextThreshold
        root.matchedLiveById = byId
        root.appliedState = nextAppliedState
        root.manualOverrides = nextOverrides
        root.configuredMonitors = parsedMonitors
        root.configLoaded = true
        root.configValid = parsedMonitors.length > 0

        console.log(
            "[Battery Display Profiles] Configuration loaded with",
            parsedMonitors.length,
            "monitor(s) (lowBatteryThreshold=" + nextThreshold + "%)"
        )
        for (var k = 0; k < parsedMonitors.length; k++) {
            var cm = parsedMonitors[k]
            console.log(
                "  - " + cm.id + " [" + cm.name + "]" +
                " (enabled=" + cm.enabled +
                ", AC=" + cm.acMode + (cm.acVrr !== null ? " vrr=" + cm.acVrr : "") +
                ", Battery=" + cm.batteryMode + (cm.batteryVrr !== null ? " vrr=" + cm.batteryVrr : "") +
                (cm.lowBatteryMode !== "" ? ", Low=" + cm.lowBatteryMode + (cm.lowBatteryVrr !== null ? " vrr=" + cm.lowBatteryVrr : "") : "") +
                (cm.brightnessMemory ? ", brightnessMemory=true" : "") + ")"
            )
        }

        if (configNeedsPersist) {
            root.persistSettingsCli(parsedMonitors, nextThreshold)
        }

        // Re-evaluate power tier in case lowBatteryThreshold changed
        root.updatePowerTier(true)
        root.tryApplyProfiles()
    }

    function shellQuote(value) {
        return "'" + String(value).replace(/'/g, "'\\''") + "'"
    }

    function enqueuePersistCommand(cmdStr) {
        if (!cmdStr || cmdStr === "") return
        if (cliPersistProcess.running) {
            root.pendingPersistQueue = root.pendingPersistQueue.concat([cmdStr])
            return
        }
        cliPersistProcess.command = ["sh", "-c", cmdStr]
        cliPersistProcess.running = true
    }

    function runNextPersistCommand() {
        if (cliPersistProcess.running || root.pendingPersistQueue.length === 0) return
        var cmdStr = root.pendingPersistQueue[0]
        root.pendingPersistQueue = root.pendingPersistQueue.slice(1)
        cliPersistProcess.command = ["sh", "-c", cmdStr]
        cliPersistProcess.running = true
    }

    function persistKey(key, value, isJson) {
        var encoded = isJson ? JSON.stringify(value) : String(value)
        var cmd = "omarchy bar set hazem.battery.display " + root.shellQuote(key) + " " +
            root.shellQuote(encoded) + (isJson ? " --json" : "")
        console.log("[Battery Display Profiles] Persisting key via omarchy bar set:", key)
        root.enqueuePersistCommand(cmd)
    }

    function persistSettingsCli(monitorsList, threshold) {
        if (!monitorsList || monitorsList.length === 0) {
            return
        }

        var primary = monitorsList[0]
        var jsonStr = JSON.stringify(monitorsList)
        var thresholdVal = ProfileModel.sanitizeThreshold(threshold)

        console.log(
            "[Battery Display Profiles] Persisting displays via omarchy bar set"
        )

        var cmd =
            "omarchy bar set hazem.battery.display monitor " + root.shellQuote(primary.name) + " && " +
            "omarchy bar set hazem.battery.display acMode " + root.shellQuote(primary.acMode) + " && " +
            "omarchy bar set hazem.battery.display batteryMode " + root.shellQuote(primary.batteryMode) + " && " +
            "omarchy bar set hazem.battery.display lowBatteryThreshold " + thresholdVal + " --json && " +
            "omarchy bar set hazem.battery.display monitors " + root.shellQuote(jsonStr) + " --json"

        root.enqueuePersistCommand(cmd)
    }

    // ---- Feedback helpers ----

    function sendFeedbackCommand(cmd) {
        if (!Array.isArray(cmd) || cmd.length === 0) return
        if (feedbackProc.running) {
            root.pendingFeedbackCmd = cmd
            return
        }
        feedbackProc.command = cmd
        feedbackProc.running = true
    }

    function showManualOsd(text, icon) {
        if (root.switchFeedback === "off" || !text || text === "") return
        var glyph = (icon && String(icon) !== "") ? String(icon) : "display"
        root.sendFeedbackCommand(["omarchy-osd", "-i", glyph, "-m", String(text), "-d", "1500"])
    }

    function flushSwitchReport() {
        var report = root.switchReport
        root.switchReport = null
        if (!report || !Array.isArray(report.items) || report.items.length === 0) return
        if (root.switchFeedback === "off") return

        if (root.switchFeedback === "osd") {
            var osdText = ProfileModel.formatOsdReport(report.tier, report.items)
            if (osdText === "") return
            root.sendFeedbackCommand([
                "omarchy-osd",
                "-i", ProfileModel.tierIcon(report.tier),
                "-m", osdText,
                "-d", "1800"
            ])
        } else if (root.switchFeedback === "notification") {
            var notifText = ProfileModel.formatSwitchReport(report.tier, report.items)
            if (notifText === "") return
            root.sendFeedbackCommand([
                "omarchy-notification-send",
                "-g", ProfileModel.tierIcon(report.tier),
                "--transient",
                "-t", "3500",
                "Display Profiles",
                notifText
            ])
        }
    }

    // ---- Auto-apply preset helper ----

    function maybeAutoApplyPreset(monitors) {
        var preset = PresetModel.findAutoPreset(root.presets, monitors, ProfileModel.matchMonitors)
        if (!preset) return
        var curMirrored = presetController.isMirrored(monitors)
        if (PresetModel.layoutMatches(preset, monitors, curMirrored, ProfileModel.matchMonitors)) {
            return
        }
        console.log("[Battery Display Profiles] Auto-applying preset:", preset.name)
        presetController.apply(preset, curMirrored)
    }

    // ---- Actions API (used by BarWidget shortcuts, panel UI, and IPC) ----

    function resolveTargets(target) {
        var key = String(target === null || target === undefined ? "" : target).trim()
        if (key === "" || key.toLowerCase() === "focused") {
            var liveList = displayController.monitors || []
            var focusedLive = null
            for (var f = 0; f < liveList.length; f++) {
                if (liveList[f] && liveList[f].focused === true) {
                    focusedLive = liveList[f]
                    break
                }
            }
            if (!focusedLive && liveList.length > 0) focusedLive = liveList[0]
            if (!focusedLive) return []
            for (var c = 0; c < root.configuredMonitors.length; c++) {
                var entry = root.configuredMonitors[c]
                if (!entry.enabled) continue
                var matched = root.matchedLiveById[entry.id]
                if ((matched && matched.name === focusedLive.name) || entry.name === focusedLive.name) {
                    return [entry]
                }
            }
            return []
        }

        if (key.toLowerCase() === "all") {
            var all = []
            for (var i = 0; i < root.configuredMonitors.length; i++) {
                var conf = root.configuredMonitors[i]
                if (!conf.enabled) continue
                if (root.matchedLiveById[conf.id] || displayController.findMonitor(conf.name)) {
                    all.push(conf)
                }
            }
            return all
        }

        for (var j = 0; j < root.configuredMonitors.length; j++) {
            var item = root.configuredMonitors[j]
            if (!item.enabled) continue
            var live = root.matchedLiveById[item.id]
            if (item.id === key || item.name === key || (live && live.name === key)) {
                return [item]
            }
        }
        return []
    }

    function modesForEntryAtCurrentRes(entry) {
        var live = root.matchedLiveById[entry.id] || displayController.findMonitor(entry.name)
        if (!live) return []
        var curModes = displayController.modesForCurrentResolution(live)
        return curModes.map(function(m) { return m.raw })
    }

    function formatTargetRateMsg(name, mode) {
        var p = ProfileModel.parseModeSimple(mode)
        return name + " · " + (p ? (ProfileModel.formatRateValue(p.refreshRate) + " Hz") : mode)
    }

    function formatShortRateOsd(mode, suffix) {
        var p = ProfileModel.parseModeSimple(mode)
        var hz = p ? (ProfileModel.formatRateValue(p.refreshRate) + " Hz") : String(mode || "")
        return suffix ? (hz + " · " + suffix) : hz
    }

    function stepHz(target, delta, wrap) {
        var targets = root.resolveTargets(target)
        if (targets.length === 0) return "error: no matching monitor"
        var messages = []
        var osdLabel = ""
        var shouldWrap = wrap === true
        for (var i = 0; i < targets.length; i++) {
            var entry = targets[i]
            var modes = root.modesForEntryAtCurrentRes(entry)
            if (modes.length === 0) continue
            var live = root.matchedLiveById[entry.id] || displayController.findMonitor(entry.name)
            var currentEff = ProfileModel.effectiveTarget(entry, root.powerTier, root.manualOverrides[entry.id])
            var baseMode = currentEff.mode || (live ? displayController.currentMode(live) : "")
            var nextMode = ProfileModel.stepRate(modes, baseMode, delta, shouldWrap)
            if (nextMode === "" || displayController.modesEquivalent(nextMode, baseMode)) {
                messages.push(root.formatTargetRateMsg(live ? live.name : entry.name, baseMode))
                if (osdLabel === "") osdLabel = root.formatShortRateOsd(baseMode, "")
                continue
            }
            if (root.setManualOverride(entry.id, nextMode)) {
                messages.push(root.formatTargetRateMsg(live ? live.name : entry.name, nextMode))
                if (osdLabel === "") osdLabel = root.formatShortRateOsd(nextMode, "")
            }
        }
        if (messages.length === 0) return "error: no refresh modes available"
        root.showManualOsd(osdLabel || messages[0], "display")
        return messages.join(", ")
    }

    function cycleHz(target) {
        return root.stepHz(target, 1, true)
    }

    function toggleTierRate(target) {
        var targets = root.resolveTargets(target)
        if (targets.length === 0) return "error: no matching monitor"
        var messages = []
        var osdLabel = ""
        var osdIcon = "display"
        for (var i = 0; i < targets.length; i++) {
            var entry = targets[i]
            var live = root.matchedLiveById[entry.id] || displayController.findMonitor(entry.name)
            var monName = live ? live.name : entry.name
            var plan = ProfileModel.toggleTierTargetMode(entry, root.powerTier, root.manualOverrides[entry.id])
            if (plan.action === "clear") {
                root.clearManualOverride(entry.id)
                messages.push(root.formatTargetRateMsg(monName, plan.mode) + " (Auto)")
                if (osdLabel === "") {
                    osdLabel = root.formatShortRateOsd(plan.mode, "Auto")
                    osdIcon = ProfileModel.tierIcon(root.powerTier)
                }
            } else if (plan.action === "override" && plan.mode !== "") {
                if (root.setManualOverride(entry.id, plan.mode)) {
                    messages.push(root.formatTargetRateMsg(monName, plan.mode))
                    if (osdLabel === "") {
                        var otherTier = ProfileModel.powerSource(root.powerTier) === "ac" ? "battery" : "ac"
                        osdLabel = root.formatShortRateOsd(plan.mode, ProfileModel.tierShortLabel(otherTier))
                        osdIcon = ProfileModel.tierIcon(otherTier)
                    }
                }
            }
        }
        if (messages.length === 0) return "error: no alternate mode configured"
        root.showManualOsd(osdLabel || messages[0], osdIcon)
        return messages.join(", ")
    }

    function resetHz(target) {
        var targets = root.resolveTargets(target)
        if (targets.length === 0) return "error: no matching monitor"
        var messages = []
        var osdLabel = ""
        for (var i = 0; i < targets.length; i++) {
            var entry = targets[i]
            var live = root.matchedLiveById[entry.id] || displayController.findMonitor(entry.name)
            var monName = live ? live.name : entry.name
            root.clearManualOverride(entry.id)
            var base = ProfileModel.targetForTier(entry, root.powerTier)
            messages.push(root.formatTargetRateMsg(monName, base.mode) + " (Auto)")
            if (osdLabel === "") osdLabel = root.formatShortRateOsd(base.mode, "Auto")
        }
        root.showManualOsd(osdLabel || "Auto", ProfileModel.tierIcon(root.powerTier))
        return messages.join(", ")
    }

    function applyTierProfile(tier) {
        var t = String(tier === null || tier === undefined ? "" : tier).trim()
        var lower = t.toLowerCase()
        if (lower === "auto") {
            var cleared = 0
            for (var i = 0; i < root.configuredMonitors.length; i++) {
                if (root.clearManualOverride(root.configuredMonitors[i].id)) cleared++
            }
            var autoMsg = "Profile: Auto (" + ProfileModel.tierDisplayLabel(root.powerTier) + ")"
            root.showManualOsd("Auto · " + ProfileModel.tierShortLabel(root.powerTier), ProfileModel.tierIcon(root.powerTier))
            return autoMsg
        }
        var resolvedTier = lower === "lowbattery" || lower === "low" ? "lowBattery"
            : (lower === "battery" ? "battery" : (lower === "ac" ? "ac" : ""))
        if (resolvedTier === "") {
            return "error: unknown profile (use ac, battery, lowBattery, or auto)"
        }
        var messages = []
        var firstMode = ""
        for (var j = 0; j < root.configuredMonitors.length; j++) {
            var entry = root.configuredMonitors[j]
            if (!entry.enabled) continue
            var target = ProfileModel.targetForTier(entry, resolvedTier)
            if (target.mode && root.setManualOverride(entry.id, target.mode)) {
                var live = root.matchedLiveById[entry.id]
                messages.push(root.formatTargetRateMsg(live ? live.name : entry.name, target.mode))
                if (firstMode === "") firstMode = target.mode
            }
        }
        var summary = "Profile: " + ProfileModel.tierDisplayLabel(resolvedTier) +
            (messages.length > 0 ? (" · " + messages.join(", ")) : "")
        var osdText = firstMode !== ""
            ? root.formatShortRateOsd(firstMode, ProfileModel.tierShortLabel(resolvedTier))
            : ProfileModel.tierShortLabel(resolvedTier)
        root.showManualOsd(osdText, ProfileModel.tierIcon(resolvedTier))
        return summary
    }

    function toggleMirror() {
        if (mirrorProc.running) return "busy: mirror toggle in progress"
        mirrorProc.command = ["omarchy-hyprland-monitor-internal-mirror", "toggle"]
        mirrorProc.running = true
        return "ok: toggling mirror"
    }

    function applyPresetByName(name) {
        var preset = PresetModel.findPresetByName(root.presets, name)
        if (!preset) return "error: preset not found"
        if (presetController.busy) return "busy: applying " + presetController.runningPreset
        if (root.processingQueue || displayController.busy) return "busy: display operation in progress"
        root.pendingPresetName = preset.name
        var started = presetController.apply(preset, root.mirroredNow)
        if (!started) {
            root.pendingPresetName = ""
            return "error: preset does not match connected monitors"
        }
        return "ok: applying " + preset.name
    }

    function saveCurrentAsPreset(name) {
        var cleanName = PresetModel.sanitizeName(name)
        if (cleanName === "") return "error: invalid preset name"
        var captured = PresetModel.captureLayout(cleanName, displayController.monitors || [], root.mirroredNow)
        if (!captured) return "error: no active displays to capture"
        var existing = PresetModel.findPresetByName(root.presets, cleanName)
        if (existing) {
            captured.autoApply = existing.autoApply
        }
        var nextList = PresetModel.upsertPreset(root.presets, captured)
        if (nextList.length === root.presets.length && !existing) {
            return "error: preset limit reached (" + PresetModel.MAX_PRESETS + ")"
        }
        root.presets = nextList
        root.persistKey("presets", nextList, true)
        var msg = (existing ? "updated: " : "saved: ") + captured.name
        root.showManualOsd((existing ? "Updated: " : "Saved: ") + captured.name, "󰍺")
        return msg
    }

    function deletePreset(name) {
        var existing = PresetModel.findPresetByName(root.presets, name)
        if (!existing) return "error: preset not found"
        var nextList = PresetModel.removePreset(root.presets, existing.name)
        root.presets = nextList
        root.persistKey("presets", nextList, true)
        return "deleted: " + existing.name
    }

    function setPresetAutoApply(name, enabled) {
        var existing = PresetModel.findPresetByName(root.presets, name)
        if (!existing) return "error: preset not found"
        var nextList = PresetModel.setAutoApply(root.presets, existing.name, enabled, ProfileModel.matchMonitors)
        root.presets = nextList
        root.persistKey("presets", nextList, true)
        return "ok: " + existing.name + " auto=" + (enabled ? "on" : "off")
    }

    function setShowHzBadge(enabled) {
        var next = Boolean(enabled)
        root.showHzBadge = next
        root.persistKey("showHzBadge", next, true)
        return "ok: showHzBadge=" + next
    }

    function setBarShortcuts(enabled) {
        var next = Boolean(enabled)
        root.barShortcuts = next
        root.persistKey("barShortcuts", next, true)
        return "ok: barShortcuts=" + next
    }

    function setSwitchFeedback(mode) {
        var next = ProfileModel.sanitizeFeedback(mode)
        root.switchFeedback = next
        root.persistKey("switchFeedback", next, false)
        return "ok: switchFeedback=" + next
    }

    function presetsJson() {
        return JSON.stringify(root.presets)
    }

    function stateJson() {
        var monitorsOut = []
        for (var i = 0; i < root.configuredMonitors.length; i++) {
            var conf = root.configuredMonitors[i]
            var live = root.matchedLiveById[conf.id] || null
            var curMode = live ? displayController.currentMode(live) : ""
            var parsed = ProfileModel.parseModeSimple(curMode)
            var ov = root.manualOverrides[conf.id] || null
            monitorsOut.push({
                id: conf.id,
                name: live ? live.name : conf.name,
                connected: live !== null,
                enabled: conf.enabled,
                mode: curMode,
                hz: parsed ? Number(ProfileModel.formatRateValue(parsed.refreshRate)) : null,
                override: (ov && ov.tier === root.powerTier) ? ov.mode : null
            })
        }
        return JSON.stringify({
            tier: root.powerTier,
            mirror: root.mirroredNow,
            activePreset: root.activePresetName,
            presetBusy: root.presetBusy,
            showHzBadge: root.showHzBadge,
            barShortcuts: root.barShortcuts,
            switchFeedback: root.switchFeedback,
            monitors: monitorsOut,
            presets: root.presets.map(function(p) {
                return { name: p.name, autoApply: p.autoApply, mirror: p.mirror, outputs: p.outputs.length }
            })
        })
    }

    function findPluginBarEntry(config) {
        if (!config || typeof config !== "object") {
            return null
        }

        if (config.bar && config.bar.layout) {
            var sections = Object.keys(config.bar.layout)

            for (var sectionIndex = 0; sectionIndex < sections.length; sectionIndex++) {
                var section = config.bar.layout[sections[sectionIndex]]

                if (!Array.isArray(section)) {
                    continue
                }

                for (var itemIndex = 0; itemIndex < section.length; itemIndex++) {
                    var item = section[itemIndex]

                    if (
                        item &&
                        (item.id === "hazem.battery.display" || item.id === "battery-display-profiles")
                    ) {
                        return item
                    }
                }
            }
        }

        if (Array.isArray(config.plugins)) {
            for (var pluginIndex = 0; pluginIndex < config.plugins.length; pluginIndex++) {
                var plugin = config.plugins[pluginIndex]

                if (
                    plugin &&
                    (plugin.id === "hazem.battery.display" || plugin.id === "battery-display-profiles")
                ) {
                    return plugin
                }
            }
        }

        return null
    }

    function tryApplyProfiles() {
        if (!root.configLoaded || !root.configValid || !root.hasDiscoveredMonitors) {
            return
        }
        if (presetController.busy) {
            return
        }

        var tier = root.powerTier

        for (var i = 0; i < root.configuredMonitors.length; i++) {
            var conf = root.configuredMonitors[i]
            var entryId = conf.id
            var monitor = root.matchedLiveById[entryId] || null

            if (!conf.enabled) {
                continue
            }

            if (!monitor) {
                console.log(
                    "[Battery Display Profiles] Configured monitor is disconnected (skipped safely):",
                    entryId
                )
                continue
            }

            var monitorName = monitor.name
            var target = ProfileModel.effectiveTarget(conf, tier, root.manualOverrides[entryId])
            var targetMode = target.mode
            var targetVrr = target.vrr

            if (!targetMode || targetMode === "") {
                console.warn(
                    "[Battery Display Profiles] Missing mode for",
                    monitorName,
                    "in power tier:",
                    tier
                )
                continue
            }

            if (!displayController.validateMode(monitorName, targetMode)) {
                console.warn(
                    "[Battery Display Profiles] Refusing unavailable mode for",
                    monitorName + ":",
                    targetMode
                )
                continue
            }

            var normalizedTarget = displayController.normalizeMode(targetMode)
            var currentMode = displayController.currentMode(monitor)

            // Check if already recorded as applied for this tier, mode, and VRR
            var lastState = root.appliedState[entryId]
            if (
                lastState &&
                lastState.tier === tier &&
                displayController.modesEquivalent(lastState.mode, normalizedTarget) &&
                displayController.modesEquivalent(currentMode, normalizedTarget) &&
                lastState.vrr === targetVrr
            ) {
                continue
            }

            // Check if physical monitor is already at the desired mode and VRR
            var vrrAlreadyMatches = (targetVrr === null) ||
                (targetVrr === 0 && monitor.vrr === false) ||
                (targetVrr === 1 && monitor.vrr === true)

            if (displayController.modesEquivalent(currentMode, normalizedTarget) && vrrAlreadyMatches) {
                console.log(
                    "[Battery Display Profiles] Monitor",
                    monitorName,
                    "is already in desired state:",
                    normalizedTarget,
                    "(" + tier + (targetVrr !== null ? ", vrr=" + targetVrr : "") + ")"
                )
                var nextState = Object.assign({}, root.appliedState)
                nextState[entryId] = {
                    tier: tier,
                    mode: normalizedTarget,
                    vrr: targetVrr
                }
                root.appliedState = nextState
                continue
            }

            // Needs mode or VRR change — update queued item or append
            var updatedExisting = false
            for (var q = 0; q < root.pendingQueue.length; q++) {
                if (root.pendingQueue[q].entryId === entryId) {
                    if (q === 0 && root.processingQueue) {
                        // Already applying the exact same target — don't push a duplicate
                        var activeItem = root.pendingQueue[0]
                        if (activeItem.monitorName === monitorName &&
                            displayController.modesEquivalent(activeItem.mode, normalizedTarget) &&
                            activeItem.vrr === targetVrr &&
                            activeItem.tier === tier) {
                            updatedExisting = true
                            break
                        }
                        // Otherwise keep looking for a later queued entry to update
                        continue
                    }
                    root.pendingQueue[q].monitorName = monitorName
                    root.pendingQueue[q].mode = normalizedTarget
                    root.pendingQueue[q].vrr = targetVrr
                    root.pendingQueue[q].tier = tier
                    root.pendingQueue[q].manual = target.overridden === true
                    updatedExisting = true
                    break
                }
            }

            if (!updatedExisting) {
                root.pendingQueue.push({
                    entryId: entryId,
                    monitorName: monitorName,
                    mode: normalizedTarget,
                    vrr: targetVrr,
                    tier: tier,
                    manual: target.overridden === true
                })
            }
        }

        root.processNextQueueItem()
    }

    function processNextQueueItem() {
        if (root.processingQueue) {
            return
        }
        if (root.pendingQueue.length === 0) {
            root.flushSwitchReport()
            root.flushPendingBrightnessRestores()
            return
        }

        var item = root.pendingQueue[0]
        root.processingQueue = true

        console.log(
            "[Battery Display Profiles] Applying profile for",
            item.monitorName + ":",
            "tier =", item.tier,
            "mode =", item.mode,
            item.vrr !== null ? ("vrr = " + item.vrr) : ""
        )

        var started = displayController.applyMode(item.monitorName, item.mode, item.vrr)
        if (!started) {
            console.warn(
                "[Battery Display Profiles] Failed to initiate mode change for",
                item.monitorName
            )
            root.pendingQueue.shift()
            root.processingQueue = false
            root.processNextQueueItem()
        }
    }

    function flushPendingBrightnessRestores() {
        if (root.processingQueue || root.pendingQueue.length > 0 || displayController.busy) {
            return
        }
        if (brightnessController.busy) {
            return
        }

        var pendingIds = Object.keys(root.pendingBrightnessRestores)
        if (pendingIds.length === 0) {
            return
        }

        var restores = root.pendingBrightnessRestores
        root.pendingBrightnessRestores = ({})

        for (var i = 0; i < pendingIds.length; i++) {
            var entryId = pendingIds[i]
            var targetSource = restores[entryId]
            var entry = null
            for (var c = 0; c < root.configuredMonitors.length; c++) {
                if (root.configuredMonitors[c].id === entryId) {
                    entry = root.configuredMonitors[c]
                    break
                }
            }
            if (!entry || !entry.enabled || !entry.brightnessMemory) continue

            var live = root.matchedLiveById[entryId]
            if (!live) continue

            var perDisplay = root.brightnessState[entryId]
            var savedPct = perDisplay ? perDisplay[targetSource] : undefined
            if (typeof savedPct === "number" && isFinite(savedPct)) {
                brightnessController.enqueueWrite(entryId, live.name, targetSource, savedPct)
            }
        }
    }

    function updatePowerTier(skipDiscover) {
        var next = ProfileModel.resolvePowerTier(
            root.onBattery,
            root.batteryPercent,
            root.lowBatteryThreshold,
            root.powerTier
        )
        if (next === root.powerTier) {
            return false
        }

        var prev = root.powerTier
        root.powerTier = next
        console.log(
            "[Battery Display Profiles] Power tier changed:",
            prev, "->", next,
            "(onBattery=" + root.onBattery +
            ", percent=" + Math.round(root.batteryPercent) + "%" +
            ", threshold=" + root.lowBatteryThreshold + "%)"
        )

        var nextOverrides = Object.assign({}, root.manualOverrides)
        var overridesChanged = false
        for (var i = 0; i < root.configuredMonitors.length; i++) {
            var conf = root.configuredMonitors[i]
            if (nextOverrides[conf.id] && !ProfileModel.overrideSurvivesTierChange(conf, prev, next)) {
                delete nextOverrides[conf.id]
                overridesChanged = true
                console.log(
                    "[Battery Display Profiles] Cleared manual override for",
                    conf.name,
                    "on tier change (" + prev + " -> " + next + ")"
                )
            }
        }
        if (overridesChanged) {
            root.manualOverrides = nextOverrides
        }

        var oldSource = ProfileModel.powerSource(prev)
        var newSource = ProfileModel.powerSource(next)
        if (oldSource !== newSource) {
            var nextRestores = Object.assign({}, root.pendingBrightnessRestores)
            for (var j = 0; j < root.configuredMonitors.length; j++) {
                var entry = root.configuredMonitors[j]
                if (!entry.enabled || !entry.brightnessMemory) continue
                var live = root.matchedLiveById[entry.id]
                if (!live) continue
                brightnessController.enqueueRead(entry.id, live.name, oldSource)
                nextRestores[entry.id] = newSource
            }
            root.pendingBrightnessRestores = nextRestores
        }

        root.appliedState = ({})
        root.switchReport = { tier: next, items: [] }
        if (!skipDiscover) {
            displayController.discoverMonitors()
        }
        return true
    }

    onOnBatteryChanged: {
        console.log(
            "[Battery Display Profiles] UPower onBattery changed:",
            root.onBattery
        )
        root.updatePowerTier(false)
    }

    onBatteryPercentChanged: {
        root.updatePowerTier(false)
    }

    Component.onCompleted: {
        root.powerTier = ProfileModel.resolvePowerTier(
            root.onBattery,
            root.batteryPercent,
            root.lowBatteryThreshold,
            "ac"
        )
        root.ensureStateDir()
        console.log("[Battery Display Profiles] Service started.")
        console.log(
            "[Battery Display Profiles] Initial onBattery =",
            root.onBattery,
            "percent =", Math.round(root.batteryPercent) + "%",
            "tier =", root.powerTier
        )
        console.log("[Battery Display Profiles] Reading:", root.shellConfigPath)
        displayController.discoverMonitors()
    }
}
