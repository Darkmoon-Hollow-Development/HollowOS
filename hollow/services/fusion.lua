-- HollowOS service: watches a Mekanism Fusion Reactor through a Fusion Reactor Logic Adapter
-- (peripheral "fusionReactorLogicAdapter"; a Fusion Reactor Port also works).
-- Mekanism reports energy in joules; HollowOS shows FE (1 FE = 2.5 J, Mekanism's default).
-- Safety: if the casing gets too hot, the injection rate is set to 0 (SCRAM) so the reaction dies down.

local cfg = hollow.config
local POLL = 1
local J_PER_FE = 2.5

cfg.fusion = cfg.fusion or {}
local fc = cfg.fusion
if fc.autoScram == nil then fc.autoScram = true end
fc.scramAt = fc.scramAt or 90        -- % of the maximum casing temperature
fc.lowFuelAt = fc.lowFuelAt or 10    -- % fuel left before a warning

local fr = {
  name = nil, err = nil,
  formed = false, ignited = false, cooled = false,
  plasma = 0, case = 0, ignitionTemp = nil, maxPlasma = nil, maxCase = nil,
  production = 0, injection = 0, minInjection = 0,
  deuterium = 0, tritium = 0, fuel = 0, water = 0, steam = 0,  -- fill fractions 0..1
  hohlraum = false, scrammed = false, history = {},
}
hollow.fusion = fr

local function find()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "fusionReactorLogicAdapter" then return n end
  end
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "fusionReactorPort" then return n end
  end
end

local function call(m, ...)
  local ok, v = pcall(peripheral.call, fr.name, m, ...)
  if ok then return v end
  return nil
end

local function log(text, kind)
  if hollow.security then hollow.security.addLog(text, kind) end
end

-- Stops feeding fuel so the reaction dies down. Returns true if it worked.
function fr.scram(why)
  if not fr.name then return false end
  local ok = pcall(peripheral.call, fr.name, "setInjectionRate", 0)
  if ok then
    fr.injection = 0
    fr.scrammed = true
    log("FUSION SCRAM: " .. (why or "manual"), "alert")
    hollow.notify("Fusion SCRAM: " .. (why or "manual"), 5)
    os.queueEvent("hollow_fusion")
  end
  return ok
end

-- rate must be even, 0..98 (Mekanism's limits)
function fr.setInjection(rate)
  if not fr.name then return false, "No reactor" end
  rate = math.max(0, math.min(98, math.floor(rate / 2) * 2))
  local ok, err = pcall(peripheral.call, fr.name, "setInjectionRate", rate)
  if ok then
    fr.injection = rate
    if rate > 0 then fr.scrammed = false end
    os.queueEvent("hollow_fusion")
    return true
  end
  return false, tostring(err)
end

local warned = {}
local function warnOnce(key, cond, text, kind)
  if cond and not warned[key] then
    warned[key] = true
    hollow.notify(text, 4)
    log(text, kind or "info")
  elseif not cond then
    warned[key] = nil
  end
end

local function refresh()
  fr.name = find()
  if not fr.name then
    fr.err, fr.formed = "No Fusion Reactor Logic Adapter attached", false
    os.queueEvent("hollow_fusion")
    return
  end
  fr.formed = call("isFormed") ~= false
  if not fr.formed then
    fr.err = "The reactor isn't formed"
    os.queueEvent("hollow_fusion")
    return
  end
  fr.err = nil
  fr.water = call("getWaterFilledPercentage") or 0
  fr.cooled = fr.water > 0
  fr.plasma = call("getPlasmaTemperature") or 0
  fr.case = call("getCaseTemperature") or 0
  fr.ignitionTemp = call("getIgnitionTemperature", fr.cooled)
  fr.maxPlasma = call("getMaxPlasmaTemperature", fr.cooled)
  fr.maxCase = call("getMaxCasingTemperature", fr.cooled)
  fr.production = (tonumber(call("getProductionRate")) or 0) / J_PER_FE
  fr.injection = call("getInjectionRate") or 0
  fr.minInjection = call("getMinInjectionRate", fr.cooled) or 0
  fr.deuterium = call("getDeuteriumFilledPercentage") or 0
  fr.tritium = call("getTritiumFilledPercentage") or 0
  fr.fuel = call("getDTFuelFilledPercentage") or 0
  fr.steam = call("getSteamFilledPercentage") or 0
  local h = call("getHohlraum")
  fr.hohlraum = type(h) == "table" and (h.count or 0) > 0
  local wasIgnited = fr.ignited
  fr.ignited = fr.production > 0 or (fr.ignitionTemp and fr.plasma >= fr.ignitionTemp) or false

  -- production history for the graph (last 60 readings)
  table.insert(fr.history, fr.production)
  while #fr.history > 60 do table.remove(fr.history, 1) end

  if fr.ignited and not wasIgnited then log("Fusion reactor ignited", "ok") end
  if wasIgnited and not fr.ignited then log("Fusion reaction stopped", "info") end

  -- safety
  local caseFrac = (fr.maxCase and fr.maxCase > 0) and fr.case / fr.maxCase or 0
  if fc.autoScram and fr.injection > 0 and caseFrac * 100 >= fc.scramAt then
    fr.scram(string.format("casing at %d%% of max", math.floor(caseFrac * 100)))
  end
  warnOnce("hot", caseFrac >= 0.75, "Fusion casing hot: " .. math.floor(caseFrac * 100) .. "% of max", "alert")
  local fuelLow = fr.ignited and math.min(fr.deuterium, fr.tritium) * 100 < fc.lowFuelAt
  warnOnce("fuel", fuelLow, "Fusion fuel low", "info")
  warnOnce("steam", fr.cooled and fr.steam > 0.95, "Fusion steam tank full: steam isn't being taken out", "info")
  os.queueEvent("hollow_fusion")
end

refresh()
local timer = os.startTimer(POLL)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    refresh()
    timer = os.startTimer(POLL)
  elseif e == "peripheral" or e == "peripheral_detach" then
    refresh()
  end
end
