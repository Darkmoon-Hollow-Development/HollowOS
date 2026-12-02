-- HollowOS Power: every battery, cell and induction matrix the computer can see.
local ui, theme = hollow.ui, hollow.theme
local pw = hollow.power
local scroll = 0

local function fe(n)
  n = n or 0
  local a = math.abs(n)
  if a >= 1e12 then return string.format("%.2fT", n / 1e12) end
  if a >= 1e9 then return string.format("%.2fG", n / 1e9) end
  if a >= 1e6 then return string.format("%.2fM", n / 1e6) end
  if a >= 1e3 then return string.format("%.1fk", n / 1e3) end
  return tostring(math.floor(n + 0.5))
end

local function dur(s)
  if not s then return nil end
  s = math.floor(s)
  local f = math.floor
  if s >= 86400 then return string.format("%dd %dh", f(s / 86400), f(s % 86400 / 3600)) end
  if s >= 3600 then return string.format("%dh %02dm", f(s / 3600), f(s % 3600 / 60)) end
  return string.format("%dm %02ds", f(s / 60), s % 60)
end

local function bar(x, y, w, frac, colour)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, colour)
end

local function colourFor(frac)
  if frac < 0.15 then return theme.err elseif frac < 0.4 then return colors.yellow end
  return theme.ok
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Power", #pw.devices .. " storage" .. (#pw.devices == 1 and "" or "s"))
  if #pw.devices == 0 then
    local lines = ui.wrap("No energy storage found. Connect batteries, energy cells or a Mekanism induction matrix port to this computer: touching it, or through wired modems (right-click each modem so it turns red). Any block that stores Forge Energy works.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    return
  end
  -- totals
  local frac = pw.capacity > 0 and pw.stored / pw.capacity or 0
  local pct = math.floor(frac * 100 + 0.5) .. "%"
  ui.text(2, 3, "Stored", theme.dim, theme.bg)
  local tot = fe(pw.stored) .. " / " .. fe(pw.capacity) .. " FE"
  ui.text(w - #tot, 3, tot, theme.text, theme.bg)
  bar(2, 4, w - 7, frac, colourFor(frac))
  ui.text(w - #pct, 4, pct, colourFor(frac), theme.bg)
  local rate = (pw.rate >= 0 and "+" or "") .. fe(pw.rate) .. " FE/t"
  ui.text(2, 5, rate, pw.rate > 0.5 and theme.ok or (pw.rate < -0.5 and theme.err or theme.dim), theme.bg)
  local t, kind = pw.eta()
  if t then
    local s = (kind == "full" and "full in " or "empty in ") .. dur(t)
    ui.text(w - #s, 5, s, kind == "full" and theme.ok or theme.err, theme.bg)
  end
  -- each storage
  ui.fill(1, 7, w, 1, theme.panel)
  ui.text(2, 7, "Storage", theme.dim, theme.panel)
  local y = 8
  local per = 2
  local rows = math.floor((h - y + 1) / per)
  scroll = math.max(0, math.min(scroll, math.max(0, #pw.devices - rows)))
  for i = 1 + scroll, #pw.devices do
    if y + 1 > h then break end
    local d = pw.devices[i]
    local f = d.capacity > 0 and d.stored / d.capacity or 0
    local r = (d.rate or 0)
    local right = math.floor(f * 100 + 0.5) .. "%  " .. (r >= 0 and "+" or "") .. fe(r) .. "/t"
    ui.text(2, y, ui.trunc(d.label, w - #right - 4), theme.text, theme.bg)
    ui.text(w - #right, y, right, r < -0.5 and theme.err or (r > 0.5 and theme.ok or theme.dim), theme.bg)
    bar(2, y + 1, w - 2, f, colourFor(f))
    y = y + per
  end
end

if not pw then
  ui.clear(theme.bg); ui.header("Power")
  ui.text(2, 3, "The power service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end
draw()
while true do
  local e, a = os.pullEvent()
  if e == "hollow_power" or e == "term_resize" then draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw() end
end
