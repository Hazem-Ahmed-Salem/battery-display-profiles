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

function cloneOutput(out) {
    return {
        make: trimStr(out.make),
        model: trimStr(out.model),
        serial: trimStr(out.serial),
        name: trimStr(out.name),
        position: normalizePosition(out.position),
        scale: normalizeScale(out.scale),
        transform: normalizeTransform(out.transform)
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
    return {
        name: sanitizeName(preset.name),
        autoApply: preset.autoApply === true,
        mirror: preset.mirror === true,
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

function isWeakSerialSimple(serial) {
    var s = trimStr(serial)
    if (s === "" || /^(0x)?0*$/i.test(s)) return true
    if (/^(none|unknown|n\/a|unspecified|serial)$/i.test(s)) return true
    var hex = /^0x([0-9a-f]+)$/i.exec(s)
    var n = hex ? parseInt(hex[1], 16) : (/^\d+$/.test(s) ? Number(s) : NaN)
    return !isNaN(n) && (n < 0x100 || n === 0x01010101 || n === 0xffffffff)
}

function outputSignatureToken(item) {
    var make = trimStr(item && item.make)
    var model = trimStr(item && item.model)
    var serial = trimStr(item && item.serial)
    if (make !== "" || model !== "") {
        var ser = isWeakSerialSimple(serial) ? "" : serial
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

function topologySignature(liveMonitors) {
    var active = activeLiveMonitors(liveMonitors)
    var tokens = []
    for (var i = 0; i < active.length; i++) {
        tokens.push(outputSignatureToken(active[i]))
    }
    tokens.sort()
    return tokens.join("\x1e")
}

function captureLayout(name, liveMonitors, mirrored) {
    var cleanName = sanitizeName(name)
    if (cleanName === "") return null
    var active = activeLiveMonitors(liveMonitors)
    if (active.length === 0) return null

    var isMirrored = Boolean(mirrored)
    var outputs = []
    for (var i = 0; i < active.length; i++) {
        var mon = active[i]
        var monName = trimStr(mon.name)
        var monMirrored = (mon.mirrorOf && mon.mirrorOf !== "none") ||
            (isMirrored && !isBuiltInName(monName))
        outputs.push({
            make: trimStr(mon.make),
            model: trimStr(mon.model),
            serial: trimStr(mon.serial),
            name: monName,
            position: monMirrored ? null : ((Number(mon.x) || 0) + "x" + (Number(mon.y) || 0)),
            scale: monMirrored ? null : normalizeScale(mon.scale),
            transform: monMirrored ? null : normalizeTransform(mon.transform)
        })
    }

    return {
        name: cleanName,
        autoApply: false,
        mirror: isMirrored,
        outputs: outputs
    }
}

function resolvePreset(preset, liveMonitors, matchFn) {
    if (!preset || !Array.isArray(preset.outputs) || preset.outputs.length === 0 || typeof matchFn !== "function") {
        return { exact: false, byIndex: {} }
    }
    var active = activeLiveMonitors(liveMonitors)
    if (active.length !== preset.outputs.length) {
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

    var matchRes = matchFn(synthetic, active)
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
    if (Boolean(preset.mirror) !== Boolean(mirrored)) return false

    for (var i = 0; i < preset.outputs.length; i++) {
        var out = preset.outputs[i]
        var mon = res.byIndex[i]
        if (!mon) return false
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
    var mirrorChanged = Boolean(preset.mirror) !== Boolean(mirrored)
    if (mirrorChanged) {
        steps.push({
            command: ["omarchy-hyprland-monitor-internal-mirror", preset.mirror ? "on" : "off"]
        })
        steps.push({ barrier: true })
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

function setAutoApply(list, name, on, matchFn) {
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
        var targetSig = topologySignature(current[targetIdx].outputs)
        for (var j = 0; j < current.length; j++) {
            if (j === targetIdx || !current[j].autoApply) continue
            if (topologySignature(current[j].outputs) === targetSig) {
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

function describePreset(preset) {
    if (!preset) return ""
    var n = Array.isArray(preset.outputs) ? preset.outputs.length : 0
    var parts = [n + (n === 1 ? " display" : " displays")]
    parts.push(preset.mirror ? "Mirror" : "Extend")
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
        describePreset: describePreset
    }
}
