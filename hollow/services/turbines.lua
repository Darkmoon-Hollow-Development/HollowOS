-- HollowOS service: watches Mekanism Industrial Turbines through their Turbine Valves
-- (peripheral "turbineValve"). One entry per turbine, however many valves it has.
-- Mekanism reports energy in joules; HollowOS shows FE (1 FE = 2.5 J, Mekanism's default).

local POLL = 1
local J_PER_FE = 2.5

local tb = { list = {}, production = 0, maxProduction = 0 }
hollow.turbines = tb

local DUMPING = { "IDLE", "DUMPING_EXCESS", "DUMPING" }
tb.DUMPING_NAMES = { IDLE = "Keep steam", DUMPING_EXCESS = "Dump extra steam", DUMPING = "Dump all steam" }

local function log(text, kind)
  if hollow.security then pcall(hollow.security.addLog, text, kind) end
end

local function valves()
  local out = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "turbineValve" then out[#out + 1] = n end
  end
  table.sort(out)
  return out
end

local function call(name, m, ...)
  local ok, v = pcall(peripheral.call, name, m, ...)
  if ok then return v end
  return nil
end

local labels = {}  -- valve name -> "Turbine 1", ... (stable while they stay connected)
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

-- Sets what the turbine does with steam it can't use: "IDLE", "DUMPING_EXCESS" or "DUMPING"
function tb.setDumping(t, mode)
  local ok, err = pcall(peripheral.call, t.name, "setDumpingMode", mode)
  if ok then t.dumping = mode; os.queueEvent("hollow_turbines") end
  return ok, err
end
function tb.nextDumping(mode)
  for i, m in ipairs(DUMPING) do if m == mode then return DUMPING[i % #DUMPING + 1] end end
  return DUMPING[1]
end

local function refresh()
  local list, total, totalMax = {}, 0, 0
  local seen = {}
  for _, n in ipairs(valves()) do
    -- several valves on one turbine report the same thing; keep one per turbine (by its size and
    -- blade count, plus the energy it holds, which only matches for the same turbine)
    local formed = call(n, "isFormed") ~= false
    local t = { name = n, formed = formed }
    if formed then
      t.energy = (tonumber(call(n, "getEnergy")) or 0) / J_PER_FE
      t.maxEnergy = (tonumber(call(n, "getMaxEnergy")) or 0) / J_PER_FE
      t.production = (tonumber(call(n, "getProductionRate")) or 0) / J_PER_FE
      t.maxProduction = (tonumber(call(n, "getMaxProduction")) or 0) / J_PER_FE
      t.flow = tonumber(call(n, "getFlowRate")) or 0
      t.maxFlow = tonumber(call(n, "getMaxFlowRate")) or 0
      t.steam = tonumber(call(n, "getSteamFilledPercentage")) or 0
      t.steamIn = tonumber(call(n, "getLastSteamInputRate")) or 0
      t.dumping = call(n, "getDumpingMode") or "IDLE"
      t.blades = tonumber(call(n, "getBlades")) or 0
      t.coils = tonumber(call(n, "getCoils")) or 0
      t.vents = tonumber(call(n, "getVents")) or 0
      t.condensers = tonumber(call(n, "getCondensers")) or 0
      local key = table.concat({ tostring(call(n, "getLength")), tostring(call(n, "getHeight")), t.blades, t.coils, math.floor(t.energy) }, "/")
      if seen[key] then t = nil else seen[key] = true end
    end
    if t then
      list[#list + 1] = t
      if t.formed then total = total + t.production; totalMax = totalMax + t.maxProduction end
    end
  end
  -- names: Turbine 1, 2, ... in the order they were found, kept while connected
  local used = {}
  for _, t in ipairs(list) do if labels[t.name] then used[labels[t.name]] = true end end
  local k = 1
  for _, t in ipairs(list) do
    if not labels[t.name] then
      while used["Turbine " .. k] do k = k + 1 end
      labels[t.name] = "Turbine " .. k
      used[labels[t.name]] = true
    end
    t.label = #list == 1 and "Turbine" or labels[t.name]
    t.spinning = (t.production or 0) > 0
    if t.formed then
      warnOnce(t.name .. "steam", t.steam > 0.95 and t.dumping == "IDLE", t.label .. ": steam tank full, the steam has nowhere to go", "alert")
      warnOnce(t.name .. "full", t.maxEnergy > 0 and t.energy >= t.maxEnergy * 0.99 and t.steamIn > 0,
        t.label .. ": energy buffer full, so it has stopped making power: take power out", "info")
    end
  end
  tb.list, tb.production, tb.maxProduction = list, total, totalMax
  os.queueEvent("hollow_turbines")
end

refresh()
local timer = os.startTimer(POLL)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    pcall(refresh)
    timer = os.startTimer(POLL)
  elseif e == "peripheral" or e == "peripheral_detach" then
    pcall(refresh)
  end
end
