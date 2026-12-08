-- HollowOS service: base security over redstone.
-- SecurityCraft keypads, keycard readers, retinal scanners and laser blocks give off
-- redstone; its reinforced doors and alarms take redstone. So:
--   sensors = redstone inputs we watch (log + alert, optionally lock down)
--   outputs = redstone outputs we switch when the base locks down
-- Inputs and outputs can be on the computer's own sides or on Redstone Relays
-- connected with wired modems.

local cfg = hollow.config
local LOG_FILE = hollow.root .. "/data/security.log"
local LOG_MAX = 200

cfg.security = cfg.security or {}
local sc = cfg.security
sc.sensors = sc.sensors or {}
sc.outputs = sc.outputs or {}
if sc.autoLockIncoming == nil then sc.autoLockIncoming = true end
if sc.autoUnlockClosed == nil then sc.autoUnlockClosed = false end
if sc.siren == nil then sc.siren = true end
if sc.lockOnRaid == nil then sc.lockOnRaid = false end

local sec = {
  locked = sc.locked == true,
  reason = sc.lockReason,
  active = {},  -- [sensor index] = true while its input is on
  log = {},
}
hollow.security = sec

-- Log -----------------------------------------------------------------------

do
  if fs.exists(LOG_FILE) then
    local f = fs.open(LOG_FILE, "r")
    local t = textutils.unserialize(f.readAll())
    f.close()
    if type(t) == "table" then sec.log = t end
  end
end

local function saveLog()
  local f = fs.open(LOG_FILE, "w")
  f.write(textutils.serialize(sec.log))
  f.close()
end

function sec.addLog(text, kind)
  table.insert(sec.log, { day = os.day(), time = textutils.formatTime(os.time(), false), text = text, kind = kind or "info" })
  while #sec.log > LOG_MAX do table.remove(sec.log, 1) end
  saveLog()
  os.queueEvent("hollow_security")
  os.queueEvent("hollow_log", text, kind or "info") -- Discord and anything else listening
end

function sec.clearLog()
  sec.log = {}
  saveLog()
  os.queueEvent("hollow_security")
end

-- Redstone sources ------------------------------------------------------------

-- "computer" = this computer's own sides; anything else is a Redstone Relay's name.
function sec.sources()
  local list = { "computer" }
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "redstone_relay" then list[#list + 1] = n end
  end
  return list
end

local function source(name)
  if name == nil or name == "computer" then return redstone end
  if peripheral.isPresent(name) then return peripheral.wrap(name) end
end

function sec.label(entry)
  if not entry.source or entry.source == "computer" then return entry.side end
  return entry.source .. ":" .. entry.side
end

local function inputOn(entry)
  local src = source(entry.source)
  if not src then return false end
  local ok, v = pcall(src.getInput, entry.side)
  return ok and v
end

-- Outputs -------------------------------------------------------------------------

-- mode "on":  powered while locked down (alarms, lights, sealing pistons)
-- mode "off": powered normally, cut while locked down
function sec.apply()
  for _, o in ipairs(sc.outputs) do
    local src = source(o.source)
    if src then
      local power = (o.mode == "off") ~= sec.locked
      pcall(src.setOutput, o.side, power)
    end
  end
end

function sec.save()
  sc.locked = sec.locked
  sc.lockReason = sec.reason
  hollow.saveConfig()
end

-- Siren through any attached speaker
local sirenUntil, sirenTimer, sirenHigh = 0, nil, false
local function siren(seconds)
  if not sc.siren or not peripheral.find("speaker") then return end
  sirenUntil = os.clock() + (seconds or 6)
  sirenTimer = os.startTimer(0)
end

function sec.lock(reason)
  if sec.locked then return end
  sec.locked = true
  sec.reason = reason or "Manual lockdown"
  sec.save()
  sec.apply()
  sec.addLog("LOCKDOWN: " .. sec.reason, "alert")
  hollow.notify("LOCKDOWN: " .. sec.reason, 5)
  siren(6)
  os.queueEvent("hollow_redraw")
end

-- A number PIN for lifting a lockdown from a monitor's keypad (monitors have no keyboard).
function sec.hasPin() return sc.pinHash ~= nil end
function sec.setPin(pin)
  if pin and pin ~= "" then
    sc.pinSalt = tostring(math.random(100000, 999999)) .. tostring(os.epoch("utc"))
    sc.pinHash = hollow.sha256(sc.pinSalt .. pin)
  else
    sc.pinSalt, sc.pinHash = nil, nil
  end
  hollow.saveConfig()
end
function sec.checkPin(pin)
  return sc.pinHash ~= nil and hollow.sha256(sc.pinSalt .. tostring(pin)) == sc.pinHash
end

function sec.unlock(by)
  if not sec.locked then return end
  sec.locked = false
  sec.reason = nil
  sec.save()
  sec.apply()
  sec.addLog("Lockdown lifted" .. (by and (" (" .. by .. ")") or ""), "ok")
  hollow.notify("Lockdown lifted")
  os.queueEvent("hollow_redraw")
end

-- Sensors ---------------------------------------------------------------------------

local function scan(quiet)
  local any = false
  for i, s in ipairs(sc.sensors) do
    local on = inputOn(s)
    if on and not sec.active[i] then
      any = true
      if not quiet then
        sec.addLog(s.name .. " triggered", s.autolock and "alert" or "info")
        hollow.notify(s.name .. " triggered", 4)
        if s.autolock then sec.lock(s.name) end
      end
    elseif not on and sec.active[i] then
      any = true
    end
    sec.active[i] = on or nil
  end
  if any then os.queueEvent("hollow_security") end
end

-- Apps changed the sensor list: forget old states without logging them.
function sec.reload()
  sec.active = {}
  scan(true)
  sec.apply()
  hollow.saveConfig()
  os.queueEvent("hollow_security")
end

-- Main -------------------------------------------------------------------------------

sec.apply()
scan(true)
if sec.locked then siren(3) end

local poll = os.startTimer(0.5)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == poll then
    scan()
    poll = os.startTimer(0.5)
  elseif e == "redstone" then
    scan()
  elseif e == "peripheral" then
    sec.apply() -- a relay came back: put its outputs right
  elseif e == "timer" and a == sirenTimer then
    local spk = peripheral.find("speaker")
    if spk and os.clock() < sirenUntil then
      sirenHigh = not sirenHigh
      pcall(spk.playNote, "bit", 3, sirenHigh and 18 or 12)
      sirenTimer = os.startTimer(0.35)
    end
  elseif e == "hollow_sgc_incoming" then
    if sc.autoLockIncoming then sec.lock("Incoming wormhole") end
    sec.addLog("Incoming wormhole", "alert")
  elseif e == "hollow_colony_raid" then
    if sc.lockOnRaid then sec.lock("Colony raid") end
  elseif e == "hollow_sgc_closed" then
    if sc.autoUnlockClosed and sec.locked and sec.reason == "Incoming wormhole" then
      sec.unlock("wormhole closed")
    end
  end
end
