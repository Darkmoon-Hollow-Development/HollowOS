-- HollowOS service: status boards on monitors.
-- Each monitor gets a board picked in the Monitors app: gate, security, storage or base.
-- The text size is chosen to fit the board on whatever size monitor it's on.
-- Monitors can be next to the computer, on wired modems, or on another computer running
-- HollowOS Display over wireless/ender modems (boards are drawn here and sent as finished
-- screen lines, protocol "hollow_display", paired with a display code).

local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
cfg.monitors = cfg.monitors or {}

local BOARDS = {
  { id = "none",     label = "Nothing" },
  { id = "gate",     label = "Stargate status",  minW = 24, minH = 10 },
  { id = "security", label = "Security status",  minW = 24, minH = 10 },
  { id = "storage",  label = "Storage (RS)",     minW = 24, minH = 12 },
  { id = "fusion",   label = "Fusion reactor",   minW = 26, minH = 13 },
  { id = "map",      label = "Map",              minW = 30, minH = 12 },
  { id = "colony",   label = "MineColonies",     minW = 26, minH = 12 },
  { id = "power",    label = "Power",            minW = 24, minH = 10 },
  { id = "base",     label = "Clock and name",   minW = 16, minH = 5 },
}
local byId = {}
for _, b in ipairs(BOARDS) do byId[b.id] = b end

local PROTOCOL = "hollow_display"
local REMOTE_TIMEOUT = 30 -- seconds without a hello before a display counts as gone
local screens = {} -- [name] = { mon, buf, board, scale }
local remotes = {} -- [key] = { id, mon, label, sizes, colour, seen, board, w, h, scale, buf, sent }
local tick = false
local identifyUntil = 0

local mb = { boards = BOARDS }
hollow.monitorBoards = mb

local function remoteKey(id, mon) return "remote:" .. id .. ":" .. mon end

function mb.list()
  local list = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "monitor" then list[#list + 1] = n end
  end
  table.sort(list)
  local rlist = {}
  for key in pairs(remotes) do rlist[#rlist + 1] = key end
  table.sort(rlist)
  for _, k in ipairs(rlist) do list[#list + 1] = k end
  return list
end

-- What the Monitors app shows for a monitor.
function mb.info(name)
  local r = remotes[name]
  if r then
    local online = os.clock() - r.seen < REMOTE_TIMEOUT
    return { remote = true, label = (r.label or ("#" .. r.id)) .. " / " .. r.mon, colour = r.colour, online = online }
  end
  local ok, colour = pcall(peripheral.call, name, "isColour")
  return { remote = false, label = name, colour = ok and colour, online = true }
end

function mb.get(name)
  if hollow.display == name or cfg.display == name then return "desktop" end
  return cfg.monitors[name] or "none"
end

function mb.set(name, board)
  if board == "desktop" then
    if remotes[name] then return end -- the desktop can't run on a remote display
    cfg.display = name
    cfg.monitors[name] = nil
  else
    if cfg.display == name then cfg.display = nil end
    cfg.monitors[name] = board ~= "none" and board or nil
  end
  hollow.saveConfig()
  os.queueEvent("hollow_monitors")
end

function mb.setCode(code)
  cfg.displayCode = (code and code ~= "") and code or nil
  hollow.saveConfig()
end

function mb.identify()
  identifyUntil = os.clock() + 4
  os.queueEvent("hollow_monitors")
end

-- Drawing helpers --------------------------------------------------------------

local function bar(x, y, w, frac, col)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, col)
end

local function title(w, text, right)
  ui.fill(1, 1, w, 1, theme.bar)
  ui.text(1, 1, " ", nil, theme.accent)
  ui.text(3, 1, ui.trunc(text, w - 3), theme.text, theme.bar)
  if right and #right + #text + 5 <= w then ui.text(w - #right, 1, right, theme.dim, theme.bar) end
end

local function bigRow(y, w, text, fg, bg)
  ui.fill(1, y, w, 3, bg)
  ui.center(y + 1, ui.trunc(text, w - 2), fg, bg)
end

local function fe(n)
  if not n then return "?" end
  if n >= 1e9 then return string.format("%.1fG", n / 1e9) end
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fk", n / 1e3) end
  return tostring(math.floor(n))
end

local function clock() return textutils.formatTime(os.time(), false) end

-- Boards -------------------------------------------------------------------------

local function drawGate(w, h)
  title(w, "STARGATE COMMAND", clock())
  local link = hollow.sgc
  local s = link and link.state
  if not s then
    bigRow(3, w, "NO LINK", theme.text, theme.panel)
    local lines = ui.wrap((link and link.err) or "Starting...", w - 2)
    for i, l in ipairs(lines) do if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end end
    return
  end
  local status = tostring(s.status or "?"):upper()
  local bg, fg = theme.panel, theme.text
  if s.destruct then bg, fg = tick and theme.err or colors.orange, colors.white
  elseif s.incoming then bg, fg = tick and theme.err or theme.bg, colors.white
  elseif s.dialing then bg, fg = colors.yellow, colors.black
  elseif s.open then bg, fg = colors.lightBlue, colors.black end
  bigRow(3, w, s.destruct and ("SELF-DESTRUCT T-" .. s.destruct) or status, fg, bg)

  local y = 7
  local iris = tostring(s.iris or "?"):upper()
  ui.text(2, y, "IRIS", theme.dim, theme.bg)
  ui.text(9, y, iris, iris:find("CLOSED") and colors.orange or theme.text, theme.bg)
  y = y + 1
  if s.energy and s.maxEnergy and s.maxEnergy > 0 then
    ui.text(2, y, "POWER", theme.dim, theme.bg)
    local t = fe(s.energy) .. " FE"
    ui.text(w - #t, y, t, theme.text, theme.bg)
    if y + 1 <= h then bar(2, y + 1, w - 2, s.energy / s.maxEnergy, theme.accent) end
    y = y + 2
  end
  if s.dialing and s.total and y <= h then
    ui.text(2, y, "DIALING " .. tostring(s.dialing), colors.yellow, theme.bg)
    if y + 1 <= h then
      for i = 1, s.total do
        ui.text(2 + (i - 1) * 2, y + 1, "\7", (i <= (s.locked or 0)) and colors.yellow or theme.panel, theme.bg)
      end
      ui.text(3 + s.total * 2, y + 1, (s.locked or 0) .. "/" .. s.total, colors.yellow, theme.bg)
    end
    y = y + 2
  end
  if y <= h and (s.message or s.detail) then
    ui.text(2, y, ui.trunc(tostring(s.detail or s.message), w - 2), theme.moon, theme.bg)
  end
end

local function drawSecurity(w, h)
  title(w, "BASE SECURITY", clock())
  local sec = hollow.security
  if not sec then bigRow(3, w, "STARTING", theme.text, theme.panel); return end
  if sec.locked then
    bigRow(3, w, "LOCKDOWN", colors.white, tick and theme.err or theme.bg)
    ui.center(6, ui.trunc(sec.reason or "", w - 2), theme.err, theme.bg)
  else
    bigRow(3, w, "SECURE", colors.black, theme.ok)
  end
  local y = 8
  local sensors = cfg.security and cfg.security.sensors or {}
  for i, s in ipairs(sensors) do
    if y > h - 1 then break end
    local on = sec.active[i]
    ui.text(2, y, "\7", on and theme.err or theme.ok, theme.bg)
    ui.text(4, y, ui.trunc(s.name, w - 12), theme.text, theme.bg)
    local t = on and "TRIPPED" or "clear"
    ui.text(w - #t, y, t, on and theme.err or theme.dim, theme.bg)
    y = y + 1
  end
  if #sensors == 0 then ui.text(2, y, "No sensors set up", theme.dim, theme.bg) end
  local last = sec.log[#sec.log]
  if last then
    ui.text(2, h, ui.trunc(last.time .. "  " .. last.text, w - 2), theme.dim, theme.bg)
  end
end

local function drawStorage(w, h, scr)
  local rs = hollow.storage
  title(w, "STORAGE", clock())
  if not rs or rs.err then
    bigRow(3, w, "NO STORAGE", theme.text, theme.panel)
    local lines = ui.wrap((rs and rs.err) or "Starting...", w - 2)
    for i, l in ipairs(lines) do if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end end
    return
  end
  local y = 3
  local compact = h < 16 -- small monitor: one line per stat, more room for items
  if rs.maxEnergy and rs.maxEnergy > 0 then
    ui.text(2, y, "ENERGY", theme.dim, theme.bg)
    local t = fe(rs.energy) .. " / " .. fe(rs.maxEnergy) .. " FE"
    ui.text(w - #t, y, t, theme.text, theme.bg)
    if compact then y = y + 1
    else
      bar(2, y + 1, w - 2, rs.energy / rs.maxEnergy, theme.ok)
      y = y + 3
    end
  end
  if rs.total and rs.total > 0 then
    ui.text(2, y, "ITEMS", theme.dim, theme.bg)
    local t = fe(rs.used) .. " / " .. fe(rs.total)
    local frac = rs.used / rs.total
    ui.text(w - #t, y, t, frac > 0.9 and theme.err or theme.text, theme.bg)
    if compact then y = y + 2
    else
      bar(2, y + 1, w - 2, frac, frac > 0.9 and theme.err or theme.accent)
      y = y + 3
    end
  elseif compact then
    y = y + 1
  end
  -- watched items first, then everything else by amount, a page at a time
  local watch = cfg.storage and cfg.storage.watch or {}
  local rows, seen = {}, {}
  for _, wi in ipairs(watch) do
    rows[#rows + 1] = { label = wi.label or wi.name, amount = rs.amount(wi.name), low = rs.low[wi.name], watched = true }
    seen[wi.name] = true
  end
  for _, it in ipairs(rs.items) do
    if not seen[it.name] then rows[#rows + 1] = { label = it.label, amount = it.amount } end
  end

  local perPage = math.max(1, h - y)      -- the bottom row holds the arrows
  local pages = math.max(1, math.ceil(#rows / perPage))
  scr.page = math.max(1, math.min(scr.page or 1, pages))
  local first = (scr.page - 1) * perPage
  for i = 1, perPage do
    local r = rows[first + i]
    if not r then break end
    local t = fe(r.amount)
    if r.watched then ui.text(1, y, "\4", r.low and theme.err or colors.yellow, theme.bg) end
    ui.text(2, y, ui.trunc(r.label, w - #t - 4), r.low and theme.err or theme.text, theme.bg)
    ui.text(w - #t, y, t, r.low and theme.err or theme.moon, theme.bg)
    y = y + 1
  end
  if #rows == 0 then ui.text(2, y, "The network is empty", theme.dim, theme.bg) end

  -- page arrows: big enough to tap
  ui.fill(1, h, w, 1, theme.panel)
  local aw = math.max(3, math.min(7, math.floor(w / 5)))
  local canPrev, canNext = scr.page > 1, scr.page < pages
  ui.fill(1, h, aw, 1, canPrev and theme.accent or theme.panel)
  ui.center(h, "\17", canPrev and theme.onAccent or theme.bg, canPrev and theme.accent or theme.panel, 1, aw)
  ui.fill(w - aw + 1, h, aw, 1, canNext and theme.accent or theme.panel)
  ui.center(h, "\16", canNext and theme.onAccent or theme.bg, canNext and theme.accent or theme.panel, w - aw + 1, aw)
  ui.center(h, ui.trunc(scr.page .. " / " .. pages, w - aw * 2 - 2), theme.text, theme.panel, aw + 1, w - aw * 2)
  scr.hits = {
    { x1 = 1, x2 = aw, y = h, action = "prev" },
    { x1 = w - aw + 1, x2 = w, y = h, action = "next" },
  }
end

local function kelvin(k)
  if not k then return "?" end
  if k >= 1e9 then return string.format("%.2f GK", k / 1e9) end
  if k >= 1e6 then return string.format("%.1f MK", k / 1e6) end
  if k >= 1e3 then return string.format("%.1f kK", k / 1e3) end
  return string.format("%d K", math.floor(k))
end

local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end

local function drawFusion(w, h)
  local fr = hollow.fusion
  title(w, "FUSION REACTOR", clock())
  if not fr or fr.err then
    bigRow(3, w, fr and not fr.formed and fr.name and "NOT FORMED" or "NO REACTOR", theme.text, theme.panel)
    local lines = ui.wrap((fr and fr.err) or "Starting...", w - 2)
    for i, l in ipairs(lines) do if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end end
    return
  end
  local caseFrac = (fr.maxCase and fr.maxCase > 0) and fr.case / fr.maxCase or 0
  local status, fg, bg
  if fr.scrammed and fr.ignited then status, fg, bg = "SCRAM", colors.white, tick and theme.err or theme.bg
  elseif caseFrac >= 0.75 and fr.ignited then status, fg, bg = "OVERHEATING", colors.white, tick and theme.err or colors.orange
  elseif fr.ignited then status, fg, bg = "IGNITED", colors.black, colors.lightBlue
  elseif fr.scrammed then status, fg, bg = "SCRAMMED", colors.white, theme.err
  else status, fg, bg = "COLD", theme.text, theme.panel end
  bigRow(3, w, status, fg, bg)

  local y = 7
  ui.text(2, y, "OUTPUT", theme.dim, theme.bg)
  local out = fe(fr.production) .. " FE/t"
  ui.text(w - #out, y, out, fr.production > 0 and theme.ok or theme.text, theme.bg)
  y = y + 1
  -- temperatures
  local function tempRow(label, v, max, colour)
    local t = kelvin(v) .. (max and (" / " .. kelvin(max)) or "")
    ui.text(2, y, label, theme.dim, theme.bg)
    ui.text(w - #t, y, t, theme.text, theme.bg)
    bar(2, y + 1, w - 2, max and max > 0 and v / max or 0, colour)
    y = y + 2
  end
  tempRow("PLASMA", fr.plasma, fr.maxPlasma, theme.accent)
  tempRow("CASING", fr.case, fr.maxCase, caseFrac >= 0.75 and theme.err or (caseFrac >= 0.5 and colors.orange or theme.ok))
  if y <= h then
    local line = "D " .. pct(fr.deuterium) .. "  T " .. pct(fr.tritium) .. "  DT " .. pct(fr.fuel)
    ui.text(2, y, "FUEL", theme.dim, theme.bg)
    ui.text(w - #line, y, line, math.min(fr.deuterium, fr.tritium) < 0.1 and theme.err or theme.text, theme.bg)
    y = y + 1
  end
  if y <= h then
    local line = "INJECT " .. fr.injection
    if fr.cooled then line = line .. "  WATER " .. pct(fr.water) .. "  STEAM " .. pct(fr.steam) end
    ui.text(2, y, ui.trunc(line, w - 2), theme.moon, theme.bg)
    y = y + 1
  end
  -- production graph in whatever room is left
  local gh = h - y - 1
  if gh >= 3 and #fr.history > 1 then
    ui.text(2, y + 1, "OUTPUT, LAST MINUTE", theme.dim, theme.bg)
    local maxV = 0
    for _, v in ipairs(fr.history) do maxV = math.max(maxV, v) end
    local cols = w - 2
    for i = 1, cols do
      local v = fr.history[#fr.history - cols + i]
      if v and maxV > 0 then
        local hgt = math.floor(v / maxV * gh + 0.5)
        if hgt > 0 then ui.fill(1 + i, h - hgt + 1, 1, hgt, theme.panel) end
        if hgt > 0 then ui.text(1 + i, h - hgt + 1, " ", nil, theme.accent) end
      end
    end
  end
end

local maprender = dofile(hollow.root .. "/lib/maprender.lua")

local function drawMap(w, h)
  title(w, "MAP", clock())
  local m = hollow.map
  if not m then bigRow(3, w, "STARTING", theme.text, theme.panel); return end
  local markers = m.markers()
  local dim = cfg.map and cfg.map.dim
  local cx, cz, scale = maprender.fit(markers, w, h - 1, dim)
  maprender.draw(ui, theme, 1, 2, w, h - 1, { cx = cx, cz = cz, scale = math.max(scale, 2), dim = dim, labels = true }, markers)
  if #markers == 0 then ui.center(math.floor(h / 2), "Nothing to show yet", theme.dim, theme.bg) end
end

local function drawColony(w, h)
  local col = hollow.colony
  title(w, col and col.name and ui.trunc(col.name:upper(), w - 12) or "COLONY", clock())
  if not col or col.err then
    bigRow(3, w, "NO COLONY", theme.text, theme.panel)
    local lines = ui.wrap((col and col.err) or "Starting...", w - 2)
    for i, l in ipairs(lines) do if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end end
    return
  end
  if col.underRaid or col.underAttack then
    bigRow(3, w, col.underRaid and "RAID!" or "UNDER ATTACK", colors.white, tick and theme.err or theme.bg)
  else
    local hap = tonumber(col.happiness) or 0
    bigRow(3, w, col.amount .. " / " .. col.max .. " CITIZENS", colors.black, hap >= 7 and theme.ok or (hap >= 4 and colors.yellow or theme.err))
  end
  local y = 7
  local hap = tonumber(col.happiness) or 0
  ui.text(2, y, "HAPPINESS", theme.dim, theme.bg)
  local hv = string.format("%.1f", hap)
  ui.text(w - #hv, y, hv, theme.text, theme.bg)
  bar(2, y + 1, w - 2, hap / 10, hap >= 7 and theme.ok or (hap >= 4 and colors.yellow or theme.err))
  y = y + 2
  local line = "IDLE " .. col.idle .. "  HUNGRY " .. col.hungry .. "  SITES " .. col.sites
  ui.text(2, y, ui.trunc(line, w - 2), (col.idle + col.hungry > 0) and colors.yellow or theme.moon, theme.bg)
  y = y + 2
  if y <= h then
    ui.text(2, y, "REQUESTS (" .. #col.requests .. ")", theme.dim, theme.bg)
    y = y + 1
  end
  for _, r in ipairs(col.requests) do
    if y > h then break end
    local count = tostring(r.count or 1) .. "x "
    ui.text(2, y, count, colors.yellow, theme.bg)
    ui.text(2 + #count, y, ui.trunc(col.label(r), w - #count - 2), theme.text, theme.bg)
    y = y + 1
  end
end

local function drawPower(w, h)
  local pw = hollow.power
  title(w, "POWER", clock())
  if not pw or #pw.devices == 0 then
    bigRow(3, w, "NO STORAGE", theme.text, theme.panel)
    local lines = ui.wrap("Connect batteries, energy cells or an induction matrix port.", w - 2)
    for i, l in ipairs(lines) do if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end end
    return
  end
  local frac = pw.capacity > 0 and pw.stored / pw.capacity or 0
  local col = frac < 0.15 and theme.err or (frac < 0.4 and colors.yellow or theme.ok)
  local fg = col == theme.err and colors.white or colors.black
  if frac < 0.15 and pw.rate < 0 and not tick then col, fg = theme.bg, theme.err end
  bigRow(3, w, pct(frac) .. " STORED", fg, col)
  local y = 7
  ui.text(2, y, "STORED", theme.dim, theme.bg)
  local s = fe(pw.stored) .. " / " .. fe(pw.capacity) .. " FE"
  ui.text(w - #s, y, s, theme.text, theme.bg)
  y = y + 1
  ui.text(2, y, "RATE", theme.dim, theme.bg)
  local r = (pw.rate < 0 and "-" or "+") .. fe(math.abs(pw.rate)) .. " FE/t"
  ui.text(w - #r, y, r, pw.rate > 0.5 and theme.ok or (pw.rate < -0.5 and theme.err or theme.text), theme.bg)
  y = y + 1
  local t, kind = pw.eta()
  if t and y <= h then
    t = math.floor(t)
    local d = t >= 3600 and string.format("%dh %02dm", math.floor(t / 3600), math.floor(t % 3600 / 60))
      or string.format("%dm %02ds", math.floor(t / 60), t % 60)
    ui.text(2, y, kind == "full" and "FULL IN" or "EMPTY IN", theme.dim, theme.bg)
    ui.text(w - #d, y, d, kind == "full" and theme.ok or theme.err, theme.bg)
  end
  y = y + 2
  for _, d in ipairs(pw.devices) do
    if y + 1 > h then break end
    local f = d.capacity > 0 and d.stored / d.capacity or 0
    local p = pct(f)
    ui.text(2, y, ui.trunc(d.label, w - #p - 3), theme.text, theme.bg)
    ui.text(w - #p, y, p, theme.moon, theme.bg)
    bar(2, y + 1, w - 2, f, f < 0.15 and theme.err or (f < 0.4 and colors.yellow or theme.ok))
    y = y + 2
  end
end

local function drawBase(w, h)
  local name = os.getComputerLabel() or "Darkmoon Hollow"
  title(w, ui.trunc(name, w - 3))
  local mid = math.max(3, math.floor(h / 2))
  ui.center(mid, clock(), theme.text, theme.bg)
  if mid + 1 <= h then ui.center(mid + 1, "Day " .. os.day(), theme.dim, theme.bg) end
  if h >= 7 then ui.center(h, "Darkmoon Hollow", theme.accent, theme.bg) end
end

local DRAW = { gate = drawGate, security = drawSecurity, storage = drawStorage, fusion = drawFusion, map = drawMap, colony = drawColony, power = drawPower, base = drawBase }

-- Screens --------------------------------------------------------------------------

-- Largest text scale where the board fits. sizeAt(scale) -> w, h
local function bestScale(board, sizeAt)
  local b = byId[board] or {}
  for sc = 5, 0.5, -0.5 do
    local w, h = sizeAt(sc)
    if w and w >= (b.minW or 10) and h >= (b.minH or 4) then return sc end
  end
  return 0.5
end

local function render(board, name, w, h, scr)
  ui.fill(1, 1, w, h, theme.bg)
  if board == "identify" then
    local mid = math.max(1, math.floor(h / 2))
    ui.center(mid, ui.trunc(name, w), theme.text, theme.bg)
    ui.center(mid + 1, "(" .. w .. "x" .. h .. ")", theme.dim, theme.bg)
  else
    scr.hits = nil
    local ok, err = pcall(DRAW[board], w, h, scr)
    if not ok then ui.text(1, 1, ui.trunc(tostring(err), w), theme.err, theme.bg) end
  end
end

local function boardFor(name)
  if os.clock() < identifyUntil then return "identify" end
  return mb.get(name)
end

-- Local monitors (next to the computer or on wired modems)
local function syncLocal()
  local present = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "monitor" then
      present[n] = true
      local board = boardFor(n)
      if board == "desktop" then
        screens[n] = nil
      else
        local scr = screens[n]
        if not scr or scr.board ~= board then
          local mon = peripheral.wrap(n)
          if mon.isColour() then
            theme.apply(mon)
            local sc = 1
            if board ~= "none" and board ~= "identify" then
              sc = bestScale(board, function(x) mon.setTextScale(x); return mon.getSize() end)
            end
            mon.setTextScale(sc)
            local w, h = mon.getSize()
            scr = { mon = mon, board = board, buf = window.create(mon, 1, 1, w, h, false), w = w, h = h }
            screens[n] = scr
            if board == "none" then
              mon.setBackgroundColor(theme.bg)
              mon.clear()
            end
          else
            screens[n] = nil
          end
        end
      end
    end
  end
  for n in pairs(screens) do if not present[n] then screens[n] = nil end end
end

local function drawLocal()
  for n, scr in pairs(screens) do
    if scr.board ~= "none" then
      local prev = term.redirect(scr.buf)
      scr.buf.setVisible(false)
      render(scr.board, n, scr.w, scr.h, scr)
      scr.buf.setVisible(true)
      term.redirect(prev)
    end
  end
end

-- Remote displays -------------------------------------------------------------------

-- An invisible terminal the boards draw into; we read the lines back and send them.
local function offscreen(w, h)
  local stub = {}
  for k in pairs(term.native()) do stub[k] = function() end end
  stub.getSize = function() return w, h end
  stub.isColour = function() return true end
  stub.isColor = stub.isColour
  stub.getCursorPos = function() return 1, 1 end
  stub.getPaletteColour = function(c) return term.nativePaletteColour(c) end
  stub.getPaletteColor = stub.getPaletteColour
  stub.getTextColour = function() return colors.white end
  stub.getBackgroundColour = function() return colors.black end
  stub.getTextColor, stub.getBackgroundColor = stub.getTextColour, stub.getBackgroundColour
  return window.create(stub, 1, 1, w, h, false)
end

local function send(id, msg)
  pcall(rednet.send, id, msg, PROTOCOL)
end

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
end

local function onHello(id, msg)
  if not cfg.displayCode or msg.code ~= cfg.displayCode then
    send(id, { type = "denied", reason = cfg.displayCode and "wrong code" or "no display code set on HollowOS" })
    return
  end
  local first = false
  for _, m in ipairs(msg.screens or {}) do
    local key = remoteKey(id, m.name)
    local r = remotes[key]
    if not r then r = { id = id, mon = m.name }; remotes[key] = r; first = true end
    r.label = msg.label
    r.colour = m.colour
    r.sizes = m.sizes or {}
    r.seen = os.clock()
    r.board = nil -- redraw everything
  end
  send(id, { type = "welcome", palette = theme.palette })
  if first then os.queueEvent("hollow_monitors") end
end

local function drawRemote()
  for key, r in pairs(remotes) do
    if os.clock() - r.seen > REMOTE_TIMEOUT * 4 then
      remotes[key] = nil
      os.queueEvent("hollow_monitors")
    elseif r.colour and os.clock() - r.seen <= REMOTE_TIMEOUT then
      local board = boardFor(key)
      if board == "desktop" then board = "none" end
      if r.board ~= board then
        r.board = board
        local sc = 1
        if board ~= "none" and board ~= "identify" then
          sc = bestScale(board, function(x)
            local z = r.sizes[tostring(x)]
            if z then return z[1], z[2] end
          end)
        end
        local z = r.sizes[tostring(sc)] or { 20, 8 }
        r.scale, r.w, r.h = sc, z[1], z[2]
        r.buf = offscreen(r.w, r.h)
        r.sent = {}
        r.full = true
      end
      local rows = {}
      local any = false
      if board ~= "none" then
        local prev = term.redirect(r.buf)
        render(board, r.label and (r.label .. " / " .. r.mon) or key, r.w, r.h, r)
        term.redirect(prev)
        for y = 1, r.h do
          local t, f, b = r.buf.getLine(y)
          local line = t .. f .. b
          if r.full or r.sent[y] ~= line then
            rows[y] = { t, f, b }
            r.sent[y] = line
            any = true
          end
        end
      end
      if any or r.full then
        send(r.id, { type = "frame", mon = r.mon, scale = r.scale, w = r.w, h = r.h, clear = r.full, rows = rows })
        r.full = false
      end
    end
  end
end

-- A tap on a board: returns true if it hit something.
local function touch(scr, x, y)
  for _, hit in ipairs(scr.hits or {}) do
    if y == hit.y and x >= hit.x1 and x <= hit.x2 then
      if hit.action == "prev" then scr.page = (scr.page or 1) - 1
      elseif hit.action == "next" then scr.page = (scr.page or 1) + 1 end
      return true
    end
  end
end

-- Main --------------------------------------------------------------------------------

openModems()
syncLocal()
drawLocal()
local timer = os.startTimer(0.5)
local fullTimer = os.startTimer(10)
while true do
  local e, a, b, c = os.pullEvent()
  if e == "timer" and a == timer then
    tick = not tick
    syncLocal()
    drawLocal()
    drawRemote()
    timer = os.startTimer(0.5)
  elseif e == "timer" and a == fullTimer then
    -- resend whole screens now and then, in case a frame got lost
    for _, r in pairs(remotes) do r.full = true end
    fullTimer = os.startTimer(10)
  elseif e == "rednet_message" and c == PROTOCOL and type(b) == "table" then
    if b.type == "hello" then onHello(a, b)
    elseif b.type == "touch" and cfg.displayCode and b.code == cfg.displayCode then
      local r = remotes[remoteKey(a, tostring(b.mon))]
      if r and touch(r, tonumber(b.x) or 0, tonumber(b.y) or 0) then drawRemote() end
    end
  elseif e == "monitor_touch" then
    local scr = screens[a]
    if scr and touch(scr, b, c) then drawLocal() end
  elseif e == "peripheral" or e == "peripheral_detach" or e == "monitor_resize" or e == "hollow_monitors" then
    openModems()
    for k in pairs(screens) do screens[k] = nil end
    for _, r in pairs(remotes) do r.board = nil end
    syncLocal()
    drawLocal()
    drawRemote()
  end
end
