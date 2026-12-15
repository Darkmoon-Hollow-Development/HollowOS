-- HollowOS Kinetics: Create's stressometers, speedometers and rotation speed controllers.
-- Stress used against capacity (OVERSTRESSED means everything on that network has stopped),
-- speeds in RPM, and speed controllers you can set. Tap one to name it or set its speed.
local ui, theme = hollow.ui, hollow.theme
local cr = hollow.create
local btns, rows = {}, {}
local scroll = 0

local function su(n)
  n = n or 0
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e4 then return string.format("%.1fk", n / 1e3) end
  return tostring(math.floor(n + 0.5))
end

local function bar(x, y, w, frac, col)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, col)
end

local function items()
  local out = {}
  for _, g in ipairs(cr.stress) do out[#out + 1] = { kind = "stress", g = g } end
  for _, g in ipairs(cr.speed) do out[#out + 1] = { kind = "speed", g = g } end
  for _, g in ipairs(cr.controllers) do out[#out + 1] = { kind = "controller", g = g } end
  return out
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, rows = {}, {}
  if not cr then ui.header("Kinetics"); ui.text(2, 3, "The Create service isn't running.", theme.err, theme.bg); return end
  local list = items()
  local over = cr.overstressed()
  ui.header("Kinetics", over and "OVERSTRESSED" or nil, over and theme.err or nil)
  if #list == 0 then
    local text = "Nothing connected yet. Put a computer (or a wired modem) against a Create Stressometer, Speedometer or Rotation Speed Controller and it shows up here."
    for i, l in ipairs(ui.wrap(text, w - 3)) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    return
  end
  local per = math.floor((h - 2) / 3)
  scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
  local y = 3
  for i = scroll + 1, #list do
    if y + 1 > h then break end
    local it, g = list[i], list[i].g
    local value, line, frac, col
    if it.kind == "stress" then
      local f = g.capacity > 0 and g.stress / g.capacity or 0
      value = su(g.stress) .. " / " .. su(g.capacity) .. " SU"
      frac, col = f, g.over and theme.err or (f > 0.8 and colors.orange or theme.ok)
      line = g.over and "OVERSTRESSED: the machines on it have stopped" or (math.floor(f * 100 + 0.5) .. "% of capacity used")
    elseif it.kind == "speed" then
      value = math.floor(g.rpm + 0.5) .. " RPM"
      frac, col = math.abs(g.rpm) / 256, colors.cyan
      line = g.rpm == 0 and "Not turning" or (g.rpm > 0 and "Clockwise" or "Anticlockwise")
    else
      value = "target " .. g.target .. " RPM"
      frac, col = math.abs(g.target) / 256, colors.lightBlue
      line = "Tap to set its speed"
    end
    ui.text(2, y, ui.trunc(g.label, w - #value - 4), theme.text, theme.bg)
    ui.text(w - #value, y, value, g.over and theme.err or theme.text, theme.bg)
    local lw = g.over and (w - 2) or math.min(#line, math.floor(w / 2))
    ui.text(2, y + 1, ui.trunc(line, lw), g.over and theme.err or theme.dim, theme.bg)
    if w - lw - 4 >= 6 then bar(lw + 4, y + 1, w - lw - 4, frac, col) end
    rows[#rows + 1] = { y1 = y, y2 = y + 1, it = it }
    y = y + 3
  end
end

local function act(it)
  local g = it.g
  local opts, acts = {}, {}
  if it.kind == "controller" then
    opts[#opts + 1] = "Set the speed"; acts[#acts + 1] = "set"
    opts[#opts + 1] = "Stop (0 RPM)"; acts[#acts + 1] = "stop"
    opts[#opts + 1] = "Reverse"; acts[#acts + 1] = "rev"
  end
  opts[#opts + 1] = "Name it"; acts[#acts + 1] = "name"
  local i = ui.choose(g.label, opts)
  if not i then return end
  local a = acts[i]
  if a == "set" then
    local v = tonumber(ui.prompt(g.label, "Speed in RPM, -256 to 256 (minus turns the other way):", tostring(g.target)) or "")
    if v then local ok, err = cr.setSpeed(g, v); if not ok then ui.alert("Couldn't set it", tostring(err)) end end
  elseif a == "stop" then cr.setSpeed(g, 0)
  elseif a == "rev" then cr.setSpeed(g, -g.target)
  elseif a == "name" then
    local n = ui.prompt("Name", "What is it for? (for example: Mill line, Main shaft)", g.label)
    if n then cr.rename(g.name, n) end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_create" or e == "term_resize" then draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif e == "mouse_click" then
    for _, r in ipairs(rows) do
      if y >= r.y1 and y <= r.y2 then act(r.it); break end
    end
    draw()
  end
end
