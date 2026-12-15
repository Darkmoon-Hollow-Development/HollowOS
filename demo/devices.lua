-- HollowOS Demo: pretend devices.
-- Loaded by startup.lua before HollowOS starts. It adds pretend peripherals to ComputerCraft's
-- peripheral API, so every HollowOS app has something to show without any mods: a Refined Storage
-- system, power storage, a fusion reactor, a radar, a MineColonies colony, cameras, a player
-- detector and an environment detector. Real peripherals still work alongside them.
-- Everything here only changes numbers in this file; nothing in the world is touched.

local native = {}
for k, v in pairs(peripheral) do native[k] = v end

local D = {}   -- name -> { types = { ... }, methods = { ... } }
local T0 = os.epoch and os.epoch("utc") / 1000 or os.clock()
local function now() return (os.epoch and os.epoch("utc") / 1000 or os.clock()) - T0 end
local function add(name, types, methods) D[name] = { types = types, methods = methods } end

local demo = { devices = D }
_G.hollowDemo = demo

-- where the pretend base is
local BASE = { x = 0, y = 64, z = 0 }
demo.base = BASE

-- Refined Storage --------------------------------------------------------------------------------
local items = {
  { "minecraft:cobblestone", "Cobblestone", 18240, true }, { "minecraft:iron_ingot", "Iron Ingot", 1250, true },
  { "minecraft:gold_ingot", "Gold Ingot", 412, true }, { "minecraft:copper_ingot", "Copper Ingot", 2210, true },
  { "minecraft:diamond", "Diamond", 86, false }, { "minecraft:emerald", "Emerald", 37, false },
  { "minecraft:redstone", "Redstone Dust", 3120, false }, { "minecraft:lapis_lazuli", "Lapis Lazuli", 640, false },
  { "minecraft:coal", "Coal", 1900, false }, { "minecraft:oak_log", "Oak Log", 980, false },
  { "minecraft:oak_planks", "Oak Planks", 2400, true }, { "minecraft:spruce_log", "Spruce Log", 512, false },
  { "minecraft:glass", "Glass", 760, true }, { "minecraft:stone_bricks", "Stone Bricks", 4096, true },
  { "minecraft:torch", "Torch", 320, true }, { "minecraft:bread", "Bread", 144, true },
  { "minecraft:cooked_beef", "Steak", 96, false }, { "minecraft:wheat", "Wheat", 512, false },
  { "minecraft:string", "String", 230, false }, { "minecraft:leather", "Leather", 88, false },
  { "minecraft:ender_pearl", "Ender Pearl", 24, false }, { "minecraft:obsidian", "Obsidian", 128, false },
  { "minecraft:quartz", "Nether Quartz", 560, false }, { "minecraft:glowstone_dust", "Glowstone Dust", 410, false },
  { "minecraft:bone_meal", "Bone Meal", 300, true }, { "minecraft:paper", "Paper", 192, true },
  { "minecraft:book", "Book", 40, true }, { "minecraft:chest", "Chest", 64, true },
  { "minecraft:hopper", "Hopper", 32, true }, { "minecraft:piston", "Piston", 48, true },
  { "create:andesite_alloy", "Andesite Alloy", 820, true }, { "create:brass_ingot", "Brass Ingot", 256, true },
  { "create:cogwheel", "Cogwheel", 144, true }, { "create:shaft", "Shaft", 210, true },
  { "mekanism:ingot_osmium", "Osmium Ingot", 760, false }, { "mekanism:ingot_steel", "Steel Ingot", 380, true },
  { "mekanism:basic_control_circuit", "Basic Control Circuit", 64, true },
  { "sgjourney:naquadah", "Naquadah", 512, true }, { "sgjourney:raw_naquadah", "Raw Naquadah", 140, false },
  { "computercraft:computer_advanced", "Advanced Computer", 6, true }, { "computercraft:wired_modem", "Wired Modem", 18, true },
}
local rsItems = {}
for _, it in ipairs(items) do
  rsItems[#rsItems + 1] = { name = it[1], displayName = it[2], amount = it[3], count = it[3], isCraftable = it[4],
    fingerprint = it[1], tags = {} }
end
local crafting = {} -- name -> { count, done }
local function rsList()
  local t = now()
  local out = {}
  for i, it in ipairs(rsItems) do
    -- a little coming and going
    local wobble = math.floor(math.sin(t / 40 + i) * math.min(20, it.amount / 50))
    local n = math.max(0, it.amount + wobble)
    local c = crafting[it.name]
    if c and t >= c.done then it.amount = it.amount + c.count; crafting[it.name] = nil end
    out[i] = { name = it.name, displayName = it.displayName, amount = n, count = n, isCraftable = it.isCraftable,
      fingerprint = it.fingerprint, tags = {} }
  end
  return out
end
local function findItem(f)
  local name = type(f) == "table" and f.name or f
  for _, it in ipairs(rsItems) do if it.name == name then return it end end
end
local function exportItem(f)
  local it = findItem(f)
  if not it then return 0 end
  local n = math.min(it.amount, (type(f) == "table" and (f.count or f.amount)) or 1)
  it.amount = it.amount - n
  return n
end
add("rsBridge_0", { "rsBridge" }, {
  listItems = rsList, getItems = rsList,
  getItem = function(f) local it = findItem(f); return it and { name = it.name, displayName = it.displayName, amount = it.amount, count = it.amount, isCraftable = it.isCraftable } end,
  getEnergyStorage = function() return math.floor(1200000 + math.sin(now() / 60) * 150000) end,
  getMaxEnergyStorage = function() return 1600000 end,
  getEnergyUsage = function() return 38 + math.floor(math.sin(now() / 7) * 6) end,
  getMaxItemDiskStorage = function() return 256000 end,
  getTotalItemStorage = function() return 256000 end,
  getUsedItemStorage = function() local n = 0; for _, it in ipairs(rsItems) do n = n + it.amount end; return n end,
  exportItem = exportItem, exportItemToPeripheral = exportItem,
  importItem = function() return 0 end, importItemFromPeripheral = function() return 0 end,
  craftItem = function(f)
    local it = findItem(f)
    if not it then return false end
    crafting[it.name] = { count = (type(f) == "table" and f.count) or 1, done = now() + 8 }
    return true
  end,
  isItemCrafting = function(f) local it = findItem(f); return it and crafting[it.name] ~= nil or false end,
  isItemCraftable = function(f) local it = findItem(f); return it and it.isCraftable or false end,
})

-- Power ------------------------------------------------------------------------------------------
-- An induction matrix that charges by day and drains at night, and an energy cube.
add("inductionPort_0", { "inductionPort" }, {
  getEnergy = function() return 4.0e11 * (0.55 + 0.3 * math.sin(now() / 120)) end,
  getMaxEnergy = function() return 4.0e11 end,
  getLastInput = function() return 2.2e6 + 4e5 * math.sin(now() / 13) end,
  getLastOutput = function() return 1.6e6 + 3e5 * math.cos(now() / 9) end,
  getEnergyFilledPercentage = function() return 0.55 + 0.3 * math.sin(now() / 120) end,
  getTransferCap = function() return 1.28e8 end,
})
add("ultimateEnergyCube_0", { "ultimateEnergyCube" }, {
  getEnergy = function() return 1.6e8 * (0.8 + 0.15 * math.sin(now() / 45)) end,
  getMaxEnergy = function() return 1.6e8 end,
})

-- Fusion reactor (Mekanism) ----------------------------------------------------------------------
local fusion = { inj = 20 }
add("fusionReactorLogicAdapter_0", { "fusionReactorLogicAdapter" }, {
  isFormed = function() return true end,
  getPlasmaTemperature = function() return 4.5e8 + 2e7 * math.sin(now() / 20) end,
  getCaseTemperature = function() return 1.2e8 + 5e6 * math.sin(now() / 25) end,
  getIgnitionTemperature = function() return 1e8 end,
  getMaxPlasmaTemperature = function(a) return a and 5e8 or 1.2e9 end,
  getMaxCasingTemperature = function(a) return a and 2.5e8 or 1.1e9 end,
  getProductionRate = function() return fusion.inj == 0 and 0 or fusion.inj / 20 * 1.2e7 end,
  getInjectionRate = function() return fusion.inj end,
  setInjectionRate = function(r) if r % 2 ~= 0 then error("Injection rate must be even", 2) end fusion.inj = r end,
  getMinInjectionRate = function() return 2 end,
  getDeuteriumFilledPercentage = function() return 0.72 end,
  getTritiumFilledPercentage = function() return 0.66 end,
  getDTFuelFilledPercentage = function() return 0.21 end,
  getWaterFilledPercentage = function() return 0.83 end,
  getSteamFilledPercentage = function() return 0.12 end,
  getHohlraum = function() return { name = "mekanismgenerators:hohlraum", count = 1 } end,
})

-- Fission reactor (Mekanism) ------------------------------------------------------------------------
-- A small simulation. Burning fuel makes heat; coolant carries it away. With too little coolant the
-- core heats up fast, and keeps heating for a while after a SCRAM (decay heat). Above 1,200 K it
-- takes damage; at 100% it melts down and is gone for a minute (then it's "rebuilt").
-- demo.coolantFailure(seconds) breaks the coolant pump for a while: the meltdown scenario.
local fis
local function fissionReset()
  fis = { active = true, burn = 8, maxBurn = 40, temp = 640, damage = 0, coolant = 0.92, heated = 0.2,
    fuel = 0.74, waste = 0.31, pumpUntil = nil, decay = 0, lostUntil = nil, t = now() }
end
fissionReset()
local function clamp(v, a, b) return math.max(a, math.min(b, v)) end
local function fsim()
  local t = now()
  local dt = math.min(2, t - fis.t)
  fis.t = t
  if fis.lostUntil then
    if t >= fis.lostUntil then fissionReset(); fis.active = false; fis.temp = 300 end
    return
  end
  if dt <= 0 then return end
  local pumpOk = not (fis.pumpUntil and t < fis.pumpUntil)
  local use = fis.active and fis.burn * 0.0004 or 0
  if pumpOk then fis.coolant = fis.coolant + (0.92 - fis.coolant) * math.min(1, 0.08 * dt)
  else fis.coolant = fis.coolant - (0.032 + use) * dt end
  fis.coolant = clamp(fis.coolant, 0, 1)
  fis.heated = clamp(fis.heated + ((pumpOk and (0.12 + fis.burn * 0.008) or 0.75) - fis.heated) * math.min(1, 0.1 * dt), 0, 1)
  -- heat: from burning, or decay heat for a while after a SCRAM
  local heat = fis.active and fis.burn * 70 or fis.decay
  fis.decay = math.max(0, fis.decay * (1 - 0.08 * dt))
  local cooling = math.max(0.2, math.min(1, fis.coolant / 0.3))
  local target = 300 + heat / cooling
  fis.temp = fis.temp + (target - fis.temp) * math.min(1, dt * 0.12)
  -- damage above 1,200 K; it heals slowly once it's cool
  if fis.temp > 1200 then fis.damage = fis.damage + (fis.temp - 1200) * 0.02 * dt
  elseif fis.temp < 1000 then fis.damage = math.max(0, fis.damage - 0.05 * dt) end
  if fis.damage >= 100 then fis.lostUntil = t + 60; fis.active = false; return end
  if fis.active then
    fis.fuel = fis.fuel - fis.burn * 0.00002 * dt
    fis.waste = fis.waste + fis.burn * 0.00002 * dt
  end
  if fis.fuel < 0.3 then fis.fuel = 0.8 end
  if fis.waste > 0.6 then fis.waste = 0.3 end
end
local function fcall(f) return function(...) fsim(); if fis.lostUntil then error("The reactor isn't formed", 2) end return f(...) end end
add("fissionReactorLogicAdapter_0", { "fissionReactorLogicAdapter" }, {
  isFormed = function() fsim(); return fis.lostUntil == nil end,
  getStatus = fcall(function() return fis.active end),
  activate = fcall(function()
    if fis.active then error("Reactor is already active", 2) end
    if fis.damage >= 100 then error("Reactor is damaged", 2) end
    fis.active = true
  end),
  scram = fcall(function()
    if not fis.active then error("Reactor is already disabled", 2) end
    fis.active = false
    fis.decay = fis.burn * 70 * 0.5
  end),
  getTemperature = fcall(function() return fis.temp end),
  getDamagePercent = fcall(function() return math.floor(fis.damage * 100) / 100 end),
  getCoolantFilledPercentage = fcall(function() return fis.coolant end),
  getHeatedCoolantFilledPercentage = fcall(function() return fis.heated end),
  getFuelFilledPercentage = fcall(function() return fis.fuel end),
  getWasteFilledPercentage = fcall(function() return fis.waste end),
  getBurnRate = fcall(function() return fis.burn end),
  setBurnRate = fcall(function(r)
    r = tonumber(r)
    if not r or r < 0 or r > fis.maxBurn then error("Burn rate must be between 0 and " .. fis.maxBurn, 2) end
    fis.burn = r
  end),
  getActualBurnRate = fcall(function() return fis.active and fis.burn or 0 end),
  getMaxBurnRate = fcall(function() return fis.maxBurn end),
  getHeatingRate = fcall(function() return fis.active and fis.burn * 20000 or 0 end),
  getEnvironmentalLoss = fcall(function() return 0.02 end),
  getHeatCapacity = fcall(function() return 1.8e6 end),
  getBoilEfficiency = fcall(function() return 1 end),
  isForceDisabled = fcall(function() return false end),
  getCoolant = fcall(function() return { name = "minecraft:water", amount = math.floor(fis.coolant * 64000) } end),
  getHeatedCoolant = fcall(function() return { name = "mekanism:steam", amount = math.floor(fis.heated * 640000) } end),
  getFuel = fcall(function() return { name = "mekanism:fissile_fuel", amount = math.floor(fis.fuel * 8000) } end),
  getWaste = fcall(function() return { name = "mekanism:nuclear_waste", amount = math.floor(fis.waste * 8000) } end),
})
function demo.coolantFailure(seconds) fsim(); fis.pumpUntil = now() + (seconds or 45) end
function demo.fission() fsim(); return fis end

-- People moving around the base ------------------------------------------------------------------
-- Positions repeat every few minutes. "you" is whoever is signed in to HollowOS.
local youName, youAt = nil, -100
local function you()
  if now() - youAt > 30 then
    youAt = now()
    local f = fs.open("/hollow/data/config", "r")
    if f then
      local ok, cfg = pcall(textutils.unserialize, f.readAll())
      f.close()
      if ok and type(cfg) == "table" and type(cfg.user) == "string" then youName = cfg.user end
    end
  end
  return youName or "You"
end
local function people()
  local t = now()
  return {
    { name = you(), x = BASE.x + 3, y = 64, z = BASE.z + 2, kind = "PLAYER", type = "minecraft:player" },
    { name = "Steve", x = BASE.x + math.cos(t / 30) * 40, y = 66, z = BASE.z + math.sin(t / 30) * 40, kind = "PLAYER", type = "minecraft:player" },
    { name = "Alex", x = BASE.x + 140 - (t * 0.6) % 120, y = 70, z = BASE.z - 70, kind = "PLAYER", type = "minecraft:player" },
    { id = "z1", x = BASE.x - 55 + math.sin(t / 11) * 6, y = 63, z = BASE.z + 30, kind = "HOSTILE", type = "entity.minecraft.zombie" },
    { id = "z2", x = BASE.x - 48, y = 63, z = BASE.z + 38 + math.cos(t / 9) * 5, kind = "HOSTILE", type = "entity.minecraft.skeleton" },
    { id = "z3", x = BASE.x + 70 + math.cos(t / 14) * 8, y = 62, z = BASE.z + 60, kind = "HOSTILE", type = "entity.minecraft.creeper" },
    { id = "a1", x = BASE.x + 25 + math.sin(t / 17) * 4, y = 64, z = BASE.z - 35, kind = "ANIMAL", type = "entity.minecraft.cow" },
    { id = "a2", x = BASE.x + 31, y = 64, z = BASE.z - 30 + math.sin(t / 13) * 3, kind = "ANIMAL", type = "entity.minecraft.sheep" },
    { id = "s1", x = BASE.x - 110 + (t * 1.5) % 220, y = 90, z = BASE.z - 95, kind = "VS2", type = "valkyrienskies:ship" },
  }
end
demo.people = people

add("playerDetector_0", { "playerDetector" }, {
  getOnlinePlayers = function() local t = {}; for _, p in ipairs(people()) do if p.kind == "PLAYER" then t[#t + 1] = p.name end end; return t end,
  getPlayerPos = function(n)
    for _, p in ipairs(people()) do
      if p.name == n then return { x = p.x, y = p.y, z = p.z, dimension = "minecraft:overworld", health = 20, maxHealth = 20, yaw = 0, pitch = 0 } end
    end
  end,
  getPlayer = function(n)
    for _, p in ipairs(people()) do
      if p.name == n then return { x = p.x, y = p.y, z = p.z, dimension = "minecraft:overworld", health = 20, maxHealth = 20 } end
    end
  end,
  getPlayersInRange = function(r)
    local t = {}
    for _, p in ipairs(people()) do
      if p.kind == "PLAYER" and math.abs(p.x - BASE.x) <= r and math.abs(p.z - BASE.z) <= r then t[#t + 1] = p.name end
    end
    return t
  end,
  isPlayerInRange = function(r, n)
    for _, p in ipairs(people()) do if p.name == n then return math.abs(p.x - BASE.x) <= r and math.abs(p.z - BASE.z) <= r end end
    return false
  end,
})

-- Radar (Create: Radars) -------------------------------------------------------------------------
add("radar_bearing_0", { "radar_bearing", "create_radar:radar_bearing" }, {
  getTracks = function()
    local out = {}
    for i, p in ipairs(people()) do
      if p.name ~= you() then
        out[#out + 1] = { id = p.id or ("p" .. i), category = p.kind, entityType = p.type,
          position = { x = p.x, y = p.y, z = p.z }, velocity = { x = 0.05, y = 0, z = 0.03 }, scannedTime = 0 }
      end
    end
    return out
  end,
  getRange = function() return 160 end,
  getPosition = function() return { x = BASE.x, y = BASE.y, z = BASE.z } end,
  getRotation = function() return (now() * 40) % 360 end,
  getRotationSpeed = function() return 8 end,
  getDishCount = function() return 8 end,
})

-- MineColonies ------------------------------------------------------------------------------------
local function citizen(id, n, job, state, hp, food)
  return { id = id, name = n, state = state, isIdle = state == "Idle", isAsleep = state == "Sleeping",
    health = hp, maxHealth = 20, saturation = food, betterFood = food < 3,
    work = job and { name = job, job = "com.minecolonies.job." .. job:lower() } or nil,
    location = { x = BASE.x + id * 7, y = 64, z = BASE.z - 300 + id * 3 } }
end
add("colonyIntegrator_0", { "colonyIntegrator" }, {
  isInColony = function() return true end, getColonyName = function() return "Moonhaven" end,
  getColonyID = function() return 1 end, getColonyStyle = function() return "medievaloak" end,
  isActive = function() return true end, getHappiness = function() return 7.6 + math.sin(now() / 200) end,
  amountOfCitizens = function() return 9 end, maxOfCitizens = function() return 12 end,
  amountOfGraves = function() return 0 end, amountOfConstructionSites = function() return 2 end,
  isUnderAttack = function() return false end, isUnderRaid = function() return false end,
  getLocation = function() return { x = BASE.x, y = 64, z = BASE.z - 300 } end,
  getCitizens = function()
    local night = math.floor(now() / 90) % 4 == 3
    return {
      citizen(1, "Ada Fletcher", "Builder", "Working", 20, 10), citizen(2, "Bram Stone", "Miner", night and "Sleeping" or "Working", 18, 8),
      citizen(3, "Cora Wheat", "Farmer", night and "Sleeping" or "Working", 20, 6), citizen(4, "Dov Archer", "Guard", "Working", 20, 9),
      citizen(5, "Elin Marsh", "Fisherman", "Working", 20, 7), citizen(6, "Finn Hale", "Lumberjack", "Working", 15, 4),
      citizen(7, "Greta Flint", "Smelter", "Working", 20, 8), citizen(8, "Hugo Reed", "Cook", "Working", 20, 10),
      citizen(9, "Iris Vale", nil, "Idle", 12, 2),
    }
  end,
  getBuildings = function() return {
    { name = "Town Hall", type = "townhall", level = 3, maxLevel = 5, built = true, isWorkingOn = false },
    { name = "Builder's Hut", type = "builder", level = 2, maxLevel = 5, built = true, isWorkingOn = false },
    { name = "Mine", type = "miner", level = 2, maxLevel = 5, built = true, isWorkingOn = false },
    { name = "Farm", type = "farmer", level = 1, maxLevel = 5, built = true, isWorkingOn = true },
    { name = "Guard Tower", type = "guardtower", level = 1, maxLevel = 5, built = true, isWorkingOn = false },
    { name = "Restaurant", type = "cook", level = 0, maxLevel = 5, built = false, isWorkingOn = false },
  } end,
  getWorkOrders = function() return {
    { id = 7, buildingName = "Farm", targetLevel = 2, isClaimed = true, workOrderType = "UPGRADE" },
    { id = 8, buildingName = "Restaurant", targetLevel = 1, isClaimed = false, workOrderType = "BUILD" } } end,
  getRequests = function() return {
    { id = "r1", name = "16 Iron Ingot", count = 16, target = "Builder Ada Fletcher", state = "IN_PROGRESS",
      items = { { name = "minecraft:iron_ingot", displayName = "Iron Ingot", count = 16 } } },
    { id = "r2", name = "64 Oak Planks", count = 64, target = "Builder Ada Fletcher", state = "IN_PROGRESS",
      items = { { name = "minecraft:oak_planks", displayName = "Oak Planks", count = 64 } } },
    { id = "r3", name = "3 Bread", count = 3, target = "Iris Vale", state = "IN_PROGRESS",
      items = { { name = "minecraft:bread", displayName = "Bread", count = 3 } } } } end,
  getVisitors = function() return { { name = "Wandering Trader Jo", id = 40 } } end,
})

-- Environment detector -----------------------------------------------------------------------------
add("environmentDetector_0", { "environmentDetector" }, {
  isRaining = function() return math.floor(now() / 300) % 3 == 1 end, isThunder = function() return false end,
  isSunny = function() return math.floor(now() / 300) % 3 ~= 1 end,
  getMoonId = function() return 4 end, getMoonName = function() return "full_moon" end,
  getBiome = function() return "minecraft:forest" end, getDimension = function() return "minecraft:overworld" end,
  getSkyLightLevel = function() return 12 end, getBlockLightLevel = function() return 0 end,
  isSlimeChunk = function() return false end, canSleepHere = function() return false end,
  getTime = function() return os.time() end, getDayTime = function() return os.time() * 1000 end,
})

-- Cameras (Hollow Cameras) -----------------------------------------------------------------------
-- Each draws a simple scene from its yaw, pitch and zoom.
local function camera(name, label, scene)
  local st = { name = label, yaw = 0, pitch = 0, zoom = 1 }
  local function frame(w, h)
    w, h = math.max(1, math.min(tonumber(w) or 51, 164)), math.max(1, math.min(tonumber(h) or 19, 81))
    local rows = {}
    local t = now()
    local horizon = math.floor(h * (0.45 + st.pitch / 120))
    for y = 1, h do
      local r = {}
      for x = 1, w do
        local wx = (x - w / 2) * (60 / w) / st.zoom + st.yaw * 0.8
        local fy = (y - horizon) / h
        local c
        if scene == "outside" then
          if y <= horizon then c = y < h * 0.12 and "0" or "3"
            if math.abs(wx - 12) < 7 and y > horizon - h * 0.3 then c = "c" end
            if math.abs(wx - 12) < 8 and y == math.floor(horizon - h * 0.3) then c = "e" end
            if math.abs(wx + 25) < 5 and y > horizon - h * 0.25 then c = (x + y) % 3 == 0 and "5" or "d" end
          else c = (fy > 0.15 and (x + y * 2) % 9 == 0) and "d" or "5" end
          if math.abs(wx + 8) < 6 and y > horizon and y < horizon + h * 0.12 then c = "9" end
          local px = -2 + math.sin(t / 6) * 10
          if math.abs(wx - px) < 1.2 and y > horizon - h * 0.12 and y <= horizon + 1 then c = "e" end
        elseif scene == "gate" then
          c = y <= horizon - h * 0.35 and "7" or (y > horizon + h * 0.2 and "8" or "7")
          local dx, dy = wx / 1.0, (y - horizon) / h * 60
          local d = math.sqrt(dx * dx + dy * dy)
          if d < 18 and d > 15 then c = "8" end
          if d <= 15 then
            local open = math.floor(t / 20) % 3 == 1
            c = open and (((x + y + math.floor(t * 4)) % 5 == 0) and "0" or "3") or "7"
          end
          if d < 18 and d > 15 and math.floor(math.deg(math.atan2 and math.atan2(dy, dx) or math.atan(dy, dx)) / 40) % 2 == 0 then c = "1" end
        else -- vault
          c = y > horizon + h * 0.2 and "c" or "8"
          if (math.floor(wx / 6) % 2 == 0) and y > horizon - h * 0.2 and y < horizon + h * 0.2 then c = "c" end
          if math.abs(wx) < 3 and y > horizon - h * 0.25 and y < horizon + h * 0.2 then c = "4" end
        end
        r[x] = c
      end
      rows[y] = table.concat(r)
    end
    return rows
  end
  add(name, { "hollow_camera" }, {
    getFrame = frame,
    getEntities = function()
      if scene == "outside" then
        return { { name = "Steve", type = "minecraft:player", kind = "player", distance = 9.5, x = 2, y = 0, z = 9 },
          { name = "Cow", type = "minecraft:cow", kind = "passive", distance = 21, x = -10, y = 0, z = 18 } }
      elseif scene == "gate" then return { { name = you(), type = "minecraft:player", kind = "player", distance = 6, x = 0, y = 0, z = 6 } }
      end
      return {}
    end,
    getInfo = function() return { id = "demo-" .. name, name = st.name, facing = "north", yaw = st.yaw, pitch = st.pitch, zoom = st.zoom, fov = 70, range = 48 } end,
    getId = function() return "demo-" .. name end,
    getName = function() return st.name end,
    setName = function(n) st.name = tostring(n) end,
    getRotation = function() return st.yaw, st.pitch, st.zoom end,
    setRotation = function(y, p) st.yaw = math.max(-80, math.min(80, y)); st.pitch = math.max(-60, math.min(60, p)); return st.yaw, st.pitch end,
    setZoom = function(z) st.zoom = math.max(1, math.min(4, z)); return st.zoom end,
    getFacing = function() return "north" end,
  })
end
camera("hollow_camera_0", "Front gate", "outside")
camera("hollow_camera_1", "Gate room", "gate")
camera("hollow_camera_2", "Vault", "vault")

-- Security: Redstone Relays with SecurityCraft-style sensors and outputs ----------------------------
-- demo.trip(relay, side, seconds) turns a sensor's input on for a while (the Demo service does it).
local relayIn, relayOut = {}, {}
local function relay(name)
  relayIn[name], relayOut[name] = {}, {}
  local function on(side) local u = relayIn[name][side]; return u ~= nil and now() < u end
  add(name, { "redstone_relay" }, {
    getInput = function(side) return on(side) end,
    getAnalogInput = function(side) return on(side) and 15 or 0 end,
    getAnalogueInput = function(side) return on(side) and 15 or 0 end,
    getOutput = function(side) return relayOut[name][side] == true end,
    setOutput = function(side, v) relayOut[name][side] = v and true or false end,
    getAnalogOutput = function(side) return relayOut[name][side] and 15 or 0 end,
    setAnalogOutput = function(side, v) relayOut[name][side] = (tonumber(v) or 0) > 0 end,
    getBundledInput = function() return 0 end, getBundledOutput = function() return 0 end,
    setBundledOutput = function() end, testBundledInput = function() return false end,
  })
end
relay("redstone_relay_0")   -- the front of the base
relay("redstone_relay_1")   -- the vault
function demo.trip(name, side, seconds)
  if relayIn[name] then relayIn[name][side] = now() + (seconds or 3) end
end
demo.relayOut = relayOut

-- A speaker, so the lockdown siren has something to play on (it makes no sound here)
add("speaker_0", { "speaker" }, {
  playNote = function() return true end, playSound = function() return true end,
  playAudio = function() return true end, stop = function() end,
})

-- The peripheral API, with the pretend devices added -----------------------------------------------
local function nameOf(p)
  if type(p) == "table" then local mt = getmetatable(p); return mt and mt.name end
  return p
end
peripheral.getNames = function()
  local t = native.getNames()
  local fake = {}
  for n in pairs(D) do fake[#fake + 1] = n end
  table.sort(fake)
  for _, n in ipairs(fake) do t[#t + 1] = n end
  return t
end
peripheral.isPresent = function(n) return D[n] ~= nil or native.isPresent(n) end
peripheral.getType = function(p)
  local n = nameOf(p)
  if D[n] then return table.unpack(D[n].types) end
  return native.getType(p)
end
peripheral.hasType = function(p, ty)
  local n = nameOf(p)
  if D[n] then for _, t in ipairs(D[n].types) do if t == ty then return true end end return false end
  return native.hasType(p, ty)
end
peripheral.getMethods = function(n)
  if D[n] then local t = {}; for k in pairs(D[n].methods) do t[#t + 1] = k end; table.sort(t); return t end
  return native.getMethods(n)
end
peripheral.call = function(n, m, ...)
  if D[n] then
    local f = D[n].methods[m]
    if not f then error("No such method " .. tostring(m), 2) end
    return f(...)
  end
  return native.call(n, m, ...)
end
peripheral.wrap = function(n)
  if D[n] then
    local t = {}
    for k, f in pairs(D[n].methods) do t[k] = f end
    return setmetatable(t, { __name = "peripheral", name = n, type = D[n].types[1], types = D[n].types })
  end
  return native.wrap(n)
end
peripheral.getName = function(p)
  local mt = type(p) == "table" and getmetatable(p)
  if mt and mt.name and D[mt.name] then return mt.name end
  return native.getName(p)
end
peripheral.find = function(ty, filter)
  local out = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.hasType(n, ty) then
      local w = peripheral.wrap(n)
      if w and (not filter or filter(n, w)) then out[#out + 1] = w end
    end
  end
  return table.unpack(out)
end

return demo
