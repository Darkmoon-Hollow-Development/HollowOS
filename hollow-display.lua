-- HollowOS Display  |  Darkmoon Hollow Development
-- Runs on a separate computer with monitors and a wireless or ender modem, and shows
-- the status boards that a HollowOS computer sends it. Pick each monitor's board in
-- HollowOS's Monitors app; this computer needs no setup beyond the display code.
--
-- Usage:  hollow-display          start (asks for the display code the first time)
--         hollow-display reset    forget the display code

local PROTOCOL = "hollow_display"
local REPO = "Darkmoon-Hollow-Development/HollowOS"
local BRANCH = "main"
local UPDATE_EVERY = 6 * 3600 -- seconds
local CODE_FILE = "/.hollow-display-code"
local HELLO_EVERY = 10

local args = { ... }
if args[1] == "reset" then
  fs.delete(CODE_FILE)
  print("Display code forgotten.")
  return
end

local function status(lines, colour)
  term.setBackgroundColour(colours.black)
  term.clear()
  term.setCursorPos(1, 1)
  if term.isColour() then term.setTextColour(colours.purple) end
  print("HollowOS Display")
  term.setTextColour(colour or colours.white)
  for _, l in ipairs(lines) do print(l) end
  term.setTextColour(colours.lightGrey)
  print()
  print("Ctrl+T to stop.")
end

-- modem
local function openModems()
  local any = false
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" then
      if not rednet.isOpen(n) then rednet.open(n) end
      any = true
    end
  end
  return any
end
if not openModems() then
  status({ "This computer needs a modem.", "Use a wireless or ender modem to reach", "the HollowOS computer." }, colours.red)
  return
end

-- display code
local code
if fs.exists(CODE_FILE) then
  local f = fs.open(CODE_FILE, "r"); code = f.readAll(); f.close()
end
if not code or code == "" then
  status({ "Display code (set in HollowOS:", "Monitors app, Set display code):" })
  write("> ")
  code = read("*")
  local f = fs.open(CODE_FILE, "w"); f.write(code); f.close()
end

-- monitors
local mons = {}
local known = {} -- name -> "scale w h" we last left it at, to ignore our own monitor_resize events
local palette = nil
local function remember(n, m)
  local w, h = m.getSize()
  known[n] = m.getTextScale() .. " " .. w .. " " .. h
end
local function scanMonitors()
  mons = {}
  local list = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "monitor" then
      local m = peripheral.wrap(n)
      local cur = m.getTextScale()
      local sizes = {}
      for sc = 0.5, 5, 0.5 do
        m.setTextScale(sc)
        local w, h = m.getSize()
        sizes[tostring(sc)] = { w, h }
      end
      m.setTextScale(cur)
      remember(n, m)
      if palette then for col, hex in pairs(palette) do m.setPaletteColour(tonumber(col) or col, hex) end end
      mons[n] = m
      list[#list + 1] = { name = n, colour = m.isColour(), sizes = sizes }
    end
  end
  return list
end

local screens = scanMonitors()
local server = nil
local lastFrame = nil
local state = "Looking for HollowOS..."

local function hello()
  rednet.broadcast({ type = "hello", code = code, label = os.getComputerLabel(), screens = screens }, PROTOCOL)
end

local function show()
  local names = {}
  for n in pairs(mons) do names[#names + 1] = n end
  table.sort(names)
  local lines = { state, "", "Monitors: " .. (#names > 0 and table.concat(names, ", ") or "none attached") }
  if lastFrame then lines[#lines + 1] = "Last update: " .. textutils.formatTime(os.time(), false) end
  status(lines, state:find("denied") and colours.red or colours.white)
end

for _, m in pairs(mons) do
  m.setBackgroundColour(colours.black)
  m.clear()
end
hello()
show()
local helloTimer = os.startTimer(HELLO_EVERY)

-- Updates this program from HollowOS's GitHub repo, when the internet is allowed.
local function selfUpdate()
  if not http then return end
  local base = "https://raw.githubusercontent.com/" .. REPO .. "/" .. BRANCH .. "/"
  local ok, res = pcall(http.get, { url = base .. "hollow-display.lua?t=" .. os.epoch("utc"), binary = true })
  if not ok or not res then return end
  local src = res.readAll() or ""
  res.close()
  local me = shell and shell.getRunningProgram() or "hollow-display.lua"
  local f = fs.open("/" .. me, "rb")
  local cur = f and f.readAll() or ""
  if f then f.close() end
  if #src < 500 or src == cur or not load(src, "hollow-display", "t", {}) then return end
  f = fs.open("/" .. me, "wb")
  f.write(src)
  f.close()
  status({ "HollowOS Display updated. Restarting..." }, colours.lime)
  sleep(2)
  os.reboot()
end
local updateTimer = os.startTimer(30)

while true do
  local e, a, b, c = os.pullEvent()
  if e == "timer" and a == updateTimer then
    selfUpdate()
    updateTimer = os.startTimer(UPDATE_EVERY)
  elseif e == "timer" and a == helloTimer then
    hello()
    if lastFrame and os.clock() - lastFrame > HELLO_EVERY * 3 then
      state = "Lost HollowOS, still looking..."
      show()
    end
    helloTimer = os.startTimer(HELLO_EVERY)
  elseif e == "rednet_message" and c == PROTOCOL and type(b) == "table" then
    if b.type == "denied" then
      state = "HollowOS denied: " .. tostring(b.reason) .. ". Run 'hollow-display reset' to change the code."
      show()
    elseif b.type == "welcome" then
      server = a
      palette = b.palette
      for _, m in pairs(mons) do
        if palette then for col, hex in pairs(palette) do m.setPaletteColour(tonumber(col) or col, hex) end end
      end
      state = "Connected to HollowOS (computer #" .. a .. ")"
      show()
    elseif b.type == "frame" and a == server then
      local m = mons[b.mon]
      if m then
        if m.getTextScale() ~= b.scale then m.setTextScale(b.scale); remember(b.mon, m) end
        local w, h = m.getSize()
        if b.w ~= w or b.h ~= h then
          -- the monitor changed size: tell HollowOS again
          screens = scanMonitors()
          hello()
        else
          if b.clear then
            m.setBackgroundColour(colours.black)
            m.clear()
          end
          for y, row in pairs(b.rows or {}) do
            m.setCursorPos(1, tonumber(y))
            m.blit(row[1], row[2], row[3])
          end
        end
        local first = not lastFrame
        lastFrame = os.clock()
        if first then show() end
      end
    end
  elseif e == "monitor_touch" and server and mons[a] then
    -- taps go back to HollowOS (for the storage board's page arrows)
    rednet.send(server, { type = "touch", code = code, mon = a, x = b, y = c }, PROTOCOL)
  elseif e == "monitor_resize" and mons[a] and known[a] then
    -- setting the text scale fires this too: only look again if the size really changed
    local m = mons[a]
    local w, h = m.getSize()
    if known[a] ~= m.getTextScale() .. " " .. w .. " " .. h then
      screens = scanMonitors()
      hello()
      show()
    end
  elseif e == "peripheral" or e == "peripheral_detach" or e == "monitor_resize" then
    openModems()
    screens = scanMonitors()
    hello()
    show()
  end
end
