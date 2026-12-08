-- HollowOS service: TARDIS Refined.
-- TARDIS Refined has no ComputerCraft peripheral on 1.20.1, so HollowOS reads what it can:
--   1. A Flight Detector (inside the TARDIS) gives a redstone signal while it flies, stronger as the
--      journey goes on (1..15). Wire it to a side of this computer or of a Redstone Relay.
--   2. Optional, for fuel, position, dimension and shell: a Create Display Link on the Flight
--      Detector, writing to a sign; an Advanced Peripherals Block Reader touching that sign reads it.

local cfg = hollow.config
cfg.tardis = cfg.tardis or {}
local tc = cfg.tardis
tc.lowFuel = tc.lowFuel or 15

local td = {
  configured = false,      -- a Flight Detector side is set
  inFlight = false, progress = 0, signal = 0,
  fuel = nil, position = nil, dimension = nil, shell = nil, -- from the Display Link sign, if any
  reader = nil, readerOk = false,
  history = {},            -- newest first: { time, day, text, kind }
  updated = nil,
}
hollow.tardis = td

local function log(text, kind)
  table.insert(td.history, 1, { time = textutils.formatTime(os.time(), false), day = os.day(), text = text, kind = kind or "info" })
  while #td.history > 40 do table.remove(td.history) end
end

local function source()
  if not tc.source or tc.source == "computer" then return redstone end
  if peripheral.isPresent(tc.source) then return peripheral.wrap(tc.source) end
end

-- Display Link text ----------------------------------------------------------------

local KEYS = { in_flight = "inFlight", position = "position", dimension = "dimension", fuel = "fuel", shell = "shell", journey_progress = "journey" }

-- Plain text of a chat component (a table from JSON, or a string).
local function plain(c)
  if type(c) == "string" then return c end
  if type(c) ~= "table" then return tostring(c) end
  local s = ""
  if c.text then s = s .. tostring(c.text) end
  if c.translate then
    -- "dimension.minecraft.the_nether" -> "The Nether"; other keys: their arguments
    local key = tostring(c.translate)
    if c.with then
      local parts = {}
      for _, w in ipairs(c.with) do parts[#parts + 1] = plain(w) end
      s = s .. table.concat(parts, " ")
    else
      local last = key:match("([^%.]+)$") or key
      last = last:gsub("_", " "):gsub("(%a)([%w]*)", function(a, b) return a:upper() .. b end)
      s = s .. last
    end
  end
  if c.extra then for _, e in ipairs(c.extra) do s = s .. plain(e) end end
  return s
end

-- One line of the sign: pick out which value it is.
local function readLine(raw, out)
  if type(raw) ~= "string" or raw == "" then return end
  local ok, c = pcall(textutils.unserializeJSON, raw)
  if ok and type(c) == "table" then
    local key = c.translate and tostring(c.translate):match("([%w_]+)$")
    local field = key and KEYS[key]
    if field and c.with and c.with[1] ~= nil then
      local v = plain(c.with[1])
      if c.extra then for _, e in ipairs(c.extra) do v = v .. plain(e) end end
      out[field] = v
      return
    end
    raw = plain(c)
  end
  -- already plain text ("Fuel: 52%")
  local label, value = raw:match("^%s*([%a ]+):%s*(.-)%s*$")
  if label then
    label = label:lower()
    if label == "flight" then out.inFlight = value
    elseif label == "position" then out.position = value
    elseif label == "dimension" then out.dimension = value
    elseif label == "fuel" then out.fuel = value
    elseif label == "shell" then out.shell = value
    elseif label:find("journey") then out.journey = value end
  end
end

-- Every string anywhere in the block's data (signs keep their lines in front_text.messages).
local function walk(t, out, depth)
  if depth > 6 then return end
  for _, v in pairs(t) do
    if type(v) == "string" then readLine(v, out)
    elseif type(v) == "table" then walk(v, out, depth + 1) end
  end
end

local function readDisplay()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "blockReader" then
      local ok, data = pcall(peripheral.call, n, "getBlockData")
      if ok and type(data) == "table" then
        local out = {}
        walk(data, out, 0)
        if out.fuel or out.position or out.inFlight then return n, out end
      end
    end
  end
end

-- Polling ----------------------------------------------------------------------------

local lowWarned = false
local pendingLand = nil
local function poll()
  local was = td.inFlight
  -- the Flight Detector
  local src = source()
  td.configured = tc.side ~= nil and src ~= nil
  if td.configured then
    local ok, v = pcall(src.getAnalogInput, tc.side)
    td.signal = ok and tonumber(v) or 0
    td.inFlight = td.signal > 0
    td.progress = td.inFlight and math.min(1, td.signal / 15) or 0
  end
  -- the Display Link sign
  local name, d = readDisplay()
  td.reader, td.readerOk = name, d ~= nil
  if d then
    td.fuel = tonumber((d.fuel or ""):match("([%d%.]+)")) or td.fuel
    td.position = d.position or td.position
    td.dimension = d.dimension or td.dimension
    td.shell = d.shell and d.shell:gsub("_", " ") or td.shell
    if not td.configured and d.inFlight then td.inFlight = d.inFlight:lower():find("true") ~= nil end
    local jp = tonumber((d.journey or ""):match("([%d%.]+)"))
    if jp and td.inFlight then td.progress = math.min(1, jp / 100) end
  end
  td.updated = os.clock()
  -- what changed
  if td.inFlight and not was then
    log("Took off" .. (td.position and (" from " .. td.position) or ""), "dial")
    hollow.notify("TARDIS: dematerialising", 3)
  elseif was and not td.inFlight then
    pendingLand = 3 -- the Display Link sign updates a moment later: wait for the new position
  end
  if pendingLand then
    pendingLand = pendingLand - 1
  end
  if pendingLand == 0 then
    pendingLand = nil
    local where = td.position and (" at " .. td.position .. (td.dimension and (", " .. td.dimension) or "")) or ""
    log("Landed" .. where, "ok")
    hollow.notify("TARDIS landed" .. where, 4)
    if hollow.security then hollow.security.addLog("TARDIS landed" .. where, "info") end
  end
  if td.fuel then
    if td.fuel < tc.lowFuel and not lowWarned then
      lowWarned = true
      log("Fuel low: " .. td.fuel .. "%", "alert")
      hollow.notify("TARDIS fuel low: " .. td.fuel .. "%", 6)
      if hollow.security then hollow.security.addLog("TARDIS fuel low: " .. td.fuel .. "%", "alert") end
    elseif td.fuel >= tc.lowFuel + 5 then lowWarned = false end
  end
  os.queueEvent("hollow_tardis")
end

function td.setDetector(src, side)
  tc.source, tc.side = src, side
  hollow.saveConfig()
  poll()
end

poll()
local timer = os.startTimer(1)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    poll()
    timer = os.startTimer(1)
  elseif e == "redstone" then
    poll()
  end
end
