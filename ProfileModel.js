// Pure monitor identity matching, power tier resolution, profile target calculation,
// manual override lifecycle, and Hyprland Lua command construction helpers
// shared between Service.qml, BarWidget.qml, and Node.js unit tests.

var LOW_BATTERY_HYSTERESIS = 3
var DEFAULT_LOW_BATTERY_THRESHOLD = 30
var LOW_BATTERY_THRESHOLD_PRESETS = [15, 20, 30, 40, 50]
var LOW_BATTERY_BRIGHTNESS_CAPS = [0, 30, 40, 50, 60]
var RATE_TOLERANCE_HZ = 0.1
var VALID_FEEDBACK_MODES = ["off", "osd", "notification"]
var VALID_FULLSCREEN_BOOST_MODES = ["off", "games", "all"]
var VALID_NIGHTLIGHT_MODES = ["off", "battery", "lowBattery"]

var NIGHTLIGHT_AUTO_OPTIONS = [
    { value: "off", label: "Off" },
    { value: "battery", label: "Battery" },
    { value: "lowBattery", label: "Low Bat" }
]

var FULLSCREEN_BOOST_OPTIONS = [
    { value: "off", label: "Off" },
    { value: "games", label: "Games" },
    { value: "all", label: "All Fullscreen" }
]

var OVERRIDE_DURATION_OPTIONS = [
    { value: 0, label: "Until power" },
    { value: 30, label: "30m" },
    { value: 60, label: "1h" },
    { value: 120, label: "2h" }
]

var GAME_CLASS_RE = /^(steam_app_\d+|gamescope|lutris|heroic|wine|explorer\.exe|retroarch|rpcs3|dolphin-emu|yuzu|ryujinx|cemu|pcsx2|minecraft.*|prism.*|bottles)$/i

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

function sanitizeBrightnessCap(val) {
    if (val === null || val === undefined || val === "" || val === false) return 0
    var n = Number(val)
    if (isNaN(n) || !isFinite(n)) return 0
    n = Math.round(n)
    if (n <= 0) return 0
    if (n < 10) return 10
    if (n > 100) return 100
    return n
}

function sanitizeNightlightAuto(val) {
    var s = trimStr(val).toLowerCase()
    if (s === "lowbattery" || s === "low") return "lowBattery"
    if (s === "battery") return "battery"
    return "off"
}

function sanitizeNightlightTemp(val) {
    var n = Number(val)
    if (!isFinite(n) || n <= 0) return 4000
    n = Math.round(n / 100) * 100
    if (n < 2500) return 2500
    if (n > 6000) return 6000
    return n
}

function sanitizeTab(val) {
    var s = trimStr(val).toLowerCase()
    return s === "layout" ? "layout" : "display"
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
        brightnessMemory: entry.brightnessMemory === true,
        lowBatteryBrightnessCap: sanitizeBrightnessCap(entry.lowBatteryBrightnessCap)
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
        a.brightnessMemory === b.brightnessMemory &&
        sanitizeBrightnessCap(a.lowBatteryBrightnessCap) === sanitizeBrightnessCap(b.lowBatteryBrightnessCap)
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
        brightnessMemory: false,
        lowBatteryBrightnessCap: 0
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
    var prunedVirtual = false
    var filteredRaw = []
    for (var ri = 0; ri < rawList.length; ri++) {
        var re = rawList[ri]
        if (/^FALLBACK$/i.test(trimStr(re.name)) || /^FALLBACK$/i.test(trimStr(re.id))) {
            changes.push("Removed synthetic virtual output entry: " + (re.name || re.id))
            prunedVirtual = true
            continue
        }
        filteredRaw.push(re)
    }
    rawList = filteredRaw

    if (!hasDiscovered) {
        return {
            entries: rawList,
            byId: {},
            threshold: threshold,
            needsPersist: prunedVirtual,
            changes: changes
        }
    }

    var matchRes = matchMonitors(rawList, liveMonitors)
    var entries = matchRes.entries
    var byId = matchRes.byId
    var needsPersist = matchRes.changed || prunedVirtual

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

function isOverrideActive(override, tier, nowMs) {
    if (!override || trimStr(override.mode) === "") return false
    var expiresAt = Number(override.expiresAt) || 0
    if (expiresAt > 0) {
        var now = (nowMs === undefined || nowMs === null) ? Date.now() : Number(nowMs)
        return now < expiresAt
    }
    return override.tier === tier
}

function nextOverrideExpiryMs(overridesMap, nowMs) {
    if (!overridesMap || typeof overridesMap !== "object") return -1
    var now = (nowMs === undefined || nowMs === null) ? Date.now() : Number(nowMs)
    var earliest = Infinity
    var keys = Object.keys(overridesMap)
    for (var i = 0; i < keys.length; i++) {
        var ov = overridesMap[keys[i]]
        if (!ov) continue
        var exp = Number(ov.expiresAt) || 0
        if (exp <= 0) continue
        var remaining = exp - now
        if (remaining <= 0) return 0
        if (remaining < earliest) earliest = remaining
    }
    return earliest === Infinity ? -1 : earliest
}

function formatExpiryClock(expiresAtMs) {
    var ms = Number(expiresAtMs) || 0
    if (ms <= 0) return ""
    var d = new Date(ms)
    if (isNaN(d.getTime())) return ""
    var hh = d.getHours()
    var mm = d.getMinutes()
    return (hh < 10 ? "0" : "") + hh + ":" + (mm < 10 ? "0" : "") + mm
}

function effectiveTarget(entry, tier, override, options) {
    var base = targetForTier(entry, tier)
    var opts = (options && typeof options === "object") ? options : {}
    var nowMs = opts.nowMs

    // 1. Manual override (highest precedence)
    if (isOverrideActive(override, tier, nowMs)) {
        var ovVrr = override.vrr !== undefined ? coerceVrr(override.vrr) : base.vrr
        return {
            mode: trimStr(override.mode),
            vrr: ovVrr !== null ? ovVrr : base.vrr,
            overridden: true,
            source: "manual"
        }
    }

    // 2. Fullscreen / Game smart boost
    var fs = opts.fullscreenBoost
    if (fs && trimStr(fs.mode) !== "") {
        var fsVrr = coerceVrr(fs.vrr)
        return {
            mode: trimStr(fs.mode),
            vrr: fsVrr !== null ? fsVrr : base.vrr,
            overridden: false,
            source: "fullscreen"
        }
    }

    // 3. Active preset profile lock
    var lock = opts.presetLock
    if (lock && trimStr(lock.mode) !== "") {
        var lockVrr = coerceVrr(lock.vrr)
        return {
            mode: trimStr(lock.mode),
            vrr: lockVrr !== null ? lockVrr : base.vrr,
            overridden: false,
            source: "preset"
        }
    }

    // 4. Power tier default
    return {
        mode: base.mode,
        vrr: base.vrr,
        overridden: false,
        source: "tier"
    }
}

function overrideSurvivesTierChange(entry, oldTier, newTier, override) {
    if (override && (Number(override.expiresAt) || 0) > 0) {
        return true
    }
    if (powerSource(oldTier) !== powerSource(newTier)) return false
    return !entry || trimStr(entry.lowBatteryMode) === ""
}

// ---- Fullscreen / Game smart boost detection ----

function sanitizeFullscreenBoost(val) {
    var s = trimStr(val).toLowerCase()
    return VALID_FULLSCREEN_BOOST_MODES.indexOf(s) >= 0 ? s : "off"
}

function isGameClient(client) {
    if (!client || typeof client !== "object") return false
    var ct = trimStr(client.contentType).toLowerCase()
    if (ct === "game") return true
    if (client.tearingHint === true) return true
    var cls = trimStr(client["class"] || client.wmClass || client.initialClass)
    if (cls !== "" && GAME_CLASS_RE.test(cls)) return true
    return false
}

function detectFullscreenBoostMonitors(toplevels, monitors, mode) {
    var result = {}
    var boostMode = sanitizeFullscreenBoost(mode)
    if (boostMode === "off") return result
    var topList = Array.isArray(toplevels) ? toplevels : []
    var monList = Array.isArray(monitors) ? monitors : []
    if (topList.length === 0 || monList.length === 0) return result

    // Map active workspace id & name -> monitor name
    var monByWsId = {}
    var monByWsName = {}
    var monById = {}
    for (var m = 0; m < monList.length; m++) {
        var mon = monList[m]
        if (!mon || mon.disabled === true || !mon.name) continue
        if (mon.id !== undefined && mon.id !== null) monById[String(mon.id)] = String(mon.name)
        if (mon.activeWorkspace) {
            if (mon.activeWorkspace.id !== undefined && mon.activeWorkspace.id !== null && mon.activeWorkspace.id > 0) {
                monByWsId[String(mon.activeWorkspace.id)] = String(mon.name)
            }
            if (mon.activeWorkspace.name) {
                monByWsName[String(mon.activeWorkspace.name)] = String(mon.name)
            }
        }
        if (mon.specialWorkspace && mon.specialWorkspace.name) {
            monByWsName[String(mon.specialWorkspace.name)] = String(mon.name)
        }
    }

    for (var i = 0; i < topList.length; i++) {
        var tl = topList[i]
        if (!tl || typeof tl !== "object") continue
        // Normalize both Quickshell toplevel ({ lastIpcObject, workspace }) and raw hyprctl client JSON
        var ipc = (tl.lastIpcObject && typeof tl.lastIpcObject === "object") ? tl.lastIpcObject : tl
        var fsFlag = Number(ipc.fullscreen) || 0
        // Bit 2 (value 2) is real fullscreen (excludes maximized bit 1)
        if ((fsFlag & 2) === 0) continue

        var game = isGameClient(ipc)
        if (boostMode === "games" && !game) continue

        var ws = tl.workspace || ipc.workspace || null
        var targetMonName = ""
        if (ws) {
            if (ws.name && monByWsName[String(ws.name)]) {
                targetMonName = monByWsName[String(ws.name)]
            } else if (ws.id !== undefined && ws.id !== null && monByWsId[String(ws.id)]) {
                targetMonName = monByWsId[String(ws.id)]
            }
        }
        if (targetMonName === "" && ipc.monitor !== undefined && ipc.monitor !== null) {
            targetMonName = monById[String(ipc.monitor)] || ""
        }
        if (targetMonName === "") continue

        result[targetMonName] = {
            title: trimStr(ipc.title),
            wmClass: trimStr(ipc["class"] || ipc.wmClass || ipc.initialClass),
            isGame: game
        }
    }
    return result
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

function buildDiagnostics(ctx) {
    var data = (ctx && typeof ctx === "object") ? ctx : {}
    var entries = Array.isArray(data.configuredMonitors) ? data.configuredMonitors : []
    var matchedById = (data.matchedLiveById && typeof data.matchedLiveById === "object") ? data.matchedLiveById : {}
    var failedBrightness = (data.failedBrightness && typeof data.failedBrightness === "object") ? data.failedBrightness : {}
    var overrides = (data.manualOverrides && typeof data.manualOverrides === "object") ? data.manualOverrides : {}
    var fsMap = (data.fullscreenBoostByMonitor && typeof data.fullscreenBoostByMonitor === "object") ? data.fullscreenBoostByMonitor : {}
    var nowMs = (data.nowMs === undefined || data.nowMs === null) ? Date.now() : Number(data.nowMs)

    var monitorsOut = []
    for (var i = 0; i < entries.length; i++) {
        var conf = entries[i]
        var live = matchedById[conf.id] || null
        var hasEdid = hasIdentity(conf)
        var weak = isWeakSerial(conf.serial)
        var identityQuality = hasEdid ? (weak ? "weak-serial" : "strong") : "connector-only"
        var monName = live ? trimStr(live.name) : trimStr(conf.name)
        var isBuiltIn = /^(eDP|LVDS|DSI)(-\d+)?$/i.test(monName)
        var hd = (live && live.hardwareDetails && typeof live.hardwareDetails === "object") ? live.hardwareDetails : null
        var ov = overrides[conf.id] || null
        var ovActive = ov && isOverrideActive(ov, data.powerTier, nowMs)

        monitorsOut.push({
            id: conf.id,
            connector: monName,
            connected: live !== null,
            builtIn: isBuiltIn,
            enabled: conf.enabled !== false,
            identityQuality: identityQuality,
            make: conf.make,
            model: conf.model,
            serial: conf.serial,
            weakSerial: weak,
            vrrCapable: hd && typeof hd.vrrCapable === "boolean" ? hd.vrrCapable : null,
            vrrActive: live && typeof live.vrr === "boolean" ? live.vrr : null,
            brightnessBackend: isBuiltIn ? "backlight" : "ddc",
            brightnessMemory: conf.brightnessMemory === true,
            brightnessLockedOut: Boolean(failedBrightness[conf.id]),
            lowBatteryBrightnessCap: sanitizeBrightnessCap(conf.lowBatteryBrightnessCap),
            overrideActive: Boolean(ovActive),
            fullscreenBoostActive: Boolean(monName && fsMap[monName])
        })
    }

    return {
        tier: trimStr(data.powerTier) || "ac",
        uiAttached: Boolean(data.uiAttached),
        configLoaded: Boolean(data.configLoaded),
        configValid: Boolean(data.configValid),
        lowBatteryThreshold: sanitizeThreshold(data.lowBatteryThreshold),
        fullscreenBoost: sanitizeFullscreenBoost(data.fullscreenBoost),
        nightlightAuto: sanitizeNightlightAuto(data.nightlightAuto),
        presetCount: Array.isArray(data.presets) ? data.presets.length : 0,
        activePreset: trimStr(data.activePresetName),
        presetLock: trimStr(data.presetLockName),
        monitors: monitorsOut
    }
}

if (typeof module !== "undefined") {
    module.exports = {
        LOW_BATTERY_HYSTERESIS: LOW_BATTERY_HYSTERESIS,
        DEFAULT_LOW_BATTERY_THRESHOLD: DEFAULT_LOW_BATTERY_THRESHOLD,
        LOW_BATTERY_THRESHOLD_PRESETS: LOW_BATTERY_THRESHOLD_PRESETS,
        LOW_BATTERY_BRIGHTNESS_CAPS: LOW_BATTERY_BRIGHTNESS_CAPS,
        RATE_TOLERANCE_HZ: RATE_TOLERANCE_HZ,
        VALID_FEEDBACK_MODES: VALID_FEEDBACK_MODES,
        VALID_FULLSCREEN_BOOST_MODES: VALID_FULLSCREEN_BOOST_MODES,
        VALID_NIGHTLIGHT_MODES: VALID_NIGHTLIGHT_MODES,
        FULLSCREEN_BOOST_OPTIONS: FULLSCREEN_BOOST_OPTIONS,
        OVERRIDE_DURATION_OPTIONS: OVERRIDE_DURATION_OPTIONS,
        NIGHTLIGHT_AUTO_OPTIONS: NIGHTLIGHT_AUTO_OPTIONS,
        VRR_OPTIONS: VRR_OPTIONS,
        isWeakSerial: isWeakSerial,
        identityOf: identityOf,
        describeIdentity: describeIdentity,
        hasIdentity: hasIdentity,
        compatibleIdentity: compatibleIdentity,
        coerceVrr: coerceVrr,
        vrrLabel: vrrLabel,
        vrrShortLabel: vrrShortLabel,
        sanitizeBrightnessCap: sanitizeBrightnessCap,
        sanitizeNightlightAuto: sanitizeNightlightAuto,
        sanitizeNightlightTemp: sanitizeNightlightTemp,
        sanitizeTab: sanitizeTab,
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
        isOverrideActive: isOverrideActive,
        nextOverrideExpiryMs: nextOverrideExpiryMs,
        formatExpiryClock: formatExpiryClock,
        effectiveTarget: effectiveTarget,
        overrideSurvivesTierChange: overrideSurvivesTierChange,
        sanitizeFeedback: sanitizeFeedback,
        sanitizeFullscreenBoost: sanitizeFullscreenBoost,
        isGameClient: isGameClient,
        detectFullscreenBoostMonitors: detectFullscreenBoostMonitors,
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
        buildMonitorLua: buildMonitorLua,
        buildDiagnostics: buildDiagnostics
    }
}
