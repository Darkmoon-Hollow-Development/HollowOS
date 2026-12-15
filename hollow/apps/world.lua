-- HollowOS World: weather, moon, biome and light from an Advanced Peripherals Environment Detector.
local ui, theme = hollow.ui, hollow.theme

local function detector()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "environmentDetector" then return n end
  end
end

local function call(n, m, ...)
  local ok, v = pcall(peripheral.call, n, m, ...)
  if ok then return v end
  return nil
end

local function pretty(id)
  id = tostring(id or "?")
  local n = (id:match(":(.+)$") or id):gsub("_", " ")
  return (n:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end

local MOON_ART = { "( )", "(  ", "(| ", "(||", "(O)", "||)", " |)", "  )" }

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local d = detector()
  ui.header("World", d and "Environment Detector" or "no detector")
  if not d then
    for i, l in ipairs(ui.wrap("Connect an Advanced Peripherals Environment Detector to this computer (touching it, or by wired modem) to see the weather, moon phase, biome and light here. Automate can then react to rain and thunderstorms.", w - 3)) do
      ui.text(2, 2 + i, l, theme.dim, theme.bg)
    end
    return
  end
  local y = 3
  -- weather, big
  local thunder, rain = call(d, "isThunder"), call(d, "isRaining")
  local weather, bg, fg = "CLEAR", colors.yellow, colors.black
  if thunder then weather, bg, fg = "THUNDERSTORM", colors.purple, colors.white
  elseif rain then weather, bg, fg = "RAIN", colors.blue, colors.white end
  ui.fill(1, y, w, 1, bg); ui.center(y, weather, fg, bg)
  y = y + 2
  local function row(label, value, col)
    if value == nil or y > h then return end
    ui.text(2, y, label, theme.dim, theme.bg)
    ui.text(16, y, ui.trunc(tostring(value), w - 16), col or theme.text, theme.bg)
    y = y + 1
  end
  local t = os.time()
  row("Time", textutils.formatTime(t, false) .. ((t >= 18.5 or t < 5.5) and "  (night)" or "  (day)"))
  local moonId = call(d, "getMoonId")
  local moonName = call(d, "getMoonName")
  if moonId or moonName then
    row("Moon", (moonId and MOON_ART[(moonId % 8) + 1] .. "  " or "") .. pretty(moonName or ("phase " .. tostring(moonId))), theme.moon)
  end
  row("Biome", call(d, "getBiome") and pretty(call(d, "getBiome")))
  row("Dimension", pretty(call(d, "getDimension") or call(d, "getDimensionName")))
  local sky, block = call(d, "getSkyLightLevel"), call(d, "getBlockLightLevel")
  if sky or block then
    local mobs = block and block == 0 and (not sky or sky < 8)
    row("Light", "sky " .. tostring(sky or "?") .. ", block " .. tostring(block or "?") .. (mobs and "  (mobs can spawn)" or ""), mobs and theme.err or theme.text)
  end
  local slime = call(d, "isSlimeChunk")
  if slime ~= nil then row("Slime chunk", slime and "Yes" or "No", slime and theme.ok or theme.dim) end
  local sleep = call(d, "canSleepHere")
  if sleep ~= nil then row("Can sleep", sleep and "Yes" or "Not now", sleep and theme.ok or theme.dim) end
end

draw()
local timer = os.startTimer(2)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then draw(); timer = os.startTimer(2)
  elseif e == "term_resize" or e == "peripheral" or e == "peripheral_detach" then draw() end
end
