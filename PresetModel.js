// Pure kanshi-style multi-monitor layout preset helpers shared between
// Service.qml, PresetController.qml, BarWidget.qml, and Node.js unit tests.
//
// Identity matching is injected via `matchFn` (ProfileModel.matchMonitors) so
// this file remains dependency-free for both QML and Node.js environments.

var MAX_PRESETS = 16
var MAX_NAME_LENGTH = 32
var SAFE_CONNECTOR = /^[A-Za-z0-9._-]+$/
var SUGGESTED_NAMES = ["Desk", "Travel", "Presentation"]
var SCALE_EPSILON = 0.001

function trimStr(value) {
    return String(value === null || value === undefined ? "" : value).trim()
}

function isBuiltInName(name) {
    return /^(eDP|LVDS|DSI)(-\d+)?$/i.test(trimStr(name))
}

function neutralizeMarkup(value) {
    return String(value === null || value === undefined ? "" : value)
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
}

function sanitizeName(raw) {
    if (raw === null || raw === undefined) return ""
    var cleaned = String(raw).replace(/[\x00-\x1f\x7f]/g, "").trim()
    if (cleaned === "") return ""
    if (cleaned.length > MAX_NAME_LENGTH) {
        cleaned = cleaned.slice(0, MAX_NAME_LENGTH).trim()
    }
    return cleaned
}

function normalizePosition(pos) {
    if (pos === null || pos === undefined || pos === "") return null
    var s = trimStr(pos)
    var m = /^(-?\d+)x(-?\d+)$/.exec(s)
    if (!m) return null
    return Number(m[1]) + "x" + Number(m[2])
}

function normalizeScale(val) {
    if (val === null || val === undefined || val === "") return null
    var n = Number(val)
    if (!isFinite(n) || n <= 0 || n > 8) return null
    return Math.round(n * 100) / 100
}

function normalizeTransform(val) {
    if (val === null || val === undefined || val === "") return null
    var n = Number(val)
    if (!isFinite(n) || Math.floor(n) !== n || n < 0 || n > 7) return null
    return n
}

function normalizePositiveInt(val) {
    if (val === null || val === undefined || val === "") return null
    var n = Number(val)
    if (!isFinite(n) || n <= 0) return null
    return Math.round(n)
}

function coerceVrrSimple(val) {
    if (val === null || val === undefined || val === "") return null
    if (val === false) return 0
    if (val === true) return 1
    var n = Number(val)
    if (!isFinite(n) || Math.floor(n) !== n) return null
    return (n >= 0 && n <= 3) ? n : null
}

function cloneOutput(out) {
    var modeStr = trimStr(out.mode).replace(/Hz$/i, "")
    return {
        make: trimStr(out.make),
        model: trimStr(out.model),
        serial: trimStr(out.serial),
        name: trimStr(out.name),
        position: normalizePosition(out.position),
        scale: normalizeScale(out.scale),
        transform: normalizeTransform(out.transform),
        width: normalizePositiveInt(out.width),
        height: normalizePositiveInt(out.height),
        mode: modeStr,
        vrr: coerceVrrSimple(out.vrr)
    }
}

function normalizeOutput(raw) {
    if (!raw || typeof raw !== "object") return null
    var out = cloneOutput(raw)
    if (out.name === "" && out.make === "" && out.model === "") return null
    return out
}

function clonePreset(preset) {
    var outs = []
    var rawOuts = Array.isArray(preset.outputs) ? preset.outputs : []
    for (var i = 0; i < rawOuts.length; i++) {
        var o = normalizeOutput(rawOuts[i])
        if (o) outs.push(o)
    }
    var disableInternal = preset.disableInternal === true
    return {
        name: sanitizeName(preset.name),
        autoApply: preset.autoApply === true,
        mirror: disableInternal ? false : (preset.mirror === true),
        disableInternal: disableInternal,
        lockProfile: preset.lockProfile === true,
        outputs: outs
    }
}

function normalizePreset(raw) {
    if (!raw || typeof raw !== "object") return null
    var preset = clonePreset(raw)
    if (preset.name === "" || preset.outputs.length === 0) return null
    return preset
}

function parsePresetList(container) {
    if (!container || typeof container !== "object") return []
    var rawList = []

    if (Array.isArray(container.presets)) {
        rawList = container.presets
    } else if (typeof container.presets === "string") {
        try {
            var parsed = JSON.parse(container.presets)
            if (Array.isArray(parsed)) rawList = parsed
        } catch (e) {}
    }

    var out = []
    var seen = {}
    for (var i = 0; i < rawList.length && out.length < MAX_PRESETS; i++) {
        var preset = normalizePreset(rawList[i])
        if (!preset) continue
        var key = preset.name.toLowerCase()
        if (seen[key]) continue
        seen[key] = true
        out.push(preset)
    }
    return out
}

function outputSignatureToken(item, isWeakSerialFn) {
    var make = trimStr(item && item.make)
    var model = trimStr(item && item.model)
    var serial = trimStr(item && item.serial)
    if (make !== "" || model !== "") {
        var weak = (typeof isWeakSerialFn === "function") ? isWeakSerialFn(serial) : (serial === "" || /^0+$/.test(serial))
        var ser = weak ? "" : serial
        return "id:" + make + "\x1f" + model + "\x1f" + ser
    }
    return "name:" + trimStr(item && item.name)
}

function activeLiveMonitors(liveMonitors) {
    var list = Array.isArray(liveMonitors) ? liveMonitors : []
    var out = []
    for (var i = 0; i < list.length; i++) {
        var mon = list[i]
        if (!mon || typeof mon !== "object") continue
        if (mon.disabled === true) continue
        out.push(mon)
    }
    return out
}

function topologySignature(liveMonitors, isWeakSerialFn) {
    var active = activeLiveMonitors(liveMonitors)
    var tokens = []
    for (var i = 0; i < active.length; i++) {
        tokens.push(outputSignatureToken(active[i], isWeakSerialFn))
    }
    tokens.sort()
    return tokens.join("\x1e")
}

function activeExternalMonitors(liveMonitors) {
    var active = activeLiveMonitors(liveMonitors)
    var out = []
    for (var i = 0; i < active.length; i++) {
        if (!isBuiltInName(active[i].name)) {
            out.push(active[i])
        }
    }
    return out
}

function findBuiltInMonitor(liveMonitors) {
    var list = Array.isArray(liveMonitors) ? liveMonitors : []
    for (var i = 0; i < list.length; i++) {
        var mon = list[i]
        if (mon && typeof mon === "object" && isBuiltInName(mon.name)) {
            return mon
        }
    }
    return null
}

function presetHasBuiltIn(preset) {
    if (!preset || !Array.isArray(preset.outputs)) return false
    for (var i = 0; i < preset.outputs.length; i++) {
        if (isBuiltInName(preset.outputs[i] && preset.outputs[i].name)) {
            return true
        }
    }
    return false
}

function candidatesForPreset(preset, liveMonitors) {
    var list = Array.isArray(liveMonitors) ? liveMonitors : []
    if (preset && preset.disableInternal === true) {
        return activeExternalMonitors(list)
    }
    var out = []
    var includeDisabledBuiltIn = presetHasBuiltIn(preset)
    for (var i = 0; i < list.length; i++) {
        var mon = list[i]
        if (!mon || typeof mon !== "object") continue
        if (mon.disabled === true) {
            if (includeDisabledBuiltIn && isBuiltInName(mon.name)) {
                out.push(mon)
            }
            continue
        }
        out.push(mon)
    }
    return out
}

function formatMonitorMode(mon) {
    if (!mon || typeof mon !== "object") return ""
    var w = normalizePositiveInt(mon.width)
    var h = normalizePositiveInt(mon.height)
    var hz = Number(mon.refreshRate)
    if (!w || !h || !isFinite(hz) || hz <= 0) return ""
    var cleanHz = Math.abs(hz - Math.round(hz)) < 0.05
        ? String(Math.round(hz))
        : String(Number(hz.toFixed(2)))
    return w + "x" + h + "@" + cleanHz
}

function captureLayout(name, liveMonitors, mirrored, options) {
    var cleanName = sanitizeName(name)
    if (cleanName === "") return null
    var opts = (options && typeof options === "object") ? options : {}
    var disableInternal = opts.disableInternal === true
    var lockProfile = opts.lockProfile === true
    var source = disableInternal ? activeExternalMonitors(liveMonitors) : activeLiveMonitors(liveMonitors)
    if (source.length === 0) return null

    var isMirrored = disableInternal ? false : Boolean(mirrored)
    var modeMap = (opts.modesByName && typeof opts.modesByName === "object") ? opts.modesByName : {}
    var vrrMap = (opts.vrrByName && typeof opts.vrrByName === "object") ? opts.vrrByName : {}

    var outputs = []
    for (var i = 0; i < source.length; i++) {
        var mon = source[i]
        var monName = trimStr(mon.name)
        var monMirrored = !disableInternal && (
            (mon.mirrorOf && mon.mirrorOf !== "none") ||
            (isMirrored && !isBuiltInName(monName))
        )
        var lockedMode = ""
        var lockedVrr = null
        if (lockProfile) {
            var overrideMode = trimStr(modeMap[monName]).replace(/Hz$/i, "")
            lockedMode = overrideMode !== "" ? overrideMode : formatMonitorMode(mon)
            if (vrrMap.hasOwnProperty(monName)) {
                lockedVrr = coerceVrrSimple(vrrMap[monName])
            }
        }
        outputs.push({
            make: trimStr(mon.make),
            model: trimStr(mon.model),
            serial: trimStr(mon.serial),
            name: monName,
            position: monMirrored ? null : ((Number(mon.x) || 0) + "x" + (Number(mon.y) || 0)),
            scale: monMirrored ? null : normalizeScale(mon.scale),
            transform: monMirrored ? null : normalizeTransform(mon.transform),
            width: normalizePositiveInt(mon.width),
            height: normalizePositiveInt(mon.height),
            mode: lockedMode,
            vrr: lockedVrr
        })
    }

    return {
        name: cleanName,
        autoApply: false,
        mirror: isMirrored,
        disableInternal: disableInternal,
        lockProfile: lockProfile,
        outputs: outputs
    }
}

function resolvePreset(preset, liveMonitors, matchFn) {
    if (!preset || !Array.isArray(preset.outputs) || preset.outputs.length === 0 || typeof matchFn !== "function") {
        return { exact: false, byIndex: {} }
    }
    var candidates = candidatesForPreset(preset, liveMonitors)
    if (candidates.length !== preset.outputs.length) {
        return { exact: false, byIndex: {} }
    }

    var synthetic = []
    for (var i = 0; i < preset.outputs.length; i++) {
        var o = preset.outputs[i]
        synthetic.push({
            id: "out-" + i,
            name: o.name,
            make: o.make,
            model: o.model,
            serial: o.serial,
            enabled: true,
            acMode: "",
            batteryMode: ""
        })
    }

    var matchRes = matchFn(synthetic, candidates)
    var byIndex = {}
    var matchedCount = 0
    for (var j = 0; j < synthetic.length; j++) {
        var live = matchRes.byId[synthetic[j].id]
        if (live) {
            byIndex[j] = live
            matchedCount++
        }
    }

    var exact = (matchedCount === preset.outputs.length) &&
        (!matchRes.unmatched || matchRes.unmatched.length === 0)

    return {
        exact: exact,
        byIndex: exact ? byIndex : {}
    }
}

function findAutoPreset(presets, liveMonitors, matchFn) {
    var list = Array.isArray(presets) ? presets : []
    for (var i = 0; i < list.length; i++) {
        var p = list[i]
        if (!p || !p.autoApply) continue
        if (resolvePreset(p, liveMonitors, matchFn).exact) {
            return p
        }
    }
    return null
}

function scaleMatches(liveScale, targetScale) {
    if (targetScale === null || targetScale === undefined) return true
    var a = Number(liveScale)
    var b = Number(targetScale)
    if (!isFinite(a) || !isFinite(b)) return false
    return Math.abs(a - b) <= SCALE_EPSILON
}

function transformMatches(liveTransform, targetTransform) {
    if (targetTransform === null || targetTransform === undefined || targetTransform > 3) return true
    var cur = Number(liveTransform)
    if (!isFinite(cur)) cur = 0
    return cur === targetTransform
}

function positionMatches(liveMon, targetPos) {
    if (targetPos === null || targetPos === undefined || targetPos === "") return true
    var cur = (Number(liveMon.x) || 0) + "x" + (Number(liveMon.y) || 0)
    return cur === targetPos
}

function layoutMatches(preset, liveMonitors, mirrored, matchFn) {
    if (!preset) return false
    var res = resolvePreset(preset, liveMonitors, matchFn)
    if (!res.exact) return false

    if (preset.disableInternal === true) {
        var builtIn = findBuiltInMonitor(liveMonitors)
        if (builtIn && builtIn.disabled !== true) return false
        if (Boolean(mirrored)) return false
    } else if (Boolean(preset.mirror) !== Boolean(mirrored)) {
        return false
    }

    for (var i = 0; i < preset.outputs.length; i++) {
        var out = preset.outputs[i]
        var mon = res.byIndex[i]
        if (!mon) return false
        if (preset.disableInternal !== true && mon.disabled === true) return false
        if (preset.mirror && !isBuiltInName(mon.name)) continue
        if (!scaleMatches(mon.scale, out.scale)) return false
        if (!transformMatches(mon.transform, out.transform)) return false
        if (!preset.mirror && !positionMatches(mon, out.position)) return false
    }
    return true
}

function activePresetName(presets, liveMonitors, mirrored, matchFn) {
    var list = Array.isArray(presets) ? presets : []
    for (var i = 0; i < list.length; i++) {
        if (layoutMatches(list[i], liveMonitors, mirrored, matchFn)) {
            return list[i].name
        }
    }
    return ""
}

function buildLayoutCommand(preset, liveMonitors, matchFn) {
    var res = resolvePreset(preset, liveMonitors, matchFn)
    if (!res.exact) return null
    var args = ["omarchy-hyprland-monitor-layout"]
    var count = 0
    for (var i = 0; i < preset.outputs.length; i++) {
        var out = preset.outputs[i]
        var mon = res.byIndex[i]
        if (!mon || !SAFE_CONNECTOR.test(trimStr(mon.name))) continue
        if (!out.position) continue
        args.push(trimStr(mon.name) + "=" + out.position)
        count++
    }
    return count > 0 ? args : null
}

function planApply(preset, liveMonitors, mirrored, matchFn) {
    var res = resolvePreset(preset, liveMonitors, matchFn)
    if (!res.exact) return null

    var steps = []
    if (preset.disableInternal === true) {
        if (Boolean(mirrored)) {
            steps.push({
                command: ["omarchy-hyprland-monitor-internal-mirror", "off"]
            })
            steps.push({ barrier: true })
        }
        var builtInToDisable = findBuiltInMonitor(liveMonitors)
        if (builtInToDisable && builtInToDisable.disabled !== true) {
            steps.push({
                command: ["omarchy-hyprland-monitor-internal", "off"]
            })
            steps.push({ barrier: true })
        }
    } else {
        var builtInToEnable = null
        for (var b = 0; b < preset.outputs.length; b++) {
            var cand = res.byIndex[b]
            if (cand && isBuiltInName(cand.name) && cand.disabled === true) {
                builtInToEnable = cand
                break
            }
        }
        if (builtInToEnable) {
            steps.push({
                command: ["omarchy-hyprland-monitor-internal", "on"]
            })
            steps.push({ barrier: true })
        }
        var mirrorChanged = Boolean(preset.mirror) !== Boolean(mirrored)
        if (mirrorChanged) {
            steps.push({
                command: ["omarchy-hyprland-monitor-internal-mirror", preset.mirror ? "on" : "off"]
            })
            steps.push({ barrier: true })
        }
    }

    var needsLayout = false
    for (var i = 0; i < preset.outputs.length; i++) {
        var out = preset.outputs[i]
        var mon = res.byIndex[i]
        if (!mon) continue
        var monName = trimStr(mon.name)
        if (!SAFE_CONNECTOR.test(monName)) continue
        if (preset.mirror && !isBuiltInName(monName)) continue

        if (!scaleMatches(mon.scale, out.scale)) {
            steps.push({
                command: ["omarchy-hyprland-monitor-scaling", "--monitor", monName, String(out.scale)]
            })
        }
        if (!transformMatches(mon.transform, out.transform)) {
            steps.push({
                command: ["omarchy-hyprland-monitor-rotate", "--monitor", monName, String(out.transform * 90)]
            })
        }
        if (!preset.mirror && !positionMatches(mon, out.position)) {
            needsLayout = true
        }
    }

    if (!preset.mirror && (needsLayout || steps.length > 0)) {
        steps.push({ barrier: true })
        steps.push({ layout: true })
    }

    return steps
}

function findPresetByName(list, name) {
    var target = sanitizeName(name).toLowerCase()
    if (target === "" || !Array.isArray(list)) return null
    for (var i = 0; i < list.length; i++) {
        if (list[i] && sanitizeName(list[i].name).toLowerCase() === target) {
            return list[i]
        }
    }
    return null
}

function upsertPreset(list, preset) {
    var norm = normalizePreset(preset)
    var current = Array.isArray(list) ? list.map(clonePreset) : []
    if (!norm) return current

    var key = norm.name.toLowerCase()
    for (var i = 0; i < current.length; i++) {
        if (current[i].name.toLowerCase() === key) {
            current[i] = norm
            return current
        }
    }
    if (current.length >= MAX_PRESETS) return current
    current.push(norm)
    return current
}

function setAutoApply(list, name, on, matchFn, isWeakSerialFn) {
    var key = sanitizeName(name).toLowerCase()
    var enabled = Boolean(on)
    var current = Array.isArray(list) ? list.map(clonePreset) : []
    var targetIdx = -1
    for (var i = 0; i < current.length; i++) {
        if (current[i].name.toLowerCase() === key) {
            targetIdx = i
            break
        }
    }
    if (targetIdx < 0) return current

    current[targetIdx].autoApply = enabled
    if (enabled) {
        var targetSig = topologySignature(current[targetIdx].outputs, isWeakSerialFn)
        for (var j = 0; j < current.length; j++) {
            if (j === targetIdx || !current[j].autoApply) continue
            if (topologySignature(current[j].outputs, isWeakSerialFn) === targetSig) {
                current[j].autoApply = false
            }
        }
    }
    return current
}

function removePreset(list, name) {
    var key = sanitizeName(name).toLowerCase()
    var current = Array.isArray(list) ? list : []
    var out = []
    for (var i = 0; i < current.length; i++) {
        if (current[i] && current[i].name.toLowerCase() !== key) {
            out.push(clonePreset(current[i]))
        }
    }
    return out
}

function renamePreset(list, oldName, newName) {
    var oldKey = sanitizeName(oldName).toLowerCase()
    var cleanNew = sanitizeName(newName)
    var current = Array.isArray(list) ? list.map(clonePreset) : []
    if (oldKey === "" || cleanNew === "") return current
    var newKey = cleanNew.toLowerCase()
    var targetIdx = -1
    for (var i = 0; i < current.length; i++) {
        var k = current[i].name.toLowerCase()
        if (k === oldKey) targetIdx = i
        else if (k === newKey) return current // collision with another preset
    }
    if (targetIdx < 0) return current
    current[targetIdx].name = cleanNew
    return current
}

function nextCopyName(list, sourceName) {
    var base = sanitizeName(sourceName)
    if (base === "") return ""
    var used = {}
    var arr = Array.isArray(list) ? list : []
    for (var i = 0; i < arr.length; i++) {
        if (arr[i] && arr[i].name) used[sanitizeName(arr[i].name).toLowerCase()] = true
    }
    var suffix = " Copy"
    var candidate = sanitizeName(base.slice(0, Math.max(1, MAX_NAME_LENGTH - suffix.length)).trim() + suffix)
    if (candidate !== "" && !used[candidate.toLowerCase()]) return candidate
    for (var n = 2; n <= MAX_PRESETS + 2; n++) {
        var numSuffix = " Copy " + n
        var c = sanitizeName(base.slice(0, Math.max(1, MAX_NAME_LENGTH - numSuffix.length)).trim() + numSuffix)
        if (c !== "" && !used[c.toLowerCase()]) return c
    }
    return ""
}

function duplicatePreset(list, sourceName) {
    var current = Array.isArray(list) ? list.map(clonePreset) : []
    if (current.length >= MAX_PRESETS) return current
    var src = findPresetByName(current, sourceName)
    if (!src) return current
    var copyName = nextCopyName(current, src.name)
    if (copyName === "") return current
    var copy = clonePreset(src)
    copy.name = copyName
    copy.autoApply = false
    current.push(copy)
    return current
}

function setPresetFlags(list, name, flags) {
    var key = sanitizeName(name).toLowerCase()
    var opts = (flags && typeof flags === "object") ? flags : {}
    var current = Array.isArray(list) ? list.map(clonePreset) : []
    for (var i = 0; i < current.length; i++) {
        if (current[i].name.toLowerCase() !== key) continue
        if (opts.hasOwnProperty("disableInternal")) {
            current[i].disableInternal = Boolean(opts.disableInternal)
            if (current[i].disableInternal) current[i].mirror = false
        }
        if (opts.hasOwnProperty("lockProfile")) {
            current[i].lockProfile = Boolean(opts.lockProfile)
        }
        break
    }
    return current
}

function buildThumbnailModel(preset, allMonitors, matchFn) {
    var empty = { rects: [], mirroredBy: {}, disabledBuiltIn: false }
    if (!preset || !Array.isArray(preset.outputs) || preset.outputs.length === 0) return empty

    var matchedByIdx = {}
    var liveList = Array.isArray(allMonitors) ? allMonitors : []
    if (typeof matchFn === "function" && liveList.length > 0) {
        var synth = []
        for (var s = 0; s < preset.outputs.length; s++) {
            var so = preset.outputs[s]
            synth.push({
                id: "t-" + s,
                name: so.name,
                make: so.make,
                model: so.model,
                serial: so.serial,
                enabled: true,
                acMode: "",
                batteryMode: ""
            })
        }
        var mRes = matchFn(synth, liveList)
        for (var m = 0; m < synth.length; m++) {
            if (mRes.byId[synth[m].id]) matchedByIdx[m] = mRes.byId[synth[m].id]
        }
    }

    var rects = []
    var mirroredBy = {}
    var mirrorHost = ""
    if (preset.mirror === true) {
        for (var h = 0; h < preset.outputs.length; h++) {
            if (isBuiltInName(preset.outputs[h].name)) {
                mirrorHost = trimStr(preset.outputs[h].name)
                break
            }
        }
        if (mirrorHost === "") mirrorHost = trimStr(preset.outputs[0].name)
    }

    var cursorX = 0
    for (var i = 0; i < preset.outputs.length; i++) {
        var out = preset.outputs[i]
        var label = trimStr(out.name) || ("Display " + (i + 1))
        if (preset.mirror === true && label !== mirrorHost) {
            if (!mirroredBy[mirrorHost]) mirroredBy[mirrorHost] = []
            mirroredBy[mirrorHost].push(label)
            continue
        }

        var live = matchedByIdx[i] || null
        var rawW = normalizePositiveInt(out.width) || (live ? normalizePositiveInt(live.width) : null) || 1920
        var rawH = normalizePositiveInt(out.height) || (live ? normalizePositiveInt(live.height) : null) || 1080
        var sc = normalizeScale(out.scale) || (live ? normalizeScale(live.scale) : null) || 1
        var w = Math.max(100, Math.round(rawW / sc))
        var h = Math.max(100, Math.round(rawH / sc))
        var tr = normalizeTransform(out.transform)
        if (tr !== null && tr % 2 === 1) {
            var tmp = w
            w = h
            h = tmp
        }

        var px = cursorX
        var py = 0
        var posMatch = /^(-?\d+)x(-?\d+)$/.exec(trimStr(out.position))
        if (posMatch) {
            px = Number(posMatch[1])
            py = Number(posMatch[2])
        } else {
            cursorX += w
        }

        rects.push({ name: label, x: px, y: py, w: w, h: h })
    }

    return {
        rects: rects,
        mirroredBy: mirroredBy,
        disabledBuiltIn: preset.disableInternal === true
    }
}

function describePreset(preset) {
    if (!preset) return ""
    var n = Array.isArray(preset.outputs) ? preset.outputs.length : 0
    var parts = [n + (n === 1 ? " display" : " displays")]
    if (preset.disableInternal) parts.push("External only")
    else parts.push(preset.mirror ? "Mirror" : "Extend")
    if (preset.lockProfile) parts.push("Locked Hz")
    if (preset.autoApply) parts.push("Auto")
    return parts.join(" · ")
}

if (typeof module !== "undefined") {
    module.exports = {
        MAX_PRESETS: MAX_PRESETS,
        MAX_NAME_LENGTH: MAX_NAME_LENGTH,
        SAFE_CONNECTOR: SAFE_CONNECTOR,
        SUGGESTED_NAMES: SUGGESTED_NAMES,
        isBuiltInName: isBuiltInName,
        neutralizeMarkup: neutralizeMarkup,
        sanitizeName: sanitizeName,
        normalizePosition: normalizePosition,
        normalizeScale: normalizeScale,
        normalizeTransform: normalizeTransform,
        normalizeOutput: normalizeOutput,
        normalizePreset: normalizePreset,
        parsePresetList: parsePresetList,
        topologySignature: topologySignature,
        captureLayout: captureLayout,
        resolvePreset: resolvePreset,
        findAutoPreset: findAutoPreset,
        layoutMatches: layoutMatches,
        activePresetName: activePresetName,
        buildLayoutCommand: buildLayoutCommand,
        planApply: planApply,
        findPresetByName: findPresetByName,
        upsertPreset: upsertPreset,
        setAutoApply: setAutoApply,
        removePreset: removePreset,
        renamePreset: renamePreset,
        nextCopyName: nextCopyName,
        duplicatePreset: duplicatePreset,
        setPresetFlags: setPresetFlags,
        buildThumbnailModel: buildThumbnailModel,
        describePreset: describePreset
    }
}
