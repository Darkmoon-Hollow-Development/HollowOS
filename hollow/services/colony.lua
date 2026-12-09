-- HollowOS service: a MineColonies colony, read through an Advanced Peripherals Colony
-- Integrator (peripheral "colonyIntegrator", placed inside the colony's borders).
-- Optional: sends the colony's requested items from Refined Storage (RS Bridge) into a chest
-- next to the bridge, for a courier to pick up (for example a warehouse rack or a hut's chest).

local cfg = hollow.config
local POLL = 10

cfg.colony = cfg.colony or {}
local cc = cfg.colony
if cc.autoSend == nil then cc.autoSend = false end
cc.sendSide = cc.sendSide or "up"   -- which side of the RS Bridge the delivery chest is on
-- cc.sendTo: an inventory on the network (a warehouse rack, a chest) to use instead of a side

local col = {
  name = nil, err = nil, updated = nil,
  happiness = nil, citizens = {}, amount = 0, max = 0, graves = 0, sites = 0,
  underAttack = false, underRaid = false, active = true, location = nil, style = nil,
  buildings = {}, workOrders = {}, requests = {}, visitors = {},
  idle = 0, hungry = 0, hurt = 0,
}
hollow.colony = col
local sent = {} -- request id -> os.clock() when we sent items for it

local function find()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "colonyIntegrator" then return peripheral.wrap(n), n end
  end
end

local function call(p, m, ...)
  if not p[m] then return nil end
  local ok, v = pcall(p[m], ...)
  if ok then return v end
  return nil, v
end

local function log(text, kind) if hollow.security then hollow.security.addLog(text, kind) end end

local function itemOf(req)
  local it = type(req.items) == "table" and req.items[1]
  return it and it.name, it and (it.displayName or it.name)
end

-- Sends what Refined Storage has of a request. Returns how many went, or nil and why.
function col.send(req)
  local rs = hollow.storage
  if not rs or rs.err then return nil, "No RS Bridge" end
  local name = itemOf(req)
  if not name then return nil, "This request isn't for a specific item" end
  local have = rs.amount(name)
  if have <= 0 then return nil, "None in storage" end
  local count = math.min(have, req.count or 1)
  -- until a target is picked in the app, prefer a Warehouse rack, then a Stash, on the network
  if not cc.sendTo and not cc.picked then
    local auto = col.colonyInventory()
    if auto then cc.sendTo = auto; hollow.saveConfig() end
  end
  local n, err = rs.export(name, count, cc.sendTo or cc.sendSide)
  if (not n or n == 0) and not cc.sendTo and err and err:find("^No chest") then
    -- nothing on that side: try the bridge's other sides and remember the one with a chest
    for _, side in ipairs({ "up", "down", "north", "south", "east", "west" }) do
      if side ~= cc.sendSide then
        local n2, err2 = rs.export(name, count, side)
        if n2 and n2 > 0 then
          cc.sendSide = side
          hollow.saveConfig()
          n, err = n2, nil
          break
        elseif err2 and not err2:find("^No chest") then
          err = err2 -- there is something there, but it couldn't take the items (full?)
        end
      end
    end
    if (not n or n == 0) and err and err:find("^No chest") then
      err = "No chest touches the RS Bridge on any side. Put one next to it, or pick a rack under To:"
    end
  end
  if n and n > 0 then
    sent[req.id] = os.clock()
    log("Colony: sent " .. n .. " " .. col.label(req) .. " for " .. tostring(req.target), "info")
    return n
  end
  return nil, err or ("Couldn't send it to " .. col.target())
end

-- Every open request: send what storage has, and ask the network to craft what it doesn't.
-- Returns how many requests got items, and how many got a craft started.
function col.sendAll()
  local rs = hollow.storage
  local sentN, craftN = 0, 0
  for _, req in ipairs(col.requests) do
    if not sent[req.id] then
      local n = col.send(req)
      if n then sentN = sentN + 1
      elseif rs and not rs.err then
        local name = itemOf(req)
        local e = name and rs.byName[name]
        if name and (not e or e.craftable ~= false) and rs.craft(name, req.count or 1) then
          craftN = craftN + 1
          sent[req.id] = os.clock() - 50 -- try sending again in a little while, once it's crafted
        end
      end
    end
  end
  return sentN, craftN
end

-- A MineColonies Warehouse rack (best) or Stash connected to this computer, or nil.
function col.colonyInventory()
  local stash
  for _, n in ipairs(peripheral.getNames()) do
    local t = tostring(peripheral.getType(n))
    if peripheral.hasType(n, "inventory") then
      if t:find("rack") or n:find("rack") then return n end
      if t:find("stash") or n:find("stash") then stash = stash or n end
    end
  end
  return stash
end

-- Where requested items go, in words.
function col.target()
  if cc.sendTo then return cc.sendTo end
  return "the chest on the RS Bridge's " .. cc.sendSide .. " side"
end

local wasAttacked = false
local function refresh()
  local p, name = find()
  if not p then
    col.err, col.name = "No Colony Integrator attached", nil
    os.queueEvent("hollow_colony")
    return
  end
  local inColony = call(p, "isInColony")
  if not inColony then
    col.err = "The Colony Integrator isn't inside a colony (or you don't have permission in it)"
    os.queueEvent("hollow_colony")
    return
  end
  col.err = nil
  col.integrator = name
  col.name = call(p, "getColonyName")
  col.id = call(p, "getColonyID")
  col.style = call(p, "getColonyStyle")
  col.active = call(p, "isActive") ~= false
  col.happiness = call(p, "getHappiness")
  col.amount = call(p, "amountOfCitizens") or 0
  col.max = call(p, "maxOfCitizens") or 0
  col.graves = call(p, "amountOfGraves") or 0
  col.sites = call(p, "amountOfConstructionSites") or 0
  col.underAttack = call(p, "isUnderAttack") == true
  col.underRaid = call(p, "isUnderRaid") == true
  col.location = call(p, "getLocation")
  col.citizens = call(p, "getCitizens") or {}
  col.buildings = call(p, "getBuildings") or {}
  col.workOrders = call(p, "getWorkOrders") or {}
  col.requests = call(p, "getRequests") or {}
  col.visitors = call(p, "getVisitors") or {}
  col.updated = os.clock()

  col.idle, col.hungry, col.hurt = 0, 0, 0
  for _, c in ipairs(col.citizens) do
    if c.isIdle and c.work then col.idle = col.idle + 1 end
    if c.betterFood or (c.saturation and c.saturation < 4) then col.hungry = col.hungry + 1 end
    if c.health and c.maxHealth and c.health < c.maxHealth * 0.5 then col.hurt = col.hurt + 1 end
  end
  table.sort(col.buildings, function(a, b) return tostring(a.name) < tostring(b.name) end)
  table.sort(col.citizens, function(a, b) return tostring(a.name) < tostring(b.name) end)

  -- raids and attacks
  local attacked = col.underAttack or col.underRaid
  if attacked and not wasAttacked then
    local what = col.underRaid and "raid" or "attack"
    hollow.notify("Colony under " .. what .. "!", 8)
    log((col.name or "Colony") .. " is under " .. what, "alert")
    os.queueEvent("hollow_colony_raid")
  elseif wasAttacked and not attacked then
    log((col.name or "Colony") .. ": the " .. "attack is over", "ok")
  end
  wasAttacked = attacked

  -- send requested items from storage
  if cc.autoSend then
    for _, req in ipairs(col.requests) do
      if req.id and not sent[req.id] then col.send(req) end
    end
  end
  -- forget requests that are done
  local open = {}
  for _, req in ipairs(col.requests) do if req.id then open[req.id] = true end end
  for id in pairs(sent) do if not open[id] then sent[id] = nil end end

  os.queueEvent("hollow_colony")
end

-- A request's item name without the count MineColonies puts in front ("16 Iron Ingot").
function col.label(req)
  local it = type(req.items) == "table" and req.items[1]
  local n = (it and it.displayName) or tostring(req.name or "?")
  return (n:gsub("^%d+%s*x?%s+", ""))
end

function col.wasSent(req) return req.id and sent[req.id] ~= nil end
function col.refresh() os.queueEvent("hollow_colony_poll") end

refresh()
local timer = os.startTimer(POLL)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    refresh()
    timer = os.startTimer(POLL)
  elseif e == "hollow_colony_poll" or e == "peripheral" or e == "peripheral_detach" then
    refresh()
  end
end
