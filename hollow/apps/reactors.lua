-- HollowOS Reactors: every fusion reactor, fission reactor and Industrial Turbine in one place.
-- Tap one to open its own app (Fusion, Fission or Turbines).
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local cards, btns = {}, {}
local scroll = 0
local flash = false

local function short(n)
  n = n or 0
  if n >= 1e9 then return string.format("%.2fG", n / 1e9) end
  if n >= 1e6 then return string.format("%.2fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fk", n / 1e3) end
  if n >= 10 then return tostring(math.floor(n + 0.5)) end
  return string.format("%.1f", n)
end
local function kelvin(k)
  if not k then return "?" end
  if k >= 1e9 then return string.format("%.2f GK", k / 1e9) end
  if k >= 1e6 then return string.format("%.0f MK", k / 1e6) end
  return string.format("%d K", math.floor(k))
end
local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end

local function bar(x, y, w, frac, col)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, col)
end

-- Everything to show, as cards: { kind, title, status, fg, bg, lines = { { text, colour } }, bar = { frac, colour }, open }
local function collect()
  local out = {}
  local fr = hollow.fusion
  if fr and fr.name then
    local c = { kind = "fusion", title = "Fusion reactor", open = "fusion", lines = {} }
    if fr.err then
      c.status, c.fg, c.bg = fr.formed == false and "NOT FORMED" or "ERROR", theme.text, theme.panel
      c.lines[1] = { fr.err, theme.dim }
    else
      local caseFrac = (fr.maxCase and fr.maxCase > 0) and fr.case / fr.maxCase or 0
      if fr.ignited and fr.scrammed then c.status, c.fg, c.bg = "SCRAM", colors.white, theme.err
      elseif fr.ignited and caseFrac >= 0.75 then c.status, c.fg, c.bg = "OVERHEATING", colors.white, theme.err
      elseif fr.ignited then c.status, c.fg, c.bg = "IGNITED", colors.black, colors.lightBlue
      elseif fr.scrammed then c.status, c.fg, c.bg = "SCRAMMED", colors.white, colors.orange
      else c.status, c.fg, c.bg = "COLD", theme.text, theme.panel end
      c.lines[1] = { short(fr.production) .. " FE/t   injection " .. fr.injection, fr.production > 0 and theme.ok or theme.text }
      c.lines[2] = { "Plasma " .. kelvin(fr.plasma) .. "   casing " .. kelvin(fr.case), theme.dim }
      c.lines[3] = { "Fuel D " .. pct(fr.deuterium) .. "  T " .. pct(fr.tritium) .. (fr.cooled and ("   water " .. pct(fr.water)) or ""), theme.dim }
      c.bar = { caseFrac, caseFrac >= 0.75 and theme.err or (caseFrac >= 0.5 and colors.orange or theme.ok), "casing" }
      c.output = fr.production
    end
    out[#out + 1] = c
  end
  local fi = hollow.fission
  if fi and fi.name then
    local c = { kind = "fission", title = "Fission reactor", open = "fission", lines = {} }
    if fi.level == "lost" then
      c.status, c.fg, c.bg = "REACTOR LOST", colors.white, theme.err
      c.lines[1] = { "It stopped answering during a meltdown", theme.err }
    elseif fi.err then
      c.status, c.fg, c.bg = "NOT FORMED", theme.text, theme.panel
      c.lines[1] = { fi.err, theme.dim }
    else
      if fi.level == "danger" then
        c.status = "MELTDOWN IMMINENT"
        c.fg, c.bg = flash and theme.err or colors.white, flash and colors.white or theme.err
      elseif fi.active then c.status, c.fg, c.bg = "ACTIVE", colors.black, fi.level == "warn" and colors.orange or colors.lime
      elseif fi.scrammed then c.status, c.fg, c.bg = "SCRAMMED", colors.white, colors.orange
      else c.status, c.fg, c.bg = "OFF", theme.text, theme.panel end
      c.lines[1] = { math.floor(fi.temp) .. " K" .. (math.abs(fi.rise) >= 1 and string.format(" (%s%d K/s)", fi.rise > 0 and "+" or "", math.floor(fi.rise + 0.5)) or "")
        .. "   burn " .. short(fi.actualBurn) .. " mB/t", fi.temp >= 1150 and theme.err or theme.text }
      c.lines[2] = { string.format("Damage %.1f%%   coolant %s   heated %s", fi.damage, pct(fi.coolant), pct(fi.heated)),
        (fi.damage > 0 or fi.coolant < 0.25) and theme.err or theme.dim }
      c.lines[3] = { "Fuel " .. pct(fi.fuel) .. "   waste " .. pct(fi.waste), fi.waste > 0.8 and colors.orange or theme.dim }
      if fi.reasons[1] then table.insert(c.lines, 1, { fi.reasons[1], fi.level == "danger" and theme.err or colors.orange }) end
      c.bar = { fi.temp / 1500, fi.temp >= 1150 and theme.err or (fi.temp >= 900 and colors.orange or theme.ok), "temperature" }
    end
    out[#out + 1] = c
  end
  for _, b in ipairs((hollow.mek and hollow.mek.boilers) or {}) do
    local c = { kind = "boiler", title = b.label, open = "boilers", openArg = b.name, lines = {} }
    if not b.formed then
      c.status, c.fg, c.bg = "NOT FORMED", theme.text, theme.panel
      c.lines[1] = { "Finish building it: the valve can't see a whole boiler", theme.dim }
    else
      if b.boil > 0 and b.water < 0.1 then c.status, c.fg, c.bg = "WATER LOW", colors.white, theme.err
      elseif b.steam > 0.95 then c.status, c.fg, c.bg = "STEAM FULL", colors.white, colors.orange
      elseif b.boil > 0 then c.status, c.fg, c.bg = "BOILING", colors.black, colors.lightBlue
      else c.status, c.fg, c.bg = "IDLE", theme.text, theme.panel end
      c.lines[1] = { short(b.boil) .. " of " .. short(b.maxBoil) .. " mB/t steam   " .. math.floor(b.temp) .. " K", b.boil > 0 and theme.ok or theme.text }
      c.lines[2] = { "Water " .. pct(b.water) .. "   steam " .. pct(b.steam), b.water < 0.1 and theme.err or theme.dim }
      c.bar = { b.maxBoil > 0 and b.boil / b.maxBoil or 0, colors.cyan, "boiling" }
    end
    out[#out + 1] = c
  end
  local tb = hollow.turbines
  for _, t in ipairs(tb and tb.list or {}) do
    local c = { kind = "turbine", title = t.label, turbine = t, lines = {} }
    if not t.formed then
      c.status, c.fg, c.bg = "NOT FORMED", theme.text, theme.panel
      c.lines[1] = { "Finish building it: the valve can't see a whole turbine", theme.dim }
    else
      if t.steam > 0.95 and t.dumping == "IDLE" then c.status, c.fg, c.bg = "STEAM FULL", colors.white, colors.orange
      elseif t.spinning then c.status, c.fg, c.bg = "SPINNING", colors.black, colors.lightBlue
      else c.status, c.fg, c.bg = "IDLE", theme.text, theme.panel end
      c.lines[1] = { short(t.production) .. " FE/t of " .. short(t.maxProduction), t.spinning and theme.ok or theme.text }
      c.lines[2] = { "Steam " .. short(t.flow) .. " of " .. short(t.maxFlow) .. " mB/t   tank " .. pct(t.steam), t.steam > 0.95 and colors.orange or theme.dim }
      c.lines[3] = { "Buffer " .. pct(t.maxEnergy > 0 and t.energy / t.maxEnergy or 0) .. "   " .. (hollow.turbines.DUMPING_NAMES[t.dumping] or t.dumping), theme.dim }
      c.bar = { t.maxFlow > 0 and t.flow / t.maxFlow or 0, colors.cyan, "steam flow" }
      c.output = t.production
    end
    out[#out + 1] = c
  end
  return out
end

local function cardHeight(c) return 2 + #c.lines + (c.bar and 1 or 0) end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  cards, btns = {}, {}
  local list = collect()
  local total = 0
  for _, c in ipairs(list) do total = total + (c.output or 0) end
  ui.header("Reactors", #list > 0 and (short(total) .. " FE/t") or nil)
  if #list == 0 then
    local text = "No reactors or turbines yet. Connect a Fusion Reactor Logic Adapter, a Fission Reactor Logic Adapter, a Turbine Valve or a Boiler Valve to this computer: touching it, or through wired modems (right-click each modem so it turns red)."
    for i, l in ipairs(ui.wrap(text, w - 3)) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    return
  end

  -- the cards, one under another, scrolled
  local top, bottom = 2, h - 1
  local heights, all = {}, 0
  for i, c in ipairs(list) do heights[i] = cardHeight(c); all = all + heights[i] end
  scroll = math.max(0, math.min(scroll, math.max(0, all - (bottom - top + 1))))
  local y = top - scroll
  for i, c in ipairs(list) do
    local ch = heights[i]
    local function at(row) return y + row end
    local function visible(row) return at(row) >= top and at(row) <= bottom end
    -- title row: name on the left, status pill on the right
    if visible(0) then
      ui.fill(1, at(0), w, 1, theme.panel)
      ui.text(2, at(0), ui.trunc(c.title, w - #c.status - 5), theme.text, theme.panel)
      ui.text(w - #c.status - 1, at(0), " " .. c.status .. " ", c.fg, c.bg)
    end
    for k, l in ipairs(c.lines) do
      if visible(k) then ui.text(2, at(k), ui.trunc(l[1], w - 2), l[2], theme.bg) end
    end
    if c.bar and visible(#c.lines + 1) then
      local label = c.bar[3]
      local bw = w - 3 - #label - 1
      if bw >= 6 then
        ui.text(2, at(#c.lines + 1), label, theme.dim, theme.bg)
        bar(3 + #label, at(#c.lines + 1), bw, c.bar[1], c.bar[2])
      else
        bar(2, at(#c.lines + 1), w - 2, c.bar[1], c.bar[2])
      end
    end
    cards[#cards + 1] = { y1 = math.max(top, y), y2 = math.min(bottom, y + ch - 2), card = c }
    y = y + ch
  end

  ui.fill(1, h, w, 1, theme.panel)
  local items = {}
  local anyRunning = (hollow.fission and hollow.fission.active) or (hollow.fusion and hollow.fusion.injection and hollow.fusion.injection > 0)
  if anyRunning then items[#items + 1] = { id = "scramall", label = "SCRAM all", bg = theme.err, fg = colors.white } end
  if all > bottom - top + 1 then
    items[#items + 1] = { id = "up", label = "\30", bg = theme.bg, fg = theme.text }
    items[#items + 1] = { id = "down", label = "\31", bg = theme.bg, fg = theme.text }
  end
  if #items > 0 then btns = ui.buttonRow(2, h, items, w) end
  if w >= 40 then
    local hint = "Tap one for more"
    ui.text(w - #hint, h, hint, theme.dim, theme.panel)
  end
end

local function act(id)
  if id == "up" then scroll = math.max(0, scroll - 3)
  elseif id == "down" then scroll = scroll + 3
  elseif id == "scramall" then
    local danger = hollow.fission and hollow.fission.level == "danger"
    if danger or ui.confirm("SCRAM all", "Shut down the fission reactor and stop the fusion reactor's fuel?", "SCRAM all", true) then
      local who = "SCRAM all, by " .. (cfg.user or "user")
      if hollow.fission and hollow.fission.active then hollow.fission.scram(who) end
      if hollow.fusion and hollow.fusion.injection and hollow.fusion.injection > 0 then hollow.fusion.scram(who) end
    end
  end
end

draw()
local timer = os.startTimer(0.5)
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_fusion" or e == "hollow_fission" or e == "hollow_turbines" or e == "hollow_mek" or e == "term_resize" then draw()
  elseif e == "timer" and a == timer then
    flash = not flash
    if hollow.fission and hollow.fission.level == "danger" then draw() end
    timer = os.startTimer(0.5)
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a * 2); draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id); draw()
    else
      for _, c in ipairs(cards) do
        if y >= c.y1 and y <= c.y2 then
          if c.card.open then hollow.open(c.card.open, c.card.openArg)
          elseif c.card.turbine then hollow.open("turbines", c.card.turbine.name) end
          draw()
          break
        end
      end
    end
  end
end
