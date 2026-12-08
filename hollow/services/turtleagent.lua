-- HollowOS service, on turtles only: reports this turtle to the Turtles app on other HollowOS
-- computers and carries out their commands. Uses the share code from Alerts > Share, so only
-- your own computers can see or drive it. Does nothing until a share code is set.
if not turtle then return end

local PROTOCOL = "hollow_turtle"
local cfg = hollow.config
local busy = nil      -- name of a program running in a tab, if any
local pos = nil       -- last GPS fix
local lastError = nil
local lastKey, lastResult = nil, nil

local function code() return cfg.share and cfg.share.code end

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
  return rednet.isOpen()
end

local function status()
  local items, slots = 0, 0
  for i = 1, 16 do
    local n = turtle.getItemCount(i)
    if n > 0 then items = items + n; slots = slots + 1 end
  end
  local sel = turtle.getItemDetail(turtle.getSelectedSlot())
  return {
    code = code(), kind = "status", id = os.getComputerID(),
    label = os.getComputerLabel() or ("Turtle #" .. os.getComputerID()),
    fuel = turtle.getFuelLevel(), fuelLimit = turtle.getFuelLimit(),
    items = items, slots = slots, selected = turtle.getSelectedSlot(), holding = sel and sel.name or nil,
    pos = pos, busy = busy, err = lastError,
  }
end

local MOVES = {
  forward = turtle.forward, back = turtle.back, up = turtle.up, down = turtle.down,
  left = turtle.turnLeft, right = turtle.turnRight,
  dig = turtle.dig, digUp = turtle.digUp, digDown = turtle.digDown,
  place = turtle.place, placeUp = turtle.placeUp, placeDown = turtle.placeDown,
  suck = turtle.suck, drop = turtle.drop,
}
-- programs a remote may start (from the ROM's turtle programs)
local PROGRAMS = { excavate = true, tunnel = true, refuel = true, go = true, turn = true, dance = true }

local function refuelAll()
  local before = turtle.getFuelLevel()
  local keep = turtle.getSelectedSlot()
  for i = 1, 16 do
    if turtle.getItemCount(i) > 0 then turtle.select(i); turtle.refuel() end
  end
  turtle.select(keep)
  return turtle.getFuelLevel() - before
end

local function handle(msg)
  local c = msg.cmd
  if MOVES[c] then
    if busy then return false, "Busy running " .. busy end
    local ok, err = MOVES[c]()
    return ok, err
  elseif c == "refuel" then
    if busy then return false, "Busy running " .. busy end
    local got = refuelAll()
    return got > 0, got > 0 and ("+" .. got .. " fuel") or "Nothing to burn"
  elseif c == "select" then
    local s = tonumber(msg.slot)
    if s and s >= 1 and s <= 16 then turtle.select(s); return true end
    return false, "Bad slot"
  elseif c == "run" then
    if busy then return false, "Already running " .. busy end
    local prog = tostring(msg.program or "")
    if not PROGRAMS[prog] then return false, prog .. " isn't allowed" end
    local path = shell and shell.resolveProgram and shell.resolveProgram(prog) or ("/rom/programs/turtle/" .. prog .. ".lua")
    if not path or not fs.exists(path) then return false, "No program " .. prog end
    busy = prog .. (msg.args and #msg.args > 0 and (" " .. table.concat(msg.args, " ")) or "")
    local args = msg.args or {}
    hollow.launch(prog, function()
      local fn, err = loadfile(path, nil, setmetatable({ shell = shell }, { __index = _G }))
      if not fn then error(err, 0) end
      local ok, e = pcall(fn, table.unpack(args))
      busy = nil
      os.queueEvent("hollow_turtle_done", ok and "ok" or tostring(e))
      if not ok then error(e, 0) end
    end)
    return true, "Started " .. busy
  elseif c == "stop" then
    if not busy then return false, "Nothing running" end
    for _, p in ipairs(hollow.processes()) do
      if busy:find("^" .. p.title) then pcall(hollow.kill, p.pid) end
    end
    busy = nil
    return true, "Stopped"
  end
  return false, "Unknown command"
end

openModems()
local tick = os.startTimer(1)
local count = 0
while true do
  local e, a, b, c = os.pullEvent()
  if e == "timer" and a == tick then
    count = count + 1
    if code() and openModems() then
      -- a GPS fix now and then (gps.locate waits up to a second, so only every 10 s)
      if count % 10 == 1 and gps then
        local x, y, z = gps.locate(0.5)
        if x then pos = { x = math.floor(x), y = math.floor(y), z = math.floor(z) } end
      end
      if count % 3 == 0 then rednet.broadcast(status(), PROTOCOL) end
    end
    tick = os.startTimer(1)
  elseif e == "rednet_message" and c == PROTOCOL then
    local from, msg = a, b
    if type(msg) == "table" and msg.kind == "command" and code() and msg.code == code() and msg.to == os.getComputerID() then
      -- a resend of the last command (its reply got lost): answer again, don't move twice
      local key = tostring(from) .. ":" .. tostring(msg.seq)
      if key ~= lastKey then
        local ok, ok2, info = pcall(handle, msg)
        if not ok then ok2, info = false, tostring(ok2) end
        lastError = (not ok2) and info or nil
        lastKey, lastResult = key, { ok = ok2, info = info }
      end
      rednet.send(from, { code = code(), kind = "reply", id = os.getComputerID(), seq = msg.seq,
        ok = lastResult.ok, info = lastResult.info, status = status() }, PROTOCOL)
    end
  elseif e == "hollow_turtle_done" then
    busy = nil
    lastError = a ~= "ok" and a or nil
    if code() then rednet.broadcast(status(), PROTOCOL) end
  elseif e == "peripheral" then
    openModems()
  end
end
