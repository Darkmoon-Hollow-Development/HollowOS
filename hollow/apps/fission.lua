-- HollowOS Fission: watch and run a Mekanism Fission Reactor, with safety rules that SCRAM it
-- before it can melt down.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local fi = hollow.fission
local btns = {}
local flash = false

local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end
local function num(n)
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fk", n / 1e3) end
  if n >= 10 then return tostring(math.floor(n + 0.5)) end
  return string.format("%.1f", n)
end

local function bar(x, y, w, frac, col, mark)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, col)
  if mark then
    local mx = x + math.floor(w * mark + 0.5) - 1
    if mx >= x and mx < x + w then ui.text(mx, y, "|", colors.white, mx < x + math.floor(w * frac + 0.5) and col or theme.panel) end
  end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns = {}
  if not fi then ui.header("Fission"); ui.text(2, 3, "The fission service isn't running.", theme.err, theme.bg); return end
  ui.header("Fission", fi.name or "")
  if fi.level == "lost" then
    ui.fill(1, 2, w, 3, theme.err)
    ui.center(3, "REACTOR LOST", colors.white, theme.err)
    local lines = ui.wrap("The reactor stopped answering while it was melting down. Stay clear: a meltdown leaves radiation. Rebuild it, and HollowOS will pick it up again.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 5 + i, l, theme.dim, theme.bg) end
    return
  end
  if fi.err then
    ui.text(2, 3, fi.err, theme.err, theme.bg)
    local lines = ui.wrap("Put a Fission Reactor Logic Adapter in the reactor's wall and connect it to this computer: touching it, or through wired modems (right-click each modem so it turns red).", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 4 + i, l, theme.dim, theme.bg) end
    return
  end

  -- status
  local status, fg, bg
  if fi.level == "danger" then
    status = "MELTDOWN IMMINENT"
    fg, bg = flash and theme.err or colors.white, flash and colors.white or theme.err
  elseif fi.active then status, fg, bg = "ACTIVE", colors.black, colors.lime
  elseif fi.scrammed and fi.lastScram then status, fg, bg = "SCRAMMED", colors.white, colors.orange
  else status, fg, bg = "OFF", theme.text, theme.panel end
  if fi.forceDisabled then status = status .. ": DISABLED" end
  ui.fill(1, 2, w, 1, bg)
  ui.text(2, 2, status, fg, bg)
  local right = fi.active and (num(fi.actualBurn) .. " mB/t") or ""
  if #right > 0 and #status + #right + 4 <= w then ui.text(w - #right, 2, right, fg, bg) end
  local y = 3
  -- what's wrong
  if fi.reasons[1] then
    ui.text(2, y, ui.trunc(fi.reasons[1], w - 2), fi.level == "danger" and theme.err or colors.orange, theme.bg)
    y = y + 1
  elseif fi.scrammed and fi.lastScram then
    ui.text(2, y, ui.trunc("SCRAM " .. fi.lastScram.time .. ": " .. fi.lastScram.why, w - 2), colors.orange, theme.bg)
    y = y + 1
  end
  y = y + 1

  local labelW, valueW = 12, 9
  local function row(label, value, frac, col, mark)
    if y > h - 3 then return end
    ui.text(2, y, label, theme.dim, theme.bg)
    local bw = w - labelW - valueW - 3
    if frac and bw >= 4 then bar(labelW + 2, y, bw, frac, col, mark) end
    ui.text(w - #value, y, value, theme.text, theme.bg)
    y = y + 1
  end
  -- temperature on a scale to 1,500 K: the mark is where damage starts (1,200 K)
  local tcol = fi.temp >= 1150 and theme.err or (fi.temp >= cfg.fission.maxTemp - 100 and colors.orange or theme.ok)
  row("Temperature", math.floor(fi.temp) .. " K", fi.temp / 1500, tcol, 1200 / 1500)
  if math.abs(fi.rise) >= 1 and y <= h - 3 then
    ui.text(labelW + 2, y, string.format("%s%d K/s", fi.rise > 0 and "+" or "", math.floor(fi.rise + 0.5)), fi.rise > 0 and colors.orange or theme.dim, theme.bg)
    y = y + 1
  end
  row("Damage", string.format("%.1f%%", fi.damage), fi.damage / 100, fi.damage > 0 and theme.err or theme.ok)
  row("Coolant", pct(fi.coolant), fi.coolant, fi.coolant < 0.25 and theme.err or colors.cyan)
  row("Heated", pct(fi.heated), fi.heated, fi.heated > 0.85 and colors.orange or colors.lightGray)
  row("Fuel", pct(fi.fuel), fi.fuel, colors.lime)
  row("Waste", pct(fi.waste), fi.waste, fi.waste > 0.8 and colors.orange or colors.brown)

  -- burn rate
  ui.fill(1, h - 1, w, 1, theme.panel)
  ui.text(2, h - 1, "Burn", theme.dim, theme.panel)
  local x = 8
  btns.minus = ui.button(x, h - 1, "-", theme.bg, theme.text); btns.minus.id = "minus"
  local b = string.format("%5s", num(fi.burn))
  ui.text(x + 4, h - 1, b, theme.text, theme.panel)
  btns.plus = ui.button(x + 4 + #b + 1, h - 1, "+", theme.bg, theme.text); btns.plus.id = "plus"
  local maxT = "mB/t, max " .. num(fi.maxBurn)
  if x + 9 + #b + #maxT <= w then ui.text(x + 9 + #b, h - 1, maxT, theme.dim, theme.panel) end

  ui.fill(1, h, w, 1, theme.panel)
  local fc = cfg.fission
  local items = {}
  if fi.active or fi.level == "danger" then
    items[#items + 1] = { id = "scram", label = fi.level == "danger" and "SCRAM NOW" or "SCRAM", bg = theme.err, fg = colors.white }
  else
    items[#items + 1] = { id = "start", label = "Start", bg = theme.ok, fg = colors.black }
  end
  items[#items + 1] = { id = "set", label = "Set rate", bg = theme.bg, fg = theme.text }
  items[#items + 1] = { id = "safety", label = "Safety: " .. (fc.autoScram and "auto-SCRAM" or "OFF"),
    bg = theme.bg, fg = fc.autoScram and theme.ok or theme.err }
  local r = ui.buttonRow(2, h, items, w)
  for k, v in pairs(r) do btns[k] = v end
end

local function safetyMenu()
  local fc = cfg.fission
  while true do
    local i = ui.choose("Fission safety", {
      "Auto-SCRAM: " .. (fc.autoScram and "on" or "OFF"),
      "SCRAM at " .. fc.maxTemp .. " K",
      "SCRAM below " .. fc.minCoolant .. "% coolant",
      "SCRAM above " .. fc.maxHeated .. "% heated coolant",
      "SCRAM above " .. fc.maxWaste .. "% waste",
      "SCRAM on any damage: " .. (fc.scramOnDamage and "on" or "off"),
      "Lock the base down when a meltdown is imminent: " .. (fc.lockdown and "on" or "off"),
    })
    if not i then return end
    if i == 1 then
      if fc.autoScram then
        if ui.confirm("Turn off auto-SCRAM?", "Nothing will stop the reactor if it overheats. Above 1,200 K it takes damage, and at 100% it melts down.", "Turn off", true) then fc.autoScram = false end
      else fc.autoScram = true end
    elseif i == 2 then
      local c = ui.choose("SCRAM at", { "800 K", "900 K", "1000 K (default)", "1100 K" })
      if c then fc.maxTemp = ({ 800, 900, 1000, 1100 })[c] end
    elseif i == 3 then
      local c = ui.choose("SCRAM below", { "5% coolant", "10% (default)", "25%", "50%" })
      if c then fc.minCoolant = ({ 5, 10, 25, 50 })[c] end
    elseif i == 4 then
      local c = ui.choose("SCRAM above", { "80% heated coolant", "90%", "95% (default)", "99%" })
      if c then fc.maxHeated = ({ 80, 90, 95, 99 })[c] end
    elseif i == 5 then
      local c = ui.choose("SCRAM above", { "50% waste", "75%", "90% (default)", "99%" })
      if c then fc.maxWaste = ({ 50, 75, 90, 99 })[c] end
    elseif i == 6 then fc.scramOnDamage = not fc.scramOnDamage
    elseif i == 7 then fc.lockdown = not fc.lockdown end
    hollow.saveConfig()
  end
end

local function act(id)
  if id == "minus" then fi.setBurn(fi.burn - (fi.burn > 10 and 5 or 1))
  elseif id == "plus" then fi.setBurn(fi.burn + (fi.burn >= 10 and 5 or 1))
  elseif id == "set" then
    local v = tonumber(ui.prompt("Burn rate", "mB of fuel a tick, 0 to " .. num(fi.maxBurn) .. ". More burns more fuel and makes more heat: you need enough coolant for it.", tostring(fi.burn)) or "")
    if v then
      local ok, err = fi.setBurn(v)
      if not ok then ui.alert("Burn rate", err or "Couldn't set it.") end
    end
  elseif id == "scram" then
    -- no question in an emergency
    if fi.level == "danger" or ui.confirm("SCRAM", "Shut the reactor down?", "SCRAM", true) then
      fi.scram("manual, by " .. (cfg.user or "user"))
    end
  elseif id == "start" then
    if fi.damage > 0 and not ui.confirm("Start a damaged reactor?", string.format("It's %.1f%% damaged. Let it cool and heal first.", fi.damage), "Start anyway", true) then return end
    local ok, err = fi.activate()
    if not ok then ui.alert("Couldn't start it", err or "") end
  elseif id == "safety" then safetyMenu()
  end
end

draw()
local timer = os.startTimer(0.5)
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_fission" or e == "term_resize" then draw()
  elseif e == "timer" and a == timer then
    flash = not flash
    if fi and fi.level == "danger" then draw() end
    timer = os.startTimer(0.5)
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id); draw() end
  end
end
