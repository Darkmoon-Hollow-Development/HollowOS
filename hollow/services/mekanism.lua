-- HollowOS service: more Mekanism multiblocks and machines.
--   Thermoelectric Boilers (boilerValve): temperature, boil rate, water, steam and coolant tanks.
--   Supercritical Phase Shifters (spsPort): polonium in, antimatter out, process rate.
--   Digital Miners (digitalMiner): running or not, blocks left to mine, radius and height range,
--     energy; start, stop and reset.
-- Several valves or ports on one multiblock count once. Anything a version of Mekanism doesn't
-- have is just left out.

local POLL = 1
local J_PER_FE = 2.5
local cfg = hollow.config
cfg.mek = cfg.mek or {}
local mc = cfg.mek
mc.names = mc.names or {}   -- peripheral name -> name you gave it

local mk = { boilers = {}, sps = {}, miners = {} }
hollow.mek = mk

local function call(name, m, ...)
  local ok, v = pcall(peripheral.call, name, m, ...)
  if ok then return v end
  return nil
end
local function num(name, m, ...) local v = call(name, m, ...); return tonumber(v) end

local function log(text, kind)
  if hollow.security then pcall(hollow.security.addLog, text, kind) end
end
local warned = {}
local function warnOnce(key, cond, text, kind)
  if cond and not warned[key] then
    warned[key] = true
    hollow.notify(text, 5)
    log(text, kind or "info")
  elseif not cond then
    warned[key] = nil
  end
end

function mk.rename(name, label)
  mc.names[name] = (label and label ~= "") and label or nil
  hollow.saveConfig()
  os.queueEvent("hollow_mek")
end

local function names(ty)
  local out = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == ty then out[#out + 1] = n end
  end
  table.sort(out)
  return out
end

-- give each one a name: what you called it, or "Boiler 2"
local function label(list, base)
  for i, x in ipairs(list) do
    x.label = mc.names[x.name] or (#list == 1 and base or (base .. " " .. i))
  end
end

local function boilers()
  local out, seen = {}, {}
  for _, n in ipairs(names("boilerValve")) do
    local b = { name = n, formed = call(n, "isFormed") ~= false }
    if b.formed then
      b.temp = num(n, "getTemperature") or 0
      b.boil = num(n, "getBoilRate") or 0
      b.maxBoil = num(n, "getMaxBoilRate") or 0
      b.capacity = num(n, "getBoilCapacity")
      b.water = num(n, "getWaterFilledPercentage") or 0
      b.steam = num(n, "getSteamFilledPercentage") or 0
      b.heated = num(n, "getHeatedCoolantFilledPercentage")
      b.cooled = num(n, "getCooledCoolantFilledPercentage")
      b.superheaters = num(n, "getSuperheaters")
      b.loss = num(n, "getEnvironmentalLoss")
      local key = table.concat({ tostring(call(n, "getLength")), tostring(call(n, "getHeight")), tostring(b.superheaters), string.format("%.3f", b.temp) }, "/")
      if seen[key] then b = nil else seen[key] = true end
    end
    if b then out[#out + 1] = b end
  end
  label(out, "Boiler")
  for _, b in ipairs(out) do
    if b.formed then
      warnOnce(b.name .. "water", b.boil > 0 and b.water < 0.1, b.label .. ": water nearly gone (" .. math.floor(b.water * 100) .. "%), it will stop making steam", "alert")
      warnOnce(b.name .. "steam", b.steam > 0.95, b.label .. ": steam tank full, nothing is taking the steam", "info")
    end
  end
  return out
end

local function sps()
  local out, seen = {}, {}
  for _, n in ipairs(names("spsPort")) do
    local s = { name = n, formed = call(n, "isFormed") ~= false }
    if s.formed then
      s.rate = num(n, "getProcessRate") or 0
      s.input = num(n, "getInputFilledPercentage") or 0
      s.output = num(n, "getOutputFilledPercentage") or 0
      local o = call(n, "getOutput")
      s.antimatter = type(o) == "table" and tonumber(o.amount) or nil
      s.outputCap = num(n, "getOutputCapacity")
      s.coils = num(n, "getCoils")
      local key = table.concat({ tostring(s.coils), string.format("%.4f", s.input), string.format("%.4f", s.output) }, "/")
      if seen[key] then s = nil else seen[key] = true end
    end
    if s then out[#out + 1] = s end
  end
  label(out, "SPS")
  for _, s in ipairs(out) do
    if s.formed then
      warnOnce(s.name .. "in", s.input < 0.01 and s.rate == 0, s.label .. ": out of polonium", "info")
      warnOnce(s.name .. "out", s.output > 0.95, s.label .. ": antimatter tank full", "info")
    end
  end
  return out
end

local wasRunning = {}
local function miners()
  local out = {}
  for _, n in ipairs(names("digitalMiner")) do
    local m = { name = n }
    m.running = call(n, "isRunning") == true
    m.toMine = num(n, "getToMine") or 0
    m.radius = num(n, "getRadius")
    m.minY, m.maxY = num(n, "getMinY"), num(n, "getMaxY")
    m.energy = num(n, "getEnergyFilledPercentage") or 0
    m.usage = num(n, "getEnergyUsage")
    if m.usage then m.usage = m.usage / J_PER_FE end
    m.silk = call(n, "getSilkTouch")
    m.state = call(n, "getState")
    out[#out + 1] = m
  end
  label(out, "Digital Miner")
  for _, m in ipairs(out) do
    if wasRunning[m.name] and not m.running and m.toMine == 0 then
      hollow.notify(m.label .. " has finished mining", 6)
      log(m.label .. " has finished mining", "ok")
    end
    warnOnce(m.name .. "power", m.running and m.energy < 0.05, m.label .. ": out of power", "info")
    wasRunning[m.name] = m.running
  end
  return out
end

-- Digital Miner controls (start, stop, reset, setRadius, setMinY, setMaxY, setSilkTouch)
function mk.minerDo(m, method, ...)
  local ok, err = pcall(peripheral.call, m.name, method, ...)
  os.queueEvent("hollow_mek_poll")
  return ok, err
end

local function refresh()
  mk.boilers, mk.sps, mk.miners = boilers(), sps(), miners()
  os.queueEvent("hollow_mek")
end

refresh()
local timer = os.startTimer(POLL)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    pcall(refresh)
    timer = os.startTimer(POLL)
  elseif e == "peripheral" or e == "peripheral_detach" or e == "hollow_mek_poll" then
    pcall(refresh)
  end
end
