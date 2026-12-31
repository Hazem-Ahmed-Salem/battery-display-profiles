// Pure display metadata, scaling, resolution pill, and layout geometry helpers
// shared between BarWidget.qml and Node.js unit tests.

function normalizeScale(scale) {
    var n = parseFloat(String(scale || ""))
    if (!isFinite(n)) return ""
    return String(Math.round(n * 100) / 100)
}

function gcd(a, b) {
    var x = Math.abs(Math.round(a))
    var y = Math.abs(Math.round(b))
    while (y !== 0) {
        var remainder = x % y
        x = y
        y = remainder
    }
    return x
}

// Snap requested fractional scale to the nearest value that divides both
// width*120 and height*120 cleanly into integer logical dimensions for Hyprland.
function cleanScale(scale, width, height) {
    var requested = Number(scale)
    var modeWidth = Number(width)
    var modeHeight = Number(height)
    if (!isFinite(requested) || !isFinite(modeWidth) || !isFinite(modeHeight) ||
        requested <= 0 || modeWidth <= 0 || modeHeight <= 0) {
        return ""
    }

    var divisor = gcd(Math.round(modeWidth * 120), Math.round(modeHeight * 120))
    if (divisor <= 0) return ""

    var scaleUnits = Math.round(requested * 120)
    if (scaleUnits > divisor) scaleUnits = divisor
    if (scaleUnits < 1) scaleUnits = 1
    while (divisor % scaleUnits !== 0) scaleUnits++
    return normalizeScale(scaleUnits / 120)
}

function matchingScaleIndex(scales, currentScale, width, height) {
    var current = Number(currentScale)
    if (!scales || scales.length === 0 || !isFinite(current)) return -1

    var bestIndex = -1
    var bestDistance = Infinity
    var normalizedCurrent = normalizeScale(current)
    for (var i = 0; i < scales.length; i++) {
        if (cleanScale(scales[i], width, height) !== normalizedCurrent) continue

        var distance = Math.abs(Number(scales[i]) - current)
        if (distance < bestDistance) {
            bestIndex = i
            bestDistance = distance
        }
    }
    return bestIndex
}

function availableScales(scales, width, height) {
    if (!scales || Number(width) <= 0 || Number(height) <= 0) return scales || []

    var byEffectiveScale = {}
    for (var i = 0; i < scales.length; i++) {
        var requested = Number(scales[i])
        var effective = Number(cleanScale(requested, width, height))
        if (!isFinite(requested) || !isFinite(effective)) continue

        var key = normalizeScale(effective)
        var existing = byEffectiveScale[key]
        if (!existing || Math.abs(requested - effective) < existing.distance) {
            byEffectiveScale[key] = {
                value: String(scales[i]),
                index: i,
                distance: Math.abs(requested - effective)
            }
        }
    }

    return Object.keys(byEffectiveScale)
        .map(function(key) { return byEffectiveScale[key] })
        .sort(function(a, b) { return a.index - b.index })
        .map(function(candidate) { return candidate.value })
}

// Curated aspect-matched resolution presets (>= 1080p, up to 5, smallest first),
// always keeping the current resolution so the active pill is visible.
var RESOLUTION_LIMIT = 5
var RESOLUTION_MIN_HEIGHT = 1080

function resolutionOptions(availableModes, width, height) {
    if (!availableModes || availableModes.length === 0) return []

    var sizes = {}
    for (var i = 0; i < availableModes.length; i++) {
        var match = /^(\d+)x(\d+)@/.exec(String(availableModes[i]))
        if (!match) continue
        var w = Number(match[1])
        var h = Number(match[2])
        if (w > 0 && h > 0) sizes[w + "x" + h] = { w: w, h: h }
    }

    var all = Object.keys(sizes).map(function(key) { return sizes[key] })
    if (all.length === 0) return []
    all.sort(function(a, b) { return b.w * b.h - a.w * a.h || b.w - a.w })

    var nativeSize = all[0]
    var aspect = nativeSize.w / nativeSize.h
    var options = all.filter(function(size) {
        return size.h >= RESOLUTION_MIN_HEIGHT && Math.abs(size.w / size.h - aspect) < 0.01
    }).slice(0, RESOLUTION_LIMIT).map(function(size) { return size.w + "x" + size.h })

    var current = Number(width) + "x" + Number(height)
    if (sizes[current] && options.indexOf(current) < 0) {
        options.push(current)
        options.sort(function(a, b) { return sizes[b].w * sizes[b].h - sizes[a].w * sizes[a].h })
    }
    return options.reverse()
}

function resolutionLabel(resolution) {
    var match = /^(\d+)x(\d+)$/.exec(String(resolution))
    if (!match) return String(resolution)
    var w = Number(match[1])
    var h = Number(match[2])
    if (h >= 4320) return "8K"
    if (w >= 6000) return "6K"
    if (w >= 5120 && h >= 2880) return "5K"
    if (w >= 5120 && h >= 2160) return "5K2K"
    if (w >= 3840 && h >= 2160) return "4K"
    return h + "p"
}

// ---- Display metadata ----

function isBuiltInName(name) {
    return /^(eDP|LVDS|DSI)(-\d+)?$/i.test(String(name || ""))
}

function displayTitle(display, builtInLabel) {
    if (!display) return ""
    var name = String(display.name || "")
    if (isBuiltInName(name)) return builtInLabel || "Built-in Display"
    var model = String(display.model || "").trim()
    if (model && !/^(0x)?[0-9a-f]+$/i.test(model)) return model
    return String(display.make || "").trim() || name
}

function pixelDensity(width, height, physicalWidth, physicalHeight) {
    if (!(width > 0 && height > 0 && physicalWidth > 0 && physicalHeight > 0)) return 0
    var across = width / (physicalWidth / 25.4)
    var down = height / (physicalHeight / 25.4)
    if (Math.abs(across - down) / Math.max(across, down) > 0.1) return 0
    var ppi = Math.round((across + down) / 2)
    return ppi >= 50 && ppi <= 600 ? ppi : 0
}

function displaySpecs(display) {
    if (!display) return ""
    var parts = []

    var width = Number(display.width)
    var height = Number(display.height)
    if (width > 0 && height > 0) parts.push(width + "×" + height)

    var refresh = Number(display.refreshRate)
    if (refresh > 0) {
        var rounded = Math.abs(refresh - Math.round(refresh)) < 0.05
            ? Math.round(refresh)
            : Number(refresh.toFixed(2))
        parts.push(rounded + " Hz")
    }

    var ppi = pixelDensity(width, height, Number(display.physicalWidth), Number(display.physicalHeight))
    if (ppi > 0) parts.push(ppi + " ppi")

    return parts.join(" · ")
}

// ---- Layout geometry ----

function logicalRect(display) {
    var scale = Number(display.scale) || 1
    var w = Math.round(Number(display.width) / scale)
    var h = Math.round(Number(display.height) / scale)
    if (Number(display.transform) % 2 === 1) {
        var turned = w
        w = h
        h = turned
    }
    return {
        name: String(display.name),
        x: Number(display.x) || 0,
        y: Number(display.y) || 0,
        w: w,
        h: h
    }
}

function copyRects(rects) {
    var list = []
    for (var i = 0; rects && i < rects.length; i++) {
        list.push({
            name: rects[i].name,
            x: rects[i].x,
            y: rects[i].y,
            w: rects[i].w,
            h: rects[i].h
        })
    }
    return list
}

function overlaps(a, b) {
    return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h
}

function layoutBounds(rects) {
    var bounds = { x: Infinity, y: Infinity, right: -Infinity, bottom: -Infinity }
    for (var i = 0; i < rects.length; i++) {
        bounds.x = Math.min(bounds.x, rects[i].x)
        bounds.y = Math.min(bounds.y, rects[i].y)
        bounds.right = Math.max(bounds.right, rects[i].x + rects[i].w)
        bounds.bottom = Math.max(bounds.bottom, rects[i].y + rects[i].h)
    }
    bounds.w = bounds.right - bounds.x
    bounds.h = bounds.bottom - bounds.y
    return bounds
}

function normalizeLayout(rects) {
    var bounds = layoutBounds(rects)
    return rects.map(function(rect) {
        return {
            name: rect.name,
            x: rect.x - bounds.x,
            y: rect.y - bounds.y,
            w: rect.w,
            h: rect.h
        }
    })
}

function alignAlong(pos, size, start, length, snap) {
    var aligned = Math.round(Math.max(start - size + 1, Math.min(start + length - 1, pos)))
    var targets = [start, start + (length - size) / 2, start + length - size]
    var best = aligned
    var bestDistance = snap
    for (var i = 0; i < targets.length; i++) {
        var distance = Math.abs(aligned - targets[i])
        if (distance <= bestDistance) {
            best = Math.round(targets[i])
            bestDistance = distance
        }
    }
    return best
}

function dropDisplay(rects, name, x, y, snap) {
    var all = copyRects(rects)
    var moving = null
    var others = []
    for (var i = 0; i < all.length; i++) {
        if (all[i].name === name) moving = all[i]
        else others.push(all[i])
    }
    if (!moving || others.length === 0) return null

    var best = null
    var bestDistance = Infinity
    for (var j = 0; j < others.length; j++) {
        var other = others[j]
        var alongY = alignAlong(y, moving.h, other.y, other.h, snap)
        var alongX = alignAlong(x, moving.w, other.x, other.w, snap)
        var candidates = [
            { x: other.x - moving.w, y: alongY },
            { x: other.x + other.w, y: alongY },
            { x: alongX, y: other.y - moving.h },
            { x: alongX, y: other.y + other.h }
        ]
        for (var c = 0; c < candidates.length; c++) {
            var placed = { name: name, x: candidates[c].x, y: candidates[c].y, w: moving.w, h: moving.h }
            if (others.some(function(rect) { return overlaps(placed, rect) })) continue
            var distance = Math.hypot(placed.x - x, placed.y - y)
            if (distance < bestDistance) {
                best = placed
                bestDistance = distance
            }
        }
    }
    if (!best) return null

    return normalizeLayout(all.map(function(rect) { return rect.name === name ? best : rect }))
}

function placeDisplay(rects, name, side) {
    var all = copyRects(rects)
    var moving = null
    for (var i = 0; i < all.length; i++) {
        if (all[i].name === name) moving = all[i]
    }
    var others = all.filter(function(rect) { return rect.name !== name })
    if (!moving || others.length === 0) return null

    var bounds = layoutBounds(others)
    var centerX = Math.round(bounds.x + (bounds.w - moving.w) / 2)
    var centerY = Math.round(bounds.y + (bounds.h - moving.h) / 2)
    var point = side === "left" ? { x: bounds.x - moving.w, y: centerY }
        : side === "right" ? { x: bounds.right, y: centerY }
        : side === "above" ? { x: centerX, y: bounds.y - moving.h }
        : { x: centerX, y: bounds.bottom }
    return dropDisplay(all, name, point.x, point.y, Infinity)
}

function sameLayout(a, b) {
    if (!a || !b || a.length !== b.length) return false
    for (var i = 0; i < a.length; i++) {
        var match = null
        for (var j = 0; j < b.length; j++) {
            if (b[j].name === a[i].name) match = b[j]
        }
        if (!match || match.x !== a[i].x || match.y !== a[i].y) return false
    }
    return true
}

// ---- Mode parsing, matching, and resolution helpers ----

function normalizeMode(mode) {
    if (typeof mode !== "string") return ""
    var result = mode.trim().replace(/Hz$/i, "")
    var parts = result.split("@")
    if (parts.length !== 2) return result
    var refreshRate = Number(parts[1])
    if (isNaN(refreshRate)) return result
    return parts[0] + "@" + refreshRate
}

function parseMode(mode) {
    var normalized = normalizeMode(mode)
    var parts = normalized.split("@")
    if (parts.length !== 2) return null
    var resolution = parts[0].split("x")
    if (resolution.length !== 2) return null
    var width = Number(resolution[0])
    var height = Number(resolution[1])
    var refreshRate = Number(parts[1])
    if (isNaN(width) || isNaN(height) || isNaN(refreshRate)) return null
    return {
        width: width,
        height: height,
        refreshRate: refreshRate
    }
}

function formatRefreshRate(rate) {
    var num = Number(rate)
    if (isNaN(num)) return ""
    if (Math.abs(num - Math.round(num)) < 0.005) {
        num = Math.round(num)
    } else {
        num = Number(num.toFixed(2))
    }
    return num + " Hz"
}

function formatChipRate(modeStr) {
    var p = parseMode(modeStr)
    if (!p) return modeStr
    var num = p.refreshRate
    if (Math.abs(num - Math.round(num)) < 0.005) {
        return String(Math.round(num))
    }
    return String(Number(num.toFixed(2)))
}

function modeLabel(mode) {
    var normalized = normalizeMode(mode)
    var parsed = parseMode(normalized)
    if (!parsed) return mode
    return parsed.width + "×" + parsed.height + " · " + formatRefreshRate(parsed.refreshRate)
}

function modesEquivalent(firstMode, secondMode) {
    var first = parseMode(firstMode)
    var second = parseMode(secondMode)
    if (!first || !second) return false
    if (first.width !== second.width || first.height !== second.height) return false
    // Accommodates DRM/KMS PLL jitter (<0.005 Hz) while separating NTSC rates (59.94 vs 60.00)
    return Math.abs(first.refreshRate - second.refreshRate) < 0.01
}

function currentMode(monitor) {
    if (!monitor) return ""
    if (Array.isArray(monitor.availableModes) && monitor.availableModes.length > 0) {
        var currentW = Number(monitor.width)
        var currentH = Number(monitor.height)
        var currentHz = Number(monitor.refreshRate)
        var bestMode = ""
        var bestDiff = 999999

        for (var i = 0; i < monitor.availableModes.length; i++) {
            var p = parseMode(monitor.availableModes[i])
            if (!p) continue
            if ((p.width === currentW && p.height === currentH) ||
                (p.width === currentH && p.height === currentW)) {
                var diff = Math.abs(p.refreshRate - currentHz)
                if (diff < bestDiff) {
                    bestDiff = diff
                    bestMode = normalizeMode(monitor.availableModes[i])
                }
            }
        }
        if (bestMode !== "" && bestDiff < 0.5) {
            return bestMode
        }
    }
    return normalizeMode(monitor.width + "x" + monitor.height + "@" + monitor.refreshRate)
}

function modeExists(monitor, requestedMode) {
    if (!monitor || !Array.isArray(monitor.availableModes)) return false
    for (var i = 0; i < monitor.availableModes.length; i++) {
        if (modesEquivalent(monitor.availableModes[i], requestedMode)) {
            return true
        }
    }
    return false
}

function modesForCurrentResolution(monitor) {
    if (!monitor || !Array.isArray(monitor.availableModes) || monitor.availableModes.length === 0) {
        return []
    }

    var currentW = Number(monitor.width)
    var currentH = Number(monitor.height)
    if (isNaN(currentW) || isNaN(currentH) || currentW <= 0 || currentH <= 0) {
        return []
    }

    var matches = []

    // 1. Direct match with current width and height
    for (var i = 0; i < monitor.availableModes.length; i++) {
        var parsed = parseMode(monitor.availableModes[i])
        if (!parsed) continue
        if (parsed.width === currentW && parsed.height === currentH) {
            matches.push({
                raw: monitor.availableModes[i],
                normalized: normalizeMode(monitor.availableModes[i]),
                parsed: parsed
            })
        }
    }

    // 2. Swapped match for rotated displays (transform 90/270 degrees)
    if (matches.length === 0) {
        for (var j = 0; j < monitor.availableModes.length; j++) {
            var parsedRot = parseMode(monitor.availableModes[j])
            if (!parsedRot) continue
            if (parsedRot.width === currentH && parsedRot.height === currentW) {
                matches.push({
                    raw: monitor.availableModes[j],
                    normalized: normalizeMode(monitor.availableModes[j]),
                    parsed: parsedRot
                })
            }
        }
    }

    matches.sort(function(a, b) {
        return b.parsed.refreshRate - a.parsed.refreshRate
    })

    return matches
}

function modeMatchesCurrentResolution(monitor, mode) {
    if (!monitor || typeof mode !== "string" || mode.trim() === "") return false
    var parsed = parseMode(mode)
    if (!parsed) return false
    var currentW = Number(monitor.width)
    var currentH = Number(monitor.height)
    if (isNaN(currentW) || isNaN(currentH)) return false
    return (parsed.width === currentW && parsed.height === currentH) ||
           (parsed.width === currentH && parsed.height === currentW)
}

function highestMode(monitor) {
    if (!monitor) return ""
    var matches = modesForCurrentResolution(monitor)
    if (matches.length === 0) return currentMode(monitor)
    var best = matches[0]
    for (var i = 1; i < matches.length; i++) {
        if (matches[i].parsed.refreshRate > best.parsed.refreshRate) {
            best = matches[i]
        }
    }
    return best.normalized
}

function lowestMode(monitor) {
    if (!monitor) return ""
    var matches = modesForCurrentResolution(monitor)
    if (matches.length === 0) return currentMode(monitor)
    // Prefer >= 59 Hz to avoid unusable 24Hz/30Hz modes on HDMI/TV displays
    var smoothModes = []
    for (var i = 0; i < matches.length; i++) {
        if (matches[i].parsed.refreshRate >= 59.0) {
            smoothModes.push(matches[i])
        }
    }
    var candidates = (smoothModes.length > 0) ? smoothModes : matches
    var best = candidates[0]
    for (var j = 1; j < candidates.length; j++) {
        if (candidates[j].parsed.refreshRate < best.parsed.refreshRate) {
            best = candidates[j]
        }
    }
    return best.normalized
}

function aspectRatio(width, height) {
    var w = Number(width)
    var h = Number(height)
    if (isNaN(w) || isNaN(h) || w <= 0 || h <= 0) return ""

    var ratio = w / h
    if (Math.abs(ratio - 16 / 9) < 0.02) return "16:9"
    if (Math.abs(ratio - 16 / 10) < 0.02) return "16:10"
    if (Math.abs(ratio - 4 / 3) < 0.02) return "4:3"
    if (Math.abs(ratio - 5 / 4) < 0.02) return "5:4"
    if (Math.abs(ratio - 21 / 9) < 0.05 || Math.abs(ratio - 64 / 27) < 0.05) return "21:9"
    if (Math.abs(ratio - 32 / 9) < 0.05) return "32:9"

    var d = gcd(w, h)
    var rw = w / d
    var rh = h / d
    if (rw < 50 && rh < 50) return rw + ":" + rh
    return (Math.round(ratio * 10) / 10) + ":1"
}

function availableResolutions(monitor) {
    if (!monitor || !Array.isArray(monitor.availableModes) || monitor.availableModes.length === 0) {
        return []
    }

    var currentW = Number(monitor.width)
    var currentH = Number(monitor.height)

    var map = {}
    for (var i = 0; i < monitor.availableModes.length; i++) {
        var rawMode = monitor.availableModes[i]
        var parsed = parseMode(rawMode)
        if (!parsed) continue

        var key = parsed.width + "x" + parsed.height
        if (!map[key]) {
            var isCurrent = (parsed.width === currentW && parsed.height === currentH) ||
                            (parsed.width === currentH && parsed.height === currentW)
            map[key] = {
                width: parsed.width,
                height: parsed.height,
                label: parsed.width + " × " + parsed.height,
                aspect: aspectRatio(parsed.width, parsed.height),
                pixelCount: parsed.width * parsed.height,
                isCurrent: isCurrent,
                refreshRates: [],
                modes: []
            }
        }

        var rateExists = false
        for (var r = 0; r < map[key].refreshRates.length; r++) {
            if (Math.abs(map[key].refreshRates[r] - parsed.refreshRate) < 0.01) {
                rateExists = true
                break
            }
        }
        if (!rateExists) {
            map[key].refreshRates.push(parsed.refreshRate)
        }
        map[key].modes.push(rawMode)
    }

    var list = []
    for (var k in map) {
        if (map.hasOwnProperty(k)) {
            map[k].refreshRates.sort(function(a, b) { return b - a })
            list.push(map[k])
        }
    }

    list.sort(function(a, b) {
        if (b.pixelCount !== a.pixelCount) return b.pixelCount - a.pixelCount
        return b.width - a.width
    })

    return list
}

function modesForResolution(monitor, width, height) {
    if (!monitor || !Array.isArray(monitor.availableModes)) return []
    var targetW = Number(width)
    var targetH = Number(height)
    if (isNaN(targetW) || isNaN(targetH)) return []

    var matches = []
    for (var i = 0; i < monitor.availableModes.length; i++) {
        var parsed = parseMode(monitor.availableModes[i])
        if (!parsed) continue
        if ((parsed.width === targetW && parsed.height === targetH) ||
            (parsed.width === targetH && parsed.height === targetW)) {
            matches.push({
                raw: monitor.availableModes[i],
                normalized: normalizeMode(monitor.availableModes[i]),
                parsed: parsed
            })
        }
    }

    matches.sort(function(a, b) {
        return b.parsed.refreshRate - a.parsed.refreshRate
    })

    return matches
}

function highestModeForResolution(monitor, width, height) {
    if (!monitor) return ""
    var matches = modesForResolution(monitor, width, height)
    if (matches.length === 0) return currentMode(monitor)
    return matches[0].normalized
}

function lowestModeForResolution(monitor, width, height) {
    if (!monitor) return ""
    var matches = modesForResolution(monitor, width, height)
    if (matches.length === 0) return currentMode(monitor)

    var smoothModes = []
    for (var i = 0; i < matches.length; i++) {
        if (matches[i].parsed.refreshRate >= 59.0) {
            smoothModes.push(matches[i])
        }
    }

    var candidates = (smoothModes.length > 0) ? smoothModes : matches
    var best = candidates[0]
    for (var j = 1; j < candidates.length; j++) {
        if (candidates[j].parsed.refreshRate < best.parsed.refreshRate) {
            best = candidates[j]
        }
    }
    return best.normalized
}

var ORIENTATIONS = [
    { transform: 0, degrees: 0, label: "Horizontal (0°)" },
    { transform: 1, degrees: 90, label: "Vertical 90°" },
    { transform: 2, degrees: 180, label: "Flipped (180°)" },
    { transform: 3, degrees: 270, label: "Vertical 270°" }
]

function isSafeConnectorName(name) {
    return typeof name === "string" && /^[A-Za-z0-9._-]+$/.test(name)
}

// Hyprland exposes FALLBACK as its sole virtual output when no physical display is active.
function isVirtualOutputName(name) {
    return /^FALLBACK$/i.test(String(name || "").trim())
}

function numberMonitors(monitors) {
    var list = []
    var raw = Array.isArray(monitors) ? monitors : []
    for (var i = 0; i < raw.length; i++) {
        var m = raw[i]
        if (!m || m.disabled === true || !m.name || isVirtualOutputName(m.name)) continue
        list.push(m)
    }
    list.sort(function(a, b) {
        var ax = Number(a.x) || 0
        var bx = Number(b.x) || 0
        if (ax !== bx) return ax - bx
        var ay = Number(a.y) || 0
        var by = Number(b.y) || 0
        if (ay !== by) return ay - by
        return String(a.name).localeCompare(String(b.name))
    })
    var byName = {}
    for (var j = 0; j < list.length; j++) {
        byName[String(list[j].name)] = j + 1
    }
    return { list: list, byName: byName }
}

function projectionState(allMonitors) {
    var list = Array.isArray(allMonitors) ? allMonitors : []
    var internal = null
    var externals = []
    for (var i = 0; i < list.length; i++) {
        var m = list[i]
        if (!m || !m.name || isVirtualOutputName(m.name)) continue
        if (isBuiltInName(m.name)) {
            if (!internal) internal = m
        } else {
            externals.push(m)
        }
    }

    var primaryExt = externals.length > 0 ? externals[0] : null
    var canSwitch = internal !== null && externals.length > 0
    var externalNames = externals.map(function(e) { return String(e.name) })
    var side = "right"

    if (internal && primaryExt && internal.disabled !== true && primaryExt.disabled !== true) {
        var iRect = logicalRect(internal)
        var eRect = logicalRect(primaryExt)
        var dx = (eRect.x + eRect.w / 2) - (iRect.x + iRect.w / 2)
        var dy = (eRect.y + eRect.h / 2) - (iRect.y + iRect.h / 2)
        if (Math.abs(dx) >= Math.abs(dy)) {
            side = dx >= 0 ? "right" : "left"
        } else {
            side = dy >= 0 ? "down" : "up"
        }
    }

    if (!canSwitch) {
        return {
            mode: "single",
            side: side,
            canSwitch: false,
            internalName: internal ? String(internal.name) : "",
            externalNames: externalNames
        }
    }

    var intOff = internal.disabled === true
    var anyExtOn = externals.some(function(e) { return e.disabled !== true })
    var anyMirrored = list.some(function(m) {
        return m && m.disabled !== true && m.mirrorOf && m.mirrorOf !== "none"
    })

    var mode = "extend"
    if (anyMirrored) {
        mode = "mirror"
    } else if (intOff && anyExtOn) {
        mode = "external"
    } else if (!intOff && !anyExtOn) {
        mode = "internal"
    }

    return {
        mode: mode,
        side: side,
        canSwitch: true,
        internalName: internal ? String(internal.name) : "",
        externalNames: externalNames
    }
}

function autoDetectMonitor(monitors) {
    if (!Array.isArray(monitors) || monitors.length === 0) return null
    for (var i = 0; i < monitors.length; i++) {
        if (/^(eDP|LVDS)/i.test(monitors[i].name)) return monitors[i]
    }
    for (var j = 0; j < monitors.length; j++) {
        if (monitors[j].focused === true) return monitors[j]
    }
    return monitors[0]
}

if (typeof module !== "undefined") {
    module.exports = {
        ORIENTATIONS: ORIENTATIONS,
        isSafeConnectorName: isSafeConnectorName,
        isVirtualOutputName: isVirtualOutputName,
        numberMonitors: numberMonitors,
        projectionState: projectionState,
        normalizeScale: normalizeScale,
        cleanScale: cleanScale,
        matchingScaleIndex: matchingScaleIndex,
        availableScales: availableScales,
        resolutionOptions: resolutionOptions,
        resolutionLabel: resolutionLabel,
        isBuiltInName: isBuiltInName,
        displayTitle: displayTitle,
        pixelDensity: pixelDensity,
        displaySpecs: displaySpecs,
        logicalRect: logicalRect,
        copyRects: copyRects,
        normalizeLayout: normalizeLayout,
        dropDisplay: dropDisplay,
        placeDisplay: placeDisplay,
        sameLayout: sameLayout,
        normalizeMode: normalizeMode,
        parseMode: parseMode,
        formatRefreshRate: formatRefreshRate,
        formatChipRate: formatChipRate,
        modeLabel: modeLabel,
        modesEquivalent: modesEquivalent,
        currentMode: currentMode,
        modeExists: modeExists,
        modesForCurrentResolution: modesForCurrentResolution,
        modeMatchesCurrentResolution: modeMatchesCurrentResolution,
        highestMode: highestMode,
        lowestMode: lowestMode,
        aspectRatio: aspectRatio,
        availableResolutions: availableResolutions,
        modesForResolution: modesForResolution,
        highestModeForResolution: highestModeForResolution,
        lowestModeForResolution: lowestModeForResolution,
        autoDetectMonitor: autoDetectMonitor
    }
}
