-- HollowOS TARDIS: flight status, journey, fuel and location for TARDIS Refined.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local td = hollow.tardis
local btns = {}

if not td then
  ui.clear(theme.bg); ui.header("TARDIS")
  ui.text(2, 3, "The TARDIS service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local SIDES = { "top", "bottom", "left", "right", "front", "back" }

local function bar(x, y, w, frac, col)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, col)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local tc = cfg.tardis or {}
  ui.header("TARDIS", td.configured and ("Flight Detector: " .. (tc.source and tc.source ~= "computer" and (tc.source .. " ") or "") .. tc.side) or "not set up")
  local y = 3
  if not td.configured and not td.readerOk then
    local help = "Place a Flight Detector inside the TARDIS and run its redstone to this computer (or a Redstone Relay), then press Detector to pick the side.\n\nFor fuel, position and dimension too: put a Create Display Link on the Flight Detector, link it to a sign, and put an Advanced Peripherals Block Reader against that sign, connected to this computer."
    for _, para in ipairs({ help:match("^(.-)\n\n(.*)$") }) do
      for _, l in ipairs(ui.wrap(para, w - 3)) do
        if y >= h - 1 then break end
        ui.text(2, y, l, theme.dim, theme.bg); y = y + 1
      end
      y = y + 1
    end
  else
    -- status
    local st, bg, fg = "LANDED", theme.ok, colors.black
    if td.inFlight then st, bg, fg = "IN FLIGHT", colors.blue, colors.white end
    ui.fill(1, y, w, 1, bg); ui.center(y, st, fg, bg)
    y = y + 2
    if td.inFlight then
      ui.text(2, y, "Journey", theme.dim, theme.bg)
      local p = math.floor(td.progress * 100) .. "%"
      ui.text(w - #p, y, p, theme.text, theme.bg)
      bar(2, y + 1, w - 2, td.progress, colors.lightBlue)
      y = y + 3
    end
    if td.fuel then
      ui.text(2, y, "Fuel", theme.dim, theme.bg)
      local p = td.fuel .. "%"
      local col = td.fuel < (cfg.tardis.lowFuel or 15) and theme.err or (td.fuel < 40 and colors.yellow or theme.ok)
      ui.text(w - #p, y, p, col, theme.bg)
      bar(2, y + 1, w - 2, td.fuel / 100, col)
      y = y + 3
    end
    local function row(label, value)
      if not value or y > h - 2 then return end
      ui.text(2, y, label, theme.dim, theme.bg)
      ui.text(13, y, ui.trunc(value, w - 13), theme.text, theme.bg)
      y = y + 1
    end
    row(td.inFlight and "Departed" or "Location", td.position)
    row("Dimension", td.dimension)
    row("Shell", td.shell)
    if not td.readerOk and y <= h - 3 then
      ui.text(2, y, ui.trunc("Fuel and location: add a Display Link + Block Reader", w - 2), theme.dim, theme.bg)
      y = y + 1
    end
    -- flight log
    y = y + 1
    if y <= h - 2 then
      ui.fill(1, y, w, 1, theme.panel)
      ui.text(2, y, "Flight log", theme.dim, theme.panel)
      y = y + 1
      local COL = { ok = theme.ok, dial = colors.lightBlue, alert = theme.err, info = theme.text }
      for _, e in ipairs(td.history) do
        if y > h - 1 then break end
        ui.text(2, y, e.time, theme.dim, theme.bg)
        ui.text(3 + #e.time, y, ui.trunc(e.text, w - 3 - #e.time), COL[e.kind] or theme.text, theme.bg)
        y = y + 1
      end
      if #td.history == 0 and y <= h - 1 then ui.text(2, y, "No flights since HollowOS started.", theme.dim, theme.bg) end
    end
  end
  ui.fill(1, h, w, 1, theme.panel)
  btns = ui.buttonRow(2, h, {
    { id = "detector", label = "Detector" },
    { id = "fuel", label = "Low fuel: " .. ((cfg.tardis and cfg.tardis.lowFuel) or 15) .. "%", bg = theme.bar, fg = theme.text },
  }, w)
end

local function act(id)
  if id == "detector" then
    local srcs = { "computer" }
    for _, n in ipairs(peripheral.getNames()) do
      if peripheral.getType(n) == "redstone_relay" then srcs[#srcs + 1] = n end
    end
    local src = "computer"
    if #srcs > 1 then
      local opts = {}
      for i, s in ipairs(srcs) do opts[i] = s == "computer" and "This computer" or ("Relay " .. s) end
      local i = ui.choose("Flight Detector: where is it wired?", opts)
      if not i then return end
      src = srcs[i]
    end
    local opts = {}
    for i, s in ipairs(SIDES) do opts[i] = s end
    opts[#opts + 1] = "None (Display Link only)"
    local i = ui.choose("Flight Detector: which side?", opts)
    if not i then return end
    if i > #SIDES then td.setDetector(nil, nil) else td.setDetector(src, SIDES[i]) end
  elseif id == "fuel" then
    local v = tonumber(ui.prompt("Low fuel", "Alert when fuel drops below (percent):", tostring(cfg.tardis.lowFuel or 15)))
    if v and v >= 1 and v <= 99 then cfg.tardis.lowFuel = math.floor(v); hollow.saveConfig() end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_tardis" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id) end
    draw()
  end
end
