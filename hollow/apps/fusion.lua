-- HollowOS Fusion: watch and run a Mekanism Fusion Reactor.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local fr = hollow.fusion
local btns = {}

local function kelvin(k)
  if not k then return "?" end
  if k >= 1e9 then return string.format("%.2f GK", k / 1e9) end
  if k >= 1e6 then return string.format("%.1f MK", k / 1e6) end
  if k >= 1e3 then return string.format("%.1f kK", k / 1e3) end
  return string.format("%d K", math.floor(k))
end

local function short(n)
  if not n then return "?" end
  if n >= 1e9 then return string.format("%.2fG", n / 1e9) end
  if n >= 1e6 then return string.format("%.2fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fk", n / 1e3) end
  return tostring(math.floor(n))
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
  ui.header("Fusion", fr and fr.name or "")
  btns = {}
  if not fr then ui.text(2, 3, "The fusion service isn't running.", theme.err, theme.bg); return end
  if fr.err then
    ui.text(2, 3, fr.err, theme.err, theme.bg)
    local lines = ui.wrap("Put a Fusion Reactor Logic Adapter in the reactor's wall and connect it to this computer: touching it, or through wired modems (right-click each modem so it turns red).", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 4 + i, l, theme.dim, theme.bg) end
    return
  end

  local caseFrac = (fr.maxCase and fr.maxCase > 0) and fr.case / fr.maxCase or 0
  local status, fg, bg = "COLD", theme.text, theme.panel
  if fr.ignited and fr.scrammed then status, fg, bg = "SCRAM: dying down", colors.white, theme.err
  elseif fr.ignited and caseFrac >= 0.75 then status, fg, bg = "IGNITED: OVERHEATING", colors.white, theme.err
  elseif fr.ignited then status, fg, bg = "IGNITED", colors.black, colors.lightBlue
  elseif fr.scrammed then status, fg, bg = "SCRAMMED", colors.white, theme.err end
  ui.fill(1, 2, w, 1, bg)
  ui.text(2, 2, status, fg, bg)
  local out = short(fr.production) .. " FE/t"
  ui.text(w - #out, 2, out, fg, bg)

  local y = 4
  local labelW = 10
  local valueW = 9
  local function row(label, value, frac, col)
    if y > h - 2 then return end
    ui.text(2, y, label, theme.dim, theme.bg)
    local bw = w - labelW - valueW - 3
    if frac and bw >= 4 then bar(labelW + 2, y, bw, frac, col) end
    ui.text(w - #value, y, value, theme.text, theme.bg)
    y = y + 1
  end
  row("Plasma", kelvin(fr.plasma), fr.maxPlasma and fr.plasma / fr.maxPlasma, theme.accent)
  row("Casing", kelvin(fr.case), caseFrac, caseFrac >= 0.75 and theme.err or (caseFrac >= 0.5 and colors.orange or theme.ok))
  if not fr.ignited and fr.ignitionTemp then
    if y <= h - 2 then ui.text(2, y, "Ignites at " .. kelvin(fr.ignitionTemp) .. (fr.hohlraum and "  (hohlraum in)" or "  (no hohlraum)"), theme.dim, theme.bg); y = y + 1 end
  end
  y = y + 1
  row("Deuterium", pct(fr.deuterium), fr.deuterium, colors.red)
  row("Tritium", pct(fr.tritium), fr.tritium, colors.lime)
  row("D-T fuel", pct(fr.fuel), fr.fuel, colors.magenta)
  if fr.cooled then
    row("Water", pct(fr.water), fr.water, colors.cyan)
    row("Steam", pct(fr.steam), fr.steam, colors.lightGray)
  else
    if y <= h - 2 then ui.text(2, y, "Air cooled (no water)", theme.dim, theme.bg); y = y + 1 end
  end

  -- injection controls
  ui.fill(1, h - 1, w, 1, theme.panel)
  ui.text(2, h - 1, "Injection", theme.dim, theme.panel)
  local inj = tostring(fr.injection)
  local x = 13
  btns.minus = ui.button(x, h - 1, "-", theme.bg, theme.text); btns.minus.id = "minus"
  ui.text(x + 4, h - 1, string.format("%3s", inj), theme.text, theme.panel)
  btns.plus = ui.button(x + 8, h - 1, "+", theme.bg, theme.text); btns.plus.id = "plus"
  if w >= 40 then ui.text(x + 12, h - 1, "min " .. fr.minInjection .. ", max 98", theme.dim, theme.panel) end

  ui.fill(1, h, w, 1, theme.panel)
  local r = ui.buttonRow(2, h, {
    { id = "scram", label = "SCRAM", bg = theme.err, fg = colors.white },
    { id = "set", label = "Set rate", bg = theme.bg, fg = theme.text },
    { id = "safety", label = "Safety: " .. (cfg.fusion.autoScram and ("auto at " .. cfg.fusion.scramAt .. "%") or "OFF"),
      bg = theme.bg, fg = cfg.fusion.autoScram and theme.ok or theme.err },
  }, w)
  for k, v in pairs(r) do btns[k] = v end
end

local function act(id)
  if id == "minus" then fr.setInjection(fr.injection - 2)
  elseif id == "plus" then fr.setInjection(fr.injection + 2)
  elseif id == "set" then
    local v = tonumber(ui.prompt("Injection rate", "Even number, 0 to 98. Higher burns more fuel for more power and heat.", tostring(fr.injection)) or "")
    if v then
      local ok, err = fr.setInjection(v)
      if not ok then ui.alert("Injection rate", err or "Couldn't set it.") end
    end
  elseif id == "scram" then
    if ui.confirm("SCRAM", "Cut fuel injection to 0? The reaction will die down.", "SCRAM", true) then fr.scram("manual, by " .. (cfg.user or "user")) end
  elseif id == "safety" then
    local i = ui.choose("Auto-SCRAM", { "Off", "At 75% of max casing temp", "At 90% (default)", "At 95%" })
    if i then
      cfg.fusion.autoScram = i > 1
      cfg.fusion.scramAt = ({ cfg.fusion.scramAt, 75, 90, 95 })[i]
      hollow.saveConfig()
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_fusion" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id); draw() end
  end
end
