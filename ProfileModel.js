// Pure monitor identity matching, power tier resolution, profile target calculation,
// manual override lifecycle, and Hyprland Lua command construction helpers
// shared between Service.qml, BarWidget.qml, and Node.js unit tests.

var LOW_BATTERY_HYSTERESIS = 3
var DEFAULT_LOW_BATTERY_THRESHOLD = 30
var RATE_TOLERANCE_HZ = 0.1
var VALID_FEEDBACK_MODES = ["off", "osd", "notification"]

var VRR_OPTIONS = [
    { value: null, label: "Unchanged" },
    { value: 0, label: "Off" },
    { value: 1, label: "On" },
    { value: 2, label: "Fullscreen" },
    { value: 3, label: "Games" }
]

function trimStr(value) {
    return String(value === null || value === undefined ? "" : value).trim()
}

function isWeakSerial(serial) {
    var s = trimStr(serial)
    if (s === "" || /^(0x)?0*$/i.test(s)) return true
    if (/^(none|unknown|n\/a|unspecified|serial)$/i.test(s)) return true
    var hex = /^0x([0-9a-f]+)$/i.exec(s)
    var n = hex ? parseInt(hex[1], 16) : (/^\d+$/.test(s) ? Number(s) : NaN)
    return !isNaN(n) && (n < 0x100 || n === 0x01010101 || n === 0xffffffff)
}

function identityOf(monitor) {
    if (!monitor || typeof monitor !== "object") {
        return { make: "", model: "", serial: "" }
    }
    return {
        make: trimStr(monitor.make),
        model: trimStr(monitor.model),
        serial: trimStr(monitor.serial)
    }
}

function describeIdentity(id) {
    if (!id || typeof id !== "object") return ""
    var parts = []
    if (trimStr(id.make) !== "") parts.push(trimStr(id.make))
    if (trimStr(id.model) !== "") parts.push(trimStr(id.model))
    if (trimStr(id.serial) !== "") parts.push(trimStr(id.serial))
    return parts.join(" ")
}

function hasIdentity(entry) {
    if (!entry || typeof entry !== "object") return false
    return trimStr(entry.make) !== "" || trimStr(entry.model) !== ""
}

function compatibleIdentity(entry, monitor) {
    var eId = identityOf(entry)
    var mId = identityOf(monitor)
    if (!hasIdentity(eId) || !hasIdentity(mId)) return false
    if (eId.make !== mId.make || eId.model !== mId.model) return false
    return isWeakSerial(eId.serial) || isWeakSerial(mId.serial) || eId.serial === mId.serial
}

function coerceVrr(val) {
    if (val === null || val === undefined || val === "") return null
    if (val === false) return 0
    if (val === true) return 1
    var n = Number(val)
    if (isNaN(n) || Math.floor(n) !== n) return null
    return (n >= 0 && n <= 3) ? n : null
}

function vrrLabel(val) {
    var v = coerceVrr(val)
    if (v === null) return "Unchanged"
    if (v === 0) return "Off"
    if (v === 1) return "On"
    if (v === 2) return "Fullscreen"
    if (v === 3) return "Games"
    return "Unchanged"
}

function vrrShortLabel(val) {
    var v = coerceVrr(val)
    if (v === null) return ""
    if (v === 0) return "VRR Off"
    if (v === 1) return "VRR On"
    if (v === 2) return "VRR FS"
    if (v === 3) return "VRR Games"
    return ""
}

function cloneEntry(entry) {
    return {
        id: trimStr(entry.id),
        name: trimStr(entry.name),
        make: trimStr(entry.make),
        model: trimStr(entry.model),
        serial: trimStr(entry.serial),
        enabled: entry.enabled !== false,
        acMode: trimStr(entry.acMode),
        batteryMode: trimStr(entry.batteryMode),
        lowBatteryMode: trimStr(entry.lowBatteryMode),
        acVrr: coerceVrr(entry.acVrr),
        batteryVrr: coerceVrr(entry.batteryVrr),
        lowBatteryVrr: coerceVrr(entry.lowBatteryVrr),
        brightnessMemory: entry.brightnessMemory === true
    }
}

function normalizeEntry(raw) {
    if (!raw || typeof raw !== "object") return null
    var entry = cloneEntry(raw)
    if (entry.name === "" && entry.id === "" && !hasIdentity(entry)) return null
    return entry
}

function entryEquals(a, b) {
    if (!a || !b) return false
    return a.id === b.id &&
        a.name === b.name &&
        a.make === b.make &&
        a.model === b.model &&
        a.serial === b.serial &&
        a.enabled === b.enabled &&
        a.acMode === b.acMode &&
        a.batteryMode === b.batteryMode &&
        a.lowBatteryMode === b.lowBatteryMode &&
        a.acVrr === b.acVrr &&
        a.batteryVrr === b.batteryVrr &&
        a.lowBatteryVrr === b.lowBatteryVrr &&
        a.brightnessMemory === b.brightnessMemory
}

function entryProfileChanged(oldEntry, newEntry) {
    if (!oldEntry || !newEntry) return true
    return oldEntry.enabled !== newEntry.enabled ||
        oldEntry.acMode !== newEntry.acMode ||
        oldEntry.batteryMode !== newEntry.batteryMode ||
        oldEntry.lowBatteryMode !== newEntry.lowBatteryMode ||
        oldEntry.acVrr !== newEntry.acVrr ||
        oldEntry.batteryVrr !== newEntry.batteryVrr ||
        oldEntry.lowBatteryVrr !== newEntry.lowBatteryVrr
}

function parseMonitorList(container) {
    if (!container || typeof container !== "object") return []
    var rawList = []

    if (Array.isArray(container.monitors)) {
        rawList = container.monitors
    } else if (typeof container.monitors === "string") {
        try {
            var parsedJson = JSON.parse(container.monitors)
            if (Array.isArray(parsedJson)) {
                rawList = parsedJson
            } else if (parsedJson && typeof parsedJson === "object") {
                rawList = [parsedJson]
            }
        } catch (e) {}
    } else if (container.monitors && typeof container.monitors === "object") {
        rawList = [container.monitors]
    } else if (container.monitor && typeof container.monitor === "string") {
        rawList = [{
            name: trimStr(container.monitor),
            enabled: true,
            acMode: trimStr(container.acMode),
            batteryMode: trimStr(container.batteryMode)
        }]
    }

    var normalized = []
    for (var i = 0; i < rawList.length; i++) {
        var entry = normalizeEntry(rawList[i])
        if (entry) normalized.push(entry)
    }
    return normalized
}

function ensureIds(entries) {
    var used = {}
    var changed = false
    var out = []

    for (var i = 0; i < entries.length; i++) {
        var entry = cloneEntry(entries[i])
        var base = describeIdentity(identityOf(entry)) || entry.name || ("display-" + (i + 1))
        var candidate = entry.id || base

        if (!entry.id) changed = true

        if (used[candidate]) {
            var suffix = 2
            while (used[base + " #" + suffix]) suffix++
            candidate = base + " #" + suffix
            changed = true
        }

        used[candidate] = true
        if (candidate !== entry.id) {
            entry.id = candidate
            changed = true
        }
        out.push(entry)
    }

    return { entries: out, changed: changed }
}

function matchMonitors(entries, monitors) {
    var working = []
    for (var i = 0; i < entries.length; i++) {
        working.push(cloneEntry(entries[i]))
    }

    var liveList = Array.isArray(monitors) ? monitors : []
    var matchedMonitorForEntry = []
    var monitorMatched = []
    for (var ei = 0; ei < working.length; ei++) matchedMonitorForEntry.push(-1)
    for (var mi = 0; mi < liveList.length; mi++) monitorMatched.push(false)

    // Pass 1: exact make + model + strong serial (follows display across ports/docks)
    for (var e1 = 0; e1 < working.length; e1++) {
        var entry1 = working[e1]
        if (!hasIdentity(entry1) || isWeakSerial(entry1.serial)) continue

        var exactIdx = -1
        for (var m1 = 0; m1 < liveList.length; m1++) {
            if (monitorMatched[m1]) continue
            var mon1 = liveList[m1]
            var mId1 = identityOf(mon1)
            if (!isWeakSerial(mId1.serial) &&
                entry1.make === mId1.make &&
                entry1.model === mId1.model &&
                entry1.serial === mId1.serial) {
                if (exactIdx < 0 || trimStr(mon1.name) === entry1.name) {
                    exactIdx = m1
                }
            }
        }
        if (exactIdx >= 0) {
            matchedMonitorForEntry[e1] = exactIdx
            monitorMatched[exactIdx] = true
        }
    }

    // Pass 2: compatible make + model when unique among remaining entries AND remaining monitors
    for (var e2 = 0; e2 < working.length; e2++) {
        if (matchedMonitorForEntry[e2] >= 0) continue
        var entry2 = working[e2]
        if (!hasIdentity(entry2)) continue

        var compatMons = []
        for (var m2 = 0; m2 < liveList.length; m2++) {
            if (monitorMatched[m2]) continue
            if (compatibleIdentity(entry2, liveList[m2])) {
                compatMons.push(m2)
            }
        }
        if (compatMons.length !== 1) continue

        var targetMonIdx = compatMons[0]
        var targetMon = liveList[targetMonIdx]
        var compatEntriesCount = 0
        for (var oe = 0; oe < working.length; oe++) {
            if (matchedMonitorForEntry[oe] >= 0) continue
            if (compatibleIdentity(working[oe], targetMon)) {
                compatEntriesCount++
            }
        }

        if (compatEntriesCount === 1) {
            matchedMonitorForEntry[e2] = targetMonIdx
            monitorMatched[targetMonIdx] = true
        }
    }

    // Pass 3: connector name as fallback (legacy no-identity entries) or tie-breaker (identical twins)
    for (var e3 = 0; e3 < working.length; e3++) {
        if (matchedMonitorForEntry[e3] >= 0) continue
        var entry3 = working[e3]
        if (entry3.name === "") continue

        for (var m3 = 0; m3 < liveList.length; m3++) {
            if (monitorMatched[m3]) continue
            var mon3 = liveList[m3]
            if (trimStr(mon3.name) !== entry3.name) continue
            if (!hasIdentity(entry3) || compatibleIdentity(entry3, mon3)) {
                matchedMonitorForEntry[e3] = m3
                monitorMatched[m3] = true
                break
            }
        }
    }

    // Apply matched connector updates and identity backfill
    var changed = false
    for (var u = 0; u < working.length; u++) {
        var mIdx = matchedMonitorForEntry[u]
        if (mIdx < 0) continue
        var live = liveList[mIdx]
        var cur = working[u]
        var lId = identityOf(live)
        var liveName = trimStr(live.name)

        if (liveName !== "" && cur.name !== liveName) {
            cur.name = liveName
            changed = true
        }
        if (cur.make === "" && lId.make !== "") {
            cur.make = lId.make
            changed = true
        }
        if (cur.model === "" && lId.model !== "") {
            cur.model = lId.model
            changed = true
        }
        if (lId.serial !== "" && (cur.serial === "" || (isWeakSerial(cur.serial) && !isWeakSerial(lId.serial)))) {
            if (cur.serial !== lId.serial) {
                cur.serial = lId.serial
                changed = true
            }
        }
    }

    var idResult = ensureIds(working)
    if (idResult.changed) changed = true
    working = idResult.entries

    var byId = {}
    for (var b = 0; b < working.length; b++) {
        if (matchedMonitorForEntry[b] >= 0) {
            byId[working[b].id] = liveList[matchedMonitorForEntry[b]]
        }
    }

    var unmatched = []
    for (var um = 0; um < liveList.length; um++) {
        if (!monitorMatched[um]) {
            unmatched.push(liveList[um])
        }
    }

    return {
        entries: working,
        byId: byId,
        unmatched: unmatched,
        changed: changed
    }
}

function createEntryFromMonitor(monitor, acMode, batteryMode) {
    var idObj = identityOf(monitor)
    var base = describeIdentity(idObj) || trimStr(monitor && monitor.name)
    return {
        id: base,
        name: trimStr(monitor && monitor.name),
        make: idObj.make,
        model: idObj.model,
        serial: idObj.serial,
        enabled: true,
        acMode: trimStr(acMode),
        batteryMode: trimStr(batteryMode),
        lowBatteryMode: "",
        acVrr: null,
        batteryVrr: null,
        lowBatteryVrr: null,
        brightnessMemory: false
    }
}

function parseThreshold(container) {
    if (container && typeof container === "object" &&
        container.lowBatteryThreshold !== undefined && container.lowBatteryThreshold !== null) {
        return sanitizeThreshold(container.lowBatteryThreshold)
    }
    return DEFAULT_LOW_BATTERY_THRESHOLD
}

// Reconcile persisted monitor config against live hyprctl monitors:
// identity matching, invalid-mode fallback, AC/Battery/Low-Battery resolution alignment,
// and unmatched display auto-detection.
function reconcileConfiguration(container, liveMonitors, modeHelpers, options) {
    var opts = (options && typeof options === "object") ? options : {}
    var hasDiscovered = opts.hasDiscoveredMonitors !== false
    var skipEntryId = trimStr(opts.skipEntryId)
    var threshold = parseThreshold(container)
    var rawList = parseMonitorList(container)
    var changes = []

    if (!hasDiscovered) {
        return {
            entries: rawList,
            byId: {},
            threshold: threshold,
            needsPersist: false,
            changes: changes
        }
    }

    var matchRes = matchMonitors(rawList, liveMonitors)
    var entries = matchRes.entries
    var byId = matchRes.byId
    var needsPersist = matchRes.changed

    for (var i = 0; i < entries.length; i++) {
        var mon = entries[i]
        var liveMon = byId[mon.id] || null
        if (!liveMon) continue
        if (skipEntryId !== "" && mon.id === skipEntryId) continue

        if (mon.acMode === "" || !modeHelpers.modeExists(liveMon, mon.acMode)) {
            mon.acMode = modeHelpers.highestMode(liveMon)
            needsPersist = true
            changes.push("Falling back to safe default AC mode for " + mon.name + ": " + mon.acMode)
        }
        if (mon.batteryMode === "" || !modeHelpers.modeExists(liveMon, mon.batteryMode)) {
            mon.batteryMode = modeHelpers.lowestMode(liveMon)
            needsPersist = true
            changes.push("Falling back to safe default Battery mode for " + mon.name + ": " + mon.batteryMode)
        }

        var parsedAc = modeHelpers.parseMode(mon.acMode)
        var parsedBat = modeHelpers.parseMode(mon.batteryMode)
        if (parsedAc && parsedBat && (parsedAc.width !== parsedBat.width || parsedAc.height !== parsedBat.height)) {
            mon.batteryMode = modeHelpers.lowestModeForResolution(liveMon, parsedAc.width, parsedAc.height)
            needsPersist = true
            changes.push("Aligned Battery mode resolution to AC resolution for " + mon.name + ": " + mon.batteryMode)
        }

        if (mon.lowBatteryMode !== "") {
            if (!modeHelpers.modeExists(liveMon, mon.lowBatteryMode)) {
                mon.lowBatteryMode = parsedAc
                    ? modeHelpers.lowestModeForResolution(liveMon, parsedAc.width, parsedAc.height)
                    : mon.batteryMode
                needsPersist = true
                changes.push("Falling back to safe Low Battery mode for " + mon.name + ": " + mon.lowBatteryMode)
            } else {
                var parsedLow = modeHelpers.parseMode(mon.lowBatteryMode)
                if (parsedAc && parsedLow && (parsedAc.width !== parsedLow.width || parsedAc.height !== parsedLow.height)) {
                    mon.lowBatteryMode = modeHelpers.lowestModeForResolution(liveMon, parsedAc.width, parsedAc.height)
                    needsPersist = true
                    changes.push("Aligned Low Battery mode resolution to AC resolution for " + mon.name + ": " + mon.lowBatteryMode)
                }
            }
        }
    }

    if (matchRes.unmatched.length > 0) {
        var unmatchedLiveByTempIdx = {}
        var baseCount = entries.length

        for (var d = 0; d < matchRes.unmatched.length; d++) {
            var discovered = matchRes.unmatched[d]
            var defaultAc = modeHelpers.highestMode(discovered)
            var defaultBattery = modeHelpers.lowestMode(discovered)
            var newEntry = createEntryFromMonitor(discovered, defaultAc, defaultBattery)
            changes.push(
                "Auto-detected display: " + discovered.name +
                " (" + (newEntry.id || discovered.name) + ", AC=" + defaultAc + ", Battery=" + defaultBattery + ")"
            )
            unmatchedLiveByTempIdx[baseCount + d] = discovered
            entries.push(newEntry)
            needsPersist = true
        }

        var idRes = ensureIds(entries)
        entries = idRes.entries
        for (var idx in unmatchedLiveByTempIdx) {
            if (unmatchedLiveByTempIdx.hasOwnProperty(idx)) {
                byId[entries[Number(idx)].id] = unmatchedLiveByTempIdx[idx]
            }
        }
    }

    return {
        entries: entries,
        byId: byId,
        threshold: threshold,
        needsPersist: needsPersist,
        changes: changes
    }
}

// ---- Power tiers & targets ----

function sanitizeThreshold(threshold) {
    var n = Number(threshold)
    if (isNaN(n)) return DEFAULT_LOW_BATTERY_THRESHOLD
    n = Math.round(n)
    if (n <= 0) return 0
    if (n > 95) return 95
    return n
}

function resolvePowerTier(onBattery, percent, threshold, previousTier) {
    if (!onBattery) return "ac"
    var t = Number(threshold)
    var pct = Number(percent)
    if (!(t > 0) || isNaN(pct) || pct < 0) return "battery"
    if (previousTier === "lowBattery") {
        return pct < (t + LOW_BATTERY_HYSTERESIS) ? "lowBattery" : "battery"
    }
    return pct <= t ? "lowBattery" : "battery"
}

function powerSource(tier) {
    return tier === "ac" ? "ac" : "battery"
}

function targetForTier(entry, tier) {
    if (!entry) return { mode: "", vrr: null }
    if (tier === "ac") {
        return { mode: trimStr(entry.acMode), vrr: coerceVrr(entry.acVrr) }
    }
    if (tier === "lowBattery" && trimStr(entry.lowBatteryMode) !== "") {
        var lowVrr = coerceVrr(entry.lowBatteryVrr)
        return {
            mode: trimStr(entry.lowBatteryMode),
            vrr: lowVrr !== null ? lowVrr : coerceVrr(entry.batteryVrr)
        }
    }
    return { mode: trimStr(entry.batteryMode), vrr: coerceVrr(entry.batteryVrr) }
}

function effectiveTarget(entry, tier, override) {
    var base = targetForTier(entry, tier)
    if (override && override.tier === tier && trimStr(override.mode) !== "") {
        return {
            mode: trimStr(override.mode),
            vrr: base.vrr,
            overridden: true
        }
    }
    return {
        mode: base.mode,
        vrr: base.vrr,
        overridden: false
    }
}

function overrideSurvivesTierChange(entry, oldTier, newTier) {
    if (powerSource(oldTier) !== powerSource(newTier)) return false
    return !entry || trimStr(entry.lowBatteryMode) === ""
}

// ---- Refresh-rate stepping, toggling, and feedback formatting ----

function sanitizeFeedback(val) {
    var s = trimStr(val).toLowerCase()
    return VALID_FEEDBACK_MODES.indexOf(s) >= 0 ? s : "off"
}

function parseModeSimple(modeStr) {
    if (typeof modeStr !== "string") return null
    var cleaned = modeStr.trim().replace(/Hz$/i, "")
    var parts = cleaned.split("@")
    if (parts.length !== 2) return null
    var res = parts[0].split("x")
    if (res.length !== 2) return null
    var w = Number(res[0])
    var h = Number(res[1])
    var hz = Number(parts[1])
    if (!isFinite(w) || !isFinite(h) || !isFinite(hz) || w <= 0 || h <= 0 || hz <= 0) return null
    return { width: w, height: h, refreshRate: hz, raw: w + "x" + h + "@" + hz }
}

function formatRateValue(hz) {
    var n = Number(hz)
    if (!isFinite(n) || n <= 0) return ""
    if (Math.abs(n - Math.round(n)) < 0.05) return String(Math.round(n))
    return String(Number(n.toFixed(2)))
}

function stepRate(modes, currentMode, delta, wrap) {
    if (!Array.isArray(modes) || modes.length === 0) return ""
    var parsedList = []
    for (var i = 0; i < modes.length; i++) {
        var p = parseModeSimple(modes[i])
        if (!p) continue
        // Deduplicate near-identical rates (~0.1 Hz)
        var dup = false
        for (var j = 0; j < parsedList.length; j++) {
            if (parsedList[j].width === p.width &&
                parsedList[j].height === p.height &&
                Math.abs(parsedList[j].refreshRate - p.refreshRate) <= RATE_TOLERANCE_HZ) {
                dup = true
                break
            }
        }
        if (!dup) parsedList.push({ width: p.width, height: p.height, refreshRate: p.refreshRate, mode: String(modes[i]).trim().replace(/Hz$/i, "") })
    }
    if (parsedList.length === 0) return ""
    parsedList.sort(function(a, b) { return a.refreshRate - b.refreshRate })

    var cur = parseModeSimple(currentMode)
    var curIdx = 0
    if (cur) {
        var bestDist = Infinity
        for (var k = 0; k < parsedList.length; k++) {
            var d = Math.abs(parsedList[k].refreshRate - cur.refreshRate)
            if (d < bestDist) {
                bestDist = d
                curIdx = k
            }
        }
    }

    var step = Math.round(Number(delta) || 0)
    if (step === 0) return parsedList[curIdx].mode

    var len = parsedList.length
    var nextIdx
    if (wrap) {
        nextIdx = ((curIdx + step) % len + len) % len
    } else {
        nextIdx = Math.max(0, Math.min(len - 1, curIdx + step))
    }
    return parsedList[nextIdx].mode
}

function cycleRate(modes, currentMode) {
    return stepRate(modes, currentMode, 1, true)
}

function toggleTierTargetMode(entry, tier, override) {
    if (!entry) return { action: "none", mode: "" }
    var base = targetForTier(entry, tier)
    if (override && override.tier === tier && trimStr(override.mode) !== "") {
        return { action: "clear", mode: base.mode }
    }
    var src = powerSource(tier)
    var otherMode = src === "ac" ? trimStr(entry.batteryMode) : trimStr(entry.acMode)
    if (otherMode === "") return { action: "none", mode: "" }
    return { action: "override", mode: otherMode }
}

function tierDisplayLabel(tier) {
    if (tier === "lowBattery") return "Low Battery"
    if (tier === "battery") return "Battery"
    return "AC"
}

function tierIcon(tier) {
    if (tier === "lowBattery") return "󰂃"
    if (tier === "battery") return "󰂁"
    return "󰚥"
}

function tierShortLabel(tier) {
    if (tier === "lowBattery") return "Low Bat"
    if (tier === "battery") return "Battery"
    return "AC"
}

function deduplicateReportItems(items) {
    if (!Array.isArray(items) || items.length === 0) return []
    var byName = {}
    var order = []
    for (var i = 0; i < items.length; i++) {
        var item = items[i]
        if (!item || !item.name) continue
        var key = trimStr(item.name)
        if (!byName.hasOwnProperty(key)) {
            order.push(key)
        }
        byName[key] = item
    }
    var out = []
    for (var j = 0; j < order.length; j++) {
        out.push(byName[order[j]])
    }
    return out
}

function formatSwitchReport(tier, items) {
    var deduped = deduplicateReportItems(items)
    if (deduped.length === 0) return ""
    var parts = []
    for (var i = 0; i < deduped.length; i++) {
        var item = deduped[i]
        var p = parseModeSimple(item.mode)
        var rateStr = p ? (formatRateValue(p.refreshRate) + " Hz") : trimStr(item.mode)
        parts.push(trimStr(item.name) + " · " + rateStr)
    }
    if (parts.length === 0) return ""
    return parts.join(", ") + " (" + tierDisplayLabel(tier) + ")"
}

function formatOsdReport(tier, items) {
    var deduped = deduplicateReportItems(items)
    if (deduped.length === 0) return ""
    var rates = []
    for (var i = 0; i < deduped.length; i++) {
        var p = parseModeSimple(deduped[i].mode)
        var r = p ? formatRateValue(p.refreshRate) : trimStr(deduped[i].mode)
        if (r !== "" && rates.indexOf(r) < 0) rates.push(r)
    }
    if (rates.length === 0) return tierShortLabel(tier)
    var rateText = rates.join("/") + " Hz"
    return rateText + " · " + tierShortLabel(tier)
}

// ---- Hyprland Lua command ----

function escapeLuaString(value) {
    return String(value)
        .replace(/\\/g, "\\\\")
        .replace(/"/g, '\\"')
}

function buildMonitorLua(output, mode, vrr) {
    var lua = 'hl.monitor({ output = "' + escapeLuaString(output) +
        '", mode = "' + escapeLuaString(mode) + '"'
    var v = coerceVrr(vrr)
    if (v !== null) {
        lua += ", vrr = " + v
    }
    return lua + " })"
}

if (typeof module !== "undefined") {
    module.exports = {
        LOW_BATTERY_HYSTERESIS: LOW_BATTERY_HYSTERESIS,
        DEFAULT_LOW_BATTERY_THRESHOLD: DEFAULT_LOW_BATTERY_THRESHOLD,
        RATE_TOLERANCE_HZ: RATE_TOLERANCE_HZ,
        VALID_FEEDBACK_MODES: VALID_FEEDBACK_MODES,
        VRR_OPTIONS: VRR_OPTIONS,
        isWeakSerial: isWeakSerial,
        identityOf: identityOf,
        describeIdentity: describeIdentity,
        hasIdentity: hasIdentity,
        compatibleIdentity: compatibleIdentity,
        coerceVrr: coerceVrr,
        vrrLabel: vrrLabel,
        vrrShortLabel: vrrShortLabel,
        cloneEntry: cloneEntry,
        normalizeEntry: normalizeEntry,
        entryEquals: entryEquals,
        entryProfileChanged: entryProfileChanged,
        parseMonitorList: parseMonitorList,
        ensureIds: ensureIds,
        matchMonitors: matchMonitors,
        createEntryFromMonitor: createEntryFromMonitor,
        parseThreshold: parseThreshold,
        reconcileConfiguration: reconcileConfiguration,
        sanitizeThreshold: sanitizeThreshold,
        resolvePowerTier: resolvePowerTier,
        powerSource: powerSource,
        targetForTier: targetForTier,
        effectiveTarget: effectiveTarget,
        overrideSurvivesTierChange: overrideSurvivesTierChange,
        sanitizeFeedback: sanitizeFeedback,
        parseModeSimple: parseModeSimple,
        formatRateValue: formatRateValue,
        stepRate: stepRate,
        cycleRate: cycleRate,
        toggleTierTargetMode: toggleTierTargetMode,
        tierDisplayLabel: tierDisplayLabel,
        tierShortLabel: tierShortLabel,
        tierIcon: tierIcon,
        formatSwitchReport: formatSwitchReport,
        formatOsdReport: formatOsdReport,
        escapeLuaString: escapeLuaString,
        buildMonitorLua: buildMonitorLua
    }
}
