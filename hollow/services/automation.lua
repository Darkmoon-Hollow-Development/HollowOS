-- HollowOS service: automation rules ("when this, do that") and intruder alerts.
--
-- A rule is { id, enabled, when = {...}, act = {...} }.
--   when.kind: gate_open, gate_incoming, lockdown, power_below (value %), power_above (value %),
--              night, day, input (source, side), raid, intruder, time (value = hour, 0-24),
--              item_below (item, label, value = count in Refined Storage)
--   act.kind:  on  (power an output while it's true)       off (cut an output while it's true)
--              pulse (one short pulse when it becomes true) alert (pop-up, log and Discord)
--              lock (lock the base down when it becomes true)
--              craft (item, label, count: autocraft in RS; again every 2 minutes while still true)
--              dial (name: dial that gate address on the dialing computer)
-- Intruders: a Player Detector reports anyone within the radius who isn't on the trusted list.

local cfg = hollow.config
cfg.automation = cfg.automation or {}
local ac = cfg.automation
ac.rules = ac.rules or {}
ac.nextId = ac.nextId or 1
cfg.intruders = cfg.intruders or {}
local ic = cfg.intruders
if ic.enabled == nil then ic.enabled = false end
ic.radius = ic.radius or 32
ic.trusted = ic.trusted or {}
if ic.lock == nil then ic.lock = false end

local auto = { active = {}, intruders = {}, detector = nil }
hollow.automation = auto

local function log(text, kind) if hollow.security then hollow.security.addLog(text, kind) end end

-- Redstone ---------------------------------------------------------------------------

local function source(name)
  if name == nil or name == "computer" then return redstone end
  if peripheral.isPresent(name) then return peripheral.wrap(name) end
end

local function sourceLabel(src, side)
  if not src or src == "computer" then return side end
  return src .. ":" .. side
end

local function setOut(a, on)
  local src = source(a.source)
  if src then pcall(src.setOutput, a.side, on) end
end

-- Words ------------------------------------------------------------------------------

local WHEN = {
  fission_danger = "a fission meltdown is imminent",
  train_arrives = "a train arrives at a station",
  miner_done = "a Digital Miner has finished",
  boiler_dry = "a boiler is low on water",
  overstressed = "a Create network is overstressed",
  fission_scram = "the fission reactor is SCRAMmed",
  turbine_full = "a turbine's steam tank is full",
  camera_player = "a camera sees a player",
  camera_hostile = "a camera sees a hostile mob",
  gate_open = "a wormhole is open",
  gate_incoming = "a wormhole is incoming",
  lockdown = "the base is locked down",
  night = "it's night",
  day = "it's day",
  raid = "the colony is raided",
  intruder = "an intruder is near",
  radar_hostile = "radar sees a hostile",
  radar_player = "radar sees a player",
  radar_ship = "radar sees a ship or contraption",
  raining = "it's raining",
  thunder = "there's a thunderstorm",
  clear = "the weather is clear",
}
local function clockText(h)
  local hh, mm = math.floor(h), math.floor((h % 1) * 60 + 0.5)
  if mm == 60 then hh, mm = hh + 1, 0 end
  local ampm = hh % 24 >= 12 and "PM" or "AM"
  local h12 = hh % 12; if h12 == 0 then h12 = 12 end
  return string.format("%d:%02d %s", h12, mm, ampm)
end
auto.clockText = clockText

function auto.describeWhen(w)
  if w.kind == "time" then return "it's " .. clockText(w.value) end
  if w.kind == "item_below" then return tostring(w.label or w.item) .. " is below " .. w.value end
  if w.kind == "power_below" then return "power is below " .. w.value .. "%" end
  if w.kind == "power_above" then return "power is above " .. w.value .. "%" end
  if w.kind == "input" then return sourceLabel(w.source, w.side) .. " input is on" end
  return WHEN[w.kind] or w.kind
end
function auto.describeAct(a)
  if a.kind == "on" then return "power " .. sourceLabel(a.source, a.side) end
  if a.kind == "off" then return "cut " .. sourceLabel(a.source, a.side) end
  if a.kind == "pulse" then return "pulse " .. sourceLabel(a.source, a.side) end
  if a.kind == "alert" then return "alert \"" .. tostring(a.text) .. "\"" end
  if a.kind == "lock" then return "lock down" end
  if a.kind == "craft" then return "craft " .. a.count .. " " .. tostring(a.label or a.item) end
  if a.kind == "dial" then return "dial " .. tostring(a.name) end
  if a.kind == "announce" then return "announce \"" .. tostring(a.text) .. "\"" end
  if a.kind == "scram" then return "SCRAM the reactors" end
  if a.kind == "iris" then return "close the iris" end
  if a.kind == "close_gate" then return "close the wormhole" end
  return a.kind
end
function auto.describe(r) return "When " .. auto.describeWhen(r.when) .. ": " .. auto.describeAct(r.act) end

-- Conditions -------------------------------------------------------------------------

local function isNight()
  local t = os.time() -- 0..24, Minecraft night is about 18.5 to 5.5
  return t >= 18.5 or t < 5.5
end

local function check(w)
  local k = w.kind
  if k == "gate_open" or k == "gate_incoming" then
    local s = hollow.sgc and hollow.sgc.state
    if not s then return false end
    if k == "gate_incoming" then return s.incoming == true end
    return s.open == true or s.incoming == true
  elseif k == "lockdown" then
    return hollow.security and hollow.security.locked == true
  elseif k == "power_below" or k == "power_above" then
    local p = hollow.power
    if not p or p.capacity <= 0 then return false end
    local pct = p.stored / p.capacity * 100
    if k == "power_below" then return pct < w.value end
    return pct > w.value
  elseif k == "night" then return isNight()
  elseif k == "day" then return not isNight()
  elseif k == "input" then
    local src = source(w.source)
    if not src then return false end
    local ok, v = pcall(src.getInput, w.side)
    return ok and v == true
  elseif k == "raid" then
    local c = hollow.colony
    return c ~= nil and (c.underRaid or c.underAttack) == true
  elseif k == "intruder" then
    return #auto.intruders > 0
  elseif k == "radar_hostile" or k == "radar_player" or k == "radar_ship" then
    local rd = hollow.radar
    if not rd then return false end
    local c = rd.counts or {}
    if k == "radar_hostile" then return (c.HOSTILE or 0) + (c.PROJECTILE or 0) > 0 end
    if k == "radar_player" then return (c.PLAYER or 0) > 0 end
    return (c.VS2 or 0) + (c.CONTRAPTION or 0) > 0
  elseif k == "raining" or k == "thunder" or k == "clear" then
    local d
    for _, n in ipairs(peripheral.getNames()) do
      if peripheral.getType(n) == "environmentDetector" then d = n; break end
    end
    if not d then return false end
    local okR, rain = pcall(peripheral.call, d, "isRaining")
    local okT, thunder = pcall(peripheral.call, d, "isThunder")
    if k == "thunder" then return okT and thunder == true end
    if k == "raining" then return okR and rain == true end
    return okR and okT and not rain and not thunder
  elseif k == "time" then
    return (os.time() - w.value) % 24 < 0.25 -- a quarter of an in-game hour (about 12 seconds)
  elseif k == "miner_done" then
    for _, m in ipairs((hollow.mek and hollow.mek.miners) or {}) do
      if not m.running and m.toMine == 0 then return true end
    end
    return false
  elseif k == "boiler_dry" then
    for _, b in ipairs((hollow.mek and hollow.mek.boilers) or {}) do
      if b.formed and b.boil > 0 and b.water < 0.1 then return true end
    end
    return false
  elseif k == "overstressed" then
    return hollow.create ~= nil and hollow.create.overstressed() ~= nil
  elseif k == "train_arrives" then
    -- a train in the station that arrived in the last 15 seconds
    for _, s in ipairs((hollow.create and hollow.create.stations) or {}) do
      if s.present and s.arrivedAt and os.clock() - s.arrivedAt < 15 then return true end
    end
    return false
  elseif k == "fission_danger" then
    return hollow.fission ~= nil and hollow.fission.level == "danger"
  elseif k == "fission_scram" then
    local fi = hollow.fission
    return fi ~= nil and fi.scrammed == true and not fi.active
  elseif k == "turbine_full" then
    for _, t in ipairs((hollow.turbines and hollow.turbines.list) or {}) do
      if t.formed and t.steam > 0.95 then return true end
    end
    return false
  elseif k == "camera_player" or k == "camera_hostile" then
    -- something seen in the last 15 seconds
    local want = k == "camera_player" and "player" or "hostile"
    for _, l in ipairs((hollow.cameras and hollow.cameras.log) or {}) do
      if l.at and os.clock() - l.at > 15 then break end
      if l.at and l.kind == want and not (want == "player" and auto.isTrusted(l.who)) then return true end
    end
    return false
  elseif k == "item_below" then
    local rs = hollow.storage
    if not rs or rs.err or not rs.byName then return false end
    return rs.amount(w.item) < w.value
  end
  return false
end

local pulses = {} -- timer -> act
local function fire(r)
  local a = r.act
  if a.kind == "pulse" then
    setOut(a, true)
    pulses[os.startTimer(1)] = a
  elseif a.kind == "alert" then
    hollow.notify(a.text, 6)
    log(a.text, "alert")
  elseif a.kind == "craft" then
    local rs = hollow.storage
    if rs and rs.craft then
      local ok, err = rs.craft(a.item, a.count)
      if ok then log("Automation: crafting " .. a.count .. " " .. tostring(a.label or a.item), "info")
      else log("Automation couldn't craft " .. tostring(a.label or a.item) .. ": " .. tostring(err or "not craftable"), "alert") end
    end
  elseif a.kind == "dial" then
    if hollow.sgc then
      hollow.sgc.send("dial", a.name)
      log("Automation: dialling " .. tostring(a.name), "info")
    end
  elseif a.kind == "announce" then
    if hollow.announce then hollow.announce(a.text) end
  elseif a.kind == "scram" then
    local why = "Automation: " .. auto.describeWhen(r.when)
    if hollow.fission and hollow.fission.active then hollow.fission.scram(why) end
    if hollow.fusion and hollow.fusion.injection and hollow.fusion.injection > 0 then hollow.fusion.scram(why) end
  elseif a.kind == "iris" then
    local s = hollow.sgc and hollow.sgc.state
    if s and not tostring(s.iris or ""):find("CLOS") then
      hollow.sgc.send("iris")
      log("Automation: closing the iris", "info")
    end
  elseif a.kind == "close_gate" then
    if hollow.sgc then hollow.sgc.send("close"); log("Automation: closing the wormhole", "info") end
  elseif a.kind == "lock" then
    if hollow.security and not hollow.security.locked then
      hollow.security.lock("Automation: " .. auto.describeWhen(r.when))
    end
  end
end

local lastCraft = {} -- rule id -> os.clock() of the last craft order
local function evaluate(first)
  for _, r in ipairs(ac.rules) do
    local now = r.enabled ~= false and check(r.when) or false
    local was = auto.active[r.id]
    -- crafting keeps going while it's still short (the last order may have been too small or failed)
    if now and was and r.act.kind == "craft" and os.clock() - (lastCraft[r.id] or 0) >= 120 then
      lastCraft[r.id] = os.clock()
      fire(r)
    end
    if now and not was and r.act.kind == "craft" then lastCraft[r.id] = os.clock() end
    if now ~= was or first then
      auto.active[r.id] = now
      if r.act.kind == "on" then setOut(r.act, now)
      elseif r.act.kind == "off" then setOut(r.act, not now)
      elseif now and not was and not first then fire(r) end
      if not first and now ~= was then os.queueEvent("hollow_automation") end
    end
  end
end

-- Rules API for the app ----------------------------------------------------------------

function auto.add(when, act)
  local r = { id = ac.nextId, enabled = true, when = when, act = act }
  ac.nextId = ac.nextId + 1
  ac.rules[#ac.rules + 1] = r
  hollow.saveConfig()
  auto.active[r.id] = nil
  evaluate(false)
  return r
end

function auto.remove(i)
  local r = table.remove(ac.rules, i)
  if r and (r.act.kind == "on") then setOut(r.act, false) end
  if r and (r.act.kind == "off") then setOut(r.act, true) end
  hollow.saveConfig()
  os.queueEvent("hollow_automation")
end

function auto.toggle(i)
  local r = ac.rules[i]
  if not r then return end
  r.enabled = r.enabled == false
  hollow.saveConfig()
  evaluate(false)
  os.queueEvent("hollow_automation")
end

auto.sources = function()
  local list = { "computer" }
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "redstone_relay" then list[#list + 1] = n end
  end
  return list
end

-- Intruders ----------------------------------------------------------------------------

local seen = {} -- name -> true while they're in range

function auto.isTrusted(name)
  for _, t in ipairs(ic.trusted) do if t:lower() == name:lower() then return true end end
  return false
end

local function findDetector()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "playerDetector" then return peripheral.wrap(n), n end
  end
end

local function pollIntruders()
  local det, name = findDetector()
  auto.detector = name
  if not ic.enabled or not det or not det.getPlayersInRange then
    if #auto.intruders > 0 then auto.intruders = {}; os.queueEvent("hollow_automation") end
    seen = {}
    return
  end
  local ok, list = pcall(det.getPlayersInRange, ic.radius)
  if not ok or type(list) ~= "table" then return end
  local now, intruders = {}, {}
  for _, p in ipairs(list) do
    p = tostring(p)
    now[p] = true
    if not auto.isTrusted(p) then
      intruders[#intruders + 1] = p
      if not seen[p] then
        local where = ""
        local pos = hollow.map and hollow.map.players and hollow.map.players[p]
        if pos and hollow.map.bearing then
          local d, dir = hollow.map.bearing(pos.x, pos.z)
          if d then where = " (" .. math.floor(d) .. " m " .. tostring(dir) .. ")" end
        end
        hollow.notify("Intruder: " .. p .. where, 8)
        log("Intruder near the base: " .. p .. where, "alert")
        if ic.lock and hollow.security and not hollow.security.locked then
          hollow.security.lock("Intruder: " .. p)
        end
      end
    end
  end
  for p in pairs(seen) do
    if not now[p] and not auto.isTrusted(p) then log(p .. " left the area", "info") end
  end
  seen = now
  local changed = #intruders ~= #auto.intruders
  auto.intruders = intruders
  if changed then os.queueEvent("hollow_automation") end
end

-- Main ---------------------------------------------------------------------------------

pollIntruders()
evaluate(true)
local tick = os.startTimer(1)
local intruderTick = os.startTimer(2)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == tick then
    evaluate(false)
    tick = os.startTimer(1)
  elseif e == "timer" and a == intruderTick then
    pollIntruders()
    evaluate(false)
    intruderTick = os.startTimer(2)
  elseif e == "timer" and pulses[a] then
    setOut(pulses[a], false)
    pulses[a] = nil
  elseif e == "hollow_sgc_incoming" or e == "hollow_sgc_closed" or e == "hollow_security"
      or e == "redstone" or e == "hollow_colony_raid" then
    evaluate(false)
  end
end
