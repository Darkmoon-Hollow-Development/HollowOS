-- HollowOS Turbines: watch Mekanism Industrial Turbines. One turbine at a time, in detail;
-- with more than one, the arrows (or tapping the name) switch between them.
local ui, theme = hollow.ui, hollow.theme
local tb = hollow.turbines
local btns = {}
local index = 1
-- opened from Reactors with a turbine's valve name: start on that one
local start = ...
if type(start) == "string" and tb then
  for i, t in ipairs(tb.list) do if t.name == start then index = i end end
end

local function short(n)
  n = n or 0
  if n >= 1e9 then return string.format("%.2fG", n / 1e9) end
  if n >= 1e6 then return string.format("%.2fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fk", n / 1e3) end
  if n >= 10 then return tostring(math.floor(n + 0.5)) end
  return string.format("%.1f", n)
end
local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end

local function bar(x, y, w, frac, col)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, col)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns = {}
  if not tb then ui.header("Turbines"); ui.text(2, 3, "The turbines service isn't running.", theme.err, theme.bg); return end
  local list = tb.list
  if #list == 0 then
    ui.header("Turbines")
    local lines = ui.wrap("No turbines yet. Put a Turbine Valve in an Industrial Turbine's wall and connect it to this computer: touching it, or through wired modems (right-click each modem so it turns red).", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    return
  end
  index = math.max(1, math.min(index, #list))
  local t = list[index]
  ui.header("Turbines", #list > 1 and (short(tb.production) .. " FE/t from " .. #list) or nil)

  -- which turbine, and its status
  local status, fg, bg
  if not t.formed then status, fg, bg = "NOT FORMED", theme.text, theme.panel
  elseif t.steam > 0.95 and t.dumping == "IDLE" then status, fg, bg = "STEAM FULL", colors.white, colors.orange
  elseif t.spinning then status, fg, bg = "SPINNING", colors.black, colors.lightBlue
  else status, fg, bg = "IDLE", theme.text, theme.panel end
  ui.fill(1, 2, w, 1, bg)
  local name = t.label .. (#list > 1 and ("  (" .. index .. " of " .. #list .. ")") or "")
  ui.text(2, 2, ui.trunc(name, w - #status - 4), fg, bg)
  ui.text(w - #status, 2, status, fg, bg)

  if not t.formed then
    for i, l in ipairs(ui.wrap("Finish building it: the valve can't see a whole turbine.", w - 3)) do ui.text(2, 3 + i, l, theme.dim, theme.bg) end
  else
    local y = 4
    local labelW, valueW = 11, 21
    local function row(label, value, frac, col)
      if y > h - 2 then return end
      ui.text(2, y, label, theme.dim, theme.bg)
      local bw = w - labelW - valueW - 3
      if frac and bw >= 4 then bar(labelW + 2, y, bw, frac, col) end
      ui.text(w - #value, y, value, theme.text, theme.bg)
      y = y + 1
    end
    row("Power", short(t.production) .. " / " .. short(t.maxProduction) .. " FE/t", t.maxProduction > 0 and t.production / t.maxProduction or 0, theme.ok)
    row("Steam flow", short(t.flow) .. " / " .. short(t.maxFlow) .. " mB/t", t.maxFlow > 0 and t.flow / t.maxFlow or 0, colors.cyan)
    row("Steam tank", pct(t.steam), t.steam, t.steam > 0.95 and colors.orange or colors.lightGray)
    row("Buffer", short(t.energy) .. " / " .. short(t.maxEnergy) .. " FE", t.maxEnergy > 0 and t.energy / t.maxEnergy or 0, colors.yellow)
    y = y + 1
    if y <= h - 2 then ui.text(2, y, "Steam in " .. short(t.steamIn) .. " mB/t", theme.dim, theme.bg); y = y + 1 end
    if y <= h - 2 then
      ui.text(2, y, ui.trunc(t.blades .. " blades, " .. t.coils .. " coils, " .. t.vents .. " vents" ..
        (t.condensers > 0 and (", " .. t.condensers .. " condensers") or ""), w - 2), theme.dim, theme.bg)
      y = y + 1
    end
    -- the most useful hint for what it's doing
    local hint
    if t.steam > 0.95 and t.dumping == "IDLE" then hint = "The steam tank is full: add vents or blades, or dump the extra steam."
    elseif t.maxEnergy > 0 and t.energy >= t.maxEnergy * 0.99 then hint = "The energy buffer is full, so it has stopped making power: take power out."
    elseif t.maxFlow > 0 and t.steamIn > t.maxFlow then hint = "More steam is coming in than it can use: add vents."
    elseif t.maxProduction > 0 and t.flow > 0 and t.production < t.maxProduction * 0.2 then hint = "Running well under its maximum: it needs more steam." end
    if hint and y + 1 <= h - 2 then
      y = y + 1
      for _, l in ipairs(ui.wrap(hint, w - 3)) do
        if y <= h - 2 then ui.text(2, y, l, colors.orange, theme.bg); y = y + 1 end
      end
    end
  end

  ui.fill(1, h, w, 1, theme.panel)
  local items = {}
  if #list > 1 then
    items[#items + 1] = { id = "prev", label = "\17", bg = theme.bg, fg = theme.text }
    items[#items + 1] = { id = "next", label = "\16", bg = theme.bg, fg = theme.text }
  end
  if t.formed then
    items[#items + 1] = { id = "steam", label = "Extra steam: " .. (tb.DUMPING_NAMES[t.dumping] or t.dumping):lower(), bg = theme.bg, fg = theme.text }
  end
  if #items > 0 then btns = ui.buttonRow(2, h, items, w) end
end

local function act(id)
  local t = tb.list[index]
  if id == "prev" then index = index - 1; if index < 1 then index = #tb.list end
  elseif id == "next" then index = index % #tb.list + 1
  elseif id == "steam" and t then
    local modes = { "IDLE", "DUMPING_EXCESS", "DUMPING" }
    local opts = {}
    for i, m in ipairs(modes) do opts[i] = (t.dumping == m and "\7 " or "  ") .. tb.DUMPING_NAMES[m] end
    local i = ui.choose(t.label .. ": extra steam", opts)
    if i then
      local ok, err = tb.setDumping(t, modes[i])
      if not ok then ui.alert(t.label, "Couldn't change it: " .. tostring(err)) end
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_turbines" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id); draw()
    elseif y == 2 and tb and #tb.list > 1 then act("next"); draw() end
  elseif e == "mouse_scroll" and tb and #tb.list > 1 then act(a > 0 and "next" or "prev"); draw()
  elseif e == "key" and tb and #tb.list > 1 then
    if a == keys.left then act("prev"); draw() elseif a == keys.right then act("next"); draw() end
  end
end
