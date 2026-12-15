-- HollowOS service: every energy storage the computer can see.
--   Any Forge-energy block (batteries, cells, capacitors): CC: Tweaked's getEnergy / getEnergyCapacity, in FE.
--   Mekanism (induction matrix port, energy cubes...): getEnergy / getMaxEnergy, in joules (2.5 J = 1 FE),
--     plus getLastInput / getLastOutput on the induction matrix.
-- Rates are worked out from how the stored energy changes between readings.

local POLL = 2
local J_PER_FE = 2.5
local SKIP = { fusionReactorLogicAdapter = true, fusionReactorPort = true, fissionReactorLogicAdapter = true, fissionReactorPort = true, turbineValve = true, boilerValve = true, spsPort = true, digitalMiner = true, rsBridge = true, rs_bridge = true }

local pw = {
  devices = {},   -- sorted list: { name, type, stored, capacity, rate (FE/t), input, output }
  stored = 0, capacity = 0, rate = 0,
  updated = nil,
  history = {},   -- one sample every 10 s for the last hour: { stored, capacity, rate }
}
local lastSample = 0
hollow.power = pw
local prev = {} -- name -> { stored, clock }

local function has(methods, m) for _, x in ipairs(methods) do if x == m then return true end end end

local function nice(name, ty)
  if ty and ty ~= "" and not name:find(ty, 1, true) then
    local t = ty:match(":(.+)$") or ty
    t = t:gsub("_", " "):gsub("(%l)(%u)", "%1 %2")
    return t:sub(1, 1):upper() .. t:sub(2) .. " (" .. name .. ")"
  end
  local t = name:gsub("_%d+$", ""):gsub("_", " "):gsub("(%l)(%u)", "%1 %2")
  return t:sub(1, 1):upper() .. t:sub(2)
end

local function read(name)
  local ty = peripheral.getType(name)
  if SKIP[ty] then return nil end
  local methods = peripheral.getMethods(name) or {}
  if not has(methods, "getEnergy") then return nil end
  local function call(m) local ok, v = pcall(peripheral.call, name, m); if ok then return tonumber(v) end end
  local d = { name = name, type = ty, label = nice(name, ty) }
  if has(methods, "getMaxEnergy") then -- Mekanism, in joules
    d.stored = (call("getEnergy") or 0) / J_PER_FE
    d.capacity = (call("getMaxEnergy") or 0) / J_PER_FE
    if has(methods, "getLastInput") then
      d.input = (call("getLastInput") or 0) / J_PER_FE
      d.output = (call("getLastOutput") or 0) / J_PER_FE
    end
  elseif has(methods, "getEnergyCapacity") then -- Forge energy, through CC: Tweaked
    d.stored = call("getEnergy") or 0
    d.capacity = call("getEnergyCapacity") or 0
  else
    return nil
  end
  if d.capacity <= 0 then return nil end
  -- rate from the change since the last reading (FE per tick)
  local now = os.clock()
  local p = prev[name]
  if d.input and d.output then
    d.rate = d.input - d.output
  elseif p and now > p.clock then
    -- smoothed, so one uneven reading doesn't make the number jump around
    local raw = (d.stored - p.stored) / ((now - p.clock) * 20)
    d.rate = (p.rate or raw) * 0.5 + raw * 0.5
  else
    d.rate = 0
  end
  prev[name] = { stored = d.stored, clock = now, rate = d.rate }
  return d
end

local lowWarned = false
local function refresh()
  local list = {}
  local stored, cap, rate = 0, 0, 0
  for _, name in ipairs(peripheral.getNames()) do
    local d = read(name)
    if d then
      list[#list + 1] = d
      stored, cap, rate = stored + d.stored, cap + d.capacity, rate + (d.rate or 0)
    end
  end
  table.sort(list, function(a, b) return a.capacity > b.capacity end)
  pw.devices, pw.stored, pw.capacity, pw.rate = list, stored, cap, rate
  pw.updated = os.clock()
  -- history for the graph
  local now = os.epoch("utc")
  if cap > 0 and now - lastSample >= 10000 then
    lastSample = now
    pw.history[#pw.history + 1] = { stored = stored, capacity = cap, rate = rate, t = now }
    while #pw.history > 360 do table.remove(pw.history, 1) end
  end
  -- a warning when the bank runs low
  local frac = cap > 0 and stored / cap or 1
  if cap > 0 and frac < 0.1 and rate < 0 and not lowWarned then
    lowWarned = true
    hollow.notify("Power low: " .. math.floor(frac * 100) .. "% and draining", 6)
    if hollow.security then hollow.security.addLog("Power low: " .. math.floor(frac * 100) .. "% stored", "alert") end
  elseif frac > 0.2 then
    lowWarned = false
  end
  os.queueEvent("hollow_power")
end

-- "2h 14m" until full or empty at the current rate, or nil
function pw.eta()
  if pw.rate > 0.5 and pw.capacity > pw.stored then
    return (pw.capacity - pw.stored) / pw.rate / 20, "full"
  elseif pw.rate < -0.5 and pw.stored > 0 then
    return pw.stored / -pw.rate / 20, "empty"
  end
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
