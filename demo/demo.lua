-- HollowOS Demo service: keeps the pretend world moving.
--   First start: puts the base on the Map, draws land around it, and says hello.
--   Every couple of minutes: a camera sees someone walk past.
local cfg = hollow.config
local demo = _G.hollowDemo or { base = { x = 0, y = 64, z = 0 } }
local B = demo.base

cfg.demo = cfg.demo or {}
cfg.map = cfg.map or {}
if not cfg.map.home then
  cfg.map.home = { x = B.x, y = B.y, z = B.z }
  if hollow.map and hollow.map.setHome then pcall(hollow.map.setHome, B.x, B.y, B.z) end
end
hollow.saveConfig()

-- Land around the base: an island with a lake, forests, hills and a beach -------------------------
local RES = 4
local function rnd(x, z)
  local s = math.sin(x * 12.9898 + z * 78.233) * 43758.5453
  return s - math.floor(s)
end
local function smooth(t) return t * t * (3 - 2 * t) end
local function noise(x, z)
  local x0, z0 = math.floor(x), math.floor(z)
  local fx, fz = smooth(x - x0), smooth(z - z0)
  local a, b = rnd(x0, z0), rnd(x0 + 1, z0)
  local c, d = rnd(x0, z0 + 1), rnd(x0 + 1, z0 + 1)
  return (a + (b - a) * fx) + ((c + (d - c) * fx) - (a + (b - a) * fx)) * fz
end
local function fbm(x, z)
  return noise(x, z) * 0.55 + noise(x * 2.1, z * 2.1) * 0.3 + noise(x * 4.3, z * 4.3) * 0.15
end

local function colourAt(wx, wz)
  local dx, dz = (wx - B.x) / 512, (wz - B.z) / 512
  local fall = math.sqrt(dx * dx + dz * dz)              -- 0 at the base, 1 at the island's edge
  local h = fbm(wx / 180 + 10, wz / 180 + 10) - fall * 0.75 + 0.2
  local wet = fbm(wx / 120 + 40, wz / 120 - 7)
  -- the base: stone paths and buildings
  local bx, bz = wx - B.x, wz - B.z
  if math.abs(bx) <= 24 and math.abs(bz) <= 24 then
    if math.abs(bx) <= 2 or math.abs(bz) <= 2 then return "8" end
    if (math.abs(bx) > 6 and math.abs(bx) < 18) and (math.abs(bz) > 6 and math.abs(bz) < 18) then return "c" end
    return "5"
  end
  -- a lake north of the base
  local lx, lz = (wx - B.x - 30) / 70, (wz - B.z + 110) / 45
  if lx * lx + lz * lz < 1 + (noise(wx / 20, wz / 20) - 0.5) * 0.6 then return "9" end
  -- a road to the colony in the south
  if math.abs(bx + math.sin(bz / 40) * 8) <= 2 and bz > 24 and bz < 300 then return "8" end
  if h < 0.18 then return "9" end                        -- sea
  if h < 0.22 then return "4" end                        -- beach
  if h > 0.62 then return h > 0.7 and "0" or "7" end     -- snowy peaks and rock
  if h > 0.54 then return "8" end                        -- hills
  if wet > 0.55 then return "d" end                      -- forest
  if wet > 0.5 and (math.floor(wx / RES) + math.floor(wz / RES)) % 3 == 0 then return "d" end
  if wet < 0.32 and h < 0.3 then return "4" end          -- dry patches
  return "5"                                             -- grass
end

local function rle(cells)
  local out, i, n = {}, 1, #cells
  while i <= n do
    local j = i
    while j <= n and cells[j] == cells[i] do j = j + 1 end
    out[#out + 1] = cells[i] .. (j - i) .. ","
    i = j
  end
  return table.concat(out)
end

local function makeLand()
  local per = 512 / RES
  local tiles = {}
  for rz = -1, 0 do
    for rx = -1, 0 do
      local cells = {}
      for cz = 0, per - 1 do
        for cx = 0, per - 1 do
          cells[#cells + 1] = colourAt(rx * 512 + cx * RES + RES / 2, rz * 512 + cz * RES + RES / 2)
        end
        if cz % 16 == 0 then os.queueEvent("hollow_demo_yield"); os.pullEvent("hollow_demo_yield") end
      end
      tiles[#tiles + 1] = '["' .. rx .. "," .. rz .. '"]="' .. rle(cells) .. '"'
    end
  end
  local text = '{format="hollow-map",res=' .. RES .. ',dim="minecraft:overworld",name="Demo island",tiles={' .. table.concat(tiles, ",") .. "}}"
  if hollow.terrain then hollow.terrain.loadOverview(text, true) end
end

if not (cfg.map.overview and fs.exists(cfg.map.overview)) and not cfg.demo.noLand then pcall(makeLand) end

if not cfg.demo.welcomed then
  cfg.demo.welcomed = true
  hollow.saveConfig()
  hollow.notify("Welcome to the HollowOS Demo. The Stargate, storage, power, radar, colony and cameras here are pretend, so you can try everything.", 12)
end

-- Security: pretend sensors and outputs, set up once ---------------------------------------------
local SENSORS = {
  { name = "Front door keypad", source = "redstone_relay_0", side = "front", autolock = false },
  { name = "Corridor motion sensor", source = "redstone_relay_0", side = "left", autolock = false },
  { name = "Gate room laser", source = "redstone_relay_0", side = "right", autolock = true },
  { name = "Vault laser grid", source = "redstone_relay_1", side = "top", autolock = true },
  { name = "Vault door retinal scanner", source = "redstone_relay_1", side = "front", autolock = false },
}
local OUTPUTS = {
  { name = "Alarm lights", source = "redstone_relay_0", side = "top", mode = "on" },
  { name = "Blast doors", source = "redstone_relay_0", side = "bottom", mode = "on" },
  { name = "Front door", source = "redstone_relay_0", side = "back", mode = "off" },
  { name = "Vault seal", source = "redstone_relay_1", side = "bottom", mode = "on" },
}
cfg.security = cfg.security or {}
if not cfg.demo.security then
  cfg.demo.security = true
  local sc = cfg.security
  sc.sensors, sc.outputs = sc.sensors or {}, sc.outputs or {}
  for _, s in ipairs(SENSORS) do sc.sensors[#sc.sensors + 1] = s end
  for _, o in ipairs(OUTPUTS) do sc.outputs[#sc.outputs + 1] = o end
  -- a demo lockdown from an incoming wormhole ends when the wormhole closes
  sc.autoUnlockClosed = true
  hollow.saveConfig()
  if hollow.security and hollow.security.reload then pcall(hollow.security.reload) end
end

-- Sensors go off now and then: mostly people coming and going, sometimes an intruder that locks
-- the base down. A demo lockdown lifts itself after a minute if nobody lifts it first.
local ROUTINE = { { "redstone_relay_0", "front" }, { "redstone_relay_0", "left" }, { "redstone_relay_1", "front" } }
local INTRUDER = {
  { "redstone_relay_1", "top", "Vault laser grid" }, { "redstone_relay_0", "right", "Gate room laser" },
}
local LIFT_AFTER = 60
local liftAt = nil
local function trip(name, side, seconds) if demo.trip then demo.trip(name, side, seconds) end end

-- Someone walks past a camera now and then --------------------------------------------------------
local WHO = {
  { "Front gate", "player", "Alex", 14 }, { "Front gate", "hostile", "Zombie", 22 }, { "Vault", "player", "Steve", 4 },
  { "Front gate", "passive", "Cow", 18 }, { "Gate room", "player", "Alex", 9 },
}
local CAMS = { ["Front gate"] = "hollow_camera_0", ["Gate room"] = "hollow_camera_1", ["Vault"] = "hollow_camera_2" }
-- The fission reactor's coolant pump fails now and then: the meltdown scenario. Auto-SCRAM shuts
-- the reactor down, but decay heat keeps the core heating with no coolant: MELTDOWN IMMINENT.
-- Once it's cooled down again the demo restarts it.
local function meltdownScenario()
  if demo.coolantFailure then demo.coolantFailure(45) end
end
local restartAt = nil

local i = 0
local timer = os.startTimer(100)
local meltTimer = os.startTimer(480 + math.random(0, 240))
local fissionTimer = os.startTimer(10)
local sensorTimer = os.startTimer(45)
local lockTimer = os.startTimer(240 + math.random(0, 180))
local liftTimer = os.startTimer(5)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    i = i % #WHO + 1
    local w = WHO[i]
    os.queueEvent("camera_motion", CAMS[w[1]], w[1], w[2], w[3], w[4])
    timer = os.startTimer(110 + math.random(0, 60))
  elseif e == "timer" and a == sensorTimer then
    local r = ROUTINE[math.random(1, #ROUTINE)]
    trip(r[1], r[2], 3)
    sensorTimer = os.startTimer(60 + math.random(0, 60))
  elseif (e == "timer" and a == lockTimer) or e == "hollow_demo_lockdown" then
    -- a random lockdown: an intruder sets off a laser (it locks down by itself, as set up above).
    -- (os.queueEvent("hollow_demo_lockdown") starts one straight away, for testing.)
    local sec = hollow.security
    if sec and not sec.locked then
      local r = INTRUDER[math.random(1, #INTRUDER)]
      trip(r[1], r[2], 4)
      liftAt = os.clock() + LIFT_AFTER
    end
    if e == "timer" then lockTimer = os.startTimer(360 + math.random(0, 300)) end
  elseif (e == "timer" and a == meltTimer) or e == "hollow_demo_meltdown" then
    -- (os.queueEvent("hollow_demo_meltdown") starts one straight away, for testing)
    meltdownScenario()
    restartAt = os.clock() + 150
    if e == "timer" then meltTimer = os.startTimer(600 + math.random(0, 300)) end
  elseif e == "timer" and a == fissionTimer then
    local fi = hollow.fission
    local f = demo.fission and demo.fission()
    if restartAt and os.clock() >= restartAt and fi and f and not f.active and not f.lostUntil and f.temp < 700 and f.damage < 1 then
      restartAt = nil
      if fi.activate() then hollow.notify("Demo: the fission reactor's coolant pump is fixed, and the reactor is running again", 6) end
    elseif f and f.lostUntil == nil and not f.active and fi and fi.level == "off" and not restartAt then
      -- after a meltdown, the "rebuilt" reactor starts up again once it's back
      restartAt = os.clock() + 20
    end
    fissionTimer = os.startTimer(10)
  elseif e == "timer" and a == liftTimer then
    local sec = hollow.security
    if liftAt and os.clock() >= liftAt then
      liftAt = nil
      if sec and sec.locked then pcall(sec.unlock, "demo: all clear") end
    end
    liftTimer = os.startTimer(5)
  end
end
