-- HollowOS service: status boards on monitors.
-- Each monitor gets a board picked in the Monitors app: gate, security, storage or base.
-- The text size is chosen to fit the board on whatever size monitor it's on.
-- Monitors can be next to the computer, on wired modems, or on another computer running
-- HollowOS Display over wireless/ender modems (boards are drawn here and sent as finished
-- screen lines, protocol "hollow_display", paired with a display code).

local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local screenbuf = dofile("/hollow/lib/screenbuf.lua")
cfg.monitors = cfg.monitors or {}

local BOARDS = {
  { id = "none",     label = "Nothing" },
  { id = "gate",     label = "Stargate status",  minW = 24, minH = 10 },
  { id = "security", label = "Security status",  minW = 24, minH = 10 },
  { id = "storage",  label = "Storage (RS)",     minW = 24, minH = 12 },
  { id = "fusion",   label = "Fusion reactor",   minW = 26, minH = 13 },
  { id = "fission",  label = "Fission reactor",  minW = 26, minH = 13 },
  { id = "reactors", label = "Reactors & turbines", minW = 26, minH = 8 },
  { id = "trains",   label = "Train departures", minW = 26, minH = 8 },
  { id = "gatemap",  label = "Gate network map", minW = 30, minH = 10 },
  { id = "kinetics", label = "Create kinetics",  minW = 26, minH = 8 },
  { id = "map",      label = "Map",              minW = 30, minH = 12 },
  { id = "colony",   label = "MineColonies",     minW = 26, minH = 12 },
  { id = "power",    label = "Power",            minW = 24, minH = 10 },
  { id = "radar",    label = "Radar",            minW = 30, minH = 14 },
  { id = "cameras",  label = "Cameras",          minW = 20, minH = 8 },
  { id = "quests",   label = "Quests",           minW = 26, minH = 10 },
  { id = "world",    label = "World",            minW = 24, minH = 10 },
  { id = "overview", label = "Base overview",    minW = 44, minH = 15 },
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

-- An announcement banner across every board, for a few seconds (hollow.announce uses it)
function mb.banner(text, seconds, colour)
  mb.bannerNow = { text = tostring(text), untilT = os.clock() + (seconds or 12), colour = colour }
  os.queueEvent("hollow_monitors_redraw")
end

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

local qbook = nil -- the quest book (lib/questbook.lua), loaded the first time a board needs it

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

-- Buttons along one row: { {id, label, bg, fg}, ... }; adds them to scr.hits
local function boardButtons(scr, y, w, items)
  local x = 2
  for _, b in ipairs(items) do
    local t = " " .. b.label .. " "
    if x + #t - 1 > w then break end
    ui.text(x, y, t, b.fg or colors.black, b.bg or theme.accent)
    scr.hits[#scr.hits + 1] = { x1 = x, x2 = x + #t - 1, y = y, action = b.id }
    x = x + #t + 1
  end
end

local HIST_COL = { alert = theme.err, ok = theme.ok, dial = colors.yellow, warn = colors.orange, info = theme.dim }

local function drawGate(w, h, scr)
  title(w, "STARGATE COMMAND", clock())
  local link = hollow.sgc
  local s = link and link.state
  scr.hits = {}
  if not s then
    bigRow(3, w, "NO LINK", theme.text, theme.panel)
    local lines = ui.wrap((link and link.err) or "Starting...", w - 2)
    for i, l in ipairs(lines) do if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end end
    return
  end
  local now = os.clock()
  local locked = hollow.security and hollow.security.locked

  -- big status: what the gate is doing
  local status = tostring(s.status or "?"):upper()
  local bg, fg = theme.panel, theme.text
  if s.destruct then bg, fg, status = tick and theme.err or colors.orange, colors.white, "SELF-DESTRUCT T-" .. s.destruct
  elseif s.incoming then bg, fg, status = tick and theme.err or theme.bg, colors.white, "INCOMING WORMHOLE"
  elseif s.dialing then bg, fg, status = colors.yellow, colors.black, "DIALING"
  elseif s.open then bg, fg, status = colors.lightBlue, colors.black, "WORMHOLE OPEN" end
  local big = h >= 16
  if big then bigRow(3, w, status, fg, bg) else ui.fill(1, 2, w, 1, bg); ui.center(2, ui.trunc(status, w - 2), fg, bg) end
  local y = big and 7 or 3

  -- chevrons while dialling (and once it's open: all lit)
  local total = (s.total and s.total > 0) and s.total or ((s.open or s.incoming) and 7) or nil
  if (s.dialing or s.open or s.incoming) and total and y <= h then
    local lit = s.dialing and (s.locked or 0) or total
    local cw = 3
    local span = total * (cw + 1) - 1
    local x0 = math.max(2, math.floor((w - span) / 2) + 1)
    if span > w - 2 then cw = 1; span = total * 2 - 1; x0 = math.max(2, math.floor((w - span) / 2) + 1) end
    for i = 1, total do
      local on = i <= lit
      local blinkNext = s.dialing and i == lit + 1 and tick
      ui.text(x0 + (i - 1) * (cw + 1), y, string.rep(" ", cw), nil,
        on and colors.orange or (blinkNext and colors.yellow or theme.panel))
    end
    y = y + 1
    if s.dialing and y <= h then
      local t = "CHEVRON " .. (s.locked or 0) .. " OF " .. (s.total or "?") .. " LOCKED"
      ui.center(y, ui.trunc(t, w - 2), colors.yellow, theme.bg)
      y = y + 1
    end
    if s.dialing and s.dialing ~= "..." and y <= h then
      ui.center(y, ui.trunc(tostring(s.dialing), w - 2), theme.moon, theme.bg)
      y = y + 1
    end
    y = y + 1
  end

  -- iris and power
  if y <= h then
    local iris = tostring(s.iris or "?"):upper()
    ui.text(2, y, "IRIS", theme.dim, theme.bg)
    ui.text(9, y, iris, iris:find("CLOS") and colors.orange or theme.text, theme.bg)
    if s.energy and s.maxEnergy and s.maxEnergy > 0 then
      local t = fe(s.energy) .. " FE"
      ui.text(w - #t, y, t, theme.text, theme.bg)
      if y + 1 <= h then bar(2, y + 1, w - 2, s.energy / s.maxEnergy, theme.accent) end
      y = y + 1
    end
    y = y + 2
  end
  if y <= h and (s.detail or s.message) then
    ui.text(2, y, ui.trunc(tostring(s.detail or s.message), w - 2), theme.moon, theme.bg)
    y = y + 2
  end

  -- the bottom: controls; above them, the address book (tap twice to dial) and recent activity
  local bottom = h
  -- in a lockdown only the safe buttons stay: stop, close the gate, close the iris
  ui.fill(1, h, w, 1, locked and theme.err or theme.panel)
  local items = {}
  if s.dialing then items[#items + 1] = { id = "gate_abort", label = "ABORT", bg = colors.yellow } end
  if s.open or s.incoming then items[#items + 1] = { id = "gate_close", label = "CLOSE GATE", bg = theme.err, fg = colors.white } end
  local closed = tostring(s.iris or ""):find("CLOS")
  if not closed then items[#items + 1] = { id = "gate_iris", label = "CLOSE IRIS", bg = colors.orange }
  elseif not locked then items[#items + 1] = { id = "gate_iris", label = "OPEN IRIS", bg = theme.ok } end
  boardButtons(scr, h, w, items)
  if locked then
    local t = "LOCKDOWN"
    local used = 2
    for _, it in ipairs(items) do used = used + #it.label + 3 end
    if used + #t + 1 <= w then ui.text(w - #t, h, t, colors.white, theme.err) end
  end
  bottom = h - 2
  if y > bottom then return end

  local names = link.names and link.names() or (s.names or {})
  local hist = link.history or {}
  local wide = w >= 50
  local listW = wide and math.floor(w / 2) - 1 or w - 1
  local histX = wide and listW + 3 or 2
  local rowsAvail = bottom - y
  -- narrow boards: addresses only when idle, recent activity otherwise
  local showList = #names > 0 and (wide or not (s.dialing or s.open or s.incoming))
  local showHist = #hist > 0 and (wide or not showList)

  if showList then
    ui.text(2, y, "ADDRESSES", theme.dim, theme.bg)
    local armedNow = scr.armed and now < scr.armed.untilT
    local hint = locked and "" or (armedNow and "TAP AGAIN TO DIAL" or "TAP TWICE TO DIAL")
    local per = math.max(1, rowsAvail - 1)
    local pages = math.max(1, math.ceil(#names / per))
    local pagerW = pages > 1 and (#tostring(pages) * 2 + 6) or 0
    if 12 + #hint + pagerW <= listW then ui.text(12, y, hint, armedNow and colors.yellow or theme.dim, theme.bg) end
    scr.page = math.max(1, math.min(scr.page or 1, pages))
    local first = (scr.page - 1) * per
    for i = 1, per do
      local n = names[first + i]
      if not n then break end
      local yy = y + i
      local armed = scr.armed and scr.armed.name == n and now < scr.armed.untilT
      local rowBg = armed and colors.yellow or theme.bg
      ui.fill(2, yy, listW, 1, rowBg)
      ui.text(3, yy, ui.trunc(n, listW - 2), armed and colors.black or theme.text, rowBg)
      if link.isFav and link.isFav(n) then ui.text(2, yy, "*", armed and colors.black or colors.yellow, rowBg) end
      if not locked and not s.dialing and not s.open and not s.incoming then
        scr.hits[#scr.hits + 1] = { x1 = 2, x2 = listW + 1, y = yy, action = "gate_pick", value = n }
      end
    end
    if pages > 1 then
      local p = "\17 " .. scr.page .. "/" .. pages .. " \16"
      ui.text(listW - #p + 1, y, p, theme.moon, theme.bg)
      scr.hits[#scr.hits + 1] = { x1 = listW - #p + 1, x2 = listW - #p + 2, y = y, action = "prev" }
      scr.hits[#scr.hits + 1] = { x1 = listW - 1, x2 = listW + 1, y = y, action = "next" }
    end
  end
  if showHist then
    local hx, hw = showList and histX or 2, showList and (w - histX) or (w - 2)
    ui.text(hx, y, "RECENT ACTIVITY", theme.dim, theme.bg)
    for i = 1, rowsAvail - 1 do
      local e = hist[i]
      if not e then break end
      local t = e.time .. " "
      ui.text(hx, y + i, t, theme.dim, theme.bg)
      ui.text(hx + #t, y + i, ui.trunc(e.text, hw - #t), HIST_COL[e.kind] or theme.text, theme.bg)
    end
  end
  -- what a tap did
  if scr.flash and now < scr.flash.untilT then
    local t = " " .. ui.trunc(scr.flash.text, w - 4) .. " "
    ui.text(math.floor((w - #t) / 2) + 1, h - 1, t, colors.black, scr.flash.ok and theme.ok or colors.yellow)
  end
end

local LOG_COL = { alert = theme.err, ok = theme.ok, info = theme.dim }

-- The keypad for lifting a lockdown with the monitor PIN.
local function drawPinPad(w, h, scr)
  local pad = scr.pinPad
  ui.fill(1, 2, w, h - 1, theme.bg)
  local now = os.clock()
  if pad.noPin then
    -- no PIN yet: say so plainly, full screen
    if h >= 14 then bigRow(3, w, "NO PIN SET", colors.black, colors.yellow)
    else ui.fill(1, 2, w, 1, colors.yellow); ui.center(2, "NO PIN SET", colors.black, colors.yellow) end
    local y = h >= 14 and 7 or 4
    local lines = ui.wrap("To lift a lockdown here, first set a monitor PIN on the computer this monitor is connected to: open Security, then Options, then Monitor PIN (lift lockdown). Or lift it in the Security app on that computer.", w - 2)
    for i, l in ipairs(lines) do if y + i - 1 <= h - 2 then ui.text(2, y + i - 1, l, theme.text, theme.bg) end end
    ui.fill(1, h, w, 1, theme.panel)
    ui.text(2, h, " OK ", colors.black, theme.ok)
    for yy = 2, h do scr.hits[#scr.hits + 1] = { x1 = 1, x2 = w, y = yy, action = "pin_cancel" } end
    return
  end
  local locked = pad.blockedUntil and now < pad.blockedUntil
  local msg = locked and ("Too many tries: wait " .. math.ceil(pad.blockedUntil - now) .. "s")
    or (pad.msg and now < (pad.msgUntil or 0) and pad.msg) or "ENTER PIN TO LIFT LOCKDOWN"
  ui.center(3, ui.trunc(msg, w - 2), (locked or pad.msg) and theme.err or theme.text, theme.bg)
  local shown = string.rep("\7 ", #pad.entry)
  ui.fill(math.max(1, math.floor(w / 2) - 8), 5, 17, 1, theme.panel)
  ui.center(5, shown ~= "" and shown or "_", theme.moon, theme.panel)
  local keys_ = { { "1", "2", "3" }, { "4", "5", "6" }, { "7", "8", "9" }, { "<", "0", "OK" } }
  local kw = math.max(3, math.min(7, math.floor((w - 4) / 3)))
  local kh = (h - 9) >= 12 and 2 or 1
  local x0 = math.floor((w - (kw * 3 + 2)) / 2) + 1
  for r_, row in ipairs(keys_) do
    local y = 7 + (r_ - 1) * (kh + 1)
    if y + kh - 1 > h - 1 then break end
    for c, k in ipairs(row) do
      local x = x0 + (c - 1) * (kw + 1)
      local bg = k == "OK" and theme.ok or (k == "<" and colors.orange or theme.panel)
      ui.fill(x, y, kw, kh, bg)
      local label = k == "<" and "\27" or k
      ui.text(x + math.floor((kw - #label) / 2), y + math.floor((kh - 1) / 2), label, k == "OK" and colors.black or theme.text, bg)
      for yy = y, y + kh - 1 do scr.hits[#scr.hits + 1] = { x1 = x, x2 = x + kw - 1, y = yy, action = "pin_key", value = k } end
    end
  end
  ui.fill(1, h, w, 1, theme.panel)
  ui.text(2, h, " CANCEL ", colors.white, theme.err)
  scr.hits[#scr.hits + 1] = { x1 = 2, x2 = 9, y = h, action = "pin_cancel" }
end

local function drawSecurity(w, h, scr)
  title(w, "BASE SECURITY", clock())
  local sec = hollow.security
  scr.hits = {}
  if not sec then bigRow(3, w, "STARTING", theme.text, theme.panel); return end
  -- the keypad, while someone is typing a PIN (it closes itself after 30 seconds untouched)
  if scr.pinPad then
    if not sec.locked or os.clock() - scr.pinPad.touched > 30 then scr.pinPad = nil
    else drawPinPad(w, h, scr); return end
  end
  local big = h >= 14
  local y
  if sec.locked then
    if big then bigRow(3, w, "LOCKDOWN", colors.white, tick and theme.err or theme.bg)
    else ui.fill(1, 2, w, 1, tick and theme.err or theme.bg); ui.center(2, "LOCKDOWN", colors.white, tick and theme.err or theme.bg) end
    y = big and 6 or 3
    ui.center(y, ui.trunc(sec.reason or "", w - 2), theme.err, theme.bg)
    y = y + 2
  else
    if big then bigRow(3, w, "SECURE", colors.black, theme.ok) else ui.fill(1, 2, w, 1, theme.ok); ui.center(2, "SECURE", colors.black, theme.ok) end
    y = big and 7 or 4
  end
  -- sensors
  local sensors = cfg.security and cfg.security.sensors or {}
  local bottom = h - 2
  for i, sn in ipairs(sensors) do
    if y > bottom then break end
    local on = sec.active[i]
    ui.text(2, y, "\7", on and theme.err or theme.ok, theme.bg)
    ui.text(4, y, ui.trunc(sn.name, w - 12), theme.text, theme.bg)
    local t = on and "TRIPPED" or "clear"
    ui.text(w - #t, y, t, on and theme.err or theme.dim, theme.bg)
    y = y + 1
  end
  if #sensors == 0 then ui.text(2, y, "No sensors set up", theme.dim, theme.bg); y = y + 1 end
  -- intruders
  local a = hollow.automation
  if a and #a.intruders > 0 and y <= bottom then
    ui.text(2, y, ui.trunc("INTRUDER: " .. table.concat(a.intruders, ", "), w - 2), tick and theme.err or colors.white, theme.bg)
    y = y + 1
  end
  -- recent events, newest first
  y = y + 1
  if y < bottom then
    ui.text(2, y, "RECENT EVENTS", theme.dim, theme.bg)
    y = y + 1
    for i = #sec.log, 1, -1 do
      if y > bottom then break end
      local e = sec.log[i]
      local t = e.time .. " "
      ui.text(2, y, t, theme.dim, theme.bg)
      ui.text(2 + #t, y, ui.trunc(e.text, w - 2 - #t), LOG_COL[e.kind] or theme.text, theme.bg)
      y = y + 1
    end
  end
  -- a lockdown button (lifting it still needs the password, on the computer)
  ui.fill(1, h, w, 1, theme.panel)
  if not sec.locked then
    local armed = scr.armed and scr.armed.name == "lock" and os.clock() < scr.armed.untilT
    local t = armed and " TAP AGAIN TO LOCK DOWN " or " LOCK DOWN "
    ui.text(2, h, t, colors.white, armed and (tick and theme.err or colors.orange) or theme.err)
    scr.hits[#scr.hits + 1] = { x1 = 2, x2 = 1 + #t, y = h, action = "sec_lock" }
  else
    -- always there during a lockdown; without a PIN it says how to set one
    local t = " LIFT LOCKDOWN "
    ui.text(2, h, t, colors.black, theme.ok)
    scr.hits[#scr.hits + 1] = { x1 = 2, x2 = 1 + #t, y = h, action = "pin_open" }
  end
  if scr.flash and os.clock() < scr.flash.untilT then
    local t = " " .. ui.trunc(scr.flash.text, w - 4) .. " "
    ui.text(math.floor((w - #t) / 2) + 1, h - 1, t, colors.black, scr.flash.ok and theme.ok or colors.yellow)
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

local function drawFission(w, h)
  local fi = hollow.fission
  title(w, "FISSION REACTOR", clock())
  if not fi or (fi.err and fi.level ~= "lost") then
    bigRow(3, w, fi and not fi.formed and fi.name and "NOT FORMED" or "NO REACTOR", theme.text, theme.panel)
    local lines = ui.wrap((fi and fi.err) or "Starting...", w - 2)
    for i, l in ipairs(lines) do if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end end
    return
  end
  if fi.level == "lost" then
    bigRow(3, w, "REACTOR LOST", colors.white, tick and theme.err or theme.bg)
    for i, l in ipairs(ui.wrap("It stopped answering during a meltdown. Stay clear: there may be radiation.", w - 2)) do
      if 6 + i <= h then ui.text(2, 6 + i, l, theme.err, theme.bg) end
    end
    return
  end
  local status, fg, bg
  if fi.level == "danger" then status, fg, bg = "MELTDOWN IMMINENT", colors.white, tick and theme.err or theme.bg
  elseif fi.active then status, fg, bg = "ACTIVE", colors.black, colors.lime
  elseif fi.scrammed then status, fg, bg = "SCRAMMED", colors.white, colors.orange
  else status, fg, bg = "OFF", theme.text, theme.panel end
  bigRow(3, w, status, fg, bg)
  local y = 7
  if fi.reasons[1] then
    ui.text(2, y, ui.trunc(fi.reasons[1]:upper(), w - 2), fi.level == "danger" and theme.err or colors.orange, theme.bg)
    y = y + 1
  end
  local function row(label, value, frac, colour)
    if y + 1 > h then return end
    ui.text(2, y, label, theme.dim, theme.bg)
    ui.text(w - #value, y, value, theme.text, theme.bg)
    bar(2, y + 1, w - 2, frac, colour)
    y = y + 2
  end
  row("TEMPERATURE", math.floor(fi.temp) .. " K", fi.temp / 1500, fi.temp >= 1150 and theme.err or (fi.temp >= 900 and colors.orange or theme.ok))
  row("DAMAGE", string.format("%.1f%%", fi.damage), fi.damage / 100, fi.damage > 0 and theme.err or theme.ok)
  row("COOLANT", pct(fi.coolant), fi.coolant, fi.coolant < 0.25 and theme.err or colors.cyan)
  if y <= h then
    local line = "FUEL " .. pct(fi.fuel) .. "  WASTE " .. pct(fi.waste) .. "  BURN " .. (math.floor(fi.actualBurn * 10 + 0.5) / 10) .. " mB/t"
    ui.text(2, y, ui.trunc(line, w - 2), theme.moon, theme.bg)
  end
end

-- Reactors: fusion, fission and every turbine, a few lines each
local function drawReactors(w, h)
  local rows = {}
  local function add(name, status, fg, bg, line, frac, col)
    rows[#rows + 1] = { name = name, status = status, fg = fg, bg = bg, line = line, frac = frac, col = col }
  end
  local total = 0
  local fr = hollow.fusion
  if fr and fr.name and not fr.err then
    local caseFrac = (fr.maxCase and fr.maxCase > 0) and fr.case / fr.maxCase or 0
    local st, fg, bg = "COLD", theme.text, theme.panel
    if fr.scrammed and fr.ignited then st, fg, bg = "SCRAM", colors.white, theme.err
    elseif fr.ignited then st, fg, bg = "IGNITED", colors.black, colors.lightBlue end
    add("FUSION", st, fg, bg, fe(fr.production) .. " FE/t  CASING " .. kelvin(fr.case), caseFrac, caseFrac >= 0.75 and theme.err or theme.ok)
    total = total + fr.production
  end
  local fi = hollow.fission
  if fi and fi.name and (not fi.err or fi.level == "lost") then
    local st, fg, bg = "OFF", theme.text, theme.panel
    if fi.level == "lost" then st, fg, bg = "LOST", colors.white, theme.err
    elseif fi.level == "danger" then st, fg, bg = "MELTDOWN IMMINENT", colors.white, tick and theme.err or theme.bg
    elseif fi.active then st, fg, bg = "ACTIVE", colors.black, colors.lime
    elseif fi.scrammed then st, fg, bg = "SCRAMMED", colors.white, colors.orange end
    add("FISSION", st, fg, bg, math.floor(fi.temp) .. " K  DAMAGE " .. string.format("%.1f%%", fi.damage) .. "  COOLANT " .. pct(fi.coolant),
      fi.temp / 1500, fi.temp >= 1150 and theme.err or (fi.temp >= 900 and colors.orange or theme.ok))
  end
  for _, t in ipairs((hollow.turbines and hollow.turbines.list) or {}) do
    if t.formed then
      local st, fg, bg = "IDLE", theme.text, theme.panel
      if t.steam > 0.95 and t.dumping == "IDLE" then st, fg, bg = "STEAM FULL", colors.white, colors.orange
      elseif t.spinning then st, fg, bg = "SPINNING", colors.black, colors.lightBlue end
      add(t.label:upper(), st, fg, bg, fe(t.production) .. " FE/t  STEAM " .. pct(t.steam), t.maxFlow > 0 and t.flow / t.maxFlow or 0, colors.cyan)
      total = total + t.production
    end
  end
  title(w, "REACTORS", fe(total) .. " FE/t")
  if #rows == 0 then
    bigRow(3, w, "NOTHING CONNECTED", theme.text, theme.panel)
    for i, l in ipairs(ui.wrap("Connect a fusion or fission reactor's logic adapter, or a turbine valve.", w - 2)) do
      if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end
    end
    return
  end
  local y = 3
  for _, r in ipairs(rows) do
    if y + 2 > h then break end
    ui.text(2, y, r.name, theme.text, theme.bg)
    ui.text(w - #r.status - 1, y, " " .. r.status .. " ", r.fg, r.bg)
    ui.text(2, y + 1, ui.trunc(r.line, w - 2), theme.dim, theme.bg)
    bar(2, y + 2, w - 2, r.frac, r.col)
    y = y + 4
  end
end

-- Trains: a departure board, one station a line
local function drawTrains(w, h)
  local cr = hollow.create
  title(w, "TRAINS", clock())
  local list = cr and cr.stations or {}
  if #list == 0 then
    bigRow(3, w, "NO STATIONS", theme.text, theme.panel)
    for i, l in ipairs(ui.wrap("Put a computer or wired modem against a Create Train Station.", w - 2)) do
      if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end
    end
    return
  end
  local stW = math.max(8, math.floor((w - 4) * 0.4))
  ui.text(2, 3, "STATION", theme.dim, theme.bg)
  ui.text(stW + 3, 3, "TRAIN", theme.dim, theme.bg)
  local y = 5
  for _, s in ipairs(list) do
    if y > h then break end
    local st, fg, bg
    if s.present then st, fg, bg = "HERE", colors.black, colors.lime
    elseif s.imminent then st, fg, bg = "ARRIVING", colors.black, tick and colors.yellow or colors.orange
    elseif s.enroute then st, fg, bg = "ON ITS WAY", colors.black, colors.lightBlue
    else st, fg, bg = "-", theme.dim, theme.bg end
    ui.text(2, y, ui.trunc(s.station:upper(), stW), theme.text, theme.bg)
    ui.text(stW + 3, y, ui.trunc((s.train or ""):upper(), math.max(1, w - stW - #st - 6)), theme.moon, theme.bg)
    ui.text(w - #st - 1, y, " " .. st .. " ", fg, bg)
    y = y + 2
  end
end

-- Kinetics: every stressometer as a big bar, then speeds
local function drawKinetics(w, h)
  local cr = hollow.create
  local over = cr and cr.overstressed()
  title(w, "KINETICS", over and "OVERSTRESSED" or clock())
  if not cr or (#cr.stress + #cr.speed + #cr.controllers == 0) then
    bigRow(3, w, "NOTHING CONNECTED", theme.text, theme.panel)
    return
  end
  local y = 3
  for _, g in ipairs(cr.stress) do
    if y + 1 > h then break end
    local f = g.capacity > 0 and g.stress / g.capacity or 0
    local v = math.floor(g.stress) .. " / " .. math.floor(g.capacity) .. " SU"
    ui.text(2, y, ui.trunc(g.label:upper(), w - #v - 4), g.over and theme.err or theme.text, theme.bg)
    ui.text(w - #v, y, v, theme.text, theme.bg)
    bar(2, y + 1, w - 2, f, g.over and (tick and theme.err or theme.bg) or (f > 0.8 and colors.orange or theme.ok))
    y = y + 3
  end
  for _, g in ipairs(cr.speed) do
    if y > h then break end
    local v = math.floor(g.rpm + 0.5) .. " RPM"
    ui.text(2, y, ui.trunc(g.label:upper(), w - #v - 4), theme.text, theme.bg)
    ui.text(w - #v, y, v, colors.cyan, theme.bg)
    y = y + 1
  end
  for _, g in ipairs(cr.controllers) do
    if y > h then break end
    local v = "SET " .. g.target .. " RPM"
    ui.text(2, y, ui.trunc(g.label:upper(), w - #v - 4), theme.text, theme.bg)
    ui.text(w - #v, y, v, colors.lightBlue, theme.bg)
    y = y + 1
  end
end

-- The Stargate network as a map
local gateMap = nil
local function drawGateMap(w, h)
  gateMap = gateMap or dofile(hollow.root .. "/lib/gatemap.lua")(hollow)
  title(w, "GATE NETWORK", clock())
  if not hollow.sgc or not hollow.sgc.state then
    bigRow(3, w, "NO GATE LINK", theme.text, theme.panel)
    return
  end
  gateMap.draw(1, 2, w, h - 1, tick)
end

local maprender = dofile(hollow.root .. "/lib/maprender.lua")

local function drawMap(w, h)
  title(w, "MAP", clock())
  local m = hollow.map
  if not m then bigRow(3, w, "STARTING", theme.text, theme.panel); return end
  local markers = m.markers()
  local dim = cfg.map and cfg.map.dim
  local cx, cz, scale = maprender.fit(markers, w, h - 1, dim)
  maprender.draw(ui, theme, 1, 2, w, h - 1, { cx = cx, cz = cz, scale = math.max(scale, 2), dim = dim, labels = true,
    terrain = ((cfg.map or {}).terrain ~= false) and hollow.terrain or nil }, markers)
  if #markers == 0 then ui.center(math.floor(h / 2), "Nothing to show yet", theme.dim, theme.bg) end
end

-- "com.minecolonies.job.builder" -> "Builder"
local function jobName(c)
  if not c.work then return "Unemployed" end
  local j = tostring(c.work.job or c.work.name or c.work.type or "?")
  j = (j:match("([%w_]+)$") or j):gsub("_", " ")
  return j:sub(1, 1):upper() .. j:sub(2)
end

-- Page arrows on the bottom row; sets scr.hits for them. Returns nothing.
local function pageArrows(w, h, scr, pages)
  ui.fill(1, h, w, 1, theme.panel)
  local aw = math.max(3, math.min(7, math.floor(w / 5)))
  local canPrev, canNext = scr.page > 1, scr.page < pages
  ui.fill(1, h, aw, 1, canPrev and theme.accent or theme.panel)
  ui.center(h, "\17", canPrev and theme.onAccent or theme.bg, canPrev and theme.accent or theme.panel, 1, aw)
  ui.fill(w - aw + 1, h, aw, 1, canNext and theme.accent or theme.panel)
  ui.center(h, "\16", canNext and theme.onAccent or theme.bg, canNext and theme.accent or theme.panel, w - aw + 1, aw)
  ui.center(h, ui.trunc(scr.page .. " / " .. pages, w - aw * 2 - 2), theme.text, theme.panel, aw + 1, w - aw * 2)
  scr.hits[#scr.hits + 1] = { x1 = 1, x2 = aw, y = h, action = "prev" }
  scr.hits[#scr.hits + 1] = { x1 = w - aw + 1, x2 = w, y = h, action = "next" }
end

local COLONY_VIEWS = {
  { id = "requests", label = "REQUESTS", short = "REQ" },
  { id = "work",     label = "WORK",     short = "WORK" },
  { id = "huts",     label = "HUTS",     short = "HUTS" },
  { id = "citizens", label = "CITIZENS", short = "CIT" },
}
local AUTO_IDLE, AUTO_EVERY = 60, 15 -- untouched for a minute: show each view for 15 seconds

-- One entry per row of the chosen view: { left, right, leftCol, rightCol, req }
local function colonyRows(col, view)
  local rows = {}
  if view == "requests" then
    local rs = hollow.storage
    for _, r in ipairs(col.requests) do
      local right, rc
      if col.wasSent(r) then right, rc = "sent", theme.ok
      elseif rs and not rs.err then
        local it = type(r.items) == "table" and r.items[1]
        local have = it and it.name and rs.amount(it.name) or 0
        if have > 0 then right, rc = fe(have) .. " in RS", theme.moon
        else right, rc = "none in RS", theme.dim end
      else right, rc = tostring(r.target or ""), theme.dim end
      rows[#rows + 1] = { left = tostring(r.count or 1) .. "x " .. col.label(r), right = right,
        leftCol = theme.text, rightCol = rc, req = r }
    end
  elseif view == "work" then
    for _, o in ipairs(col.workOrders) do
      local what = tostring(o.workOrderType or ""):lower()
      what = what ~= "" and (what:sub(1, 1):upper() .. what:sub(2) .. " ") or ""
      rows[#rows + 1] = {
        left = what .. tostring(o.buildingName or o.type or "?") .. " \26" .. tostring(o.targetLevel or "?"),
        right = o.isClaimed and "claimed" or "waiting",
        leftCol = theme.text, rightCol = o.isClaimed and theme.ok or colors.yellow,
      }
    end
  elseif view == "huts" then
    local list = {}
    for _, b in ipairs(col.buildings) do list[#list + 1] = b end
    table.sort(list, function(a, b)
      if (a.isWorkingOn and true or false) ~= (b.isWorkingOn and true or false) then return a.isWorkingOn and true or false end
      return tostring(a.name or a.type) < tostring(b.name or b.type)
    end)
    for _, b in ipairs(list) do
      local lvl = tostring(b.level or 0) .. "/" .. tostring(b.maxLevel or "?")
      rows[#rows + 1] = { left = tostring(b.name or b.type or "?"),
        right = (b.isWorkingOn and "building " or "lvl ") .. lvl,
        leftCol = b.built == false and theme.dim or theme.text,
        rightCol = b.isWorkingOn and colors.yellow or theme.moon }
    end
  elseif view == "citizens" then
    local list = {}
    for _, c in ipairs(col.citizens) do
      local hurt = c.health and c.maxHealth and c.health < c.maxHealth * 0.5
      local hungry = c.betterFood or (c.saturation and c.saturation < 4)
      local idle = c.isIdle and c.work
      local rank = hurt and 1 or (hungry and 2 or (idle and 3 or 4))
      local right, rc = jobName(c), theme.moon
      if hurt then right, rc = "hurt", theme.err
      elseif hungry then right, rc = "hungry", colors.orange
      elseif idle then right, rc = "idle", colors.yellow
      elseif c.isAsleep then right, rc = "asleep", theme.dim end
      list[#list + 1] = { rank = rank, left = tostring(c.name or "?"), right = right, leftCol = theme.text, rightCol = rc }
    end
    table.sort(list, function(a, b) if a.rank ~= b.rank then return a.rank < b.rank end return a.left < b.left end)
    rows = list
  end
  return rows
end

local function drawColony(w, h, scr)
  local col = hollow.colony
  title(w, col and col.name and ui.trunc(col.name:upper(), w - 12) or "COLONY", clock())
  if not col or col.err then
    bigRow(3, w, "NO COLONY", theme.text, theme.panel)
    local lines = ui.wrap((col and col.err) or "Starting...", w - 2)
    for i, l in ipairs(lines) do if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end end
    return
  end
  scr.hits = {}
  local now = os.clock()
  scr.lastTouch = scr.lastTouch or -AUTO_IDLE
  scr.view = scr.view or "requests"

  -- status: big on tall monitors, one line on short ones
  local hap = tonumber(col.happiness) or 0
  local hapCol = hap >= 7 and theme.ok or (hap >= 4 and colors.yellow or theme.err)
  local y = 3
  local status, sfg, sbg
  if col.underRaid or col.underAttack then
    status, sfg, sbg = col.underRaid and "RAID!" or "UNDER ATTACK", colors.white, tick and theme.err or theme.bg
  else
    status, sfg, sbg = col.amount .. " / " .. col.max .. " CITIZENS", colors.black, hapCol
  end
  if h >= 18 then bigRow(y, w, status, sfg, sbg); y = y + 4
  else ui.fill(1, y - 1, w, 1, sbg); ui.center(y - 1, ui.trunc(status, w - 2), sfg, sbg); y = y + 0 end

  -- happiness and problems
  local hv = "HAPPY " .. string.format("%.1f", hap)
  ui.text(2, y, hv, hapCol, theme.bg)
  bar(3 + #hv, y, w - #hv - 3, hap / 10, hapCol)
  y = y + 1
  local probs = {}
  local function add(n, word, c) if n and n > 0 then probs[#probs + 1] = { n .. " " .. word, c } end end
  add(col.hurt, "HURT", theme.err); add(col.hungry, "HUNGRY", colors.orange); add(col.idle, "IDLE", colors.yellow)
  add(col.graves, "GRAVES", theme.err); add(col.sites, "SITES", theme.moon)
  if #(col.visitors or {}) > 0 then add(#col.visitors, "VISITORS", theme.moon) end
  local x = 2
  if #probs == 0 then ui.text(2, y, "ALL GOOD", theme.ok, theme.bg) end
  for _, p in ipairs(probs) do
    if x + #p[1] - 1 > w then break end
    ui.text(x, y, p[1], p[2], theme.bg)
    x = x + #p[1] + 2
  end
  y = y + (h >= 16 and 2 or 1)

  -- views: tap to switch; they cycle by themselves when nobody is using the monitor
  local counts = { requests = #col.requests, work = #col.workOrders, huts = #col.buildings, citizens = #col.citizens }
  if now - scr.lastTouch > AUTO_IDLE then
    scr.viewSince = scr.viewSince or now
    if now - scr.viewSince >= AUTO_EVERY then
      local cur = 1
      for i, v in ipairs(COLONY_VIEWS) do if v.id == scr.view then cur = i end end
      for step = 1, #COLONY_VIEWS do
        local v = COLONY_VIEWS[(cur + step - 1) % #COLONY_VIEWS + 1]
        if counts[v.id] > 0 or step == #COLONY_VIEWS then scr.view = v.id; break end
      end
      scr.viewSince, scr.page = now, 1
    end
  end
  local full = 0
  for _, v in ipairs(COLONY_VIEWS) do full = full + #v.label + #tostring(counts[v.id]) + 3 end
  local useShort = full > w
  local noCounts = false
  if useShort then
    local short = 0
    for _, v in ipairs(COLONY_VIEWS) do short = short + #v.short + #tostring(counts[v.id]) + 3 end
    noCounts = short > w
  end
  ui.fill(1, y, w, 1, theme.panel)
  x = 1
  for _, v in ipairs(COLONY_VIEWS) do
    local t = " " .. (useShort and v.short or v.label) .. (noCounts and "" or (" " .. counts[v.id])) .. " "
    if x + #t - 1 > w then break end
    local on = v.id == scr.view
    ui.text(x, y, t, on and theme.onAccent or theme.text, on and theme.accent or theme.panel)
    scr.hits[#scr.hits + 1] = { x1 = x, x2 = x + #t - 1, y = y, action = "view", value = v.id }
    x = x + #t
  end
  y = y + 1

  -- the list, a page at a time
  local rows = colonyRows(col, scr.view)
  local sendAll = scr.view == "requests" and #rows > 0 and hollow.storage and not hollow.storage.err and w >= 20 and h - y >= 4
  local perPage = math.max(1, h - y - (sendAll and 1 or 0))
  local pages = math.max(1, math.ceil(#rows / perPage))
  scr.page = math.max(1, math.min(scr.page or 1, pages))
  local first = (scr.page - 1) * perPage
  for i = 1, perPage do
    local r = rows[first + i]
    if not r then break end
    local right = ui.trunc(r.right or "", math.max(6, math.min(#(r.right or ""), w - 14)))
    ui.text(2, y, ui.trunc(r.left, w - #right - 4), r.leftCol, theme.bg)
    ui.text(w - #right, y, right, r.rightCol, theme.bg)
    if r.req then scr.hits[#scr.hits + 1] = { x1 = 1, x2 = w, y = y, action = "send", req = r.req } end
    y = y + 1
  end
  -- the requests view gets a SEND ALL button (sends what's in storage, crafts the rest)
  if sendAll then
    ui.fill(1, h - 1, w, 1, theme.ok)
    ui.center(h - 1, "SEND ALL (craft what's missing)", colors.black, theme.ok, 1, w)
    scr.hits[#scr.hits + 1] = { x1 = 1, x2 = w, y = h - 1, action = "sendall" }
  end
  if #rows == 0 then
    local empty = { requests = "Nobody needs anything", work = "No work orders", huts = "No huts yet", citizens = "No citizens yet" }
    ui.text(2, y, empty[scr.view], theme.dim, theme.bg)
  end
  pageArrows(w, h, scr, pages)
  -- what a tap did, for a few seconds
  if scr.flash and now < scr.flash.untilT then
    local t = " " .. ui.trunc(scr.flash.text, w - 4) .. " "
    ui.text(math.floor((w - #t) / 2) + 1, h - 1, t, scr.flash.ok and colors.black or colors.white, scr.flash.ok and theme.ok or theme.err)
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

-- Radar: the Create: Radars scope, with counts along the bottom.
local radarScope = nil
-- Quests: the quest book's progress and what's next (tap to show the next chapter)
local function drawQuests(w, h, scr)
  qbook = qbook or dofile("/hollow/lib/questbook.lua")(hollow)
  local qb = qbook
  title(w, "QUESTS", clock())
  if not qb.index and not qb.tried then qb.tried = true; qb.loadIndex() end
  if not qb.index then
    for i, l in ipairs(ui.wrap(qb.err or "Loading the quest book...", w - 2)) do
      if 2 + i <= h then ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    end
    return
  end
  local done, all = qb.total()
  local y = 3
  ui.text(2, y, ui.trunc(qb.index.title or "Quests", w - 12), theme.moon, theme.bg)
  local pct = done .. "/" .. all .. " "
  ui.text(w - #pct, y, pct, theme.text, theme.bg)
  y = y + 1
  ui.fill(2, y, w - 2, 1, theme.panel)
  ui.fill(2, y, math.floor((w - 2) * (all > 0 and done / all or 0) + 0.5), 1, theme.ok)
  y = y + 2
  -- the chapter: the one picked in the app, or the first one that isn't finished
  local chapters = qb.index.chapters
  scr.qch = scr.qch or (cfg.quests and cfg.quests.chapter)
  if not scr.qch then
    for _, c in ipairs(chapters) do if qb.doneCount(c.id) < (c.count or 0) then scr.qch = c.id; break end end
  end
  local c
  for _, x in ipairs(chapters) do if x.id == scr.qch then c = x end end
  c = c or chapters[1]
  if not c then return end
  scr.hits = { { x1 = 1, x2 = w, y = y, action = "quest_chapter" } }
  local d = math.min(c.count or 0, qb.doneCount(c.id))
  local right = d .. "/" .. (c.count or 0)
  ui.fill(1, y, w, 1, theme.panel)
  ui.text(2, y, ui.trunc(c.title, w - #right - 4), theme.text, theme.panel)
  ui.text(w - #right, y, right, theme.dim, theme.panel)
  y = y + 2
  if not qb.chapters[c.id] then qb.chapter(c.id) end
  local list = qb.next(c.id, math.max(1, h - y))
  if #list == 0 then ui.text(2, y, d >= (c.count or 0) and "Chapter complete!" or "Nothing to do here right now", theme.ok, theme.bg) end
  for _, q in ipairs(list) do
    if y > h then break end
    local s = qb.status(q)
    ui.text(2, y, s == "ready" and "!" or "\7", s == "ready" and colors.yellow or theme.moon, theme.bg)
    local tag = s == "ready" and "READY" or ""
    ui.text(4, y, ui.trunc(q.title, w - 5 - #tag), theme.text, theme.bg)
    if #tag > 0 then ui.text(w - #tag, y, tag, colors.yellow, theme.bg) end
    y = y + 1
  end
end

-- Cameras: every camera on this computer, side by side (pictures refresh once a second)
local camImg = nil
local camFrames = {} -- name -> { rows, sharp, w, h, t }
local function drawCameras(w, h)
  local cm = hollow.cameras
  local list = cm and cm.list or {}
  title(w, "CAMERAS", clock())
  if #list == 0 then
    bigRow(3, w, "NO CAMERAS", theme.text, theme.panel)
    for i, l in ipairs(ui.wrap("Connect a Hollow Cameras camera to this computer.", w - 2)) do
      if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end
    end
    return
  end
  camImg = camImg or dofile("/hollow/lib/camimg.lua")
  local ah = h - 1
  local n = #list
  local best, bestScore = 1, -1
  for cols = 1, n do
    local rows = math.ceil(n / cols)
    local tw, th = math.floor((w - (cols - 1)) / cols), math.floor((ah - (rows - 1)) / rows)
    local score = math.min(tw / 2, th)
    if tw >= 8 and th >= 3 and score > bestScore then best, bestScore = cols, score end
  end
  local cols = best
  local rows = math.ceil(n / cols)
  local tw, th = math.floor((w - (cols - 1)) / cols), math.floor((ah - (rows - 1)) / rows)
  if th < 3 then rows = math.max(1, math.floor((ah + 1) / 4)); th = math.floor((ah - (rows - 1)) / rows) end
  local now = os.clock()
  local sharp = (cfg.cameras or {}).sharp ~= false
  for i, c in ipairs(list) do
    if i > cols * rows then break end
    local x = 1 + ((i - 1) % cols) * (tw + 1)
    local y = 2 + math.floor((i - 1) / cols) * (th + 1)
    ui.fill(x, y, tw, 1, theme.panel)
    ui.text(x + 1, y, ui.trunc(c.label, tw - 2), theme.text, theme.panel)
    local f = camFrames[c.name]
    if not f or f.w ~= tw or f.h ~= th - 1 or now - f.t >= 1 then
      local rw, rh, sh = camImg.request(tw, th - 1, sharp)
      local ok, rows2 = pcall(peripheral.call, c.name, "getFrame", rw, rh)
      f = { rows = ok and type(rows2) == "table" and rows2 or (f and f.rows), sharp = sh, w = tw, h = th - 1, t = now }
      camFrames[c.name] = f
    end
    if f.rows then camImg.draw(x, y + 1, tw, th - 1, f.rows, f.sharp)
    else ui.fill(x, y + 1, tw, th - 1, colors.black) end
  end
end

local function drawRadar(w, h)
  local rd = hollow.radar
  local n = rd and #rd.list or 0
  title(w, "RADAR", clock())
  if not rd or #rd.radars == 0 then
    bigRow(3, w, "NO RADAR", theme.text, theme.panel)
    for i, l in ipairs(ui.wrap("Connect a Create: Radars radar to this computer.", w - 2)) do
      if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end
    end
    return
  end
  radarScope = radarScope or dofile("/hollow/lib/radarscope.lua")
  local rc = cfg.radar or {}
  local r1 = rd.radars[1]
  radarScope.draw(1, 2, w, h - 2, { tracks = rd.list, range = (rd.range or 64) / (rc.zoom or 1),
    sweep = r1 and r1.rotation, filter = rc.filter, theme = theme, ui = ui, zone = rc.zone and rc.zone.radius })
  -- the counts
  ui.fill(1, h, w, 1, theme.panel)
  local x = 2
  local hostile = (rd.counts.HOSTILE or 0) + (rd.counts.PROJECTILE or 0)
  local head = n .. " CONTACT" .. (n == 1 and "" or "S")
  ui.text(x, h, head, hostile > 0 and colors.orange or theme.ok, theme.panel)
  x = x + #head + 2
  for _, c in ipairs({ "PLAYER", "HOSTILE", "VS2", "PROJECTILE", "MOB", "ANIMAL" }) do
    local k = rd.counts[c]
    if k then
      local t = radarScope.LETTERS[c] .. k
      if x + #t > w then break end
      ui.text(x, h, t, radarScope.COLOURS[c], theme.panel)
      x = x + #t + 1
    end
  end
end

-- World: from an Environment Detector. Read every few seconds, not every frame (each read waits a tick).
local worldCache = { at = -100 }
local function worldData()
  if os.clock() - worldCache.at < 4 then return worldCache.data end
  worldCache.at = os.clock()
  local d
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "environmentDetector" then d = n; break end
  end
  if not d then worldCache.data = nil; return nil end
  local function call(m) local ok, v = pcall(peripheral.call, d, m); if ok then return v end; return nil end
  worldCache.data = {
    rain = call("isRaining"), thunder = call("isThunder"),
    moonId = call("getMoonId"), moonName = call("getMoonName"),
    biome = call("getBiome"), dim = call("getDimension") or call("getDimensionName"),
    sky = call("getSkyLightLevel"), block = call("getBlockLightLevel"),
    slime = call("isSlimeChunk"), sleep = call("canSleepHere"),
  }
  return worldCache.data
end

local function prettyId(id)
  if not id then return nil end
  local n = (tostring(id):match(":(.+)$") or tostring(id)):gsub("_", " ")
  return (n:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end

local MOON_ART = { "( )", "(  ", "(| ", "(||", "(O)", "||)", " |)", "  )" }

local function drawWorld(w, h)
  title(w, "WORLD", clock())
  local d = worldData()
  if not d then
    bigRow(3, w, "NO DETECTOR", theme.text, theme.panel)
    for i, l in ipairs(ui.wrap("Connect an Advanced Peripherals Environment Detector to this computer.", w - 2)) do
      if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end
    end
    return
  end
  local weather, bg, fg = "CLEAR", colors.yellow, colors.black
  if d.thunder then weather, bg, fg = "THUNDERSTORM", tick and colors.purple or colors.magenta, colors.white
  elseif d.rain then weather, bg, fg = "RAIN", colors.blue, colors.white end
  local big = h >= 14
  if big then bigRow(3, w, weather, fg, bg) else ui.fill(1, 2, w, 1, bg); ui.center(2, weather, fg, bg) end
  local y = big and 7 or 4
  local function row(label, value, col)
    if value == nil or y > h then return end
    ui.text(2, y, label, theme.dim, theme.bg)
    local v = ui.trunc(tostring(value), w - #label - 3)
    ui.text(w - #v, y, v, col or theme.text, theme.bg)
    y = y + 1
  end
  local t = os.time()
  local night = t >= 18.5 or t < 5.5
  row("TIME", textutils.formatTime(t, false) .. (night and " NIGHT" or " DAY"), night and theme.moon or colors.yellow)
  if d.moonId or d.moonName then
    row("MOON", (d.moonId and (MOON_ART[(d.moonId % 8) + 1] .. " ") or "") .. (prettyId(d.moonName) or ""):upper(), theme.moon)
  end
  row("BIOME", d.biome and prettyId(d.biome):upper())
  row("DIMENSION", d.dim and prettyId(d.dim):upper())
  if d.sky or d.block then
    local mobs = d.block == 0 and (not d.sky or d.sky < 8)
    row("LIGHT", "SKY " .. tostring(d.sky or "?") .. " BLOCK " .. tostring(d.block or "?"), mobs and theme.err or theme.text)
    if mobs then row("", "MOBS CAN SPAWN", tick and theme.err or colors.orange) end
  end
  if d.slime ~= nil then row("SLIME CHUNK", d.slime and "YES" or "NO", d.slime and theme.ok or theme.dim) end
  if d.sleep ~= nil then row("CAN SLEEP", d.sleep and "YES" or "NOT NOW", d.sleep and theme.ok or theme.dim) end
end

-- Base overview: a tile per system HollowOS can see. Tap a tile to show that board for a while.
local function overviewTiles()
  local t = {}
  local function add(board, name, value, sub, bg, fg) t[#t + 1] = { board = board, name = name, value = value, sub = sub, bg = bg, fg = fg or colors.black } end
  local g = hollow.sgc
  if g and (g.state or g.err) then
    local s = g.state
    if not s then add("gate", "STARGATE", "NO LINK", nil, theme.panel, theme.text)
    elseif s.destruct then add("gate", "STARGATE", "DESTRUCT", "T-" .. s.destruct, tick and theme.err or colors.orange, colors.white)
    elseif s.incoming then add("gate", "STARGATE", "INCOMING", "iris " .. tostring(s.iris):lower(), tick and theme.err or theme.bg, colors.white)
    elseif s.dialing then add("gate", "STARGATE", "DIALING", (s.locked or 0) .. "/" .. (s.total or "?") .. " chevrons", colors.yellow)
    elseif s.open then add("gate", "STARGATE", "OPEN", "iris " .. tostring(s.iris):lower(), colors.lightBlue)
    else add("gate", "STARGATE", "IDLE", "iris " .. tostring(s.iris):lower(), theme.panel, theme.text) end
  end
  local sec = hollow.security
  if sec then
    local n = cfg.security and cfg.security.sensors and #cfg.security.sensors or 0
    if sec.locked then add("security", "SECURITY", "LOCKDOWN", nil, tick and theme.err or theme.bg, colors.white)
    else add("security", "SECURITY", "SECURE", n .. " sensor" .. (n == 1 and "" or "s"), theme.ok) end
  end
  local pw = hollow.power
  if pw and pw.capacity > 0 then
    local f = pw.stored / pw.capacity
    local rate = (pw.rate >= 0 and "+" or "-") .. fe(math.abs(pw.rate)) .. " FE/t"
    add("power", "POWER", pct(f), rate, f < 0.15 and theme.err or (f < 0.4 and colors.yellow or theme.ok), f < 0.15 and colors.white or colors.black)
  end
  local rs = hollow.storage
  if rs and not rs.err and rs.updated then
    local low = 0
    for _ in pairs(rs.low or {}) do low = low + 1 end
    local used = (rs.total and rs.total > 0) and pct(rs.used / rs.total) .. " full" or (#rs.items .. " kinds")
    if low > 0 then add("storage", "STORAGE", low .. " LOW", used, colors.orange)
    else add("storage", "STORAGE", "OK", used, theme.panel, theme.text) end
  end
  local fr = hollow.fusion
  if fr and fr.name and not fr.err then
    if fr.scrammed then add("fusion", "FUSION", "SCRAM", nil, theme.err, colors.white)
    elseif fr.ignited then add("fusion", "FUSION", "BURNING", fe(fr.production) .. " FE/t", theme.ok)
    elseif fr.formed then add("fusion", "FUSION", "COLD", nil, theme.panel, theme.text) end
  end
  local fi = hollow.fission
  if fi and fi.name and (not fi.err or fi.level == "lost") then
    if fi.level == "danger" then add("fission", "FISSION", "MELTDOWN", "IMMINENT", tick and theme.err or theme.bg, colors.white)
    elseif fi.level == "lost" then add("fission", "FISSION", "LOST", nil, theme.err, colors.white)
    elseif fi.active then add("fission", "FISSION", "ACTIVE", math.floor(fi.temp) .. " K", fi.level == "warn" and colors.orange or theme.ok)
    elseif fi.scrammed then add("fission", "FISSION", "SCRAM", nil, colors.orange, colors.white)
    else add("fission", "FISSION", "OFF", nil, theme.panel, theme.text) end
  end
  local mek = hollow.mek
  if mek and #mek.miners > 0 then
    local on, left = 0, 0
    for _, m in ipairs(mek.miners) do if m.running then on = on + 1 end; left = left + m.toMine end
    add(nil, #mek.miners == 1 and "MINER" or "MINERS", on > 0 and "MINING" or "STOPPED", left .. " blocks left", on > 0 and theme.ok or theme.panel, on > 0 and nil or theme.text)
  end
  if mek and #mek.sps > 0 then
    local rate = 0
    for _, x in ipairs(mek.sps) do if x.formed then rate = rate + x.rate end end
    add(nil, "SPS", rate > 0 and "RUNNING" or "IDLE", string.format("%.3f mB/t", rate), rate > 0 and colors.magenta or theme.panel, rate > 0 and colors.black or theme.text)
  end
  local cr = hollow.create
  if cr and #cr.stations > 0 then
    local here, coming = 0, 0
    for _, s in ipairs(cr.stations) do
      if s.present then here = here + 1 elseif s.imminent or s.enroute then coming = coming + 1 end
    end
    add("trains", "TRAINS", here .. " IN", coming > 0 and (coming .. " coming") or nil, theme.ok)
  end
  if cr and #cr.stress > 0 then
    local g = cr.overstressed()
    if g then add("kinetics", "KINETICS", "OVERSTRESSED", g.label, tick and theme.err or theme.bg, colors.white)
    else
      local used, cap = 0, 0
      for _, x in ipairs(cr.stress) do used = used + x.stress; cap = cap + x.capacity end
      add("kinetics", "KINETICS", cap > 0 and (math.floor(used / cap * 100 + 0.5) .. "%") or "OK", "stress used", theme.ok)
    end
  end
  local tbs = hollow.turbines
  if tbs and #tbs.list > 0 then
    local full = false
    for _, t in ipairs(tbs.list) do if t.formed and t.steam > 0.95 and t.dumping == "IDLE" then full = true end end
    local label = #tbs.list == 1 and "TURBINE" or "TURBINES"
    if full then add("reactors", label, "STEAM FULL", nil, colors.orange)
    elseif tbs.production > 0 then add("reactors", label, "SPINNING", fe(tbs.production) .. " FE/t", theme.ok)
    else add("reactors", label, "IDLE", nil, theme.panel, theme.text) end
  end
  local col = hollow.colony
  if col and col.name and not col.err then
    if col.underRaid or col.underAttack then add("colony", "COLONY", "RAID!", nil, tick and theme.err or theme.bg, colors.white)
    else
      local hap = tonumber(col.happiness) or 0
      add("colony", "COLONY", col.amount .. "/" .. col.max, #col.requests .. " request" .. (#col.requests == 1 and "" or "s"),
        hap >= 7 and theme.ok or (hap >= 4 and colors.yellow or theme.err))
    end
  end
  local a = hollow.automation
  if a and cfg.intruders and cfg.intruders.enabled then
    if #a.intruders > 0 then add("security", "INTRUDERS", tostring(#a.intruders), a.intruders[1], tick and theme.err or theme.bg, colors.white)
    else add("security", "INTRUDERS", "NONE", "radius " .. cfg.intruders.radius, theme.panel, theme.text) end
  end
  local rdr = hollow.radar
  if rdr and #rdr.radars > 0 then
    local n = #rdr.list
    local bad = (rdr.counts.HOSTILE or 0) + (rdr.counts.PROJECTILE or 0)
    add("radar", "RADAR", tostring(n), bad > 0 and (bad .. " hostile") or ("contact" .. (n == 1 and "" or "s")), theme.panel, theme.text)
  end
  -- Quests: only once the Quests app has been used on this computer
  local qc = cfg.quests
  if qc and (qc.chapter or (qc.done and qc.done[qc.url] and next(qc.done[qc.url]))) then
    qbook = qbook or dofile("/hollow/lib/questbook.lua")(hollow)
    local qb = qbook
    if not qb.index and not qb.tried then qb.tried = true; qb.loadIndex() end
    if qb.index then
      local done, all = qb.total()
      local ready, chTitle = 0, nil
      local ch = qc.chapter
      if ch then
        if not qb.chapters[ch] and not qb.triedCh then qb.triedCh = true; qb.chapter(ch) end
        local c = qb.chapters[ch]
        if c then
          chTitle = c.title
          for _, q in ipairs(c.quests) do if qb.status(q) == "ready" then ready = ready + 1 end end
        end
      end
      if ready > 0 then add("quests", "QUESTS", done .. "/" .. all, ready .. " ready to hand in", colors.yellow, colors.black)
      else add("quests", "QUESTS", done .. "/" .. all, chTitle or "quests done", theme.panel, theme.text) end
    end
  end
  local wd = worldData()
  if wd then
    local t = os.time()
    local night = t >= 18.5 or t < 5.5
    if wd.thunder then add("world", "WORLD", "STORM", night and "night" or "day", colors.purple, colors.white)
    elseif wd.rain then add("world", "WORLD", "RAIN", night and "night" or "day", colors.blue, colors.white)
    else add("world", "WORLD", "CLEAR", night and "night" or "day", colors.yellow) end
  end
  local n = hollow.notices
  if n then
    local last = n.list[1]
    add(nil, "ALERTS", n.unread > 0 and (n.unread .. " NEW") or "NONE", last and last.text or nil,
      n.unread > 0 and colors.yellow or theme.panel, n.unread > 0 and colors.black or theme.text)
  end
  return t
end

local function drawOverview(w, h, scr)
  local name = os.getComputerLabel() or "DARKMOON HOLLOW"
  title(w, ui.trunc(name:upper(), w - 12), clock())
  scr.hits = {}
  local tiles = overviewTiles()
  local gap = 1
  local cols = math.max(1, math.min(#tiles, math.floor((w - 1) / 15)))
  local tw = math.floor((w - 1 - gap * (cols - 1)) / cols)
  local rowsN = math.ceil(#tiles / cols)
  local th = math.max(3, math.min(5, math.floor((h - 2) / math.max(1, rowsN)) - 1))
  for i, t in ipairs(tiles) do
    local c = (i - 1) % cols
    local rr = math.floor((i - 1) / cols)
    local x = 2 + c * (tw + gap)
    local y = 3 + rr * (th + 1)
    if y + th - 1 > h then break end
    ui.fill(x, y, tw, th, t.bg)
    ui.text(x + 1, y, ui.trunc(t.name, tw - 2), t.fg == colors.white and colors.white or (t.bg == theme.panel and theme.dim or colors.black), t.bg)
    local vy = y + math.floor((th - 1) / 2) + (th >= 4 and 0 or 0)
    if th == 3 then vy = y + 1 end
    ui.text(x + math.max(1, math.floor((tw - #t.value) / 2)), vy, ui.trunc(t.value, tw - 2), t.fg, t.bg)
    if t.sub and th >= 3 and y + th - 1 > vy then
      ui.text(x + 1, y + th - 1, ui.trunc(t.sub, tw - 2), t.bg == theme.panel and theme.dim or t.fg, t.bg)
    end
    if t.board then
      for yy = y, y + th - 1 do scr.hits[#scr.hits + 1] = { x1 = x, x2 = x + tw - 1, y = yy, action = "open", value = t.board } end
    end
  end
  if #tiles == 0 then
    for i, l in ipairs(ui.wrap("Nothing to show yet: connect a Stargate link, sensors, batteries, an RS Bridge, a fusion reactor or a colony.", w - 2)) do
      if 3 + i <= h then ui.text(2, 3 + i, l, theme.dim, theme.bg) end
    end
  end
end

local DRAW = { quests = drawQuests, radar = drawRadar, cameras = drawCameras, world = drawWorld, overview = drawOverview, gate = drawGate, security = drawSecurity, storage = drawStorage, fusion = drawFusion, fission = drawFission, reactors = drawReactors, trains = drawTrains, kinetics = drawKinetics, gatemap = drawGateMap, map = drawMap, colony = drawColony, power = drawPower, base = drawBase }

-- Screens --------------------------------------------------------------------------

-- Any app can run on a monitor: the board id is "app:<app id>". Apps are made for a computer
-- screen, so they get the largest text that still gives a pocket-computer-sized screen or more.
local APP_MIN = { minW = 39, minH = 13 }
local function appOf(board)
  local id = type(board) == "string" and board:match("^app:(.+)$")
  if not id then return nil end
  for _, a in ipairs(hollow.apps or {}) do if a.id == id then return a end end
end
mb.appOf = appOf

-- Largest text scale where the board fits. sizeAt(scale) -> w, h
local function bestScale(board, sizeAt)
  local b = byId[board] or (appOf(board) and APP_MIN) or {}
  for sc = 5, 0.5, -0.5 do
    local w, h = sizeAt(sc)
    if w and w >= (b.minW or 10) and h >= (b.minH or 4) then return sc end
  end
  return 0.5
end

-- Apps on monitors ---------------------------------------------------------------------

local function appEnv()
  return setmetatable({ shell = shell, hollow = hollow, onMonitor = true }, { __index = _G })
end

-- Runs one step of a screen's app with an event, drawing into its window.
local function stepApp(scr, ev)
  local ap = scr.app
  if not ap or ap.dead then return end
  if ap.filter and ev[1] ~= ap.filter and ev[1] ~= "terminate" then return end
  local prev = term.redirect(ap.win)
  local ok, res = coroutine.resume(ap.co, table.unpack(ev, 1, ev.n or #ev))
  ap.win.restoreCursor()
  term.redirect(prev)
  if not ok then ap.dead, ap.err = true, tostring(res)
  elseif coroutine.status(ap.co) == "dead" then ap.dead = true
  else ap.filter = res end
  if ap.dead then
    local p2 = term.redirect(ap.win)
    local w, h = ap.win.getSize()
    ui.fill(1, h - 1, w, 2, theme.panel)
    ui.text(2, h - 1, ui.trunc(ap.err and ("Stopped: " .. ap.err) or (ap.name .. " closed"), w - 2), ap.err and theme.err or theme.dim, theme.panel)
    ui.text(2, h, "Tap to start it again", theme.moon, theme.panel)
    term.redirect(p2)
  end
  if ap.win.flush then ap.win.flush() end
end

local function startApp(scr, win)
  local a = appOf(scr.board)
  if not a then return end
  win.setBackgroundColor(theme.bg); win.setTextColor(theme.text); win.clear(); win.setCursorPos(1, 1)
  local ap = { name = a.name, win = win }
  ap.co = coroutine.create(function()
    local fn, err = loadfile(a.path, nil, appEnv())
    if not fn then error(err, 0) end
    return fn()
  end)
  scr.app = ap
  stepApp(scr, { n = 0 })
end

-- Every event the service sees goes to the apps too (timers, rednet, HollowOS events...).
local function feedApps(ev)
  for _, scr in pairs(screens) do if scr.app then stepApp(scr, ev) end end
  for _, r in pairs(remotes) do if r.app then stepApp(r, ev) end end
end

-- A touch on an app's monitor is a click (left button) and a release.
local function tapApp(scr, x, y)
  if scr.app.dead then startApp(scr, scr.app.win); return end
  stepApp(scr, { "mouse_click", 1, x, y, n = 4 })
  stepApp(scr, { "mouse_up", 1, x, y, n = 4 })
end

-- Screensaver: drifting stars, the moon and the time, after cfg.monitorSaver minutes untouched.
-- Anything urgent (lockdown, the gate busy, a raid, a hostile on radar) wakes it.
local function urgent()
  if hollow.security and hollow.security.locked then return true end
  local s = hollow.sgc and hollow.sgc.state
  if s and (s.incoming or s.dialing or s.open) then return true end
  local col = hollow.colony
  if col and (col.underRaid or col.underAttack) then return true end
  local fi = hollow.fission
  if fi and (fi.level == "danger" or fi.level == "lost") then return true end
  if hollow.create and hollow.create.overstressed and hollow.create.overstressed() then return true end
  local rd = hollow.radar
  if rd and rd.counts and ((rd.counts.PLAYER or 0) > 0) and rd.radars and #rd.radars > 0 then return true end
  return false
end
local function saving(scr)
  if not cfg.monitorSaver then return false end
  scr.wake = scr.wake or os.clock()
  if urgent() then scr.wake = os.clock(); return false end
  return os.clock() - scr.wake > cfg.monitorSaver * 60
end
local function drawSaver(w, h)
  ui.fill(1, 1, w, h, colors.black)
  local t = os.clock()
  -- stars drift slowly left; each has its own speed
  for i = 1, math.max(8, math.floor(w * h / 40)) do
    local sp = (i % 3) + 1
    local x = math.floor((i * 37 - t * sp * 0.6) % w) + 1
    local y = (i * 53) % h + 1
    ui.text(x, y, (i % 7 == 0) and "+" or ".", (i % 5 == 0) and theme.moon or colors.gray, colors.black)
  end
  local tm = textutils.formatTime(os.time(), false)
  local y = math.floor(h / 2)
  if w >= 20 and h >= 12 and ui.moonBig then
    ui.drawArt(math.floor((w - 9) / 2), math.max(1, y - 6), ui.moonBig, theme.moon)
    y = y + 2
  end
  ui.center(y, tm, theme.text, colors.black)
  ui.center(math.min(h, y + 1), "tap to wake", colors.gray, colors.black)
end

local function render(board, name, w, h, scr)
  if board ~= "identify" and saving(scr) then scr.hits = nil; scr.asleep = true; drawSaver(w, h); return end
  scr.asleep = false
  ui.fill(1, 1, w, h, theme.bg)
  if board == "identify" then
    local mid = math.max(1, math.floor(h / 2))
    ui.center(mid, ui.trunc(name, w), theme.text, theme.bg)
    ui.center(mid + 1, "(" .. w .. "x" .. h .. ")", theme.dim, theme.bg)
  else
    scr.hits = nil
    -- the overview's tiles open a system's board for a minute (or until BACK)
    local sub = board == "overview" and scr.override and os.clock() < scr.override.untilT and scr.override.board
    if not sub then scr.override = nil end
    local ok, err = pcall(DRAW[sub or board] or DRAW.base, w, h, scr)
    if not ok then ui.text(1, 1, ui.trunc(tostring(err), w), theme.err, theme.bg) end
    local bn = mb.bannerNow
    if bn and os.clock() < bn.untilT then
      -- the announcement, centred over the board, flashing its edge
      local lines = ui.wrap(bn.text, math.max(4, w - 4))
      local bh = math.min(h, #lines + 2)
      local by = math.max(1, math.floor((h - bh) / 2) + 1)
      local edge = (math.floor(os.clock() * 2) % 2 == 0) and (bn.colour or theme.err) or theme.bg
      ui.fill(1, by, w, bh, edge)
      ui.fill(2, by, math.max(1, w - 2), bh, bn.colour or theme.err)
      for i, l in ipairs(lines) do
        if i <= bh - 2 then ui.center(by + i, l, colors.white, bn.colour or theme.err) end
      end
    elseif bn then
      mb.bannerNow = nil
    end
    if sub then
      scr.hits = scr.hits or {}
      local b = " \17 BACK "
      ui.text(w - #b + 1, 1, b, theme.onAccent, theme.accent)
      scr.hits[#scr.hits + 1] = { x1 = w - #b + 1, x2 = w, y = 1, action = "back" }
    end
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
            scr = { mon = mon, board = board, buf = screenbuf.new(mon, 1, 1, w, h), w = w, h = h }
            screens[n] = scr
            if board == "none" then
              mon.setBackgroundColor(theme.bg)
              mon.clear()
            elseif appOf(board) then
              startApp(scr, scr.buf)
              scr.buf.flush(true)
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
    if scr.board ~= "none" and not scr.app then
      local prev = term.redirect(scr.buf)
      render(scr.board, n, scr.w, scr.h, scr)
      term.redirect(prev)
      scr.buf.flush()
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
    local sizes = m.sizes or {}
    if textutils.serialize(sizes) ~= textutils.serialize(r.sizes or {}) then
      r.board = nil -- a new size: lay it out again
    end
    r.sizes = sizes
    r.seen = os.clock()
    r.full = true -- send whole screens again
    -- a pocket computer picks its own board (the Base app)
    if type(m.want) == "string" and (byId[m.want] or appOf(m.want)) and m.want ~= "desktop" and m.want ~= "identify" then
      if cfg.monitors[key] ~= m.want then cfg.monitors[key] = m.want; hollow.saveConfig(); r.board = nil end
    end
  end
  -- what a pocket can pick from
  local boards, apps = {}, {}
  for _, b in ipairs(BOARDS) do if b.id ~= "none" then boards[#boards + 1] = { id = b.id, label = b.label } end end
  for _, a in ipairs(hollow.apps or {}) do if a.id ~= "monitors" then apps[#apps + 1] = { id = a.id, name = a.name } end end
  send(id, { type = "welcome", palette = theme.palette, label = os.getComputerLabel() or ("Computer #" .. os.getComputerID()),
    boards = boards, apps = apps })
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
        local z = r.sizes[tostring(sc)]
        if not z then for _, any in pairs(r.sizes) do z = any; break end end
        z = z or { 20, 8 }
        r.scale, r.w, r.h = sc, z[1], z[2]
        r.buf = offscreen(r.w, r.h)
        r.sent = {}
        r.full = true
        r.app = nil
        if appOf(board) then startApp(r, r.buf) end
      end
      local rows = {}
      local any = false
      if board ~= "none" then
        if not r.app then
          local prev = term.redirect(r.buf)
          render(board, r.label and (r.label .. " / " .. r.mon) or key, r.w, r.h, r)
          term.redirect(prev)
        end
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
  scr.lastTouch = os.clock()
  scr.wake = os.clock()
  if scr.asleep then scr.asleep = false; return true end -- the first tap only wakes it
  if scr.override then scr.override.untilT = os.clock() + 60 end
  for _, hit in ipairs(scr.hits or {}) do
    if y == hit.y and x >= hit.x1 and x <= hit.x2 then
      if hit.action == "prev" then scr.page = (scr.page or 1) - 1
      elseif hit.action == "next" then scr.page = (scr.page or 1) + 1
      elseif hit.action == "view" then scr.view, scr.page = hit.value, 1
      elseif hit.action == "open" then scr.override, scr.page, scr.view = { board = hit.value, untilT = os.clock() + 60 }, 1, nil
      elseif hit.action == "back" then scr.override, scr.page = nil, 1
      elseif hit.action == "pin_open" and hollow.security and hollow.security.locked then
        if hollow.security.hasPin and hollow.security.hasPin() then
          scr.pinPad = { entry = "", touched = os.clock(), tries = 0 }
        else
          scr.pinPad = { noPin = true, touched = os.clock() }
        end
      elseif hit.action == "pin_cancel" then
        scr.pinPad = nil
      elseif hit.action == "pin_key" and scr.pinPad then
        local pad, sec = scr.pinPad, hollow.security
        pad.touched = os.clock()
        if pad.blockedUntil and os.clock() < pad.blockedUntil then
          -- wait it out
        elseif hit.value == "<" then pad.entry = pad.entry:sub(1, -2)
        elseif hit.value == "OK" then
          if sec.checkPin(pad.entry) then
            sec.unlock("monitor PIN")
            scr.pinPad = nil
            scr.flash = { text = "Lockdown lifted", ok = true, untilT = os.clock() + 4 }
          else
            pad.tries = pad.tries + 1
            pad.entry = ""
            pad.msg, pad.msgUntil = "WRONG PIN", os.clock() + 2
            if pad.tries >= 3 then
              pad.blockedUntil, pad.tries = os.clock() + 30, 0
              sec.addLog("Wrong lockdown PIN 3 times on a monitor", "alert")
            end
          end
        elseif #pad.entry < 8 then pad.entry = pad.entry .. hit.value end
      elseif hit.action == "sec_lock" and hollow.security and not hollow.security.locked then
        if scr.armed and scr.armed.name == "lock" and os.clock() < scr.armed.untilT then
          scr.armed = nil
          hollow.security.lock("Lock down button on a monitor")
        else
          scr.armed = { name = "lock", untilT = os.clock() + 5 }
        end
      elseif hit.action:sub(1, 5) == "gate_" and hollow.sgc then
        local link = hollow.sgc
        if hit.action == "gate_pick" then
          -- first tap picks it, a second tap within 5 seconds dials
          if scr.armed and scr.armed.name == hit.value and os.clock() < scr.armed.untilT then
            link.send("dial", hit.value)
            scr.armed = nil
            scr.flash = { text = "Dialing " .. hit.value, ok = true, untilT = os.clock() + 4 }
            if hollow.security then hollow.security.addLog("Dialed " .. hit.value .. " from a monitor", "info") end
          else
            scr.armed = { name = hit.value, untilT = os.clock() + 5 }
          end
        elseif hit.action == "gate_iris" then
          link.send("iris"); scr.flash = { text = "Iris...", ok = true, untilT = os.clock() + 3 }
        elseif hit.action == "gate_close" then
          link.send("close"); scr.flash = { text = "Closing the gate", ok = true, untilT = os.clock() + 3 }
        elseif hit.action == "gate_abort" then
          link.send("abort"); scr.flash = { text = "Aborting", ok = true, untilT = os.clock() + 3 }
        end
      elseif hit.action == "quest_chapter" and qbook and qbook.index then
        -- the next chapter
        local chs = qbook.index.chapters
        local cur = 1
        for i, c in ipairs(chs) do if c.id == scr.qch then cur = i end end
        scr.qch = chs[cur % #chs + 1].id
      elseif hit.action == "sendall" and hollow.colony then
        local s, c = hollow.colony.sendAll()
        scr.flash = { text = "Sent " .. s .. (c > 0 and (", crafting " .. c) or ""), ok = true, untilT = os.clock() + 4 }
      elseif hit.action == "send" and hollow.colony then
        local col = hollow.colony
        if col.wasSent(hit.req) then
          scr.flash = { text = "Already sent", ok = true, untilT = os.clock() + 3 }
        else
          local n, err = col.send(hit.req)
          scr.flash = { text = n and ("Sent " .. n .. " " .. col.label(hit.req)) or tostring(err), ok = n ~= nil, untilT = os.clock() + 4 }
        end
      end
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
  local ev = table.pack(os.pullEvent())
  local e, a, b, c = ev[1], ev[2], ev[3], ev[4]
  if e ~= "monitor_touch" then feedApps(ev) end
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
    elseif b.type == "find" then
      -- a pocket looking for bases: answer if it has the right code
      if cfg.displayCode and b.code == cfg.displayCode then
        send(a, { type = "here", label = os.getComputerLabel() or ("Computer #" .. os.getComputerID()) })
      end
    elseif b.type == "touch" and cfg.displayCode and b.code == cfg.displayCode then
      local r = remotes[remoteKey(a, tostring(b.mon))]
      if r and r.app then tapApp(r, tonumber(b.x) or 0, tonumber(b.y) or 0); drawRemote()
      elseif r and touch(r, tonumber(b.x) or 0, tonumber(b.y) or 0) then drawRemote() end
    end
  elseif e == "monitor_touch" then
    local scr = screens[a]
    if scr and scr.app then tapApp(scr, b, c)
    elseif scr and touch(scr, b, c) then drawLocal() end
  elseif e == "hollow_restyle" then
    -- a new colour scheme: set every monitor up again in the new colours
    for k in pairs(screens) do screens[k] = nil end
    for _, r in pairs(remotes) do r.board = nil end
  elseif e == "peripheral" or e == "peripheral_detach" or e == "monitor_resize" or e == "hollow_monitors" then
    openModems()
    -- start the boards again (new size, new board); a running app keeps going unless its monitor changed size
    -- Setting a monitor's text scale fires monitor_resize too, so only start again if the
    -- size really changed. (Otherwise boards and apps restarted over and over: the flicker.)
    for k, scr in pairs(screens) do
      local resized = false
      if e == "monitor_resize" and k == a then
        local ok, w, h = pcall(peripheral.call, k, "getSize")
        resized = not ok or w ~= scr.w or h ~= scr.h
      end
      if resized or (e ~= "monitor_resize" and not scr.app) then screens[k] = nil end
    end
    for _, r in pairs(remotes) do if not r.app then r.board = nil end end
    syncLocal()
    drawLocal()
    drawRemote()
  end
end
