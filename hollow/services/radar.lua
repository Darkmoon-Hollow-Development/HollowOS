-- HollowOS service: Create: Radars.
-- Reads every radar connected to this computer (Radar Bearing with dishes, stationary or plane
-- radars: anything with getTracks + getRange) and merges what they see. Alerts when something new
-- that matters shows up: hostile mobs, other players, projectiles, ships and contraptions.
--
-- A track (from the mod): position {x,y,z}, velocity {x,y,z}, category (PLAYER, MOB, HOSTILE,
-- ANIMAL, VS2, PROJECTILE, CONTRAPTION, ITEM, MISC), id, scannedTime, entityType ("entity.minecraft.zombie").

local POLL = 0.5
local FORGET = 4      -- seconds before a track that stopped showing up is dropped

local cfg = hollow.config
cfg.radar = cfg.radar or {}
local rc = cfg.radar
if rc.alerts == nil then rc.alerts = { PLAYER = true, PROJECTILE = true, VS2 = true } end
-- 1.23.3: mobs are only shown on the scope, never alerted
if not rc.mobsQuiet then
  rc.alerts.HOSTILE, rc.alerts.MOB, rc.alerts.ANIMAL = nil, nil, nil
  rc.mobsQuiet = true
  hollow.saveConfig()
end

local rd = { radars = {}, tracks = {}, list = {}, counts = {}, updated = nil, origin = nil, log = {} }
-- The perimeter: a ring around the radar. A player (not trusted) or a ship crossing it alerts,
-- even if their type's alert is off, and can lock the base down.
rc.zone = rc.zone or { radius = nil, lockdown = false }
local inside = {} -- id -> true while inside the perimeter
local logged = {} -- id -> true while it's in range, so each visit is logged once
hollow.radar = rd

local function has(methods, m) for _, x in ipairs(methods) do if x == m then return true end end end

local NAMES = {
  PLAYER = "Player", MOB = "Mob", HOSTILE = "Hostile", ANIMAL = "Animal", VS2 = "Ship",
  PROJECTILE = "Projectile", CONTRAPTION = "Contraption", ITEM = "Item", MISC = "Other",
}
rd.CATEGORY_NAMES = NAMES

-- "entity.minecraft.zombie" -> "Zombie"
function rd.prettyType(t)
  t = tostring(t or "")
  local last = t:match("([%w_]+)$") or t
  last = last:gsub("_", " ")
  return (last:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end

local function findRadars()
  local list = {}
  for _, n in ipairs(peripheral.getNames()) do
    local m = peripheral.getMethods(n) or {}
    if has(m, "getTracks") and has(m, "getRange") then
      list[#list + 1] = { name = n, bearing = has(m, "getDishCount"), methods = m }
    end
  end
  return list
end

-- names for player tracks, from a Player Detector if there is one
local function playerNames()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "playerDetector" then
      local ok, online = pcall(peripheral.call, n, "getOnlinePlayers")
      if ok and type(online) == "table" then
        local out = {}
        for _, p in ipairs(online) do
          local ok2, pos = pcall(peripheral.call, n, "getPlayerPos", p)
          if ok2 and type(pos) == "table" and pos.x then out[#out + 1] = { name = p, x = pos.x, y = pos.y, z = pos.z } end
        end
        return out
      end
    end
  end
  return {}
end

local seenBefore = {} -- id -> true once alerted

local function trusted(name)
  if not name then return false end
  if cfg.user and cfg.user:lower() == name:lower() then return true end
  for _, t in ipairs((cfg.intruders and cfg.intruders.trusted) or {}) do if t:lower() == name:lower() then return true end end
  return false
end

local function poll()
  local radars = findRadars()
  local now = os.clock()
  local players = nil
  for _, r in ipairs(radars) do
    local function call(m, ...) local ok, v = pcall(peripheral.call, r.name, m, ...); if ok then return v end; return nil end
    r.range = tonumber(call("getRange")) or 0
    r.pos = call("getPosition")
    if r.bearing then
      r.rotation = tonumber(call("getRotation"))
      r.speed = tonumber(call("getRotationSpeed"))
      r.dishes = tonumber(call("getDishCount"))
    end
    local tracks = call("getTracks")
    r.count = type(tracks) == "table" and #tracks or 0
    for _, t in ipairs(type(tracks) == "table" and tracks or {}) do
      if type(t) == "table" and t.id and type(t.position) == "table" then
        local e = rd.tracks[t.id] or {}
        e.id, e.category, e.entityType = t.id, tostring(t.category or "MISC"), t.entityType
        e.pos, e.vel = t.position, t.velocity or { x = 0, y = 0, z = 0 }
        e.seen, e.radar = now, r.name
        e.label = rd.prettyType(t.entityType)
        if e.category == "PLAYER" and not e.player then
          players = players or playerNames()
          for _, p in ipairs(players) do
            local dx, dy, dz = p.x - e.pos.x, p.y - e.pos.y, p.z - e.pos.z
            if dx * dx + dy * dy + dz * dz < 9 then e.player = p.name end
          end
        end
        if e.player then e.label = e.player end
        rd.tracks[t.id] = e
      end
    end
  end
  rd.radars = radars
  -- the centre of the scope: the first radar (or the one with the longest range)
  table.sort(radars, function(a, b) return (a.range or 0) > (b.range or 0) end)
  rd.origin = radars[1] and radars[1].pos or rd.origin
  rd.range = radars[1] and radars[1].range or 0
  -- drop old tracks, count, list nearest first
  local list, counts, fresh = {}, {}, {}
  local o = rd.origin or { x = 0, y = 0, z = 0 }
  for id, e in pairs(rd.tracks) do
    if now - e.seen > FORGET then rd.tracks[id] = nil
    else
      local dx, dz = e.pos.x - o.x, e.pos.z - o.z
      e.dist = math.sqrt(dx * dx + dz * dz)
      e.bearing = (math.deg((math.atan2 or math.atan)(dx, -dz)) + 360) % 360 -- 0 = north, 90 = east
      e.height = e.pos.y - (o.y or 0)
      e.speed = math.sqrt((e.vel.x or 0) ^ 2 + (e.vel.y or 0) ^ 2 + (e.vel.z or 0) ^ 2) * 20 -- blocks per second
      list[#list + 1] = e
      counts[e.category] = (counts[e.category] or 0) + 1
      -- the contact log: everything that came into range, newest first
      if not logged[id] and e.category ~= "ITEM" then
        logged[id] = true
        local dirs = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
        table.insert(rd.log, 1, { time = textutils.formatTime(os.time(), false), day = os.day(), label = e.label,
          category = e.category, dist = math.floor(e.dist), dir = dirs[math.floor((e.bearing + 22.5) / 45) % 8 + 1] })
        while #rd.log > 60 do table.remove(rd.log) end
      end
      -- alert once per contact
      if rc.alerts[e.category] and not seenBefore[id] and not (e.category == "PLAYER" and trusted(e.player)) then
        seenBefore[id] = true
        fresh[#fresh + 1] = e
      end
    end
  end
  -- one alert for everything new this time round
  if #fresh > 0 then
    table.sort(fresh, function(a, b) return a.dist < b.dist end)
    local dirs = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
    local e = fresh[1]
    local dir = dirs[math.floor((e.bearing + 22.5) / 45) % 8 + 1]
    local text = "Radar: " .. (NAMES[e.category] or e.category) .. " " .. e.label .. ", " .. math.floor(e.dist) .. " m " .. dir
    if #fresh > 1 then text = text .. " (+" .. (#fresh - 1) .. " more)" end
    local bad = false
    for _, f in ipairs(fresh) do if f.category == "HOSTILE" or f.category == "PROJECTILE" or f.category == "PLAYER" then bad = true end end
    hollow.notify(text, 6)
    if hollow.security then pcall(hollow.security.addLog, text, bad and "alert" or "info") end
  end
  for id in pairs(seenBefore) do if not rd.tracks[id] then seenBefore[id] = nil end end
  for id in pairs(logged) do if not rd.tracks[id] then logged[id] = nil end end
  -- the perimeter
  local R = rc.zone.radius
  if R and R > 0 then
    for _, e in ipairs(list) do
      local intruder = (e.category == "PLAYER" and not trusted(e.player)) or e.category == "VS2"
      if intruder and e.dist <= R and not inside[e.id] then
        inside[e.id] = true
        local text = "Perimeter: " .. (NAMES[e.category] or e.category) .. " " .. e.label .. " is " .. math.floor(e.dist) .. " m away"
        hollow.notify(text, 8)
        if hollow.security then
          pcall(hollow.security.addLog, text, "alert")
          if rc.zone.lockdown and not hollow.security.locked then pcall(hollow.security.lock, "Radar perimeter: " .. e.label) end
        end
        os.queueEvent("hollow_radar_perimeter", e.label)
      elseif inside[e.id] and e.dist > R + 2 then
        inside[e.id] = nil
      end
    end
  end
  for id in pairs(inside) do if not rd.tracks[id] then inside[id] = nil end end
  table.sort(list, function(a, b) return a.dist < b.dist end)
  rd.list, rd.counts = list, counts
  rd.updated = now
  os.queueEvent("hollow_radar")
end

-- Weapons: yaw / pitch / fire controllers, if any are connected
function rd.weapons()
  local out = {}
  for _, n in ipairs(peripheral.getNames()) do
    local m = peripheral.getMethods(n) or {}
    if has(m, "fireOn") then out[#out + 1] = { name = n, kind = "fire" }
    elseif has(m, "setAngle") and has(m, "stopAuto") then
      local kind = (peripheral.hasType(n, "create_radar:pitch_controller") and "pitch")
        or (peripheral.hasType(n, "create_radar:yaw_controller") and "yaw") or "aim"
      out[#out + 1] = { name = n, kind = kind }
    end
  end
  return out
end

local timer = os.startTimer(0.2)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    pcall(poll)
    timer = os.startTimer(POLL)
  end
end
