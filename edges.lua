-- hazem.battery.display: let the cursor cross where monitors only partly meet.
--
-- Adapted from corico.monitor/edges.lua (MIT).
-- Loaded via ~/.local/state/omarchy/toggles/hypr/hazem-battery-display-edges.lua
-- only while "Cursor crosses mismatched edges" is enabled. Runs inside Hyprland's
-- embedded Lua runtime with zero external processes or power-state polling, and
-- pauses automatically while any window is fullscreen.

local TICK_MS = 8
local ON_EDGE = 0.5
local TOUCH = 2

if hazem_display_edges_timer then
  hazem_display_edges_timer:set_enabled(false)
end

local rects, last

local function load_rects()
  rects = {}
  for _, m in ipairs(hl.get_monitors()) do
    if m.enabled ~= false and not m.is_mirror and (m.scale or 0) > 0 then
      local w = math.floor(m.width / m.scale + 0.5)
      local h = math.floor(m.height / m.scale + 0.5)
      if m.transform % 2 == 1 then w, h = h, w end
      rects[#rects + 1] = { l = m.x, t = m.y, r = m.x + w, b = m.y + h }
    end
  end
end

local function on(r, x, y)
  return x >= r.l - ON_EDGE and x <= r.r + ON_EDGE and y >= r.t - ON_EDGE and y <= r.b + ON_EDGE
end

local function covered(x, y)
  for _, r in ipairs(rects) do
    if x >= r.l and x <= r.r and y >= r.t and y <= r.b then return true end
  end
  return false
end

local function clamp(v, lo, hi)
  return math.max(lo, math.min(hi, v))
end

local function across(m, side, x, y)
  local best, best_d
  for _, n in ipairs(rects) do
    if n ~= m then
      local tx, ty
      if side == "right" and math.abs(n.l - m.r) <= TOUCH then
        tx, ty = n.l + 1, clamp(y, n.t, n.b - 1)
      elseif side == "left" and math.abs(n.r - m.l) <= TOUCH then
        tx, ty = n.r - 1, clamp(y, n.t, n.b - 1)
      elseif side == "bottom" and math.abs(n.t - m.b) <= TOUCH then
        tx, ty = clamp(x, n.l, n.r - 1), n.t + 1
      elseif side == "top" and math.abs(n.b - m.t) <= TOUCH then
        tx, ty = clamp(x, n.l, n.r - 1), n.b - 1
      end
      if tx then
        local d = math.abs(tx - x) + math.abs(ty - y)
        if not best_d or d < best_d then best, best_d = { x = tx, y = ty }, d end
      end
    end
  end
  return best
end

local function hit_edges(m, p, from)
  local dx, dy = p.x - from.x, p.y - from.y
  local hits = {}
  if dx > 0 and math.abs(p.x - m.r) <= ON_EDGE and not covered(m.r + 1, p.y) then
    hits[#hits + 1] = { side = "right", push = dx }
  elseif dx < 0 and math.abs(p.x - m.l) <= ON_EDGE and not covered(m.l - 1, p.y) then
    hits[#hits + 1] = { side = "left", push = -dx }
  end
  if dy > 0 and math.abs(p.y - m.b) <= ON_EDGE and not covered(p.x, m.b + 1) then
    hits[#hits + 1] = { side = "bottom", push = dy }
  elseif dy < 0 and math.abs(p.y - m.t) <= ON_EDGE and not covered(p.x, m.t - 1) then
    hits[#hits + 1] = { side = "top", push = -dy }
  end
  table.sort(hits, function(a, b) return a.push > b.push end)
  return hits
end

local function fullscreen()
  local w = hl.get_active_window()
  return w ~= nil and (w.fullscreen or 0) ~= 0
end

local function tick()
  local p = hl.get_cursor_pos()
  if not p then return end
  local from = last
  last = { x = p.x, y = p.y }
  if not from or (from.x == p.x and from.y == p.y) then return end
  if not rects then load_rects() end
  if #rects < 2 then return end

  local m
  for _, r in ipairs(rects) do
    if on(r, p.x, p.y) then m = r break end
  end
  if not m then rects = nil return end
  if p.x > m.l + ON_EDGE and p.x < m.r - ON_EDGE and p.y > m.t + ON_EDGE and p.y < m.b - ON_EDGE then
    return
  end

  for _, hit in ipairs(hit_edges(m, p, from)) do
    local to = across(m, hit.side, p.x, p.y)
    if to then
      if fullscreen() then return end
      hl.dispatch(hl.dsp.cursor.move({ x = to.x, y = to.y }))
      last = to
      return
    end
  end
end

for _, event in ipairs({ "monitor.added", "monitor.removed", "monitor.layout_changed" }) do
  hl.on(event, function() rects = nil end)
end

hazem_display_edges_timer = hl.timer(tick, { timeout = TICK_MS, type = "repeat" })
