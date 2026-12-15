-- HollowOS service: watches a Mekanism Fission Reactor through a Fission Reactor Logic Adapter
-- (peripheral "fissionReactorLogicAdapter"; a Fission Reactor Port also works).
--
-- A fission reactor takes damage above 1,200 K, and at 100% damage it melts down (with
-- meltdowns on, it explodes and leaves radiation). So this service:
--   SCRAMs the reactor (shuts it down) when any safety rule is broken: damage, temperature,
--     coolant running out, heated coolant or waste backing up;
--   raises MELTDOWN IMMINENT when it's in real danger: very hot, damage rising, or heading
--     for 1,200 K within half a minute. That alerts every 10 seconds, logs, sounds the siren and,
--     if asked, locks the base down.
-- hollow.fission.level is "off" (no reactor), "ok", "warn", "danger" or "lost".

local cfg = hollow.config
local POLL = 1
local DAMAGE_AT = 1200        -- K: above this the reactor takes damage

cfg.fission = cfg.fission or {}
local fc = cfg.fission
if fc.autoScram == nil then fc.autoScram = true end
fc.maxTemp = fc.maxTemp or 1000      -- K: SCRAM at this temperature
fc.minCoolant = fc.minCoolant or 10  -- %: SCRAM below this much coolant
fc.maxHeated = fc.maxHeated or 95    -- %: SCRAM above this much heated coolant
fc.maxWaste = fc.maxWaste or 90      -- %: SCRAM above this much waste
if fc.scramOnDamage == nil then fc.scramOnDamage = true end
if fc.lockdown == nil then fc.lockdown = false end -- lock the base down when a meltdown is imminent

local fi = {
  name = nil, err = nil, formed = false, active = false,
  temp = 0, damage = 0, coolant = 0, heated = 0, fuel = 0, waste = 0,   -- fills are 0..1
  burn = 0, actualBurn = 0, maxBurn = 0, heating = 0, forceDisabled = false,
  coolantName = nil, rise = 0,          -- K per second, over the last few readings
  level = "off", reasons = {},          -- what's wrong, in plain words
  scrammed = false, lastScram = nil,    -- { why, time }
  history = {},                         -- temperature, one a second, for the graph
}
hollow.fission = fi

local function find()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "fissionReactorLogicAdapter" then return n end
  end
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "fissionReactorPort" then return n end
  end
end

local function call(m, ...)
  local ok, v = pcall(peripheral.call, fi.name, m, ...)
  if ok then return v end
  return nil
end

local function log(text, kind)
  if hollow.security then pcall(hollow.security.addLog, text, kind) end
end

function fi.scram(why)
  if not fi.name then return false, "No reactor" end
  local ok, err = pcall(peripheral.call, fi.name, "scram")
  -- Mekanism errors if it's already off; that's fine
  if ok or fi.active == false then
    fi.active, fi.scrammed = false, true
    fi.lastScram = { why = why or "manual", time = textutils.formatTime(os.time(), false) }
    log("FISSION SCRAM: " .. (why or "manual"), "alert")
    hollow.notify("Fission SCRAM: " .. (why or "manual"), 6)
    os.queueEvent("hollow_fission")
    return true
  end
  return false, tostring(err)
end

function fi.activate()
  if not fi.name then return false, "No reactor" end
  local ok, err = pcall(peripheral.call, fi.name, "activate")
  if ok then
    fi.active, fi.scrammed = true, false
    log("Fission reactor started", "info")
    os.queueEvent("hollow_fission")
    return true
  end
  return false, tostring(err)
end

function fi.setBurn(rate)
  if not fi.name then return false, "No reactor" end
  rate = math.max(0, math.min(fi.maxBurn > 0 and fi.maxBurn or rate, rate))
  rate = math.floor(rate * 10 + 0.5) / 10
  local ok, err = pcall(peripheral.call, fi.name, "setBurnRate", rate)
  if ok then fi.burn = rate; os.queueEvent("hollow_fission"); return true end
  return false, tostring(err)
end

-- The safety rules: returns the first one broken (as words), or nil
local function broken()
  if fc.scramOnDamage and fi.damage > 0 then return string.format("damage at %.1f%%", fi.damage) end
  if fi.temp >= fc.maxTemp then return string.format("temperature %d K", math.floor(fi.temp)) end
  if fi.coolant * 100 < fc.minCoolant then return string.format("coolant at %d%%", math.floor(fi.coolant * 100)) end
  if fi.heated * 100 > fc.maxHeated then return string.format("heated coolant at %d%%", math.floor(fi.heated * 100)) end
  if fi.waste * 100 > fc.maxWaste then return string.format("waste at %d%%", math.floor(fi.waste * 100)) end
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

local temps = {}           -- recent { clock, temp }
local lastDamage = 0
local dangerAlert = 0      -- os.clock() of the last MELTDOWN IMMINENT alert
local wasFormed = nil

local function assess()
  local reasons, level = {}, "ok"
  local function warn(t) reasons[#reasons + 1] = t; if level == "ok" then level = "warn" end end
  local function danger(t) table.insert(reasons, 1, t); level = "danger" end
  local damageRising = fi.damage > lastDamage + 0.001
  if fi.damage > 0 and damageRising then danger(string.format("damage rising: %.1f%%", fi.damage))
  elseif fi.damage > 0 then warn(string.format("damaged: %.1f%%", fi.damage)) end
  if fi.temp >= DAMAGE_AT - 50 then danger(string.format("%d K: damage starts at %d K", math.floor(fi.temp), DAMAGE_AT))
  elseif fi.rise > 0.5 and fi.temp > 700 and (DAMAGE_AT - fi.temp) / fi.rise < 30 then
    danger(string.format("heating %d K/s: %d K in %ds", math.floor(fi.rise), DAMAGE_AT, math.floor((DAMAGE_AT - fi.temp) / fi.rise)))
  elseif fi.temp >= fc.maxTemp - 100 then warn(string.format("hot: %d K", math.floor(fi.temp))) end
  if fi.active and fi.coolant < 0.05 then danger("out of coolant")
  elseif fi.coolant < 0.25 then warn(string.format("coolant low: %d%%", math.floor(fi.coolant * 100))) end
  if fi.heated > 0.85 then warn(string.format("heated coolant backing up: %d%%", math.floor(fi.heated * 100))) end
  if fi.waste > 0.8 then warn(string.format("waste: %d%%", math.floor(fi.waste * 100))) end
  if fi.fuel < 0.05 and fi.active then warn("fuel nearly gone") end
  return level, reasons
end

local function refresh()
  fi.name = find()
  if not fi.name then
    fi.err, fi.formed, fi.level, fi.reasons = "No Fission Reactor Logic Adapter attached", false, "off", {}
    wasFormed = nil
    os.queueEvent("hollow_fission")
    return
  end
  fi.formed = call("isFormed") ~= false
  if not fi.formed then
    -- it was there a moment ago and was in danger: assume the worst
    if wasFormed and (fi.level == "danger" or fi.damage > 50) then
      fi.level = "lost"
      log("FISSION REACTOR LOST: it stopped answering during a meltdown", "alert")
      hollow.notify("FISSION REACTOR LOST", 15)
    elseif fi.level ~= "lost" then
      fi.level = "off"
    end
    wasFormed = false
    fi.err = "The reactor isn't formed"
    os.queueEvent("hollow_fission")
    return
  end
  wasFormed = true
  fi.err = nil
  fi.active = call("getStatus") == true
  fi.temp = tonumber(call("getTemperature")) or 0
  fi.damage = tonumber(call("getDamagePercent")) or 0
  fi.coolant = tonumber(call("getCoolantFilledPercentage")) or 0
  fi.heated = tonumber(call("getHeatedCoolantFilledPercentage")) or 0
  fi.fuel = tonumber(call("getFuelFilledPercentage")) or 0
  fi.waste = tonumber(call("getWasteFilledPercentage")) or 0
  fi.burn = tonumber(call("getBurnRate")) or 0
  fi.actualBurn = tonumber(call("getActualBurnRate")) or 0
  fi.maxBurn = tonumber(call("getMaxBurnRate")) or 0
  fi.heating = tonumber(call("getHeatingRate")) or 0
  fi.forceDisabled = call("isForceDisabled") == true
  local cool = call("getCoolant")
  fi.coolantName = type(cool) == "table" and cool.name or nil
  if fi.active then fi.scrammed = false end

  -- how fast it's heating, over the last 5 seconds
  local now = os.clock()
  temps[#temps + 1] = { now, fi.temp }
  while #temps > 1 and now - temps[1][1] > 5 do table.remove(temps, 1) end
  fi.rise = #temps > 1 and (fi.temp - temps[1][2]) / math.max(0.5, now - temps[1][1]) or 0
  table.insert(fi.history, fi.temp)
  while #fi.history > 120 do table.remove(fi.history, 1) end

  -- safety
  if fc.autoScram and fi.active then
    local why = broken()
    if why then fi.scram("auto: " .. why) end
  end
  local before = fi.level
  fi.level, fi.reasons = assess()
  lastDamage = fi.damage
  if fi.level == "danger" then
    if before ~= "danger" or now - dangerAlert >= 10 then
      dangerAlert = now
      local text = "MELTDOWN IMMINENT: " .. (fi.reasons[1] or "fission reactor")
      hollow.notify(text, 9)
      if before ~= "danger" then
        log(text, "alert")
        os.queueEvent("hollow_fission_danger", fi.reasons[1])
        if fc.lockdown and hollow.security and not hollow.security.locked then
          pcall(hollow.security.lock, "Meltdown imminent")
        end
      end
    end
  elseif before == "danger" then
    log("Fission reactor out of danger", "ok")
    hollow.notify("Fission reactor out of danger", 5)
  end
  warnOnce("coolant", fi.coolant < 0.25 and fi.level ~= "danger", "Fission coolant low: " .. math.floor(fi.coolant * 100) .. "%", "alert")
  warnOnce("waste", fi.waste > 0.8, "Fission waste " .. math.floor(fi.waste * 100) .. "%: empty the waste", "info")
  warnOnce("fuel", fi.fuel < 0.05 and fi.active, "Fission fuel nearly gone", "info")
  os.queueEvent("hollow_fission")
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
