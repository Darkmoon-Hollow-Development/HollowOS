-- HollowOS service: reads a Refined Storage network through an Advanced Peripherals RS Bridge.
-- Works with the bridge from Advanced Peripherals 0.7 ("rsBridge", items have .amount)
-- and 0.8+ ("rs_bridge", items have .count).

local cfg = hollow.config
local POLL = 5

cfg.storage = cfg.storage or {}
local st = cfg.storage
st.watch = st.watch or {}  -- { { name = "minecraft:iron_ingot", label = "Iron Ingot", min = 64 }, ... }

local rs = {
  bridge = nil, name = nil,
  items = {},       -- sorted by amount, high to low: { name, label, amount, craftable }
  byName = {},
  energy = nil, maxEnergy = nil, usage = nil,
  used = nil, total = nil,
  updated = nil, err = nil,
  low = {},         -- [item name] = true while a watched item is under its minimum
}
hollow.storage = rs

local function find()
  for _, n in ipairs(peripheral.getNames()) do
    local t = peripheral.getType(n)
    if t == "rsBridge" or t == "rs_bridge" then return peripheral.wrap(n), n end
  end
  -- Applied Energistics 2 through an ME Bridge works the same way
  for _, n in ipairs(peripheral.getNames()) do
    local t = peripheral.getType(n)
    if t == "meBridge" or t == "me_bridge" then return peripheral.wrap(n), n end
  end
end

local function call(fn, ...)
  if not rs.bridge or not rs.bridge[fn] then return nil end
  local ok, a = pcall(rs.bridge[fn], ...)
  if ok then return a end
end

local function refresh()
  rs.bridge, rs.name = find()
  if not rs.bridge then
    rs.err = "No RS Bridge or ME Bridge attached"
    rs.items, rs.byName = {}, {}
    os.queueEvent("hollow_storage")
    return
  end
  local list = call("listItems") or call("getItems")
  if type(list) ~= "table" then
    rs.err = "RS network not answering (is the bridge powered and connected?)"
    os.queueEvent("hollow_storage")
    return
  end
  local items, byName, sum = {}, {}, 0
  for _, it in pairs(list) do
    local n = it.amount or it.count or 0
    local key = it.name or "?"
    local e = byName[key]
    if e then e.amount = e.amount + n
    else
      local label = it.displayName or key
      label = label:gsub("^%s*%[", ""):gsub("%]%s*$", "")
      e = { name = key, label = label, amount = n, craftable = it.isCraftable }
      byName[key] = e
      items[#items + 1] = e
    end
    sum = sum + n
  end
  table.sort(items, function(a, b) return a.amount > b.amount end)
  rs.items, rs.byName = items, byName
  rs.energy = call("getEnergyStorage")
  rs.maxEnergy = call("getMaxEnergyStorage")
  rs.usage = call("getEnergyUsage")
  rs.used = call("getUsedItemStorage") or sum
  rs.total = call("getTotalItemStorage") or call("getMaxItemDiskStorage")
  rs.updated = os.clock()
  rs.err = nil

  -- low-stock alerts, once per drop below the minimum
  for _, w in ipairs(st.watch) do
    local have = byName[w.name] and byName[w.name].amount or 0
    if w.min and have < w.min then
      if not rs.low[w.name] then
        rs.low[w.name] = true
        hollow.notify("Low: " .. (w.label or w.name) .. " (" .. have .. ")", 4)
        if hollow.security then hollow.security.addLog("Low stock: " .. (w.label or w.name) .. " " .. have .. "/" .. w.min, "info") end
      end
    else
      rs.low[w.name] = nil
    end
    -- auto-craft: top it back up to the minimum (once a minute at most per item)
    if w.auto and w.min and have < w.min and byName[w.name] ~= nil and (byName[w.name].craftable ~= false) then
      local now = os.epoch("utc")
      if not w.lastCraft or now - w.lastCraft > 60000 then
        local busy = false
        if rs.bridge.isItemCrafting then
          local okB, b = pcall(rs.bridge.isItemCrafting, { name = w.name })
          busy = okB and b == true
        end
        if not busy then
          local want = math.min(w.min - have, 1024)
          local ok = rs.craft(w.name, want)
          w.lastCraft = now
          if ok then
            hollow.notify("Auto-crafting " .. want .. " " .. (w.label or w.name), 4)
            if hollow.security then hollow.security.addLog("Auto-craft: " .. want .. " " .. (w.label or w.name), "info") end
          end
        end
      end
    end
  end
  os.queueEvent("hollow_storage")
end

-- For apps ---------------------------------------------------------------------

function rs.amount(name) return rs.byName[name] and rs.byName[name].amount or 0 end

-- Sends items to the inventory on the given side of the RS Bridge (not the computer).
-- Sends items out of RS. `target` is a side of the RS Bridge ("up", "north"...) or the name of
-- an inventory on this computer's network ("minecraft:chest_0", "minecolonies:rack_2").
local SIDES = { up = true, down = true, north = true, south = true, east = true, west = true,
  top = true, bottom = true, left = true, right = true, front = true, back = true }
function rs.export(name, count, target)
  if not rs.bridge then return 0, "No RS Bridge" end
  local byName = not SIDES[target]
  local fn = byName and rs.bridge.exportItemToPeripheral or rs.bridge.exportItem
  if not fn then return 0, "This RS Bridge can't send to " .. tostring(target) end
  local ok, n, err = pcall(fn, { name = name, count = count }, target)
  if not ok then return 0, tostring(n) end
  if err == "INVALID_TARGET" then
    err = byName and ("Can't find the inventory " .. target .. " (is its wired modem red?)")
      or ("No chest on the RS Bridge's " .. target .. " side")
  end
  os.queueEvent("hollow_storage_poll")
  return n or 0, err
end

-- Inventories on this computer's network, for picking where exports go.
function rs.inventories()
  local list = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.hasType(n, "inventory") and n ~= rs.name then list[#list + 1] = n end
  end
  table.sort(list)
  return list
end

function rs.craft(name, count)
  if not rs.bridge then return false, "No RS Bridge" end
  local ok, res, err = pcall(rs.bridge.craftItem, { name = name, count = count })
  if not ok then return false, tostring(res) end
  return res ~= false and res ~= nil, err
end

function rs.isWatched(name)
  for i, w in ipairs(st.watch) do if w.name == name then return i end end
end

function rs.setWatch(name, label, min, auto)
  local i = rs.isWatched(name)
  if min == false then
    if i then table.remove(st.watch, i) end
  elseif i then st.watch[i].min = min; st.watch[i].auto = auto or nil
  else st.watch[#st.watch + 1] = { name = name, label = label, min = min, auto = auto or nil } end
  rs.low[name] = nil
  hollow.saveConfig()
  os.queueEvent("hollow_storage_poll")
end

function rs.refresh() os.queueEvent("hollow_storage_poll") end

refresh()
local timer = os.startTimer(POLL)
while true do
  local e, a = os.pullEvent()
  if (e == "timer" and a == timer) then
    refresh()
    timer = os.startTimer(POLL)
  elseif e == "hollow_storage_poll" or e == "peripheral" or e == "peripheral_detach" then
    refresh()
  end
end
