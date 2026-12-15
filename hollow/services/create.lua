-- HollowOS service: Create's ComputerCraft peripherals.
--   Train Stations (Create_Station): which train is there, arriving or on its way, its schedule,
--     and a log of arrivals and departures.
--   Stressometers (Create_Stressometer): stress used and capacity; an alert when a network is
--     overstressed (everything on it stops).
--   Speedometers (Create_Speedometer): RPM.
--   Rotation Speed Controllers (Create_RotationSpeedController): target RPM, which you can set.
-- Names: HollowOS keeps its own name for each gauge and controller (Kinetics > Name); stations use
-- their name in Create.

local POLL = 1
local cfg = hollow.config
cfg.create = cfg.create or {}
local cc = cfg.create
cc.names = cc.names or {}          -- peripheral name -> name you gave it
if cc.arrivals == nil then cc.arrivals = false end   -- pop up when a train arrives

local cr = { stations = {}, stress = {}, speed = {}, controllers = {}, log = {} }
hollow.create = cr

local TYPES = {
  Create_Station = "station", Create_Stressometer = "stress", Create_Speedometer = "speed",
  Create_RotationSpeedController = "controller",
}

local function call(name, m, ...)
  local ok, v = pcall(peripheral.call, name, m, ...)
  if ok then return v end
  return nil
end

local function log(text, kind)
  if hollow.security then pcall(hollow.security.addLog, text, kind) end
end

function cr.label(name, fallback)
  return cc.names[name] or fallback or name
end
function cr.rename(name, label)
  cc.names[name] = (label and label ~= "") and label or nil
  hollow.saveConfig()
  os.queueEvent("hollow_create")
end

local function note(station, text)
  table.insert(cr.log, 1, { time = textutils.formatTime(os.time(), false), day = os.day(), station = station, text = text })
  while #cr.log > 60 do table.remove(cr.log) end
end

-- A schedule's stops, in plain words ("Station A", "Station B", ...)
local function stops(schedule)
  local out = {}
  if type(schedule) ~= "table" or type(schedule.entries) ~= "table" then return out end
  for _, e in ipairs(schedule.entries) do
    local ins = e.instruction
    if type(ins) == "table" then
      local id, data = tostring(ins.id or ""), type(ins.data) == "table" and ins.data or {}
      if id:find("destination") then out[#out + 1] = tostring(data.text or "?")
      elseif id:find("rename") then out[#out + 1] = "(rename to " .. tostring(data.text or "?") .. ")"
      elseif id:find("throttle") then out[#out + 1] = "(speed " .. tostring(data.value or "?") .. "%)" end
    end
  end
  return out
end
cr.stops = stops

local before = {}   -- station peripheral -> { present, train }
local arrived = {}  -- station peripheral -> os.clock() of the last arrival
local overNow = {}  -- stressometer -> overstressed
local function refresh()
  local st, ss, sp, ct = {}, {}, {}, {}
  for _, n in ipairs(peripheral.getNames()) do
    local kind = TYPES[peripheral.getType(n)]
    if kind == "station" then
      local s = { name = n, station = call(n, "getStationName") or n }
      s.present = call(n, "isTrainPresent") == true
      s.imminent = call(n, "isTrainImminent") == true
      s.enroute = call(n, "isTrainEnroute") == true
      s.assembling = call(n, "isInAssemblyMode") == true
      if s.present or s.imminent or s.enroute then
        s.train = call(n, "getTrainName")
      end
      if s.present then
        s.hasSchedule = call(n, "hasSchedule") == true
        if s.hasSchedule then
          local sched = call(n, "getSchedule")
          s.stops = stops(sched)
          s.cyclic = type(sched) == "table" and sched.cyclic == true
        end
      end
      -- arrivals and departures
      local b = before[n]
      if b then
        if s.present and not b.present then
          arrived[n] = os.clock()
          note(s.station, (s.train or "A train") .. " arrived")
          if cc.arrivals then hollow.notify((s.train or "A train") .. " arrived at " .. s.station, 4) end
          os.queueEvent("hollow_train", "arrival", s.station, s.train)
        elseif b.present and not s.present then
          note(s.station, (b.train or "A train") .. " left")
          os.queueEvent("hollow_train", "departure", s.station, b.train)
        end
      end
      before[n] = { present = s.present, train = s.train }
      s.arrivedAt = s.present and arrived[n] or nil
      st[#st + 1] = s
    elseif kind == "stress" then
      local g = { name = n, label = cr.label(n, "Stressometer " .. (#ss + 1)) }
      g.stress = tonumber(call(n, "getStress")) or 0
      g.capacity = tonumber(call(n, "getStressCapacity")) or 0
      g.over = g.capacity > 0 and g.stress > g.capacity
      if g.over and not overNow[n] then
        log(g.label .. ": OVERSTRESSED (" .. math.floor(g.stress) .. " of " .. math.floor(g.capacity) .. " SU): the machines on it have stopped", "alert")
        hollow.notify(g.label .. " is overstressed", 6)
      elseif overNow[n] and not g.over then
        log(g.label .. ": back under capacity", "ok")
      end
      overNow[n] = g.over
      ss[#ss + 1] = g
    elseif kind == "speed" then
      sp[#sp + 1] = { name = n, label = cr.label(n, "Speedometer " .. (#sp + 1)), rpm = tonumber(call(n, "getSpeed")) or 0 }
    elseif kind == "controller" then
      ct[#ct + 1] = { name = n, label = cr.label(n, "Speed controller " .. (#ct + 1)), target = tonumber(call(n, "getTargetSpeed")) or 0 }
    end
  end
  table.sort(st, function(a, b) return a.station:lower() < b.station:lower() end)
  cr.stations, cr.stress, cr.speed, cr.controllers = st, ss, sp, ct
  os.queueEvent("hollow_create")
end

-- Controls ---------------------------------------------------------------------------------------
-- RPM: -256 to 256
function cr.setSpeed(c, rpm)
  rpm = math.max(-256, math.min(256, math.floor(rpm)))
  local ok, err = pcall(peripheral.call, c.name, "setTargetSpeed", rpm)
  if ok then c.target = rpm; os.queueEvent("hollow_create") end
  return ok, err
end
function cr.renameStation(s, name)
  local ok, err = pcall(peripheral.call, s.name, "setStationName", name)
  if ok then s.station = name; refresh() end
  return ok, err
end
function cr.renameTrain(s, name)
  local ok, err = pcall(peripheral.call, s.name, "setTrainName", name)
  if ok then s.train = name; refresh() end
  return ok, err
end
-- Gives the train at this station a new schedule: to each stop in turn, waiting `wait` seconds at
-- each; around and around if cyclic.
function cr.sendTrain(s, destinations, wait, cyclic)
  local entries = {}
  for _, d in ipairs(destinations) do
    entries[#entries + 1] = {
      instruction = { id = "create:destination", data = { text = d } },
      conditions = { { { id = "create:delay", data = { value = wait or 5, time_unit = 1 } } } },
    }
  end
  local ok, err = pcall(peripheral.call, s.name, "setSchedule", { cyclic = cyclic == true, entries = entries })
  if ok then
    note(s.station, (s.train or "The train") .. " sent to " .. table.concat(destinations, ", "))
    refresh()
  end
  return ok, err
end

-- Counts, for the overview and Automate
function cr.overstressed()
  for _, g in ipairs(cr.stress) do if g.over then return g end end
end

refresh()
local timer = os.startTimer(POLL)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    pcall(refresh)
    timer = os.startTimer(POLL)
  elseif e == "peripheral" or e == "peripheral_detach" or e == "train_arrival" or e == "train_departure" then
    pcall(refresh)
  end
end
