-- HollowOS Security: base lockdown, sensors and alarms over redstone (SecurityCraft-friendly).
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local sec = hollow.security

local PAGES = {
  { id = "status", label = "Status" },
  { id = "sensors", label = "Sensors" },
  { id = "outputs", label = "Outputs" },
  { id = "log", label = "Log" },
  { id = "options", label = "Options" },
}
local page = "status"
local sel, scroll = nil, 0
local tabs, btns, rows = {}, {}, {}

local function sc() return cfg.security end

local function drawTabs(w)
  tabs = {}
  local total = 0
  for _, p in ipairs(PAGES) do total = total + #p.label + 3 end
  local short = total > w
  local x = 1
  for _, p in ipairs(PAGES) do
    local label = short and p.label:sub(1, 3) or p.label
    local on = p.id == page
    local t = " " .. label .. " "
    if x + #t - 1 > w then break end
    ui.text(x, 2, t, on and theme.onAccent or theme.text, on and theme.accent or theme.panel)
    tabs[p.id] = { x = x, y = 2, w = #t, h = 1 }
    x = x + #t + 1
  end
end

local function used(source, side)
  for _, s in ipairs(sc().sensors) do if (s.source or "computer") == source and s.side == side then return "sensor" end end
  for _, o in ipairs(sc().outputs) do if (o.source or "computer") == source and o.side == side then return "output" end end
end

-- Asks for a redstone source and side. Returns source, side or nil.
local function pickPlace()
  local sources = sec.sources()
  local source = "computer"
  if #sources > 1 then
    local opts = {}
    for i, s in ipairs(sources) do opts[i] = s == "computer" and "This computer" or ("Relay " .. s) end
    local i = ui.choose("Where is it wired?", opts)
    if not i then return end
    source = sources[i]
  end
  local sides, opts = {}, {}
  for _, side in ipairs(redstone.getSides()) do
    local u = used(source, side)
    sides[#sides + 1] = side
    opts[#opts + 1] = side .. (u and ("  (" .. u .. ")") or "")
  end
  local i = ui.choose("Which side?", opts)
  if not i then return end
  if used(source, sides[i]) then ui.alert("Side in use", "That side is already used. Remove the old one first."); return end
  return source, sides[i]
end

local pinRow = nil
local function askPassword()
  if not hollow.hasPassword() then return true end
  local pw = ui.prompt("Lift lockdown", "Your HollowOS password:", "", "\7")
  if pw and hollow.checkPassword(pw) then return true end
  if pw then ui.alert("Lift lockdown", "Wrong password. The base stays locked down.") end
  return false
end

-- Pages ----------------------------------------------------------------------

local function drawStatus(w, h)
  local y = 4
  if sec.locked then
    ui.fill(1, y, w, 3, theme.err)
    ui.center(y + 1, "LOCKDOWN", colors.white, theme.err)
    ui.center(y + 3, ui.trunc(sec.reason or "", w - 2), theme.err, theme.bg)
  else
    ui.fill(1, y, w, 3, theme.ok)
    ui.center(y + 1, "SECURE", colors.black, theme.ok)
  end
  btns = ui.buttonRow(2, y + 4, {
    sec.locked and { id = "unlock", label = "Lift lockdown", bg = theme.ok, fg = colors.black }
      or { id = "lock", label = "LOCK DOWN", bg = theme.err, fg = colors.white },
  }, w)
  local yy = y + 6
  ui.text(2, yy, "Sensors", theme.dim, theme.bg)
  yy = yy + 1
  for i, s in ipairs(sc().sensors) do
    if yy > h then break end
    local on = sec.active[i]
    ui.text(2, yy, "\7", on and theme.err or theme.ok, theme.bg)
    ui.text(4, yy, ui.trunc(s.name, w - 14), theme.text, theme.bg)
    local t = on and "TRIPPED" or "clear"
    ui.text(w - #t, yy, t, on and theme.err or theme.dim, theme.bg)
    yy = yy + 1
  end
  if #sc().sensors == 0 then ui.text(2, yy, "None yet. Add them on the Sensors page.", theme.dim, theme.bg) end
end

local function drawList(w, h, list, describe)
  rows = {}
  for i, item in ipairs(list) do
    local y = 3 + i
    if y > h - 1 then break end
    local isSel = sel == i
    local bg = isSel and theme.accent or ((i % 2 == 0) and theme.bg or theme.panel)
    local fg = isSel and theme.onAccent or theme.text
    ui.fill(1, y, w, 1, bg)
    -- the wiring on the right (shortened if it has to be), the name in what's left
    local wire, flags = describe(item, i)
    flags = flags or ""
    local d = ui.trunc(wire, math.max(6, math.floor(w * 0.55) - #flags)) .. flags
    ui.text(2, y, ui.trunc(item.name, math.max(4, w - #d - 4)), fg, bg)
    ui.text(w - #d, y, d, isSel and fg or theme.dim, bg)
    rows[i] = { x = 1, y = y, w = w, h = 1 }
  end
end

local function drawSensors(w, h)
  if #sc().sensors == 0 then
    local lines = ui.wrap("A sensor is a redstone input: a keypad, keycard reader, retinal scanner, laser block or pressure plate wired to this computer (or to a Redstone Relay on a wired modem).", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 3 + i, l, theme.dim, theme.bg) end
  end
  drawList(w, h, sc().sensors, function(s, i)
    return sec.label(s), (s.autolock and "  locks" or "") .. (sec.active[i] and "  ON " or "     ")
  end)
  ui.fill(1, h, w, 1, theme.panel)
  local items = { { id = "add", label = "Add" } }
  if sel and sc().sensors[sel] then
    items[#items + 1] = { id = "autolock", label = sc().sensors[sel].autolock and "Don't lock" or "Locks down", bg = theme.bg, fg = theme.text }
    items[#items + 1] = { id = "remove", label = "Remove", bg = theme.bg, fg = theme.err }
  end
  btns = ui.buttonRow(2, h, items, w)
end

local function drawOutputs(w, h)
  if #sc().outputs == 0 then
    local lines = ui.wrap("An output is switched when the base locks down. 'On in lockdown' powers alarms, lights or sealing pistons. 'Off in lockdown' cuts power to things that are normally on, like the signal holding doors open.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 3 + i, l, theme.dim, theme.bg) end
  end
  drawList(w, h, sc().outputs, function(o)
    return sec.label(o), (o.mode == "off" and "  off in lockdown" or "  on in lockdown")
  end)
  ui.fill(1, h, w, 1, theme.panel)
  local items = { { id = "add", label = "Add" } }
  if sel and sc().outputs[sel] then
    items[#items + 1] = { id = "flip", label = "Flip", bg = theme.bg, fg = theme.text }
    items[#items + 1] = { id = "remove", label = "Remove", bg = theme.bg, fg = theme.err }
  end
  btns = ui.buttonRow(2, h, items, w)
end

local function drawLog(w, h)
  local log = sec.log
  local rowsN = h - 4
  for i = 1, rowsN do
    local e = log[#log - scroll - i + 1]
    if not e then break end
    local col = e.kind == "alert" and theme.err or (e.kind == "ok" and theme.ok or theme.text)
    local stamp = "D" .. e.day .. " " .. e.time
    ui.text(2, 3 + i, stamp, theme.dim, theme.bg)
    ui.text(3 + #stamp, 3 + i, ui.trunc(e.text, w - #stamp - 3), col, theme.bg)
  end
  if #log == 0 then ui.text(2, 4, "Nothing logged yet.", theme.dim, theme.bg) end
  ui.fill(1, h, w, 1, theme.panel)
  ui.text(2, h, #log .. " entries", theme.dim, theme.panel)
  btns = ui.buttonRow(w - 8, h, { { id = "clear", label = "Clear", bg = theme.bg, fg = theme.err } }, w)
end

local OPTIONS = {
  { key = "autoLockIncoming", label = "Lock down on incoming wormhole" },
  { key = "autoUnlockClosed", label = "Lift it when the wormhole closes" },
  { key = "siren", label = "Siren on a speaker" },
  { key = "lockOnRaid", label = "Lock down on a colony raid" },
}

local function drawOptions(w, h)
  rows = {}
  for i, o in ipairs(OPTIONS) do
    local y = 2 + i * 2
    local on = sc()[o.key]
    ui.fill(1, y, w, 1, theme.panel)
    local v = on and "On" or "Off"
    ui.text(2, y, ui.trunc(o.label, w - 7), theme.text, theme.panel)
    ui.text(w - #v - 1, y, v, on and theme.ok or theme.dim, theme.panel)
    rows[i] = { x = 1, y = y, w = w, h = 1 }
  end
  -- the PIN for lifting a lockdown on a monitor
  local py = 2 + (#OPTIONS + 1) * 2
  ui.fill(1, py, w, 1, theme.panel)
  local pv = sec.hasPin() and "Set" or "Not set"
  ui.text(2, py, ui.trunc("Monitor PIN (lift lockdown)", w - 10), theme.text, theme.panel)
  ui.text(w - #pv - 1, py, pv, sec.hasPin() and theme.ok or theme.dim, theme.panel)
  pinRow = { x = 1, y = py, w = w, h = 1 }
  local y = py + 2
  local link = hollow.sgc
  local txt = (link and link.connected()) and "Stargate: linked" or "Stargate: not linked (set it up in the Stargate app)"
  for i, l in ipairs(ui.wrap(txt, w - 2)) do ui.text(2, y + i - 1, l, theme.dim, theme.bg) end
  btns = {}
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Security", sec.locked and "LOCKDOWN" or "secure", sec.locked and theme.err or nil)
  drawTabs(w)
  btns, rows = {}, {}
  if page == "status" then drawStatus(w, h)
  elseif page == "sensors" then drawSensors(w, h)
  elseif page == "outputs" then drawOutputs(w, h)
  elseif page == "log" then drawLog(w, h)
  elseif page == "options" then drawOptions(w, h) end
end

local function act(id)
  local s = sc()
  if id == "lock" then
    if ui.confirm("Lock down", "Lock down the base now?", "Lock down", true) then sec.lock("Manual lockdown by " .. (cfg.user or "user")) end
  elseif id == "unlock" then
    if askPassword() then sec.unlock(cfg.user) end
  elseif id == "clear" then
    if ui.confirm("Clear log", "Delete every security log entry?", "Clear", true) then sec.clearLog() end
  elseif page == "sensors" then
    if id == "add" then
      local name = ui.prompt("New sensor", "Name it (for example: Gate room laser):")
      if not name or name == "" then return end
      local source, side = pickPlace()
      if not source then return end
      local lock = ui.confirm("New sensor", "Lock the base down when " .. name .. " triggers?", "Yes")
      table.insert(s.sensors, { name = name, source = source, side = side, autolock = lock })
      sec.reload()
      sec.addLog("Sensor added: " .. name .. " (" .. sec.label(s.sensors[#s.sensors]) .. ")")
    elseif id == "autolock" and s.sensors[sel] then
      s.sensors[sel].autolock = not s.sensors[sel].autolock
      sec.reload()
    elseif id == "remove" and s.sensors[sel] then
      if ui.confirm("Remove sensor", "Remove " .. s.sensors[sel].name .. "?", "Remove", true) then
        local n = table.remove(s.sensors, sel).name
        sel = nil
        sec.reload()
        sec.addLog("Sensor removed: " .. n)
      end
    end
  elseif page == "outputs" then
    if id == "add" then
      local name = ui.prompt("New output", "Name it (for example: Blast doors, Alarm):")
      if not name or name == "" then return end
      local source, side = pickPlace()
      if not source then return end
      local m = ui.choose("During lockdown", { "Turn ON (alarms, lights)", "Turn OFF (normally powered)" })
      if not m then return end
      table.insert(s.outputs, { name = name, source = source, side = side, mode = m == 1 and "on" or "off" })
      sec.reload()
      sec.addLog("Output added: " .. name .. " (" .. sec.label(s.outputs[#s.outputs]) .. ")")
    elseif id == "flip" and s.outputs[sel] then
      s.outputs[sel].mode = s.outputs[sel].mode == "off" and "on" or "off"
      sec.reload()
    elseif id == "remove" and s.outputs[sel] then
      if ui.confirm("Remove output", "Remove " .. s.outputs[sel].name .. "?", "Remove", true) then
        local o = table.remove(s.outputs, sel)
        sel = nil
        -- leave the side switched off
        if (o.source or "computer") == "computer" then redstone.setOutput(o.side, false)
        elseif peripheral.isPresent(o.source) then pcall(peripheral.call, o.source, "setOutput", o.side, false) end
        sec.reload()
        sec.addLog("Output removed: " .. o.name)
      end
    end
  end
end

if not sec then
  ui.clear(theme.bg)
  ui.header("Security")
  ui.text(2, 3, "The security service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  local w, h = term.getSize()
  if e == "hollow_security" or e == "hollow_sgc" or e == "term_resize" or e == "redstone" then
    draw()
  elseif e == "mouse_click" then
    local tab = ui.hitAny(tabs, x, y)
    if tab then page, sel, scroll = tab, nil, 0
    else
      local id = ui.hitAny(btns, x, y)
      if id then act(id)
      elseif page == "options" and pinRow and ui.hit(pinRow, x, y) then
        if askPassword() then
          local pin = ui.prompt("Monitor PIN",
            "Numbers only, 4 to 8 digits. It lifts a lockdown from the keypad on a Security monitor board. Leave empty to turn it off.", "", "*")
          if pin == "" then sec.setPin(nil); hollow.notify("Monitor PIN removed")
          elseif pin and pin:match("^%d%d%d%d%d?%d?%d?%d?$") then sec.setPin(pin); hollow.notify("Monitor PIN set")
          elseif pin then ui.alert("Monitor PIN", "Use 4 to 8 numbers.") end
        end
      elseif page == "options" then
        for i, r in ipairs(rows) do
          if ui.hit(r, x, y) then
            local k = OPTIONS[i].key
            sc()[k] = not sc()[k]
            hollow.saveConfig()
          end
        end
      else
        sel = nil
        for i, r in ipairs(rows) do if ui.hit(r, x, y) then sel = i end end
      end
    end
    draw()
  elseif e == "mouse_scroll" and page == "log" then
    scroll = math.max(0, math.min(#sec.log - 1, scroll + a))
    draw()
  end
end
