-- HollowOS Radar: Create: Radars on a scope. Contacts by type and distance, filters, alerts.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local scope = dofile("/hollow/lib/radarscope.lua")
local rd = hollow.radar
cfg.radar = cfg.radar or {}
local rc = cfg.radar
rc.filter = rc.filter or {}
rc.zoom = rc.zoom or 1

local view = "scope"      -- "scope", "list" or "log"
local NEXT_VIEW = { scope = "list", list = "log", log = "scope" }
local sel = nil           -- selected track id
local scroll = 0
local spots, rows, btns = {}, {}, {}
local firing, fireNames = false, {}

if not rd then
  ui.clear(theme.bg); ui.header("Radar")
  ui.text(2, 3, "The radar service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local DIRS = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
local function dir(b) return DIRS[math.floor(((b or 0) + 22.5) / 45) % 8 + 1] end

local function visible()
  local out = {}
  for _, t in ipairs(rd.list) do
    if rc.filter[t.category] ~= false then out[#out + 1] = t end
  end
  return out
end

local function detail(t, x, y, w)
  if not t then return end
  ui.text(x, y, ui.trunc(t.label, w), scope.COLOURS[t.category] or theme.text, theme.bg)
  ui.text(x, y + 1, ui.trunc(rd.CATEGORY_NAMES[t.category] or t.category, w), theme.dim, theme.bg)
  ui.text(x, y + 2, ui.trunc(math.floor(t.dist) .. " m " .. dir(t.bearing), w), theme.text, theme.bg)
  ui.text(x, y + 3, ui.trunc((t.height >= 0 and "+" or "") .. math.floor(t.height) .. " m high", w), theme.text, theme.bg)
  ui.text(x, y + 4, ui.trunc(string.format("%.1f m/s", t.speed or 0), w), theme.text, theme.bg)
  ui.text(x, y + 5, ui.trunc(math.floor(t.pos.x) .. " " .. math.floor(t.pos.y) .. " " .. math.floor(t.pos.z), w), theme.dim, theme.bg)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local n = #rd.list
  ui.header("Radar", #rd.radars == 0 and "no radar" or (n .. " contact" .. (n == 1 and "" or "s")))
  rows, spots = {}, {}
  if #rd.radars == 0 then
    local lines = ui.wrap("No Create: Radars radar is connected. Put the computer next to a Radar Bearing (with dishes) or a stationary radar, or connect it with a wired modem (right-click the modem so it turns red). This needs a Create: Radars version with ComputerCraft support.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
  elseif view == "scope" then
    local side = w >= 44 and 18 or 0
    local r1 = rd.radars[1]
    local range = (rd.range or 64) / rc.zoom
    spots = scope.draw(1, 2, w - side, h - 2, { tracks = visible(), range = range, sweep = r1 and r1.rotation,
      selected = sel, filter = rc.filter, theme = theme, ui = ui, zone = rc.zone and rc.zone.radius })
    if side > 0 then
      local x = w - side + 2
      local y = 3
      -- radar info
      ui.text(x, y, ui.trunc(#rd.radars .. " radar" .. (#rd.radars == 1 and "" or "s"), side - 2), theme.moon, theme.bg)
      if r1 and r1.dishes then ui.text(x, y + 1, ui.trunc(r1.dishes .. " dishes", side - 2), theme.dim, theme.bg) end
      ui.text(x, y + 2, ui.trunc("range " .. math.floor(rd.range or 0) .. " m", side - 2), theme.dim, theme.bg)
      y = y + 4
      -- what's out there
      for _, c in ipairs({ "PLAYER", "HOSTILE", "MOB", "ANIMAL", "VS2", "PROJECTILE", "CONTRAPTION", "ITEM", "MISC" }) do
        local k = rd.counts[c]
        if k and y < h - 8 then
          ui.text(x, y, scope.LETTERS[c], scope.COLOURS[c], theme.bg)
          ui.text(x + 2, y, ui.trunc(rd.CATEGORY_NAMES[c] .. " " .. k, side - 4), rc.filter[c] == false and theme.dim or theme.text, theme.bg)
          y = y + 1
        end
      end
      local t = sel and rd.tracks[sel]
      if t then detail(t, x, h - 7, side - 2) end
    end
  elseif view == "log" then
    -- everything that came into range, newest first
    local per = h - 3
    local log = rd.log or {}
    scroll = math.max(0, math.min(scroll, math.max(0, #log - per)))
    if #log == 0 then ui.text(2, 3, "Nothing has come into range yet.", theme.dim, theme.bg) end
    for i = 1, per do
      local l = log[i + scroll]
      if not l then break end
      local y = 2 + i
      ui.text(2, y, l.time, theme.dim, theme.bg)
      local tx = 2 + #l.time + 1
      ui.text(tx, y, scope.LETTERS[l.category] or "?", scope.COLOURS[l.category] or theme.text, theme.bg)
      local right = l.dist .. "m " .. l.dir
      ui.text(tx + 2, y, ui.trunc(l.label, w - tx - #right - 3), theme.text, theme.bg)
      ui.text(w - #right, y, right, theme.dim, theme.bg)
    end
  else
    -- list, nearest first
    local list = visible()
    local per = h - 3
    scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
    if #list == 0 then ui.text(2, 3, "Nothing in range.", theme.dim, theme.bg) end
    for i = 1, per do
      local t = list[i + scroll]
      if not t then break end
      local y = 2 + i
      local on = sel == t.id
      local bg = on and theme.accent or theme.bg
      ui.fill(1, y, w, 1, bg)
      ui.text(2, y, scope.LETTERS[t.category] or "?", scope.COLOURS[t.category] or theme.text, bg)
      local right = math.floor(t.dist) .. "m " .. dir(t.bearing) .. "  " .. string.format("%.0f", t.speed) .. "m/s"
      ui.text(4, y, ui.trunc(t.label, w - #right - 6), on and theme.onAccent or theme.text, bg)
      ui.text(w - #right, y, right, on and theme.onAccent or theme.dim, bg)
      rows[#rows + 1] = { id = t.id, x = 1, y = y, w = w, h = 1 }
    end
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "view", label = NEXT_VIEW[view]:sub(1, 1):upper() .. NEXT_VIEW[view]:sub(2) },
    { id = "zoom", label = "x" .. rc.zoom, bg = theme.bar, fg = theme.text },
    { id = "filter", label = "Show", bg = theme.bar, fg = theme.text },
    { id = "alerts", label = "Alerts", bg = theme.bar, fg = theme.text },
    { id = "zone", label = (rc.zone and rc.zone.radius) and ("Zone " .. rc.zone.radius .. "m") or "Zone", bg = theme.bar, fg = (rc.zone and rc.zone.radius) and colors.red or theme.text },
  }
  -- Create: Radars fire controllers (cannons): one button to start and stop them all
  local fire = {}
  for _, wpn in ipairs(rd.weapons()) do if wpn.kind == "fire" then fire[#fire + 1] = wpn.name end end
  if #fire > 0 then
    local ok, on = pcall(peripheral.call, fire[1], "isPowered")
    firing = ok and on or false
    table.insert(items, 2, { id = "fire", label = firing and "CEASE FIRE" or "Fire", bg = firing and theme.err or theme.bar, fg = colors.white })
  end
  fireNames = fire
  btns = ui.buttonRow(2, h, items, w)
end

local CATS = { "PLAYER", "HOSTILE", "MOB", "ANIMAL", "VS2", "PROJECTILE", "CONTRAPTION", "ITEM", "MISC" }
local ALERTABLE = { "PLAYER", "VS2", "PROJECTILE", "CONTRAPTION", "ITEM", "MISC" } -- mobs are only shown, never alerted

local function act(id)
  if id == "fire" then
    if not firing and not ui.confirm("Open fire?", "Every cannon on a fire controller starts firing.", "Fire", true) then return end
    for _, n in ipairs(fireNames) do pcall(peripheral.call, n, firing and "fireOff" or "fireOn") end
  elseif id == "zone" then
    rc.zone = rc.zone or {}
    local i = ui.choose("Perimeter", {
      "Set the distance (" .. (rc.zone.radius and (rc.zone.radius .. " m") or "off") .. ")",
      "Lock down when crossed: " .. (rc.zone.lockdown and "on" or "off"),
      "Turn the perimeter off" })
    if i == 1 then
      local v = tonumber(ui.prompt("Perimeter", "Alert when a player or ship comes closer than this many blocks to the radar:", tostring(rc.zone.radius or 32)) or "")
      if v and v > 0 then rc.zone.radius = math.floor(v) end
    elseif i == 2 then
      if not rc.zone.lockdown and not ui.confirm("Lock down", "Lock the base down (Security) when a player or ship crosses the perimeter?", "Turn on") then return end
      rc.zone.lockdown = not rc.zone.lockdown
    elseif i == 3 then rc.zone.radius = nil end
    hollow.saveConfig()
  elseif id == "view" then view = NEXT_VIEW[view]; scroll = 0
  elseif id == "zoom" then
    rc.zoom = ({ [1] = 2, [2] = 4, [4] = 1 })[rc.zoom] or 1
    hollow.saveConfig()
  elseif id == "filter" or id == "alerts" then
    local tbl = id == "filter" and rc.filter or rc.alerts
    local cats = id == "filter" and CATS or ALERTABLE
    while true do
      local opts = {}
      for i, c in ipairs(cats) do
        local on
        if id == "filter" then on = tbl[c] ~= false else on = tbl[c] == true end
        opts[i] = rd.CATEGORY_NAMES[c] .. ": " .. (on and "on" or "off")
      end
      local i = ui.choose(id == "filter" and "Show on the scope" or "Alert when one appears", opts)
      if not i then break end
      local c = cats[i]
      if id == "filter" then tbl[c] = (tbl[c] == false) and nil or false
      else tbl[c] = not tbl[c] end
      hollow.saveConfig()
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_radar" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      local hit = nil
      for _, s in ipairs(spots) do if math.abs(s.x - x) <= 1 and s.y == y then hit = s.id end end
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then hit = r.id end end
      sel = hit
    end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  end
end
