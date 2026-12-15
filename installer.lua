-- HollowOS 1.44.0 installer  |  Darkmoon Hollow Development
-- Usage:  installer            install or update HollowOS
--         installer display    set this computer up as a HollowOS Display (remote monitors)
--         installer uninstall  remove HollowOS (keeps your other files)

local VERSION = "1.44.0"
local FILES = {
  { path = "hollow/boot.lua", data = [[
-- HollowOS boot: splash, first-run setup, login, then the desktop.
-- Darkmoon Hollow Development

local ROOT = "/hollow"
local VERSION = "1.44.0"
local CONFIG = ROOT .. "/data/config"
local bootShell = shell

-- An edition (like HollowOS Pocket) ships a profile.lua: its name, version, repo, apps and services.
local PROFILE = nil
if fs.exists(ROOT .. "/profile.lua") then
  local ok, p = pcall(dofile, ROOT .. "/profile.lua")
  if ok and type(p) == "table" then PROFILE = p end
end
if PROFILE and PROFILE.version then VERSION = PROFILE.version end
local NAME = (PROFILE and PROFILE.name) or "HollowOS"

if not term.isColour() then
  print("HollowOS needs an Advanced Computer (colour + mouse).")
  return
end

local theme = dofile(ROOT .. "/lib/theme.lua")
local ui = dofile(ROOT .. "/lib/ui.lua")
local sha256 = dofile(ROOT .. "/lib/sha256.lua")
ui.init(theme)

-- Config ---------------------------------------------------------------------

local defaults = { accent = "moonfire", splash = true, requireLogin = true }

local function loadConfig()
  local cfg
  if fs.exists(CONFIG) then
    local f = fs.open(CONFIG, "r")
    cfg = textutils.unserialize(f.readAll())
    f.close()
  end
  cfg = type(cfg) == "table" and cfg or {}
  -- the edition's own defaults first (a table is copied, so it can be changed later)
  for k, v in pairs(PROFILE and PROFILE.defaults or {}) do
    if cfg[k] == nil then cfg[k] = type(v) == "table" and textutils.unserialize(textutils.serialize(v)) or v end
  end
  for k, v in pairs(defaults) do if cfg[k] == nil then cfg[k] = v end end
  return cfg
end

local config = loadConfig()

local function saveConfig()
  local f = fs.open(CONFIG, "w")
  f.write(textutils.serialize(config))
  f.close()
end

local function newSalt()
  math.randomseed(os.epoch("utc") + os.getComputerID())
  local t = {}
  for i = 1, 16 do t[i] = string.format("%02x", math.random(0, 255)) end
  return table.concat(t)
end

local function setPassword(pw)
  if not pw or pw == "" then
    config.salt, config.hash = nil, nil
  else
    config.salt = newSalt()
    config.hash = sha256(config.salt .. pw)
  end
  saveConfig()
end

local function checkPassword(pw)
  if not config.hash then return true end
  return sha256(config.salt .. (pw or "")) == config.hash
end

-- Accounts. The owner is config.user / config.hash (always an admin). config.users holds the
-- others: { name, salt, hash, role = "admin" | "user" | "guest" }.
config.users = config.users or {}
local ROLES = {
  admin = nil, -- everything
  -- users: everything except changing the computer itself
  user = { settings = false, terminal = false, lua = false, automation = false, monitors = false, devices = false, redstone = false, network = false, store = false },
  -- guests: only harmless apps
  guest = { map = true, world = true, todo = true, images = true, hollywood = true, chat = true, calculator = true, timers = true, whatsnew = true, alerts = true, notes = true, browser = true, messages = true, quests = true, calendar = true },
}
local current = { name = nil, role = "admin" } -- name nil: the owner (config.user, set during setup)

local function accounts()
  local list = { { name = config.user or "owner", role = "admin", owner = true } }
  for _, u in ipairs(config.users) do list[#list + 1] = u end
  return list
end

local function checkAccount(acc, pw)
  if acc.owner then return checkPassword(pw) end
  if not acc.hash then return true end
  return sha256(acc.salt .. (pw or "")) == acc.hash
end

-- Display: the computer's own screen, or a monitor picked in the Monitors app.
local native, displayName = term.native(), nil
if config.display and peripheral.getType(config.display) == "monitor" then
  local mon = peripheral.wrap(config.display)
  if mon.isColour() then
    for _, scale in ipairs({ 1, 0.5 }) do
      mon.setTextScale(scale)
      local w, h = mon.getSize()
      if w >= 39 and h >= 13 then break end
    end
    native, displayName = mon, config.display
  end
end

if displayName then
  -- leave a note on the computer's own screen
  local n = term.native()
  theme.apply(n)
  n.setBackgroundColor(theme.bg)
  n.clear()
  n.setCursorPos(2, 2)
  n.setTextColor(theme.accent)
  n.write("HollowOS")
  n.setTextColor(theme.text)
  n.setCursorPos(2, 4)
  n.write("The desktop is on monitor " .. displayName .. ".")
  n.setCursorPos(2, 5)
  n.write("Touch the monitor; type here.")
  n.setCursorPos(2, 7)
  n.setTextColor(theme.dim)
  n.write("Change it in the Monitors app.")
  -- touching that monitor works like clicking
  local yield = coroutine.yield
  os.pullEventRaw = function(filter)
    while true do
      local ev = table.pack(yield())
      if ev[1] == "monitor_touch" and ev[2] == displayName then
        os.queueEvent("mouse_up", 1, ev[3], ev[4])
        ev = { "mouse_click", 1, ev[3], ev[4], n = 4 }
      end
      if filter == nil or ev[1] == filter or ev[1] == "terminate" then
        return table.unpack(ev, 1, ev.n)
      end
    end
  end
end
term.redirect(native)

theme.setScheme(config.scheme)
theme.apply(native)
theme.setAccent(config.accent)

-- Native-screen helpers ------------------------------------------------------

local W, H = native.getSize()
local hollow -- the API table, filled in further down (the lock screen reads it)

local function starfield()
  ui.fill(1, 1, W, H, theme.bg)
  local seed = 7 + os.getComputerID()
  local function rnd(n) seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n end
  for _ = 1, math.floor(W * H / 22) do
    local x, y = rnd(W) + 1, rnd(H) + 1
    local big = rnd(5) == 0
    ui.text(x, y, big and "+" or ".", big and theme.moon or theme.panel, theme.bg)
  end
end

local function confirmNative(title, msg)
  local prev = term.redirect(native)
  local pe = os.pullEvent
  os.pullEvent = os.pullEventRaw -- Ctrl+T must not kill the desktop
  local ok, r = pcall(ui.confirm, title, msg)
  os.pullEvent = pe
  term.redirect(prev)
  os.queueEvent("hollow_redraw") -- put the desktop back over the box
  return ok and r
end

-- Splash -----------------------------------------------------------------------

local function splash()
  starfield()
  local art = H >= 16 and ui.moonBig or ui.moonSmall
  local top = math.max(1, math.floor((H - (#art + 6)) / 2))
  ui.drawArt(math.floor((W - #art[1]) / 2) + 1, top, art, theme.moon)
  local ty = top + #art + 1
  ui.fill(1, ty, W, 4, theme.bg)
  ui.center(ty, W >= 24 and "D A R K M O O N   H O L L O W" or "DARKMOON HOLLOW", theme.text, theme.bg)
  ui.center(ty + 1, NAME .. " " .. VERSION, theme.accent, theme.bg)
  local bw = math.min(30, W - 6)
  local bx = math.floor((W - bw) / 2) + 1
  ui.fill(bx, ty + 3, bw, 1, theme.panel)
  ui.center(H, "Press S for a safe shell", theme.dim, theme.bg)

  local safe = false
  local step = 0
  local timer = os.startTimer(0.05)
  while step < bw do
    local e, a = os.pullEventRaw()
    if e == "timer" and a == timer then
      step = step + math.max(1, math.floor(bw / 20))
      ui.fill(bx, ty + 3, math.min(step, bw), 1, theme.accent)
      timer = os.startTimer(0.05)
    elseif (e == "key" and a == keys.s) or (e == "char" and a == "s") then
      safe = true
    end
  end
  sleep(0.15)
  return safe
end

-- Login ------------------------------------------------------------------------

-- Draws the login card. Returns the password field position and buttons.
local function loginCard(title, sub)
  starfield()
  local cw = math.min(W - 2, 34)
  local ch = 11
  local cx = math.floor((W - cw) / 2) + 1
  local cy = math.max(1, math.floor((H - ch) / 2))
  ui.fill(cx, cy, cw, ch, theme.panel)
  ui.fill(cx, cy, cw, 1, theme.bar)
  ui.text(cx, cy, " ", nil, theme.accent)
  ui.text(cx + 2, cy, "Darkmoon Hollow", theme.text, theme.bar)
  ui.drawArt(cx + 2, cy + 2, ui.moonSmall, theme.moon, theme.bg)
  ui.text(cx + 10, cy + 2, ui.trunc(title, cw - 12), theme.text, theme.panel)
  ui.text(cx + 10, cy + 3, ui.trunc(sub or "", cw - 12), theme.dim, theme.panel)
  ui.text(cx + 10, cy + 4, ui.trunc(os.getComputerLabel() or ("Computer #" .. os.getComputerID()), cw - 12), theme.dim, theme.panel)
  local field = { x = cx + 2, y = cy + 7, w = cw - 4 }
  ui.text(cx + 2, cy + 6, "Password", theme.dim, theme.panel)
  ui.fill(field.x, field.y, field.w, 1, theme.bg)
  local status = { x = cx + 2, y = cy + 8, w = cw - 4 }
  local btns = ui.buttonRow(cx + 2, cy + 9, {
    { id = "go", label = "Unlock" },
    { id = "reboot", label = "Restart", bg = theme.bg, fg = theme.text },
    { id = "off", label = "Off", bg = theme.bg, fg = theme.err },
  }, cx + cw - 2)
  -- on the lock screen (services running): what's going on, without unlocking
  local bits = {}
  local n = hollow and hollow.notices
  if n and n.unread > 0 then bits[#bits + 1] = { n.unread .. " alert" .. (n.unread == 1 and "" or "s"), colors.yellow } end
  if hollow and hollow.security and hollow.security.locked then bits[#bits + 1] = { "LOCKDOWN", theme.err } end
  local p = hollow and hollow.power
  if p and p.capacity > 0 then
    local pct = math.floor(p.stored / p.capacity * 100)
    bits[#bits + 1] = { "Power " .. pct .. "%", pct < 15 and theme.err or theme.ok }
  end
  local g = hollow and hollow.sgc and hollow.sgc.state
  if g then
    local st = g.incoming and "INCOMING" or (g.open and "open" or (g.dialing and "dialing" or "idle"))
    bits[#bits + 1] = { "Gate " .. st, g.incoming and theme.err or theme.moon }
  end
  local a = hollow and hollow.automation
  if a and #a.intruders > 0 then bits[#bits + 1] = { "Intruder: " .. a.intruders[1], theme.err } end
  local net = hollow and hollow.net
  if net and net.unread and net.unread > 0 then bits[#bits + 1] = { net.unread .. " message" .. (net.unread == 1 and "" or "s"), colors.cyan } end
  if hollow and (hollow.questsReady or 0) > 0 then bits[#bits + 1] = { hollow.questsReady .. " quest" .. (hollow.questsReady == 1 and "" or "s") .. " ready", colors.yellow } end
  -- the day and time above the card, like a Windows lock screen
  if hollow and cy >= 3 then
    local t = textutils.formatTime(os.time(), false) .. "  Day " .. os.day()
    ui.text(math.floor((W - #t) / 2) + 1, math.max(1, cy - 2), t, theme.text, theme.bg)
  end
  if #bits > 0 then
    ui.fill(1, H, W, 1, theme.bar)
    local x = 2
    for _, b in ipairs(bits) do
      if x + #b[1] > W then break end
      ui.text(x, H, b[1], b[2], theme.bar)
      x = x + #b[1] + 3
    end
  end
  return field, status, btns
end

local function login(title, sub)
  local list = accounts()
  local pick = 1
  for i, acc in ipairs(list) do if acc.name == (current.name or config.user) then pick = i end end
  local field, status, btns, userBtn
  local function card()
    local acc = list[pick]
    field, status, btns = loginCard(title or ("Welcome back, " .. (acc.name or "friend")), sub or "Enter your password")
    userBtn = nil
    if #list > 1 then
      -- more than one account: click the name to switch
      local t = " " .. ui.trunc(acc.name, field.w - 12) .. " (" .. acc.role .. ") \16 "
      ui.text(field.x + field.w - #t, field.y - 1, t, theme.onAccent, theme.accent)
      userBtn = { x = field.x + field.w - #t, y = field.y - 1, w = #t, h = 1 }
    end
  end
  card()
  local buf = ""
  while true do
    local v, click = ui.input(field.x, field.y, field.w, { mask = "\7", bg = theme.bg, raw = true, default = buf })
    local action
    if v then action = "go"; buf = v
    else
      buf = click.buf
      action = ui.hitAny(btns, click.x, click.y)
      if not action and userBtn and ui.hit(userBtn, click.x, click.y) then action = "user" end
    end
    if action == "user" then
      pick = pick % #list + 1
      buf = ""
      card()
    elseif action == "go" then
      if checkAccount(list[pick], buf) then
        local changed = (current.name or config.user) ~= list[pick].name
        current = { name = (not list[pick].owner) and list[pick].name or nil, role = list[pick].role }
        if changed and hollow and hollow.redraw then hollow.redraw() end
        return true
      end
      buf = ""
      ui.fill(status.x, status.y, status.w, 1, theme.panel)
      ui.text(status.x, status.y, "Incorrect password", theme.err, theme.panel)
    elseif action == "reboot" then os.reboot()
    elseif action == "off" then os.shutdown()
    end
  end
end

local function lockScreen()
  if config.hash then
    login("Locked", "Signed in as " .. (current.name or config.user or "user"))
  else
    local field, status, btns = loginCard("Locked", "No password set")
    ui.fill(field.x, field.y - 1, field.w, 2, theme.panel)
    ui.text(field.x, field.y, "Click Unlock or press Enter", theme.dim, theme.panel)
    while true do
      local e, a, x, y = os.pullEventRaw()
      if (e == "key" and (a == keys.enter or a == keys.numPadEnter)) then break end
      if e == "mouse_click" then
        local id = ui.hitAny(btns, x, y)
        if id == "go" then break
        elseif id == "reboot" then os.reboot()
        elseif id == "off" then os.shutdown() end
      end
    end
  end
end

-- First-run setup --------------------------------------------------------------

local function setupStep(step, total, heading, help, default, mask)
  starfield()
  local cw = math.min(W - 2, 40)
  local ch = 10
  local cx = math.floor((W - cw) / 2) + 1
  local cy = math.max(1, math.floor((H - ch) / 2))
  ui.fill(cx, cy, cw, ch, theme.panel)
  ui.fill(cx, cy, cw, 1, theme.bar)
  ui.text(cx, cy, " ", nil, theme.accent)
  ui.text(cx + 2, cy, "Welcome to " .. NAME, theme.text, theme.bar)
  local stepTxt = step .. "/" .. total
  ui.text(cx + cw - #stepTxt - 1, cy, stepTxt, theme.dim, theme.bar)
  ui.text(cx + 2, cy + 2, ui.trunc(heading, cw - 4), theme.text, theme.panel)
  local lines = ui.wrap(help, cw - 4)
  for i = 1, math.min(2, #lines) do ui.text(cx + 2, cy + 2 + i, lines[i], theme.dim, theme.panel) end
  local fy = cy + 6
  ui.fill(cx + 2, fy, cw - 4, 1, theme.bg)
  local next = ui.button(cx + cw - 8, cy + 8, "Next")
  local buf = default or ""
  while true do
    local v, click = ui.input(cx + 2, fy, cw - 4, { default = buf, mask = mask, bg = theme.bg, raw = true })
    if v then return v end
    buf = click.buf
    if ui.hit(next, click.x, click.y) then return buf end
  end
end

local function firstRunSetup()
  local label = setupStep(1, 3, "Name this computer",
    "Shown on the login screen and to other computers.",
    os.getComputerLabel() or ("Hollow-" .. os.getComputerID()))
  if label ~= "" then os.setComputerLabel(label) end

  local user
  repeat
    user = setupStep(2, 3, "Choose a username", "This is how HollowOS greets you.", "")
  until user ~= ""
  config.user = user

  while true do
    local pw = setupStep(3, 3, "Set a password", "Leave empty for no password. You can change it in Settings.", "", "\7")
    if pw == "" then
      config.requireLogin = false
      setPassword(nil)
      break
    end
    local again = setupStep(3, 3, "Confirm your password", "Type the same password again.", "", "\7")
    if again == pw then
      config.requireLogin = true
      setPassword(pw)
      break
    end
  end
  config.setupDone = true
  saveConfig()
end

-- Apps ---------------------------------------------------------------------------

local apps = {
  { id = "trash",     name = "Recycle Bin", icon = "\\/", bg = colors.lightGray, fg = colors.black },
  { id = "files",     name = "Files",     icon = "[]", bg = colors.purple,    fg = colors.white },
  { id = "terminal",  name = "Terminal",  icon = ">_", bg = colors.gray,      fg = colors.lime },
  { id = "editor",    name = "Editor",    icon = "Ed", bg = colors.magenta,   fg = colors.white },
  { id = "browser",   name = "Browser",   icon = "//", bg = colors.white,     fg = colors.black },
  { id = "colony",    name = "Colony",    icon = "MC", bg = colors.orange,    fg = colors.white },
  { id = "map",       name = "Map",       icon = "N+", bg = colors.gray,      fg = colors.yellow },
  { id = "stargate",  name = "Stargate",  icon = "()", bg = colors.lightBlue, fg = colors.black },
  { id = "dhd",       name = "DHD",       icon = "\7\7", bg = colors.red,      fg = colors.white },
  { id = "gatebook",  name = "Gate Book", icon = "GB", bg = colors.blue,      fg = colors.white },
  { id = "gatemap",   name = "Gate Network", icon = "GN", bg = colors.cyan,   fg = colors.black },
  { id = "security",  name = "Security",  icon = "!!", bg = colors.yellow,    fg = colors.black },
  { id = "storage",   name = "Storage",   icon = "RS", bg = colors.brown,     fg = colors.white },
  { id = "fusion",    name = "Fusion",    icon = "Fu", bg = colors.cyan,      fg = colors.black },
  { id = "fission",   name = "Fission",   icon = "Fi", bg = colors.lime,      fg = colors.black },
  { id = "reactors",  name = "Reactors",  icon = "Rx", bg = colors.orange,    fg = colors.black },
  { id = "turbines",  name = "Turbines",  icon = "Tb", bg = colors.lightBlue, fg = colors.black },
  { id = "boilers",   name = "Boilers",   icon = "Bo", bg = colors.cyan,      fg = colors.black },
  { id = "sps",       name = "SPS",       icon = "Sp", bg = colors.magenta,   fg = colors.black },
  { id = "miner",     name = "Digital Miner", icon = "Dm", bg = colors.gray,  fg = colors.white },
  { id = "trains",    name = "Trains",    icon = "Tr", bg = colors.brown,     fg = colors.white },
  { id = "kinetics",  name = "Kinetics",  icon = "Ki", bg = colors.yellow,    fg = colors.black },
  { id = "power",     name = "Power",     icon = "+-", bg = colors.red,       fg = colors.yellow },
  { id = "automation", name = "Automate",   icon = "=>", bg = colors.purple,   fg = colors.yellow },
  { id = "monitors",  name = "Monitors",  icon = "TV", bg = colors.pink,      fg = colors.black },
  { id = "lua",       name = "Lua",       icon = "Lu", bg = colors.blue,      fg = colors.lightBlue },
  { id = "system",    name = "System",    icon = "%%", bg = colors.green,      fg = colors.black },
  { id = "devices",   name = "Devices",   icon = "<>", bg = colors.orange,    fg = colors.black },
  { id = "redstone",  name = "Redstone",  icon = "Rd", bg = colors.red,       fg = colors.white },
  { id = "chat",      name = "Chat",      icon = "@",  bg = colors.lime,     fg = colors.black },
  { id = "chests",    name = "Chests",    icon = "[=", bg = colors.brown,     fg = colors.yellow },
  { id = "base",      name = "Base",      icon = "<>", bg = colors.purple,    fg = colors.white },
  { id = "turtles",   name = "Turtles",   icon = "T>", bg = colors.green,     fg = colors.black },
  { id = "todo",      name = "To-do",     icon = "[x", bg = colors.lime,      fg = colors.black },
  { id = "radar",     name = "Radar",     icon = "(@", bg = colors.green,     fg = colors.black },
  { id = "cameras",   name = "Cameras",   icon = "[o", bg = colors.gray,      fg = colors.white },
  { id = "world",     name = "World",     icon = "~*", bg = colors.lightBlue, fg = colors.black },
  { id = "timers",    name = "Timers",    icon = "(:", bg = colors.cyan,      fg = colors.black },
  { id = "calculator", name = "Calc",     icon = "+=", bg = colors.gray,      fg = colors.white },
  { id = "hollywood", name = "Hollywood", icon = ">_", bg = colors.black,     fg = colors.green },
  { id = "images",    name = "Images",    icon = "/\\", bg = colors.pink,     fg = colors.black },
  { id = "notes",     name = "Notes",     icon = "N:", bg = colors.white,     fg = colors.purple },
  { id = "whatsnew",  name = "Changes",   icon = "*!", bg = colors.magenta, fg = colors.white },
  { id = "alerts",    name = "Alerts",    icon = "\4", bg = colors.yellow,    fg = colors.black },
  { id = "announce",  name = "Announce",  icon = "PA", bg = colors.purple,    fg = colors.white },
  { id = "calendar",  name = "Calendar",  icon = "31", bg = colors.red,       fg = colors.white },
  { id = "quests",    name = "Quests",    icon = "!?", bg = colors.orange,    fg = colors.black },
  { id = "messages",  name = "Messages",  icon = "@>", bg = colors.cyan,      fg = colors.black },
  { id = "network",   name = "Network",   icon = "<>", bg = colors.blue,      fg = colors.white },
  { id = "store",     name = "App Store", icon = "+$", bg = colors.green,     fg = colors.black },
  { id = "settings",  name = "Settings",  icon = "**", bg = colors.lightGray, fg = colors.black },
}
if PROFILE and PROFILE.apps then
  -- in the profile's order
  local byId, kept = {}, {}
  for _, a in ipairs(apps) do byId[a.id] = a end
  for _, id in ipairs(PROFILE.apps) do if byId[id] then kept[#kept + 1] = byId[id] end end
  apps = kept
end
for _, a in ipairs(apps) do a.path = ROOT .. "/apps/" .. a.id .. ".lua" end

-- Apps installed from the App Store live in /hollow/store and are listed in config.storeApps
local function registerApps()
  for i = #apps, 1, -1 do if apps[i].store then table.remove(apps, i) end end
  -- they go just before Settings
  local at = #apps + 1
  for i, a in ipairs(apps) do if a.id == "settings" then at = i end end
  for _, s in ipairs(config.storeApps or {}) do
    local path = s.path or (ROOT .. "/store/" .. s.id .. ".lua")
    if fs.exists(path) then -- (an app on a disk that's been taken out just isn't listed)
      table.insert(apps, at, { id = "store_" .. s.id, name = s.name, icon = tostring(s.icon or "??"),
        bg = colors[s.bg] or colors.gray, fg = colors[s.fg] or colors.white, path = path, store = true })
      at = at + 1
    end
  end
end
registerApps()

-- Public API for apps -----------------------------------------------------------

hollow = {
  version = VERSION,
  name = NAME,
  profile = PROFILE,
  root = ROOT,
  theme = theme,
  ui = ui,
  config = config,
  apps = apps,
  sha256 = sha256,
}
function hollow.saveConfig() saveConfig() end
function hollow.registerApps() registerApps(); os.queueEvent("hollow_redraw") end
function hollow.setPassword(pw) setPassword(pw) end
function hollow.checkPassword(pw) return checkPassword(pw) end
function hollow.hasPassword() return config.hash ~= nil end
function hollow.confirmNative(t, m) return confirmNative(t, m) end

-- Accounts
function hollow.user() return current.name or config.user, current.role end
function hollow.canOpen(id)
  local rules = ROLES[current.role]
  if not rules then return true end
  if current.role == "guest" then return rules[id] == true end
  return rules[id] ~= false
end
function hollow.redraw()
  -- close apps the new user may not use
  if hollow.processes then
    for _, p in ipairs(hollow.processes()) do
      for _, a in ipairs(apps) do
        if a.name == p.title and not hollow.canOpen(a.id) then pcall(hollow.kill, p.pid) end
      end
    end
  end
  os.queueEvent("hollow_redraw")
end
function hollow.accounts() return accounts() end
function hollow.addUser(name, pw, role)
  local u = { name = name, role = role }
  if pw and pw ~= "" then u.salt = newSalt(); u.hash = sha256(u.salt .. pw) end
  config.users[#config.users + 1] = u
  saveConfig()
end
function hollow.removeUser(name)
  for i, u in ipairs(config.users) do if u.name == name then table.remove(config.users, i); break end end
  saveConfig()
end
function hollow.setUserRole(name, role)
  for _, u in ipairs(config.users) do if u.name == name then u.role = role end end
  saveConfig()
end
function hollow.setUserPassword(name, pw)
  for _, u in ipairs(config.users) do
    if u.name == name then
      if pw and pw ~= "" then u.salt = newSalt(); u.hash = sha256(u.salt .. pw) else u.salt, u.hash = nil, nil end
    end
  end
  saveConfig()
end
function hollow.setScheme(id)
  theme.setScheme(id)
  config.scheme = theme.schemeId
  saveConfig()
  theme.apply()
  os.queueEvent("hollow_restyle") -- every app redraws in the new colours
end

function hollow.setAccent(id)
  theme.setAccent(id)
  config.accent = theme.accentId
  saveConfig()
  os.queueEvent("hollow_redraw")
end

-- Boot -------------------------------------------------------------------------

local function main()
  local safe = false
  if config.splash then safe = splash() end

  local justSetUp = not config.setupDone
  if justSetUp then firstRunSetup() end

  if safe then
    if config.requireLogin and config.hash then login() end
    if current.role ~= "admin" then os.reboot() end -- the shell is for admins
    theme.reset(term.native()); term.redirect(term.native())
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.white)
    term.clear()
    term.setCursorPos(1, 1)
    print("HollowOS safe shell. Type 'reboot' to return.")
    return
  end

  local wm = dofile(ROOT .. "/lib/wm.lua")({
    theme = theme, ui = ui, apps = apps, hollow = hollow, shell = bootShell, display = native,
  })
  hollow.launch = wm.launch
  hollow.launchFile = wm.launchFile
  hollow.open = wm.openApp
  hollow.notify = wm.notify
  hollow.processes = wm.processes
  hollow.kill = wm.kill
  hollow.setTitle = wm.setTitle
  hollow.services = wm.services
  hollow.isLocked = wm.isLocked
  hollow.display = displayName
  function hollow.lockScreen() wm.lock(lockScreen) end

  local svc = ROOT .. "/services/"
  local function services(list)
    if not (PROFILE and PROFILE.services) then return list end
    local keep, out = {}, {}
    for _, t in ipairs(PROFILE.services) do keep[t] = true end
    for _, sv in ipairs(list) do if keep[sv.title] then out[#out + 1] = sv end end
    -- the edition's own services
    for _, t in ipairs(PROFILE.extraServices or {}) do out[#out + 1] = { title = t, path = svc .. t:lower() .. ".lua" } end
    return out
  end
  wm.run({
    services = services({
      { title = "Stargate link", path = svc .. "sgclink.lua" },
      { title = "Security", path = svc .. "security.lua" },
      { title = "Storage", path = svc .. "storage.lua" },
      { title = "Fusion", path = svc .. "fusion.lua" },
      { title = "Fission", path = svc .. "fission.lua" },
      { title = "Turbines", path = svc .. "turbines.lua" },
      { title = "Mekanism", path = svc .. "mekanism.lua" },
      { title = "Create", path = svc .. "create.lua" },
      { title = "Monitor boards", path = svc .. "monitors.lua" },
      { title = "Map", path = svc .. "map.lua" },
      { title = "Colony", path = svc .. "colony.lua" },
      { title = "Power", path = svc .. "power.lua" },
      { title = "Discord", path = svc .. "discord.lua" },
      { title = "Automation", path = svc .. "automation.lua" },
      { title = "Share", path = svc .. "share.lua" },
      { title = "Network", path = svc .. "network.lua" },
      { title = "Timers", path = svc .. "timers.lua" },
      { title = "Sounds", path = svc .. "sounds.lua" },
      { title = "Announce", path = svc .. "announce.lua" },
      { title = "Chat Box", path = svc .. "chatbox.lua" },
      { title = "Radar", path = svc .. "radar.lua" },
      { title = "Cameras", path = svc .. "cameras.lua" },
      { title = "Quests", path = svc .. "quests.lua" },
      { title = "Calendar", path = svc .. "calendar.lua" },
      { title = "Turtle", path = svc .. "turtleagent.lua" },
      { title = "Updater", path = svc .. "updater.lua" },
   }),

    lockFn = (config.requireLogin and config.hash and not justSetUp) and function() login() end or nil,
    autoLock = function() return config.hash and config.autoLock or nil end,
  })
end

local ok, err = pcall(main)
if not ok then
  theme.reset(term.native())
  term.redirect(term.native())
  term.setBackgroundColor(colors.black)
  term.setTextColor(colors.red)
  term.clear()
  term.setCursorPos(1, 1)
  print("HollowOS crashed:")
  print(tostring(err))
  term.setTextColor(colors.white)
  if config.hash then
    -- never hand out a shell past a password: restart instead
    print("Press any key to restart.")
    os.pullEventRaw("key")
    os.reboot()
  end
  print("Dropping to the CraftOS shell. Type 'reboot' to try again.")
end
]] },
  { path = "hollow/apps/alerts.lua", data = [[
-- HollowOS Alerts: every notification, newest first, and Discord alerts.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local notices = hollow.notices or { list = {}, unread = 0 }
local scroll = 0
local btns = {}

local function markRead()
  if notices.unread > 0 then
    notices.unread = 0
    os.queueEvent("hollow_redraw")
  end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Alerts", #notices.list .. " recent")
  local list = notices.list
  local rows = h - 3
  scroll = math.max(0, math.min(scroll, math.max(0, #list - rows)))
  for i = 1, rows do
    local n = list[i + scroll]
    if not n then break end
    local y = 1 + i
    local stamp = n.time
    ui.text(2, y, stamp, theme.dim, theme.bg)
    ui.text(3 + #stamp, y, ui.trunc(n.text, w - #stamp - 3), n.important and colors.yellow or theme.text, theme.bg)
  end
  if #list == 0 then ui.text(2, 3, "Nothing yet. Alerts from every app show up here.", theme.dim, theme.bg) end

  -- Discord (only where the Discord service runs; HollowOS Pocket leaves it to the base)
  local dc = cfg.discord or {}
  local dis = hollow.discord
  local items = {}
  if dis then
    ui.fill(1, h - 1, w, 1, theme.panel)
    local status
    if not dc.url then status = "Discord: not set up"
    elseif dis.lastError then status = "Discord: " .. dis.lastError
    else status = "Discord: " .. (dc.level == "all" and "everything" or "alerts only") .. (dis.sent > 0 and (", " .. dis.sent .. " sent") or "") end
    ui.text(2, h - 1, ui.trunc(status, w - 2), dis.lastError and theme.err or theme.moon, theme.panel)
    items[#items + 1] = { id = "hook", label = dc.url and "Webhook" or "Set up Discord" }
    if dc.url then
      items[#items + 1] = { id = "level", label = dc.level == "all" and "Everything" or "Alerts only", bg = theme.bar, fg = theme.text }
      items[#items + 1] = { id = "test", label = "Test", bg = theme.bar, fg = theme.text }
    end
  end
  ui.fill(1, h, w, 1, theme.panel)
  local sh = cfg.share or {}
  items[#items + 1] = { id = "share", label = (sh.send or sh.receive) and "Sharing on" or "Share", bg = dis and theme.bar or theme.accent, fg = (sh.send or sh.receive) and theme.ok or theme.text }
  items[#items + 1] = { id = "clear", label = "Clear", bg = theme.bar, fg = theme.err }
  btns = ui.buttonRow(2, h, items, w)
end

local function act(id)
  cfg.discord = cfg.discord or {}
  local dc = cfg.discord
  if id == "hook" then
    local url = ui.prompt("Discord webhook",
      "In Discord: channel settings > Integrations > Webhooks > New Webhook > Copy Webhook URL. Paste it here (Ctrl+V). Empty turns it off.",
      dc.url or "")
    if url == nil then return end
    url = url:gsub("%s", "")
    if url == "" then dc.url = nil
    elseif not url:match("^https://[%w%.]*discord%.com/api/webhooks/") and not url:match("^https://[%w%.]*discordapp%.com/api/webhooks/") then
      ui.alert("Discord webhook", "That doesn't look like a Discord webhook URL. It starts with https://discord.com/api/webhooks/")
      return
    else dc.url = url end
    hollow.saveConfig()
    if dc.url and hollow.discord then hollow.discord.test() end
  elseif id == "level" then
    local i = ui.choose("Send to Discord", { "Alerts only (lockdowns, raids, SCRAMs, low power...)", "Everything in the security log" })
    if i then dc.level = i == 2 and "all" or "alerts"; hollow.saveConfig() end
  elseif id == "test" then
    if hollow.discord then hollow.discord.test() end
  elseif id == "share" then
    cfg.share = cfg.share or {}
    local sh = cfg.share
    while true do
      draw()
      local opts = {
        "Send this computer's alerts: " .. (sh.send and "on" or "off"),
        "Show other computers' alerts: " .. (sh.receive and "on" or "off"),
        "Share code: " .. ((sh.code and sh.code ~= "") and "set" or "not set"),
      }
      local i = ui.choose("Share alerts between HollowOS computers", opts)
      if not i then break end
      if i == 3 or not (sh.code and sh.code ~= "") then
        local code = ui.prompt("Share code",
          "Any word or number. Use the same code on every HollowOS computer that should share alerts (your base computers and your pocket computer). They need modems: wireless or ender for distance.",
          sh.code or "")
        if code and code ~= "" then sh.code = code end
      end
      if i == 1 and sh.code then sh.send = not sh.send end
      if i == 2 and sh.code then sh.receive = not sh.receive end
      hollow.saveConfig()
    end
    if (cfg.share.send or cfg.share.receive) and hollow.share and not hollow.share.hasModem() then
      ui.alert("Share alerts", "This computer has no modem yet. Add a wireless or ender modem so it can reach the others.")
    end
  elseif id == "clear" then
    for i = #notices.list, 1, -1 do notices.list[i] = nil end
    notices.unread = 0
    os.queueEvent("hollow_redraw")
  end
end

markRead()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_notices" then markRead(); draw()
  elseif e == "hollow_discord_status" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id) end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  end
end
]] },
  { path = "hollow/apps/announce.lua", data = [[
-- HollowOS Announce: make base announcements (speakers, monitor banners, Minecraft chat and your
-- other HollowOS computers), choose which ones happen by themselves, and set up chat commands.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local an = hollow.announcements
local cb = hollow.chatbox
local btns, rows = {}, {}

local PRESETS = {
  "Unscheduled offworld activation",
  "All personnel to the gate room",
  "SG team, report to the gate room",
  "Security lockdown in effect",
  "All clear",
  "Meal is served in the mess hall",
  "Server restart in 5 minutes",
}

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, rows = {}, {}
  ui.header("Announce")
  if not an then ui.text(2, 3, "The announce service isn't running.", theme.err, theme.bg); return end
  local ac = cfg.announce
  -- where announcements go
  local where = {}
  if ac.speakers then where[#where + 1] = "speakers" end
  if ac.screens then where[#where + 1] = "monitors" end
  if ac.chat then where[#where + 1] = "chat" end
  if ac.network then where[#where + 1] = "other computers" end
  ui.text(2, 3, ui.trunc("Goes to: " .. (#where > 0 and table.concat(where, ", ") or "this screen only"), w - 2), theme.dim, theme.bg)
  -- chat box status
  local chat
  if not cb then chat = "Chat: the chat service isn't running"
  elseif not cb.present() then chat = "Chat: no Chat Box connected (Advanced Peripherals)"
  elseif not cfg.chat.enabled then chat = "Chat: off"
  else chat = "Chat: commands with " .. cfg.chat.prefix .. " or $ (" .. cfg.chat.prefix .. "help)" .. (cb.lastError and ("  " .. cb.lastError) or "") end
  ui.text(2, 4, ui.trunc(chat, w - 2), cb and cb.lastError and theme.err or theme.dim, theme.bg)

  -- the latest announcements
  ui.text(2, 6, "Recent", theme.moon, theme.bg)
  local y = 7
  if #an.history == 0 then ui.text(2, y, "None yet.", theme.dim, theme.bg); y = y + 1 end
  for _, a in ipairs(an.history) do
    if y > h - 2 then break end
    ui.text(2, y, a.time, theme.dim, theme.bg)
    ui.text(3 + #a.time, y, ui.trunc((a.from and (a.from .. ": ") or "") .. a.text, w - #a.time - 3), theme.text, theme.bg)
    y = y + 1
  end

  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "say", label = "Announce", bg = theme.accent, fg = theme.onAccent },
    { id = "preset", label = "Ready-made", bg = theme.bg, fg = theme.text },
    { id = "auto", label = "Automatic", bg = theme.bg, fg = theme.text },
    { id = "where", label = "Where", bg = theme.bg, fg = theme.text },
    { id = "chat", label = "Chat", bg = theme.bg, fg = theme.text },
  }
  if w < 40 then items[3].label = "Auto" end
  btns = ui.buttonRow(2, h, items, w)
end

local function toggles(title, list)
  while true do
    local opts = {}
    for i, t in ipairs(list) do opts[i] = t.label .. ": " .. (t.get() and "on" or "off") end
    local i = ui.choose(title, opts)
    if not i then return end
    list[i].set(not list[i].get())
    hollow.saveConfig()
  end
end

local function act(id)
  local ac = cfg.announce
  if id == "say" then
    local text = ui.prompt("Announce", "What to say to the whole base:", "")
    if text and text ~= "" then hollow.announce(text) end
  elseif id == "preset" then
    local i = ui.choose("Announce", PRESETS)
    if i then hollow.announce(PRESETS[i]) end
  elseif id == "auto" then
    local list = {}
    for _, a in ipairs(an.AUTO) do
      list[#list + 1] = { label = a.label, get = function() return ac.auto[a.id] end, set = function(v) ac.auto[a.id] = v end }
    end
    toggles("Announce by itself", list)
  elseif id == "where" then
    toggles("Announcements go to", {
      { label = "Speakers (the chime)", get = function() return ac.speakers end, set = function(v) ac.speakers = v end },
      { label = "Monitors (a banner)", get = function() return ac.screens end, set = function(v) ac.screens = v end },
      { label = "Minecraft chat", get = function() return ac.chat end, set = function(v) ac.chat = v end },
      { label = "Other HollowOS computers", get = function() return ac.network end, set = function(v) ac.network = v end },
      { label = "Show other computers' here", get = function() return not cfg.noRemoteAnnounce end, set = function(v) cfg.noRemoteAnnounce = not v or nil end },
    })
  elseif id == "chat" then
    local cc = cfg.chat
    while true do
      local i = ui.choose("Chat commands", {
        "Chat commands: " .. (cc.enabled and "on" or "off"),
        "Command prefix: " .. cc.prefix .. "  ($ always works, hidden)",
        "My alerts in chat: " .. (cc.subs[cfg.user or ""] ~= false and "on" or "off"),
        "Who can use them",
        "Send a test message",
      })
      if not i then break end
      if i == 1 then cc.enabled = not cc.enabled
      elseif i == 2 then
        local p = ui.prompt("Prefix", "Commands start with (for example ! or #):", cc.prefix)
        if p and p ~= "" and not p:find("%s") then cc.prefix = p:sub(1, 3) end
      elseif i == 3 and cfg.user then cc.subs[cfg.user] = cc.subs[cfg.user] == false
      elseif i == 4 then
        ui.alert("Who can use chat commands", "You (" .. tostring(cfg.user) .. ") and the players on the Trusted list in Security. Anyone else's commands are ignored and logged. Replies only go to the player who asked.")
      elseif i == 5 then
        if cb and cb.present() and cfg.user then cb.send(cfg.user, "HollowOS chat is working. Type " .. cc.prefix .. "help")
          hollow.notify("Sent to " .. cfg.user .. " in chat", 3)
        else ui.alert("Chat", "Connect an Advanced Peripherals Chat Box to this computer first.") end
      end
      hollow.saveConfig()
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_announce" or e == "hollow_chatbox" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id); draw() end
  end
end
]] },
  { path = "hollow/apps/automation.lua", data = [[
-- HollowOS Automation: "when this, do that" rules, and intruder alerts.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local auto = hollow.automation
local page = "rules"
local sel, scroll = nil, 0
local tabs, btns, rows = {}, {}, {}

if not auto then
  ui.clear(theme.bg); ui.header("Automation")
  ui.text(2, 3, "The automation service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local SIDES = { "top", "bottom", "left", "right", "front", "back" }

local function pickOutput(title)
  local srcs = auto.sources()
  local src = "computer"
  if #srcs > 1 then
    local opts = {}
    for i, s in ipairs(srcs) do opts[i] = s == "computer" and "This computer" or ("Relay " .. s) end
    local i = ui.choose(title .. ": where is it wired?", opts)
    if not i then return end
    src = srcs[i]
  end
  local i = ui.choose(title .. ": which side?", SIDES)
  if not i then return end
  return src, SIDES[i]
end

local function askPercent(title, default)
  local v = ui.prompt(title, "Percent (1 to 99):", tostring(default))
  v = tonumber(v)
  if not v or v < 1 or v > 99 then return end
  return math.floor(v)
end

local WHENS = {
  { kind = "gate_incoming", label = "An incoming wormhole" },
  { kind = "fission_danger", label = "A fission meltdown is imminent" },
  { kind = "train_arrives", label = "A train arrives at a station (Create)" },
  { kind = "overstressed", label = "A Create network is overstressed" },
  { kind = "miner_done", label = "A Digital Miner has finished" },
  { kind = "boiler_dry", label = "A boiler is low on water" },
  { kind = "fission_scram", label = "The fission reactor is SCRAMmed" },
  { kind = "turbine_full", label = "A turbine's steam tank is full" },
  { kind = "camera_player", label = "A camera sees a stranger" },
  { kind = "camera_hostile", label = "A camera sees a hostile mob" },
  { kind = "gate_open", label = "Any wormhole is open" },
  { kind = "lockdown", label = "The base is locked down" },
  { kind = "intruder", label = "An intruder is near" },
  { kind = "raid", label = "The colony is raided" },
  { kind = "power_below", label = "Power is below a %" },
  { kind = "power_above", label = "Power is above a %" },
  { kind = "radar_hostile", label = "Radar sees a hostile or projectile" },
  { kind = "radar_player", label = "Radar sees a player" },
  { kind = "radar_ship", label = "Radar sees a ship or contraption" },
  { kind = "raining", label = "It's raining (Environment Detector)" },
  { kind = "thunder", label = "A thunderstorm (Environment Detector)" },
  { kind = "clear", label = "Clear weather (Environment Detector)" },
  { kind = "time", label = "At a time of day" },
  { kind = "item_below", label = "An item runs low in RS" },
  { kind = "night", label = "It's night" },
  { kind = "day", label = "It's day" },
  { kind = "input", label = "A redstone input is on" },
}
local ACTS = {
  { kind = "on", label = "Power an output (while true)" },
  { kind = "off", label = "Cut an output (while true)" },
  { kind = "pulse", label = "Pulse an output once" },
  { kind = "alert", label = "Alert me (and Discord)" },
  { kind = "lock", label = "Lock the base down" },
  { kind = "craft", label = "Autocraft an item in RS" },
  { kind = "dial", label = "Dial a gate" },
  { kind = "announce", label = "Make an announcement" },
  { kind = "scram", label = "SCRAM the reactors" },
  { kind = "iris", label = "Close the iris" },
  { kind = "close_gate", label = "Close the wormhole" },
}

-- Find an item in Refined Storage by part of its name.
local function pickItem(title)
  local rs = hollow.storage
  if not rs or rs.err or not rs.items then
    ui.alert(title, "This needs an RS Bridge connected to this computer.")
    return
  end
  local q = ui.prompt(title, "Part of the item's name (like \"iron\" or \"torch\"):", "")
  if not q or q == "" then return end
  q = q:lower()
  local found = {}
  for _, it in ipairs(rs.items) do
    if it.label:lower():find(q, 1, true) or it.name:lower():find(q, 1, true) then found[#found + 1] = it end
  end
  table.sort(found, function(a, b) return #a.label < #b.label end)
  if #found == 0 then ui.alert(title, "Nothing in storage matches \"" .. q .. "\"."); return end
  local opts = {}
  for i = 1, math.min(#found, 30) do opts[i] = found[i].label .. "  (" .. found[i].amount .. ")" end
  local i = ui.choose(title, opts)
  if i then return found[i].name, found[i].label end
end

local function askNumber(title, text, default, min, max)
  local v = tonumber(ui.prompt(title, text, tostring(default)))
  if not v or v < min or v > max then return end
  return math.floor(v)
end

-- "6:30 AM", "18:30", "6pm", "6" -> hours (0-24)
local function parseTime(s)
  s = (s or ""):lower():gsub("%s", "")
  local h, m, ap = s:match("^(%d+):?(%d*)([ap]?)m?$")
  h, m = tonumber(h), tonumber(m ~= "" and m or "0")
  if not h or not m or m > 59 then return end
  if ap == "p" and h < 12 then h = h + 12 elseif ap == "a" and h == 12 then h = 0 end
  if h > 23 then return end
  return h + m / 60
end

local function addRule()
  local opts = {}
  for i, w in ipairs(WHENS) do opts[i] = w.label end
  local i = ui.choose("When...", opts)
  if not i then return end
  local when = { kind = WHENS[i].kind }
  if when.kind == "power_below" then when.value = askPercent("Power below", 20); if not when.value then return end
  elseif when.kind == "power_above" then when.value = askPercent("Power above", 90); if not when.value then return end
  elseif when.kind == "input" then
    when.source, when.side = pickOutput("Input")
    if not when.side then return end
  elseif when.kind == "time" then
    local t = parseTime(ui.prompt("At a time of day", "In-game time, like 6:00 AM or 18:30:", "6:00 AM"))
    if not t then return end
    when.value = t
  elseif when.kind == "item_below" then
    when.item, when.label = pickItem("Item running low")
    if not when.item then return end
    when.value = askNumber("Running low", "Below how many?", 64, 1, 1000000000)
    if not when.value then return end
  end
  opts = {}
  for j, a in ipairs(ACTS) do opts[j] = a.label end
  local j = ui.choose("...then", opts)
  if not j then return end
  local act = { kind = ACTS[j].kind }
  if act.kind == "on" or act.kind == "off" or act.kind == "pulse" then
    act.source, act.side = pickOutput("Output")
    if not act.side then return end
  elseif act.kind == "craft" then
    if when.kind == "item_below" and ui.confirm("Autocraft", "Craft " .. tostring(when.label) .. "?", "Yes") then
      act.item, act.label = when.item, when.label
    else
      act.item, act.label = pickItem("Item to craft")
      if not act.item then return end
    end
    act.count = askNumber("Autocraft", "How many each time?", 64, 1, 100000)
    if not act.count then return end
  elseif act.kind == "dial" then
    local s = hollow.sgc and hollow.sgc.state
    local names = s and s.names or {}
    if #names == 0 then ui.alert("Dial a gate", "The Stargate app isn't linked to a dialing computer yet, or it has no addresses."); return end
    local opts = {}
    for k = 1, #names do opts[k] = names[k] end
    local k = ui.choose("Dial which gate?", opts)
    if not k then return end
    act.name = names[k]
  elseif act.kind == "announce" then
    local t = ui.prompt("Announcement", "What should it announce?", "")
    if not t or t == "" then return end
    act.text = t
  elseif act.kind == "alert" then
    local t = ui.prompt("Alert", "What should the alert say?", "")
    if not t or t == "" then return end
    act.text = t
  end
  auto.add(when, act)
  hollow.notify("Rule added")
end

local function drawTabs(w)
  tabs = {}
  ui.fill(1, 2, w, 1, theme.bg)
  local x = 2
  for _, t in ipairs({ { id = "rules", label = "Rules" }, { id = "intruders", label = "Intruders" } }) do
    local s = " " .. t.label .. " "
    local on = page == t.id
    ui.text(x, 2, s, on and theme.onAccent or theme.text, on and theme.accent or theme.panel)
    tabs[#tabs + 1] = { id = t.id, x = x, y = 2, w = #s, h = 1 }
    x = x + #s + 1
  end
end

local function drawRules(w, h)
  local rules = cfg.automation.rules
  rows = {}
  local top = 4
  local per = h - top
  scroll = math.max(0, math.min(scroll, math.max(0, #rules - per)))
  if #rules == 0 then
    local help = ui.wrap("No rules yet. Press Add to make one, for example: when an incoming wormhole opens, power the gate room's alarm; or when it's night, power the base lights.", w - 3)
    for i, l in ipairs(help) do ui.text(2, top + i - 1, l, theme.dim, theme.bg) end
  end
  for i = 1, per do
    local idx = i + scroll
    local r = rules[idx]
    if not r then break end
    local y = top + i - 1
    local isSel = idx == sel
    local bg = isSel and theme.accent or theme.bg
    local fg = isSel and theme.onAccent or (r.enabled == false and theme.dim or theme.text)
    ui.fill(1, y, w, 1, bg)
    local on = hollow.automation.active[r.id]
    local dot = r.enabled == false and "-" or "\7"
    ui.text(2, y, dot, r.enabled == false and theme.dim or (on and theme.ok or theme.dim), bg)
    ui.text(4, y, ui.trunc(auto.describe(r), w - 4), fg, bg)
    rows[#rows + 1] = { idx = idx, x = 1, y = y, w = w, h = 1 }
  end
  local items = { { id = "add", label = "Add" } }
  if sel and rules[sel] then
    items[#items + 1] = { id = "toggle", label = rules[sel].enabled == false and "Turn on" or "Turn off", bg = theme.bar, fg = theme.text }
    items[#items + 1] = { id = "remove", label = "Remove", bg = theme.bar, fg = theme.err }
  end
  ui.fill(1, h, w, 1, theme.panel)
  btns = ui.buttonRow(2, h, items, w)
end

local function drawIntruders(w, h)
  local ic = cfg.intruders
  rows = {}
  local y = 4
  local function item(id, label, value, col)
    ui.fill(1, y, w, 1, theme.panel)
    ui.text(2, y, label, theme.text, theme.panel)
    ui.text(w - #value - 1, y, value, col or theme.moon, theme.panel)
    rows[#rows + 1] = { id = id, x = 1, y = y, w = w, h = 1 }
    y = y + 2
  end
  item("enable", "Intruder alerts", ic.enabled and "On" or "Off", ic.enabled and theme.ok or theme.dim)
  item("radius", "Radius", ic.radius .. " blocks")
  item("lock", "Lock down when one arrives", ic.lock and "On" or "Off", ic.lock and theme.ok or theme.dim)
  item("trusted", "Trusted players", #ic.trusted .. " (edit)")
  if not auto.detector then
    for _, l in ipairs(ui.wrap("Needs an Advanced Peripherals Player Detector connected to this computer. It sees players within the radius of the detector itself.", w - 3)) do
      if y > h then break end
      ui.text(2, y, l, theme.err, theme.bg); y = y + 1
    end
    y = y + 1
  end
  if y <= h then
    ui.text(2, y, "Nearby now:", theme.dim, theme.bg)
    local list = #auto.intruders > 0 and table.concat(auto.intruders, ", ") or "nobody untrusted"
    ui.text(14, y, ui.trunc(list, w - 14), #auto.intruders > 0 and theme.err or theme.ok, theme.bg)
    y = y + 1
  end
  if y <= h and #ic.trusted > 0 then
    ui.text(2, y, ui.trunc("Trusted: " .. table.concat(ic.trusted, ", "), w - 2), theme.dim, theme.bg)
  end
  btns = {}
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Automation", #cfg.automation.rules .. " rule" .. (#cfg.automation.rules == 1 and "" or "s"))
  drawTabs(w)
  if page == "rules" then drawRules(w, h) else drawIntruders(w, h) end
end

local function editTrusted()
  local ic = cfg.intruders
  while true do
    local opts = { "+ Add a player" }
    for _, t in ipairs(ic.trusted) do opts[#opts + 1] = "Remove " .. t end
    local i = ui.choose("Trusted players", opts)
    if not i then return end
    if i == 1 then
      local n = ui.prompt("Trust a player", "Their Minecraft name (exactly):", "")
      if n and n ~= "" then ic.trusted[#ic.trusted + 1] = n; hollow.saveConfig() end
    else
      table.remove(ic.trusted, i - 1); hollow.saveConfig()
    end
    draw()
  end
end

local function act(id)
  local ic = cfg.intruders
  if id == "add" then addRule()
  elseif id == "toggle" and sel then auto.toggle(sel)
  elseif id == "remove" and sel then
    local r = cfg.automation.rules[sel]
    if r and ui.confirm("Remove rule", auto.describe(r) .. "?", "Remove", true) then auto.remove(sel); sel = nil end
  elseif id == "enable" then
    if not ic.enabled and #ic.trusted == 0 then
      local me = cfg.user and ui.prompt("Trust yourself", "Add your Minecraft name to the trusted list first, so you don't set it off:", cfg.user)
      if me and me ~= "" then ic.trusted[#ic.trusted + 1] = me end
    end
    ic.enabled = not ic.enabled; hollow.saveConfig()
  elseif id == "radius" then
    local v = tonumber(ui.prompt("Radius", "How close (in blocks) before someone counts as an intruder?", tostring(ic.radius)))
    if v and v >= 1 and v <= 1000 then ic.radius = math.floor(v); hollow.saveConfig() end
  elseif id == "lock" then ic.lock = not ic.lock; hollow.saveConfig()
  elseif id == "trusted" then editTrusted()
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_automation" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local t = ui.hitAny(tabs, x, y)
    if t then page, sel, scroll = t, nil, 0
    else
      local id = ui.hitAny(btns, x, y)
      if id then act(id)
      else
        local hit = false
        for _, r in ipairs(rows) do
          if ui.hit(r, x, y) then
            hit = true
            if r.idx then sel = (sel == r.idx) and nil or r.idx else act(r.id) end
          end
        end
        if not hit and page == "rules" then sel = nil end
      end
    end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  end
end
]] },
  { path = "hollow/apps/base.lua", data = [=[
-- HollowOS Base: your base's boards and apps on this computer, over an ender (or wireless) modem.
-- Made for the Advanced Ender Pocket Computer: pick a board (overview, gate, security...) or any
-- app on a base computer and use it here by tapping, wherever you are.
-- The base computer needs a display code (its Monitors app > Set display code).
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
cfg.remote = cfg.remote or {}
local rc = cfg.remote
local PROTOCOL = "hollow_display"
local SCREEN = "pocket"
local HELLO_EVERY = 8

local W, H = term.getSize()
local server, serverLabel = rc.base, nil
local boards, apps = {}, {}
local lastFrame = nil
local status = "Looking for your base..."
local found = {} -- id -> label (answers to "find")
local view = window.create(term.current(), 1, 2, W, H - 1, true)

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
  return rednet.isOpen()
end

local function boardName(id)
  if not id then return "Overview" end
  local app = id:match("^app:(.+)$")
  if app then for _, a in ipairs(apps) do if a.id == app then return a.name end end return app end
  for _, b in ipairs(boards) do if b.id == id then return b.label end end
  return id
end

local function bar()
  ui.fill(1, 1, W, 1, theme.bar)
  local left = server and (serverLabel or ("#" .. server)) or "Base"
  ui.text(2, 1, ui.trunc(left, math.floor(W / 2) - 2), theme.moon, theme.bar)
  local right = " " .. ui.trunc(boardName(rc.board), math.floor(W / 2)) .. " \31 "
  ui.text(W - #right + 1, 1, right, theme.onAccent, theme.accent)
  return { x = W - #right + 1, y = 1, w = #right, h = 1 }, { x = 1, y = 1, w = W - #right, h = 1 }
end

local pickBtn, baseBtn = nil, nil
local function drawStatus(lines)
  view.setBackgroundColor(theme.bg)
  view.clear()
  local prev = term.redirect(view)
  local y = 2
  for _, l in ipairs(lines) do
    for _, w in ipairs(ui.wrap(l, W - 2)) do
      if y <= H - 2 then ui.text(2, y, w, theme.dim, theme.bg) end
      y = y + 1
    end
    y = y + 1
  end
  term.redirect(prev)
end

local function hello()
  if not server then return end
  rednet.send(server, { type = "hello", code = rc.code, label = os.getComputerLabel(),
    screens = { { name = SCREEN, colour = term.isColour(), want = rc.board or "overview",
      sizes = { ["1"] = { W, H - 1 }, ["0.5"] = { W, H - 1 } } } } }, PROTOCOL)
end

local function find()
  found = {}
  rednet.broadcast({ type = "find", code = rc.code }, PROTOCOL)
end

local function askCode()
  local c = ui.prompt("Display code", "The display code set on your base computer (Monitors > Set display code):", rc.code or "", "*")
  if c and c ~= "" then rc.code = c; hollow.saveConfig() end
end

local function pickBase()
  local ids, opts = {}, {}
  for id, label in pairs(found) do ids[#ids + 1] = id end
  table.sort(ids)
  for i, id in ipairs(ids) do opts[i] = found[id] .. "  (#" .. id .. ")" end
  if #ids == 0 then return end
  local i = #ids == 1 and 1 or ui.choose("Which base computer?", opts)
  if i then
    server, serverLabel = ids[i], found[ids[i]]
    rc.base = server; hollow.saveConfig()
    lastFrame = nil
    hello()
  end
end

local function pickBoard()
  if #boards == 0 then return end
  local opts, vals = {}, {}
  for _, b in ipairs(boards) do opts[#opts + 1] = b.label; vals[#vals + 1] = b.id end
  for _, a in ipairs(apps) do opts[#opts + 1] = "App: " .. a.name; vals[#vals + 1] = "app:" .. a.id end
  opts[#opts + 1] = "Another base computer..."; vals[#vals + 1] = false
  local i = ui.choose("Show on this pocket", opts)
  if not i then return end
  if vals[i] == false then
    server = nil; rc.base = nil; hollow.saveConfig(); find(); return
  end
  rc.board = vals[i]; hollow.saveConfig()
  hello()
end

-- start
if not openModems() then
  ui.clear(theme.bg); ui.header("Base")
  for i, l in ipairs(ui.wrap("This needs a modem: an Advanced Ender Pocket Computer (a pocket computer crafted with an ender modem), or a wireless one for short range.", W - 3)) do
    ui.text(2, 2 + i, l, theme.dim, theme.bg)
  end
  os.pullEvent("key")
  return
end
if not rc.code then askCode() end
if not rc.code then return end
pickBtn, baseBtn = bar()
drawStatus({ status })
if server then hello() else find() end
local helloTimer = os.startTimer(HELLO_EVERY)
local findTimer = not server and os.startTimer(2) or nil

while true do
  local e, a, b, c, d = os.pullEvent()
  if e == "rednet_message" and c == PROTOCOL and type(b) == "table" then
    local from, msg = a, b
    if msg.type == "here" then
      found[from] = msg.label or ("#" .. from)
    elseif msg.type == "denied" then
      drawStatus({ "Your base said no: " .. tostring(msg.reason) .. ".", "Tap the top bar to enter the display code again." })
      server = nil
    elseif msg.type == "welcome" and from == server then
      serverLabel = msg.label or serverLabel
      boards, apps = msg.boards or boards, msg.apps or apps
      if msg.palette then for col, hex in pairs(msg.palette) do pcall(term.setPaletteColour, tonumber(col) or col, hex) end end
      pickBtn, baseBtn = bar()
      if not lastFrame then drawStatus({ "Connected to " .. tostring(serverLabel) .. ".", "Waiting for the first picture..." }) end
    elseif msg.type == "frame" and from == server and msg.mon == SCREEN then
      lastFrame = os.clock()
      if msg.clear then view.setBackgroundColor(theme.bg); view.clear() end
      for y, row in pairs(msg.rows or {}) do
        y = tonumber(y)
        if y and y <= H - 1 and type(row) == "table" and row[1] then
          view.setCursorPos(1, y)
          pcall(view.blit, row[1], row[2], row[3])
        end
      end
    end
  elseif e == "timer" and a == findTimer then
    findTimer = nil
    if not server then
      if next(found) then pickBase(); pickBtn, baseBtn = bar()
      else
        drawStatus({ "No base answered.", "On your base computer: Monitors > Set display code, and give it a wireless or ender modem. Then use the same code here (tap the top bar).", "Looking again..." })
        find(); findTimer = os.startTimer(4)
      end
    end
  elseif e == "timer" and a == helloTimer then
    openModems()
    if server then
      hello()
      if lastFrame and os.clock() - lastFrame > HELLO_EVERY * 3 then
        drawStatus({ "Lost the base. Out of range, or its chunk isn't loaded?", "Still trying..." })
        lastFrame = nil
      end
    end
    helloTimer = os.startTimer(HELLO_EVERY)
  elseif e == "mouse_click" then
    if c == 1 then
      if ui.hit(pickBtn, b, c) and server then pickBoard()
      else
        local i = ui.choose("Base", { "Change the display code", "Pick another base computer" })
        if i == 1 then askCode(); server = nil; find(); findTimer = os.startTimer(2)
        elseif i == 2 then server = nil; rc.base = nil; hollow.saveConfig(); find(); findTimer = os.startTimer(2) end
      end
      pickBtn, baseBtn = bar()
      if server then lastFrame = nil; hello() end
    elseif server then
      -- a tap on the picture goes to the base
      rednet.send(server, { type = "touch", code = rc.code, mon = SCREEN, x = b, y = c - 1 }, PROTOCOL)
    end
  elseif e == "term_resize" then
    W, H = term.getSize()
    view.reposition(1, 2, W, H - 1)
    pickBtn, baseBtn = bar()
    hello()
  end
end
]=] },
  { path = "hollow/apps/boilers.lua", data = [[
-- HollowOS Boilers: Mekanism Thermoelectric Boilers. Temperature, how much water it's boiling
-- (and the most it can), and its water, steam and coolant tanks. Tap the name to rename it.
local mk = hollow.mek
local theme = hollow.theme
local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end
local function short(n)
  n = n or 0
  if n >= 1e6 then return string.format("%.2fM", n / 1e6) end
  if n >= 1e4 then return string.format("%.1fk", n / 1e3) end
  return tostring(math.floor(n + 0.5))
end

dofile(hollow.root .. "/lib/devview.lua")(hollow)({
  title = "Boilers", event = "hollow_mek",
  empty = "No boilers yet. Put a Boiler Valve in a Thermoelectric Boiler's wall and connect it to this computer: touching it, or through wired modems (right-click each modem so it turns red).",
  list = function() return mk and mk.boilers or {} end,
  status = function(b)
    if not b.formed then return "NOT FORMED", theme.text, theme.panel end
    if b.boil > 0 and b.water < 0.1 then return "WATER LOW", colors.white, theme.err end
    if b.steam > 0.95 then return "STEAM FULL", colors.white, colors.orange end
    if b.boil > 0 then return "BOILING", colors.black, colors.lightBlue end
    return "IDLE", theme.text, theme.panel
  end,
  rows = function(b)
    if not b.formed then return { { text = "Finish building it: the valve can't see a whole boiler." } } end
    local r = {
      { "Boiling", short(b.boil) .. " / " .. short(b.maxBoil) .. " mB/t", b.maxBoil > 0 and b.boil / b.maxBoil or 0, colors.cyan },
      { "Temperature", math.floor(b.temp) .. " K", math.min(1, b.temp / 2000), b.temp > 1500 and colors.orange or theme.ok },
      { "Water", pct(b.water), b.water, b.water < 0.1 and theme.err or colors.blue },
      { "Steam", pct(b.steam), b.steam, b.steam > 0.95 and colors.orange or colors.lightGray },
    }
    if b.heated then r[#r + 1] = { "Hot coolant", pct(b.heated), b.heated, colors.red } end
    if b.cooled then r[#r + 1] = { "Coolant out", pct(b.cooled), b.cooled, colors.lightBlue } end
    r[#r + 1] = { "" }
    local more = {}
    if b.superheaters then more[#more + 1] = b.superheaters .. " superheating elements" end
    if b.capacity then more[#more + 1] = "can boil " .. short(b.capacity) .. " mB/t" end
    if #more > 0 then r[#r + 1] = { text = table.concat(more, ", ") } end
    if b.boil > 0 and b.water < 0.1 then r[#r + 1] = { text = "It's running out of water: pump more in, or it stops making steam.", colour = colors.orange }
    elseif b.steam > 0.95 then r[#r + 1] = { text = "The steam has nowhere to go: connect a turbine, or take steam out.", colour = colors.orange }
    elseif b.formed and b.boil == 0 and b.temp < 373 then r[#r + 1] = { text = "Too cold to boil: it needs heat (a fission reactor's hot coolant, or resistive heaters).", colour = colors.orange } end
    return r
  end,
  act = function() end,
  rename = function(b, n) mk.rename(b.name, n) end,
}, ...)
]] },
  { path = "hollow/apps/browser.lua", data = [[
-- HollowOS Browser: a text-mode web browser.
-- Pages come in through ComputerCraft's http API, so what it can reach depends on the
-- server's CC: Tweaked http settings. No images, styles or JavaScript: just the words and links.

local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local html = dofile(hollow.root .. "/lib/html.lua")

local HOME = "hollow:home"
local SEARCH = "https://lite.duckduckgo.com/lite/?q="
local MAX_BYTES = 512 * 1024
local AGENT = "HollowOS-Browser/" .. hollow.version .. " (ComputerCraft)"

cfg.browser = cfg.browser or {}
local bc = cfg.browser
bc.bookmarks = bc.bookmarks or {
  { title = "Darkmoon Hollow", url = "https://darkmoonhollow.xyz/" },
  { title = "Darkmoon Relay (issue tracker)", url = "https://relay.darkmoonhollow.xyz/" },
  { title = "Drakmoon Chronicles", url = "https://drakmoonchronicles.com/" },
  { title = "CC: Tweaked documentation", url = "https://tweaked.cc/" },
}

local pageTheme = {
  text = theme.text, link = colors.cyan, heading = theme.accent, strong = colors.white,
  em = theme.dim, code = colors.lime, bullet = theme.accent, rule = theme.panel,
}

local page = { url = HOME, doc = nil, src = nil, kind = "html", title = "Home", scroll = 0 }
local history = {}   -- { url, scroll } of pages before this one
local loading = nil  -- url being fetched
local status = nil   -- one-off message for the status line
local btns, addr, linkHits = {}, nil, {}

-- Pages ------------------------------------------------------------------------

local function esc(s) return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end

local function homeHTML()
  local t = { "<title>Home</title><h1>HollowOS Browser</h1>",
    "<p>Type an address or a search into the bar at the top. Links are in this colour; click one to follow it.</p>",
    "<h2>Bookmarks</h2><ul>" }
  for _, b in ipairs(bc.bookmarks) do
    t[#t + 1] = '<li><a href="' .. esc(b.url) .. '">' .. esc(b.title) .. "</a></li>"
  end
  t[#t + 1] = "</ul><p>Press <b>*</b> to bookmark the page you're on (or remove it).</p>"
  t[#t + 1] = "<h2>Good to know</h2><ul><li>Text only: no images, styles or JavaScript, so web apps won't work.</li>"
  t[#t + 1] = "<li><b>Save</b> (bottom right) stores the page in /downloads: handy for Lua programs.</li>"
  t[#t + 1] = "<li>Keys: Backspace goes back, arrow keys and Page Up/Down scroll, F5 reloads.</li></ul>"
  return table.concat(t)
end

local function errorHTML(url, why, detail)
  return "<title>Can't open page</title><h1>Can't open this page</h1><p><b>" .. esc(url) .. "</b></p><p>"
    .. esc(why) .. "</p>" .. (detail and ("<p><i>" .. esc(detail) .. "</i></p>") or "")
end

-- Rendering ------------------------------------------------------------------------

local function contentWidth() local w = term.getSize(); return w - 1 end

local function layout()
  local w = contentWidth()
  local yieldFn = function() os.queueEvent("browser_yield"); os.pullEvent("browser_yield") end
  if page.kind == "text" then page.doc = html.renderText(page.src, w, pageTheme)
  else page.doc = html.render(page.src, page.url, w, pageTheme, yieldFn) end
  if page.kind == "html" then page.title = page.doc.title or page.url end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, linkHits = {}, {}
  -- toolbar
  ui.fill(1, 1, w, 1, theme.panel)
  local x = 1
  local function tool(id, label, enabled)
    local fg = enabled == false and theme.bg or theme.text
    ui.text(x, 1, " " .. label .. " ", fg, theme.panel)
    btns[id] = { x = x, y = 1, w = #label + 2, h = 1 }
    x = x + #label + 2
  end
  tool("back", "\27", #history > 0)
  tool("reload", loading and "x" or "@")
  tool("home", "H")
  local marked = false
  for _, b in ipairs(bc.bookmarks) do if b.url == page.url then marked = true end end
  tool("mark", "*")
  if marked then ui.text(btns.mark.x + 1, 1, "*", colors.yellow, theme.panel) end
  local ax = x + 1
  local aw = w - ax
  addr = { x = ax, y = 1, w = aw, h = 1 }
  ui.fill(ax, 1, aw, 1, theme.bg)
  local shown = loading or page.url
  if shown == HOME then shown = "" end
  if #shown > aw - 1 then shown = shown:sub(1, aw - 2) .. "\187" end
  ui.text(ax + 1, 1, shown ~= "" and shown or "Search or type an address", shown ~= "" and theme.text or theme.dim, theme.bg)

  -- page
  local top, rows = 2, h - 2
  local lines = page.doc and page.doc.lines or {}
  page.scroll = math.max(0, math.min(page.scroll, math.max(0, #lines - rows)))
  for i = 1, rows do
    local l = lines[i + page.scroll]
    if l then
      local cx = 1 + (l.indent or 0)
      for _, r in ipairs(l.runs) do
        ui.text(cx, top + i - 1, r.text, r.fg or theme.text, theme.bg)
        if r.link then
          linkHits[#linkHits + 1] = { x = cx, y = top + i - 1, w = #r.text, h = 1, link = r.link }
        end
        cx = cx + #r.text
      end
    end
  end
  -- scrollbar
  if #lines > rows then
    ui.fill(w, top, 1, rows, theme.panel)
    local size = math.max(1, math.floor(rows * rows / #lines))
    local pos = math.floor((rows - size) * page.scroll / math.max(1, #lines - rows) + 0.5)
    ui.fill(w, top + pos, 1, size, theme.accent)
  end

  -- status line
  ui.fill(1, h, w, 1, theme.panel)
  local left = status or (loading and ("Loading " .. loading .. "...")) or page.title or ""
  local right = ""
  if #lines > rows then right = math.min(#lines, page.scroll + rows) .. "/" .. #lines .. " " end
  local save = ui.button(w - 5, h, "Save", theme.bar, theme.text)
  btns.save = save
  ui.text(2, h, ui.trunc(left, w - #right - 10), status and theme.moon or theme.dim, theme.panel)
  ui.text(w - 6 - #right, h, right, theme.dim, theme.panel)
end

-- Loading --------------------------------------------------------------------------

local function show(url, src, kind, scroll)
  page = { url = url, src = src, kind = kind or "html", scroll = scroll or 0, title = url }
  status = "Laying out the page..."
  draw()
  layout()
  status = nil
  hollow.setTitle(ui.trunc(page.title or "Browser", 14))
end

-- Fetches url. Returns body, contentType, or nil, reason, detail.
local function fetch(url)
  if not http then return nil, "The internet is turned off for computers on this server.",
    "An admin can turn it on in CC: Tweaked's server config (http enabled)." end
  if http.checkURL then
    local ok, why = http.checkURL(url)
    if not ok then return nil, "This server doesn't allow that address.", why end
  end
  loading = url
  draw()
  http.request({ url = url, headers = { ["User-Agent"] = AGENT, ["Accept"] = "text/html,text/plain;q=0.9,*/*;q=0.5" } })
  while true do
    local e, a, b, c = os.pullEvent()
    if e == "http_success" and a == url then
      loading = nil
      local headers = b.getResponseHeaders and b.getResponseHeaders() or {}
      local body = b.readAll() or ""
      b.close()
      local ctype = ""
      for k, v in pairs(headers) do if k:lower() == "content-type" then ctype = v:lower() end end
      if #body > MAX_BYTES then body = body:sub(1, MAX_BYTES) end
      return body, ctype
    elseif e == "http_failure" and a == url then
      loading = nil
      if c then
        -- an error page (404 and so on) still has something to show
        local body = c.readAll() or ""
        local code = c.getResponseCode and c.getResponseCode()
        c.close()
        if #body > 0 then return body, "text/html", code end
      end
      return nil, "The page couldn't be loaded.", tostring(b)
    elseif e == "mouse_click" and ui.hit(btns.reload, b, c) then
      loading = nil
      return nil, "Stopped."
    elseif e == "term_resize" then
      draw()
    end
  end
end

local function looksLikeHTML(ctype, body)
  if ctype:find("html", 1, true) then return true end
  if ctype ~= "" and not ctype:find("xml", 1, true) then return false end
  return body:sub(1, 600):lower():find("<html", 1, true) or body:sub(1, 600):lower():find("<!doctype html", 1, true)
end

local function open(url, keepHistory, scroll)
  if keepHistory ~= false and page.url then
    history[#history + 1] = { url = page.url, scroll = page.scroll }
    if #history > 50 then table.remove(history, 1) end
  end
  if url == HOME then show(HOME, homeHTML(), "html", scroll); return end
  local body, ctype, detail = fetch(url)
  if not body then
    show(url, errorHTML(url, ctype or "Unknown error", detail), "html")
    return
  end
  page.raw = body
  if looksLikeHTML(ctype or "", body) then show(url, body, "html", scroll)
  elseif (ctype or ""):find("^text/") or (ctype or ""):find("json") or (ctype or ""):find("lua") or ctype == "" or (ctype or ""):find("javascript") then
    show(url, body, "text", scroll)
    page.title = url:match("([^/]+)$") or url
  else
    show(url, errorHTML(url, "This is a " .. ctype .. " file, which can't be shown as text.",
      "Press Save to store it in /downloads."), "html")
  end
  page.raw = body
end

local function go(input)
  input = input:gsub("^%s+", ""):gsub("%s+$", "")
  if input == "" then return end
  local url
  if input:match("^%a[%w+.-]*://") or input:match("^hollow:") then url = input
  elseif input:find(" ", 1, true) or not input:find(".", 1, true) then url = SEARCH .. html.urlencode(input)
  else url = "https://" .. input end
  open(url)
end

local function back()
  local prev = table.remove(history)
  if prev then open(prev.url, false, prev.scroll) end
end

local function savePage()
  if not page.raw and page.url ~= HOME then return end
  local name = (page.url:gsub("[?#].*$", ""):match("([^/]+)$") or "page")
  if not name:find(".", 1, true) then name = name .. (page.kind == "html" and ".html" or ".txt") end
  local path = ui.prompt("Save page", "Save to (a name alone goes in /downloads):", name)
  if not path or path == "" then return end
  if not path:find("/", 1, true) then path = "/downloads/" .. path end
  local f = fs.open(path, "w")
  if not f then ui.alert("Save page", "Couldn't write " .. path .. "."); return end
  f.write(page.raw or page.src or "")
  f.close()
  hollow.notify("Saved " .. path)
end

local function toggleBookmark()
  if page.url == HOME then return end
  for i, b in ipairs(bc.bookmarks) do
    if b.url == page.url then
      table.remove(bc.bookmarks, i)
      hollow.saveConfig()
      hollow.notify("Bookmark removed")
      return
    end
  end
  bc.bookmarks[#bc.bookmarks + 1] = { title = ui.trunc(page.title or page.url, 40), url = page.url }
  hollow.saveConfig()
  hollow.notify("Bookmarked")
end

-- Main -------------------------------------------------------------------------------

local start = ...
if start then go(start) else show(HOME, homeHTML()) end
draw()
while true do
  local e, a, x, y = os.pullEvent()
  local w, h = term.getSize()
  local rows = h - 2
  if e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "back" then back()
    elseif id == "reload" then open(page.url, false, page.scroll)
    elseif id == "home" then open(HOME)
    elseif id == "mark" then toggleBookmark()
    elseif id == "save" then savePage()
    elseif ui.hit(addr, x, y) then
      ui.fill(addr.x, 1, addr.w, 1, theme.bg)
      local v = ui.input(addr.x + 1, 1, addr.w - 1, { default = page.url ~= HOME and page.url or "", bg = theme.bg })
      if v then go(v) end
    else
      for _, hit in ipairs(linkHits) do
        if ui.hit(hit, x, y) then
          local url = page.doc.links[hit.link]
          if url then
            if url:find("#", 1, true) and url:gsub("#.*$", "") == page.url:gsub("#.*$", "") then
              page.scroll = 0 -- a jump within this page: go to the top
            else
              open(url)
            end
          end
          break
        end
      end
    end
    draw()
  elseif e == "mouse_scroll" then
    page.scroll = page.scroll + a * 3
    draw()
  elseif e == "key" then
    if a == keys.down then page.scroll = page.scroll + 1
    elseif a == keys.up then page.scroll = page.scroll - 1
    elseif a == keys.pageDown or a == keys.space then page.scroll = page.scroll + rows - 1
    elseif a == keys.pageUp then page.scroll = page.scroll - rows + 1
    elseif a == keys.home then page.scroll = 0
    elseif a == keys["end"] then page.scroll = 1e9
    elseif a == keys.backspace then back()
    elseif a == keys.f5 then open(page.url, false, page.scroll) end
    draw()
  elseif e == "term_resize" then
    layout()
    draw()
  end
end
]] },
  { path = "hollow/apps/calculator.lua", data = [[
-- HollowOS Calculator: buttons or the keyboard. + - * / ^, brackets, % (of a hundred), decimals.
local ui, theme = hollow.ui, hollow.theme
local expr, result, err = "", nil, nil
local keysGrid = {
  { "C", "(", ")", "/" },
  { "7", "8", "9", "*" },
  { "4", "5", "6", "-" },
  { "1", "2", "3", "+" },
  { "0", ".", "^", "%" },
  { "<", "ans", "=", "=" },
}
local hits = {}
local ans = 0

-- A small parser, so nothing typed here runs as Lua.
local function evaluate(s)
  local pos = 1
  local function peek() return s:sub(pos, pos) end
  local function skip() while peek():match("%s") do pos = pos + 1 end end
  local expr_
  local function number()
    skip()
    if s:sub(pos, pos + 2) == "ans" then pos = pos + 3; return ans end
    local n = s:match("^%d*%.?%d+", pos) or s:match("^%d+%.?", pos)
    if not n then error("Expected a number", 0) end
    pos = pos + #n
    return tonumber(n)
  end
  local function atom()
    skip()
    local c = peek()
    if c == "(" then
      pos = pos + 1
      local v = expr_()
      skip()
      if peek() ~= ")" then error("Missing )", 0) end
      pos = pos + 1
      return v
    elseif c == "-" then pos = pos + 1; return -atom()
    elseif c == "+" then pos = pos + 1; return atom()
    end
    return number()
  end
  local function postfix()
    local v = atom()
    skip()
    while peek() == "%" do pos = pos + 1; v = v / 100; skip() end
    return v
  end
  local function power()
    local v = postfix()
    skip()
    if peek() == "^" then pos = pos + 1; return v ^ power() end
    return v
  end
  local function term_()
    local v = power()
    while true do
      skip()
      local c = peek()
      if c == "*" then pos = pos + 1; v = v * power()
      elseif c == "/" then
        pos = pos + 1
        local d = power()
        if d == 0 then error("Can't divide by zero", 0) end
        v = v / d
      elseif c == "(" then v = v * power() -- 2(3) = 6
      else return v end
    end
  end
  expr_ = function()
    local v = term_()
    while true do
      skip()
      local c = peek()
      if c == "+" then pos = pos + 1; v = v + term_()
      elseif c == "-" then pos = pos + 1; v = v - term_()
      else return v end
    end
  end
  local v = expr_()
  skip()
  if pos <= #s then error("Unexpected " .. s:sub(pos, pos), 0) end
  return v
end

local function fmt(v)
  if v ~= v or v == math.huge or v == -math.huge then return "not a number" end
  if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
  local s = string.format("%.10g", v)
  return s
end

local function calc()
  if expr == "" then return end
  local ok, v = pcall(evaluate, expr)
  if ok then result, err, ans = v, nil, v else result, err = nil, v end
end

local function press(k)
  if k == "C" then expr, result, err = "", nil, nil
  elseif k == "<" then expr = expr:sub(1, -2); err = nil
  elseif k == "=" then calc()
  elseif k == "ans" then expr = expr .. "ans"
  else
    -- typing after a result starts a new sum, unless it's an operator (then it carries on from the answer)
    if result and not err and expr ~= "" and k:match("^[%d%.%(]$") then expr = "" end
    if result and not err and k:match("^[%+%-%*/%^%%]$") then expr = "ans" end
    result = nil
    expr = expr .. k
  end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Calculator")
  -- display
  ui.fill(2, 3, w - 2, 3, theme.panel)
  local shown = expr ~= "" and expr or "0"
  ui.text(w - 1 - math.min(#shown, w - 4), 3, ui.trunc(shown:sub(-(w - 4)), w - 4), theme.dim, theme.panel)
  local big = err or (result and ("= " .. fmt(result))) or ""
  ui.text(w - 1 - math.min(#big, w - 4), 4, ui.trunc(big, w - 4), err and theme.err or theme.text, theme.panel)
  -- keypad
  hits = {}
  local top = 7
  local rowsAvail = h - top + 1
  local kh = rowsAvail >= 12 and 2 or 1
  local gap = rowsAvail >= 12 and 0 or 0
  local kw = math.max(3, math.floor((math.min(w, 40) - 3) / 4))
  local x0 = math.floor((w - (kw * 4 + 3)) / 2) + 1
  for r, row in ipairs(keysGrid) do
    local y = top + (r - 1) * (kh + gap)
    if y + kh - 1 > h then break end
    local c = 1
    while c <= 4 do
      local k = row[c]
      local span = 1
      while row[c + span] == k do span = span + 1 end
      local x = x0 + (c - 1) * (kw + 1)
      local bw = kw * span + (span - 1)
      local bg, fg = theme.panel, theme.text
      if k == "=" then bg, fg = theme.accent, theme.onAccent
      elseif k == "C" then bg, fg = theme.err, colors.white
      elseif k:match("^[%+%-%*/%^%%%(%)]$") then bg, fg = theme.bar, theme.moon end
      ui.fill(x, y, bw, kh, bg)
      local label = k == "<" and "\27" or k
      ui.text(x + math.floor((bw - #label) / 2), y + math.floor((kh - 1) / 2), label, fg, bg)
      hits[#hits + 1] = { key = k, x = x, y = y, w = bw, h = kh }
      c = c + span
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    for _, b in ipairs(hits) do if ui.hit(b, x, y) then press(b.key) end end
    draw()
  elseif e == "char" then
    if a:match("^[%d%.%+%-%*/%^%%%(%)]$") then press(a); draw()
    elseif a == "=" then press("="); draw()
    elseif a:lower() == "c" then press("C"); draw() end
  elseif e == "key" then
    if a == keys.enter or a == keys.numPadEnter then press("="); draw()
    elseif a == keys.backspace then press("<"); draw()
    elseif a == keys.delete then press("C"); draw() end
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/calendar.lua", data = [[
-- HollowOS Calendar: events on Minecraft days, with reminders. The next two weeks at the top,
-- what's coming up underneath.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local C = hollow.calendar
local btns, rows, cells = {}, {}, {}
local sel = nil
local pickDay = nil

if not C then
  ui.clear(theme.bg); ui.header("Calendar")
  ui.text(2, 3, "The calendar service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local function clockOf(hours)
  local h = math.floor(hours)
  local m = math.floor((hours - h) * 60 + 0.5)
  if m == 60 then h, m = h + 1, 0 end
  return string.format("%02d:%02d", h % 24, m)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local today = os.day()
  ui.header("Calendar", "Day " .. today .. ", " .. textutils.formatTime(os.time(), false))
  -- two weeks: 7 columns
  local cw = math.max(4, math.floor((w - 2) / 7))
  local up = C.upcoming()
  local has = {}
  for _, u in ipairs(up) do has[math.floor(u.at)] = (has[math.floor(u.at)] or 0) + 1 end
  cells = {}
  for r = 0, 1 do
    for c = 0, 6 do
      local d = today + r * 7 + c
      local x, y = 2 + c * cw, 3 + r * 2
      local isToday = d == today
      local isPick = d == pickDay
      local bg = isPick and theme.accent or (isToday and theme.panel or theme.bg)
      ui.fill(x, y, cw - 1, 1, bg)
      local label = tostring(d)
      ui.text(x, y, ui.trunc(label, cw - 2), isPick and theme.onAccent or (isToday and theme.moon or theme.text), bg)
      if has[d] then ui.text(x + cw - 2, y, "\7", colors.yellow, bg) end
      cells[#cells + 1] = { day = d, x = x, y = y, w = cw - 1, h = 1 }
    end
  end
  -- upcoming
  local y0 = 8
  ui.fill(1, y0 - 1, w, 1, theme.panel)
  ui.text(2, y0 - 1, pickDay and ("Day " .. pickDay) or "Coming up", theme.moon, theme.panel)
  rows = {}
  local list = {}
  for _, u in ipairs(up) do
    if not pickDay or math.floor(u.at) == pickDay then list[#list + 1] = u end
  end
  if #list == 0 then ui.text(2, y0 + 1, pickDay and "Nothing that day." or "Nothing planned. Press New event.", theme.dim, theme.bg) end
  for i = 1, h - y0 - 1 do
    local u = list[i]
    if not u then break end
    local y = y0 + i - 1
    local on = sel == u.e.id
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, w, 1, bg)
    local d = math.floor(u.at)
    local when = (d == today and "Today" or (d == today + 1 and "Tomorrow" or ("Day " .. d))) .. " " .. clockOf((u.at - d) * 24)
    ui.text(2, y, when, on and theme.onAccent or theme.moon, bg)
    local rep = (u.e["repeat"] == "daily" and " (daily)") or (u.e["repeat"] == "weekly" and " (weekly)") or ""
    ui.text(2 + #when + 2, y, ui.trunc(u.e.title .. rep, w - #when - 5), on and theme.onAccent or theme.text, bg)
    rows[#rows + 1] = { id = u.e.id, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = { { id = "new", label = "New event" } }
  if sel then items[#items + 1] = { id = "delete", label = "Delete", bg = theme.bar, fg = theme.err } end
  if pickDay then items[#items + 1] = { id = "all", label = "Show all", bg = theme.bar, fg = theme.text } end
  btns = ui.buttonRow(2, h, items, w)
end

local function new()
  local title = ui.prompt("New event", "What is it? (like \"Raid night\" or \"Harvest\")", "")
  if not title or title == "" then return end
  local day = tonumber(ui.prompt("New event", "Which Minecraft day? Today is day " .. os.day() .. ".", tostring(pickDay or os.day())) or "")
  if not day then return end
  local tm = C.parseTime(ui.prompt("New event", "What time? (24 hour, like 18:00; sunset is about 18:00)", "18:00"))
  if not tm then ui.alert("Calendar", "That time didn't make sense. Use hh:mm, like 18:30."); return end
  local r = ui.choose("Repeat", { "Just once", "Every day", "Every week" }) or 1
  local warn = ({ 0, 1, 3 })[ui.choose("Remind me before", { "Only when it starts", "An hour before (game time)", "3 hours before" }) or 1]
  C.add({ title = title, day = math.floor(day), time = tm, ["repeat"] = ({ "none", "daily", "weekly" })[r], warn = warn })
  hollow.notify("Added: " .. title, 3)
end

draw()
local timer = os.startTimer(5)
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_calendar" or e == "term_resize" then draw()
  elseif e == "timer" and a == timer then draw(); timer = os.startTimer(5)
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "new" then new()
    elseif id == "delete" and sel then C.remove(sel); sel = nil
    elseif id == "all" then pickDay = nil
    else
      for _, c in ipairs(cells) do if ui.hit(c, x, y) then pickDay = (pickDay == c.day) and nil or c.day end end
      local hit = nil
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then hit = r.id end end
      if hit then sel = (sel == hit) and nil or hit end
    end
    draw()
  end
end
]] },
  { path = "hollow/apps/cameras.lua", data = [=[
-- HollowOS Cameras: watch Hollow Cameras security cameras, on this computer or another one.
-- A grid of every camera; tap one to watch it big, tap the picture's edges to turn it, scroll or
-- + and - to zoom. Who lists what the camera sees, Snap saves a picture for Images.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local img = dofile("/hollow/lib/camimg.lua")
local cams = hollow.cameras
cfg.cameras = cfg.cameras or {}
local cc = cfg.cameras
cc.alerts = cc.alerts or { player = true }

if not cams then
  ui.clear(theme.bg); ui.header("Cameras")
  ui.text(2, 3, "The cameras service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local KIND_COLOUR = { player = colors.white, hostile = colors.red, passive = colors.lime, item = colors.yellow }
local KIND_LETTER = { player = "P", hostile = "H", passive = "A", item = "I" }
local TURN, TILT = 15, 10

local mode = "grid"   -- "grid", "one" or "log"
local cur = nil       -- the camera shown big (an entry of cams.all())
local frames = {}     -- key -> { rows, sharp, err }
local tiles, btns, area = {}, {}, nil
local who = nil       -- what the camera sees, when Who is on
local rot = nil       -- { yaw, pitch, zoom } of the camera shown big
local page, scroll = 1, 0
local timer

-- the picture area for the current screen: x, y, w, h
local function pictureArea()
  local w, h = term.getSize()
  return 1, 2, w, h - 2
end

local function fetch(cam, w, h)
  local rw, rh, sharp = img.request(w, h, cc.sharp ~= false)
  local ok, rows = cams.call(cam, "getFrame", rw, rh)
  local f = frames[cam.key] or {}
  if ok and type(rows) == "table" then f.rows, f.sharp, f.err, f.w, f.h = rows, sharp, nil, w, h
  else f.err = tostring(rows or "no picture") end
  frames[cam.key] = f
end

-- how many columns gives the biggest pictures for n cameras in w x h
local function layout(n, w, h)
  local best, bestScore = nil, -1
  for cols = 1, n do
    local rows = math.ceil(n / cols)
    local tw = math.floor((w - (cols - 1)) / cols)
    local th = math.floor((h - (rows - 1)) / rows)
    local score = math.min(tw / 2, th)
    if tw >= 10 and th >= 4 and score > bestScore then best, bestScore = cols, score end
  end
  return best
end

-- the cameras on this page and how they're laid out
local function gridPlan()
  local all = cams.all()
  local x0, y0, w, h = pictureArea()
  local per = #all
  while per > 1 and not layout(per, w, h) do per = per - 1 end
  per = math.max(per, 1)
  local pages = math.max(1, math.ceil(#all / per))
  page = math.max(1, math.min(page, pages))
  local list = {}
  for i = (page - 1) * per + 1, math.min(#all, page * per) do list[#list + 1] = all[i] end
  local cols = layout(#list, w, h) or 1
  local rows = math.max(1, math.ceil(#list / cols))
  local tw = math.floor((w - (cols - 1)) / cols)
  local th = math.floor((h - (rows - 1)) / rows)
  local plan = {}
  for i, cam in ipairs(list) do
    local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
    plan[i] = { cam = cam, x = x0 + c * (tw + 1), y = y0 + r * (th + 1), w = tw, h = th }
  end
  return plan, pages, #all
end

local function refresh()
  if mode == "grid" then
    for _, t in ipairs((gridPlan())) do fetch(t.cam, t.w, t.h - 1) end
  elseif mode == "one" and cur then
    local _, _, w, h = pictureArea()
    fetch(cur, w, h)
    if who then
      local ok, list = cams.call(cur, "getEntities")
      who = (ok and type(list) == "table") and list or {}
    end
  end
end

local function placeholder(x, y, w, h, text)
  ui.fill(x, y, w, h, colors.black)
  local lines = ui.wrap(text, math.max(1, w - 2))
  for i, l in ipairs(lines) do
    if i <= h then ui.text(x + 1, y + math.floor((h - #lines) / 2) + i - 1, l, colors.gray, colors.black) end
  end
end

local function drawFrame(cam, x, y, w, h)
  local f = frames[cam.key]
  if f and f.rows then
    img.draw(x, y, w, h, f.rows, f.sharp)
    if f.err then ui.text(x, y + h - 1, ui.trunc(" " .. f.err .. " ", w), colors.white, colors.red) end
  else
    placeholder(x, y, w, h, f and f.err or "Connecting...")
  end
end

local function drawWho(x, y, w, h)
  local bw = math.min(24, w - 2)
  if bw < 10 then return end
  local bx = x + w - bw
  local list = who or {}
  local n = math.min(#list, h - 2)
  ui.fill(bx, y, bw, n + 2, theme.panel)
  ui.text(bx + 1, y, ui.trunc(#list == 0 and "Nobody in view" or ("In view: " .. #list), bw - 2), theme.moon, theme.panel)
  table.sort(list, function(a, b) return (tonumber(a.distance) or 0) < (tonumber(b.distance) or 0) end)
  for i = 1, n do
    local e = list[i]
    local k = tostring(e.kind or "")
    local d = tonumber(e.distance) and (math.floor(tonumber(e.distance)) .. "m") or ""
    ui.text(bx + 1, y + i, KIND_LETTER[k] or "?", KIND_COLOUR[k] or theme.text, theme.panel)
    ui.text(bx + 3, y + i, ui.trunc(tostring(e.name or e.type or "?"), bw - 5 - #d), theme.text, theme.panel)
    ui.text(bx + bw - #d - 1, y + i, d, theme.dim, theme.panel)
  end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  tiles, btns, area = {}, {}, nil
  local all = cams.all()
  if mode == "log" then
    ui.header("Cameras", "motion log")
    local log = cams.log
    local per = h - 3
    scroll = math.max(0, math.min(scroll, math.max(0, #log - per)))
    if #log == 0 then ui.text(2, 3, "Nobody has been seen yet.", theme.dim, theme.bg) end
    for i = 1, per do
      local l = log[i + scroll]
      if not l then break end
      local y = 2 + i
      ui.text(2, y, l.time, theme.dim, theme.bg)
      local tx = 3 + #l.time
      ui.text(tx, y, KIND_LETTER[l.kind] or "?", KIND_COLOUR[l.kind] or theme.text, theme.bg)
      local right = l.camera .. (l.dist and (" " .. l.dist .. "m") or "")
      local room = w - tx - 3
      if #right > room / 2 then right = ui.trunc(right, math.floor(room / 2)) end
      ui.text(tx + 2, y, ui.trunc(l.who, room - #right - 1), theme.text, theme.bg)
      ui.text(w - #right, y, right, theme.dim, theme.bg)
    end
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "grid", label = "Cameras" }, { id = "alerts", label = "Alerts", bg = theme.bar, fg = theme.text } }, w)
    return
  end

  if #all == 0 then
    mode = "grid"
    ui.header("Cameras", "none")
    local text = "No cameras yet. Place a Hollow Cameras camera next to this computer, or connect it with a wired modem (right-click the modem so it turns red)."
    if cams.networkReady() then
      text = text .. "\n\nCameras on your other HollowOS computers show up here too (they need a modem)."
    else
      text = text .. "\n\nTo watch another computer's cameras (from a pocket, say), give both computers the same share code in Network."
    end
    local y = 3
    for para in (text .. "\n"):gmatch("(.-)\n") do
      for _, l in ipairs(ui.wrap(para, w - 3)) do
        if y < h - 1 then ui.text(2, y, l, theme.dim, theme.bg) end
        y = y + 1
      end
    end
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "log", label = "Log", bg = theme.bar, fg = theme.text }, { id = "alerts", label = "Alerts", bg = theme.bar, fg = theme.text } }, w)
    return
  end

  if mode == "one" and cur then
    local sub = cur.from and ("on " .. cur.from) or nil
    if rot then sub = (sub and (sub .. "  ") or "") .. "x" .. string.format("%g", math.floor((rot.zoom or 1) * 10 + 0.5) / 10) end
    ui.header(ui.trunc(cur.label, math.max(6, w - 14)), sub)
    local x, y, aw, ah = pictureArea()
    area = { x = x, y = y, w = aw, h = ah }
    drawFrame(cur, x, y, aw, ah)
    -- where to tap to turn
    local my, mx = y + math.floor(ah / 2), x + math.floor(aw / 2)
    ui.text(x, my, "\17", colors.white, colors.gray)
    ui.text(x + aw - 1, my, "\16", colors.white, colors.gray)
    ui.text(mx, y, "\30", colors.white, colors.gray)
    ui.text(mx, y + ah - 1, "\31", colors.white, colors.gray)
    if who then drawWho(x, y, aw, ah) end
    ui.fill(1, h, w, 1, theme.panel)
    local items = {
      { id = "back", label = "<" },
      { id = "out", label = "-", bg = theme.bar, fg = theme.text },
      { id = "in", label = "+", bg = theme.bar, fg = theme.text },
      { id = "who", label = "Who", bg = who and theme.accent or theme.bar, fg = who and theme.onAccent or theme.text },
      { id = "snap", label = "Snap", bg = theme.bar, fg = theme.text },
      { id = "name", label = "Name", bg = theme.bar, fg = theme.text },
    }
    if #cams.allScreens() > 0 then items[#items + 1] = { id = "screen", label = "Screen", bg = theme.bar, fg = theme.text } end
    if w < 32 then
      -- a pocket: Snap, Name and Screen go in a menu
      items = { items[1], items[2], items[3], items[4], { id = "more", label = "\187", bg = theme.bar, fg = theme.text } }
    end
    btns = ui.buttonRow(1, h, items, w)
    return
  end

  -- the grid
  local plan, pages, n = gridPlan()
  ui.header("Cameras", n .. " camera" .. (n == 1 and "" or "s") .. (pages > 1 and ("  page " .. page .. "/" .. pages) or ""))
  for _, t in ipairs(plan) do
    local label = t.cam.label .. (t.cam.from and (" \7 " .. t.cam.from) or "")
    ui.fill(t.x, t.y, t.w, 1, theme.panel)
    ui.text(t.x + 1, t.y, ui.trunc(label, t.w - 2), theme.text, theme.panel)
    drawFrame(t.cam, t.x, t.y + 1, t.w, t.h - 1)
    tiles[#tiles + 1] = { x = t.x, y = t.y, w = t.w, h = t.h, cam = t.cam }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "log", label = "Log", bg = theme.bar, fg = theme.text },
    { id = "sharp", label = cc.sharp ~= false and "Sharp" or "Fast", bg = theme.bar, fg = theme.text },
    { id = "alerts", label = "Alerts", bg = theme.bar, fg = theme.text },
  }
  if #cams.allScreens() > 0 then items[#items + 1] = { id = "screens", label = "Screens", bg = theme.bar, fg = theme.text } end
  if pages > 1 then
    table.insert(items, 1, { id = "prev", label = "\17", bg = theme.bar, fg = theme.text })
    table.insert(items, 2, { id = "next", label = "\16", bg = theme.bar, fg = theme.text })
  end
  btns = ui.buttonRow(1, h, items, w)
end

local function readRotation()
  if not cur then rot = nil; return end
  local ok, yaw, pitch, zoom = cams.call(cur, "getRotation")
  rot = ok and { yaw = tonumber(yaw) or 0, pitch = tonumber(pitch) or 0, zoom = tonumber(zoom) or 1 } or nil
end

local function turn(dyaw, dpitch, zoomBy)
  if not cur then return end
  local yaw, pitch, zoom = cams.turn(cur, dyaw, dpitch, zoomBy)
  if yaw then rot = { yaw = yaw, pitch = pitch, zoom = zoom }
  else hollow.notify("Couldn't turn the camera: " .. tostring(pitch), 4) end
  refresh()
end

local function snapshot()
  local f = cur and frames[cur.key]
  if not f or not f.rows then hollow.notify("No picture to save yet", 3); return end
  local _, _, w, h = pictureArea()
  local data = img.bimg(f.rows, w, h, f.sharp, cur.label)
  local dir = dofile("/hollow/lib/disks.lua").place("images", #data, false) or "/images"
  if not fs.exists(dir) then fs.makeDir(dir) end
  local base = "camera-" .. cur.label:lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", "") .. "-day" .. os.day()
  local p, k = fs.combine(dir, base .. ".bimg"), 2
  while fs.exists(p) do p = fs.combine(dir, base .. "-" .. k .. ".bimg"); k = k + 1 end
  local ok = pcall(function() local fh = fs.open(p, "wb"); fh.write(data); fh.close() end)
  hollow.notify(ok and ("Saved " .. fs.getName(p) .. " (in Images)") or "No room to save the picture", 4)
end

local function alertsMenu()
  while true do
    local opts = {}
    local kinds = { "player", "hostile", "passive", "item" }
    for i, k in ipairs(kinds) do
      opts[i] = "Alert for " .. (cams.KINDS[k] or k):lower() .. "s: " .. (cc.alerts[k] and "on" or "off")
    end
    opts[#opts + 1] = "Lock down when a stranger is seen: " .. (cc.lockdown and "on" or "off")
    local i = ui.choose("Camera alerts", opts)
    if not i then break end
    if kinds[i] then cc.alerts[kinds[i]] = not cc.alerts[kinds[i]] or nil
    else
      if cc.lockdown or ui.confirm("Lock down", "Lock the base down (Security) when a camera sees a player you haven't trusted?", "Turn on") then
        cc.lockdown = not cc.lockdown
      end
    end
    hollow.saveConfig()
  end
end

-- Camera Screens: the mod's own screen blocks, which show a camera's real in-game picture
local function screenLabel(sc)
  local showing = "off"
  if sc.showing ~= nil then
    showing = "?"
    for _, c in ipairs(cams.all()) do
      if c.info and c.info.id ~= nil and tostring(c.info.id) == tostring(sc.showing) then showing = c.label end
    end
  end
  return sc.label .. (sc.from and (" (" .. sc.from .. ")") or "") .. ": " .. showing
end

local function pickScreen(title)
  local screens = cams.allScreens()
  if #screens == 0 then
    ui.alert("No Camera Screens", "Place a Camera Screen from the Hollow Cameras mod next to a computer (or on its wired modem). It shows a camera's real in-game picture.")
    return nil
  end
  local opts = {}
  for i, sc in ipairs(screens) do opts[i] = screenLabel(sc) end
  local i = ui.choose(title, opts)
  return i and screens[i]
end

local function showOn(screen, cam)
  local ok, err = cams.show(screen, cam)
  if ok then hollow.notify(cam and (screen.label .. " shows " .. cam.label) or (screen.label .. " is off"), 3)
  else hollow.notify("Couldn't change the screen: " .. tostring(err), 5) end
end

local function screensMenu()
  local sc = pickScreen("Camera Screens")
  if not sc then return end
  local all = cams.all()
  local opts = {}
  for i, c in ipairs(all) do opts[i] = c.label .. (c.from and (" (" .. c.from .. ")") or "") end
  opts[#opts + 1] = "Turn the screen off"
  local i = ui.choose("Show on " .. sc.label, opts)
  if not i then return end
  showOn(sc, all[i])
end

local function open(cam)
  cur, who, rot, mode = cam, nil, nil, "one"
  readRotation()
  draw()
  refresh()
end

local act
function act(id)
  if id == "back" or id == "grid" then mode, cur, who = "grid", nil, nil; refresh()
  elseif id == "log" then mode, scroll = "log", 0
  elseif id == "alerts" then alertsMenu()
  elseif id == "sharp" then cc.sharp = (cc.sharp == false); hollow.saveConfig(); frames = {}; refresh()
  elseif id == "prev" then page = page - 1; refresh()
  elseif id == "next" then page = page + 1; refresh()
  elseif id == "in" then turn(0, 0, 1.5)
  elseif id == "out" then turn(0, 0, 1 / 1.5)
  elseif id == "who" then
    if who then who = nil else who = {}; refresh() end
  elseif id == "screens" then screensMenu()
  elseif id == "screen" and cur then
    local sc = pickScreen("Show " .. cur.label .. " on")
    if sc then showOn(sc, cur) end
  elseif id == "more" and cur then
    local opts = { "Snap (save the picture)", "Rename the camera" }
    if #cams.allScreens() > 0 then opts[3] = "Show on a Camera Screen" end
    local i = ui.choose(cur.label, opts)
    if i == 1 then act("snap") elseif i == 2 then act("name") elseif i == 3 then act("screen") end
  elseif id == "snap" then snapshot()
  elseif id == "name" and cur then
    local name = ui.prompt("Rename camera", "A name for this camera (for example: Front door, Gate room):", cur.label)
    if name and name ~= "" then
      local ok, err = cams.call(cur, "setName", name)
      if ok then cur.label = name; if not cur.src then cams.refresh() end
      else hollow.notify("Couldn't rename it: " .. tostring(err), 4) end
    end
  end
end

local function rate() return mode == "one" and 0.5 or 1 end

draw()
refresh()
draw()
timer = os.startTimer(rate())
while true do
  local e, a, x, y = os.pullEvent()
  if e == "timer" and a == timer then
    if mode ~= "log" then refresh(); draw() end
    timer = os.startTimer(rate())
  elseif e == "hollow_cameras" or e == "term_resize" then
    -- a camera that went away: back to the grid
    if cur then
      local still = false
      for _, c in ipairs(cams.all()) do if c.key == cur.key then still = true; cur.label = c.label end end
      if not still then mode, cur, who = "grid", nil, nil end
    end
    draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id); draw()
    elseif mode == "grid" then
      for _, t in ipairs(tiles) do
        if x >= t.x and x < t.x + t.w and y >= t.y and y < t.y + t.h then open(t.cam); break end
      end
      draw()
    elseif mode == "one" and area and y >= area.y and y < area.y + area.h then
      local fx, fy = (x - area.x) / area.w, (y - area.y) / area.h
      if fx < 0.25 then turn(-TURN, 0)
      elseif fx >= 0.75 then turn(TURN, 0)
      elseif fy < 0.3 then turn(0, -TILT)
      elseif fy >= 0.7 then turn(0, TILT)
      end
      draw()
    end
  elseif e == "mouse_scroll" then
    if mode == "one" then turn(0, 0, a < 0 and 1.5 or 1 / 1.5)
    elseif mode == "log" then scroll = math.max(0, scroll + a)
    else page = page + a; refresh() end
    draw()
  elseif e == "key" and mode == "one" then
    if a == keys.left then turn(-TURN, 0); draw()
    elseif a == keys.right then turn(TURN, 0); draw()
    elseif a == keys.up then turn(0, -TILT); draw()
    elseif a == keys.down then turn(0, TILT); draw()
    elseif a == keys.equals or a == keys.numPadAdd then turn(0, 0, 1.5); draw()
    elseif a == keys.minus or a == keys.numPadSubtract then turn(0, 0, 1 / 1.5); draw()
    elseif a == keys.backspace then act("back"); draw()
    end
  end
end
]=] },
  { path = "hollow/apps/chat.lua", data = [[
-- HollowOS Chat: talk to other computers over rednet (any modem works).
local ui, theme = hollow.ui, hollow.theme
local PROTOCOL = "hollow_chat"
local me = hollow.config.user or ("#" .. os.getComputerID())

local log = {}
local buf = ""
local modemName

local function openModem()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" then
      if not rednet.isOpen(n) then rednet.open(n) end
      return n
    end
  end
end

local function add(who, text, col)
  log[#log + 1] = { who = who, text = text, col = col }
  if #log > 200 then table.remove(log, 1) end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Chat", modemName and ("via " .. modemName) or "no modem")
  -- wrap messages bottom-up into the space between header and input
  local lines = {}
  for _, m in ipairs(log) do
    local prefix = m.who and (m.who .. ": ") or ""
    local wrapped = ui.wrap(prefix .. m.text, w - 2)
    for i, l in ipairs(wrapped) do
      lines[#lines + 1] = { text = l, who = (i == 1) and m.who or nil, col = m.col }
    end
  end
  local area = h - 3
  local start = math.max(1, #lines - area + 1)
  for i = start, #lines do
    local y = 2 + (i - start) + 1
    local l = lines[i]
    if l.who then
      ui.text(2, y, l.who .. ":", l.col or theme.accent, theme.bg)
      ui.text(2 + #l.who + 1, y, l.text:sub(#l.who + 2), theme.text, theme.bg)
    else
      ui.text(2, y, l.text, l.col or theme.text, theme.bg)
    end
  end
  -- input line
  ui.fill(1, h, w, 1, theme.panel)
  local shown = buf
  if #shown > w - 4 then shown = shown:sub(#shown - (w - 5)) end
  ui.text(2, h, "\26 " .. shown, theme.text, theme.panel)
  term.setCursorPos(4 + #shown, h)
  term.setTextColor(theme.text)
  term.setCursorBlink(true)
end

modemName = openModem()
if modemName then
  add(nil, "Connected. Say hi! Everyone in range on '" .. PROTOCOL .. "' sees this.", theme.dim)
  rednet.broadcast({ type = "join", user = me }, PROTOCOL)
else
  add(nil, "No modem found. Attach a wireless or ender modem.", theme.warn)
end
draw()

while true do
  local e, a, b, c = os.pullEvent()
  if e == "char" or e == "paste" then
    buf = buf .. a; draw()
  elseif e == "key" then
    if a == keys.backspace then buf = buf:sub(1, -2); draw()
    elseif (a == keys.enter or a == keys.numPadEnter) and buf ~= "" then
      if modemName then
        rednet.broadcast({ type = "msg", user = me, text = buf }, PROTOCOL)
        add(me, buf, theme.moon)
      else
        add(nil, "Not sent: no modem.", theme.err)
      end
      buf = ""
      draw()
    end
  elseif e == "rednet_message" and c == PROTOCOL and type(b) == "table" then
    local who = tostring(b.user or ("#" .. a))
    if b.type == "join" then add(nil, who .. " joined", theme.dim)
    elseif b.type == "msg" and b.text then
      add(who, tostring(b.text), theme.accent)
      hollow.notify(who .. ": " .. tostring(b.text))
    end
    draw()
  elseif e == "peripheral" or e == "peripheral_detach" then
    local before = modemName
    modemName = openModem()
    if modemName ~= before then
      add(nil, modemName and ("Modem connected: " .. modemName) or "Modem disconnected.", theme.dim)
    end
    draw()
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/chests.lua", data = [[
-- HollowOS Chests: storage without Refined Storage. Every chest, barrel or other inventory on this
-- computer's wired network, searched together; pull items into one "output" chest.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
cfg.chests = cfg.chests or {}
local cc = cfg.chests

local items, invs = {}, {}     -- items: { name, label, count, where = { {inv, slot, count}, ... } }
local slotsUsed, slotsTotal = 0, 0
local search, scroll, sel = "", 0, nil
local rows, btns, searchBox = {}, {}, nil
local scanning = false

local SKIP = { rsBridge = true, rs_bridge = true, meBridge = true, me_bridge = true, colonyIntegrator = true }

local function pretty(id)
  local n = (id:match(":(.+)$") or id):gsub("_", " ")
  return (n:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end

local function short(name)
  return name:match(":(.+)$") or name
end

local function scan()
  scanning = true
  local byName = {}
  items, invs = {}, {}
  slotsUsed, slotsTotal = 0, 0
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.hasType(n, "inventory") and not SKIP[peripheral.getType(n)] then
      local okL, list = pcall(peripheral.call, n, "list")
      local okS, size = pcall(peripheral.call, n, "size")
      if okL and type(list) == "table" then
        invs[#invs + 1] = n
        if n ~= cc.output then
          slotsTotal = slotsTotal + (okS and size or 0)
          for slot, it in pairs(list) do
            slotsUsed = slotsUsed + 1
            local e = byName[it.name]
            if not e then
              e = { name = it.name, label = pretty(it.name), count = 0, where = {} }
              byName[it.name] = e
              items[#items + 1] = e
            end
            e.count = e.count + it.count
            e.where[#e.where + 1] = { inv = n, slot = slot, count = it.count }
          end
        end
      end
    end
  end
  table.sort(items, function(a, b) return a.count > b.count end)
  scanning = false
end

local function filtered()
  if search == "" then return items end
  local q, out = search:lower(), {}
  for _, it in ipairs(items) do
    if it.label:lower():find(q, 1, true) or it.name:find(q, 1, true) then out[#out + 1] = it end
  end
  return out
end

local function fmt(n)
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e4 then return string.format("%.1fk", n / 1e3) end
  return tostring(n)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local info = #invs .. " inventor" .. (#invs == 1 and "y" or "ies")
  if slotsTotal > 0 then info = info .. ", " .. math.floor(slotsUsed / slotsTotal * 100) .. "% full" end
  ui.header("Chests", info)
  -- search
  ui.fill(2, 3, w - 2, 1, theme.panel)
  ui.text(3, 3, search ~= "" and search or "Type to search...", search ~= "" and theme.text or theme.dim, theme.panel)
  searchBox = { x = 2, y = 3, w = w - 2, h = 1 }
  rows = {}
  local list = filtered()
  local top, bottom = 5, h - 1
  local per = bottom - top + 1
  scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
  if scanning then ui.text(3, top, "Scanning...", theme.dim, theme.bg)
  elseif #invs == 0 then
    for i, l in ipairs(ui.wrap("No chests found. Put a wired modem on each chest or barrel, cable them to this computer and right-click each modem so it turns red.", w - 3)) do
      ui.text(2, top + i - 1, l, theme.dim, theme.bg)
    end
  elseif #list == 0 then ui.text(3, top, search ~= "" and "Nothing matches." or "The chests are empty.", theme.dim, theme.bg) end
  for i = 1, per do
    local it = list[i + scroll]
    if not it or scanning then break end
    local y = top + i - 1
    local on = sel == it.name
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, w, 1, bg)
    local c = fmt(it.count)
    ui.text(2, y, ui.trunc(it.label, w - #c - 4), on and theme.onAccent or theme.text, bg)
    ui.text(w - #c, y, c, on and theme.onAccent or theme.moon, bg)
    rows[#rows + 1] = { name = it.name, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local bItems = { { id = "rescan", label = "Rescan" } }
  bItems[#bItems + 1] = { id = "output", label = "Output: " .. (cc.output and short(cc.output) or "set"), bg = theme.bar, fg = theme.text }
  if sel then bItems[#bItems + 1] = { id = "get", label = "Get", bg = theme.ok, fg = colors.black } end
  btns = ui.buttonRow(2, h, bItems, w)
end

local function getItem()
  local it
  for _, x in ipairs(items) do if x.name == sel then it = x end end
  if not it then return end
  if not cc.output or not peripheral.isPresent(cc.output) then
    ui.alert("Get", "Pick an output chest first (Output: set). That's where items you take go.")
    return
  end
  local want = tonumber(ui.prompt("Get " .. it.label, "How many? (you have " .. it.count .. ")", tostring(math.min(64, it.count))))
  if not want or want < 1 then return end
  local moved = 0
  for _, wh in ipairs(it.where) do
    if moved >= want then break end
    local ok, n = pcall(peripheral.call, wh.inv, "pushItems", cc.output, wh.slot, want - moved)
    if ok and n then moved = moved + n end
  end
  if moved == 0 then hollow.notify("Couldn't move any: is the output chest full, or on another network?", 5)
  else hollow.notify("Moved " .. moved .. " " .. it.label .. " to " .. short(cc.output)) end
  scan()
end

local function pickOutput()
  if #invs == 0 then return end
  local opts, vals = { "None" }, { false }
  for _, n in ipairs(invs) do opts[#opts + 1] = n; vals[#vals + 1] = n end
  local i = ui.choose("Output chest (items you take go here)", opts)
  if not i then return end
  cc.output = vals[i] or nil
  hollow.saveConfig()
  scan()
end

draw()
scan()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "char" then search = search .. a; scroll = 0; draw()
  elseif e == "key" then
    if a == keys.backspace then search = search:sub(1, -2); scroll = 0; draw()
    elseif a == keys.delete then search = ""; draw()
    elseif a == keys.enter and sel then getItem(); draw() end
  elseif e == "paste" then search = search .. a; draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "rescan" then scanning = true; draw(); scan()
    elseif id == "output" then pickOutput()
    elseif id == "get" then getItem()
    elseif ui.hit(searchBox, x, y) then search = ""
    else
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then sel = (sel == r.name) and nil or r.name end end
    end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif e == "peripheral" or e == "peripheral_detach" then scan(); draw()
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/colony.lua", data = [[
-- HollowOS Colony: your MineColonies colony at a glance.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local col = hollow.colony

local PAGES = {
  { id = "overview", label = "Status" },
  { id = "citizens", label = "Citizens" },
  { id = "buildings", label = "Huts" },
  { id = "requests", label = "Requests" },
  { id = "orders", label = "Work" },
}
local page = "overview"
local scroll, sel = 0, nil
local tabs, btns, rows = {}, {}, {}

local function cc() return cfg.colony end

-- "com.minecolonies.job.builder" -> "Builder"
local function jobName(c)
  if not c.work then return "unemployed" end
  local j = tostring(c.work.job or c.work.name or c.work.type or "?")
  j = j:match("([%w_]+)$") or j
  j = j:gsub("_", " ")
  return j:sub(1, 1):upper() .. j:sub(2)
end

local function bar(x, y, w, frac, colour)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, colour)
end

local function drawTabs(w)
  tabs = {}
  local total = 0
  for _, p in ipairs(PAGES) do total = total + #p.label + 3 end
  if col and #col.requests > 0 then total = total + #tostring(#col.requests) + 1 end
  local short = total > w
  local x = 1
  ui.fill(1, 2, w, 1, theme.bg)
  for _, p in ipairs(PAGES) do
    local label = short and p.label:sub(1, 3) or p.label
    if p.id == "requests" and col and #col.requests > 0 then label = label .. " " .. #col.requests end
    local on = p.id == page
    local t = " " .. label .. " "
    if x + #t - 1 > w then break end
    ui.text(x, 2, t, on and theme.onAccent or theme.text, on and theme.accent or theme.panel)
    tabs[p.id] = { x = x, y = 2, w = #t, h = 1 }
    x = x + #t + 1
  end
end

local function list(w, h, items, line)
  rows = {}
  local top = 3
  local n = h - top
  scroll = math.max(0, math.min(scroll, math.max(0, #items - n)))
  for i = 1, n do
    local idx = i + scroll
    local it = items[idx]
    if not it then break end
    local y = top + i - 1
    local isSel = sel == idx
    local bg = isSel and theme.accent or ((i % 2 == 0) and theme.bg or theme.panel)
    ui.fill(1, y, w, 1, bg)
    line(it, y, bg, isSel)
    rows[#rows + 1] = { x = 1, y = y, w = w, h = 1, idx = idx }
  end
  if #items == 0 then ui.text(2, top + 1, "Nothing here.", theme.dim, theme.bg) end
end

local function drawOverview(w, h)
  local y = 4
  if col.underRaid or col.underAttack then
    ui.fill(1, y, w, 3, theme.err)
    ui.center(y + 1, col.underRaid and "RAID IN PROGRESS" or "UNDER ATTACK", colors.white, theme.err)
    y = y + 4
  end
  local function stat(label, value, colour)
    if y > h - 1 then return end
    ui.text(2, y, label, theme.dim, theme.bg)
    ui.text(w - #tostring(value), y, tostring(value), colour or theme.text, theme.bg)
    y = y + 1
  end
  local hap = tonumber(col.happiness) or 0
  ui.text(2, y, "Happiness", theme.dim, theme.bg)
  local hv = string.format("%.1f / 10", hap)
  if w >= 34 then bar(14, y, w - 14 - #hv - 2, hap / 10, hap >= 7 and theme.ok or (hap >= 4 and colors.yellow or theme.err)) end
  ui.text(w - #hv, y, hv, theme.text, theme.bg)
  y = y + 1
  stat("Citizens", col.amount .. " / " .. col.max)
  stat("Building sites", col.sites)
  stat("Open requests", #col.requests, #col.requests > 0 and colors.yellow or theme.text)
  stat("Work orders", #col.workOrders)
  y = y + 1
  local function n(k, one, many) return k .. " " .. (k == 1 and one or many) end
  local warn = {}
  if col.idle > 0 then warn[#warn + 1] = { n(col.idle, "worker", "workers") .. " idle", colors.yellow } end
  if col.hungry > 0 then warn[#warn + 1] = { n(col.hungry, "citizen", "citizens") .. " hungry", colors.orange } end
  if col.hurt > 0 then warn[#warn + 1] = { n(col.hurt, "citizen", "citizens") .. " hurt", theme.err } end
  if col.graves > 0 then warn[#warn + 1] = { n(col.graves, "grave", "graves") .. " to collect", theme.err } end
  if not col.active then warn[#warn + 1] = { "Colony inactive (no one has visited lately)", theme.dim } end
  if #warn == 0 then warn[1] = { "All good.", theme.ok } end
  for _, wv in ipairs(warn) do
    if y > h then break end
    ui.text(2, y, "\7 " .. wv[1], wv[2], theme.bg)
    y = y + 1
  end
end

local function drawCitizens(w, h)
  list(w, h, col.citizens, function(c, y, bg, isSel)
    local fg = isSel and theme.onAccent or theme.text
    local state = tostring(c.state or "?")
    local stateCol = isSel and fg or (c.isIdle and colors.yellow or (c.isAsleep and theme.dim or theme.moon))
    ui.text(2, y, ui.trunc(c.name or "?", math.floor(w * 0.4)), fg, bg)
    ui.text(math.floor(w * 0.4) + 3, y, ui.trunc(jobName(c), math.floor(w * 0.3)), isSel and fg or theme.dim, bg)
    local right = ui.trunc(state, w - math.floor(w * 0.7) - 4)
    if c.health and c.maxHealth and c.health < c.maxHealth * 0.5 then right, stateCol = "hurt", theme.err end
    ui.text(w - #right, y, right, stateCol, bg)
  end)
end

local function drawBuildings(w, h)
  list(w, h, col.buildings, function(b, y, bg, isSel)
    local fg = isSel and theme.onAccent or (b.built and theme.text or theme.dim)
    local lvl = "lvl " .. tostring(b.level or 0) .. "/" .. tostring(b.maxLevel or "?")
    if b.isWorkingOn then lvl = "building \26 " .. lvl end
    ui.text(2, y, ui.trunc(b.name or b.type or "?", w - #lvl - 4), fg, bg)
    ui.text(w - #lvl, y, lvl, isSel and fg or (b.isWorkingOn and colors.yellow or theme.moon), bg)
  end)
end

local function drawRequests(w, h)
  list(w, h - 1, col.requests, function(r, y, bg, isSel)
    local fg = isSel and theme.onAccent or theme.text
    local count = tostring(r.count or 1) .. "x "
    local target = ui.trunc(tostring(r.target or ""), math.floor(w * 0.35))
    ui.text(2, y, count, isSel and fg or colors.yellow, bg)
    ui.text(2 + #count, y, ui.trunc(col.label(r), w - #count - #target - 5), fg, bg)
    ui.text(w - #target, y, target, isSel and fg or theme.dim, bg)
    if col.wasSent(r) then ui.text(1, y, "\26", theme.ok, bg) end
  end)
  ui.fill(1, h, w, 1, theme.panel)
  local items = {}
  local req = sel and col.requests[sel]
  if req and hollow.storage and not hollow.storage.err then
    local name = req.items and req.items[1] and req.items[1].name
    local have = name and hollow.storage.amount(name) or 0
    items[#items + 1] = { id = "send", label = "Send (" .. have .. ")", bg = have > 0 and theme.accent or theme.bar, fg = have > 0 and theme.onAccent or theme.dim }
  end
  local to = cc().sendTo and (cc().sendTo:match(":(.+)$") or cc().sendTo) or ("bridge " .. cc().sendSide)
  items[#items + 1] = { id = "side", label = "To: " .. to, bg = theme.bar, fg = theme.text }
  if #col.requests > 0 and hollow.storage and not hollow.storage.err then
    items[#items + 1] = { id = "sendall", label = "Send all", bg = theme.ok, fg = colors.black }
  end
  items[#items + 1] = { id = "auto", label = "Auto: " .. (cc().autoSend and "on" or "off"), bg = theme.bar, fg = cc().autoSend and theme.ok or theme.text }
  btns = ui.buttonRow(2, h, items, w)
end

local function drawOrders(w, h)
  list(w, h, col.workOrders, function(o, y, bg, isSel)
    local fg = isSel and theme.onAccent or theme.text
    local what = tostring(o.workOrderType or ""):lower()
    what = what == "build" and "build" or (what == "upgrade" and "upgrade" or (what == "repair" and "repair" or (what == "remove" and "remove" or what)))
    local right = (o.isClaimed and "claimed" or "waiting")
    ui.text(2, y, ui.trunc((o.buildingName or o.type or "?") .. " \26 lvl " .. tostring(o.targetLevel or "?"), w - #right - #what - 6), fg, bg)
    ui.text(w - #right - #what - 2, y, what, isSel and fg or theme.dim, bg)
    ui.text(w - #right, y, right, isSel and fg or (o.isClaimed and theme.ok or colors.yellow), bg)
  end)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, rows = {}, {}
  if not col then
    ui.header("Colony")
    ui.text(2, 3, "The colony service isn't running.", theme.err, theme.bg)
    return
  end
  if col.err then
    ui.header("Colony")
    ui.text(2, 3, col.err, theme.err, theme.bg)
    local help = ui.wrap("Place an Advanced Peripherals Colony Integrator inside your MineColonies colony and connect it to this computer: touching it, or through wired modems. You need to be an officer or owner of the colony.", w - 3)
    for i, l in ipairs(help) do ui.text(2, 4 + i, l, theme.dim, theme.bg) end
    return
  end
  local attack = col.underRaid or col.underAttack
  ui.header(col.name or "Colony", attack and "UNDER ATTACK" or (col.style or ""), attack and theme.err or nil)
  drawTabs(w)
  if page == "overview" then drawOverview(w, h)
  elseif page == "citizens" then drawCitizens(w, h)
  elseif page == "buildings" then drawBuildings(w, h)
  elseif page == "requests" then drawRequests(w, h)
  elseif page == "orders" then drawOrders(w, h) end
end

local function act(id)
  if id == "send" then
    local req = sel and col.requests[sel]
    if req then
      local n, err = col.send(req)
      hollow.notify(n and ("Sent " .. n .. " " .. col.label(req)) or ("Not sent: " .. tostring(err)), 4)
    end
  elseif id == "sendall" then
    local s, c = col.sendAll()
    hollow.notify("Sent " .. s .. " request" .. (s == 1 and "" or "s") .. (c > 0 and (", crafting " .. c .. " more") or ""), 5)
  elseif id == "auto" then
    if not cc().autoSend and not ui.confirm("Auto-send",
      "Send every request's items from Refined Storage to " .. col.target()
      .. " as soon as the colony asks?", "Turn on") then return end
    cc().autoSend = not cc().autoSend
    hollow.saveConfig()
  elseif id == "side" then
    -- inventories on the network first (best: a rack in the Warehouse), then the bridge's sides
    local opts, vals = {}, {}
    local invs = hollow.storage and hollow.storage.inventories and hollow.storage.inventories() or {}
    for _, n in ipairs(invs) do
      local t = tostring(peripheral.getType(n))
      local kind = (n:find("rack") or t:find("rack")) and "Warehouse rack " or ((n:find("stash") or t:find("stash")) and "Stash " or "")
      opts[#opts + 1] = kind .. n; vals[#vals + 1] = { to = n }
    end
    for _, sd in ipairs({ "up", "down", "north", "south", "east", "west" }) do
      opts[#opts + 1] = "RS Bridge side: " .. sd; vals[#vals + 1] = { side = sd }
    end
    local i = ui.choose("Send requested items to", opts)
    if i then
      cc().sendTo = vals[i].to
      cc().picked = true
      if vals[i].side then cc().sendSide = vals[i].side end
      hollow.saveConfig()
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_colony" or e == "hollow_storage" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local tab = ui.hitAny(tabs, x, y)
    if tab then page, scroll, sel = tab, 0, nil
    else
      local id = ui.hitAny(btns, x, y)
      if id then act(id)
      else
        sel = nil
        for _, r in ipairs(rows) do if ui.hit(r, x, y) then sel = r.idx end end
      end
    end
    draw()
  elseif e == "mouse_scroll" then
    scroll = math.max(0, scroll + a)
    draw()
  end
end
]] },
  { path = "hollow/apps/devices.lua", data = [[
-- HollowOS Devices: browse attached peripherals and their methods.
local ui, theme = hollow.ui, hollow.theme

local names, sel, scroll, methods = {}, nil, 0, {}
local back

local function refresh()
  names = peripheral.getNames()
  table.sort(names)
  if sel and not peripheral.isPresent(sel) then sel = nil end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  back = nil
  if not sel then
    ui.header("Devices", #names .. " attached")
    if #names == 0 then
      ui.text(2, 3, "No peripherals attached.", theme.dim, theme.bg)
      ui.text(2, 4, "Place a modem, monitor, drive...", theme.dim, theme.bg)
      return
    end
    for i = 1, h - 2 do
      local n = names[i + scroll]
      if not n then break end
      local y = i + 2
      local ty = peripheral.getType(n) or "?"
      ui.fill(1, y, w, 1, (i % 2 == 0) and theme.bg or theme.panel)
      local bg = (i % 2 == 0) and theme.bg or theme.panel
      ui.text(2, y, "\16", theme.accent, bg)
      ui.text(4, y, ui.trunc(n, math.floor(w / 2) - 4), theme.text, bg)
      ui.text(math.floor(w / 2) + 1, y, ui.trunc(ty, math.floor(w / 2) - 1), theme.moon, bg)
    end
  else
    ui.header(sel, peripheral.getType(sel))
    back = ui.button(2, 2, "\27 Back", theme.panel, theme.text)
    local info = #methods .. " methods"
    ui.text(w - #info, 2, info, theme.dim, theme.bg)
    for i = 1, h - 3 do
      local m = methods[i + scroll]
      if not m then break end
      ui.text(2, i + 3, ui.trunc(m .. "()", w - 2), (i % 2 == 0) and theme.text or theme.moon, theme.bg)
    end
  end
end

refresh()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  local w, h = term.getSize()
  if e == "mouse_click" then
    if sel and ui.hit(back, x, y) then sel, scroll = nil, 0
    elseif not sel and y >= 3 then
      local n = names[y - 2 + scroll]
      if n then
        sel, scroll = n, 0
        methods = peripheral.getMethods(n) or {}
        table.sort(methods)
      end
    end
    draw()
  elseif e == "mouse_scroll" then
    local count = sel and #methods or #names
    local rows = sel and (h - 3) or (h - 2)
    scroll = math.max(0, math.min(math.max(0, count - rows), scroll + a))
    draw()
  elseif e == "key" and a == keys.backspace and sel then
    sel, scroll = nil, 0; draw()
  elseif e == "peripheral" or e == "peripheral_detach" then
    refresh(); draw()
  end
end
]] },
  { path = "hollow/apps/dhd.lua", data = [[
-- HollowOS DHD: dial the Stargate glyph by glyph, like a Dial Home Device. Press 6, 7 or 8
-- glyphs (the point of origin is added for you), then DIAL. Save puts the address in the gate's
-- address book; Book fills in an address from it. Needs the SGC dialing computer.
local ui, theme = hollow.ui, hollow.theme
local sgc = hollow.sgc
local GLYPHS = sgc and sgc.GLYPHS or {}
local addr = {}
local btns, keys_ = {}, {}

local function used(g) for _, x in ipairs(addr) do if x == g then return true end end end

-- the book entry with this address, if there is one
local function bookName()
  for _, e in ipairs((sgc and sgc.book) or {}) do
    if type(e.symbols) == "table" and #e.symbols == #addr then
      local same = true
      for i = 1, #addr do if tostring(e.symbols[i]):lower() ~= addr[i]:lower() then same = false end end
      if same then return e.name end
    end
  end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, keys_ = {}, {}
  local s = sgc and sgc.state
  local sub
  if s and s.dialing then sub = "dialing " .. s.dialing .. " " .. (s.locked or 0) .. "/" .. (s.total or "?")
  elseif s and s.open then sub = "wormhole open"
  elseif s and s.incoming then sub = "INCOMING" end
  ui.header("DHD", sub, s and s.incoming and theme.err or nil)
  if not sgc or not sgc.state then
    ui.text(2, 3, "Not connected to the gate.", theme.err, theme.bg)
    for i, l in ipairs(ui.wrap("Link the Stargate app to your SGC dialing computer first (its remote code).", w - 3)) do ui.text(2, 4 + i, l, theme.dim, theme.bg) end
    return
  end
  if not sgc.canBook() then
    for i, l in ipairs(ui.wrap("The DHD needs the SGC dialing computer. A Dial Server can only dial addresses by name: use the Stargate app.", w - 3)) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    return
  end

  -- the address so far: a box for each chevron
  local boxW = math.max(3, math.floor((w - 1) / 8))
  for i = 1, 8 do
    local x = 1 + (i - 1) * boxW
    local g = addr[i]
    local bg = g and theme.accent or theme.panel
    ui.fill(x + 1, 2, boxW - 1, 1, bg)
    ui.text(x + 1, 2, g and ui.trunc(g, boxW - 1) or ui.trunc(tostring(i), boxW - 1), g and theme.onAccent or theme.dim, bg)
  end
  local name = #addr >= 6 and bookName()
  ui.text(2, 3, ui.trunc(#addr == 0 and "Press the glyphs of an address" or (name and ("= " .. name) or (#addr .. " glyphs" .. (#addr < 6 and " (6 to 8)" or ""))), w - 2), name and theme.ok or theme.dim, theme.bg)

  -- the glyphs, in columns
  local top, bottom = 5, h - 2
  local rows = bottom - top + 1
  local cols = math.max(1, math.ceil(#GLYPHS / rows))
  local cw = math.floor((w - 1) / cols)
  local per = math.ceil(#GLYPHS / cols)
  for i, g in ipairs(GLYPHS) do
    local c, r = math.floor((i - 1) / per), (i - 1) % per
    local x, y = 2 + c * cw, top + r
    local taken = used(g)
    local label = ui.trunc(g, cw - 1)
    ui.text(x, y, label, taken and theme.dim or theme.text, taken and theme.bg or theme.panel)
    if not taken then keys_[#keys_ + 1] = { x1 = x, x2 = x + #label - 1, y = y, g = g } end
  end

  ui.fill(1, h, w, 1, theme.panel)
  local busy = s.dialing or s.open or s.incoming
  local items = {
    { id = "dial", label = "DIAL", bg = (#addr >= 6 and not busy) and theme.err or theme.bg, fg = (#addr >= 6 and not busy) and colors.white or theme.dim },
    { id = "back", label = "\27", bg = theme.bg, fg = theme.text },
    { id = "clear", label = "Clear", bg = theme.bg, fg = theme.text },
    { id = "save", label = "Save", bg = theme.bg, fg = #addr >= 6 and theme.text or theme.dim },
    { id = "book", label = "Book", bg = theme.bg, fg = theme.text },
  }
  if busy then items[#items + 1] = { id = "close", label = s.dialing and "Stop" or "Close", bg = theme.bg, fg = theme.text } end
  btns = ui.buttonRow(2, h, items, w)
end

local function act(id)
  local s = sgc and sgc.state
  if id == "back" then table.remove(addr)
  elseif id == "clear" then addr = {}
  elseif id == "dial" then
    if #addr < 6 then hollow.notify("An address needs 6 to 8 glyphs", 3); return end
    if s and (s.dialing or s.open or s.incoming) then hollow.notify("The gate is busy", 3); return end
    if hollow.security and hollow.security.locked then hollow.notify("Can't dial in a lockdown", 3); return end
    local copy = {}
    for i, g in ipairs(addr) do copy[i] = g end
    sgc.dialSymbols(copy, bookName() or "DHD")
    hollow.notify("Dialing " .. (bookName() or table.concat(copy, " ")), 3)
  elseif id == "close" then sgc.send(s and s.dialing and "abort" or "close")
  elseif id == "save" then
    if #addr < 6 then return end
    local n = ui.prompt("Save address", "A name for it in the gate's address book:", "")
    if n and n ~= "" then
      local copy = {}
      for i, g in ipairs(addr) do copy[i] = g end
      sgc.addAddress(n, copy)
    end
  elseif id == "book" then
    local list = sgc.book or {}
    if #list == 0 then sgc.fetchBook(); hollow.notify("Getting the address book...", 3); return end
    local opts = {}
    for i, e in ipairs(list) do opts[i] = e.name end
    local i = ui.choose("Fill in", opts)
    if i and type(list[i].symbols) == "table" then
      addr = {}
      for k, g in ipairs(list[i].symbols) do addr[k] = tostring(g) end
    end
  end
end

if sgc and sgc.canBook() and not sgc.book then sgc.fetchBook() end
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_sgc" or e == "hollow_sgc_book" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      for _, k in ipairs(keys_) do
        if y == k.y and x >= k.x1 and x <= k.x2 then
          if #addr < 8 then addr[#addr + 1] = k.g else hollow.notify("8 glyphs at most", 2) end
          break
        end
      end
    end
    draw()
  elseif e == "key" then
    if a == keys.backspace then table.remove(addr); draw()
    elseif a == keys.enter then act("dial"); draw() end
  end
end
]] },
  { path = "hollow/apps/editor.lua", data = [[
-- HollowOS Editor: pick a file, then edit it with the built-in editor.
local ui, theme = hollow.ui, hollow.theme
local target = ...

if not target then
  ui.clear(theme.bg)
  ui.header("Editor")
  ui.text(2, 3, "Ctrl opens the editor menu (Save / Exit).", theme.dim, theme.bg)
  target = ui.prompt("Open file", "Path to a new or existing file:", "/")
end
if not target or target == "" or target == "/" then return end
if fs.isDir(target) then ui.alert("That's a folder", "Pick a file instead."); return end

hollow.setTitle(fs.getName(target))
shell.run("/rom/programs/edit.lua", target)
]] },
  { path = "hollow/apps/files.lua", data = [[
-- HollowOS Files
local ui, theme = hollow.ui, hollow.theme
local startDir = ...

local dir = (startDir and fs.isDir(startDir)) and fs.combine(startDir, "") or ""
local entries, sel, scroll = {}, nil, 0
local topBtns, botBtns = {}, {}
local listY

local function path(name) return fs.combine(dir, name) end

local function refresh()
  local names = fs.list(dir)
  local dirs, files = {}, {}
  for _, n in ipairs(names) do
    if fs.isDir(path(n)) then dirs[#dirs + 1] = n else files[#files + 1] = n end
  end
  table.sort(dirs); table.sort(files)
  entries = {}
  for _, n in ipairs(dirs) do entries[#entries + 1] = { name = n, dir = true } end
  for _, n in ipairs(files) do entries[#entries + 1] = { name = n, size = fs.getSize(path(n)) } end
  sel, scroll = nil, 0
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Files", "/" .. dir)
  topBtns = ui.buttonRow(2, 2, {
    { id = "up", label = "\24 Up", bg = theme.bar, fg = theme.text },
    { id = "newfile", label = "+ File", bg = theme.bar, fg = theme.text },
    { id = "newdir", label = "+ Folder", bg = theme.bar, fg = theme.text },
    { id = "home", label = "/", bg = theme.bar, fg = theme.text },
  }, w - 1)
  listY = 4
  local rows = h - listY
  for i = 1, rows - 1 do
    local idx = i + scroll
    local en = entries[idx]
    local y = listY + i - 1
    if en then
      local isSel = (idx == sel)
      local bg = isSel and theme.accent or theme.bg
      local fg = isSel and theme.onAccent or theme.text
      ui.fill(1, y, w, 1, bg)
      local full = path(en.name)
      local icon, iconCol
      if en.dir then icon, iconCol = "\16", isSel and fg or theme.moon
      elseif en.name:match("%.lua$") then icon, iconCol = "\7", isSel and fg or colors.lime
      else icon, iconCol = "\7", isSel and fg or theme.dim end
      ui.text(2, y, icon, iconCol, bg)
      local nameFg = fg
      if not isSel and fs.isReadOnly(full) then nameFg = theme.dim end
      local sizeTxt = en.dir and "" or ui.formatBytes(en.size)
      ui.text(4, y, ui.trunc(en.name, w - 6 - #sizeTxt), nameFg, bg)
      ui.text(w - #sizeTxt, y, sizeTxt, isSel and fg or theme.dim, bg)
    end
  end
  if #entries == 0 then ui.text(4, listY, "(empty folder)", theme.dim, theme.bg) end

  -- bottom action bar
  ui.fill(1, h, w, 1, theme.panel)
  local en = sel and entries[sel]
  if en then
    local ro = fs.isReadOnly(path(en.name))
    local items = {}
    if en.dir then items[#items + 1] = { id = "open", label = "Open" }
    else
      items[#items + 1] = { id = "edit", label = ro and "View" or "Edit" }
      items[#items + 1] = { id = "run", label = "Run", bg = theme.bg, fg = colors.lime }
    end
    if not ro then
      items[#items + 1] = { id = "rename", label = "Rename", bg = theme.bg, fg = theme.text }
      items[#items + 1] = { id = "delete", label = "Delete", bg = theme.bg, fg = theme.err }
    end
    botBtns = ui.buttonRow(2, h, items, w)
  else
    botBtns = {}
    local free = ui.formatBytes(fs.getFreeSpace("/" .. dir)) .. " free"
    ui.text(2, h, #entries .. " items", theme.dim, theme.panel)
    ui.text(w - #free, h, free, theme.dim, theme.panel)
  end
end

local function editFile(full)
  hollow.launch(fs.getName(full), function()
    shell.run("/rom/programs/edit.lua", "/" .. full)
  end)
end

local function runFile(full)
  hollow.launch(fs.getName(full), function()
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.white)
    term.clear()
    term.setCursorPos(1, 1)
    shell.run("/" .. full)
    term.setTextColor(theme.dim)
    print()
    write("Finished. Press any key to close.")
    os.pullEvent("key")
  end)
end

local function validName(n) return n and n ~= "" and not n:find("[/\\:%*%?\"<>|]") end

local function act(id)
  local en = sel and entries[sel]
  if id == "up" then
    if dir ~= "" then dir = fs.getDir(dir); refresh() end
  elseif id == "home" then dir = ""; refresh()
  elseif id == "newfile" or id == "newdir" then
    if fs.isReadOnly("/" .. dir) then ui.alert("Read only", "You can't create files here."); return end
    local name = ui.prompt(id == "newfile" and "New file" or "New folder", "Name:")
    if validName(name) then
      local full = path(name)
      if fs.exists(full) then ui.alert("Already exists", name .. " already exists.")
      elseif id == "newdir" then fs.makeDir(full)
      else
        local f = fs.open(full, "w"); f.close()
        refresh(); draw()
        editFile(full)
      end
      refresh()
    end
  elseif not en then return
  elseif id == "open" then dir = path(en.name); refresh()
  elseif id == "edit" then editFile(path(en.name))
  elseif id == "run" then runFile(path(en.name))
  elseif id == "rename" then
    local name = ui.prompt("Rename", "New name for " .. en.name .. ":", en.name)
    if validName(name) and name ~= en.name then
      if fs.exists(path(name)) then ui.alert("Already exists", name .. " already exists.")
      else fs.move(path(en.name), path(name)); refresh() end
    end
  elseif id == "delete" then
    local what = en.dir and "folder and everything in it" or "file"
    if ui.confirm("Delete", "Move " .. en.name .. " to the Recycle Bin? (This " .. what .. " can be put back from there.)", "Delete", true) then
      local ok, err = dofile("/hollow/lib/trash.lua").put(path(en.name))
      if not ok then ui.alert("Delete", err) end
      refresh()
      if ok then hollow.notify("Moved " .. en.name .. " to the Recycle Bin") end
    end
  end
end

refresh()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  local w, h = term.getSize()
  if e == "mouse_click" then
    local id = ui.hitAny(topBtns, x, y) or ui.hitAny(botBtns, x, y)
    if id then act(id)
    elseif y >= listY and y < h then
      local idx = y - listY + 1 + scroll
      if entries[idx] then
        if sel == idx then act(entries[idx].dir and "open" or "edit")
        else sel = idx end
      else sel = nil end
    end
    draw()
  elseif e == "mouse_scroll" then
    local maxScroll = math.max(0, #entries - (h - listY - 1))
    scroll = math.max(0, math.min(maxScroll, scroll + a))
    draw()
  elseif e == "key" then
    if a == keys.down then sel = math.min(#entries, (sel or 0) + 1)
    elseif a == keys.up then sel = math.max(1, (sel or 2) - 1)
    elseif a == keys.enter and sel then act(entries[sel].dir and "open" or "edit")
    elseif a == keys.backspace then act("up")
    elseif a == keys.delete and sel then act("delete") end
    if sel then
      local rows = h - listY - 1
      if sel <= scroll then scroll = sel - 1 elseif sel > scroll + rows then scroll = sel - rows end
    end
    draw()
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/fission.lua", data = [[
-- HollowOS Fission: watch and run a Mekanism Fission Reactor, with safety rules that SCRAM it
-- before it can melt down.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local fi = hollow.fission
local btns = {}
local flash = false

local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end
local function num(n)
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fk", n / 1e3) end
  if n >= 10 then return tostring(math.floor(n + 0.5)) end
  return string.format("%.1f", n)
end

local function bar(x, y, w, frac, col, mark)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, col)
  if mark then
    local mx = x + math.floor(w * mark + 0.5) - 1
    if mx >= x and mx < x + w then ui.text(mx, y, "|", colors.white, mx < x + math.floor(w * frac + 0.5) and col or theme.panel) end
  end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns = {}
  if not fi then ui.header("Fission"); ui.text(2, 3, "The fission service isn't running.", theme.err, theme.bg); return end
  ui.header("Fission", fi.name or "")
  if fi.level == "lost" then
    ui.fill(1, 2, w, 3, theme.err)
    ui.center(3, "REACTOR LOST", colors.white, theme.err)
    local lines = ui.wrap("The reactor stopped answering while it was melting down. Stay clear: a meltdown leaves radiation. Rebuild it, and HollowOS will pick it up again.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 5 + i, l, theme.dim, theme.bg) end
    return
  end
  if fi.err then
    ui.text(2, 3, fi.err, theme.err, theme.bg)
    local lines = ui.wrap("Put a Fission Reactor Logic Adapter in the reactor's wall and connect it to this computer: touching it, or through wired modems (right-click each modem so it turns red).", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 4 + i, l, theme.dim, theme.bg) end
    return
  end

  -- status
  local status, fg, bg
  if fi.level == "danger" then
    status = "MELTDOWN IMMINENT"
    fg, bg = flash and theme.err or colors.white, flash and colors.white or theme.err
  elseif fi.active then status, fg, bg = "ACTIVE", colors.black, colors.lime
  elseif fi.scrammed and fi.lastScram then status, fg, bg = "SCRAMMED", colors.white, colors.orange
  else status, fg, bg = "OFF", theme.text, theme.panel end
  if fi.forceDisabled then status = status .. ": DISABLED" end
  ui.fill(1, 2, w, 1, bg)
  ui.text(2, 2, status, fg, bg)
  local right = fi.active and (num(fi.actualBurn) .. " mB/t") or ""
  if #right > 0 and #status + #right + 4 <= w then ui.text(w - #right, 2, right, fg, bg) end
  local y = 3
  -- what's wrong
  if fi.reasons[1] then
    ui.text(2, y, ui.trunc(fi.reasons[1], w - 2), fi.level == "danger" and theme.err or colors.orange, theme.bg)
    y = y + 1
  elseif fi.scrammed and fi.lastScram then
    ui.text(2, y, ui.trunc("SCRAM " .. fi.lastScram.time .. ": " .. fi.lastScram.why, w - 2), colors.orange, theme.bg)
    y = y + 1
  end
  y = y + 1

  local labelW, valueW = 12, 9
  local function row(label, value, frac, col, mark)
    if y > h - 3 then return end
    ui.text(2, y, label, theme.dim, theme.bg)
    local bw = w - labelW - valueW - 3
    if frac and bw >= 4 then bar(labelW + 2, y, bw, frac, col, mark) end
    ui.text(w - #value, y, value, theme.text, theme.bg)
    y = y + 1
  end
  -- temperature on a scale to 1,500 K: the mark is where damage starts (1,200 K)
  local tcol = fi.temp >= 1150 and theme.err or (fi.temp >= cfg.fission.maxTemp - 100 and colors.orange or theme.ok)
  row("Temperature", math.floor(fi.temp) .. " K", fi.temp / 1500, tcol, 1200 / 1500)
  if math.abs(fi.rise) >= 1 and y <= h - 3 then
    ui.text(labelW + 2, y, string.format("%s%d K/s", fi.rise > 0 and "+" or "", math.floor(fi.rise + 0.5)), fi.rise > 0 and colors.orange or theme.dim, theme.bg)
    y = y + 1
  end
  row("Damage", string.format("%.1f%%", fi.damage), fi.damage / 100, fi.damage > 0 and theme.err or theme.ok)
  row("Coolant", pct(fi.coolant), fi.coolant, fi.coolant < 0.25 and theme.err or colors.cyan)
  row("Heated", pct(fi.heated), fi.heated, fi.heated > 0.85 and colors.orange or colors.lightGray)
  row("Fuel", pct(fi.fuel), fi.fuel, colors.lime)
  row("Waste", pct(fi.waste), fi.waste, fi.waste > 0.8 and colors.orange or colors.brown)

  -- burn rate
  ui.fill(1, h - 1, w, 1, theme.panel)
  ui.text(2, h - 1, "Burn", theme.dim, theme.panel)
  local x = 8
  btns.minus = ui.button(x, h - 1, "-", theme.bg, theme.text); btns.minus.id = "minus"
  local b = string.format("%5s", num(fi.burn))
  ui.text(x + 4, h - 1, b, theme.text, theme.panel)
  btns.plus = ui.button(x + 4 + #b + 1, h - 1, "+", theme.bg, theme.text); btns.plus.id = "plus"
  local maxT = "mB/t, max " .. num(fi.maxBurn)
  if x + 9 + #b + #maxT <= w then ui.text(x + 9 + #b, h - 1, maxT, theme.dim, theme.panel) end

  ui.fill(1, h, w, 1, theme.panel)
  local fc = cfg.fission
  local items = {}
  if fi.active or fi.level == "danger" then
    items[#items + 1] = { id = "scram", label = fi.level == "danger" and "SCRAM NOW" or "SCRAM", bg = theme.err, fg = colors.white }
  else
    items[#items + 1] = { id = "start", label = "Start", bg = theme.ok, fg = colors.black }
  end
  items[#items + 1] = { id = "set", label = "Set rate", bg = theme.bg, fg = theme.text }
  items[#items + 1] = { id = "safety", label = "Safety: " .. (fc.autoScram and "auto-SCRAM" or "OFF"),
    bg = theme.bg, fg = fc.autoScram and theme.ok or theme.err }
  local r = ui.buttonRow(2, h, items, w)
  for k, v in pairs(r) do btns[k] = v end
end

local function safetyMenu()
  local fc = cfg.fission
  while true do
    local i = ui.choose("Fission safety", {
      "Auto-SCRAM: " .. (fc.autoScram and "on" or "OFF"),
      "SCRAM at " .. fc.maxTemp .. " K",
      "SCRAM below " .. fc.minCoolant .. "% coolant",
      "SCRAM above " .. fc.maxHeated .. "% heated coolant",
      "SCRAM above " .. fc.maxWaste .. "% waste",
      "SCRAM on any damage: " .. (fc.scramOnDamage and "on" or "off"),
      "Lock the base down when a meltdown is imminent: " .. (fc.lockdown and "on" or "off"),
    })
    if not i then return end
    if i == 1 then
      if fc.autoScram then
        if ui.confirm("Turn off auto-SCRAM?", "Nothing will stop the reactor if it overheats. Above 1,200 K it takes damage, and at 100% it melts down.", "Turn off", true) then fc.autoScram = false end
      else fc.autoScram = true end
    elseif i == 2 then
      local c = ui.choose("SCRAM at", { "800 K", "900 K", "1000 K (default)", "1100 K" })
      if c then fc.maxTemp = ({ 800, 900, 1000, 1100 })[c] end
    elseif i == 3 then
      local c = ui.choose("SCRAM below", { "5% coolant", "10% (default)", "25%", "50%" })
      if c then fc.minCoolant = ({ 5, 10, 25, 50 })[c] end
    elseif i == 4 then
      local c = ui.choose("SCRAM above", { "80% heated coolant", "90%", "95% (default)", "99%" })
      if c then fc.maxHeated = ({ 80, 90, 95, 99 })[c] end
    elseif i == 5 then
      local c = ui.choose("SCRAM above", { "50% waste", "75%", "90% (default)", "99%" })
      if c then fc.maxWaste = ({ 50, 75, 90, 99 })[c] end
    elseif i == 6 then fc.scramOnDamage = not fc.scramOnDamage
    elseif i == 7 then fc.lockdown = not fc.lockdown end
    hollow.saveConfig()
  end
end

local function act(id)
  if id == "minus" then fi.setBurn(fi.burn - (fi.burn > 10 and 5 or 1))
  elseif id == "plus" then fi.setBurn(fi.burn + (fi.burn >= 10 and 5 or 1))
  elseif id == "set" then
    local v = tonumber(ui.prompt("Burn rate", "mB of fuel a tick, 0 to " .. num(fi.maxBurn) .. ". More burns more fuel and makes more heat: you need enough coolant for it.", tostring(fi.burn)) or "")
    if v then
      local ok, err = fi.setBurn(v)
      if not ok then ui.alert("Burn rate", err or "Couldn't set it.") end
    end
  elseif id == "scram" then
    -- no question in an emergency
    if fi.level == "danger" or ui.confirm("SCRAM", "Shut the reactor down?", "SCRAM", true) then
      fi.scram("manual, by " .. (cfg.user or "user"))
    end
  elseif id == "start" then
    if fi.damage > 0 and not ui.confirm("Start a damaged reactor?", string.format("It's %.1f%% damaged. Let it cool and heal first.", fi.damage), "Start anyway", true) then return end
    local ok, err = fi.activate()
    if not ok then ui.alert("Couldn't start it", err or "") end
  elseif id == "safety" then safetyMenu()
  end
end

draw()
local timer = os.startTimer(0.5)
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_fission" or e == "term_resize" then draw()
  elseif e == "timer" and a == timer then
    flash = not flash
    if fi and fi.level == "danger" then draw() end
    timer = os.startTimer(0.5)
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id); draw() end
  end
end
]] },
  { path = "hollow/apps/fusion.lua", data = [[
-- HollowOS Fusion: watch and run a Mekanism Fusion Reactor.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local fr = hollow.fusion
local btns = {}

local function kelvin(k)
  if not k then return "?" end
  if k >= 1e9 then return string.format("%.2f GK", k / 1e9) end
  if k >= 1e6 then return string.format("%.1f MK", k / 1e6) end
  if k >= 1e3 then return string.format("%.1f kK", k / 1e3) end
  return string.format("%d K", math.floor(k))
end

local function short(n)
  if not n then return "?" end
  if n >= 1e9 then return string.format("%.2fG", n / 1e9) end
  if n >= 1e6 then return string.format("%.2fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fk", n / 1e3) end
  return tostring(math.floor(n))
end

local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end

local function bar(x, y, w, frac, col)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, col)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Fusion", fr and fr.name or "")
  btns = {}
  if not fr then ui.text(2, 3, "The fusion service isn't running.", theme.err, theme.bg); return end
  if fr.err then
    ui.text(2, 3, fr.err, theme.err, theme.bg)
    local lines = ui.wrap("Put a Fusion Reactor Logic Adapter in the reactor's wall and connect it to this computer: touching it, or through wired modems (right-click each modem so it turns red).", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 4 + i, l, theme.dim, theme.bg) end
    return
  end

  local caseFrac = (fr.maxCase and fr.maxCase > 0) and fr.case / fr.maxCase or 0
  local status, fg, bg = "COLD", theme.text, theme.panel
  if fr.ignited and fr.scrammed then status, fg, bg = "SCRAM: dying down", colors.white, theme.err
  elseif fr.ignited and caseFrac >= 0.75 then status, fg, bg = "IGNITED: OVERHEATING", colors.white, theme.err
  elseif fr.ignited then status, fg, bg = "IGNITED", colors.black, colors.lightBlue
  elseif fr.scrammed then status, fg, bg = "SCRAMMED", colors.white, theme.err end
  ui.fill(1, 2, w, 1, bg)
  ui.text(2, 2, status, fg, bg)
  local out = short(fr.production) .. " FE/t"
  ui.text(w - #out, 2, out, fg, bg)

  local y = 4
  local labelW = 10
  local valueW = 9
  local function row(label, value, frac, col)
    if y > h - 2 then return end
    ui.text(2, y, label, theme.dim, theme.bg)
    local bw = w - labelW - valueW - 3
    if frac and bw >= 4 then bar(labelW + 2, y, bw, frac, col) end
    ui.text(w - #value, y, value, theme.text, theme.bg)
    y = y + 1
  end
  row("Plasma", kelvin(fr.plasma), fr.maxPlasma and fr.plasma / fr.maxPlasma, theme.accent)
  row("Casing", kelvin(fr.case), caseFrac, caseFrac >= 0.75 and theme.err or (caseFrac >= 0.5 and colors.orange or theme.ok))
  if not fr.ignited and fr.ignitionTemp then
    if y <= h - 2 then ui.text(2, y, "Ignites at " .. kelvin(fr.ignitionTemp) .. (fr.hohlraum and "  (hohlraum in)" or "  (no hohlraum)"), theme.dim, theme.bg); y = y + 1 end
  end
  y = y + 1
  row("Deuterium", pct(fr.deuterium), fr.deuterium, colors.red)
  row("Tritium", pct(fr.tritium), fr.tritium, colors.lime)
  row("D-T fuel", pct(fr.fuel), fr.fuel, colors.magenta)
  if fr.cooled then
    row("Water", pct(fr.water), fr.water, colors.cyan)
    row("Steam", pct(fr.steam), fr.steam, colors.lightGray)
  else
    if y <= h - 2 then ui.text(2, y, "Air cooled (no water)", theme.dim, theme.bg); y = y + 1 end
  end

  -- injection controls
  ui.fill(1, h - 1, w, 1, theme.panel)
  ui.text(2, h - 1, "Injection", theme.dim, theme.panel)
  local inj = tostring(fr.injection)
  local x = 13
  btns.minus = ui.button(x, h - 1, "-", theme.bg, theme.text); btns.minus.id = "minus"
  ui.text(x + 4, h - 1, string.format("%3s", inj), theme.text, theme.panel)
  btns.plus = ui.button(x + 8, h - 1, "+", theme.bg, theme.text); btns.plus.id = "plus"
  if w >= 40 then ui.text(x + 12, h - 1, "min " .. fr.minInjection .. ", max 98", theme.dim, theme.panel) end

  ui.fill(1, h, w, 1, theme.panel)
  local r = ui.buttonRow(2, h, {
    { id = "scram", label = "SCRAM", bg = theme.err, fg = colors.white },
    { id = "set", label = "Set rate", bg = theme.bg, fg = theme.text },
    { id = "safety", label = "Safety: " .. (cfg.fusion.autoScram and ("auto at " .. cfg.fusion.scramAt .. "%") or "OFF"),
      bg = theme.bg, fg = cfg.fusion.autoScram and theme.ok or theme.err },
  }, w)
  for k, v in pairs(r) do btns[k] = v end
end

local function act(id)
  if id == "minus" then fr.setInjection(fr.injection - 2)
  elseif id == "plus" then fr.setInjection(fr.injection + 2)
  elseif id == "set" then
    local v = tonumber(ui.prompt("Injection rate", "Even number, 0 to 98. Higher burns more fuel for more power and heat.", tostring(fr.injection)) or "")
    if v then
      local ok, err = fr.setInjection(v)
      if not ok then ui.alert("Injection rate", err or "Couldn't set it.") end
    end
  elseif id == "scram" then
    if ui.confirm("SCRAM", "Cut fuel injection to 0? The reaction will die down.", "SCRAM", true) then fr.scram("manual, by " .. (cfg.user or "user")) end
  elseif id == "safety" then
    local i = ui.choose("Auto-SCRAM", { "Off", "At 75% of max casing temp", "At 90% (default)", "At 95%" })
    if i then
      cfg.fusion.autoScram = i > 1
      cfg.fusion.scramAt = ({ cfg.fusion.scramAt, 75, 90, 95 })[i]
      hollow.saveConfig()
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_fusion" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id); draw() end
  end
end
]] },
  { path = "hollow/apps/gatebook.lua", data = [[
-- HollowOS Gate Book: every Stargate address, with its glyphs, world and place. Your gate's own
-- address book, plus the ones your other bases share (HollowOS computers with the same network
-- code). Tap one to dial it, see its glyphs, star it, or copy another base's address into yours.
local ui, theme = hollow.ui, hollow.theme
local sgc = hollow.sgc
local net = hollow.net
local rows, btns = {}, {}
local scroll, filter = 0, "all"

local function shortDim(d)
  if not d then return nil end
  return (tostring(d):gsub("^.*:", ""):gsub("_", " "))
end
local function key(symbols)
  if type(symbols) ~= "table" then return "" end
  local t = {}
  for i = 1, math.min(6, #symbols) do t[i] = tostring(symbols[i]):lower() end
  return table.concat(t, ",")
end

-- { name, symbols, dim, x, z, mine = true | from = "Base label" }
local function collect()
  local out, have = {}, {}
  for _, e in ipairs((sgc and sgc.book) or {}) do
    out[#out + 1] = { name = e.name, symbols = e.symbols, dim = e.dim, x = e.x, z = e.z, mine = true }
    have[key(e.symbols)] = true
  end
  for _, b in pairs((net and net.gatebooks) or {}) do
    for _, e in ipairs(b.book or {}) do
      local k = key(e.symbols)
      if not have[k] then
        have[k] = true
        out[#out + 1] = { name = e.name, symbols = e.symbols, dim = e.dim, x = e.x, z = e.z, from = b.label }
      end
    end
  end
  table.sort(out, function(a, b)
    local fa, fb = sgc and sgc.isFav(a.name), sgc and sgc.isFav(b.name)
    if fa ~= fb then return fa end
    return a.name:lower() < b.name:lower()
  end)
  local shown = {}
  for _, e in ipairs(out) do
    if filter == "all" or (filter == "mine" and e.mine) or (filter == "shared" and e.from) then shown[#shown + 1] = e end
  end
  return shown, out
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  rows, btns = {}, {}
  local list, all = collect()
  ui.header("Gate Book", #all > 0 and (#all .. " addresses") or nil)
  if not sgc or not sgc.state then
    ui.text(2, 3, "Not connected to the gate.", theme.err, theme.bg)
  elseif not sgc.canBook() then
    for i, l in ipairs(ui.wrap("The Gate Book needs the SGC dialing computer: a Dial Server only sends names.", w - 3)) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
  elseif sgc.bookOld then
    for i, l in ipairs(ui.wrap("Your dialing computer's SGC program is too old to send its address book. Update it (run its installer again).", w - 3)) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
  elseif #list == 0 then
    ui.text(2, 3, sgc.book and "No addresses here." or "Getting the address book...", theme.dim, theme.bg)
  end
  local per = h - 3
  scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
  for i = 1, per do
    local e = list[i + scroll]
    if not e then break end
    local y = 2 + i
    local fav = sgc and sgc.isFav(e.name)
    local right = e.from and ("from " .. e.from) or (shortDim(e.dim) or "")
    ui.text(2, y, fav and "*" or " ", colors.yellow, theme.bg)
    ui.text(4, y, ui.trunc(e.name, w - #right - 6), e.from and colors.lightBlue or theme.text, theme.bg)
    ui.text(w - #right, y, right, theme.dim, theme.bg)
    rows[#rows + 1] = { y = y, e = e }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local function tab(id, label) return { id = id, label = label, bg = filter == id and theme.accent or theme.bg, fg = filter == id and theme.onAccent or theme.text } end
  btns = ui.buttonRow(2, h, { tab("all", "All"), tab("mine", "This gate"), tab("shared", "Other bases"), { id = "refresh", label = "Refresh", bg = theme.bg, fg = theme.text } }, w)
end

local function open(e)
  local glyphs = type(e.symbols) == "table" and table.concat(e.symbols, ", ") or "?"
  local opts, acts = {}, {}
  opts[#opts + 1] = "Dial " .. e.name; acts[#acts + 1] = "dial"
  if e.from then opts[#opts + 1] = "Add to this gate's book"; acts[#acts + 1] = "add" end
  if e.mine then opts[#opts + 1] = (sgc.isFav(e.name) and "Unstar" or "Star (keep at the top)"); acts[#acts + 1] = "fav" end
  opts[#opts + 1] = "Glyphs: " .. glyphs; acts[#acts + 1] = "glyphs"
  local where = shortDim(e.dim)
  if where then
    opts[#opts + 1] = "In " .. where .. (e.x and (" at X " .. e.x .. ", Z " .. e.z) or ""); acts[#acts + 1] = "none"
  end
  local i = ui.choose(e.name, opts)
  if not i then return end
  local a = acts[i]
  if a == "dial" then
    local s = sgc.state
    if s and (s.dialing or s.open or s.incoming) then ui.alert("The gate is busy", "Close the wormhole first."); return end
    if hollow.security and hollow.security.locked then ui.alert("Lockdown", "Can't dial in a lockdown."); return end
    if e.mine then sgc.send("dial", e.name) else sgc.dialSymbols(e.symbols, e.name) end
    hollow.notify("Dialing " .. e.name, 3)
  elseif a == "add" then sgc.addAddress(e.name, e.symbols)
  elseif a == "fav" then sgc.toggleFav(e.name)
  elseif a == "glyphs" then ui.alert(e.name, glyphs .. "\n\n(then the point of origin)")
  end
end

if sgc and sgc.canBook() then sgc.fetchBook() end
draw()
while true do
  local ev, a, x, y = os.pullEvent()
  if ev == "hollow_sgc_book" or ev == "hollow_gatebooks" or ev == "term_resize" then draw()
  elseif ev == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif ev == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "refresh" then if sgc and sgc.canBook() then sgc.fetchBook() end
    elseif id then filter, scroll = id, 0
    else
      for _, r in ipairs(rows) do if r.y == y then open(r.e); break end end
    end
    draw()
  end
end
]] },
  { path = "hollow/apps/gatemap.lua", data = [[
-- HollowOS Gate Network: a map of every gate in the address book around yours. Starred gates are
-- yellow, gates in your own world cyan; the one being dialled or connected glows red. Tap a gate
-- to dial it.
local ui, theme = hollow.ui, hollow.theme
local sgc = hollow.sgc
local gm = dofile(hollow.root .. "/lib/gatemap.lua")(hollow)
local taps, btns = {}, {}
local tick = false

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns = {}
  local n = #gm.entries()
  ui.header("Gate Network", n > 0 and (n .. " gates") or nil)
  if not sgc or not sgc.state then
    ui.text(2, 3, "Not connected to the gate.", theme.err, theme.bg)
    taps = {}
    return
  end
  taps = gm.draw(1, 2, w, h - 2, tick)
  ui.fill(1, h, w, 1, theme.panel)
  local key = "\7 starred  \7 your world  \7 live"
  if w >= #key + 12 then
    ui.text(w - #key, h, "\7", colors.yellow, theme.panel); ui.text(w - #key + 2, h, "starred", theme.dim, theme.panel)
    ui.text(w - #key + 11, h, "\7", colors.cyan, theme.panel); ui.text(w - #key + 13, h, "your world", theme.dim, theme.panel)
    ui.text(w - 5, h, "\7", theme.err, theme.panel); ui.text(w - 3, h, "live", theme.dim, theme.panel)
  end
  local s = sgc.state
  if s.dialing or s.open then
    btns = ui.buttonRow(2, h, { { id = "close", label = s.dialing and "Stop" or "Close gate", bg = theme.err, fg = colors.white } }, w)
  end
end

local function open(e)
  local opts = { "Dial " .. e.name }
  local glyphs = type(e.symbols) == "table" and table.concat(e.symbols, ", ") or nil
  if glyphs then opts[#opts + 1] = "Glyphs: " .. glyphs end
  if e.dim then opts[#opts + 1] = "In " .. gm.shortDim(e.dim) .. (e.x and (" at X " .. e.x .. ", Z " .. e.z) or "") end
  local i = ui.choose(e.name, opts)
  if i == 1 then
    local s = sgc.state
    if s.dialing or s.open or s.incoming then ui.alert("The gate is busy", "Close the wormhole first."); return end
    if hollow.security and hollow.security.locked then ui.alert("Lockdown", "Can't dial in a lockdown."); return end
    sgc.send("dial", e.name)
    hollow.notify("Dialing " .. e.name, 3)
  end
end

if sgc and sgc.canBook() and not sgc.book then sgc.fetchBook() end
draw()
local timer = os.startTimer(0.5)
while true do
  local ev, a, x, y = os.pullEvent()
  if ev == "hollow_sgc" or ev == "hollow_sgc_book" or ev == "term_resize" then draw()
  elseif ev == "timer" and a == timer then
    tick = not tick
    local s = sgc and sgc.state
    if s and (s.dialing or s.open or s.incoming) then draw() end
    timer = os.startTimer(0.5)
  elseif ev == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "close" then sgc.send(sgc.state.dialing and "abort" or "close")
    else
      for _, t in ipairs(taps) do
        if y == t.y and x >= t.x1 and x <= t.x2 then open(t.entry); break end
      end
    end
    draw()
  end
end
]] },
  { path = "hollow/apps/hollywood.lua", data = [[
-- HollowOS Hollywood: technobabble for your base, like the "hollywood" program for Linux terminals.
-- Split panes of busy-looking nonsense (scrolling code, hex dumps, htop, the Matrix, logs, graphs,
-- file trees, a radar) that rearrange themselves every few seconds, with a byobu-style status bar.
-- Runs on monitors too (Monitors > An app... > Hollywood). Tap or press a key to shuffle it.

local ui, theme = hollow.ui, hollow.theme

-- terminal colours, on the colours the top bar doesn't use
local PAL = {
  [colors.black] = 0x000000,
  [colors.green] = 0x33FF66,
  [colors.lime] = 0x9AFF9A,
  [colors.gray] = 0x2E3436,
  [colors.cyan] = 0x34E2E2,
  [colors.yellow] = 0xFCE94F,
  [colors.red] = 0xEF2929,
  [colors.orange] = 0xFCAF3E,
  [colors.magenta] = 0xAD7FA8,
  [colors.brown] = 0x4E9A06,
}
local BG, GREEN, LIME, GRAY = colors.black, colors.green, colors.lime, colors.gray
local W, H = term.getSize()
local root = term.current()

local function pal(t)
  for c, hex in pairs(PAL) do t.setPaletteColour(c, hex) end
end

local function rnd(t) return t[math.random(#t)] end
local function hex(n, len) return string.format("%0" .. (len or 2) .. "x", n) end

-- Text to scroll through: HollowOS's own source code, and the ROM's
local SOURCES = {}
local function collect(dir, depth)
  if depth > 2 or #SOURCES > 40 then return end
  for _, f in ipairs(fs.list(dir)) do
    local p = fs.combine(dir, f)
    if fs.isDir(p) then collect(p, depth + 1)
    elseif f:match("%.lua$") then SOURCES[#SOURCES + 1] = "/" .. p end
  end
end
collect("hollow", 0)
collect("rom/apis", 0)

local function readLines(path)
  local out = {}
  local f = fs.open(path, "r")
  if not f then return { "-- " .. path } end
  for l in (f.readAll() .. "\n"):gmatch("([^\n]*)\n") do out[#out + 1] = l:gsub("\t", "  ") end
  f.close()
  return out
end

-- Widgets -----------------------------------------------------------------------------
-- Each: new(w, h) -> state; state:step(t) draws into the pane's window t (called ~8 times a second)

local W_ = {}

-- scrolling source code, lightly coloured
W_.code = function(w, h)
  local path = rnd(SOURCES) or "/rom/apis/textutils.lua"
  local lines, i, y = readLines(path), math.random(1, 50), 1
  local KW = { ["local"] = true, ["function"] = true, ["end"] = true, ["if"] = true, ["then"] = true, ["return"] = true,
    ["for"] = true, ["do"] = true, ["while"] = true, ["else"] = true, ["elseif"] = true, ["nil"] = true, ["true"] = true, ["false"] = true }
  return { title = "vim " .. fs.getName(path), step = function(_, t)
    for _ = 1, 2 do
      local l = lines[(i - 1) % #lines + 1]
      i = i + 1
      t.scroll(1)
      t.setCursorPos(1, h)
      t.setTextColour(colors.gray); t.write(string.format("%4d ", i))
      if l:match("^%s*%-%-") then t.setTextColour(colors.cyan); t.write(l:sub(1, w - 5))
      else
        local x = 6
        for word, gap in l:gmatch("([%w_%.:\"']*)([^%w_%.:\"']*)") do
          if x > w then break end
          if KW[word] then t.setTextColour(colors.yellow)
          elseif word:match("^[\"']") then t.setTextColour(colors.orange)
          elseif word:match("^%d") then t.setTextColour(colors.magenta)
          else t.setTextColour(GREEN) end
          t.write((word .. gap):sub(1, w - x + 1))
          x = x + #word + #gap
        end
      end
    end
  end }
end

-- hex dump of a real file
W_.hex = function(w, h)
  local path = rnd(SOURCES) or "/rom/apis/textutils.lua"
  local f = fs.open(path, "rb")
  local data = f and f.readAll() or string.rep("\0", 4096)
  if f then f.close() end
  local off = math.random(0, math.max(0, #data - 512)) - (math.random(0, 512) % 16)
  if off < 0 then off = 0 end
  local per = math.max(4, math.floor((w - 10) / 4))
  return { title = "hexdump -C " .. fs.getName(path), step = function(_, t)
    t.scroll(1)
    t.setCursorPos(1, h)
    t.setTextColour(colors.gray); t.write(hex(off % 0x100000000, 8) .. " ")
    local asc = {}
    for k = 0, per - 1 do
      local b = data:byte((off + k) % math.max(1, #data) + 1) or 0
      t.setTextColour(b == 0 and colors.gray or (b < 32 and colors.cyan or GREEN))
      t.write(hex(b) .. " ")
      asc[#asc + 1] = (b >= 32 and b < 127) and string.char(b) or "."
    end
    t.setTextColour(LIME); t.write(("|" .. table.concat(asc) .. "|"):sub(1, math.max(0, w - 9 - per * 3)))
    off = off + per
  end }
end

-- htop: CPU bars, memory, processes
W_.htop = function(w, h)
  local cpus = {}
  for i = 1, math.min(8, math.max(2, h - 8)) do cpus[i] = math.random() end
  local NAMES = { "sgcd", "rednetd", "hollow-wm", "colonyd", "rs-bridge", "fusion-ctl", "gpsd", "turtle-agent", "kworker/0:1",
    "systemd", "sshd", "cron", "lua", "monitord", "speakerd", "relay", "enderd", "matrix", "chunkload", "xorg" }
  local procs = {}
  for i = 1, 30 do procs[i] = { pid = math.random(100, 32000), name = rnd(NAMES), cpu = 0, mem = math.random() * 4 } end
  local function bar(t, y, label, frac, col)
    t.setCursorPos(1, y)
    t.setTextColour(colors.cyan); t.write(label)
    t.setTextColour(colors.white); t.write("[")
    local bw = w - #label - 8
    local n = math.floor(bw * frac + 0.5)
    t.setTextColour(col); t.write(string.rep("|", n))
    t.setTextColour(colors.gray); t.write(string.rep(" ", bw - n))
    t.setTextColour(colors.white); t.write(string.format("%4.1f%%]", frac * 100))
  end
  return { title = "htop", step = function(_, t)
    t.setBackgroundColour(BG); t.clear()
    local y = 1
    for i, c in ipairs(cpus) do
      cpus[i] = math.max(0.02, math.min(0.99, c + (math.random() - 0.5) * 0.3))
      bar(t, y, tostring(i - 1), cpus[i], cpus[i] > 0.8 and colors.red or GREEN)
      y = y + 1
    end
    bar(t, y, "Mem", 0.4 + math.random() * 0.1, colors.yellow); y = y + 1
    bar(t, y, "Swp", 0.05, colors.red); y = y + 2
    t.setCursorPos(1, y); t.setBackgroundColour(GREEN); t.setTextColour(BG)
    t.write(("  PID USER     CPU%% MEM%%  Command" .. string.rep(" ", w)):sub(1, w))
    t.setBackgroundColour(BG)
    for _, p in ipairs(procs) do p.cpu = math.max(0, p.cpu + (math.random() - 0.48) * 9) end
    table.sort(procs, function(a, b) return a.cpu > b.cpu end)
    for i = 1, h - y do
      local p = procs[i]
      if not p then break end
      t.setCursorPos(1, y + i)
      t.setTextColour(i == 1 and colors.yellow or GREEN)
      t.write(string.format("%5d %-8s %4.1f %4.1f  %s", p.pid, i % 3 == 0 and "root" or "kai", math.min(99.9, p.cpu), p.mem, p.name):sub(1, w))
    end
  end }
end

-- the Matrix
W_.matrix = function(w, h)
  local drops = {}
  for x = 1, w do drops[x] = math.random(-h, h) end
  local CH = "0123456789ABCDEF@#$%&*+=<>?abcdefghijklmnopqrstuvwxyz"
  return { title = "cmatrix", step = function(_, t)
    for x = 1, w do
      if math.random() < 0.9 then
        local y = drops[x]
        if y >= 1 and y <= h then
          t.setCursorPos(x, y); t.setTextColour(LIME)
          local k = math.random(#CH); t.write(CH:sub(k, k))
        end
        if y - 1 >= 1 and y - 1 <= h then
          t.setCursorPos(x, y - 1); t.setTextColour(GREEN)
          local k = math.random(#CH); t.write(CH:sub(k, k))
        end
        local tail = y - math.random(6, h)
        if tail >= 1 and tail <= h then t.setCursorPos(x, tail); t.write(" ") end
        drops[x] = y + 1
        if y > h + 12 then drops[x] = math.random(-h, 0) end
      end
    end
  end }
end

-- system log, ccze-style colours
W_.logs = function(w, h)
  local HOSTS = { "hollow", "sgc", "base", "relay-7" }
  local MSG = {
    { "kernel", "usb 1-1.2: new high-speed USB device number %d using xhci_hcd" },
    { "sgcd", "chevron %d encoded; stargate power at %d%%" },
    { "rednetd", "packet from #%d on channel %d, %d bytes" },
    { "sshd", "Accepted publickey for kai from 10.0.%d.%d port %d" },
    { "colonyd", "citizen %d requested %d x Oak Planks" },
    { "kernel", "EXT4-fs (sda%d): mounted filesystem with ordered data mode. Quota mode: %d" },
    { "fusion-ctl", "plasma temp %d MK, injection rate %d" },
    { "CRON", "(root) CMD (run-parts /etc/cron.hourly %d)" },
    { "systemd", "Started Session %d of user kai." },
    { "gpsd", "fix at %d, %d, %d (4 satellites)" },
    { "kernel", "TCP: request_sock_TCP: Possible SYN flooding on port %d. Sending cookies." },
    { "firewall", "BLOCK IN=eth0 SRC=203.0.%d.%d DPT=%d" },
  }
  return { title = "tail -f /var/log/syslog", step = function(_, t)
    if math.random() < 0.5 then return end
    local m = rnd(MSG)
    local text = m[2]:gsub("%%d", function() return tostring(math.random(1, 9999)) end)
    t.scroll(1)
    t.setCursorPos(1, h)
    t.setTextColour(colors.cyan); t.write(textutils.formatTime(os.time(), true) .. " ")
    t.setTextColour(colors.magenta); t.write(rnd(HOSTS) .. " ")
    local warn = text:find("BLOCK") or text:find("flooding")
    t.setTextColour(warn and colors.red or colors.yellow); t.write(m[1] .. ": ")
    t.setTextColour(warn and colors.orange or GREEN); t.write(text)
  end }
end

-- network speed graph
W_.graph = function(w, h)
  local hist, v = {}, 0.5
  for i = 1, w do hist[i] = 0.3 end
  return { title = "speedometer -r eth0", step = function(_, t)
    v = math.max(0.05, math.min(0.98, v + (math.random() - 0.5) * 0.35))
    table.remove(hist, 1); hist[#hist + 1] = v
    t.setBackgroundColour(BG); t.clear()
    local gh = h - 2
    for x = 1, w do
      local n = math.floor(hist[x] * gh + 0.5)
      for y = 0, n - 1 do
        t.setCursorPos(x, h - 1 - y)
        t.setBackgroundColour(y > gh * 0.75 and colors.red or (y > gh * 0.5 and colors.yellow or GREEN))
        t.write(" ")
      end
    end
    t.setBackgroundColour(BG)
    t.setCursorPos(1, h); t.setTextColour(colors.white)
    t.write(string.format("RX %6.2f MiB/s   peak %6.2f", v * 12.5, 12.5):sub(1, w))
  end }
end

-- a file tree, from the real ROM
W_.tree = function(w, h)
  local lines = {}
  local function walk(dir, prefix, depth)
    if depth > 3 or #lines > 400 then return end
    local list = fs.list(dir)
    for i, f in ipairs(list) do
      local p = fs.combine(dir, f)
      local last = i == #list
      lines[#lines + 1] = { prefix .. (last and "`-- " or "|-- ") .. f, fs.isDir(p) }
      if fs.isDir(p) then walk(p, prefix .. (last and "    " or "|   "), depth + 1) end
    end
  end
  walk("rom", "", 0)
  local i = 1
  return { title = "tree /rom", step = function(_, t)
    local l = lines[(i - 1) % #lines + 1]
    i = i + 1
    t.scroll(1)
    t.setCursorPos(1, h)
    t.setTextColour(l[2] and colors.cyan or GREEN)
    t.write(l[1]:sub(1, w))
  end }
end

-- radar sweep with blips
W_.radar = function(w, h)
  local ang = 0
  local blips = {}
  for i = 1, 6 do blips[i] = { a = math.random() * math.pi * 2, r = math.random() * 0.9, life = 0 } end
  local cx, cy = (w + 1) / 2, (h + 1) / 2
  local rx, ry = (w - 2) / 2, (h - 2) / 2
  return { title = "sonar --track", step = function(_, t)
    t.setBackgroundColour(BG); t.clear()
    -- rings
    for _, k in ipairs({ 0.33, 0.66, 1 }) do
      for a = 0, 63 do
        local th = a / 64 * math.pi * 2
        local x, y = math.floor(cx + math.cos(th) * rx * k + 0.5), math.floor(cy + math.sin(th) * ry * k + 0.5)
        t.setCursorPos(x, y); t.setTextColour(colors.brown); t.write(".")
      end
    end
    -- sweep
    ang = (ang + 0.25) % (math.pi * 2)
    for s = 0, 10 do
      local x, y = math.floor(cx + math.cos(ang) * rx * s / 10 + 0.5), math.floor(cy + math.sin(ang) * ry * s / 10 + 0.5)
      t.setCursorPos(x, y); t.setTextColour(LIME); t.write("*")
    end
    for _, b in ipairs(blips) do
      local d = math.abs(((b.a - ang + math.pi) % (math.pi * 2)) - math.pi)
      if d < 0.3 then b.life = 12 end
      if b.life > 0 then
        b.life = b.life - 1
        local x, y = math.floor(cx + math.cos(b.a) * rx * b.r + 0.5), math.floor(cy + math.sin(b.a) * ry * b.r + 0.5)
        t.setCursorPos(x, y); t.setTextColour(b.life > 6 and colors.red or colors.orange); t.write("@")
      end
      b.a = b.a + (math.random() - 0.5) * 0.02
    end
    t.setCursorPos(1, 1); t.setTextColour(GREEN); t.write(("TRACKING " .. #blips .. " CONTACTS"):sub(1, w))
  end }
end

local KINDS = { "code", "hex", "htop", "matrix", "logs", "graph", "tree", "radar" }

-- Layout: byobu-style splits ----------------------------------------------------------

local panes = {}
local active = 1

local function split(x, y, w, h, n, out)
  if n <= 1 or (w < 24 and h < 10) then
    out[#out + 1] = { x = x, y = y, w = w, h = h }
    return
  end
  local vertical = (w / 2.2 > h) or (h < 10)
  if w < 24 then vertical = false end
  if vertical then
    local a = math.floor(w * (0.35 + math.random() * 0.3))
    local na = math.max(1, math.floor(n / 2))
    split(x, y, a, h, na, out)
    split(x + a + 1, y, w - a - 1, h, n - na, out)
  else
    local a = math.floor(h * (0.35 + math.random() * 0.3))
    local na = math.max(1, math.floor(n / 2))
    split(x, y, w, a, na, out)
    split(x, y + a + 1, w, h - a - 1, n - na, out)
  end
end

-- run a new pane a few frames straight away, so it appears already busy instead of
-- blank for a moment (which looked like a flicker on monitors)
local function warm(p)
  local n = math.min(40, math.max(3, p.rect.h))
  for _ = 1, n do
    local ok = pcall(p.wid.step, p.wid, p.win)
    if not ok then p.wid = W_.logs(p.rect.w, math.max(1, p.rect.h - 1)); break end
  end
end

local function layout()
  W, H = root.getSize()
  root.setBackgroundColour(GRAY)
  root.clear()
  local n = math.max(2, math.min(6, math.floor(W * (H - 1) / 260) + math.random(0, 2)))
  local rects = {}
  split(1, 1, W, H - 1, n, rects)
  panes = {}
  local used = {}
  for i, r in ipairs(rects) do
    -- a title row on top, then the pane
    local kind
    repeat kind = rnd(KINDS) until not used[kind] or #rects > #KINDS
    used[kind] = true
    local win = window.create(root, r.x, r.y + 1, r.w, math.max(1, r.h - 1))
    pal(win)
    win.setBackgroundColour(BG); win.setTextColour(GREEN); win.clear()
    local ok, wid = pcall(W_[kind], r.w, math.max(1, r.h - 1))
    if not ok then wid = W_.logs(r.w, math.max(1, r.h - 1)) end
    panes[i] = { rect = r, win = win, wid = wid }
    warm(panes[i])
  end
  active = math.random(#panes)
end

local function drawChrome()
  for i, p in ipairs(panes) do
    local r = p.rect
    root.setCursorPos(r.x, r.y)
    local on = i == active
    root.setBackgroundColour(on and GREEN or GRAY)
    root.setTextColour(on and BG or LIME)
    local t = (" " .. i - 1 .. ":" .. p.wid.title .. string.rep(" ", r.w)):sub(1, r.w)
    root.write(t)
  end
  -- byobu status bar
  root.setCursorPos(1, H)
  root.setBackgroundColour(GRAY); root.clearLine()
  local segs = {
    { " u ", colors.white, colors.red },
    { " CC:T ", BG, colors.orange },
    { " 0:hollywood* ", BG, GREEN },
    { " 1:bash- ", LIME, GRAY },
  }
  local x = 1
  for _, s in ipairs(segs) do
    if x + #s[1] - 1 > W then break end
    root.setCursorPos(x, H); root.setBackgroundColour(s[3]); root.setTextColour(s[2]); root.write(s[1])
    x = x + #s[1]
  end
  local right = string.format(" %d! %.2f %d%% %s ", math.random(1, 9), 0.5 + math.random() * 2, math.random(20, 80),
    textutils.formatTime(os.time(), true))
  if W - #right + 1 > x then
    root.setCursorPos(W - #right + 1, H); root.setBackgroundColour(colors.cyan); root.setTextColour(BG); root.write(right)
  end
end

pal(root)
layout()
local tick = os.startTimer(0.15)
local shuffle = os.startTimer(math.random(12, 20))
local swap = os.startTimer(3)
local frame = 0
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == tick then
    frame = frame + 1
    for _, p in ipairs(panes) do
      local ok = pcall(p.wid.step, p.wid, p.win)
      if not ok then p.wid = W_.logs(p.rect.w, math.max(1, p.rect.h - 1)) end
    end
    if frame % 5 == 0 then drawChrome() end
    tick = os.startTimer(0.15)
  elseif e == "timer" and a == swap then
    -- now and then one pane changes what it's running
    local i = math.random(#panes)
    local p = panes[i]
    p.win.setBackgroundColour(BG); p.win.clear()
    -- something not already on screen
    local showing, kind = {}, nil
    for _, q in ipairs(panes) do showing[q.wid.title:match("^%S+")] = true end
    for _ = 1, 10 do
      kind = rnd(KINDS)
      local probe = W_[kind](p.rect.w, math.max(1, p.rect.h - 1))
      if not showing[probe.title:match("^%S+")] then p.wid = probe; break end
    end
    warm(p)
    active = i
    drawChrome()
    swap = os.startTimer(math.random(3, 7))
  elseif (e == "timer" and a == shuffle) or e == "mouse_click" or e == "monitor_touch" or e == "key" or e == "term_resize" then
    layout()
    drawChrome()
    shuffle = os.startTimer(math.random(12, 20))
  end
end
]] },
  { path = "hollow/apps/images.lua", data = [[
-- HollowOS Images: import pictures and look at them.
-- Import: drag a PNG onto this computer's screen (CC: Tweaked uploads it), or paste a web address
-- (any picture: PNG, JPG, GIF, WebP... it's converted to a PNG of the right size on the way).
-- Pictures are shown with CC's drawing characters (2 x 3 pixels per character) and the 16
-- colours that suit each picture best. Also opens .bimg and .nfp (Paint) files.
local ui, theme = hollow.ui, hollow.theme
local png = dofile("/hollow/lib/png.lua")
local picture = dofile("/hollow/lib/picture.lua")

local DIR = "/images"
local disks = dofile("/hollow/lib/disks.lua")
local FOLDERS = { "/images", "/downloads" }
local EXT = { png = true, bimg = true, nfp = true }
if not fs.exists(DIR) then fs.makeDir(DIR) end

local cfg = hollow.config
cfg.images = cfg.images or {}
local ic = cfg.images            -- ic.keepBar (keep the top bar's colours), ic.dither ("auto", "on", "off")
ic.dither = ic.dither or "auto"
local files, sel, scroll = {}, nil, 0
local rows, btns = {}, {}
local viewing = nil   -- the picture being shown, while viewing

local function scan()
  files = {}
  local folders = { table.unpack(FOLDERS) }
  for i, d in ipairs(disks.folders("images")) do if i > 1 then folders[#folders + 1] = d end end
  for _, d in ipairs(folders) do
    if fs.isDir(d) then
      for _, f in ipairs(fs.list(d)) do
        local ext = f:match("%.(%w+)$")
        if ext and EXT[ext:lower()] then
          local p = fs.combine(d, f)
          files[#files + 1] = { path = "/" .. p, name = f, size = fs.getSize(p), dir = d }
        end
      end
    end
  end
  table.sort(files, function(a, b) return a.name:lower() < b.name:lower() end)
end

local function sizeText(n)
  if n >= 1048576 then return string.format("%.1f MB", n / 1048576) end
  if n >= 1024 then return string.format("%d KB", n / 1024) end
  return n .. " B"
end

local function draw()
  local w, h = term.getSize()
  theme.apply(term.current())
  ui.clear(theme.bg)
  ui.header("Images", #files .. " picture" .. (#files == 1 and "" or "s"))
  rows = {}
  local top = 3
  if #files == 0 then
    local lines = ui.wrap("No pictures yet. Drag a PNG file onto this computer's screen to import it, or press URL and paste a picture's web address (any kind of picture works).", w - 3)
    for i, l in ipairs(lines) do ui.text(2, top + i - 1, l, theme.dim, theme.bg) end
  end
  local per = h - top - 1
  scroll = math.max(0, math.min(scroll, math.max(0, #files - per)))
  for i = 1, per do
    local f = files[i + scroll]
    if not f then break end
    local y = top + i - 1
    local on = sel == i + scroll
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, w, 1, bg)
    local right = sizeText(f.size) .. (f.dir ~= DIR and "  " .. f.dir:sub(2) or "")
    ui.text(2, y, ui.trunc(f.name, w - #right - 4), on and theme.onAccent or theme.text, bg)
    ui.text(w - #right, y, right, on and theme.onAccent or theme.dim, bg)
    rows[#rows + 1] = { idx = i + scroll, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = { { id = "url", label = "URL" } }
  if not (sel and files[sel]) then
    -- picture settings show when nothing is picked (click an empty spot to un-pick)
    items[#items + 1] = { id = "dither", label = "Smooth: " .. ({ auto = "auto", on = "on", off = "off" })[ic.dither], bg = theme.bar, fg = theme.text }
    if not onMonitor then items[#items + 1] = { id = "bar", label = ic.keepBar and "Colours: 12" or "Colours: 16", bg = theme.bar, fg = theme.text } end
  end
  if sel and files[sel] then
    items[#items + 1] = { id = "view", label = "View", bg = theme.ok, fg = colors.black }
    if not onMonitor and files[sel].name:lower():match("%.png$") then
      items[#items + 1] = { id = "wallpaper", label = "Wallpaper", bg = theme.bar, fg = theme.text }
    end
    items[#items + 1] = { id = "rename", label = "Rename", bg = theme.bar, fg = theme.text }
    items[#items + 1] = { id = "delete", label = "Delete", bg = theme.bar, fg = theme.err }
  end
  btns = ui.buttonRow(2, h, items, w)
end

-- Let CC know we're still alive during long work; show progress.
local function progress(text)
  local w, h = term.getSize()
  local last = 0
  return function(frac)
    if os.clock() - last < 0.25 then return end
    last = os.clock()
    if frac then
      local t = text .. " " .. math.floor(math.min(1, frac) * 100) .. "%"
      ui.fill(1, h, w, 1, theme.panel)
      ui.text(2, h, ui.trunc(t, w - 2), theme.moon, theme.panel)
    end
    os.queueEvent("hollow_images_tick")
    os.pullEvent("hollow_images_tick")
  end
end

local function readFile(path, binary)
  local f = fs.open(path, binary and "rb" or "r")
  if not f then return nil end
  local d = f.readAll()
  f.close()
  return d
end

-- Paint (.nfp): one character per pixel, a colour digit
local NFP = "0123456789abcdef"
local function showNfp(data)
  local w, h = term.getSize()
  term.setBackgroundColour(colours.black)
  term.clear()
  local y = 1
  for line in (data .. "\n"):gmatch("([^\n]*)\n") do
    if y > h then break end
    local bg = line:gsub("[^0-9a-f]", "f"):sub(1, w)
    term.setCursorPos(1, y)
    term.blit(string.rep(" ", #bg), bg, bg)
    y = y + 1
  end
end

-- .bimg (from sanjuuni and others): frames of blit rows, with an optional palette
local function showBimg(data)
  local img = textutils.unserialize(data)
  if type(img) ~= "table" or type(img[1]) ~= "table" then return false end
  local frame = img[1]
  local pal = frame.palette or img.palette
  if pal then
    for i = 0, 15 do
      local p = pal[i]
      if type(p) == "table" then term.setPaletteColour(2 ^ i, p[1], p[2], p[3])
      elseif type(p) == "number" then term.setPaletteColour(2 ^ i, p) end
    end
  end
  term.setBackgroundColour(colours.black)
  term.clear()
  for y, row in ipairs(frame) do
    term.setCursorPos(1, y)
    pcall(term.blit, row[1], row[2], row[3])
  end
  return true
end

local function view(f)
  local w, h = term.getSize()
  local data = readFile(f.path, true)
  if not data then ui.alert("Images", "Couldn't open " .. f.name .. "."); return end
  local ext = f.name:match("%.(%w+)$"):lower()
  if ext == "nfp" then showNfp(data); viewing = true; return end
  if ext == "bimg" then
    if showBimg(data) then viewing = true else ui.alert("Images", "That .bimg file can't be read.") end
    return
  end
  -- PNG: decode to the screen's size (2 x 3 pixels per character), then pick colours
  local tick = progress("Opening " .. f.name)
  local pw, ph, r, g, b = png.decode(data, w * 2, h * 3, { yield = tick, bg = { 0, 0, 0 } })
  if not pw then ui.alert("Images", tostring(ph)); return end
  local tick2 = progress("Colouring")
  -- all 16 colours for the picture, unless asked to keep the top bar's (Colours: 12)
  local keep = nil
  if not onMonitor and ic.keepBar then
    keep = {}
    for _, c in ipairs({ theme.bar, theme.text, theme.accent, theme.moon }) do
      local hex = theme.palette[c]
      if hex then keep[c] = { math.floor(hex / 65536) % 256, math.floor(hex / 256) % 256, hex % 256 } end
    end
  end
  local dither = nil
  if ic.dither == "on" then dither = true elseif ic.dither == "off" then dither = false end
  local pic = picture.render(pw, ph, r, g, b, w, h, function() tick2() end, keep, { dither = dither })
  picture.draw(pic, term.current())
  viewing = pic
end

-- where a new picture goes: the computer, or a disk when the computer is short of room
local function saveDir(size)
  return disks.place("images", size) or DIR
end

local function fileName(url, size)
  local n = url:gsub("[?#].*$", ""):match("([^/]+)$") or "picture"
  n = n:gsub("%.%w+$", ""):gsub("[^%w%-_ ]", "")
  if n == "" then n = "picture" end
  local dir = saveDir(size)
  local p, i = fs.combine(dir, n .. ".png"), 2
  while fs.exists(p) do p = fs.combine(dir, n .. "-" .. i .. ".png"); i = i + 1 end
  return p
end

local function get(url)
  local ok, res = pcall(http.get, { url = url, binary = true, headers = { ["User-Agent"] = "HollowOS" } })
  if not ok or not res then return nil end
  local d = res.readAll()
  res.close()
  return d
end

local function fromUrl()
  if not http then ui.alert("Images", "The internet is turned off for computers on this server."); return end
  local url = ui.prompt("Picture from the web", "The picture's address (Ctrl+V to paste). Any kind of picture works:", "")
  if not url or url == "" then return end
  url = url:gsub("%s", "")
  if not url:match("^https?://") then url = "https://" .. url end
  local w, h = term.getSize()
  ui.fill(1, h, w, 1, theme.panel); ui.text(2, h, "Downloading...", theme.moon, theme.panel)
  -- convert (and shrink) with a free image service, so JPGs, GIFs and huge pictures all work;
  -- 328 x 243 is as many pixels as the biggest monitor shows
  local data = get("https://wsrv.nl/?url=" .. textutils.urlEncode(url) .. "&w=328&h=243&fit=inside&output=png&n=1")
  if not data or not png.isPNG(data) then
    data = get(url) -- straight from the site (works for PNGs)
  end
  if not data then ui.alert("Images", "Couldn't download that picture."); return end
  if not png.isPNG(data) then ui.alert("Images", "That address isn't a picture HollowOS can read."); return end
  local path = fileName(url, #data)
  if fs.getFreeSpace(fs.getDir(path)) < #data then ui.alert("Images", "There's no room for that picture, on the computer or a disk."); return end
  local f = fs.open(path, "wb"); f.write(data); f.close()
  hollow.notify("Saved " .. fs.getName(path) .. (path:match("^/?disk") and (" on " .. path:match("^/?(disk%d*)")) or ""))
  scan()
  for i, x in ipairs(files) do if x.path == "/" .. path or x.path == path then sel = i end end
end

-- files dragged onto the screen
local function imported(transfer)
  local n = 0
  for _, file in ipairs(transfer.getFiles()) do
    local name = file.getName():gsub("^.*[/\\]", "")
    local ext = (name:match("%.(%w+)$") or ""):lower()
    if EXT[ext] then
      local data0 = file.readAll()
      local dir = saveDir(#data0)
      local path = fs.combine(dir, name)
      local i = 2
      while fs.exists(path) do path = fs.combine(dir, name:gsub("(%.%w+)$", "-" .. i .. "%1")); i = i + 1 end
      local out = fs.open(path, "wb")
      out.write(data0)
      out.close()
      n = n + 1
    else
      hollow.notify(name .. ": only PNG, .bimg and .nfp files", 4)
    end
    file.close()
  end
  if n > 0 then hollow.notify("Imported " .. n .. " picture" .. (n == 1 and "" or "s")) end
  scan()
end

local function act(id)
  local f = sel and files[sel]
  if id == "url" then fromUrl()
  elseif id == "dither" then
    local i = ui.choose("Smooth colours (dithering)", {
      "Auto: photos smooth, drawings sharp", "On: smooth gradients (best for photos)", "Off: flat colours (best for drawings and pixel art)" })
    if i then ic.dither = ({ "auto", "on", "off" })[i]; hollow.saveConfig() end
  elseif id == "bar" then
    local i = ui.choose("Colours while viewing", {
      "16: the best picture (the top bar changes colour while viewing)", "12: keep the top bar's own colours" })
    if i then ic.keepBar = i == 2; hollow.saveConfig() end
  elseif id == "view" and f then view(f)
  elseif id == "wallpaper" and f then
    -- render it for the desktop using the screen's own 16 colours, so apps and icons keep theirs
    local data = readFile(f.path, true)
    if not data then ui.alert("Images", "Couldn't open " .. f.name .. "."); return end
    local w, h = term.getSize()
    local tick = progress("Making a wallpaper")
    local pw, ph, r, g, b = png.decode(data, w * 2, h * 3, { yield = tick, bg = { 0, 0, 0 } })
    if not pw then ui.alert("Images", tostring(ph)); return end
    local keep = {}
    for c, hex in pairs(theme.palette) do keep[c] = { math.floor(hex / 65536) % 256, math.floor(hex / 256) % 256, hex % 256 } end
    local pic = picture.render(pw, ph, r, g, b, w, h, function() tick() end, keep, { dither = true, fill = true })
    local wdir = disks.place("data", 40000) or "/hollow/data"
    if cfg.wallpaperPath and fs.exists(cfg.wallpaperPath) then fs.delete(cfg.wallpaperPath) end
    cfg.wallpaperPath = wdir .. "/wallpaper.dat"
    local out = fs.open(cfg.wallpaperPath, "wb")
    out.write(textutils.serialize({ rows = pic.rows, x = pic.x, y = pic.y, w = w, h = h, scheme = theme.schemeId }))
    out.close()
    cfg.wallpaper = "picture"
    hollow.saveConfig()
    os.queueEvent("hollow_wallpaper")
    ui.alert("Wallpaper", f.name .. " is your desktop wallpaper now. Change it back from the desktop: right-click an empty spot > Wallpaper.")
  elseif id == "rename" and f then
    local n = ui.prompt("Rename", "New name:", f.name:gsub("%.%w+$", ""))
    if n and n ~= "" then
      local to = fs.combine(f.dir, n:gsub("[^%w%-_ ]", "") .. "." .. f.name:match("%.(%w+)$"))
      if fs.exists(to) then ui.alert("Rename", "There's already a file called that.")
      else fs.move(f.path, to); scan() end
    end
  elseif id == "delete" and f then
    if ui.confirm("Delete", "Move " .. f.name .. " to the Recycle Bin?", "Delete", true) then
      dofile("/hollow/lib/trash.lua").put(f.path); sel = nil; scan()
    end
  end
end

scan()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if viewing then
    -- any click or key goes back to the list
    if e == "mouse_click" or e == "key" or e == "monitor_touch" then
      viewing = nil
      draw()
    elseif e == "term_resize" then viewing = nil; draw() end
  elseif e == "file_transfer" then imported(a); draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id); if not viewing then draw() end
    else
      local hitRow = false
      for _, r in ipairs(rows) do
        if ui.hit(r, x, y) then
          hitRow = true
          if sel == r.idx then view(files[sel]) else sel = r.idx end
        end
      end
      if not hitRow and y > 1 then sel = nil end
      if not viewing then draw() end
    end
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/kinetics.lua", data = [[
-- HollowOS Kinetics: Create's stressometers, speedometers and rotation speed controllers.
-- Stress used against capacity (OVERSTRESSED means everything on that network has stopped),
-- speeds in RPM, and speed controllers you can set. Tap one to name it or set its speed.
local ui, theme = hollow.ui, hollow.theme
local cr = hollow.create
local btns, rows = {}, {}
local scroll = 0

local function su(n)
  n = n or 0
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e4 then return string.format("%.1fk", n / 1e3) end
  return tostring(math.floor(n + 0.5))
end

local function bar(x, y, w, frac, col)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, col)
end

local function items()
  local out = {}
  for _, g in ipairs(cr.stress) do out[#out + 1] = { kind = "stress", g = g } end
  for _, g in ipairs(cr.speed) do out[#out + 1] = { kind = "speed", g = g } end
  for _, g in ipairs(cr.controllers) do out[#out + 1] = { kind = "controller", g = g } end
  return out
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, rows = {}, {}
  if not cr then ui.header("Kinetics"); ui.text(2, 3, "The Create service isn't running.", theme.err, theme.bg); return end
  local list = items()
  local over = cr.overstressed()
  ui.header("Kinetics", over and "OVERSTRESSED" or nil, over and theme.err or nil)
  if #list == 0 then
    local text = "Nothing connected yet. Put a computer (or a wired modem) against a Create Stressometer, Speedometer or Rotation Speed Controller and it shows up here."
    for i, l in ipairs(ui.wrap(text, w - 3)) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    return
  end
  local per = math.floor((h - 2) / 3)
  scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
  local y = 3
  for i = scroll + 1, #list do
    if y + 1 > h then break end
    local it, g = list[i], list[i].g
    local value, line, frac, col
    if it.kind == "stress" then
      local f = g.capacity > 0 and g.stress / g.capacity or 0
      value = su(g.stress) .. " / " .. su(g.capacity) .. " SU"
      frac, col = f, g.over and theme.err or (f > 0.8 and colors.orange or theme.ok)
      line = g.over and "OVERSTRESSED: the machines on it have stopped" or (math.floor(f * 100 + 0.5) .. "% of capacity used")
    elseif it.kind == "speed" then
      value = math.floor(g.rpm + 0.5) .. " RPM"
      frac, col = math.abs(g.rpm) / 256, colors.cyan
      line = g.rpm == 0 and "Not turning" or (g.rpm > 0 and "Clockwise" or "Anticlockwise")
    else
      value = "target " .. g.target .. " RPM"
      frac, col = math.abs(g.target) / 256, colors.lightBlue
      line = "Tap to set its speed"
    end
    ui.text(2, y, ui.trunc(g.label, w - #value - 4), theme.text, theme.bg)
    ui.text(w - #value, y, value, g.over and theme.err or theme.text, theme.bg)
    local lw = g.over and (w - 2) or math.min(#line, math.floor(w / 2))
    ui.text(2, y + 1, ui.trunc(line, lw), g.over and theme.err or theme.dim, theme.bg)
    if w - lw - 4 >= 6 then bar(lw + 4, y + 1, w - lw - 4, frac, col) end
    rows[#rows + 1] = { y1 = y, y2 = y + 1, it = it }
    y = y + 3
  end
end

local function act(it)
  local g = it.g
  local opts, acts = {}, {}
  if it.kind == "controller" then
    opts[#opts + 1] = "Set the speed"; acts[#acts + 1] = "set"
    opts[#opts + 1] = "Stop (0 RPM)"; acts[#acts + 1] = "stop"
    opts[#opts + 1] = "Reverse"; acts[#acts + 1] = "rev"
  end
  opts[#opts + 1] = "Name it"; acts[#acts + 1] = "name"
  local i = ui.choose(g.label, opts)
  if not i then return end
  local a = acts[i]
  if a == "set" then
    local v = tonumber(ui.prompt(g.label, "Speed in RPM, -256 to 256 (minus turns the other way):", tostring(g.target)) or "")
    if v then local ok, err = cr.setSpeed(g, v); if not ok then ui.alert("Couldn't set it", tostring(err)) end end
  elseif a == "stop" then cr.setSpeed(g, 0)
  elseif a == "rev" then cr.setSpeed(g, -g.target)
  elseif a == "name" then
    local n = ui.prompt("Name", "What is it for? (for example: Mill line, Main shaft)", g.label)
    if n then cr.rename(g.name, n) end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_create" or e == "term_resize" then draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif e == "mouse_click" then
    for _, r in ipairs(rows) do
      if y >= r.y1 and y <= r.y2 then act(r.it); break end
    end
    draw()
  end
end
]] },
  { path = "hollow/apps/lua.lua", data = [[
-- HollowOS Lua prompt. Type exit() to close.
term.setBackgroundColor(colors.black)
term.setTextColor(colors.white)
term.clear()
term.setCursorPos(1, 1)
shell.run("/rom/programs/lua.lua")
]] },
  { path = "hollow/apps/map.lua", data = [[
-- HollowOS Map: a live top-down map of players, waypoints and HollowOS computers.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local render = dofile(hollow.root .. "/lib/maprender.lua")
local map = hollow.map

local view = { cx = 0, cz = 0, scale = 8, labels = true, selected = nil }
local btns, drawn, listHits = {}, {}, {}
local area = {}
local picked = nil   -- world x, z of the last empty spot clicked
local drag = nil
local followMe = true

if not map then
  ui.clear(theme.bg)
  ui.header("Map")
  ui.text(2, 3, "The map service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local function mc() return cfg.map end

-- a .hmap file (made by HollowOS's tools/xaero.py or tools/journeymap.py from your minimap): dragged onto the
-- screen, or put in the computer's folder
local function importText(text)
  local T = hollow.terrain
  if not T then return end
  local n, err = T.loadOverview(text, true)
  if not n then ui.alert("Import", err); return end
  ui.alert("Import", n .. " map regions imported (" .. (T.ov.res or 8) .. " blocks per dot). Zoom out to see more of it.")
  view.scale = math.max(view.scale, 4)
end
local function importMap()
  for _, n in ipairs(fs.list("/")) do
    if n:lower():match("%.hmap$") then
      local f = fs.open("/" .. n, "r")
      local text = f.readAll()
      f.close()
      importText(text)
      if hollow.terrain.ov and ui.confirm("Import", "Delete /" .. n .. " now? (A copy was kept for the Map.)", "Delete") then fs.delete("/" .. n) end
      return
    end
  end
  ui.alert("Import", "Make a .hmap file from your minimap with HollowOS's tools/xaero.py (Xaero's World Map) or tools/journeymap.py (JourneyMap), then drag it onto this screen while the Map is open, or put it in the computer's folder (world/computercraft/computer/" .. os.getComputerID() .. "/ on the server), and choose Import again.")
end

local function centreOnMe()
  if map.me then view.cx, view.cz = map.me.x, map.me.z end
end

local function sorted()
  local list = {}
  for _, m in ipairs(map.markers()) do
    if m.kind ~= "me" then
      local d = map.bearing(m.x, m.z)
      m.dist = d or math.huge
      if m.dim and m.dim ~= mc().dim then m.dist = math.huge end
      list[#list + 1] = m
    end
  end
  table.sort(list, function(a, b) if a.dist ~= b.dist then return a.dist < b.dist end return a.name < b.name end)
  return list
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, listHits = {}, {}
  -- toolbar
  ui.fill(1, 1, w, 1, theme.panel)
  local tools = {
    { id = "out", label = "-", bg = theme.bar, fg = theme.text },
    { id = "in", label = "+", bg = theme.bar, fg = theme.text },
    { id = "fit", label = "All", bg = theme.bar, fg = theme.text },
    { id = "me", label = "Me", bg = followMe and theme.accent or theme.bar, fg = followMe and theme.onAccent or theme.text },
    { id = "labels", label = "Aa", bg = view.labels and theme.accent or theme.bar, fg = view.labels and theme.onAccent or theme.text },
    { id = "land", label = "Land", bg = mc().terrain ~= false and theme.accent or theme.bar, fg = mc().terrain ~= false and theme.onAccent or theme.text },
  }
  -- on a pocket there's no room for every button: names move into the Land menu
  if w < 31 then table.remove(tools, 5) end
  local r = ui.buttonRow(1, 1, tools, w)
  for k, v in pairs(r) do btns[k] = v end
  local pos = "X " .. math.floor(view.cx) .. "  Z " .. math.floor(view.cz)
  if #pos + 28 <= w then ui.text(w - #pos, 1, pos, theme.dim, theme.panel) end

  -- layout: map, and a list beside it when there's room
  local listW = (w >= 45) and 19 or 0
  area = { x = 1, y = 2, w = w - listW, h = h - 2 }
  view.dim = mc().dim
  view.terrain = (mc().terrain ~= false) and hollow.terrain or nil
  drawn = render.draw(ui, theme, area.x, area.y, area.w, area.h, view, map.markers())
  -- why there's no land yet
  local T = hollow.terrain
  if mc().terrain ~= false and T and not T.known() then
    local msg
    if map.scanner and map.scanner() then
      msg = not map.me and "Set this computer's position to scan" or (map.scanError and ("Scanner: " .. map.scanError) or "Scanning the ground...")
    else
      msg = "No land yet: Land > Import a map, or add a Geo Scanner"
    end
    ui.text(area.x + 1, area.y + area.h - 1, ui.trunc(msg, area.w - 2), theme.dim, theme.bg)
  end
  if not map.me then
    local msg = "Position unknown: press Set pos"
    ui.text(area.x + 1, area.y + area.h - 2, ui.trunc(msg, area.w - 2), theme.warn, theme.bg)
  end

  if listW > 0 then
    local lx = w - listW + 1
    ui.fill(lx, 2, listW, h - 2, theme.panel)
    local y = 2
    local list = sorted()
    if #list == 0 then
      for i, l in ipairs(ui.wrap("No players or waypoints yet. Add a Player Detector, or press + Waypoint.", listW - 2)) do
        ui.text(lx + 1, 2 + i, l, theme.dim, theme.panel)
      end
    end
    for _, m in ipairs(list) do
      if y > h - 1 then break end
      local g, col = render.glyph(m)
      local sel = view.selected == m.name
      local bg = sel and theme.accent or theme.panel
      ui.fill(lx, y, listW, 1, bg)
      ui.text(lx + 1, y, g, sel and theme.onAccent or col, bg)
      local where
      if m.dim and m.dim ~= mc().dim then where = map.dimName(m.dim)
      else
        local d, dir = map.bearing(m.x, m.z)
        where = d and (d .. "m " .. dir) or ""
      end
      where = ui.trunc(where, 9)
      ui.text(lx + 3, y, ui.trunc(m.name, listW - 5 - #where), sel and theme.onAccent or theme.text, bg)
      ui.text(lx + listW - #where - 1, y, where, sel and theme.onAccent or theme.dim, bg)
      listHits[#listHits + 1] = { x = lx, y = y, w = listW, h = 1, marker = m }
      y = y + 1
    end
  end

  -- bottom bar: what's selected, and actions
  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "addwp", label = "+ Waypoint" },
    { id = "setpos", label = "Set pos", bg = theme.bar, fg = theme.text },
  }
  local selWp
  for i, wp in ipairs(mc().waypoints) do if wp.name == view.selected then selWp = i end end
  if selWp then items[#items + 1] = { id = "delwp", label = "Remove", bg = theme.bar, fg = theme.err } end
  local rb = ui.buttonRow(1, h, items, w)
  for k, v in pairs(rb) do btns[k] = v end
  local info
  for _, m in ipairs(map.markers()) do
    if m.name == view.selected then
      info = m.name .. "  " .. m.x .. ", " .. (m.y or "?") .. ", " .. m.z
      if m.health then info = info .. "  \3" .. math.floor(m.health) end
    end
  end
  if not info and map.me then info = "You: " .. map.me.x .. ", " .. map.me.y .. ", " .. map.me.z end
  local used = 0
  for _, b in pairs(rb) do used = math.max(used, b.x + b.w) end
  if info and used + 2 + 6 <= w then ui.text(used + 1, h, ui.trunc(info, w - used - 1), theme.moon, theme.panel) end
end

local function zoom(dir)
  local idx = 1
  for i, s in ipairs(render.SCALES) do if s == view.scale then idx = i end end
  idx = math.max(1, math.min(#render.SCALES, idx + dir))
  view.scale = render.SCALES[idx]
end

local function readCoords(title, msg, default)
  local v = ui.prompt(title, msg, default)
  if not v then return end
  local nums = {}
  for n in v:gmatch("%-?%d+") do nums[#nums + 1] = tonumber(n) end
  if #nums == 2 then return nums[1], 64, nums[2] end
  if #nums >= 3 then return nums[1], nums[2], nums[3] end
  ui.alert(title, "Type the coordinates as X Y Z (or X Z), for example: 120 64 -340")
end

local COLOURS = { { "Yellow", colors.yellow }, { "Moon", colors.lightBlue }, { "Purple", colors.purple },
  { "Green", colors.lime }, { "Orange", colors.orange }, { "Red", colors.red } }

local function act(id)
  if id == "out" then zoom(1)
  elseif id == "in" then zoom(-1)
  elseif id == "fit" then
    followMe = false
    view.cx, view.cz, view.scale = render.fit(map.markers(), area.w, area.h, mc().dim)
  elseif id == "me" then followMe = true; centreOnMe(); view.scale = math.min(view.scale, 2)
  elseif id == "labels" then view.labels = not view.labels
  elseif id == "land" then
    local T = hollow.terrain
    local opts = { "Land: " .. (mc().terrain == false and "off (turn on)" or "on (turn off)"), "Import a map file (.hmap)" }
    if T and T.ov then opts[#opts + 1] = "Remove the imported map" end
    if T and T.count > 0 then opts[#opts + 1] = "Forget scanned land (" .. T.count .. " chunks)" end
    local namesOpt = "Names: " .. (view.labels and "on (turn off)" or "off (turn on)")
    if not btns.labels then opts[#opts + 1] = namesOpt end
    local i = ui.choose("Land", opts)
    if i == 1 then mc().terrain = (mc().terrain == false); hollow.saveConfig()
    elseif i == 2 then importMap()
    elseif opts[i] == namesOpt then view.labels = not view.labels
    elseif opts[i] == "Remove the imported map" then T.dropOverview()
    elseif i and opts[i]:find("^Forget") then T.clear() end
  elseif id == "addwp" then
    local name = ui.prompt("New waypoint", "Name (for example: Stargate, Mine, Outpost):")
    if not name or name == "" then return end
    local dx, dy, dz
    if picked then dx, dy, dz = picked[1], 64, picked[2]
    elseif map.me then dx, dy, dz = map.me.x, map.me.y, map.me.z
    else dx, dy, dz = math.floor(view.cx), 64, math.floor(view.cz) end
    local x, y, z = readCoords("New waypoint", "Coordinates (X Y Z). Tip: click the map first to start from that spot.",
      dx .. " " .. dy .. " " .. dz)
    if not x then return end
    local opts = {}
    for i, c in ipairs(COLOURS) do opts[i] = c[1] end
    local ci = ui.choose("Colour", opts) or 1
    map.addWaypoint({ name = name, x = x, y = y, z = z, dim = mc().dim, colour = COLOURS[ci][2] })
    view.selected = name
    hollow.notify("Waypoint added: " .. name)
  elseif id == "delwp" then
    for i, wp in ipairs(mc().waypoints) do
      if wp.name == view.selected then
        if ui.confirm("Remove waypoint", "Remove " .. wp.name .. "?", "Remove", true) then
          map.removeWaypoint(i)
          view.selected = nil
        end
        break
      end
    end
  elseif id == "setpos" then
    local i = ui.choose("This computer's position", { "Type it in (X Y Z, from F3)", "Use GPS", "Dimension: " .. map.dimName(mc().dim) })
    if i == 1 then
      local d = map.me and (map.me.x .. " " .. map.me.y .. " " .. map.me.z) or ""
      local x, y, z = readCoords("Position", "This computer's coordinates (press F3 in-game to see yours):", d)
      if x then map.setHome(x, y, z); followMe = true; centreOnMe() end
    elseif i == 2 then
      map.clearHome()
      hollow.notify("Asking GPS for this computer's position...")
    elseif i == 3 then
      local dims = { "minecraft:overworld", "minecraft:the_nether", "minecraft:the_end" }
      local j = ui.choose("Which dimension is this computer in?", { "Overworld", "Nether", "End", "Other (type it)" })
      if j and j <= 3 then mc().dim = dims[j]
      elseif j == 4 then
        local d = ui.prompt("Dimension", "Its id, like eclipsegate:moonlit_hollow", mc().dim)
        if d and d ~= "" then mc().dim = d end
      end
      hollow.saveConfig()
    end
  end
end

centreOnMe()
-- start close enough in to see the land
if hollow.terrain and hollow.terrain.known() then view.scale = math.min(view.scale, 4) end
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "file_transfer" then
    local ok, files = pcall(function() return a.getFiles() end)
    for _, f in ipairs(ok and files or {}) do
      local text = f.readAll()
      pcall(f.close)
      importText(text)
    end
    draw()
  elseif e == "hollow_map" then
    if followMe then centreOnMe() end
    draw()
  elseif e == "mouse_click" then
    drag = nil
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      local hit
      for _, l in ipairs(listHits) do if ui.hit(l, x, y) then hit = l.marker end end
      for _, d in ipairs(drawn) do if d.x == x and d.y == y then hit = d.marker end end
      if hit then
        view.selected = hit.name
        if listHits[1] and x >= listHits[1].x and (not hit.dim or hit.dim == mc().dim) then
          followMe = false
          view.cx, view.cz = hit.x, hit.z
        end
      elseif ui.hit(area, x, y) then
        view.selected = nil
        picked = { render.toWorld(view, area.x, area.y, area.w, area.h, x, y) }
        drag = { x = x, y = y, cx = view.cx, cz = view.cz }
      end
    end
    draw()
    if picked and not view.selected then
      local w, h = term.getSize()
      ui.text(2, h, ui.trunc("Spot: " .. picked[1] .. ", " .. picked[2] .. "  (+ Waypoint uses it)", w - 2), theme.moon, theme.panel)
    end
  elseif e == "mouse_drag" and drag then
    followMe = false
    view.cx = drag.cx - (x - drag.x) * view.scale
    view.cz = drag.cz - (y - drag.y) * view.scale * 1.5
    picked = nil
    draw()
  elseif e == "mouse_up" then
    drag = nil
  elseif e == "mouse_scroll" then
    zoom(a)
    draw()
  elseif e == "key" then
    local step = view.scale * 4
    if a == keys.left then view.cx = view.cx - step; followMe = false
    elseif a == keys.right then view.cx = view.cx + step; followMe = false
    elseif a == keys.up then view.cz = view.cz - step * 1.5; followMe = false
    elseif a == keys.down then view.cz = view.cz + step * 1.5; followMe = false
    elseif a == keys.equals or a == keys.numPadAdd then zoom(-1)
    elseif a == keys.minus or a == keys.numPadSubtract then zoom(1) end
    draw()
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/messages.lua", data = [[
-- HollowOS Messages: send notes to other HollowOS users on your network, with receipts.
-- Sent: one tick when it reached their computer, two when they've read it.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local net = hollow.net
local box = "inbox"
local scroll = 0
local open = nil -- the message being read
local btns = {}
local rows = {}

if not net then
  ui.clear(theme.bg); ui.header("Messages")
  ui.text(2, 3, "The network service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local function who(m) return tostring(m.user or m.label or ("#" .. tostring(m.fromId))) end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Messages", net.unread > 0 and (net.unread .. " new") or "")
  rows = {}
  if open then
    local m = open
    ui.text(2, 3, ui.trunc((box == "inbox" and ("From " .. who(m)) or ("To " .. (m.toLabel or (m.to and ("#" .. m.to) or "everyone")))), w - 2), theme.moon, theme.bg)
    ui.text(2, 4, ui.trunc((m.time or "") .. "  day " .. tostring(m.day or "?"), w - 2), theme.dim, theme.bg)
    for i, l in ipairs(ui.wrap(m.text or "", w - 3)) do
      if 5 + i < h then ui.text(2, 5 + i, l, theme.text, theme.bg) end
    end
    ui.fill(1, h, w, 1, theme.panel)
    local items = { { id = "back", label = "Back" } }
    if box == "inbox" then items[#items + 1] = { id = "reply", label = "Reply", bg = theme.bar, fg = theme.text } end
    btns = ui.buttonRow(2, h, items, w)
    return
  end
  -- tabs
  ui.fill(1, 2, w, 1, theme.panel)
  local t1 = " Inbox" .. (net.unread > 0 and (" " .. net.unread) or "") .. " "
  local t2 = " Sent "
  ui.text(2, 2, t1, box == "inbox" and theme.onAccent or theme.text, box == "inbox" and theme.accent or theme.panel)
  ui.text(3 + #t1, 2, t2, box == "sent" and theme.onAccent or theme.text, box == "sent" and theme.accent or theme.panel)
  local tabs = { { id = "tab_inbox", x = 2, y = 2, w = #t1, h = 1 }, { id = "tab_sent", x = 3 + #t1, y = 2, w = #t2, h = 1 } }
  local list = box == "inbox" and net.inbox or net.outbox
  if not net.ready() then
    for i, l in ipairs(ui.wrap("Set a network code first (Network app, or Alerts > Share), the same on every computer you want to message.", w - 3)) do
      ui.text(2, 3 + i, l, theme.dim, theme.bg)
    end
  elseif #list == 0 then
    ui.text(2, 4, box == "inbox" and "No messages yet." or "Nothing sent yet.", theme.dim, theme.bg)
  end
  local per = h - 4
  scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
  for i = 1, per do
    local m = list[i + scroll]
    if not m then break end
    local y = 3 + i
    local unread = box == "inbox" and not m.read
    local mark = ""
    if box == "sent" then mark = (m.state == "read" and "\251\251") or (m.state == "delivered" and "\251 ") or (m.state == "not sent" and "! " or "  ") end
    local head = box == "inbox" and who(m) or (m.toLabel or (m.to and ("#" .. m.to) or "everyone"))
    local right = (m.time or "")
    ui.text(2, y, unread and "\7" or " ", theme.moon, theme.bg)
    ui.text(3, y, ui.trunc(head, 12), unread and theme.text or theme.dim, theme.bg)
    ui.text(16, y, ui.trunc(m.text or "", w - 16 - #right - 4), unread and theme.text or theme.dim, theme.bg)
    if mark ~= "" then ui.text(w - #right - 3, y, mark, m.state == "read" and theme.ok or (m.state == "not sent" and theme.err or theme.dim), theme.bg) end
    ui.text(w - #right, y, right, theme.dim, theme.bg)
    rows[#rows + 1] = { m = m, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  btns = ui.buttonRow(2, h, { { id = "new", label = "New message" },
    { id = "clear", label = "Clear " .. box, bg = theme.bar, fg = theme.text } }, w)
  for _, t in ipairs(tabs) do btns[t.id] = t end
end

local function compose(toId)
  if not net.ready() then ui.alert("Messages", "Set a network code first (Network app)."); return end
  if not toId then
    local peers = net.list()
    local opts, ids = { "Everyone" }, { false }
    for _, p in ipairs(peers) do
      opts[#opts + 1] = (p.user or "?") .. " on " .. p.label .. (p.online and "" or " (offline)")
      ids[#ids + 1] = p.id
    end
    local i = ui.choose("Send to", opts)
    if not i then return end
    toId = ids[i]
  end
  local text = ui.prompt("New message", nil, "")
  if not text or text == "" then return end
  local p = toId and net.peers[toId]
  local m = net.message(toId or nil, text, p and ((p.user or "?") .. " on " .. p.label) or (toId and ("#" .. toId) or "everyone"))
  hollow.notify(m.state == "not sent" and "Not sent: no modem or network code" or "Sent", 3)
end

local function act(id)
  if id == "tab_inbox" then box = "inbox"; scroll = 0
  elseif id == "tab_sent" then box = "sent"; scroll = 0
  elseif id == "new" then compose()
  elseif id == "clear" then
    if ui.confirm("Clear", "Delete everything in " .. box .. "?", "Clear", true) then net.deleteAll(box == "inbox" and "inbox" or "outbox") end
  elseif id == "back" then open = nil
  elseif id == "reply" and open then
    local to = open.fromId
    open = nil
    compose(to)
  end
end

net.markRead()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_messages" or e == "term_resize" then
    if box == "inbox" and not open then net.markRead() end
    draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    elseif not open then
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then open = r.m end end
    end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  end
end
]] },
  { path = "hollow/apps/miner.lua", data = [[
-- HollowOS Digital Miner: Mekanism Digital Miners. Running or not, blocks left to mine, the area it
-- mines, power; start, stop, reset, and change its radius, height range and silk touch.
local ui, theme = hollow.ui, hollow.theme
local mk = hollow.mek
local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end

dofile(hollow.root .. "/lib/devview.lua")(hollow)({
  title = "Digital Miner", event = "hollow_mek",
  empty = "No Digital Miners yet. Connect one to this computer: touching it, or through wired modems (right-click each modem so it turns red).",
  list = function() return mk and mk.miners or {} end,
  status = function(m)
    if m.running then return "MINING", colors.black, colors.lime end
    if m.toMine == 0 and m.state and tostring(m.state):upper():find("FINISH") then return "FINISHED", colors.black, colors.lightBlue end
    return "STOPPED", theme.text, theme.panel
  end,
  rows = function(m)
    local r = {
      { "Blocks left", tostring(m.toMine), nil },
      { "Power", pct(m.energy), m.energy, m.energy < 0.1 and theme.err or colors.yellow },
    }
    if m.usage then r[#r + 1] = { "Uses", math.floor(m.usage + 0.5) .. " FE/t", nil } end
    if m.radius then r[#r + 1] = { "Radius", m.radius .. " blocks (" .. (m.radius * 2 + 1) .. " wide)", nil } end
    if m.minY and m.maxY then r[#r + 1] = { "Height", "Y " .. m.minY .. " to " .. m.maxY, nil } end
    if m.silk ~= nil then r[#r + 1] = { "Silk touch", m.silk and "on" or "off", nil } end
    if m.state then r[#r + 1] = { "State", (tostring(m.state):lower():gsub("_", " ")), nil } end
    if not m.running and m.toMine == 0 then
      r[#r + 1] = { "" }
      r[#r + 1] = { text = "Nothing left to mine with its filters. Reset it to search again, or change its area or filters." }
    end
    return r
  end,
  buttons = function(m)
    local b = {}
    if m.running then b[#b + 1] = { id = "stop", label = "Stop", bg = theme.err, fg = colors.white }
    else b[#b + 1] = { id = "start", label = "Start", bg = theme.ok, fg = colors.black } end
    b[#b + 1] = { id = "reset", label = "Reset", bg = theme.bg, fg = theme.text }
    b[#b + 1] = { id = "area", label = "Area", bg = theme.bg, fg = theme.text }
    return b
  end,
  act = function(id, m)
    local function try(method, ...)
      local ok, err = mk.minerDo(m, method, ...)
      if not ok then ui.alert(m.label, "Couldn't do that: " .. tostring(err)) end
      return ok
    end
    if id == "start" then try("start")
    elseif id == "stop" then try("stop")
    elseif id == "reset" then
      if ui.confirm("Reset", "Stop " .. m.label .. " and search its area again?", "Reset") then try("reset") end
    elseif id == "area" then
      while true do
        local i = ui.choose(m.label, {
          "Radius: " .. tostring(m.radius),
          "Lowest Y: " .. tostring(m.minY),
          "Highest Y: " .. tostring(m.maxY),
          "Silk touch: " .. (m.silk and "on" or "off"),
        })
        if not i then return end
        if m.running then ui.alert(m.label, "Stop it first: the area can't change while it's mining."); return end
        if i == 4 then
          if try("setSilkTouch", not m.silk) then m.silk = not m.silk end
        else
          local what = ({ "Radius (blocks around the miner)", "Lowest Y to mine", "Highest Y to mine" })[i]
          local cur = ({ m.radius, m.minY, m.maxY })[i]
          local v = tonumber(ui.prompt(m.label, what .. ":", tostring(cur or "")) or "")
          if v then
            local method = ({ "setRadius", "setMinY", "setMaxY" })[i]
            if try(method, math.floor(v)) then
              if i == 1 then m.radius = math.floor(v) elseif i == 2 then m.minY = math.floor(v) else m.maxY = math.floor(v) end
            end
          end
        end
      end
    end
  end,
  rename = function(m, n) mk.rename(m.name, n) end,
}, ...)
]] },
  { path = "hollow/apps/monitors.lua", data = [[
-- HollowOS Monitors: pick what each attached monitor shows.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local mb = hollow.monitorBoards

local rows, btns = {}, {}

local CHOICES = {
  { id = "none", label = "Nothing" },
  { id = "app", label = "An app (touch to use it)..." },
  { id = "gate", label = "Stargate status" },
  { id = "security", label = "Security status" },
  { id = "storage", label = "Storage (RS)" },
  { id = "fusion", label = "Fusion reactor" },
  { id = "map", label = "Map" },
  { id = "colony", label = "MineColonies" },
  { id = "power", label = "Power" },
  { id = "overview", label = "Base overview" },
  { id = "world", label = "World" },
  { id = "radar", label = "Radar" },
  { id = "quests", label = "Quests" },
  { id = "base", label = "Clock and name" },
  { id = "desktop", label = "HollowOS desktop (touch)" },
}
local LABEL = {}
for _, c in ipairs(CHOICES) do LABEL[c.id] = c.label end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Monitors")
  rows, btns = {}, {}
  if not mb then ui.text(2, 3, "The monitor service isn't running.", theme.err, theme.bg); return end
  local list = mb.list()
  if #list == 0 then
    local lines = ui.wrap("No monitors yet. Place advanced monitors next to the computer, connect them with wired modems (right-click each modem so it turns red), or run HollowOS Display on another computer with a wireless or ender modem and set the same display code.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
  end
  for i, name in ipairs(list) do
    local y = 1 + i * 2
    if y > h - 2 then break end
    local info = mb.info(name)
    local board = mb.get(name)
    ui.fill(1, y, w, 1, theme.panel)
    local label = info.remote and ("\26 " .. info.label) or info.label
    ui.text(2, y, ui.trunc(label, math.floor(w / 2) - 2), info.online and theme.text or theme.dim, theme.panel)
    local app = mb.appOf and mb.appOf(board)
    local v = app and ("App: " .. app.name) or LABEL[board] or board
    if not info.colour then v = "needs an advanced monitor"
    elseif not info.online then v = "offline" end
    v = ui.trunc(v, math.floor(w / 2) - 1)
    ui.text(w - #v - 1, y, v, board == "desktop" and theme.accent or theme.moon, theme.panel)
    rows[i] = { x = 1, y = y, w = w, h = 1, name = name, colour = info.colour, remote = info.remote, label = info.label }
  end
  if cfg.display ~= hollow.display then
    ui.text(2, h - 1, ui.trunc("Restart to move the desktop.", w - 2), theme.warn, theme.bg)
  end
  btns = ui.buttonRow(2, h, {
    { id = "identify", label = "Identify", bg = theme.panel, fg = theme.text },
    { id = "code", label = cfg.displayCode and "Display code" or "Set display code", bg = theme.panel, fg = theme.text },
    { id = "saver", label = "Saver: " .. (cfg.monitorSaver and (cfg.monitorSaver .. "m") or "off"), bg = theme.panel, fg = theme.text },
    { id = "screen", label = "Desktop here", bg = theme.panel, fg = theme.text },
  }, w)
end

local function choose(row)
  if not row.colour then
    ui.alert("Monitor", "Status boards need an advanced (gold) monitor.")
    return
  end
  local choices = {}
  for _, c in ipairs(CHOICES) do
    if not (row.remote and c.id == "desktop") then choices[#choices + 1] = c end
  end
  local opts = {}
  for i, c in ipairs(choices) do opts[i] = c.label end
  local i = ui.choose(row.label or row.name, opts)
  if not i then return end
  local id = choices[i].id
  if id == "app" then
    -- every app, including ones added in later versions
    local list, names = {}, {}
    for _, a in ipairs(hollow.apps) do
      if a.id ~= "monitors" then list[#list + 1] = a; names[#names + 1] = a.name end
    end
    local k = ui.choose("Show which app on " .. (row.label or row.name) .. "?", names)
    if not k then return end
    id = "app:" .. list[k].id
    local open = { settings = true, terminal = true, lua = true, security = true, automation = true, files = true, editor = true, redstone = true, turtles = true }
    if open[list[k].id] and not ui.confirm("Anyone can use it",
      "Anyone at that monitor can use " .. list[k].name .. ", without a password. Show it anyway?", "Show it") then return end
  end
  if id == "desktop" then
    if not ui.confirm("Desktop on monitor",
      "Show HollowOS on " .. row.name .. " after a restart? Touch the monitor to use it; type on the computer.", "Yes") then return end
  end
  mb.set(row.name, id)
  if id == "desktop" or cfg.display ~= hollow.display then
    if ui.confirm("Restart", "Restart now to move the desktop?", "Restart") then os.reboot() end
  end
end

draw()
local timer = os.startTimer(2)
while true do
  local e, a, x, y = os.pullEvent()
  if e == "timer" and a == timer then
    draw()
    timer = os.startTimer(2)
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "saver" then
      local opts = { "Off", "After 2 minutes", "After 5 minutes", "After 10 minutes", "After 30 minutes" }
      local vals = { false, 2, 5, 10, 30 }
      local i = ui.choose("Screensaver: stars and the time when nobody has touched a board for a while (it wakes for alerts)", opts)
      if i then cfg.monitorSaver = vals[i] or nil; hollow.saveConfig() end
    elseif id == "identify" then mb.identify(); hollow.notify("Names shown on each monitor")
    elseif id == "code" then
      local code = ui.prompt("Display code",
        "Remote displays (HollowOS Display on another computer) must use this code. Empty turns them off.",
        "", "\7")
      if code then mb.setCode(code); hollow.notify(code == "" and "Remote displays off" or "Display code set") end
    elseif id == "screen" then
      if cfg.display then
        cfg.display = nil
        hollow.saveConfig()
        if ui.confirm("Restart", "Restart now to move the desktop back to the computer?", "Restart") then os.reboot() end
      end
    else
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then choose(r) end end
    end
    draw()
  elseif e == "peripheral" or e == "peripheral_detach" or e == "hollow_monitors" or e == "term_resize" then
    draw()
  end
end
]] },
  { path = "hollow/apps/network.lua", data = [[
-- HollowOS Network: every HollowOS computer, pocket and display on your network code.
-- Update, restart or restyle one or all of them from here.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local net = hollow.net
local sel, scroll = nil, 0
local rows, btns = {}, {}

if not net then
  ui.clear(theme.bg); ui.header("Network")
  ui.text(2, 3, "The network service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local function ago(s)
  s = math.floor(s)
  if s < 60 then return s .. "s" end
  return math.floor(s / 60) .. "m"
end

local function setCode()
  local v = ui.prompt("Network code", "Every computer with the same code is on your network (it's the same as the Share code in Alerts). Pick something other players won't guess:", cfg.share.code or "")
  if v and v ~= "" then
    cfg.share.code = v
    hollow.saveConfig()
    net.refresh()
  end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local list = net.list()
  local online = 0
  for _, p in ipairs(list) do if p.online then online = online + 1 end end
  ui.header("Network", net.ready() and (online .. " online") or "not set up")
  rows = {}
  if not net.ready() then
    local lines = ui.wrap("Give every HollowOS computer (and pocket) the same network code, and they'll show up here. They need a modem: wireless or ender modems for distance, or cables.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "code", label = "Set network code" } }, w)
    return
  end
  -- this computer first
  ui.fill(1, 3, w, 1, theme.panel)
  local mine = (os.getComputerLabel() or ("Computer #" .. os.getComputerID())) .. " (this one)"
  ui.text(2, 3, ui.trunc(mine, w - 14), theme.moon, theme.panel)
  local v = hollow.version
  ui.text(w - #v, 3, v, theme.dim, theme.panel)
  if #list == 0 then
    local lines = ui.wrap(net.hasModem() and "No other computers yet. Set the same network code on them (Network or Alerts > Share)." or "No modem on this computer. Attach a wireless or ender modem.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 4 + i, l, theme.dim, theme.bg) end
  end
  local per = h - 6
  scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
  for i = 1, per do
    local p = list[i + scroll]
    if not p then break end
    local y = 4 + i
    local on = sel == p.id
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, w, 1, bg)
    ui.text(2, y, p.online and "\7" or "\7", p.online and (p.locked and theme.err or theme.ok) or theme.dim, bg)
    local kind = p.pocket and "pocket" or (p.edition and p.edition:find("Display") and "display" or "")
    local right = (p.version or "?") .. "  " .. (p.online and ago(os.clock() - p.seen) or "offline")
    local left = p.label .. (p.user and ("  " .. p.user) or "") .. (kind ~= "" and ("  " .. kind) or "") .. (p.locked and "  LOCKDOWN" or "")
    ui.text(4, y, ui.trunc(left, w - #right - 6), on and theme.onAccent or theme.text, bg)
    ui.text(w - #right, y, right, on and theme.onAccent or theme.dim, bg)
    rows[#rows + 1] = { id = p.id, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {}
  if sel and net.peers[sel] then
    items[#items + 1] = { id = "update1", label = "Update" }
    items[#items + 1] = { id = "restart1", label = "Restart", bg = theme.bar, fg = theme.warn }
    items[#items + 1] = { id = "msg1", label = "Message", bg = theme.bar, fg = theme.text }
    items[#items + 1] = { id = "style1", label = "Copy my look", bg = theme.bar, fg = theme.text }
  else
    items[#items + 1] = { id = "updateall", label = "Update all" }
    items[#items + 1] = { id = "styleall", label = "Copy my look to all", bg = theme.bar, fg = theme.text }
    items[#items + 1] = { id = "more", label = "More", bg = theme.bar, fg = theme.text }
  end
  btns = ui.buttonRow(2, h, items, w)
end

local function myStyle()
  return { scheme = theme.schemeId, accent = theme.accentId, layout = cfg.layout == "classic" and "classic" or "windows" }
end

local function act(id)
  local p = sel and net.peers[sel]
  if id == "code" then setCode()
  elseif id == "update1" and p then
    net.command(p.id, "update"); hollow.notify("Asked " .. p.label .. " to update", 3)
  elseif id == "restart1" and p then
    if ui.confirm("Restart", "Restart " .. p.label .. "?", "Restart", true) then net.command(p.id, "restart") end
  elseif id == "msg1" and p then
    local t = ui.prompt("Message " .. (p.user or p.label), nil, "")
    if t and t ~= "" then net.message(p.id, t, (p.user or "?") .. " on " .. p.label); hollow.notify("Sent to " .. p.label, 3) end
  elseif id == "style1" and p then
    net.command(p.id, "style", myStyle()); hollow.notify("Sent your colours and layout to " .. p.label, 3)
  elseif id == "updateall" then
    if ui.confirm("Update all", "Ask every computer on the network to check for an update and install it?", "Update all") then
      net.command(nil, "update"); hollow.notify("Asked every computer to update", 3)
    end
  elseif id == "styleall" then
    if ui.confirm("Copy my look", "Give every computer on the network this computer's colours, accent and layout?", "Copy") then
      net.command(nil, "style", myStyle())
    end
  elseif id == "more" then
    local i = ui.choose("Network", {
      "Network code: " .. (cfg.share.code and "set (change)" or "not set"),
      "Remote control of this computer: " .. (cfg.share.control == false and "off" or "on"),
      "Restart every computer",
      "Look for computers now" })
    if i == 1 then setCode()
    elseif i == 2 then
      cfg.share.control = (cfg.share.control == false) and nil or false
      hollow.saveConfig()
      hollow.notify(cfg.share.control == false and "Others can only ask this computer to update" or "Others can update, restart and restyle this computer", 4)
    elseif i == 3 then
      if ui.confirm("Restart all", "Restart every other computer on the network?", "Restart all", true) then net.command(nil, "restart") end
    elseif i == 4 then net.refresh() end
  end
end

draw()
local timer = os.startTimer(5)
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_network" or e == "term_resize" then draw()
  elseif e == "timer" and a == timer then draw(); timer = os.startTimer(5)
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      local hit = nil
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then hit = r.id end end
      sel = (hit and hit ~= sel) and hit or nil
    end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  end
end
]] },
  { path = "hollow/apps/notes.lua", data = [[
-- HollowOS Notes: quick notes (coordinates, gate addresses, to-dos), kept in /hollow/data/notes
-- so they go into backups too.
local ui, theme = hollow.ui, hollow.theme
local DIR = "/hollow/data/notes"
if not fs.exists(DIR) then fs.makeDir(DIR) end

local notes, sel, scroll, view = {}, nil, 0, 0
local rows, btns = {}, {}

local function load()
  notes = {}
  for _, f in ipairs(fs.list(DIR)) do
    local p = fs.combine(DIR, f)
    if not fs.isDir(p) then
      local h = fs.open(p, "r"); local text = h and h.readAll() or ""; if h then h.close() end
      notes[#notes + 1] = { file = p, title = f:gsub("%.txt$", ""), text = text }
    end
  end
  table.sort(notes, function(a, b) return a.title:lower() < b.title:lower() end)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Notes", #notes .. " note" .. (#notes == 1 and "" or "s"))
  rows = {}
  local listW = (w >= 40) and math.floor(w * 0.35) or w
  local per = h - 3
  if #notes == 0 then
    for i, l in ipairs(ui.wrap("No notes yet. Press New to write one: gate addresses, coordinates, things to build.", listW - 2)) do
      ui.text(2, 2 + i, l, theme.dim, theme.bg)
    end
  end
  scroll = math.max(0, math.min(scroll, math.max(0, #notes - per)))
  for i = 1, per do
    local idx = i + scroll
    local n = notes[idx]
    if not n then break end
    local y = 2 + i
    local on = idx == sel
    ui.fill(1, y, listW, 1, on and theme.accent or theme.bg)
    ui.text(2, y, ui.trunc(n.title, listW - 2), on and theme.onAccent or theme.text, on and theme.accent or theme.bg)
    rows[#rows + 1] = { idx = idx, x = 1, y = y, w = listW, h = 1 }
  end
  -- the selected note's text, on the right (wide screens) or instead of the list (narrow)
  local n = sel and notes[sel]
  if n and listW < w then
    ui.fill(listW + 1, 2, 1, h - 2, theme.panel)
    local lines = ui.wrap(n.text ~= "" and n.text or "(empty)", w - listW - 3)
    view = math.max(0, math.min(view, math.max(0, #lines - (h - 3))))
    for i = 1, h - 3 do
      local l = lines[i + view]
      if not l then break end
      ui.text(listW + 3, 2 + i, l, n.text ~= "" and theme.text or theme.dim, theme.bg)
    end
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = { { id = "new", label = "New" } }
  if n then
    items[#items + 1] = { id = "edit", label = "Edit", bg = theme.bar, fg = theme.text }
    items[#items + 1] = { id = "rename", label = "Rename", bg = theme.bar, fg = theme.text }
    items[#items + 1] = { id = "delete", label = "Delete", bg = theme.bar, fg = theme.err }
  end
  btns = ui.buttonRow(2, h, items, w)
end

local function safeName(t)
  t = t:gsub("[^%w%s%-_%.']", ""):gsub("^%s+", ""):gsub("%s+$", "")
  return t ~= "" and t or nil
end

local function act(id)
  local n = sel and notes[sel]
  if id == "new" then
    local t = ui.prompt("New note", "Title:", "")
    t = t and safeName(t)
    if not t then return end
    local p = fs.combine(DIR, t .. ".txt")
    if not fs.exists(p) then local f = fs.open(p, "w"); f.close() end
    hollow.open("editor", p)
  elseif id == "edit" and n then
    hollow.open("editor", n.file)
  elseif id == "rename" and n then
    local t = ui.prompt("Rename", "New title:", n.title)
    t = t and safeName(t)
    if not t or t == n.title then return end
    local p = fs.combine(DIR, t .. ".txt")
    if fs.exists(p) then ui.alert("Rename", "There's already a note called " .. t .. "."); return end
    fs.move(n.file, p)
  elseif id == "delete" and n then
    if ui.confirm("Delete", "Delete the note " .. n.title .. "?", "Delete", true) then fs.delete(n.file); sel = nil end
  end
  load()
end

load()
draw()
local refresh = os.startTimer(2) -- pick up edits made in the Editor tab
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then sel = r.idx; view = 0 end end
    end
    draw()
  elseif e == "mouse_scroll" then
    local w = term.getSize()
    local listW = (w >= 40) and math.floor(w * 0.35) or w
    if x > listW then view = math.max(0, view + a) else scroll = math.max(0, scroll + a) end
    draw()
  elseif e == "timer" and a == refresh then
    local title = sel and notes[sel] and notes[sel].title
    load()
    if title then for i, n in ipairs(notes) do if n.title == title then sel = i end end end
    draw()
    refresh = os.startTimer(2)
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/power.lua", data = [[
-- HollowOS Power: every battery, cell and induction matrix the computer can see.
local ui, theme = hollow.ui, hollow.theme
local pw = hollow.power
local scroll = 0
local view = "devices" -- or "graph"
local btns = {}

local function fe(n)
  n = n or 0
  local a = math.abs(n)
  if a >= 1e12 then return string.format("%.2fT", n / 1e12) end
  if a >= 1e9 then return string.format("%.2fG", n / 1e9) end
  if a >= 1e6 then return string.format("%.2fM", n / 1e6) end
  if a >= 1e3 then return string.format("%.1fk", n / 1e3) end
  return tostring(math.floor(n + 0.5))
end

local function dur(s)
  if not s then return nil end
  s = math.floor(s)
  local f = math.floor
  if s >= 86400 then return string.format("%dd %dh", f(s / 86400), f(s % 86400 / 3600)) end
  if s >= 3600 then return string.format("%dh %02dm", f(s / 3600), f(s % 3600 / 60)) end
  return string.format("%dm %02ds", f(s / 60), s % 60)
end

local function bar(x, y, w, frac, colour)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, colour)
end

local function colourFor(frac)
  if frac < 0.15 then return theme.err elseif frac < 0.4 then return colors.yellow end
  return theme.ok
end

-- the last hour: stored % on top, in/out rate underneath
local function drawGraph(w, h)
  local hist = pw.history or {}
  local top, gh = 3, math.max(3, math.floor((h - 5) / 2))
  ui.text(2, top - 1, "Stored, last hour", theme.dim, theme.bg)
  local cols = w - 2
  local function sample(i)
    if #hist == 0 then return nil end
    local k = #hist - cols + i
    return hist[k]
  end
  for i = 1, cols do
    local s = sample(i)
    if s then
      local f = s.capacity > 0 and s.stored / s.capacity or 0
      local n = math.floor(f * gh + 0.5)
      ui.fill(1 + i, top + gh - n, 1, n, colourFor(f))
    end
  end
  -- the rate: above the middle line charging, below it draining
  local rt = top + gh + 2
  local rh = math.max(2, h - rt - 1)
  local mid = rt + math.floor(rh / 2)
  ui.text(2, rt - 1, "In / out (FE/t)", theme.dim, theme.bg)
  local peak = 1
  for _, s in ipairs(hist) do peak = math.max(peak, math.abs(s.rate or 0)) end
  ui.fill(2, mid, cols, 1, theme.panel)
  for i = 1, cols do
    local s = sample(i)
    if s and s.rate then
      local n = math.floor(math.abs(s.rate) / peak * (rh / 2) + 0.5)
      if s.rate > 0 and n > 0 then ui.fill(1 + i, mid - n, 1, n, theme.ok)
      elseif s.rate < 0 and n > 0 then ui.fill(1 + i, mid + 1, 1, n, theme.err) end
    end
  end
  local pk = "peak " .. fe(peak)
  ui.text(w - #pk, rt - 1, pk, theme.dim, theme.bg)
  if #hist < 2 then ui.text(2, top + 1, "Collecting: a reading every 10 seconds.", theme.dim, theme.bg) end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns = {}
  local function buttons()
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "view", label = view == "graph" and "Storages" or "Graph (1 hour)" } }, w)
  end
  ui.header("Power", #pw.devices .. " storage" .. (#pw.devices == 1 and "" or "s"))
  if #pw.devices == 0 then
    local lines = ui.wrap("No energy storage found. Connect batteries, energy cells or a Mekanism induction matrix port to this computer: touching it, or through wired modems (right-click each modem so it turns red). Any block that stores Forge Energy works.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    return
  end
  -- totals
  local frac = pw.capacity > 0 and pw.stored / pw.capacity or 0
  local pct = math.floor(frac * 100 + 0.5) .. "%"
  ui.text(2, 3, "Stored", theme.dim, theme.bg)
  local tot = fe(pw.stored) .. " / " .. fe(pw.capacity) .. " FE"
  ui.text(w - #tot, 3, tot, theme.text, theme.bg)
  bar(2, 4, w - 7, frac, colourFor(frac))
  ui.text(w - #pct, 4, pct, colourFor(frac), theme.bg)
  local rate = (pw.rate >= 0 and "+" or "") .. fe(pw.rate) .. " FE/t"
  ui.text(2, 5, rate, pw.rate > 0.5 and theme.ok or (pw.rate < -0.5 and theme.err or theme.dim), theme.bg)
  local t, kind = pw.eta()
  if t then
    local s = (kind == "full" and "full in " or "empty in ") .. dur(t)
    ui.text(w - #s, 5, s, kind == "full" and theme.ok or theme.err, theme.bg)
  end
  if view == "graph" then
    ui.clear(theme.bg)
    ui.header("Power", math.floor(frac * 100 + 0.5) .. "%  " .. (pw.rate >= 0 and "+" or "") .. fe(pw.rate) .. " FE/t")
    drawGraph(w, h - 1)
    buttons()
    return
  end
  -- each storage
  h = h - 1
  ui.fill(1, 7, w, 1, theme.panel)
  ui.text(2, 7, "Storage", theme.dim, theme.panel)
  local y = 8
  local per = 2
  local rows = math.floor((h - y + 1) / per)
  scroll = math.max(0, math.min(scroll, math.max(0, #pw.devices - rows)))
  for i = 1 + scroll, #pw.devices do
    if y + 1 > h then break end
    local d = pw.devices[i]
    local f = d.capacity > 0 and d.stored / d.capacity or 0
    local r = (d.rate or 0)
    local right = math.floor(f * 100 + 0.5) .. "%  " .. (r >= 0 and "+" or "") .. fe(r) .. "/t"
    ui.text(2, y, ui.trunc(d.label, w - #right - 4), theme.text, theme.bg)
    ui.text(w - #right, y, right, r < -0.5 and theme.err or (r > 0.5 and theme.ok or theme.dim), theme.bg)
    bar(2, y + 1, w - 2, f, colourFor(f))
    y = y + per
  end
  h = h + 1
  buttons()
end

if not pw then
  ui.clear(theme.bg); ui.header("Power")
  ui.text(2, 3, "The power service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_power" or e == "term_resize" then draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif e == "mouse_click" then
    if ui.hitAny(btns, x, y) == "view" then view = view == "graph" and "devices" or "graph"; draw() end
  end
end
]] },
  { path = "hollow/apps/quests.lua", data = [[
-- HollowOS Quests: your modpack's quest book (Ember's Questing) with progress.
-- Item tasks are checked against your storage; tick the rest when you've done them in game.
-- Progress is shared with the other computers on your network.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local qb = dofile("/hollow/lib/questbook.lua")(hollow)
local qc = cfg.quests

local view = "chapters" -- "chapters", "quests" or "quest"
local special = nil      -- instead of a chapter: { title = ..., list = {...} } (Pinned, or search results)
local chapterId = qc.chapter
local quest = nil
local sel, scroll = 1, 0
local rows, btns = {}, {}
local loading = nil

local MARK = { done = "\251", ready = "!", open = "\7", locked = "-" }
local function markCol(s)
  return ({ done = theme.ok, ready = colors.yellow, open = theme.moon, locked = theme.dim })[s]
end

local function bar(x, y, w, f, col)
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * math.max(0, math.min(1, f)) + 0.5), 1, col or theme.ok)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  rows, btns = {}, {}
  local book = qb.index
  if loading then
    ui.header("Quests")
    ui.text(2, 3, loading, theme.dim, theme.bg)
    return
  end
  if not book then
    ui.header("Quests")
    for i, l in ipairs(ui.wrap(qb.err or "No quest book loaded.", w - 3)) do ui.text(2, 2 + i, l, theme.err, theme.bg) end
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "reload", label = "Try again" }, { id = "book", label = "Book", bg = theme.bar, fg = theme.text } }, w)
    return
  end

  if view == "chapters" then
    local done, all = qb.total()
    ui.header(book.title or "Quests", done .. "/" .. all)
    bar(2, 2, w - 2, all > 0 and done / all or 0)
    -- the chapter list, with "Pinned" first when anything is pinned
    local entries = {}
    local nPins = 0
    for _ in pairs((qc.pins or {})[qc.url] or {}) do nPins = nPins + 1 end
    if nPins > 0 then entries[1] = { pinned = true, title = "Pinned quests", count = nPins } end
    for _, c in ipairs(book.chapters) do entries[#entries + 1] = c end
    local per = h - 3
    sel = math.max(1, math.min(sel, #entries))
    if sel <= scroll then scroll = sel - 1 elseif sel > scroll + per then scroll = sel - per end
    for i = 1, per do
      local c = entries[i + scroll]
      if not c then break end
      local y = 2 + i
      local on = sel == i + scroll
      local bg = on and theme.accent or theme.bg
      ui.fill(1, y, w, 1, bg)
      if c.pinned then
        ui.text(2, y, "*", colors.yellow, bg)
        ui.text(4, y, c.title, on and theme.onAccent or colors.yellow, bg)
        local r = tostring(c.count)
        ui.text(w - #r, y, r, on and theme.onAccent or theme.dim, bg)
        rows[#rows + 1] = { idx = i + scroll, x = 1, y = y, w = w, h = 1 }
      else
      local d = math.min(c.count or 0, qb.doneCount(c.id))
      local right = d .. "/" .. (c.count or 0)
      local full = d >= (c.count or 0) and (c.count or 0) > 0
      ui.text(2, y, full and "\251" or " ", theme.ok, bg)
      ui.text(4, y, ui.trunc(c.title, w - #right - 15), on and theme.onAccent or theme.text, bg)
      -- a little progress bar per chapter
      local bw = 8
      local bx = w - #right - bw - 1
      if bx > 20 then
        ui.fill(bx, y, bw, 1, on and theme.bar or theme.panel)
        ui.fill(bx, y, math.floor(bw * (c.count > 0 and d / c.count or 0) + 0.5), 1, theme.ok)
      end
      ui.text(w - #right, y, right, on and theme.onAccent or theme.dim, bg)
      rows[#rows + 1] = { idx = i + scroll, x = 1, y = y, w = w, h = 1 }
      end
    end
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "open", label = "Open" }, { id = "search", label = "Search", bg = theme.bar, fg = theme.text }, { id = "import", label = "Import", bg = theme.bar, fg = theme.text },
      { id = "book", label = "Book", bg = theme.bar, fg = theme.text },
      { id = "reload", label = "Refresh", bg = theme.bar, fg = theme.text } }, w)

  elseif view == "quests" then
    local c = special or qb.chapters[chapterId]
    local list = {}
    for _, q in ipairs(special and special.list or c.quests) do
      if not (qc.hideDone and qb.isDone(q.chapter, q.id)) then list[#list + 1] = q end
    end
    if special then ui.header(special.title, #special.list .. (#special.list == 1 and " quest" or " quests"))
    else ui.header(c.title, qb.doneCount(chapterId) .. "/" .. #c.quests) end
    local per = h - 2
    sel = math.max(1, math.min(sel, math.max(1, #list)))
    if sel <= scroll then scroll = sel - 1 elseif sel > scroll + per then scroll = sel - per end
    if #list == 0 then ui.text(2, 3, "Every quest here is done.", theme.ok, theme.bg) end
    for i = 1, per do
      local q = list[i + scroll]
      if not q then break end
      local y = 1 + i
      local on = sel == i + scroll
      local bg = on and theme.accent or theme.bg
      local s = qb.status(q)
      ui.fill(1, y, w, 1, bg)
      ui.text(2, y, MARK[s], markCol(s), bg)
      local tag = (s == "ready" and "ready") or (q.optional and "optional") or ""
      if special and qb.index then
        for _, ic in ipairs(qb.index.chapters) do if ic.id == q.chapter then tag = ui.trunc(ic.title, 16) end end
        if s == "ready" then tag = "ready" end
      end
      if qb.isPinned(q) then ui.text(1, y, "*", colors.yellow, bg) end
      ui.text(4, y, ui.trunc(q.title, w - #tag - 6), (s == "locked" or s == "done") and (on and theme.onAccent or theme.dim) or (on and theme.onAccent or theme.text), bg)
      if #tag > 0 then ui.text(w - #tag, y, tag, s == "ready" and colors.yellow or theme.dim, bg) end
      rows[#rows + 1] = { q = q, idx = i + scroll, x = 1, y = y, w = w, h = 1 }
    end
    ui.fill(1, h, w, 1, theme.panel)
    local items = { { id = "back", label = "Chapters" } }
    if not special then items[#items + 1] = { id = "next", label = "Next quest", bg = theme.bar, fg = theme.text } end
    items[#items + 1] = { id = "hide", label = qc.hideDone and "Show done" or "Hide done", bg = theme.bar, fg = theme.text }
    btns = ui.buttonRow(2, h, items, w)

  elseif view == "quest" and quest then
    local q = quest
    local s = qb.status(q)
    ui.header(q.title, ({ done = "done", ready = "ready to hand in", open = "to do", locked = "locked" })[s])
    local y = 3
    local function line(t, col)
      for _, l in ipairs(ui.wrap(t, w - 3)) do
        if y < h - 1 then ui.text(2, y, l, col or theme.text, theme.bg) end
        y = y + 1
      end
    end
    for _, d in ipairs(q.desc or {}) do if d == "" then y = y + 1 else line(d, theme.text) end end
    y = y + 1
    if y < h - 1 then ui.text(2, y, "Tasks", theme.moon, theme.bg) end
    y = y + 1
    for _, t in ipairs(q.tasks or {}) do
      local txt, ok = qb.task(t)
      local m = ok == true and "\251 " or (ok == false and "- " or "  ")
      line(m .. txt, ok == true and theme.ok or theme.text)
    end
    if #(q.rewards or {}) > 0 and y < h - 2 then
      y = y + 1
      local rw = {}
      for _, r in ipairs(q.rewards) do rw[#rw + 1] = qb.reward(r) end
      line("Rewards: " .. table.concat(rw, ", "), colors.yellow)
    end
    if s == "locked" then
      local need = {}
      local byId = (qb.chapters[q.chapter] or {}).byId or {}
      for _, d in ipairs(q.deps or {}) do if not qb.doneAnywhere(d) then need[#need + 1] = (byId[d] or {}).title or d end end
      if #need > 0 and y < h - 1 then line("Needs: " .. table.concat(need, ", "), theme.dim) end
    end
    ui.fill(1, h, w, 1, theme.panel)
    local items = { { id = "back", label = "Back" } }
    if s == "done" then items[#items + 1] = { id = "undo", label = "Not done", bg = theme.bar, fg = theme.text }
    else items[#items + 1] = { id = "done", label = "Done", bg = theme.ok, fg = colors.black } end
    items[#items + 1] = { id = "pin", label = qb.isPinned(q) and "Unpin" or "Pin", bg = theme.bar, fg = colors.yellow }
    btns = ui.buttonRow(2, h, items, w)
  end
end

local function busy(text)
  loading = text
  draw()
end

local function openChapter(id)
  busy("Opening the chapter...")
  local c = qb.chapter(id)
  loading = nil
  if c then
    chapterId = id
    qc.chapter = id
    hollow.saveConfig()
    view, sel, scroll = "quests", 1, 0
    -- start at the first quest that isn't done
    local list = {}
    for _, q in ipairs(c.quests) do if not (qc.hideDone and qb.isDone(q.chapter, q.id)) then list[#list + 1] = q end end
    for i, q in ipairs(list) do
      local s = qb.status(q)
      if s == "ready" or s == "open" then sel = i; break end
    end
  else
    ui.alert("Quests", qb.err or "Couldn't open that chapter.")
  end
end

-- Bring in what's already done in game, from a copy of the world's embersquesting_progress.dat
local FILE = "embersquesting_progress.dat"
local function importData(data)
  busy("Reading your quest progress...")
  local owners, err = qb.readProgress(data, function() end)
  loading = nil
  if not owners then ui.alert("Import", err); return end
  local pick = owners[1]
  if #owners > 1 then
    local opts = {}
    for i, o in ipairs(owners) do opts[i] = o.owner:sub(1, 8) .. "...  " .. #o.quests .. " quests done" end
    local i = ui.choose("Whose progress? (players and teams, by ID)", opts)
    if not i then return end
    pick = owners[i]
  end
  local new = qb.importDone(pick.quests)
  ui.alert("Import", #pick.quests .. " quests are done in game; " .. new .. " of them were new here. They're shared with your network too.")
end

local function findFile()
  for _, p in ipairs({ "/" .. FILE, "/downloads/" .. FILE, "/hollow/data/" .. FILE }) do
    if fs.exists(p) then return p end
  end
  for _, n in ipairs(fs.list("/")) do
    if n:lower():match("embersquesting.*%.dat$") then return "/" .. n end
  end
end

local function import()
  local p = findFile()
  if p then
    local f = fs.open(p, "rb")
    local data = f.readAll()
    f.close()
    importData(data)
    if ui.confirm("Import", "Delete " .. p .. " now that it's imported? (It's only a copy.)", "Delete") then fs.delete(p) end
    return
  end
  ui.alert("Import", "Copy your world's data/" .. FILE .. " to this computer: drag the file onto this screen while Quests is open, or put it in the computer's folder (world/computercraft/computer/" .. os.getComputerID() .. "/ on the server). Then press Import.")
end

local function act(id)
  if id == "import" then import()
  elseif id == "reload" then busy("Downloading the quest book..."); qb.loadIndex(true); loading = nil
  elseif id == "book" then
    local i = ui.choose("Quest book", { "Chevron Ten (Darkmoon Hollow)", "Another book (web address)" })
    if i == 1 then qb.setBook(qb.DEFAULT)
    elseif i == 2 then
      local u = ui.prompt("Quest book", "The web folder with the book's index.lua (made by HollowOS's tools/questbook.py):", qc.url)
      if not u or u == "" then return end
      qb.setBook(u)
    else return end
    busy("Downloading the quest book..."); qb.loadIndex(true); loading = nil
    view, sel, scroll = "chapters", 1, 0
  elseif id == "open" then
    local nPins = 0
    for _ in pairs((qc.pins or {})[qc.url] or {}) do nPins = nPins + 1 end
    local idx = sel - (nPins > 0 and 1 or 0)
    if nPins > 0 and sel == 1 then
      busy("Opening pinned quests...")
      special = { title = "Pinned quests", list = qb.pinned() }
      loading = nil
      view, sel, scroll = "quests", 1, 0
      return
    end
    special = nil
    local c = qb.index and qb.index.chapters[idx]
    if c then openChapter(c.id) end
  elseif id == "search" then
    local t = ui.prompt("Search quests", "Words in a quest's title or description, or an item (like iron or omnitrix):", "")
    if not t or t == "" then return end
    qb.loadAll(function(i, n) busy("Loading chapters " .. i .. "/" .. n .. "...") end)
    loading = nil
    special = { title = "\"" .. t .. "\"", list = qb.find(t) }
    view, sel, scroll = "quests", 1, 0
    if #special.list == 0 then hollow.notify("No quests mention " .. t, 3) end
  elseif id == "pin" and quest then
    qb.togglePin(quest)
    hollow.notify(qb.isPinned(quest) and "Pinned: you'll get a pop-up when it's ready" or "Unpinned", 3)
  elseif id == "back" then
    if view == "quest" then view = "quests" else view = "chapters"; sel = 1; scroll = 0; special = nil
      for i, c in ipairs(qb.index.chapters) do if c.id == chapterId then sel = i end end
    end
  elseif id == "hide" then qc.hideDone = not qc.hideDone or nil; hollow.saveConfig(); sel = 1; scroll = 0
  elseif id == "next" then
    local nx = qb.next(chapterId, 1)[1]
    if nx then quest = nx; view = "quest" else hollow.notify("Nothing else to do in this chapter right now", 3) end
  elseif id == "done" and quest then
    if qb.status(quest) == "locked" and not ui.confirm("Locked", "This quest's earlier quests aren't ticked yet. Mark it done anyway?", "Done") then return end
    qb.setDone(quest.chapter, quest.id, true)
    hollow.notify("Quest done: " .. quest.title, 3)
    view = "quests"
  elseif id == "undo" and quest then
    qb.setDone(quest.chapter, quest.id, false)
  end
end

busy("Downloading the quest book...")
qb.loadIndex()
loading = nil
draw()
local timer = os.startTimer(10)
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_quests" or e == "term_resize" or e == "hollow_storage" then draw()
  elseif e == "file_transfer" then
    -- a file dragged onto the screen
    local ok, files = pcall(function() return a.getFiles() end)
    for _, f in ipairs(ok and files or {}) do
      local data = f.readAll()
      pcall(f.close)
      importData(data)
    end
    draw()
  elseif e == "timer" and a == timer then timer = os.startTimer(10); draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      for _, r in ipairs(rows) do
        if ui.hit(r, x, y) then
          if view == "chapters" then
            if sel == r.idx then act("open") else sel = r.idx end
          elseif view == "quests" then
            quest = r.q; view = "quest"
            if not special then chapterId = r.q.chapter end
          end
        end
      end
    end
    draw()
  elseif e == "mouse_scroll" then sel = sel + a; draw()
  elseif e == "key" then
    if a == keys.down then sel = sel + 1
    elseif a == keys.up then sel = math.max(1, sel - 1)
    elseif a == keys.enter then
      if view == "chapters" then act("open")
      elseif view == "quests" then
        local list = {}
        for _, q in ipairs(special and special.list or qb.chapters[chapterId].quests) do if not (qc.hideDone and qb.isDone(q.chapter, q.id)) then list[#list + 1] = q end end
        if list[sel] then quest = list[sel]; view = "quest" end
      end
    elseif a == keys.backspace then act("back") end
    draw()
  end
end
]] },
  { path = "hollow/apps/radar.lua", data = [[
-- HollowOS Radar: Create: Radars on a scope. Contacts by type and distance, filters, alerts.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local scope = dofile("/hollow/lib/radarscope.lua")
local rd = hollow.radar
cfg.radar = cfg.radar or {}
local rc = cfg.radar
rc.filter = rc.filter or {}
rc.zoom = rc.zoom or 1

local view = "scope"      -- "scope", "list" or "log"
local NEXT_VIEW = { scope = "list", list = "log", log = "scope" }
local sel = nil           -- selected track id
local scroll = 0
local spots, rows, btns = {}, {}, {}
local firing, fireNames = false, {}

if not rd then
  ui.clear(theme.bg); ui.header("Radar")
  ui.text(2, 3, "The radar service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local DIRS = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
local function dir(b) return DIRS[math.floor(((b or 0) + 22.5) / 45) % 8 + 1] end

local function visible()
  local out = {}
  for _, t in ipairs(rd.list) do
    if rc.filter[t.category] ~= false then out[#out + 1] = t end
  end
  return out
end

local function detail(t, x, y, w)
  if not t then return end
  ui.text(x, y, ui.trunc(t.label, w), scope.COLOURS[t.category] or theme.text, theme.bg)
  ui.text(x, y + 1, ui.trunc(rd.CATEGORY_NAMES[t.category] or t.category, w), theme.dim, theme.bg)
  ui.text(x, y + 2, ui.trunc(math.floor(t.dist) .. " m " .. dir(t.bearing), w), theme.text, theme.bg)
  ui.text(x, y + 3, ui.trunc((t.height >= 0 and "+" or "") .. math.floor(t.height) .. " m high", w), theme.text, theme.bg)
  ui.text(x, y + 4, ui.trunc(string.format("%.1f m/s", t.speed or 0), w), theme.text, theme.bg)
  ui.text(x, y + 5, ui.trunc(math.floor(t.pos.x) .. " " .. math.floor(t.pos.y) .. " " .. math.floor(t.pos.z), w), theme.dim, theme.bg)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local n = #rd.list
  ui.header("Radar", #rd.radars == 0 and "no radar" or (n .. " contact" .. (n == 1 and "" or "s")))
  rows, spots = {}, {}
  if #rd.radars == 0 then
    local lines = ui.wrap("No Create: Radars radar is connected. Put the computer next to a Radar Bearing (with dishes) or a stationary radar, or connect it with a wired modem (right-click the modem so it turns red). This needs a Create: Radars version with ComputerCraft support.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
  elseif view == "scope" then
    local side = w >= 44 and 18 or 0
    local r1 = rd.radars[1]
    local range = (rd.range or 64) / rc.zoom
    spots = scope.draw(1, 2, w - side, h - 2, { tracks = visible(), range = range, sweep = r1 and r1.rotation,
      selected = sel, filter = rc.filter, theme = theme, ui = ui, zone = rc.zone and rc.zone.radius })
    if side > 0 then
      local x = w - side + 2
      local y = 3
      -- radar info
      ui.text(x, y, ui.trunc(#rd.radars .. " radar" .. (#rd.radars == 1 and "" or "s"), side - 2), theme.moon, theme.bg)
      if r1 and r1.dishes then ui.text(x, y + 1, ui.trunc(r1.dishes .. " dishes", side - 2), theme.dim, theme.bg) end
      ui.text(x, y + 2, ui.trunc("range " .. math.floor(rd.range or 0) .. " m", side - 2), theme.dim, theme.bg)
      y = y + 4
      -- what's out there
      for _, c in ipairs({ "PLAYER", "HOSTILE", "MOB", "ANIMAL", "VS2", "PROJECTILE", "CONTRAPTION", "ITEM", "MISC" }) do
        local k = rd.counts[c]
        if k and y < h - 8 then
          ui.text(x, y, scope.LETTERS[c], scope.COLOURS[c], theme.bg)
          ui.text(x + 2, y, ui.trunc(rd.CATEGORY_NAMES[c] .. " " .. k, side - 4), rc.filter[c] == false and theme.dim or theme.text, theme.bg)
          y = y + 1
        end
      end
      local t = sel and rd.tracks[sel]
      if t then detail(t, x, h - 7, side - 2) end
    end
  elseif view == "log" then
    -- everything that came into range, newest first
    local per = h - 3
    local log = rd.log or {}
    scroll = math.max(0, math.min(scroll, math.max(0, #log - per)))
    if #log == 0 then ui.text(2, 3, "Nothing has come into range yet.", theme.dim, theme.bg) end
    for i = 1, per do
      local l = log[i + scroll]
      if not l then break end
      local y = 2 + i
      ui.text(2, y, l.time, theme.dim, theme.bg)
      local tx = 2 + #l.time + 1
      ui.text(tx, y, scope.LETTERS[l.category] or "?", scope.COLOURS[l.category] or theme.text, theme.bg)
      local right = l.dist .. "m " .. l.dir
      ui.text(tx + 2, y, ui.trunc(l.label, w - tx - #right - 3), theme.text, theme.bg)
      ui.text(w - #right, y, right, theme.dim, theme.bg)
    end
  else
    -- list, nearest first
    local list = visible()
    local per = h - 3
    scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
    if #list == 0 then ui.text(2, 3, "Nothing in range.", theme.dim, theme.bg) end
    for i = 1, per do
      local t = list[i + scroll]
      if not t then break end
      local y = 2 + i
      local on = sel == t.id
      local bg = on and theme.accent or theme.bg
      ui.fill(1, y, w, 1, bg)
      ui.text(2, y, scope.LETTERS[t.category] or "?", scope.COLOURS[t.category] or theme.text, bg)
      local right = math.floor(t.dist) .. "m " .. dir(t.bearing) .. "  " .. string.format("%.0f", t.speed) .. "m/s"
      ui.text(4, y, ui.trunc(t.label, w - #right - 6), on and theme.onAccent or theme.text, bg)
      ui.text(w - #right, y, right, on and theme.onAccent or theme.dim, bg)
      rows[#rows + 1] = { id = t.id, x = 1, y = y, w = w, h = 1 }
    end
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "view", label = NEXT_VIEW[view]:sub(1, 1):upper() .. NEXT_VIEW[view]:sub(2) },
    { id = "zoom", label = "x" .. rc.zoom, bg = theme.bar, fg = theme.text },
    { id = "filter", label = "Show", bg = theme.bar, fg = theme.text },
    { id = "alerts", label = "Alerts", bg = theme.bar, fg = theme.text },
    { id = "zone", label = (rc.zone and rc.zone.radius) and ("Zone " .. rc.zone.radius .. "m") or "Zone", bg = theme.bar, fg = (rc.zone and rc.zone.radius) and colors.red or theme.text },
  }
  -- Create: Radars fire controllers (cannons): one button to start and stop them all
  local fire = {}
  for _, wpn in ipairs(rd.weapons()) do if wpn.kind == "fire" then fire[#fire + 1] = wpn.name end end
  if #fire > 0 then
    local ok, on = pcall(peripheral.call, fire[1], "isPowered")
    firing = ok and on or false
    table.insert(items, 2, { id = "fire", label = firing and "CEASE FIRE" or "Fire", bg = firing and theme.err or theme.bar, fg = colors.white })
  end
  fireNames = fire
  btns = ui.buttonRow(2, h, items, w)
end

local CATS = { "PLAYER", "HOSTILE", "MOB", "ANIMAL", "VS2", "PROJECTILE", "CONTRAPTION", "ITEM", "MISC" }
local ALERTABLE = { "PLAYER", "VS2", "PROJECTILE", "CONTRAPTION", "ITEM", "MISC" } -- mobs are only shown, never alerted

local function act(id)
  if id == "fire" then
    if not firing and not ui.confirm("Open fire?", "Every cannon on a fire controller starts firing.", "Fire", true) then return end
    for _, n in ipairs(fireNames) do pcall(peripheral.call, n, firing and "fireOff" or "fireOn") end
  elseif id == "zone" then
    rc.zone = rc.zone or {}
    local i = ui.choose("Perimeter", {
      "Set the distance (" .. (rc.zone.radius and (rc.zone.radius .. " m") or "off") .. ")",
      "Lock down when crossed: " .. (rc.zone.lockdown and "on" or "off"),
      "Turn the perimeter off" })
    if i == 1 then
      local v = tonumber(ui.prompt("Perimeter", "Alert when a player or ship comes closer than this many blocks to the radar:", tostring(rc.zone.radius or 32)) or "")
      if v and v > 0 then rc.zone.radius = math.floor(v) end
    elseif i == 2 then
      if not rc.zone.lockdown and not ui.confirm("Lock down", "Lock the base down (Security) when a player or ship crosses the perimeter?", "Turn on") then return end
      rc.zone.lockdown = not rc.zone.lockdown
    elseif i == 3 then rc.zone.radius = nil end
    hollow.saveConfig()
  elseif id == "view" then view = NEXT_VIEW[view]; scroll = 0
  elseif id == "zoom" then
    rc.zoom = ({ [1] = 2, [2] = 4, [4] = 1 })[rc.zoom] or 1
    hollow.saveConfig()
  elseif id == "filter" or id == "alerts" then
    local tbl = id == "filter" and rc.filter or rc.alerts
    local cats = id == "filter" and CATS or ALERTABLE
    while true do
      local opts = {}
      for i, c in ipairs(cats) do
        local on
        if id == "filter" then on = tbl[c] ~= false else on = tbl[c] == true end
        opts[i] = rd.CATEGORY_NAMES[c] .. ": " .. (on and "on" or "off")
      end
      local i = ui.choose(id == "filter" and "Show on the scope" or "Alert when one appears", opts)
      if not i then break end
      local c = cats[i]
      if id == "filter" then tbl[c] = (tbl[c] == false) and nil or false
      else tbl[c] = not tbl[c] end
      hollow.saveConfig()
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_radar" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      local hit = nil
      for _, s in ipairs(spots) do if math.abs(s.x - x) <= 1 and s.y == y then hit = s.id end end
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then hit = r.id end end
      sel = hit
    end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  end
end
]] },
  { path = "hollow/apps/reactors.lua", data = [[
-- HollowOS Reactors: every fusion reactor, fission reactor and Industrial Turbine in one place.
-- Tap one to open its own app (Fusion, Fission or Turbines).
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local cards, btns = {}, {}
local scroll = 0
local flash = false

local function short(n)
  n = n or 0
  if n >= 1e9 then return string.format("%.2fG", n / 1e9) end
  if n >= 1e6 then return string.format("%.2fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fk", n / 1e3) end
  if n >= 10 then return tostring(math.floor(n + 0.5)) end
  return string.format("%.1f", n)
end
local function kelvin(k)
  if not k then return "?" end
  if k >= 1e9 then return string.format("%.2f GK", k / 1e9) end
  if k >= 1e6 then return string.format("%.0f MK", k / 1e6) end
  return string.format("%d K", math.floor(k))
end
local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end

local function bar(x, y, w, frac, col)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, col)
end

-- Everything to show, as cards: { kind, title, status, fg, bg, lines = { { text, colour } }, bar = { frac, colour }, open }
local function collect()
  local out = {}
  local fr = hollow.fusion
  if fr and fr.name then
    local c = { kind = "fusion", title = "Fusion reactor", open = "fusion", lines = {} }
    if fr.err then
      c.status, c.fg, c.bg = fr.formed == false and "NOT FORMED" or "ERROR", theme.text, theme.panel
      c.lines[1] = { fr.err, theme.dim }
    else
      local caseFrac = (fr.maxCase and fr.maxCase > 0) and fr.case / fr.maxCase or 0
      if fr.ignited and fr.scrammed then c.status, c.fg, c.bg = "SCRAM", colors.white, theme.err
      elseif fr.ignited and caseFrac >= 0.75 then c.status, c.fg, c.bg = "OVERHEATING", colors.white, theme.err
      elseif fr.ignited then c.status, c.fg, c.bg = "IGNITED", colors.black, colors.lightBlue
      elseif fr.scrammed then c.status, c.fg, c.bg = "SCRAMMED", colors.white, colors.orange
      else c.status, c.fg, c.bg = "COLD", theme.text, theme.panel end
      c.lines[1] = { short(fr.production) .. " FE/t   injection " .. fr.injection, fr.production > 0 and theme.ok or theme.text }
      c.lines[2] = { "Plasma " .. kelvin(fr.plasma) .. "   casing " .. kelvin(fr.case), theme.dim }
      c.lines[3] = { "Fuel D " .. pct(fr.deuterium) .. "  T " .. pct(fr.tritium) .. (fr.cooled and ("   water " .. pct(fr.water)) or ""), theme.dim }
      c.bar = { caseFrac, caseFrac >= 0.75 and theme.err or (caseFrac >= 0.5 and colors.orange or theme.ok), "casing" }
      c.output = fr.production
    end
    out[#out + 1] = c
  end
  local fi = hollow.fission
  if fi and fi.name then
    local c = { kind = "fission", title = "Fission reactor", open = "fission", lines = {} }
    if fi.level == "lost" then
      c.status, c.fg, c.bg = "REACTOR LOST", colors.white, theme.err
      c.lines[1] = { "It stopped answering during a meltdown", theme.err }
    elseif fi.err then
      c.status, c.fg, c.bg = "NOT FORMED", theme.text, theme.panel
      c.lines[1] = { fi.err, theme.dim }
    else
      if fi.level == "danger" then
        c.status = "MELTDOWN IMMINENT"
        c.fg, c.bg = flash and theme.err or colors.white, flash and colors.white or theme.err
      elseif fi.active then c.status, c.fg, c.bg = "ACTIVE", colors.black, fi.level == "warn" and colors.orange or colors.lime
      elseif fi.scrammed then c.status, c.fg, c.bg = "SCRAMMED", colors.white, colors.orange
      else c.status, c.fg, c.bg = "OFF", theme.text, theme.panel end
      c.lines[1] = { math.floor(fi.temp) .. " K" .. (math.abs(fi.rise) >= 1 and string.format(" (%s%d K/s)", fi.rise > 0 and "+" or "", math.floor(fi.rise + 0.5)) or "")
        .. "   burn " .. short(fi.actualBurn) .. " mB/t", fi.temp >= 1150 and theme.err or theme.text }
      c.lines[2] = { string.format("Damage %.1f%%   coolant %s   heated %s", fi.damage, pct(fi.coolant), pct(fi.heated)),
        (fi.damage > 0 or fi.coolant < 0.25) and theme.err or theme.dim }
      c.lines[3] = { "Fuel " .. pct(fi.fuel) .. "   waste " .. pct(fi.waste), fi.waste > 0.8 and colors.orange or theme.dim }
      if fi.reasons[1] then table.insert(c.lines, 1, { fi.reasons[1], fi.level == "danger" and theme.err or colors.orange }) end
      c.bar = { fi.temp / 1500, fi.temp >= 1150 and theme.err or (fi.temp >= 900 and colors.orange or theme.ok), "temperature" }
    end
    out[#out + 1] = c
  end
  for _, b in ipairs((hollow.mek and hollow.mek.boilers) or {}) do
    local c = { kind = "boiler", title = b.label, open = "boilers", openArg = b.name, lines = {} }
    if not b.formed then
      c.status, c.fg, c.bg = "NOT FORMED", theme.text, theme.panel
      c.lines[1] = { "Finish building it: the valve can't see a whole boiler", theme.dim }
    else
      if b.boil > 0 and b.water < 0.1 then c.status, c.fg, c.bg = "WATER LOW", colors.white, theme.err
      elseif b.steam > 0.95 then c.status, c.fg, c.bg = "STEAM FULL", colors.white, colors.orange
      elseif b.boil > 0 then c.status, c.fg, c.bg = "BOILING", colors.black, colors.lightBlue
      else c.status, c.fg, c.bg = "IDLE", theme.text, theme.panel end
      c.lines[1] = { short(b.boil) .. " of " .. short(b.maxBoil) .. " mB/t steam   " .. math.floor(b.temp) .. " K", b.boil > 0 and theme.ok or theme.text }
      c.lines[2] = { "Water " .. pct(b.water) .. "   steam " .. pct(b.steam), b.water < 0.1 and theme.err or theme.dim }
      c.bar = { b.maxBoil > 0 and b.boil / b.maxBoil or 0, colors.cyan, "boiling" }
    end
    out[#out + 1] = c
  end
  local tb = hollow.turbines
  for _, t in ipairs(tb and tb.list or {}) do
    local c = { kind = "turbine", title = t.label, turbine = t, lines = {} }
    if not t.formed then
      c.status, c.fg, c.bg = "NOT FORMED", theme.text, theme.panel
      c.lines[1] = { "Finish building it: the valve can't see a whole turbine", theme.dim }
    else
      if t.steam > 0.95 and t.dumping == "IDLE" then c.status, c.fg, c.bg = "STEAM FULL", colors.white, colors.orange
      elseif t.spinning then c.status, c.fg, c.bg = "SPINNING", colors.black, colors.lightBlue
      else c.status, c.fg, c.bg = "IDLE", theme.text, theme.panel end
      c.lines[1] = { short(t.production) .. " FE/t of " .. short(t.maxProduction), t.spinning and theme.ok or theme.text }
      c.lines[2] = { "Steam " .. short(t.flow) .. " of " .. short(t.maxFlow) .. " mB/t   tank " .. pct(t.steam), t.steam > 0.95 and colors.orange or theme.dim }
      c.lines[3] = { "Buffer " .. pct(t.maxEnergy > 0 and t.energy / t.maxEnergy or 0) .. "   " .. (hollow.turbines.DUMPING_NAMES[t.dumping] or t.dumping), theme.dim }
      c.bar = { t.maxFlow > 0 and t.flow / t.maxFlow or 0, colors.cyan, "steam flow" }
      c.output = t.production
    end
    out[#out + 1] = c
  end
  return out
end

local function cardHeight(c) return 2 + #c.lines + (c.bar and 1 or 0) end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  cards, btns = {}, {}
  local list = collect()
  local total = 0
  for _, c in ipairs(list) do total = total + (c.output or 0) end
  ui.header("Reactors", #list > 0 and (short(total) .. " FE/t") or nil)
  if #list == 0 then
    local text = "No reactors or turbines yet. Connect a Fusion Reactor Logic Adapter, a Fission Reactor Logic Adapter, a Turbine Valve or a Boiler Valve to this computer: touching it, or through wired modems (right-click each modem so it turns red)."
    for i, l in ipairs(ui.wrap(text, w - 3)) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    return
  end

  -- the cards, one under another, scrolled
  local top, bottom = 2, h - 1
  local heights, all = {}, 0
  for i, c in ipairs(list) do heights[i] = cardHeight(c); all = all + heights[i] end
  scroll = math.max(0, math.min(scroll, math.max(0, all - (bottom - top + 1))))
  local y = top - scroll
  for i, c in ipairs(list) do
    local ch = heights[i]
    local function at(row) return y + row end
    local function visible(row) return at(row) >= top and at(row) <= bottom end
    -- title row: name on the left, status pill on the right
    if visible(0) then
      ui.fill(1, at(0), w, 1, theme.panel)
      ui.text(2, at(0), ui.trunc(c.title, w - #c.status - 5), theme.text, theme.panel)
      ui.text(w - #c.status - 1, at(0), " " .. c.status .. " ", c.fg, c.bg)
    end
    for k, l in ipairs(c.lines) do
      if visible(k) then ui.text(2, at(k), ui.trunc(l[1], w - 2), l[2], theme.bg) end
    end
    if c.bar and visible(#c.lines + 1) then
      local label = c.bar[3]
      local bw = w - 3 - #label - 1
      if bw >= 6 then
        ui.text(2, at(#c.lines + 1), label, theme.dim, theme.bg)
        bar(3 + #label, at(#c.lines + 1), bw, c.bar[1], c.bar[2])
      else
        bar(2, at(#c.lines + 1), w - 2, c.bar[1], c.bar[2])
      end
    end
    cards[#cards + 1] = { y1 = math.max(top, y), y2 = math.min(bottom, y + ch - 2), card = c }
    y = y + ch
  end

  ui.fill(1, h, w, 1, theme.panel)
  local items = {}
  local anyRunning = (hollow.fission and hollow.fission.active) or (hollow.fusion and hollow.fusion.injection and hollow.fusion.injection > 0)
  if anyRunning then items[#items + 1] = { id = "scramall", label = "SCRAM all", bg = theme.err, fg = colors.white } end
  if all > bottom - top + 1 then
    items[#items + 1] = { id = "up", label = "\30", bg = theme.bg, fg = theme.text }
    items[#items + 1] = { id = "down", label = "\31", bg = theme.bg, fg = theme.text }
  end
  if #items > 0 then btns = ui.buttonRow(2, h, items, w) end
  if w >= 40 then
    local hint = "Tap one for more"
    ui.text(w - #hint, h, hint, theme.dim, theme.panel)
  end
end

local function act(id)
  if id == "up" then scroll = math.max(0, scroll - 3)
  elseif id == "down" then scroll = scroll + 3
  elseif id == "scramall" then
    local danger = hollow.fission and hollow.fission.level == "danger"
    if danger or ui.confirm("SCRAM all", "Shut down the fission reactor and stop the fusion reactor's fuel?", "SCRAM all", true) then
      local who = "SCRAM all, by " .. (cfg.user or "user")
      if hollow.fission and hollow.fission.active then hollow.fission.scram(who) end
      if hollow.fusion and hollow.fusion.injection and hollow.fusion.injection > 0 then hollow.fusion.scram(who) end
    end
  end
end

draw()
local timer = os.startTimer(0.5)
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_fusion" or e == "hollow_fission" or e == "hollow_turbines" or e == "hollow_mek" or e == "term_resize" then draw()
  elseif e == "timer" and a == timer then
    flash = not flash
    if hollow.fission and hollow.fission.level == "danger" then draw() end
    timer = os.startTimer(0.5)
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a * 2); draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id); draw()
    else
      for _, c in ipairs(cards) do
        if y >= c.y1 and y <= c.y2 then
          if c.card.open then hollow.open(c.card.open, c.card.openArg)
          elseif c.card.turbine then hollow.open("turbines", c.card.turbine.name) end
          draw()
          break
        end
      end
    end
  end
end
]] },
  { path = "hollow/apps/redstone.lua", data = [[
-- HollowOS Redstone panel: see inputs and switch outputs on every side.
local ui, theme = hollow.ui, hollow.theme
local rows = {}

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Redstone")
  ui.text(2, 2, "Side", theme.dim, theme.bg)
  ui.text(11, 2, "In", theme.dim, theme.bg)
  ui.text(17, 2, "Output", theme.dim, theme.bg)
  rows = {}
  for i, side in ipairs(redstone.getSides()) do
    local y = 2 + i * 2
    if y > h then break end
    local input = redstone.getAnalogInput(side)
    local out = redstone.getAnalogOutput(side)
    ui.fill(1, y, w, 1, theme.panel)
    ui.text(2, y, side, theme.text, theme.panel)
    ui.text(11, y, input > 0 and ("\7 " .. input) or "\7 0", input > 0 and theme.err or theme.dim, theme.panel)
    local r = {}
    r.toggle = ui.button(17, y, out > 0 and " ON" or "OFF", out > 0 and theme.err or theme.bg, theme.text)
    if w >= 34 then
      r.minus = ui.button(24, y, "-", theme.bg, theme.text)
      ui.text(28, y, string.format("%2d", out), theme.text, theme.panel)
      r.plus = ui.button(31, y, "+", theme.bg, theme.text)
    end
    r.side = side
    rows[#rows + 1] = r
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    for _, r in ipairs(rows) do
      local out = redstone.getAnalogOutput(r.side)
      if ui.hit(r.toggle, x, y) then redstone.setAnalogOutput(r.side, out > 0 and 0 or 15)
      elseif ui.hit(r.minus, x, y) then redstone.setAnalogOutput(r.side, math.max(0, out - 1))
      elseif ui.hit(r.plus, x, y) then redstone.setAnalogOutput(r.side, math.min(15, out + 1)) end
    end
    draw()
  elseif e == "redstone" or e == "term_resize" then
    draw()
  end
end
]] },
  { path = "hollow/apps/security.lua", data = [[
-- HollowOS Security: base lockdown, sensors and alarms over redstone (SecurityCraft-friendly).
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local sec = hollow.security

local PAGES = {
  { id = "status", label = "Status" },
  { id = "sensors", label = "Sensors" },
  { id = "outputs", label = "Outputs" },
  { id = "log", label = "Log" },
  { id = "options", label = "Options" },
}
local page = "status"
local sel, scroll = nil, 0
local tabs, btns, rows = {}, {}, {}

local function sc() return cfg.security end

local function drawTabs(w)
  tabs = {}
  local total = 0
  for _, p in ipairs(PAGES) do total = total + #p.label + 3 end
  local short = total > w
  local x = 1
  for _, p in ipairs(PAGES) do
    local label = short and p.label:sub(1, 3) or p.label
    local on = p.id == page
    local t = " " .. label .. " "
    if x + #t - 1 > w then break end
    ui.text(x, 2, t, on and theme.onAccent or theme.text, on and theme.accent or theme.panel)
    tabs[p.id] = { x = x, y = 2, w = #t, h = 1 }
    x = x + #t + 1
  end
end

local function used(source, side)
  for _, s in ipairs(sc().sensors) do if (s.source or "computer") == source and s.side == side then return "sensor" end end
  for _, o in ipairs(sc().outputs) do if (o.source or "computer") == source and o.side == side then return "output" end end
end

-- Asks for a redstone source and side. Returns source, side or nil.
local function pickPlace()
  local sources = sec.sources()
  local source = "computer"
  if #sources > 1 then
    local opts = {}
    for i, s in ipairs(sources) do opts[i] = s == "computer" and "This computer" or ("Relay " .. s) end
    local i = ui.choose("Where is it wired?", opts)
    if not i then return end
    source = sources[i]
  end
  local sides, opts = {}, {}
  for _, side in ipairs(redstone.getSides()) do
    local u = used(source, side)
    sides[#sides + 1] = side
    opts[#opts + 1] = side .. (u and ("  (" .. u .. ")") or "")
  end
  local i = ui.choose("Which side?", opts)
  if not i then return end
  if used(source, sides[i]) then ui.alert("Side in use", "That side is already used. Remove the old one first."); return end
  return source, sides[i]
end

local pinRow = nil
local function askPassword()
  if not hollow.hasPassword() then return true end
  local pw = ui.prompt("Lift lockdown", "Your HollowOS password:", "", "\7")
  if pw and hollow.checkPassword(pw) then return true end
  if pw then ui.alert("Lift lockdown", "Wrong password. The base stays locked down.") end
  return false
end

-- Pages ----------------------------------------------------------------------

local function drawStatus(w, h)
  local y = 4
  if sec.locked then
    ui.fill(1, y, w, 3, theme.err)
    ui.center(y + 1, "LOCKDOWN", colors.white, theme.err)
    ui.center(y + 3, ui.trunc(sec.reason or "", w - 2), theme.err, theme.bg)
  else
    ui.fill(1, y, w, 3, theme.ok)
    ui.center(y + 1, "SECURE", colors.black, theme.ok)
  end
  btns = ui.buttonRow(2, y + 4, {
    sec.locked and { id = "unlock", label = "Lift lockdown", bg = theme.ok, fg = colors.black }
      or { id = "lock", label = "LOCK DOWN", bg = theme.err, fg = colors.white },
  }, w)
  local yy = y + 6
  ui.text(2, yy, "Sensors", theme.dim, theme.bg)
  yy = yy + 1
  for i, s in ipairs(sc().sensors) do
    if yy > h then break end
    local on = sec.active[i]
    ui.text(2, yy, "\7", on and theme.err or theme.ok, theme.bg)
    ui.text(4, yy, ui.trunc(s.name, w - 14), theme.text, theme.bg)
    local t = on and "TRIPPED" or "clear"
    ui.text(w - #t, yy, t, on and theme.err or theme.dim, theme.bg)
    yy = yy + 1
  end
  if #sc().sensors == 0 then ui.text(2, yy, "None yet. Add them on the Sensors page.", theme.dim, theme.bg) end
end

local function drawList(w, h, list, describe)
  rows = {}
  for i, item in ipairs(list) do
    local y = 3 + i
    if y > h - 1 then break end
    local isSel = sel == i
    local bg = isSel and theme.accent or ((i % 2 == 0) and theme.bg or theme.panel)
    local fg = isSel and theme.onAccent or theme.text
    ui.fill(1, y, w, 1, bg)
    -- the wiring on the right (shortened if it has to be), the name in what's left
    local wire, flags = describe(item, i)
    flags = flags or ""
    local d = ui.trunc(wire, math.max(6, math.floor(w * 0.55) - #flags)) .. flags
    ui.text(2, y, ui.trunc(item.name, math.max(4, w - #d - 4)), fg, bg)
    ui.text(w - #d, y, d, isSel and fg or theme.dim, bg)
    rows[i] = { x = 1, y = y, w = w, h = 1 }
  end
end

local function drawSensors(w, h)
  if #sc().sensors == 0 then
    local lines = ui.wrap("A sensor is a redstone input: a keypad, keycard reader, retinal scanner, laser block or pressure plate wired to this computer (or to a Redstone Relay on a wired modem).", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 3 + i, l, theme.dim, theme.bg) end
  end
  drawList(w, h, sc().sensors, function(s, i)
    return sec.label(s), (s.autolock and "  locks" or "") .. (sec.active[i] and "  ON " or "     ")
  end)
  ui.fill(1, h, w, 1, theme.panel)
  local items = { { id = "add", label = "Add" } }
  if sel and sc().sensors[sel] then
    items[#items + 1] = { id = "autolock", label = sc().sensors[sel].autolock and "Don't lock" or "Locks down", bg = theme.bg, fg = theme.text }
    items[#items + 1] = { id = "remove", label = "Remove", bg = theme.bg, fg = theme.err }
  end
  btns = ui.buttonRow(2, h, items, w)
end

local function drawOutputs(w, h)
  if #sc().outputs == 0 then
    local lines = ui.wrap("An output is switched when the base locks down. 'On in lockdown' powers alarms, lights or sealing pistons. 'Off in lockdown' cuts power to things that are normally on, like the signal holding doors open.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 3 + i, l, theme.dim, theme.bg) end
  end
  drawList(w, h, sc().outputs, function(o)
    return sec.label(o), (o.mode == "off" and "  off in lockdown" or "  on in lockdown")
  end)
  ui.fill(1, h, w, 1, theme.panel)
  local items = { { id = "add", label = "Add" } }
  if sel and sc().outputs[sel] then
    items[#items + 1] = { id = "flip", label = "Flip", bg = theme.bg, fg = theme.text }
    items[#items + 1] = { id = "remove", label = "Remove", bg = theme.bg, fg = theme.err }
  end
  btns = ui.buttonRow(2, h, items, w)
end

local function drawLog(w, h)
  local log = sec.log
  local rowsN = h - 4
  for i = 1, rowsN do
    local e = log[#log - scroll - i + 1]
    if not e then break end
    local col = e.kind == "alert" and theme.err or (e.kind == "ok" and theme.ok or theme.text)
    local stamp = "D" .. e.day .. " " .. e.time
    ui.text(2, 3 + i, stamp, theme.dim, theme.bg)
    ui.text(3 + #stamp, 3 + i, ui.trunc(e.text, w - #stamp - 3), col, theme.bg)
  end
  if #log == 0 then ui.text(2, 4, "Nothing logged yet.", theme.dim, theme.bg) end
  ui.fill(1, h, w, 1, theme.panel)
  ui.text(2, h, #log .. " entries", theme.dim, theme.panel)
  btns = ui.buttonRow(w - 8, h, { { id = "clear", label = "Clear", bg = theme.bg, fg = theme.err } }, w)
end

local OPTIONS = {
  { key = "autoLockIncoming", label = "Lock down on incoming wormhole" },
  { key = "autoUnlockClosed", label = "Lift it when the wormhole closes" },
  { key = "siren", label = "Siren on a speaker" },
  { key = "lockOnRaid", label = "Lock down on a colony raid" },
}

local function drawOptions(w, h)
  rows = {}
  for i, o in ipairs(OPTIONS) do
    local y = 2 + i * 2
    local on = sc()[o.key]
    ui.fill(1, y, w, 1, theme.panel)
    local v = on and "On" or "Off"
    ui.text(2, y, ui.trunc(o.label, w - 7), theme.text, theme.panel)
    ui.text(w - #v - 1, y, v, on and theme.ok or theme.dim, theme.panel)
    rows[i] = { x = 1, y = y, w = w, h = 1 }
  end
  -- the PIN for lifting a lockdown on a monitor
  local py = 2 + (#OPTIONS + 1) * 2
  ui.fill(1, py, w, 1, theme.panel)
  local pv = sec.hasPin() and "Set" or "Not set"
  ui.text(2, py, ui.trunc("Monitor PIN (lift lockdown)", w - 10), theme.text, theme.panel)
  ui.text(w - #pv - 1, py, pv, sec.hasPin() and theme.ok or theme.dim, theme.panel)
  pinRow = { x = 1, y = py, w = w, h = 1 }
  local y = py + 2
  local link = hollow.sgc
  local txt = (link and link.connected()) and "Stargate: linked" or "Stargate: not linked (set it up in the Stargate app)"
  for i, l in ipairs(ui.wrap(txt, w - 2)) do ui.text(2, y + i - 1, l, theme.dim, theme.bg) end
  btns = {}
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Security", sec.locked and "LOCKDOWN" or "secure", sec.locked and theme.err or nil)
  drawTabs(w)
  btns, rows = {}, {}
  if page == "status" then drawStatus(w, h)
  elseif page == "sensors" then drawSensors(w, h)
  elseif page == "outputs" then drawOutputs(w, h)
  elseif page == "log" then drawLog(w, h)
  elseif page == "options" then drawOptions(w, h) end
end

local function act(id)
  local s = sc()
  if id == "lock" then
    if ui.confirm("Lock down", "Lock down the base now?", "Lock down", true) then sec.lock("Manual lockdown by " .. (cfg.user or "user")) end
  elseif id == "unlock" then
    if askPassword() then sec.unlock(cfg.user) end
  elseif id == "clear" then
    if ui.confirm("Clear log", "Delete every security log entry?", "Clear", true) then sec.clearLog() end
  elseif page == "sensors" then
    if id == "add" then
      local name = ui.prompt("New sensor", "Name it (for example: Gate room laser):")
      if not name or name == "" then return end
      local source, side = pickPlace()
      if not source then return end
      local lock = ui.confirm("New sensor", "Lock the base down when " .. name .. " triggers?", "Yes")
      table.insert(s.sensors, { name = name, source = source, side = side, autolock = lock })
      sec.reload()
      sec.addLog("Sensor added: " .. name .. " (" .. sec.label(s.sensors[#s.sensors]) .. ")")
    elseif id == "autolock" and s.sensors[sel] then
      s.sensors[sel].autolock = not s.sensors[sel].autolock
      sec.reload()
    elseif id == "remove" and s.sensors[sel] then
      if ui.confirm("Remove sensor", "Remove " .. s.sensors[sel].name .. "?", "Remove", true) then
        local n = table.remove(s.sensors, sel).name
        sel = nil
        sec.reload()
        sec.addLog("Sensor removed: " .. n)
      end
    end
  elseif page == "outputs" then
    if id == "add" then
      local name = ui.prompt("New output", "Name it (for example: Blast doors, Alarm):")
      if not name or name == "" then return end
      local source, side = pickPlace()
      if not source then return end
      local m = ui.choose("During lockdown", { "Turn ON (alarms, lights)", "Turn OFF (normally powered)" })
      if not m then return end
      table.insert(s.outputs, { name = name, source = source, side = side, mode = m == 1 and "on" or "off" })
      sec.reload()
      sec.addLog("Output added: " .. name .. " (" .. sec.label(s.outputs[#s.outputs]) .. ")")
    elseif id == "flip" and s.outputs[sel] then
      s.outputs[sel].mode = s.outputs[sel].mode == "off" and "on" or "off"
      sec.reload()
    elseif id == "remove" and s.outputs[sel] then
      if ui.confirm("Remove output", "Remove " .. s.outputs[sel].name .. "?", "Remove", true) then
        local o = table.remove(s.outputs, sel)
        sel = nil
        -- leave the side switched off
        if (o.source or "computer") == "computer" then redstone.setOutput(o.side, false)
        elseif peripheral.isPresent(o.source) then pcall(peripheral.call, o.source, "setOutput", o.side, false) end
        sec.reload()
        sec.addLog("Output removed: " .. o.name)
      end
    end
  end
end

if not sec then
  ui.clear(theme.bg)
  ui.header("Security")
  ui.text(2, 3, "The security service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  local w, h = term.getSize()
  if e == "hollow_security" or e == "hollow_sgc" or e == "term_resize" or e == "redstone" then
    draw()
  elseif e == "mouse_click" then
    local tab = ui.hitAny(tabs, x, y)
    if tab then page, sel, scroll = tab, nil, 0
    else
      local id = ui.hitAny(btns, x, y)
      if id then act(id)
      elseif page == "options" and pinRow and ui.hit(pinRow, x, y) then
        if askPassword() then
          local pin = ui.prompt("Monitor PIN",
            "Numbers only, 4 to 8 digits. It lifts a lockdown from the keypad on a Security monitor board. Leave empty to turn it off.", "", "*")
          if pin == "" then sec.setPin(nil); hollow.notify("Monitor PIN removed")
          elseif pin and pin:match("^%d%d%d%d%d?%d?%d?%d?$") then sec.setPin(pin); hollow.notify("Monitor PIN set")
          elseif pin then ui.alert("Monitor PIN", "Use 4 to 8 numbers.") end
        end
      elseif page == "options" then
        for i, r in ipairs(rows) do
          if ui.hit(r, x, y) then
            local k = OPTIONS[i].key
            sc()[k] = not sc()[k]
            hollow.saveConfig()
          end
        end
      else
        sel = nil
        for i, r in ipairs(rows) do if ui.hit(r, x, y) then sel = i end end
      end
    end
    draw()
  elseif e == "mouse_scroll" and page == "log" then
    scroll = math.max(0, math.min(#sec.log - 1, scroll + a))
    draw()
  end
end
]] },
  { path = "hollow/apps/settings.lua", data = [[
-- HollowOS Settings
local ui, theme = hollow.ui, hollow.theme
local cfg = hollow.config
local rows = {}

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Settings")
  rows = {}
  local y = 3
  -- one blank line between rows when they fit, none when they don't
  local gap = (h >= 3 + 12 * 2 + 3) and 2 or 1
  local function item(id, label, value, valueCol)
    ui.fill(1, y, w, 1, theme.panel)
    local v = ui.trunc(value, math.max(4, math.floor(w / 3)))
    ui.text(2, y, ui.trunc(label, w - #v - 4), theme.text, theme.panel)
    ui.text(w - #v - 1, y, v, valueCol or theme.moon, theme.panel)
    rows[#rows + 1] = { id = id, x = 1, y = y, w = w, h = 1 }
    y = y + gap
  end
  local accentLabel = "Moonfire"
  for _, a in ipairs(theme.accents) do if a.id == theme.accentId then accentLabel = a.label end end
  item("accent", "Accent colour", accentLabel, theme.accent)
  local scLabel = "Darkmoon Hollow"
  for _, sc in ipairs(theme.schemes) do if sc.id == theme.schemeId then scLabel = sc.label end end
  item("scheme", "Colours", scLabel)
  local dfree, dn = dofile("/hollow/lib/disks.lua").totals()
  item("disk", "Disk space", math.floor(dfree / 1024) .. "K free" .. (dn > 0 and (" (" .. dn .. " disk" .. (dn == 1 and "" or "s") .. ")") or ""), fs.getFreeSpace("/") < 120000 and theme.warn or nil)
  local isPhone = cfg.layout == "phone" or (cfg.layout == nil and pocket ~= nil)
  item("layout", "Layout", cfg.layout == "classic" and "Classic" or (isPhone and "Phone" or "Windows"))
  item("label", "Computer name", os.getComputerLabel() or "(none)")
  item("user", "Username", cfg.user or "-")
  item("password", "Password", hollow.hasPassword() and "Change" or "Not set")
  item("login", "Ask for password at boot", (cfg.requireLogin and hollow.hasPassword()) and "On" or "Off")
  item("splash", "Boot splash", cfg.splash and "On" or "Off")
  item("autolock", "Auto-lock when idle", (cfg.autoLock and hollow.hasPassword()) and (cfg.autoLock .. " min") or "Off")
  item("sounds", "Alert sounds (speaker)", cfg.sounds == false and "Off" or "On")
  item("users", "Accounts", #hollow.accounts() .. " (manage)")
  item("backup", "Backup to disk", "Back up / Restore")
  local up = hollow.updater
  if up then
    local modes = { auto = "Automatic", ask = "Ask first", manual = "Only when I check" }
    item("upmode", "Updates", modes[cfg.update.mode] or "Automatic")
    local label, col = "Check now", theme.moon
    if up.ready then label, col = "Restart to finish", theme.ok
    elseif up.state == "available" then label, col = "Install " .. tostring(up.latest), theme.ok
    elseif up.state == "checking" then label = "Checking..."
    elseif up.state == "downloading" then
      label = "Downloading" .. (up.progress and (" " .. up.progress.done .. "/" .. up.progress.total) or "...")
    elseif up.state == "installing" then label = "Installing..." end
    item("update", (hollow.name or "HollowOS") .. " " .. hollow.version, label, col)
    if up.message and y <= h then
      for _, l in ipairs(ui.wrap(up.message, w - 2)) do
        if y > h then break end
        ui.text(2, y, l, up.state == "error" and theme.err or theme.dim, theme.bg)
        y = y + 1
      end
      y = y + 1
    end
  end
  if y <= h then
    ui.text(2, y, ui.trunc((hollow.name or "HollowOS") .. " " .. hollow.version .. " \7 Darkmoon Hollow", w - 2), theme.dim, theme.bg)
  end
end

local function changePassword()
  if hollow.hasPassword() then
    local cur = ui.prompt("Password", "Current password:", "", "\7")
    if not cur then return end
    if not hollow.checkPassword(cur) then ui.alert("Password", "That's not your current password."); return end
  end
  local pw = ui.prompt("Password", "New password (leave empty to remove it):", "", "\7")
  if not pw then return end
  if pw ~= "" then
    local again = ui.prompt("Password", "Type it again:", "", "\7")
    if again ~= pw then ui.alert("Password", "The passwords didn't match. Nothing changed."); return end
  end
  hollow.setPassword(pw)
  if pw ~= "" then cfg.requireLogin = true; hollow.saveConfig() end
  hollow.notify(pw == "" and "Password removed" or "Password changed")
end

-- Backups: /hollow/data (settings, password, waypoints, bookmarks, security, logs) <-> a floppy disk
local function findDisk()
  for _, name in ipairs(peripheral.getNames()) do
    if peripheral.getType(name) == "drive" and disk.hasData(name) then
      return disk.getMountPath(name), name
    end
  end
end

local function copyTree(from, to)
  if fs.exists(to) then fs.delete(to) end
  fs.copy(from, to)
end

local function backupMenu()
  local mount, drive = findDisk()
  if not mount then
    ui.alert("Backups", "Put a floppy disk in a disk drive next to this computer (or connected through a wired modem), then try again.")
    return
  end
  local dest = "/" .. mount .. "/hollow-backup"
  local has = fs.exists(dest .. "/data")
  local opts = { "Back up this computer to the disk" }
  if has then opts[2] = "Restore from the disk (replaces this computer's settings)" end
  local i = ui.choose("Backups", opts)
  if i == 1 then
    if not fs.exists("/hollow/data") then ui.alert("Backups", "Nothing to back up yet."); return end
    hollow.saveConfig()
    local need = 0
    local function size(p)
      if fs.isDir(p) then for _, f in ipairs(fs.list(p)) do size(fs.combine(p, f)) end else need = need + fs.getSize(p) end
    end
    size("/hollow/data")
    local free = fs.getFreeSpace("/" .. mount)
    if has then -- the old backup is replaced, so its space counts as free
      local old = need; need = 0; size(dest); free = free + need; need = old
    end
    if need > free then
      ui.alert("Backups", "The disk is too full. It needs about " .. math.ceil(need / 1024) .. " KB free.")
      return
    end
    local ok, err = pcall(copyTree, "/hollow/data", dest .. "/data")
    if not ok then ui.alert("Backups", "The backup failed: " .. tostring(err)); return end
    local f = fs.open(dest .. "/info", "w")
    f.write(textutils.serialize({
      from = os.getComputerLabel() or ("Computer #" .. os.getComputerID()),
      id = os.getComputerID(), version = hollow.version, day = os.day(),
    }))
    f.close()
    pcall(disk.setLabel, drive, "HollowOS backup")
    hollow.notify("Backed up to the disk")
  elseif i == 2 then
    local info = {}
    if fs.exists(dest .. "/info") then
      local f = fs.open(dest .. "/info", "r"); info = textutils.unserialize(f.readAll()) or {}; f.close()
    end
    local msg = "Restore the backup" .. (info.from and (" from " .. info.from) or "") ..
      (info.day and (" (day " .. info.day .. ")") or "") ..
      "? This computer's settings, password, waypoints and logs are replaced, then it restarts."
    if not ui.confirm("Restore", msg, "Restore") then return end
    if fs.exists("/hollow/data") then
      if fs.exists("/hollow/data.old") then fs.delete("/hollow/data.old") end
      fs.move("/hollow/data", "/hollow/data.old")
    end
    local ok, err = pcall(fs.copy, dest .. "/data", "/hollow/data")
    if not ok then
      if fs.exists("/hollow/data.old") then fs.move("/hollow/data.old", "/hollow/data") end
      ui.alert("Restore", "The restore failed: " .. tostring(err))
      return
    end
    if fs.exists("/hollow/data.old") then fs.delete("/hollow/data.old") end
    os.reboot()
  end
end

-- every file, biggest first (not /rom)
local function bigFiles()
  local out = {}
  local function walk(p)
    for _, n in ipairs(fs.list(p)) do
      local f = fs.combine(p, n)
      if f ~= "rom" and not f:match("^rom/") then
        if fs.isDir(f) then walk(f) else out[#out + 1] = { path = "/" .. f, size = fs.getSize(f) } end
      end
    end
  end
  walk("")
  table.sort(out, function(a, b) return a.size > b.size end)
  return out
end

-- files HollowOS can do without
local function spare(p)
  return not p:match("^/hollow/") or p:match("^/hollow/store/") or p == "/hollow/data/wallpaper.dat"
    or p:match("^/hollow/%.backup/") or p:match("^/hollow/%.update/")
end

-- move every picture on the computer to disks with room
local function movePictures(D)
  local moved, left = 0, 0
  for _, dir in ipairs({ "/images" }) do
    if fs.isDir(dir) then
      for _, n in ipairs(fs.list(dir)) do
        local p = fs.combine(dir, n)
        if not fs.isDir(p) then
          local size = fs.getSize(p)
          local best
          for _, d in ipairs(D.list()) do if d.free - size > 2048 and (not best or d.free > best.free) then best = d end end
          if best then
            local to = best.mount .. "/hollow/images"
            if not fs.exists(to) then fs.makeDir(to) end
            local dest, k = fs.combine(to, n), 2
            while fs.exists(dest) do dest = fs.combine(to, n:gsub("(%.%w+)$", "-" .. k .. "%1")); k = k + 1 end
            fs.move(p, dest)
            moved = moved + 1
          else left = left + 1 end
        end
      end
    end
  end
  return moved, left
end

local function diskSpace()
  local D = dofile("/hollow/lib/disks.lua")
  local free = fs.getFreeSpace("/")
  local used = 0
  for _, f in ipairs(bigFiles()) do if not f.path:match("^/disk") then used = used + f.size end end
  local drives = D.list()
  local tb, tc = dofile("/hollow/lib/trash.lua").size()
  local opts = { "Clean up: old update backup, leftovers" .. (tc > 0 and (" and the Recycle Bin (" .. math.floor(tb / 1024) .. "K)") or ""), "Biggest files" }
  if #drives > 0 then
    opts[#opts + 1] = "Move pictures to disks"
    for _, d in ipairs(drives) do
      opts[#opts + 1] = d.mount:sub(2) .. ": " .. math.floor(d.free / 1024) .. "K free" .. (d.label and ("  (" .. d.label .. ")") or "")
    end
  else
    opts[#opts + 1] = "Add disk drives for more room..."
  end
  local i = ui.choose("Computer: " .. math.floor(used / 1024) .. "K used, " .. math.floor(free / 1024) .. "K free", opts)
  if i == 3 and #drives == 0 then
    ui.alert("Disk drives", "Put a Disk Drive next to the computer (or on a wired modem) with a floppy disk in it. HollowOS then saves pictures, App Store apps, a picture wallpaper and update backups on disks whenever the computer is short of room, and keeps " .. math.floor(D.RESERVE / 1024) .. "K free on the computer for updates.")
  elseif i == 3 then
    local moved, left = movePictures(D)
    ui.alert("Move pictures", moved .. " moved to disks" .. (left > 0 and (", " .. left .. " didn't fit") or "") .. ". They still show in Images.")
  elseif i and i > 3 then
    local d = drives[i - 3]
    local nlabel = ui.prompt("Disk label", "A name for " .. d.mount:sub(2) .. " (shown in Files and here):", d.label or "")
    if nlabel then pcall(disk.setLabel, d.name, nlabel ~= "" and nlabel or nil) end
  elseif i == 1 then
    local before = fs.getFreeSpace("/")
    for _, p in ipairs({ "/hollow/.backup", "/hollow/.update", cfg.updateBackup }) do if p and fs.exists(p) then fs.delete(p) end end
    dofile("/hollow/lib/trash.lua").empty()
    ui.alert("Clean up", "Freed " .. math.floor((fs.getFreeSpace("/") - before) / 1024) .. "K on the computer.")
  elseif i == 2 then
    while true do
      local list = bigFiles()
      local opts, files = {}, {}
      for k = 1, math.min(12, #list) do
        local f = list[k]
        opts[#opts + 1] = math.ceil(f.size / 1024) .. "K  " .. f.path .. (spare(f.path) and "" or "  (HollowOS)")
        files[#files + 1] = f
      end
      local j = ui.choose("Biggest files (pick one to delete it)", opts)
      if not j then break end
      local f = files[j]
      if not spare(f.path) then ui.alert("Disk space", f.path .. " is part of HollowOS, so it stays.")
      elseif ui.confirm("Delete", "Delete " .. f.path .. "? It can't be brought back.", "Delete", true) then
        fs.delete(f.path)
        if f.path == "/hollow/data/wallpaper.dat" then cfg.wallpaper = nil; hollow.saveConfig(); os.queueEvent("hollow_wallpaper") end
      end
    end
  end
end

local function act(id)
  if id == "disk" then diskSpace()
  elseif id == "scheme" then
    local opts = {}
    for i, sc in ipairs(theme.schemes) do opts[i] = sc.label end
    local i = ui.choose("Colours", opts)
    if i then hollow.setScheme(theme.schemes[i].id) end
  elseif id == "layout" then
    local i = ui.choose("Layout", { "Windows: taskbar and Start menu at the bottom", "Classic: Hollow bar at the top",
      "Phone: status bar, home screen and back/home/recent buttons" })
    if i then
      cfg.layout = ({ "windows", "classic", "phone" })[i]
      hollow.saveConfig()
      os.queueEvent("hollow_layout")
    end
  elseif id == "accent" then
    local opts = {}
    for i, a in ipairs(theme.accents) do opts[i] = a.label end
    local i = ui.choose("Accent colour", opts)
    if i then hollow.setAccent(theme.accents[i].id) end
  elseif id == "label" then
    local v = ui.prompt("Computer name", "Shown on the login screen and in the world:", os.getComputerLabel() or "")
    if v then os.setComputerLabel(v ~= "" and v or nil) end
  elseif id == "user" then
    local v = ui.prompt("Username", nil, cfg.user or "")
    if v and v ~= "" then cfg.user = v; hollow.saveConfig() end
  elseif id == "password" then
    changePassword()
  elseif id == "login" then
    if not hollow.hasPassword() then
      ui.alert("No password", "Set a password first.")
    else
      cfg.requireLogin = not cfg.requireLogin
      hollow.saveConfig()
    end
  elseif id == "upmode" then
    local i = ui.choose("Updates from GitHub", { "Automatic (install by itself)", "Ask first", "Only when I check" })
    if i then hollow.updater.setMode(({ "auto", "ask", "manual" })[i]) end
  elseif id == "update" then
    local up = hollow.updater
    if up.ready then
      if ui.confirm("Restart", "Close all apps and restart to finish the update?", "Restart") then os.reboot() end
    elseif up.state == "available" then os.queueEvent("hollow_update_install")
    elseif up.state ~= "checking" and up.state ~= "downloading" and up.state ~= "installing" then
      os.queueEvent("hollow_update_check", "install")
    end
  elseif id == "users" then
    if not hollow.hasPassword() then
      ui.alert("Accounts", "Set your own password first. Other accounts sign in on the lock screen, so it has to be on.")
      return
    end
    local ROLE_HELP = { admin = "Admin: everything", user = "User: all apps except Settings, Terminal, Lua, Automate, Monitors, Devices, Redstone", guest = "Guest: Map, Chat, Notes, Browser, Calc, Timers, Alerts, Changes" }
    while true do
      local list = hollow.accounts()
      local opts = { "+ Add an account" }
      for i = 2, #list do opts[#opts + 1] = list[i].name .. "  (" .. list[i].role .. ")" end
      local i = ui.choose("Accounts (you: " .. (cfg.user or "owner") .. ", admin)", opts)
      if not i then break end
      if i == 1 then
        local name = ui.prompt("New account", "Name:", "")
        if name and name ~= "" then
          local taken = false
          for _, a in ipairs(list) do if a.name:lower() == name:lower() then taken = true end end
          if taken then ui.alert("New account", "There's already an account called " .. name .. ".")
          else
            local r = ui.choose("What can " .. name .. " do?", { ROLE_HELP.guest, ROLE_HELP.user, ROLE_HELP.admin })
            if r then
              local pw = ui.prompt("Password for " .. name, "Leave empty for no password (fine for guests).", "", "*")
              if pw ~= nil then hollow.addUser(name, pw, ({ "guest", "user", "admin" })[r]) end
            end
          end
        end
      else
        local acc = list[i]
        local a = ui.choose(acc.name, { "Change what they can do", "Change password", "Remove the account" })
        if a == 1 then
          local r = ui.choose("What can " .. acc.name .. " do?", { ROLE_HELP.guest, ROLE_HELP.user, ROLE_HELP.admin })
          if r then hollow.setUserRole(acc.name, ({ "guest", "user", "admin" })[r]) end
        elseif a == 2 then
          local pw = ui.prompt("Password for " .. acc.name, "New password (empty for none):", "", "*")
          if pw ~= nil then hollow.setUserPassword(acc.name, pw) end
        elseif a == 3 and ui.confirm("Remove", "Remove the account " .. acc.name .. "?", "Remove", true) then
          hollow.removeUser(acc.name)
        end
      end
      draw()
    end
  elseif id == "autolock" then
    if not hollow.hasPassword() then ui.alert("Auto-lock", "Set a password first, so the lock screen keeps people out."); return end
    local opts = { "Off", "2 minutes", "5 minutes", "10 minutes", "30 minutes" }
    local vals = { nil, 2, 5, 10, 30 }
    local i = ui.choose("Lock after nobody uses it for...", opts)
    if i then cfg.autoLock = vals[i]; hollow.saveConfig() end
  elseif id == "sounds" then
    cfg.sounds = cfg.sounds == false
    hollow.saveConfig()
    if cfg.sounds ~= false and hollow.sounds then hollow.sounds.test() end
  elseif id == "backup" then
    backupMenu()
  elseif id == "splash" then
    cfg.splash = not cfg.splash
    hollow.saveConfig()
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    for _, r in ipairs(rows) do
      if ui.hit(r, x, y) then act(r.id); break end
    end
    draw()
  elseif e == "term_resize" or e == "hollow_update" then draw()
  end
end
]] },
  { path = "hollow/apps/sps.lua", data = [[
-- HollowOS SPS: Mekanism Supercritical Phase Shifters. Polonium in, antimatter out, and how fast.
local mk = hollow.mek
local theme = hollow.theme
local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end

dofile(hollow.root .. "/lib/devview.lua")(hollow)({
  title = "SPS", event = "hollow_mek",
  empty = "No SPS yet. Put an SPS Port in a Supercritical Phase Shifter's wall and connect it to this computer: touching it, or through wired modems (right-click each modem so it turns red).",
  list = function() return mk and mk.sps or {} end,
  status = function(s)
    if not s.formed then return "NOT FORMED", theme.text, theme.panel end
    if s.output > 0.95 then return "FULL", colors.white, colors.orange end
    if s.rate > 0 then return "RUNNING", colors.black, colors.magenta end
    if s.input < 0.01 then return "NO POLONIUM", theme.text, theme.panel end
    return "IDLE", theme.text, theme.panel
  end,
  rows = function(s)
    if not s.formed then return { { text = "Finish building it: the port can't see a whole SPS." } } end
    local r = {
      { "Making", string.format("%.3f mB/t", s.rate), nil },
      { "Polonium", pct(s.input), s.input, colors.lime },
      { "Antimatter", pct(s.output), s.output, colors.magenta },
    }
    if s.antimatter then r[#r + 1] = { "Stored", string.format("%.1f mB", s.antimatter), nil } end
    if s.rate > 0 and s.antimatter and s.outputCap and s.outputCap > s.antimatter then
      local secs = (s.outputCap - s.antimatter) / s.rate / 20
      r[#r + 1] = { "Full in", secs > 3600 and string.format("%.1f h", secs / 3600) or (math.floor(secs / 60) .. " min"), nil }
    end
    r[#r + 1] = { "" }
    if s.coils then r[#r + 1] = { text = s.coils .. " supercharged coils" } end
    if s.rate == 0 and s.input > 0.01 then r[#r + 1] = { text = "It has polonium but isn't running: it needs a lot of power through its coils.", colour = colors.orange } end
    if s.input < 0.01 then r[#r + 1] = { text = "Out of polonium: feed it from your fission reactor's waste (through a Thermal Evaporation Plant and isotopic centrifuge).", colour = colors.orange } end
    return r
  end,
  act = function() end,
  rename = function(s, n) mk.rename(s.name, n) end,
}, ...)
]] },
  { path = "hollow/apps/stargate.lua", data = [[
-- HollowOS Stargate: remote control for the Stargate Command dialing computer (sgc.lua).
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local link = hollow.sgc

local sel, scroll = 1, 0
local showLog = false
local btns, listY, listH = {}, 0, 0
local setupBtn

local function setCode()
  local code = ui.prompt("Code or PIN",
    "SGC program: the remote code set with K on the dialing computer. Dial Server: its PIN (from 'dialserver config', 1234 at first).", "", "\7")
  if code and code ~= "" then
    cfg.sgcCode = code
    hollow.saveConfig()
    os.queueEvent("hollow_sgc_reset")
  end
end

local function fe(n)
  if not n then return "?" end
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fk", n / 1e3) end
  return tostring(math.floor(n))
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local s = link and link.state
  ui.header("Stargate", (link and link.server) and (link.title() .. " #" .. link.server) or "")
  btns, setupBtn = {}, nil

  if not link then
    ui.text(2, 3, "The Stargate link service isn't running.", theme.err, theme.bg)
    return
  end

  if not s then
    ui.text(2, 3, "Not connected", theme.text, theme.bg)
    local lines = ui.wrap(link.err or "Connecting...", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 3 + i, l, theme.dim, theme.bg) end
    local y = 5 + #lines
    if link.server or link.stats.sent > 0 then
      ui.text(2, y, ui.trunc("Link: #" .. tostring(link.server or "?") .. "  " .. link.diagnostics(), w - 2), theme.moon, theme.bg)
      y = y + 1
    end
    local help = ui.wrap("Works with both dialing programs. If the dialing computer runs 'sgc', open it and press K "
      .. "to set a remote code. In Eclipse Gate's Stargate Command base that's the computer labelled 'Stargate "
      .. "Command' under the big screen on the control room's south wall, not the SGC Stations by the window. If it "
      .. "runs 'dialserver', use its PIN. The two computers talk through modems: wired on the same cable, or wireless or ender.", w - 3)
    for i, l in ipairs(help) do if y + i <= h - 2 then ui.text(2, y + i, l, theme.dim, theme.bg) end end
    setupBtn = ui.button(2, h, cfg.sgcCode and "Change code/PIN" or "Set code or PIN")
    return
  end

  -- status row
  local status = tostring(s.status or "?"):upper()
  local bg, fg = theme.panel, theme.text
  if s.destruct then bg, fg = theme.err, colors.white; status = "SELF-DESTRUCT T-" .. s.destruct
  elseif s.incoming then bg, fg = theme.err, colors.white
  elseif s.dialing then bg, fg = colors.yellow, colors.black
  elseif s.open then bg, fg = colors.lightBlue, colors.black end
  ui.fill(1, 2, w, 1, bg)
  ui.text(2, 2, ui.trunc(status, w - 2), fg, bg)
  if link.stale and link.updated then
    local t = "last heard " .. math.floor(os.clock() - link.updated) .. "s ago"
    if #status + #t + 4 <= w then ui.text(w - #t, 2, t, fg, bg) end
  end

  local iris = tostring(s.iris or "?"):upper()
  ui.text(2, 3, "Iris", theme.dim, theme.bg)
  ui.text(8, 3, ui.trunc(iris, 14), iris:find("CLOSED") and colors.orange or theme.text, theme.bg)
  if s.energy and s.maxEnergy and s.maxEnergy > 0 and w >= 34 then
    local bw = math.max(6, w - 34)
    local t = fe(s.energy) .. " FE"
    ui.text(23, 3, "Power", theme.dim, theme.bg)
    ui.fill(29, 3, bw, 1, theme.panel)
    ui.fill(29, 3, math.floor(bw * math.min(1, s.energy / s.maxEnergy) + 0.5), 1, theme.accent)
    ui.text(w - #t, 3, t, theme.text, theme.bg)
  end
  local line4
  if s.dialing then line4 = "Dialing " .. tostring(s.dialing) .. "  " .. (s.locked or 0) .. "/" .. (s.total or "?")
  else line4 = tostring(s.detail or s.message or "") end
  ui.text(2, 4, ui.trunc(line4, w - 2), s.dialing and colors.yellow or theme.moon, theme.bg)

  -- address book, or recent activity
  ui.fill(1, 5, w, 1, theme.panel)
  ui.text(2, 5, showLog and "Recent activity" or "Address book", theme.dim, theme.panel)
  if showLog then
    local hist = link.history or {}
    local cnt = #hist .. (#hist == 1 and " event" or " events")
    ui.text(w - #cnt, 5, cnt, theme.dim, theme.panel)
    listY, listH = 6, h - 6
    local COL = { alert = theme.err, ok = theme.ok, dial = colors.yellow, warn = colors.orange, info = theme.text }
    for i = 1, listH do
      local e = hist[i]
      if not e then break end
      ui.text(2, listY + i - 1, e.time, theme.dim, theme.bg)
      ui.text(3 + #e.time, listY + i - 1, ui.trunc(e.text, w - 3 - #e.time), COL[e.kind] or theme.text, theme.bg)
    end
    if #hist == 0 then ui.text(3, listY, "Nothing yet since HollowOS started.", theme.dim, theme.bg) end
  else
  local names = link.names()
  local cnt = #names .. " gates"
  ui.text(w - #cnt, 5, cnt, theme.dim, theme.panel)
  listY, listH = 6, h - 6
  sel = math.max(1, math.min(sel, #names))
  if sel <= scroll then scroll = sel - 1 elseif sel > scroll + listH then scroll = sel - listH end
  for i = 1, listH do
    local idx = i + scroll
    local n = names[idx]
    if n then
      local isSel = idx == sel
      ui.fill(1, listY + i - 1, w, 1, isSel and theme.accent or theme.bg)
      local fav = link.isFav(n)
      if fav then ui.text(1, listY + i - 1, "*", colors.yellow, isSel and theme.accent or theme.bg) end
      ui.text(3, listY + i - 1, ui.trunc(n, w - 4), isSel and theme.onAccent or theme.text, isSel and theme.accent or theme.bg)
    end
  end
  if #names == 0 then ui.text(3, listY, "No addresses on the dialing computer.", theme.dim, theme.bg) end
  end

  ui.fill(1, h, w, 1, theme.panel)
  local busy = s.dialing or s.open or s.incoming
  btns = ui.buttonRow(2, h, {
    { id = "dial", label = "Dial", bg = busy and theme.bg or theme.ok, fg = busy and theme.dim or colors.black },
    { id = "iris", label = "Iris", bg = colors.orange, fg = colors.black },
    { id = "close", label = "Close", bg = theme.err, fg = colors.white },
    { id = "abort", label = "Stop", bg = colors.yellow, fg = colors.black },
    { id = "log", label = showLog and "Addresses" or "Log", bg = theme.bg, fg = theme.text },
    { id = "fav", label = "*", bg = theme.bg, fg = colors.yellow },
    { id = "code", label = "Code", bg = theme.bg, fg = theme.text },
  }, w)
end

local function act(id)
  local s = link.state
  if id == "fav" then
    local n = link.names()[sel]
    if n then link.toggleFav(n); hollow.notify(link.isFav(n) and ("Starred " .. n) or ("Unstarred " .. n), 2) end
  elseif id == "dial" then
    local n = link.names()[sel]
    if n and ui.confirm("Dial", "Dial " .. n .. "?", "Dial") then
      link.send("dial", n)
      hollow.notify("Dialing " .. n)
    end
  elseif id == "iris" then link.send("iris")
  elseif id == "close" then
    if ui.confirm("Close gate", "Shut down the wormhole?", "Close", true) then link.send("close") end
  elseif id == "abort" then link.send("abort")
  elseif id == "log" then showLog = not showLog
  elseif id == "code" then setCode()
  end
end

draw()
local timer = os.startTimer(1)
while true do
  local e, a, x, y = os.pullEvent()
  local w, h = term.getSize()
  if e == "hollow_sgc" or e == "term_resize" then draw()
  elseif e == "timer" and a == timer then draw(); timer = os.startTimer(1)
  elseif e == "mouse_click" then
    if setupBtn and ui.hit(setupBtn, x, y) then setCode()
    else
      local id = ui.hitAny(btns, x, y)
      if id then act(id)
      elseif not showLog and y >= listY and y < listY + listH then sel = y - listY + 1 + scroll end
    end
    draw()
  elseif e == "mouse_scroll" then
    scroll = math.max(0, scroll + a)
    local names = link.state and link.state.names or {}
    scroll = math.min(scroll, math.max(0, #names - listH))
    draw()
  elseif e == "key" then
    if a == keys.down then sel = sel + 1
    elseif a == keys.up then sel = math.max(1, sel - 1)
    elseif a == keys.enter then act("dial")
    elseif a == keys.f then act("fav") end
    draw()
  end
end
]] },
  { path = "hollow/apps/storage.lua", data = [[
-- HollowOS Storage: browse a Refined Storage network through an Advanced Peripherals RS Bridge.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local rs = hollow.storage

local query = ""
local onlyWatched = false
local sel, scroll = nil, 0
local shown = {}
local btns, listY, listH = {}, 4, 0

local function short(n)
  if not n then return "?" end
  if n >= 1e9 then return string.format("%.1fG", n / 1e9) end
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e4 then return string.format("%.1fk", n / 1e3) end
  return tostring(math.floor(n))
end

local function filter()
  shown = {}
  local q = query:lower()
  if onlyWatched then
    for _, w in ipairs(cfg.storage.watch) do
      local it = rs.byName[w.name] or { name = w.name, label = w.label or w.name, amount = 0 }
      if q == "" or it.label:lower():find(q, 1, true) then shown[#shown + 1] = it end
    end
  else
    for _, it in ipairs(rs.items) do
      if q == "" or it.label:lower():find(q, 1, true) or it.name:lower():find(q, 1, true) then
        shown[#shown + 1] = it
      end
    end
  end
  if sel and not shown[sel] then sel = nil end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Storage", rs and (rs.name or "") or "")
  btns = {}
  if not rs or rs.err then
    ui.text(2, 3, rs and rs.err or "The storage service isn't running.", theme.err, theme.bg)
    local lines = ui.wrap("Place an RS Bridge (Advanced Peripherals) touching your Refined Storage network, and connect it to this computer: next to it, or through wired modems.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 4 + i, l, theme.dim, theme.bg) end
    return
  end
  -- summary
  local parts = {}
  if rs.maxEnergy and rs.maxEnergy > 0 then parts[#parts + 1] = "Energy " .. short(rs.energy) .. "/" .. short(rs.maxEnergy) end
  if rs.total and rs.total > 0 then parts[#parts + 1] = "Items " .. short(rs.used) .. "/" .. short(rs.total)
  else parts[#parts + 1] = #rs.items .. " kinds" end
  ui.text(2, 2, ui.trunc(table.concat(parts, "   "), w - 2), theme.moon, theme.bg)
  -- search line
  ui.fill(1, 3, w, 1, theme.panel)
  if query == "" then ui.text(2, 3, "Type to search", theme.dim, theme.panel)
  else ui.text(2, 3, ui.trunc("Search: " .. query, w - 14), theme.text, theme.panel) end
  local mode = onlyWatched and "Watched" or "All"
  btns.mode = ui.button(w - #mode - 2, 3, mode, theme.bar, theme.text)
  btns.mode.id = "mode"

  filter()
  listY, listH = 4, h - 4
  for i = 1, listH do
    local idx = i + scroll
    local it = shown[idx]
    if not it then break end
    local y = listY + i - 1
    local isSel = idx == sel
    local low = rs.low[it.name]
    local bg = isSel and theme.accent or theme.bg
    local fg = isSel and theme.onAccent or (low and theme.err or theme.text)
    ui.fill(1, y, w, 1, bg)
    local mark = rs.isWatched(it.name) and "\4" or " "
    ui.text(1, y, mark, isSel and fg or colors.yellow, bg)
    local amt = short(it.amount)
    ui.text(3, y, ui.trunc(it.label, w - #amt - 5), fg, bg)
    ui.text(w - #amt, y, amt, isSel and fg or (low and theme.err or theme.moon), bg)
  end
  if #shown == 0 then
    ui.text(3, listY, onlyWatched and "Nothing watched yet. Select an item and press Watch." or "No items match.", theme.dim, theme.bg)
  end

  ui.fill(1, h, w, 1, theme.panel)
  local it = sel and shown[sel]
  if it then
    local r = ui.buttonRow(2, h, {
      { id = "export", label = "Export" },
      { id = "craft", label = "Craft", bg = theme.bg, fg = theme.text },
      { id = "watch", label = rs.isWatched(it.name) and "Unwatch" or "Watch", bg = theme.bg, fg = colors.yellow },
    }, w)
    for k, v in pairs(r) do btns[k] = v end
  else
    ui.text(2, h, #shown .. " shown", theme.dim, theme.panel)
  end
end

local function act(id)
  local it = sel and shown[sel]
  if id == "mode" then onlyWatched = not onlyWatched; sel, scroll = nil, 0; return end
  if not it then return end
  if id == "export" then
    local n = tonumber(ui.prompt("Export " .. it.label, "How many? (" .. it.amount .. " stored)", "64") or "")
    if not n or n <= 0 then return end
    local dirs = { "up", "down", "north", "south", "east", "west" }
    local i = ui.choose("Into the chest on the bridge's...", dirs)
    if not i then return end
    local moved, err = rs.export(it.name, math.floor(n), dirs[i])
    hollow.notify(moved > 0 and ("Exported " .. moved .. " " .. it.label) or ("Export failed" .. (err and (": " .. err) or "")), 4)
  elseif id == "craft" then
    local n = tonumber(ui.prompt("Craft " .. it.label, "How many?", "1") or "")
    if not n or n <= 0 then return end
    local ok, err = rs.craft(it.name, math.floor(n))
    hollow.notify(ok and ("Crafting " .. n .. " " .. it.label) or ("Can't craft" .. (err and (": " .. err) or "")), 4)
  elseif id == "watch" then
    if rs.isWatched(it.name) then rs.setWatch(it.name, it.label, false)
    else
      local min = ui.prompt("Watch " .. it.label, "Warn when it drops below (empty = just show it on the board):", "")
      if min == nil then return end
      local auto = false
      if tonumber(min) and it.craftable ~= false then
        auto = ui.confirm("Auto-craft", "When it drops below " .. tonumber(min) .. ", ask the network to craft it back up? (It needs a pattern for it.)", "Auto-craft")
      end
      rs.setWatch(it.name, it.label, tonumber(min), auto)
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  local w, h = term.getSize()
  if e == "hollow_storage" or e == "term_resize" then draw()
  elseif e == "char" then query = query .. a; sel, scroll = nil, 0; draw()
  elseif e == "key" then
    if a == keys.backspace then query = query:sub(1, -2); sel, scroll = nil, 0
    elseif a == keys.down then sel = math.min(#shown, (sel or 0) + 1)
    elseif a == keys.up then sel = math.max(1, (sel or 2) - 1) end
    if sel then
      if sel <= scroll then scroll = sel - 1 elseif sel > scroll + listH then scroll = sel - listH end
    end
    draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    elseif y >= listY and y < listY + listH then
      local idx = y - listY + 1 + scroll
      sel = shown[idx] and idx or nil
    end
    draw()
  elseif e == "mouse_scroll" then
    scroll = math.max(0, math.min(math.max(0, #shown - listH), scroll + a))
    draw()
  end
end
]] },
  { path = "hollow/apps/store.lua", data = [[
-- HollowOS App Store: extra apps from the Darkmoon Hollow repo, installed into /hollow/store.
-- Each download is checked against the index's SHA-256 before it's kept.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local REPO = "Darkmoon-Hollow-Development/HollowOS"
local BRANCH = "main"
cfg.storeApps = cfg.storeApps or {}

local index, err = nil, nil
local sel, scroll = 1, 0
local rows, btns = {}, {}

local function raw(path) return "https://raw.githubusercontent.com/" .. REPO .. "/" .. BRANCH .. "/" .. path end

local function get(url)
  if not http then return nil, "HTTP is turned off in this server's CC: Tweaked config" end
  local ok, res, e = pcall(http.get, { url = url, binary = true })
  if not ok or not res then return nil, tostring(e or res or "no answer") end
  local body = res.readAll()
  res.close()
  return body
end

local function installed(id)
  for i, a in ipairs(cfg.storeApps) do if a.id == id then return i, a end end
end

local function load()
  index, err = nil, nil
  local body, e = get(raw("store/index.lua"))
  if not body then err = "Couldn't reach the store: " .. tostring(e); return end
  local t = textutils.unserialize(body:gsub("^%-%-[^\n]*\n", ""))
  if type(t) ~= "table" then err = "The store's index is broken"; return end
  index = t
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("App Store", index and (#index .. " apps") or "")
  rows = {}
  if not index then
    local lines = ui.wrap(err or "Loading...", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 2 + i, l, err and theme.err or theme.dim, theme.bg) end
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "reload", label = "Try again" } }, w)
    return
  end
  local per = math.floor((h - 3) / 3)
  sel = math.max(1, math.min(sel, #index))
  if sel <= scroll then scroll = sel - 1 elseif sel > scroll + per then scroll = sel - per end
  for i = 1, per do
    local a = index[i + scroll]
    if not a then break end
    local y = 3 + (i - 1) * 3
    local on = sel == i + scroll
    local bg = on and theme.panel or theme.bg
    ui.fill(1, y, w, 2, bg)
    local abg, afg = colors[a.bg] or colors.gray, colors[a.fg] or colors.white
    ui.fill(2, y, 4, 2, abg)
    ui.text(3, y, tostring(a.icon):sub(1, 2), afg, abg)
    ui.text(7, y, ui.trunc(a.name, w - 20), theme.text, bg)
    local state = installed(a.id) and "installed" or ""
    ui.text(w - #state, y, state, theme.ok, bg)
    ui.text(7, y + 1, ui.trunc(a.desc or "", w - 8), theme.dim, bg)
    rows[#rows + 1] = { idx = i + scroll, x = 1, y = y, w = w, h = 2 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local a = index[sel]
  local items = {}
  if a then
    if installed(a.id) then
      items[#items + 1] = { id = "open", label = "Open" }
      items[#items + 1] = { id = "update", label = "Update", bg = theme.bar, fg = theme.text }
      items[#items + 1] = { id = "remove", label = "Remove", bg = theme.bar, fg = theme.err }
    else
      items[#items + 1] = { id = "install", label = "Install" }
    end
  end
  items[#items + 1] = { id = "reload", label = "Refresh", bg = theme.bar, fg = theme.text }
  btns = ui.buttonRow(2, h, items, w)
end

local function install(a)
  local body, e = get(raw(a.path))
  if not body then ui.alert("App Store", "Download failed: " .. tostring(e)); return end
  if hollow.sha256(body) ~= a.sha256 then ui.alert("App Store", "The download didn't match the store's checksum, so it wasn't installed."); return end
  local old = select(2, installed(a.id))
  if old and old.path and fs.exists(old.path) then fs.delete(old.path) end
  local dir = dofile("/hollow/lib/disks.lua").place("store", #body)
  if not dir then ui.alert("App Store", "There's no room for " .. a.name .. " on the computer or a disk. Settings > Disk space can free some."); return end
  local path = dir .. "/" .. a.id .. ".lua"
  local f = fs.open(path, "wb")
  f.write(body)
  f.close()
  local i = installed(a.id)
  local entry = { id = a.id, name = a.name, icon = a.icon, bg = a.bg, fg = a.fg, sha256 = a.sha256, path = path }
  if i then cfg.storeApps[i] = entry else cfg.storeApps[#cfg.storeApps + 1] = entry end
  hollow.saveConfig()
  hollow.registerApps()
  hollow.notify(a.name .. " installed" .. (path:match("^/disk") and (" on " .. path:match("^/(disk%d*)")) or "") .. ": it's on the desktop and in Start", 4)
end

local function act(id)
  local a = index and index[sel]
  if id == "reload" then index = nil; err = nil; draw(); load()
  elseif id == "install" and a then install(a)
  elseif id == "update" and a then install(a)
  elseif id == "open" and a then hollow.open("store_" .. a.id)
  elseif id == "remove" and a then
    if ui.confirm("Remove", "Remove " .. a.name .. "?", "Remove", true) then
      local i = installed(a.id)
      if i then table.remove(cfg.storeApps, i) end
      local _, e = installed(a.id)
      local p = (e and e.path) or ("/hollow/store/" .. a.id .. ".lua")
      if fs.exists(p) then fs.delete(p) end
      hollow.saveConfig()
      hollow.registerApps()
    end
  end
end

draw()
load()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      for _, r in ipairs(rows) do
        if ui.hit(r, x, y) then
          if sel == r.idx then act(installed(index[sel].id) and "open" or "install") else sel = r.idx end
        end
      end
    end
    draw()
  elseif e == "mouse_scroll" then sel = sel + a; draw()
  elseif e == "key" then
    if a == keys.down then sel = sel + 1 elseif a == keys.up then sel = sel - 1
    elseif a == keys.enter and index and index[sel] then act(installed(index[sel].id) and "open" or "install") end
    draw()
  end
end
]] },
  { path = "hollow/apps/system.lua", data = [[
-- HollowOS System monitor
local ui, theme = hollow.ui, hollow.theme
local procRects = {}

local function bar(x, y, w, frac, col)
  frac = math.max(0, math.min(1, frac))
  local filled = math.floor(w * frac + 0.5)
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, filled, 1, col)
end

local function row(y, label, value, col)
  ui.text(2, y, label, theme.dim, theme.bg)
  ui.text(13, y, tostring(value), col or theme.text, theme.bg)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("System", (hollow.name or "HollowOS") .. " " .. hollow.version)
  local y = 3
  row(y, "Computer", (os.getComputerLabel() or "unnamed") .. "  #" .. os.getComputerID()); y = y + 1
  row(y, "User", hollow.config.user or "-"); y = y + 1
  row(y, "Host", ui.trunc(_HOST or os.version(), w - 14)); y = y + 1
  row(y, "Uptime", ui.formatDuration(os.clock())); y = y + 1
  row(y, "World", "Day " .. os.day() .. ", " .. textutils.formatTime(os.time(), false)); y = y + 1
  row(y, "Devices", #peripheral.getNames() .. " attached"); y = y + 1

  local cap = fs.getCapacity and fs.getCapacity("/")
  local free = fs.getFreeSpace("/")
  y = y + 1
  if cap and cap > 0 then
    local used = cap - free
    ui.text(2, y, "Disk", theme.dim, theme.bg)
    local txt = ui.formatBytes(used) .. " / " .. ui.formatBytes(cap)
    ui.text(w - #txt, y, txt, theme.text, theme.bg)
    bar(2, y + 1, w - 2, used / cap, (used / cap > 0.85) and theme.err or theme.accent)
    y = y + 3
  else
    row(y, "Disk free", ui.formatBytes(free)); y = y + 2
  end

  ui.text(2, y, "Open apps", theme.dim, theme.bg)
  y = y + 1
  procRects = {}
  for _, p in ipairs(hollow.processes()) do
    if y > h then break end
    ui.text(2, y, ui.trunc(p.title, w - 12), p.focused and theme.accent or theme.text, theme.bg)
    local r = ui.button(w - 7, y, "End", theme.panel, theme.err)
    r.pid = p.pid
    procRects[#procRects + 1] = r
    y = y + 1
  end
end

draw()
local timer = os.startTimer(1)
while true do
  local e, a, x, y = os.pullEvent()
  if e == "timer" and a == timer then
    draw(); timer = os.startTimer(1)
  elseif e == "mouse_click" then
    for _, r in ipairs(procRects) do
      if ui.hit(r, x, y) then hollow.kill(r.pid) end
    end
    draw()
  elseif e == "peripheral" or e == "peripheral_detach" or e == "term_resize" then
    draw()
  end
end
]] },
  { path = "hollow/apps/terminal.lua", data = [[
-- HollowOS Terminal: a CraftOS shell inside a HollowOS tab. Type 'exit' to close.
term.setBackgroundColor(colors.black)
term.setTextColor(colors.white)
term.clear()
term.setCursorPos(1, 1)
term.setTextColor(hollow.theme.accent)
print((hollow.name or "HollowOS") .. " " .. hollow.version .. " terminal")
term.setTextColor(hollow.theme.dim)
print("Type 'exit' to close this tab.")
term.setTextColor(colors.white)
-- Passing our shell as the parent stops the new shell re-running /startup.
os.run({ shell = shell }, "/rom/programs/shell.lua")
]] },
  { path = "hollow/apps/timers.lua", data = [[
-- HollowOS Timers: countdowns (real time) and daily alarms (in-game time).
local ui, theme = hollow.ui, hollow.theme
local tm = hollow.timers
local sel = nil
local rows, btns = {}, {}

if not tm then
  ui.clear(theme.bg); ui.header("Timers")
  ui.text(2, 3, "The timers service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local function clockText(h)
  local hh, mm = math.floor(h), math.floor((h % 1) * 60 + 0.5)
  if mm == 60 then hh, mm = hh + 1, 0 end
  local ampm = hh % 24 >= 12 and "PM" or "AM"
  local h12 = hh % 12; if h12 == 0 then h12 = 12 end
  return string.format("%d:%02d %s", h12, mm, ampm)
end

local function left(s)
  s = math.ceil(s)
  if s >= 3600 then return string.format("%d:%02d:%02d", math.floor(s / 3600), math.floor(s % 3600 / 60), s % 60) end
  return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

-- "5", "5m", "90s", "1h30", "1:30" (minutes:seconds) -> seconds
local function parseDuration(s)
  s = (s or ""):lower():gsub("%s", "")
  if s == "" then return end
  local m, sec = s:match("^(%d+):(%d%d)$")
  if m then return tonumber(m) * 60 + tonumber(sec) end
  local total, found = 0, false
  for n, unit in s:gmatch("(%d+%.?%d*)([hms]?)") do
    found = true
    n = tonumber(n)
    if unit == "h" then total = total + n * 3600
    elseif unit == "s" then total = total + n
    else total = total + n * 60 end -- plain numbers are minutes
  end
  if found and total > 0 then return math.floor(total) end
end

local function parseTime(s)
  s = (s or ""):lower():gsub("%s", "")
  local h, m, ap = s:match("^(%d+):?(%d*)([ap]?)m?$")
  h, m = tonumber(h), tonumber(m ~= "" and m or "0")
  if not h or not m or m > 59 then return end
  if ap == "p" and h < 12 then h = h + 12 elseif ap == "a" and h == 12 then h = 0 end
  if h > 23 then return end
  return h + m / 60
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local list = tm.list()
  ui.header("Timers", "In-game " .. textutils.formatTime(os.time(), false))
  rows = {}
  if #list == 0 then
    for i, l in ipairs(ui.wrap("No timers. New timer counts down real minutes (for a furnace, a crop, a break). New alarm goes off every in-game day at a time you pick.", w - 3)) do
      ui.text(2, 2 + i, l, theme.dim, theme.bg)
    end
  end
  for i, t in ipairs(list) do
    local y = 2 + i
    if y > h - 2 then break end
    local on = i == sel
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, w, 1, bg)
    local right, col
    if t.kind == "countdown" then
      if t.done then right, col = "DONE", colors.yellow
      else right, col = left(tm.remaining(t)), theme.ok end
      ui.text(2, y, "\7", t.done and colors.yellow or theme.ok, bg)
    else
      right, col = clockText(t.hour) .. " daily", theme.moon
      ui.text(2, y, "@", theme.moon, bg)
    end
    ui.text(4, y, ui.trunc(t.name, w - #right - 6), on and theme.onAccent or theme.text, bg)
    ui.text(w - #right, y, right, on and theme.onAccent or col, bg)
    rows[#rows + 1] = { idx = i, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "timer", label = "New timer" },
    { id = "alarm", label = "New alarm", bg = theme.bar, fg = theme.text },
  }
  local t = sel and list[sel]
  if t then
    if t.kind == "countdown" then items[#items + 1] = { id = "again", label = "Restart", bg = theme.bar, fg = theme.text } end
    items[#items + 1] = { id = "remove", label = "Remove", bg = theme.bar, fg = theme.err }
  end
  btns = ui.buttonRow(2, h, items, w)
end

local function act(id)
  if id == "timer" then
    local d = parseDuration(ui.prompt("New timer", "How long? Minutes, or like 1h30, 90s, 4:30:", "5"))
    if not d then return end
    local n = ui.prompt("New timer", "Name it:", "Timer")
    if not n or n == "" then return end
    tm.addCountdown(n, d)
  elseif id == "alarm" then
    local t = parseTime(ui.prompt("New alarm", "In-game time, like 6:00 AM or 18:30:", "6:00 AM"))
    if not t then return end
    local n = ui.prompt("New alarm", "Name it:", "Alarm")
    if not n or n == "" then return end
    tm.addAlarm(n, t)
  elseif id == "again" and sel then tm.restart(sel)
  elseif id == "remove" and sel then tm.remove(sel); sel = nil
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_timers" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      local hit = false
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then sel = (sel == r.idx) and nil or r.idx; hit = true end end
      if not hit then sel = nil end
    end
    draw()
  end
end
]] },
  { path = "hollow/apps/todo.lua", data = [[
-- HollowOS To-do: a checklist for the base (things to build, find or fix). Kept in backups.
local ui, theme = hollow.ui, hollow.theme
local FILE = "/hollow/data/todo"
local list = {}   -- { text, done, by }
local scroll, rows, btns = 0, {}, {}
local hideDone = false

local function load()
  if fs.exists(FILE) then
    local f = fs.open(FILE, "r"); list = textutils.unserialize(f.readAll()) or {}; f.close()
  end
end
local function save()
  local f = fs.open(FILE, "w"); f.write(textutils.serialize(list)); f.close()
end

local function shown()
  local out = {}
  for i, t in ipairs(list) do if not (hideDone and t.done) then out[#out + 1] = i end end
  return out
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local left = 0
  for _, t in ipairs(list) do if not t.done then left = left + 1 end end
  ui.header("To-do", left .. " to do, " .. (#list - left) .. " done")
  rows = {}
  local idx = shown()
  local top, per = 3, h - 4
  scroll = math.max(0, math.min(scroll, math.max(0, #idx - per)))
  if #list == 0 then
    ui.text(2, top, "Nothing to do. Press Add (or just start typing).", theme.dim, theme.bg)
  end
  for r = 1, per do
    local i = idx[r + scroll]
    if not i then break end
    local t = list[i]
    local y = top + r - 1
    ui.text(2, y, t.done and "[x]" or "[ ]", t.done and theme.ok or theme.moon, theme.bg)
    local by = t.by and ("  " .. t.by) or ""
    ui.text(6, y, ui.trunc(t.text, w - 7 - #by), t.done and theme.dim or theme.text, theme.bg)
    if #by > 0 then ui.text(w - #by, y, by, theme.dim, theme.bg) end
    rows[#rows + 1] = { i = i, box = { x = 1, y = y, w = 5, h = 1 }, line = { x = 6, y = y, w = w - 6, h = 1 } }
  end
  ui.text(2, h - 1, "Click [ ] to tick, the text to edit or delete.", theme.dim, theme.bg)
  ui.fill(1, h, w, 1, theme.panel)
  btns = ui.buttonRow(2, h, {
    { id = "add", label = "Add" },
    { id = "hide", label = hideDone and "Show done" or "Hide done", bg = theme.bar, fg = theme.text },
    { id = "clear", label = "Clear done", bg = theme.bar, fg = theme.err },
  }, w)
end

local function add(start)
  local t = ui.prompt("To-do", "What needs doing?", start or "")
  if t and t ~= "" then
    list[#list + 1] = { text = t, done = false, by = hollow.user and hollow.user() or nil }
    save()
  end
end

load()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "add" then add()
    elseif id == "hide" then hideDone = not hideDone
    elseif id == "clear" then
      for i = #list, 1, -1 do if list[i].done then table.remove(list, i) end end
      save()
    else
      for _, r in ipairs(rows) do
        if ui.hit(r.box, x, y) then list[r.i].done = not list[r.i].done; save()
        elseif ui.hit(r.line, x, y) then
          local c = ui.choose(list[r.i].text, { "Edit", "Delete" })
          if c == 1 then
            local t = ui.prompt("Edit", nil, list[r.i].text)
            if t and t ~= "" then list[r.i].text = t; save() end
          elseif c == 2 then table.remove(list, r.i); save() end
        end
      end
    end
    draw()
  elseif e == "char" then add(a); draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/trains.lua", data = [[
-- HollowOS Trains: Create train stations connected to this computer. Which train is at each
-- station, arriving or on its way, its schedule, and a log of arrivals and departures.
-- Tap a station to rename it or its train, or to send the train somewhere.
local ui, theme = hollow.ui, hollow.theme
local cr = hollow.create
local btns, rows = {}, {}
local page = "stations" -- or "log"
local scroll = 0

local function status(s)
  if s.present then return "TRAIN HERE", colors.black, colors.lime end
  if s.imminent then return "ARRIVING", colors.black, colors.yellow end
  if s.enroute then return "ON ITS WAY", colors.black, colors.lightBlue end
  return "EMPTY", theme.text, theme.panel
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, rows = {}, {}
  if not cr then ui.header("Trains"); ui.text(2, 3, "The Create service isn't running.", theme.err, theme.bg); return end
  local list = cr.stations
  if page == "log" then
    ui.header("Trains", "arrivals and departures")
    local per = h - 3
    scroll = math.max(0, math.min(scroll, math.max(0, #cr.log - per)))
    if #cr.log == 0 then ui.text(2, 3, "Nothing yet.", theme.dim, theme.bg) end
    for i = 1, per do
      local l = cr.log[i + scroll]
      if not l then break end
      ui.text(2, 2 + i, l.time, theme.dim, theme.bg)
      ui.text(3 + #l.time, 2 + i, ui.trunc(l.station .. ": " .. l.text, w - #l.time - 3), theme.text, theme.bg)
    end
  else
    ui.header("Trains", #list > 0 and (#list .. " station" .. (#list == 1 and "" or "s")) or nil)
    if #list == 0 then
      local text = "No train stations yet. Put a ComputerCraft computer (or a wired modem) against a Create Train Station: it shows up here, with the train that's there or on its way."
      for i, l in ipairs(ui.wrap(text, w - 3)) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    end
    local per = math.floor((h - 3) / 3)
    scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
    local y = 3
    for i = scroll + 1, #list do
      if y + 1 > h - 1 then break end
      local s = list[i]
      local st, fg, bg = status(s)
      ui.fill(1, y, w, 1, theme.panel)
      ui.text(2, y, ui.trunc(s.station, w - #st - 5), theme.text, theme.panel)
      ui.text(w - #st - 1, y, " " .. st .. " ", fg, bg)
      local line
      if s.train then
        line = s.train
        if s.present and s.stops and #s.stops > 0 then line = line .. "  \26 " .. table.concat(s.stops, ", ") end
        if s.present and not s.hasSchedule then line = line .. "  (no schedule)" end
      elseif s.assembling then line = "Assembly mode"
      else line = "Waiting for a train" end
      ui.text(2, y + 1, ui.trunc(line, w - 2), s.train and theme.text or theme.dim, theme.bg)
      rows[#rows + 1] = { y1 = y, y2 = y + 1, s = s }
      y = y + 3
    end
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "stations", label = "Stations", bg = page == "stations" and theme.accent or theme.bg, fg = page == "stations" and theme.onAccent or theme.text },
    { id = "log", label = "Log", bg = page == "log" and theme.accent or theme.bg, fg = page == "log" and theme.onAccent or theme.text },
    { id = "arrivals", label = "Pop-ups: " .. (hollow.config.create.arrivals and "on" or "off"), bg = theme.bg, fg = theme.text },
  }
  btns = ui.buttonRow(2, h, items, w)
end

-- every station name HollowOS knows, for picking where to send a train
local function knownStations(except)
  local names, seen = {}, {}
  for _, s in ipairs(cr.stations) do
    if s.station ~= except and not seen[s.station] then seen[s.station] = true; names[#names + 1] = s.station end
  end
  for _, l in ipairs(cr.log) do
    if l.station ~= except and not seen[l.station] then seen[l.station] = true; names[#names + 1] = l.station end
  end
  return names
end

local function sendMenu(s)
  local route = {}
  while true do
    local opts = knownStations()
    opts[#opts + 1] = "Type a station's name..."
    local title = #route == 0 and "Send " .. (s.train or "the train") .. " to" or ("Then (" .. table.concat(route, ", ") .. ")")
    if #route > 0 then opts[#opts + 1] = "That's all: go" end
    local i = ui.choose(title, opts)
    if not i then return end
    local pick = opts[i]
    if pick == "That's all: go" then break end
    if pick == "Type a station's name..." then
      pick = ui.prompt("Station", "The station's name, exactly as in Create:", "")
      if not pick or pick == "" then return end
    end
    route[#route + 1] = pick
  end
  local how = ui.choose(table.concat(route, ", "), { "Once", "Over and over" })
  if not how then return end
  local ok, err = cr.sendTrain(s, route, 5, how == 2)
  if ok then hollow.notify((s.train or "The train") .. " is off to " .. route[1], 4)
  else ui.alert("Couldn't send it", tostring(err)) end
end

local function stationMenu(s)
  local opts = {}
  local acts = {}
  if s.present then
    opts[#opts + 1] = "Send " .. (s.train or "the train") .. " somewhere"; acts[#acts + 1] = "send"
    opts[#opts + 1] = "Rename the train"; acts[#acts + 1] = "train"
  end
  opts[#opts + 1] = "Rename the station"; acts[#acts + 1] = "station"
  if s.present and s.stops and #s.stops > 0 then
    opts[#opts + 1] = "Its schedule: " .. table.concat(s.stops, ", ") .. (s.cyclic and " (repeats)" or ""); acts[#acts + 1] = "none"
  end
  local i = ui.choose(s.station, opts)
  if not i then return end
  local a = acts[i]
  if a == "send" then sendMenu(s)
  elseif a == "train" then
    local n = ui.prompt("Rename train", "A new name for " .. (s.train or "the train") .. ":", s.train or "")
    if n and n ~= "" then local ok, err = cr.renameTrain(s, n); if not ok then ui.alert("Couldn't rename it", tostring(err)) end end
  elseif a == "station" then
    local n = ui.prompt("Rename station", "A new name for this station:", s.station)
    if n and n ~= "" then local ok, err = cr.renameStation(s, n); if not ok then ui.alert("Couldn't rename it", tostring(err)) end end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_create" or e == "term_resize" then draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "stations" or id == "log" then page, scroll = id, 0
    elseif id == "arrivals" then
      hollow.config.create.arrivals = not hollow.config.create.arrivals
      hollow.saveConfig()
    elseif not id and page == "stations" then
      for _, r in ipairs(rows) do
        if y >= r.y1 and y <= r.y2 then stationMenu(r.s); break end
      end
    end
    draw()
  end
end
]] },
  { path = "hollow/apps/trash.lua", data = [[
-- HollowOS Recycle Bin: put deleted files back, or delete them for good.
local ui, theme = hollow.ui, hollow.theme
local trash = dofile("/hollow/lib/trash.lua")
local list, sel, scroll = {}, nil, 0
local rows, btns = {}, {}

local function sizeText(n)
  if n >= 1024 then return math.floor(n / 1024 + 0.5) .. "K" end
  return n .. " B"
end

local function draw()
  local w, h = term.getSize()
  list = trash.list()
  local total = 0
  for _, e in ipairs(list) do total = total + (e.size or 0) end
  ui.clear(theme.bg)
  ui.header("Recycle Bin", #list == 0 and "empty" or (#list .. " item" .. (#list == 1 and "" or "s") .. ", " .. sizeText(total)))
  rows = {}
  if #list == 0 then
    for i, l in ipairs(ui.wrap("Nothing here. Files you delete in Files or Images come here first, so you can put them back. When the computer runs short of room, the oldest ones are emptied.", w - 3)) do
      ui.text(2, 2 + i, l, theme.dim, theme.bg)
    end
  end
  local per = h - 3
  scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
  for i = 1, per do
    local e = list[i + scroll]
    if not e then break end
    local y = 2 + i
    local on = sel == i + scroll
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, w, 1, bg)
    local right = sizeText(e.size or 0) .. "  " .. (e.time or "")
    ui.text(2, y, e.dir and "\16" or " ", theme.moon, bg)
    ui.text(4, y, ui.trunc(e.from, w - #right - 6), on and theme.onAccent or theme.text, bg)
    ui.text(w - #right, y, right, on and theme.onAccent or theme.dim, bg)
    rows[#rows + 1] = { idx = i + scroll, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {}
  if sel and list[sel] then
    items[#items + 1] = { id = "restore", label = "Put back" }
    items[#items + 1] = { id = "remove", label = "Delete for good", bg = theme.bar, fg = theme.err }
  end
  if #list > 0 then items[#items + 1] = { id = "empty", label = "Empty the bin", bg = theme.bar, fg = theme.err } end
  btns = ui.buttonRow(2, h, items, w)
end

local function act(id)
  local e = sel and list[sel]
  if id == "restore" and e then
    local ok, where = trash.restore(e)
    if ok then hollow.notify("Put back: " .. where, 3) else ui.alert("Recycle Bin", where) end
    sel = nil
  elseif id == "remove" and e then
    if ui.confirm("Delete for good", "Delete " .. e.name .. "? It can't be brought back.", "Delete", true) then trash.remove(e); sel = nil end
  elseif id == "empty" then
    if ui.confirm("Empty the bin", "Delete everything in the Recycle Bin for good?", "Empty", true) then trash.empty(); sel = nil end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_trash" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      local hit = nil
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then hit = r.idx end end
      sel = (hit and hit ~= sel) and hit or nil
    end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  end
end
]] },
  { path = "hollow/apps/turbines.lua", data = [[
-- HollowOS Turbines: watch Mekanism Industrial Turbines. One turbine at a time, in detail;
-- with more than one, the arrows (or tapping the name) switch between them.
local ui, theme = hollow.ui, hollow.theme
local tb = hollow.turbines
local btns = {}
local index = 1
-- opened from Reactors with a turbine's valve name: start on that one
local start = ...
if type(start) == "string" and tb then
  for i, t in ipairs(tb.list) do if t.name == start then index = i end end
end

local function short(n)
  n = n or 0
  if n >= 1e9 then return string.format("%.2fG", n / 1e9) end
  if n >= 1e6 then return string.format("%.2fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fk", n / 1e3) end
  if n >= 10 then return tostring(math.floor(n + 0.5)) end
  return string.format("%.1f", n)
end
local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end

local function bar(x, y, w, frac, col)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, col)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns = {}
  if not tb then ui.header("Turbines"); ui.text(2, 3, "The turbines service isn't running.", theme.err, theme.bg); return end
  local list = tb.list
  if #list == 0 then
    ui.header("Turbines")
    local lines = ui.wrap("No turbines yet. Put a Turbine Valve in an Industrial Turbine's wall and connect it to this computer: touching it, or through wired modems (right-click each modem so it turns red).", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    return
  end
  index = math.max(1, math.min(index, #list))
  local t = list[index]
  ui.header("Turbines", #list > 1 and (short(tb.production) .. " FE/t from " .. #list) or nil)

  -- which turbine, and its status
  local status, fg, bg
  if not t.formed then status, fg, bg = "NOT FORMED", theme.text, theme.panel
  elseif t.steam > 0.95 and t.dumping == "IDLE" then status, fg, bg = "STEAM FULL", colors.white, colors.orange
  elseif t.spinning then status, fg, bg = "SPINNING", colors.black, colors.lightBlue
  else status, fg, bg = "IDLE", theme.text, theme.panel end
  ui.fill(1, 2, w, 1, bg)
  local name = t.label .. (#list > 1 and ("  (" .. index .. " of " .. #list .. ")") or "")
  ui.text(2, 2, ui.trunc(name, w - #status - 4), fg, bg)
  ui.text(w - #status, 2, status, fg, bg)

  if not t.formed then
    for i, l in ipairs(ui.wrap("Finish building it: the valve can't see a whole turbine.", w - 3)) do ui.text(2, 3 + i, l, theme.dim, theme.bg) end
  else
    local y = 4
    local labelW, valueW = 11, 21
    local function row(label, value, frac, col)
      if y > h - 2 then return end
      ui.text(2, y, label, theme.dim, theme.bg)
      local bw = w - labelW - valueW - 3
      if frac and bw >= 4 then bar(labelW + 2, y, bw, frac, col) end
      ui.text(w - #value, y, value, theme.text, theme.bg)
      y = y + 1
    end
    row("Power", short(t.production) .. " / " .. short(t.maxProduction) .. " FE/t", t.maxProduction > 0 and t.production / t.maxProduction or 0, theme.ok)
    row("Steam flow", short(t.flow) .. " / " .. short(t.maxFlow) .. " mB/t", t.maxFlow > 0 and t.flow / t.maxFlow or 0, colors.cyan)
    row("Steam tank", pct(t.steam), t.steam, t.steam > 0.95 and colors.orange or colors.lightGray)
    row("Buffer", short(t.energy) .. " / " .. short(t.maxEnergy) .. " FE", t.maxEnergy > 0 and t.energy / t.maxEnergy or 0, colors.yellow)
    y = y + 1
    if y <= h - 2 then ui.text(2, y, "Steam in " .. short(t.steamIn) .. " mB/t", theme.dim, theme.bg); y = y + 1 end
    if y <= h - 2 then
      ui.text(2, y, ui.trunc(t.blades .. " blades, " .. t.coils .. " coils, " .. t.vents .. " vents" ..
        (t.condensers > 0 and (", " .. t.condensers .. " condensers") or ""), w - 2), theme.dim, theme.bg)
      y = y + 1
    end
    -- the most useful hint for what it's doing
    local hint
    if t.steam > 0.95 and t.dumping == "IDLE" then hint = "The steam tank is full: add vents or blades, or dump the extra steam."
    elseif t.maxEnergy > 0 and t.energy >= t.maxEnergy * 0.99 then hint = "The energy buffer is full, so it has stopped making power: take power out."
    elseif t.maxFlow > 0 and t.steamIn > t.maxFlow then hint = "More steam is coming in than it can use: add vents."
    elseif t.maxProduction > 0 and t.flow > 0 and t.production < t.maxProduction * 0.2 then hint = "Running well under its maximum: it needs more steam." end
    if hint and y + 1 <= h - 2 then
      y = y + 1
      for _, l in ipairs(ui.wrap(hint, w - 3)) do
        if y <= h - 2 then ui.text(2, y, l, colors.orange, theme.bg); y = y + 1 end
      end
    end
  end

  ui.fill(1, h, w, 1, theme.panel)
  local items = {}
  if #list > 1 then
    items[#items + 1] = { id = "prev", label = "\17", bg = theme.bg, fg = theme.text }
    items[#items + 1] = { id = "next", label = "\16", bg = theme.bg, fg = theme.text }
  end
  if t.formed then
    items[#items + 1] = { id = "steam", label = "Extra steam: " .. (tb.DUMPING_NAMES[t.dumping] or t.dumping):lower(), bg = theme.bg, fg = theme.text }
  end
  if #items > 0 then btns = ui.buttonRow(2, h, items, w) end
end

local function act(id)
  local t = tb.list[index]
  if id == "prev" then index = index - 1; if index < 1 then index = #tb.list end
  elseif id == "next" then index = index % #tb.list + 1
  elseif id == "steam" and t then
    local modes = { "IDLE", "DUMPING_EXCESS", "DUMPING" }
    local opts = {}
    for i, m in ipairs(modes) do opts[i] = (t.dumping == m and "\7 " or "  ") .. tb.DUMPING_NAMES[m] end
    local i = ui.choose(t.label .. ": extra steam", opts)
    if i then
      local ok, err = tb.setDumping(t, modes[i])
      if not ok then ui.alert(t.label, "Couldn't change it: " .. tostring(err)) end
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_turbines" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id); draw()
    elseif y == 2 and tb and #tb.list > 1 then act("next"); draw() end
  elseif e == "mouse_scroll" and tb and #tb.list > 1 then act(a > 0 and "next" or "prev"); draw()
  elseif e == "key" and tb and #tb.list > 1 then
    if a == keys.left then act("prev"); draw() elseif a == keys.right then act("next"); draw() end
  end
end
]] },
  { path = "hollow/apps/turtles.lua", data = [[
-- HollowOS Turtles: every turtle running HollowOS with the same share code (Alerts > Share).
-- See fuel, items and position; drive them; start a mining program.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local PROTOCOL = "hollow_turtle"
local turtles, order = {}, {}      -- id -> status (+ seen = os.clock())
local sel, seq = nil, 0
local pending = nil                -- { seq, to, msg, tries, timer }
local note = nil                   -- { text, ok, untilT }
local rows, btns, pad = {}, {}, {}

local function code() return cfg.share and cfg.share.code end

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
  return rednet.isOpen()
end

local function remember(st)
  if type(st) ~= "table" or not st.id then return end
  if not turtles[st.id] then order[#order + 1] = st.id end
  st.seen = os.clock()
  turtles[st.id] = st
end

local function send(id, msg)
  if pending then return end -- one at a time, so moves happen in order
  seq = seq + 1
  msg.kind, msg.code, msg.to, msg.seq = "command", code(), id, seq
  pending = { seq = seq, to = id, msg = msg, tries = 1, timer = os.startTimer(1.5) }
  rednet.send(id, msg, PROTOCOL)
end

local function fuelText(t)
  if t.fuel == "unlimited" then return "unlimited" end
  return tostring(t.fuel)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local live = 0
  for _, id in ipairs(order) do if os.clock() - turtles[id].seen < 20 then live = live + 1 end end
  ui.header("Turtles", live .. " online")
  rows, pad = {}, {}
  if not code() then
    for i, l in ipairs(ui.wrap("Set a share code first: Alerts > Share on this computer, and the same code on each turtle running HollowOS (Alerts > Share there too). Each needs a wireless or ender modem.", w - 3)) do
      ui.text(2, 2 + i, l, theme.dim, theme.bg)
    end
    btns = {}
    return
  end
  if #order == 0 then
    for i, l in ipairs(ui.wrap("Listening... Turtles running HollowOS with the same share code and a modem show up here within a few seconds.", w - 3)) do
      ui.text(2, 2 + i, l, theme.dim, theme.bg)
    end
  end
  -- the list (left, or the top on narrow screens)
  local wide = w >= 44
  local listW = wide and 22 or w
  local maxRows = wide and (h - 3) or math.min(#order, 4)
  for i, id in ipairs(order) do
    if i > maxRows then break end
    local t = turtles[id]
    local y = 2 + i
    local on = sel == id
    local stale = os.clock() - t.seen > 20
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, listW, 1, bg)
    ui.text(2, y, "\7", stale and theme.dim or (t.busy and colors.yellow or theme.ok), bg)
    ui.text(4, y, ui.trunc(t.label, listW - 4), on and theme.onAccent or (stale and theme.dim or theme.text), bg)
    rows[#rows + 1] = { id = id, x = 1, y = y, w = listW, h = 1 }
  end
  -- details and controls for the selected turtle
  local t = sel and turtles[sel]
  btns = {}
  if not t then return end
  local x0 = wide and (listW + 2) or 2
  local y = wide and 3 or (3 + maxRows + 1)
  local dw = w - x0
  local function line(label, value, col)
    if y > h - 1 then return end
    ui.text(x0, y, label, theme.dim, theme.bg)
    ui.text(x0 + 9, y, ui.trunc(tostring(value), dw - 9), col or theme.text, theme.bg)
    y = y + 1
  end
  local lowFuel = type(t.fuel) == "number" and t.fuel < 100
  line("Fuel", fuelText(t), lowFuel and theme.err or theme.ok)
  line("Items", t.items .. " in " .. t.slots .. "/16 slots")
  line("Slot", t.selected .. (t.holding and (" " .. (t.holding:match(":(.+)$") or t.holding)) or ""))
  line("Where", t.pos and (t.pos.x .. ", " .. t.pos.y .. ", " .. t.pos.z) or "no GPS")
  line("Doing", t.busy or "idle", t.busy and colors.yellow or theme.dim)
  if os.clock() - t.seen > 20 then line("Seen", math.floor(os.clock() - t.seen) .. "s ago", theme.err) end
  y = y + 1
  -- the driving pad
  --      [Up]  [ ^ ]  [Dn]
  --      [ < ] [ v ]  [ > ]
  local keys_ = {
    { { "up", "Up" }, { "forward", "\24" }, { "down", "Dn" } },
    { { "left", "\27" }, { "back", "\25" }, { "right", "\26" } },
    { { "digUp", "Dig\24" }, { "dig", "Dig" }, { "digDown", "Dig\25" } },
  }
  for r, row in ipairs(keys_) do
    if y + r - 1 > h - 1 then break end
    for c, k in ipairs(row) do
      local bx = x0 + (c - 1) * 6
      local isDig = r == 3
      ui.fill(bx, y + r - 1, 5, 1, isDig and colors.orange or theme.panel)
      ui.text(bx + math.floor((5 - #k[2]) / 2), y + r - 1, k[2], isDig and colors.black or theme.text, isDig and colors.orange or theme.panel)
      pad[#pad + 1] = { cmd = k[1], x = bx, y = y + r - 1, w = 5, h = 1 }
    end
  end
  if note and os.clock() < note.untilT and y + 3 <= h - 1 then
    ui.text(x0, y + 3, ui.trunc(note.text, dw), note.ok and theme.ok or theme.err, theme.bg)
  end
  if pending then ui.text(w - 4, 2, "...", colors.yellow, theme.bg) end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "refuel", label = "Refuel" },
    { id = "run", label = "Run", bg = theme.bar, fg = theme.text },
  }
  if t.busy then items[#items + 1] = { id = "stop", label = "Stop", bg = theme.err, fg = colors.white } end
  items[#items + 1] = { id = "slot", label = "Slot", bg = theme.bar, fg = theme.text }
  btns = ui.buttonRow(2, h, items, w)
end

local function act(id)
  if not sel then return end
  if id == "refuel" then send(sel, { cmd = "refuel" })
  elseif id == "stop" then send(sel, { cmd = "stop" })
  elseif id == "slot" then
    local s = tonumber(ui.prompt("Select slot", "Slot 1 to 16:", tostring(turtles[sel].selected or 1)))
    if s then send(sel, { cmd = "select", slot = s }) end
  elseif id == "run" then
    local progs = {
      { "excavate", "Excavate: dig a square hole to bedrock", "Width of the square:", "8" },
      { "tunnel", "Tunnel: 3x2 tunnel forward", "How long?", "16" },
      { "refuel", "Refuel from its inventory", nil },
      { "go", "Go: moves like 'forward 5 up 2'", "Moves (like: forward 5 up 2):", "forward 5" },
      { "turn", "Turn: 'left' or 'right 2'", "Turns:", "left" },
      { "dance", "Dance", nil },
    }
    local opts = {}
    for i, p in ipairs(progs) do opts[i] = p[2] end
    local i = ui.choose("Run on " .. turtles[sel].label, opts)
    if not i then return end
    local p = progs[i]
    local args = {}
    if p[3] then
      local a = ui.prompt(p[1], p[3], p[4])
      if not a or a == "" then return end
      for word in a:gmatch("%S+") do args[#args + 1] = word end
    end
    send(sel, { cmd = "run", program = p[1], args = args })
  end
end

local KEYMAP = { [keys.w] = "forward", [keys.s] = "back", [keys.a] = "left", [keys.d] = "right",
  [keys.space] = "up", [keys.leftShift] = "down", [keys.e] = "dig", [keys.r] = "digUp", [keys.f] = "digDown" }

openModems()
draw()
local redraw = os.startTimer(2)
while true do
  local e, a, b, c = os.pullEvent()
  if e == "rednet_message" and c == PROTOCOL and type(b) == "table" and code() and b.code == code() then
    if b.kind == "status" then remember(b)
    elseif b.kind == "reply" and pending and b.seq == pending.seq then
      remember(b.status)
      local info = b.info or (b.ok and "Done" or "Couldn't")
      note = { text = (b.ok and "" or "Blocked: ") .. tostring(info), ok = b.ok, untilT = os.clock() + 3 }
      if b.ok and pending.msg.cmd ~= "run" and not b.info then note = nil end
      pending = nil
    end
    draw()
  elseif e == "timer" and pending and a == pending.timer then
    if pending.tries >= 3 then
      note = { text = "No answer from the turtle", ok = false, untilT = os.clock() + 4 }
      pending = nil
    else
      pending.tries = pending.tries + 1
      pending.timer = os.startTimer(1.5)
      rednet.send(pending.to, pending.msg, PROTOCOL)
    end
    draw()
  elseif e == "timer" and a == redraw then
    openModems(); draw(); redraw = os.startTimer(2)
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, b, c)
    if id then act(id)
    else
      local hit = false
      for _, p in ipairs(pad) do if ui.hit(p, b, c) then send(sel, { cmd = p.cmd }); hit = true end end
      if not hit then for _, r in ipairs(rows) do if ui.hit(r, b, c) then sel = r.id end end end
    end
    draw()
  elseif e == "key" and sel and KEYMAP[a] then
    send(sel, { cmd = KEYMAP[a] }); draw()
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/whatsnew.lua", data = [[
-- HollowOS What's New: the changelog, one release at a time.
local ui, theme = hollow.ui, hollow.theme
local ok, log = pcall(dofile, "/hollow/lib/changelog.lua")
if not ok or type(log) ~= "table" then log = {} end

local idx, scroll = 1, 0
for i, r in ipairs(log) do if r.version == hollow.version then idx = i end end
local btns, lines = {}, {}

-- the release as coloured lines, wrapped to the screen
local function build(w)
  lines = {}
  local r = log[idx]
  if not r then return end
  local function add(text, fg, indent)
    for _, l in ipairs(ui.wrap(text, w - 2 - (indent or 0))) do
      lines[#lines + 1] = { text = string.rep(" ", indent or 0) .. l, fg = fg }
    end
  end
  lines[#lines + 1] = { text = (hollow.name or "HollowOS") .. " " .. r.version .. (r.version == hollow.version and "  (this version)" or ""), fg = theme.moon }
  lines[#lines + 1] = { text = "" }
  lines[#lines + 1] = { text = "Summary", fg = theme.text }
  add(r.summary or "", theme.dim, 2)
  local function section(name, list, colour)
    lines[#lines + 1] = { text = "" }
    lines[#lines + 1] = { text = name, fg = colour }
    if not list or #list == 0 then add("- Nothing.", theme.dim, 2); return end
    for _, item in ipairs(list) do
      add("\7 " .. item[1], theme.text, 2)
      add(item[2] or "", theme.dim, 6)
    end
  end
  section("Added", r.added, theme.ok)
  section("Changed", r.changed, colors.yellow)
  section("Removed", r.removed, theme.err)
end

local function draw()
  local w, h = term.getSize()
  build(w)
  ui.clear(theme.bg)
  ui.header("What's New", #log > 0 and (idx .. " of " .. #log) or "")
  local rows = h - 3
  scroll = math.max(0, math.min(scroll, math.max(0, #lines - rows)))
  for i = 1, rows do
    local l = lines[i + scroll]
    if not l then break end
    ui.text(2, 1 + i, l.text, l.fg or theme.text, theme.bg)
  end
  if #log == 0 then ui.text(2, 3, "No changelog found.", theme.err, theme.bg) end
  if #lines > rows then
    local s = (scroll + rows < #lines) and "\31 more" or ""
    ui.text(w - #s, h - 1, s, theme.dim, theme.bg)
  end
  ui.fill(1, h, w, 1, theme.panel)
  btns = ui.buttonRow(2, h, {
    { id = "newer", label = "\17 Newer", bg = idx > 1 and theme.accent or theme.bar, fg = idx > 1 and theme.onAccent or theme.dim },
    { id = "older", label = "Older \16", bg = idx < #log and theme.accent or theme.bar, fg = idx < #log and theme.onAccent or theme.dim },
  }, w)
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "newer" and idx > 1 then idx, scroll = idx - 1, 0
    elseif id == "older" and idx < #log then idx, scroll = idx + 1, 0 end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif e == "key" then
    if a == keys.down then scroll = scroll + 1
    elseif a == keys.up then scroll = math.max(0, scroll - 1)
    elseif a == keys.left and idx > 1 then idx, scroll = idx - 1, 0
    elseif a == keys.right and idx < #log then idx, scroll = idx + 1, 0 end
    draw()
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/world.lua", data = [[
-- HollowOS World: weather, moon, biome and light from an Advanced Peripherals Environment Detector.
local ui, theme = hollow.ui, hollow.theme

local function detector()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "environmentDetector" then return n end
  end
end

local function call(n, m, ...)
  local ok, v = pcall(peripheral.call, n, m, ...)
  if ok then return v end
  return nil
end

local function pretty(id)
  id = tostring(id or "?")
  local n = (id:match(":(.+)$") or id):gsub("_", " ")
  return (n:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end

local MOON_ART = { "( )", "(  ", "(| ", "(||", "(O)", "||)", " |)", "  )" }

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local d = detector()
  ui.header("World", d and "Environment Detector" or "no detector")
  if not d then
    for i, l in ipairs(ui.wrap("Connect an Advanced Peripherals Environment Detector to this computer (touching it, or by wired modem) to see the weather, moon phase, biome and light here. Automate can then react to rain and thunderstorms.", w - 3)) do
      ui.text(2, 2 + i, l, theme.dim, theme.bg)
    end
    return
  end
  local y = 3
  -- weather, big
  local thunder, rain = call(d, "isThunder"), call(d, "isRaining")
  local weather, bg, fg = "CLEAR", colors.yellow, colors.black
  if thunder then weather, bg, fg = "THUNDERSTORM", colors.purple, colors.white
  elseif rain then weather, bg, fg = "RAIN", colors.blue, colors.white end
  ui.fill(1, y, w, 1, bg); ui.center(y, weather, fg, bg)
  y = y + 2
  local function row(label, value, col)
    if value == nil or y > h then return end
    ui.text(2, y, label, theme.dim, theme.bg)
    ui.text(16, y, ui.trunc(tostring(value), w - 16), col or theme.text, theme.bg)
    y = y + 1
  end
  local t = os.time()
  row("Time", textutils.formatTime(t, false) .. ((t >= 18.5 or t < 5.5) and "  (night)" or "  (day)"))
  local moonId = call(d, "getMoonId")
  local moonName = call(d, "getMoonName")
  if moonId or moonName then
    row("Moon", (moonId and MOON_ART[(moonId % 8) + 1] .. "  " or "") .. pretty(moonName or ("phase " .. tostring(moonId))), theme.moon)
  end
  row("Biome", call(d, "getBiome") and pretty(call(d, "getBiome")))
  row("Dimension", pretty(call(d, "getDimension") or call(d, "getDimensionName")))
  local sky, block = call(d, "getSkyLightLevel"), call(d, "getBlockLightLevel")
  if sky or block then
    local mobs = block and block == 0 and (not sky or sky < 8)
    row("Light", "sky " .. tostring(sky or "?") .. ", block " .. tostring(block or "?") .. (mobs and "  (mobs can spawn)" or ""), mobs and theme.err or theme.text)
  end
  local slime = call(d, "isSlimeChunk")
  if slime ~= nil then row("Slime chunk", slime and "Yes" or "No", slime and theme.ok or theme.dim) end
  local sleep = call(d, "canSleepHere")
  if sleep ~= nil then row("Can sleep", sleep and "Yes" or "Not now", sleep and theme.ok or theme.dim) end
end

draw()
local timer = os.startTimer(2)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then draw(); timer = os.startTimer(2)
  elseif e == "term_resize" or e == "peripheral" or e == "peripheral_detach" then draw() end
end
]] },
  { path = "hollow/lib/camimg.lua", data = [=[
-- HollowOS: draws a camera's picture. A frame from a Hollow Cameras camera is a list of rows of
-- blit colour characters ("0"-"f"), one character per pixel.
--
-- Normal: one pixel per character cell. Sharp: the frame is asked for at 2x the width and 3x the
-- height, and each 2x3 block of pixels becomes one of ComputerCraft's block-drawing characters
-- (128-159) in its two most common colours, so the picture has six times the detail.
local M = {}

-- ComputerCraft's default colours, for picking the nearer of two colours
local RGB = {
  ["0"] = { 240, 240, 240 }, ["1"] = { 242, 178, 51 }, ["2"] = { 229, 127, 216 }, ["3"] = { 153, 178, 242 },
  ["4"] = { 222, 222, 108 }, ["5"] = { 127, 204, 25 }, ["6"] = { 242, 178, 204 }, ["7"] = { 76, 76, 76 },
  ["8"] = { 153, 153, 153 }, ["9"] = { 76, 153, 178 }, ["a"] = { 178, 102, 229 }, ["b"] = { 51, 102, 204 },
  ["c"] = { 127, 102, 76 }, ["d"] = { 87, 166, 78 }, ["e"] = { 204, 76, 76 }, ["f"] = { 17, 17, 17 },
}
M.RGB = RGB
local BIT = { 1, 2, 4, 8, 16 }

local function dist(a, b)
  local p, q = RGB[a] or RGB.f, RGB[b] or RGB.f
  return (p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2
end

local function px(row, i)
  local c = row and row:sub(i, i) or ""
  if c == "" or not RGB[c] then return "f" end
  return c
end

-- Can a w x h area be drawn sharp? (the camera gives at most 164 x 81 pixels)
function M.canSharp(w, h, maxW, maxH) return w * 2 <= (maxW or 164) and h * 3 <= (maxH or 81) end

-- The size to ask the camera for, to fill w x h cells
function M.request(w, h, sharp)
  if sharp and M.canSharp(w, h) then return w * 2, h * 3, true end
  return math.min(w, 164), math.min(h, 81), false
end

-- Turns a frame into w x h lines of { text, fg, bg } for term.blit
function M.lines(rows, w, h, sharp)
  local out = {}
  rows = rows or {}
  if not sharp then
    for y = 1, h do
      local r = rows[y] or ""
      local c = {}
      for x = 1, w do c[x] = px(r, x) end
      local s = table.concat(c)
      out[y] = { string.rep(" ", w), s, s }
    end
    return out
  end
  for cy = 1, h do
    local r1, r2, r3 = rows[cy * 3 - 2], rows[cy * 3 - 1], rows[cy * 3]
    local t, f, b = {}, {}, {}
    for cx = 1, w do
      local i = cx * 2 - 1
      local p = { px(r1, i), px(r1, i + 1), px(r2, i), px(r2, i + 1), px(r3, i), px(r3, i + 1) }
      local count = {}
      for k = 1, 6 do count[p[k]] = (count[p[k]] or 0) + 1 end
      -- the two most common colours (ties go to the earlier pixel, so it's stable)
      local c1, c2, n1, n2 = nil, nil, 0, 0
      for k = 1, 6 do
        local c = p[k]
        local n = count[c]
        if c ~= c1 and c ~= c2 then
          if n > n1 then c2, n2 = c1, n1; c1, n1 = c, n
          elseif n > n2 then c2, n2 = c, n end
        end
      end
      if not c2 then
        t[cx], f[cx], b[cx] = " ", c1, c1
      else
        local q = {}
        for k = 1, 6 do
          local c = p[k]
          if c ~= c1 and c ~= c2 then c = dist(c, c1) <= dist(c, c2) and c1 or c2 end
          q[k] = c
        end
        -- the bottom-right pixel is always the background colour of these characters
        local bgc = q[6]
        local fgc = bgc == c1 and c2 or c1
        local bits = 0
        for k = 1, 5 do if q[k] == fgc then bits = bits + BIT[k] end end
        t[cx], f[cx], b[cx] = string.char(128 + bits), fgc, bgc
      end
    end
    out[cy] = { table.concat(t), table.concat(f), table.concat(b) }
  end
  return out
end

-- Draws a frame at x, y in a w x h area of the current terminal
function M.draw(x, y, w, h, rows, sharp)
  if w < 1 or h < 1 then return end
  for i, l in ipairs(M.lines(rows, w, h, sharp)) do
    term.setCursorPos(x, y + i - 1)
    term.blit(l[1], l[2], l[3])
  end
end

-- A .bimg picture of a frame (for Images), in the camera's real colours
function M.bimg(rows, w, h, sharp, title)
  local frame = {}
  for i, l in ipairs(M.lines(rows, w, h, sharp)) do frame[i] = l end
  local pal = {}
  local keys = "0123456789abcdef"
  for i = 0, 15 do
    local c = RGB[keys:sub(i + 1, i + 1)]
    pal[i] = { c[1] / 255, c[2] / 255, c[3] / 255 }
  end
  frame.palette = pal
  return textutils.serialize({ frame, version = "1.0.0", title = title or "Camera snapshot", creator = "HollowOS" }, { compact = true })
end

return M
]=] },
  { path = "hollow/lib/changelog.lua", data = [[
-- HollowOS changelog, newest first. Shown in the What's New app, and once after each update.
-- Each release: version, summary, and lists of { title, text } for added, changed and removed.
return {
  {
    version = "1.44.0",
    summary = "Stargate extras: a DHD to dial glyph by glyph, a Gate Book shared between your bases, and a Gate Network map.",
    added = {
      { "DHD", "Press 6 to 8 glyphs and DIAL; the point of origin is added for you. An address that's in the book shows its name as you type. Save adds it to the gate's address book." },
      { "Gate Book", "Every address in your gate's book with its glyphs, world and place. Your other bases' books are shared over the network: dial their addresses straight away, or add them to your gate's book." },
      { "Gate Network", "A map of every gate around yours: starred ones yellow, ones in your world cyan, and the live connection glowing red. Tap a gate to dial it. Also a Gate network map monitor board." },
    },
    changed = {
      { "Gate errors", "When the dialing computer turns a command down (a bad address, one already in the book), HollowOS says why instead of showing the gate as disconnected." },
      { "SGC program", "These need the updated SGC dialing program (run its installer again): it now takes dialing by glyphs, sends its address book, and takes new addresses." },
    },
    removed = {},
  },
  {
    version = "1.43.0",
    summary = "More Mekanism: Boilers, SPS and Digital Miner apps.",
    added = {
      { "Boilers app", "Thermoelectric Boilers: steam made against the most it can make, temperature, and the water, steam and coolant tanks. Warns when the water is nearly gone or the steam tank is full, and says why it isn't boiling." },
      { "SPS app", "Supercritical Phase Shifters: antimatter made a tick, the polonium and antimatter tanks, and how long until it's full." },
      { "Digital Miner app", "Blocks left, power and area. Start, stop and reset it, and change its radius, height range and silk touch. A pop-up when it finishes." },
      { "Boilers in Reactors", "Reactors shows your boilers with your reactors and turbines." },
      { "Automate", "Triggers for a Digital Miner finishing and a boiler running low on water." },
      { "Overview tiles", "Digital Miners and the SPS on the Base overview." },
    },
    changed = {
      { "Missing readings", "If a reactor, turbine, radar or Create part doesn't have one of the readings HollowOS asks for (different mod versions differ), its service carries on without it instead of stopping." },
      { "Power app", "Boilers, SPS ports and Digital Miners aren't counted as batteries." },
    },
    removed = {},
  },
  {
    version = "1.42.0",
    summary = "Create: a Trains app for train stations, and a Kinetics app for stress, speeds and speed controllers.",
    added = {
      { "Trains app", "Each Create Train Station with its train: here, arriving or on its way, and its schedule. Tap a station to send its train to one or more stops (once or over and over), or to rename the train or the station." },
      { "Train log", "Every arrival and departure. Pop-ups (off to start with) tell you when a train arrives." },
      { "Kinetics app", "Stressometers (stress used against capacity), Speedometers (RPM) and Rotation Speed Controllers. Set a controller's speed, stop it or reverse it, and give anything a name." },
      { "Overstressed alert", "When a network is overstressed and its machines stop: an alert, the Kinetics board flashes, and the Base overview wakes its monitors." },
      { "Boards", "A Train departures board, a Create kinetics board, and Trains and Kinetics tiles on the Base overview." },
      { "Automate and chat", "Automate triggers for a train arriving and an overstressed network; !trains in chat." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.41.0",
    summary = "Base announcements over speakers, monitors, chat and the network, in-game chat commands, and new Automate triggers and actions.",
    added = {
      { "Announce", "A new app for base announcements: type one, or pick a ready-made one (offworld activation, SG team to the gate room, all clear...). It plays a PA chime on every speaker, puts a banner across every monitor board, posts it in Minecraft chat and sends it to your other HollowOS computers. Where chooses where they go." },
      { "Automatic announcements", "An incoming wormhole (\"Unscheduled offworld activation\"), a lockdown and its all clear, a meltdown warning and a colony raid are announced by themselves. Automatic turns each one on or off." },
      { "Chat commands", "With an Advanced Peripherals Chat Box, you and your trusted players can type commands in Minecraft chat: !status, !gate, !dial Abydos, !close, !iris, !power, !reactors, !scram, !lockdown, !unlock, !find iron, !announce and !help. Start with $ instead of ! to hide the command from everyone else. Replies only go to whoever asked; anyone else's commands are ignored and logged." },
      { "Alerts in chat", "Red alerts (lockdowns, meltdowns, raids, intruders) go to you privately in Minecraft chat. Trusted players turn them on with !alerts on." },
      { "New Automate triggers", "A fission meltdown is imminent, the fission reactor is SCRAMmed, a turbine's steam tank is full, a camera sees a stranger, a camera sees a hostile mob." },
      { "New Automate actions", "Make an announcement, SCRAM the reactors, close the iris, close the wormhole." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.40.0",
    summary = "Turbines gets its own app, like Fusion and Fission; Reactors still shows them all together.",
    added = {
      { "Turbines app", "One Industrial Turbine at a time in detail: power made and its maximum, steam flow, steam tank, energy buffer, steam coming in, blades, coils and vents. The arrows (or tapping the name) switch turbines." },
      { "Turbine tips", "Says what's holding a turbine back: a full steam tank, a full energy buffer, more steam coming in than it can use, or not enough steam." },
    },
    changed = {
      { "Reactors", "Tapping a turbine opens it in the Turbines app, like reactors open Fusion and Fission. Extra steam moved to the Turbines app." },
      { "Widgets", "The Turbines line opens the Turbines app." },
    },
    removed = {},
  },
  {
    version = "1.39.0",
    summary = "Reactors: every fusion reactor, fission reactor and Mekanism Industrial Turbine on one screen, with the total power they make.",
    added = {
      { "Reactors app", "A card for each fusion reactor, fission reactor and turbine with its status, key numbers and a bar, and the total FE/t in the header. Tap a reactor to open its own app." },
      { "Turbines", "HollowOS now reads Industrial Turbines through their Turbine Valves: power made and maximum, steam flow, steam tank and energy buffer. Several valves on one turbine count once." },
      { "Turbine steam setting", "Tap a turbine to keep extra steam, dump the extra, or dump it all." },
      { "Turbine warnings", "An alert when a turbine's steam tank is full with nothing dumping it, or its energy buffer is full so it has stopped making power." },
      { "SCRAM all", "Shuts down the fission reactor and stops the fusion reactor's fuel at once." },
      { "Reactors board", "A monitor board with every reactor and turbine, and a Turbines tile on the Base overview and in Widgets." },
    },
    changed = {
      { "Power app", "Turbine Valves are no longer counted as batteries (each valve was counted separately)." },
    },
    removed = {},
  },
  {
    version = "1.38.0",
    summary = "Fission: watch and run a Mekanism fission reactor, with auto-SCRAM safety rules and a MELTDOWN IMMINENT alarm.",
    added = {
      { "Fission app", "Temperature (with the 1,200 K damage line), how fast it's heating, damage, coolant, heated coolant, fuel, waste and burn rate. Start, SCRAM and set the burn rate." },
      { "Auto-SCRAM", "On by default: the reactor shuts down on any damage, at 1,000 K, under 10% coolant, over 95% heated coolant or over 90% waste. Safety changes the limits." },
      { "MELTDOWN IMMINENT", "When the reactor is near 1,200 K, its damage is rising, it's out of coolant, or it'll reach 1,200 K within 30 seconds: the app flashes, an alert pops up every 10 seconds and it's logged. Safety can also lock the base down. SCRAM NOW doesn't ask." },
      { "Reactor lost", "If the reactor stops answering during a meltdown, HollowOS says so and logs it." },
      { "Fission board", "A monitor board for the reactor, a tile on the Base overview, a desktop chip and a widget." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.37.1",
    summary = "Security and Colony show their warnings properly in the title bar, and Security's lists keep the important part visible.",
    added = {},
    changed = {
      { "LOCKDOWN in the title bar", "Security's red LOCKDOWN (and Colony's UNDER ATTACK) no longer covers the window's buttons or shows twice." },
      { "Sensor and output lists", "Long names no longer run into the wiring. When space is short, the wiring is shortened, so 'locks' and 'ON' always show." },
    },
    removed = {},
  },
  {
    version = "1.37.0",
    summary = "Camera Screens: show a camera's real in-game picture, not pixels, on the Hollow Cameras mod's screen blocks, and choose what each screen shows.",
    added = {
      { "Camera Screens", "Screens lists every Camera Screen from the Hollow Cameras mod (here and on your other computers) and picks which camera each one shows, or turns it off. The screen draws the camera's real in-game view." },
      { "Show on a screen", "Watching a camera, Screen puts it on a Camera Screen." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.36.0",
    summary = "Security cameras: watch, turn and zoom the cameras from the Hollow Cameras mod, get an alert when someone walks into view, and save snapshots.",
    added = {
      { "Cameras app", "Watch security cameras from the Hollow Cameras mod. Every camera shows in a grid; tap one to watch it big. Tap the edges of the picture (or use the arrow keys) to turn it, scroll or use + and - to zoom, and Name renames it." },
      { "Sharp pictures", "Pictures use ComputerCraft's block characters for six times the detail. Sharp switches to Fast (one dot per character) for slow servers." },
      { "Who", "Lists everyone and everything the camera can see, nearest first: players, hostile mobs, animals and items." },
      { "Snap", "Saves what the camera sees as a picture in Images." },
      { "Motion alerts", "A player walking into view pops up an alert and goes in the Security log. Mobs only go in the camera log, like the radar. Alerts sets what alerts, and can lock the base down when a stranger is seen." },
      { "Motion log", "Log shows everyone the cameras have seen, with the time, camera and distance." },
      { "Watch from anywhere", "Computers with the same share code (Network) can watch and turn each other's cameras, so you can watch your base from your pocket. Camera alerts reach them too." },
      { "Cameras board", "A new monitor board shows every camera on a wall of pictures, like a security room." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.35.0",
    summary = "The Map can show everything you've explored: import your Xaero's World Map or JourneyMap map and the land fills in like your minimap.",
    added = {
      { "Import your minimap", "Land > Import a map file reads a .hmap file made from Xaero's World Map (tools/xaero.py) or JourneyMap (tools/journeymap.py) on your PC. Drag it onto the Map window, or put it in the computer's folder. Water, grass, autumn trees, sand, stone, roads and buildings show in colour under the players and waypoints, as far as you've explored." },
      { "Land menu", "The Land button now opens a menu: turn the land on or off, import a map, remove the imported map, or forget scanned chunks." },
    },
    changed = {
      { "Map zoom", "The Map starts zoomed in when it has land to show, and Me zooms in on this computer, so the ground is easy to read." },
      { "Land status", "When there's no land, the bottom line says why: no position set, a scanner problem, or nothing scanned or imported yet." },
      { "Maple leaves", "Maple leaves are red on the Map, like they are in game." },
      { "Map buttons", "On pocket computers the Map's Land button was cut off the toolbar. It fits now, and turning names on and off moved into the Land menu." },
    },
    removed = {},
  },
  {
    version = "1.34.0",
    summary = "The Map shows the land from above, like a minimap, and a new Phone layout made for pocket computers.",
    added = {
      { "Map terrain", "With an Advanced Peripherals Geo Scanner next to a HollowOS computer (or on a HollowOS turtle), the Map fills in the ground around it: grass, water, sand, trees, stone, snow and buildings, in colour, under the players and waypoints. It scans every 20 seconds and keeps up to 400 chunks." },
      { "Shared terrain", "Every HollowOS computer shares what it has scanned over rednet, so maps on other computers and pockets show it too. A turtle with a scanner and GPS maps the ground as it travels." },
      { "Land button", "The Map's Land button turns the terrain on and off. The Map monitor board shows it too." },
      { "Phone layout", "Settings > Layout > Phone: a status bar on top (tap it for the notification shade with quick settings and the latest alerts), a home screen with a search bar, pages of app icons and a dock, and back, home and recent-apps buttons at the bottom. Back closes the app you're in." },
    },
    changed = {
      { "Pop-ups on phones", "In the Phone layout, pop-ups come down from the top as a banner." },
    },
    removed = {},
  },
  {
    version = "1.33.0",
    summary = "Start searches everything, a new Calendar app with reminders, a richer lock screen, and two more games in the App Store.",
    added = {
      { "Search everything", "Typing in Start now finds settings, your files and folders (on the computer and disks) and quests, as well as apps. Files open in the right app: text in the Editor, pictures in Images, anything else in Files." },
      { "Calendar", "Plan events on Minecraft days and times, once, daily or weekly. A pop-up and chime tell you when one starts, and optionally an hour or 3 (game time) before. The next two weeks show at the top; tap a day to see just that day." },
      { "App Store games", "2048 and Minesweeper." },
      { "Lock screen", "The lock screen shows the time and day above the card, and new messages and ready quests along the bottom." },
    },
    changed = {
      { "Start search", "Enter opens the first result of any kind, and an empty search says \"Nothing matches\"." },
    },
    removed = {},
  },
  {
    version = "1.32.1",
    summary = "The Widgets button shows on pocket-sized screens too.",
    added = {},
    changed = {
      { "Widgets on small screens", "The Widgets button (a sun next to Start) now fits on pocket computers and small monitors." },
    },
    removed = {},
  },
  {
    version = "1.32.0",
    summary = "A Widgets panel, a Recycle Bin, and screenshots.",
    added = {
      { "Widgets", "A Widgets button next to Start opens a panel of live cards: power, storage, quests, the Stargate, security, the colony, radar, the next timer, the network, new messages, alerts and disk space. Click one to open its app. Only what's connected shows." },
      { "Recycle Bin", "Files deleted in Files or Images go to the Recycle Bin first (on the same drive, so it takes no extra room) and can be put back where they were. Empty it, or delete things for good, from the Recycle Bin app." },
      { "Room for updates", "When the computer runs short of room (an update, a picture, an App Store app), the Recycle Bin is emptied oldest-first before anything else. Settings > Disk space > Clean up empties it too." },
      { "Screenshots", "Press F2, or Screenshot in the quick panel, to save the whole screen as a .bimg picture in Images (on a disk if the computer's short of room)." },
    },
    changed = {
      { "Deleting files", "Files and Images ask to move things to the Recycle Bin instead of deleting them for good." },
    },
    removed = {},
  },
  {
    version = "1.31.0",
    summary = "Disk drives add storage: floppy disks in attached drives hold pictures, App Store apps, a picture wallpaper and update backups when the computer is short of room.",
    added = {
      { "Disks as storage", "Put Disk Drives with floppy disks next to the computer (or on a wired modem). When the computer has less than 150K to spare (kept free for updates), new pictures, App Store apps, a picture wallpaper and the update backup are saved on the disk with the most room instead." },
      { "Pictures on disks", "Images lists pictures on every disk too, and says which disk they're on." },
      { "Move pictures to disks", "Settings > Disk space > Move pictures to disks frees the computer's room by moving your pictures onto disks." },
      { "Disk list", "Settings > Disk space lists every disk with its free space; pick one to name it. The Disk space row counts the disks' room too." },
    },
    changed = {
      { "Update backups", "When there's no room for the update backup on the computer, it goes on a disk rather than being skipped." },
    },
    removed = {},
  },
  {
    version = "1.30.0",
    summary = "Quests gets pins, search and ready alerts, and Settings shows your disk space with a clean-up.",
    added = {
      { "Pinned quests", "Pin a quest from its page. Pinned quests get their own list at the top of Quests, with a * next to them everywhere." },
      { "Search", "Quests > Search finds quests by words in their title or description, or by an item they need (like iron or omnitrix), across every chapter." },
      { "Ready alerts", "When storage gets everything a pinned quest (or one in the chapter you're on) needs, a pop-up tells you it's ready to hand in. Checked every 30 seconds." },
      { "Quests chip", "The desktop's bottom row shows Quests: N ready while quests are ready to hand in. Click it to open Quests." },
      { "Disk space", "Settings > Disk space shows how much room is left (in orange when it's low), clears an old update backup and leftovers, and lists the biggest files so you can delete pictures, programs and store apps you don't need. HollowOS's own files are kept." },
    },
    changed = {
      { "Quest pages", "\"Needs\" names the earlier quests even when they're in another chapter." },
    },
    removed = {},
  },
  {
    version = "1.29.2",
    summary = "The Base overview board shows your quests.",
    added = {
      { "Quests tile", "Base overview gets a QUESTS tile once you've used Quests on that computer: quests done out of the whole book, and the chapter you're on. It turns yellow when quests in that chapter are ready to hand in (storage has everything). Tap it to open the Quests board." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.29.1",
    summary = "Quests can import the progress you already have in game.",
    added = {
      { "Import", "Quests > Import reads a copy of your world's data/embersquesting_progress.dat and ticks every quest you've finished in game (and shares them with your network). Drag the file onto the computer's screen while Quests is open, or put it in the computer's folder, then press Import. If the file has more than one player or team, you pick whose." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.29.0",
    summary = "A Quests app for your modpack's Ember's Questing quest book, starting with Chevron Ten.",
    added = {
      { "Quests", "Every chapter and quest from the Chevron Ten quest book: descriptions, tasks, rewards and which quests unlock which. Quests show as done, ready, to do or locked." },
      { "Storage checks", "Item tasks show how many you have in storage, and a quest is marked ready when storage has everything. Advancements, places and kills can't be seen from a computer, so you tick those with Done." },
      { "Shared progress", "Ticking a quest tells every computer on your network that uses the same book, so a team shares one quest log." },
      { "Next quest", "Jumps to the next quest you can do in the chapter (ready ones first)." },
      { "Quests board", "A monitor board with the book's progress, the current chapter and what's next. Tap the chapter to show the next one." },
      { "Other books", "Quests > Book can point at any quest book made with HollowOS's tools/questbook.py." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.28.1",
    summary = "Updates need much less disk space.",
    added = {},
    changed = {
      { "Smaller updates", "Updates used to need room for every changed file twice over (a download copy, then a backup), and the last update's backup was still taking up space while the next one checked. Now the old backup is cleared first, downloads are held in memory instead of on disk, and only the extra size of the new files has to fit. A backup is only kept when there's room for it." },
      { "Clearer message", "If there still isn't room, the message says how much is needed and how much is free." },
      { "Installer", "Running the installer again also clears an old update backup." },
    },
    removed = {},
  },
  {
    version = "1.28.0",
    summary = "Your HollowOS network in one place: see every computer, update or restart them, copy your look to all of them, and message other users. Plus an App Store and a screensaver for monitors.",
    added = {
      { "Network", "A new app listing every HollowOS computer, pocket and display with your network code (the same as the Share code): who's signed in, the version, and whether it's online. Update, restart, message or copy your colours and layout to one computer, or to all of them at once." },
      { "Messages", "Send messages to other HollowOS users on your network (or everyone). Sent messages show one tick when they arrive and two when they've been read; new ones pop up." },
      { "App Store", "Install extra apps from the Darkmoon Hollow repo: Snake, Big Clock and Dice to start with. They appear on the desktop and in Start, and can be updated or removed." },
      { "Monitor screensaver", "Monitors > Saver: after 2 to 30 minutes untouched, boards show drifting stars and the time. Lockdowns, the gate opening, raids and players on radar wake them; the first tap only wakes the board." },
      { "Remote control setting", "Network > More > Remote control: turn it off and other computers can only ask this one to check for updates." },
    },
    changed = {
      { "Colour schemes", "Changing the colours now also recolours apps that are already open." },
      { "Monitors buttons", "Saver sits next to Display code." },
    },
    removed = {},
  },
  {
    version = "1.27.0",
    summary = "Base tools: auto-crafting for low stock (and ME Bridge support), a one-hour power graph, Send all for colony requests, a radar perimeter, and starred Stargate addresses.",
    added = {
      { "Auto-craft", "When you watch an item with a minimum, Storage can ask the network to craft it back up when it runs low (at most once a minute, and not while it's already crafting)." },
      { "ME Bridge", "Storage (and everything that uses it) also works with Applied Energistics 2 through an Advanced Peripherals ME Bridge." },
      { "Power graph", "Power's Graph button shows the last hour: how full your storage was, and power in (green) and out (red)." },
      { "Send all", "Colony > Requests > Send all sends every request that's in storage and starts crafts for the rest. The Colony monitor board has a SEND ALL button too." },
      { "Radar perimeter", "Radar > Zone sets a distance. A player (not trusted) or a ship that comes closer sends an alert, even with their alerts off, and can lock the base down. The ring shows in red on the scope." },
      { "Starred addresses", "Star a Stargate address with * (or F) and it stays at the top of the address book, on the Stargate board and on the pocket's Base remote." },
    },
    changed = {
      { "Radar buttons", "Fire moved next to List so it's always on screen, and Zoom is shorter (x1, x2, x4)." },
      { "Pop-up fix", "After a pop-up closed by itself, clicks on that corner of the screen still opened Alerts. Fixed." },
    },
    removed = {},
  },
  {
    version = "1.26.0",
    summary = "More Windows touches: minimise and close buttons on title bars, Alt+Tab, new colour schemes (including Windows blue and Light), wallpapers, and a right-click menu on the desktop.",
    added = {
      { "Title bar buttons", "In the Windows layout, apps show _ (minimise to the desktop) and x (close) at the right of their title bar." },
      { "Alt+Tab", "Hold Alt and press Tab to switch to the next open app." },
      { "Colour schemes", "Darkmoon Hollow, Windows blue, Dark and Light. Pick one in Settings > Colours or from the desktop's right-click menu; apps and monitors switch straight away." },
      { "Wallpapers", "Stars, Moon, Plain or Gradient, or any PNG: pick it in Images and press Wallpaper. Picture wallpapers use the screen's own colours, so apps and icons keep theirs." },
      { "Desktop menu", "Right-click an empty spot on the desktop: Refresh, Wallpaper, Picture wallpaper, Colours, Layout, Settings and Unhide apps." },
    },
    changed = {
      { "Taskbar buttons", "Clicking the app you're already in minimises it, like Windows." },
      { "Images buttons", "Smooth and Colours show when no picture is picked; click an empty spot to un-pick one. A picked PNG gets a Wallpaper button." },
    },
    removed = {},
  },
  {
    version = "1.25.0",
    summary = "HollowOS now looks like Windows: a taskbar with a Start button along the bottom, a Start menu that opens upwards, desktop icons down the left, and pop-ups in the bottom-right corner.",
    added = {
      { "Taskbar", "The bar moved to the bottom of the screen, like Windows: Start on the left, a button for each open app (click it to switch, x to close it), and the alert badge and clock on the right." },
      { "Start menu", "Start opens a menu upwards from the taskbar, with your name at the top. Type to search it, and press Enter to open the first match. Desktop, Lock, Restart and Shut down are on the right." },
      { "Pop-up notifications", "Alerts appear as a box in the bottom-right corner, above the taskbar, instead of in the bar. Click the box to open Alerts, or its x to close it." },
      { "Layout setting", "Settings > Layout switches between Windows (the new default) and Classic (the Hollow bar at the top). It changes straight away, without a restart." },
    },
    changed = {
      { "Desktop icons", "In the Windows layout, icons run down the left in columns, like a Windows desktop." },
      { "Quick panel", "Clicking the clock opens the quick panel upwards from the taskbar." },
    },
    removed = {},
  },
  {
    version = "1.24.0",
    summary = "A new desktop layout: live status chips along the bottom, a quick panel on the clock, and a desktop you can arrange yourself. Radar also gets a contact log.",
    added = {
      { "Status chips", "The bottom of the desktop shows what's connected at a glance: LOCKDOWN, the Stargate (idle, dialing, open, incoming), power %, storage (OK or how many items are low), the colony (or RAID), radar contacts and running timers. They update every second; click one to open its app." },
      { "Quick panel", "Click the clock: sounds on or off, Quiet mode, the accent colour, Alerts, Settings, Lock, Restart and Shut down, all in one place." },
      { "Quiet mode", "Alerts still go in the list (and the badge still counts them), but they don't pop up over the bar or chime." },
      { "Arrange the desktop", "Right-click an app's tile to open it, move it left or right, move it to the front, or hide it. Hidden apps stay in the Hollow menu, and the menu gets an Unhide entry to bring them back." },
      { "Radar contact log", "Radar's third view, Log, lists everything that came into range with the time, type, distance and direction (newest first, the last 60)." },
    },
    changed = {
      { "Desktop bottom row", "The page arrows and your name moved to the right, to make room for the status chips." },
      { "Clock", "Clicking the clock while a pop-up is showing closes the pop-up and opens the quick panel." },
    },
    removed = {
      { "Signed in as", "The bottom row shows just your name now." },
    },
  },
  {
    version = "1.23.3",
    summary = "Fixes monitors flickering in and out, and the Radar no longer alerts for mobs.",
    added = {},
    changed = {
      { "Monitor flicker", "Monitors stopped flickering in and out. Setting a monitor's text size counts as resizing it in CC, and HollowOS took that as a reason to start the monitor over, which set the text size again, round and round. Apps on monitors (like Hollywood) kept restarting and boards kept redrawing. Now a monitor only starts over when it really changes size." },
      { "Remote displays", "The display program had the same loop and is fixed too. Run the installer on display computers to update it." },
      { "Radar alerts", "Mobs (hostile, other and animals) are only shown on the scope now and never send an alert. Players, projectiles and ships still do, and Alerts only lists those." },
      { "Radar boards", "The Radar board and the overview tile no longer flash red for hostile mobs; they show the count instead." },
    },
    removed = {},
  },
  {
    version = "1.23.2",
    summary = "Hollywood stops flashing on monitors.",
    added = {},
    changed = {
      { "Hollywood flashing", "Hollywood no longer flashes. When it rearranged its panes or a pane switched to something new, the pane sat blank for a moment before filling in. New panes now appear already full." },
    },
    removed = {},
  },
  {
    version = "1.23.1",
    summary = "No more flickering screens.",
    added = {},
    changed = {
      { "Screen flicker", "Screens no longer flicker. Everything is drawn off-screen first and shown in one go, so you never see an app half-way through redrawing (blank for a moment, then filled in). This covers the computer's screen, HollowOS on a monitor, monitor boards and apps on monitors." },
    },
    removed = {},
  },
  {
    version = "1.23.0",
    summary = "A Radar app for Create: Radars: see every contact your radar picks up on a live scope, on the computer or a monitor, with alerts when something hostile shows up.",
    added = {
      { "Radar", "A round scope with north at the top, range rings and the sweep following your Radar Bearing's real angle. Contacts are lettered and coloured by type: P players, H hostiles, M mobs, a animals, S ships (Valkyrien Skies), * projectiles, C contraptions. Tap one to see its distance, direction, height, speed and coordinates." },
      { "Contact list", "List shows everything nearest first, with distance, direction and speed." },
      { "Zoom and Show", "Zoom x1, x2 or x4 into the middle of the scope; Show hides the types you don't care about (like items and animals)." },
      { "Radar alerts", "A notice (and a Security log line) when a new hostile, player, projectile or ship comes into range. Players you've trusted in Security are left out, and Alerts picks which types count." },
      { "Fire button", "If a Create: Radars fire controller is connected, Fire starts every cannon (after you confirm) and CEASE FIRE stops them." },
      { "Radar monitor board", "Monitors > Radar puts the scope on a monitor, with a count of each type along the bottom." },
      { "Overview tile", "The Base overview board shows how many contacts there are, and flashes red when any are hostile." },
      { "Automate triggers", "Radar sees a hostile or projectile, Radar sees a player, and Radar sees a ship or contraption." },
    },
    changed = {
      { "Monitor picker", "\"An app (touch to use it)...\" is now second in the list, so it's on the first page." },
    },
    removed = {},
  },
  {
    version = "1.22.0",
    summary = "Hollywood: movie-style hacker technobabble for your screens, like the hollywood program for Linux terminals.",
    added = {
      { "Hollywood", "Split panes of busy nonsense on a black terminal: scrolling code (HollowOS's own), hex dumps, htop, the Matrix, a system log, a network graph, a file tree and a radar. Panes swap what they show every few seconds and the whole layout rearranges itself, with a byobu-style status bar. Tap or press a key to shuffle it." },
      { "On monitors", "Monitors > An app... > Hollywood fills a big monitor with more panes." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.21.1",
    summary = "Better-looking pictures in Images: smoother gradients, better colours, and all 16 colours on the computer too.",
    added = {
      { "Smooth (dithering)", "Mixes neighbouring colours in tiny patterns so skies, shading and photos look smooth instead of striped. Auto turns it on for photos and off for drawings and pixel art; the Smooth button sets it on or off yourself." },
      { "Colours button", "Colours: 16 gives the picture every colour (the top bar changes colour while you look); Colours: 12 keeps the top bar's own colours." },
    },
    changed = {
      { "Colour picking", "Each picture's 16 colours are fine-tuned to match it more closely." },
      { "Default", "Pictures now use all 16 colours on the computer by default." },
    },
    removed = {},
  },
  {
    version = "1.21.0",
    summary = "An Images app: import pictures and look at them, in colour, on the computer or a monitor.",
    added = {
      { "Images", "Shows pictures using CC's drawing characters (2 x 3 pixels per character) and the 16 colours that suit each picture best. Tap a picture twice (or select it and press View) to look at it; click or press any key to go back." },
      { "Import by dragging", "Drag a PNG file onto the computer's screen and it's saved in /images." },
      { "Import from the web", "Press URL and paste a picture's address. Any kind works (PNG, JPG, GIF, WebP): it's converted to a PNG of the right size on the way." },
      { "Other formats", "Also opens .bimg (sanjuuni) and .nfp (Paint) files, and pictures the Browser saved to /downloads." },
      { "On monitors", "Pick Images for a monitor in Monitors > An app..., then tap a picture: big screens show far more detail." },
    },
    changed = {
      { "Desktop colours", "The desktop puts the HollowOS colours back after an app changes them." },
    },
    removed = {},
  },
  {
    version = "1.20.2",
    summary = "Tapping LIFT LOCKDOWN without a monitor PIN now explains itself on the whole screen.",
    added = {},
    changed = {
      { "No PIN set", "Instead of a small line of text, the board shows NO PIN SET and where to set one. Tap OK to go back." },
    },
    removed = {},
  },
  {
    version = "1.20.1",
    summary = "The LIFT LOCKDOWN button always shows on the Security board during a lockdown.",
    added = {},
    changed = {
      { "LIFT LOCKDOWN", "Shows even before a monitor PIN is set. Without a PIN, tapping it says where to set one (Security > Options > Monitor PIN on the computer)." },
    },
    removed = {},
  },
  {
    version = "1.20.0",
    summary = "Lock down and lift a lockdown right from the Security monitor board, with a PIN keypad.",
    added = {
      { "Lift lockdown on a monitor", "During a lockdown the Security board shows LIFT LOCKDOWN. Tap it for a keypad and enter the monitor PIN. Three wrong tries lock the keypad for 30 seconds and log an alert." },
      { "Monitor PIN", "Security > Options > Monitor PIN (lift lockdown): 4 to 8 numbers, set after your password. Leave it empty to turn it off." },
    },
    changed = {
      { "Lock down button", "Still on the board when the base is secure (tap twice), so the board can both set and lift a lockdown." },
    },
    removed = {},
  },
  {
    version = "1.19.1",
    summary = "HollowOS Pocket now has its own repo, built from HollowOS.",
    added = {
      { "HollowOS Pocket", "A pocket edition in its own repo (Darkmoon-Hollow-Development/HollowOS-Pocket) for the Advanced Ender Pocket Computer: Base opens on start, plus Alerts, Turtles, Map, Chat and pocket tools. It updates from its own repo." },
      { "Editions", "HollowOS can be built as an edition with its own name, version, apps and services (pocket/profile.lua)." },
    },
    changed = {
      { "Alerts", "Discord settings only show where the Discord service runs." },
    },
    removed = {},
  },
  {
    version = "1.19.0",
    summary = "Advanced Ender Pocket Computer support: carry your base in your pocket.",
    added = {
      { "Base app", "On a pocket computer with an ender modem, Base connects to your base computer and shows any of its boards (overview, Stargate, security, power, colony...) or any of its apps, live. Tap to use them, from anywhere, even another dimension." },
      { "Pick from the pocket", "Tap the top bar to switch what's shown, or to switch to another base computer if you have more than one." },
      { "Display code", "Uses the base computer's display code (Monitors > Set display code), so only you can connect." },
    },
    changed = {
      { "Remote displays", "Apps running on remote displays keep going between check-ins instead of restarting." },
    },
    removed = {},
  },
  {
    version = "1.18.0",
    summary = "Every app can run on a monitor, including apps added in later updates.",
    added = {
      { "Apps on monitors", "In Monitors, pick a monitor, then An app... and any app. It runs right on the monitor, sized to fit, and touching the monitor works like clicking. It keeps running in the background, so a Timers, To-do, Calculator or Map monitor stays live." },
      { "Remote displays", "Apps also work on HollowOS Display monitors connected over wireless or ender modems." },
      { "Restart on tap", "If an app on a monitor stops, it says why; tap to start it again." },
    },
    changed = {
      { "Public apps", "Picking an app that can change things (Settings, Terminal, Lua, Security, Automate, Files, Editor, Redstone, Turtles) asks first, since anyone at the monitor can use it." },
    },
    removed = {},
  },
  {
    version = "1.17.1",
    summary = "A World board for monitors.",
    added = {
      { "World board", "Pick World in the Monitors app: the weather in big letters (flashing in a thunderstorm), time of day, moon phase, biome, dimension, light with a warning when mobs can spawn, slime chunk and whether you can sleep." },
      { "World tile", "The Base overview shows the weather too; tap it for the World board." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.17.0",
    summary = "Drive your turtles from any HollowOS computer, keep a to-do list for the base, and find apps by typing in the menu.",
    added = {
      { "Turtles", "Every turtle running HollowOS with your share code shows up with its fuel, items and GPS position. Drive it with the arrow pad or W A S D, Space and Shift; dig up, ahead or down; refuel from its inventory; or start excavate, tunnel, go, turn or refuel on it." },
      { "Turtle agent", "Turtles running HollowOS report themselves and take commands from your other computers, once Alerts > Share has the same share code on both. Each needs a wireless or ender modem." },
      { "To-do", "A checklist for the base: add, tick, edit, hide or clear done items. It notes who added each one." },
      { "Menu search", "Open the Hollow menu and start typing to find an app; Enter opens the first match." },
    },
    changed = {
      { "Menu", "Uses as many columns as it needs, so every app is listed." },
    },
    removed = {},
  },
  {
    version = "1.16.0",
    summary = "More than one account per computer, with admins, users and guests, and a World app for the weather, moon and biome.",
    added = {
      { "Accounts", "Settings > Accounts adds people. Admins can do everything; users can't change the computer (Settings, Terminal, Lua, Automate, Monitors, Devices, Redstone); guests only get harmless apps like Map, Chat and Notes. Each account can have its own password." },
      { "Switch user", "On the lock screen, click the name above the password to pick another account. Apps the new person can't use are closed." },
      { "World", "With an Environment Detector: weather, time, moon phase, biome, dimension, light (and whether mobs can spawn), slime chunks and whether you can sleep." },
      { "Weather in Automate", "New triggers: it's raining, a thunderstorm, clear weather." },
    },
    changed = {
      { "Safe shell", "Only admins can use the safe shell at boot." },
      { "Desktop pages", "When the apps don't fit on one screen, the desktop has pages: scroll, or use the arrows at the bottom." },
    },
    removed = {},
  },
  {
    version = "1.15.0",
    summary = "Storage for bases without Refined Storage, alert sounds through a speaker, and locking by itself when nobody's using the computer.",
    added = {
      { "Chests", "Every chest and barrel on the computer's wired network, searched together, with totals and how full they are. Pick an output chest, then select an item and press Get to pull it there." },
      { "Alert sounds", "With a speaker next to the computer (or on its network), red alerts play an alarm and other alerts a chime. Turn it off in Settings." },
      { "Auto-lock", "Settings > Auto-lock when idle locks the screen after 2 to 30 minutes with nobody using it. Needs a password." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.14.0",
    summary = "A What's New app so everyone can see what each update brings, plus Timers and a Calculator. The TARDIS app is gone.",
    added = {
      { "What's New", "This changelog. It opens by itself the first time HollowOS starts after an update, and any time from the desktop." },
      { "Timers", "Countdown timers (real minutes) and daily alarms (in-game time). They keep running while the app is closed or the screen is locked, and pop up an alert when they go off." },
      { "Calculator", "A calculator with buttons and keyboard input, including brackets, powers and percentages." },
    },
    changed = {
      { "Removed boards", "A monitor still set to a board that no longer exists shows the clock board instead of an error." },
    },
    removed = {
      { "TARDIS", "The TARDIS app, monitor board, overview tile and Automate triggers. The updater deletes the old files by itself." },
    },
  },
  {
    version = "1.13.0",
    summary = "TARDIS Refined support through the Flight Detector and a Create Display Link.",
    added = {
      { "TARDIS", "App, monitor board, overview tile, flight log, landing and low-fuel alerts, and Automate triggers." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.12.0",
    summary = "A Base overview board, a richer Security board and a Stargate activity log.",
    added = {
      { "Base overview board", "A tile per system (gate, security, intruders, power, storage, fusion, colony, alerts). Tap a tile to open that system's board." },
      { "Lock down button", "On the Security board: tap twice to lock the base down. Lifting it still needs the password." },
      { "Stargate log", "The Stargate app's Log button lists recent gate activity." },
    },
    changed = {
      { "Security board", "Shows recent events and intruders, and fits small monitors better." },
    },
    removed = {},
  },
  {
    version = "1.11.0",
    summary = "The Stargate monitor board shows the dial and can control the gate.",
    added = {
      { "Chevrons", "Light up as they lock, with the address being dialled." },
      { "Board controls", "Tap an address twice to dial; Abort, Close Gate and Iris buttons. Only the safe buttons work in a lockdown." },
      { "Recent activity", "Dialling out, wormholes opening and closing, incoming, iris." },
    },
    changed = {
      { "Status", "Reads INCOMING WORMHOLE, DIALING or WORMHOLE OPEN." },
    },
    removed = {},
  },
  {
    version = "1.10.0",
    summary = "More automation, alerts shared between computers, and status on the lock screen.",
    added = {
      { "Automate", "Triggers: at a time of day, an item runs low in RS. Actions: autocraft in RS, dial a gate." },
      { "Shared alerts", "Alerts > Share sends alerts between HollowOS computers with a share code." },
      { "Lock screen status", "Unread alerts, lockdown, power, gate and intruders while locked." },
    },
    changed = {
      { "Option lists", "Long lists scroll and fit long names." },
    },
    removed = {},
  },
  {
    version = "1.9.0",
    summary = "Automation rules, intruder alerts and Notes.",
    added = {
      { "Automate", "When-this-do-that rules for redstone, lockdowns and alerts." },
      { "Intruder alerts", "A Player Detector warns about untrusted players near the base." },
      { "Notes", "Quick notes, kept in backups." },
    },
    changed = {
      { "Desktop", "Fits more apps." },
    },
    removed = {},
  },
  {
    version = "1.8.0",
    summary = "Alerts, Discord, Power and backups.",
    added = {
      { "Alerts", "Every pop-up kept in a list, with an unread badge on the top bar." },
      { "Discord", "Important alerts posted to a Discord webhook." },
      { "Power", "Batteries, energy cells and induction matrices: totals, rates, time to full or empty." },
      { "Backups", "Settings copies HollowOS data to a floppy disk and restores it." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.7.0",
    summary = "MineColonies support.",
    added = {
      { "Colony", "Citizens, huts, requests and work orders; sending requests from Refined Storage; raid alerts." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.6.0",
    summary = "An in-game map.",
    added = {
      { "Map", "Players, waypoints and beacons on a map, on the computer and on monitors." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.5.0",
    summary = "HollowOS with automatic updates from GitHub.",
    added = {
      { "Auto-update", "New versions install by themselves, checked against their checksums." },
    },
    changed = {},
    removed = {},
  },
}
]] },
  { path = "hollow/lib/devview.lua", data = [[
-- HollowOS: the layout shared by the one-machine-at-a-time apps (Boilers, SPS, Digital Miner).
-- spec = {
--   title, event (redraw on it), empty (text when there's nothing),
--   list = function() return { ... } end,          -- the machines; each has .label and .name
--   status = function(x) return text, fg, bg end,
--   rows = function(x) return { { label, value, frac, colour } or { text = "...", colour = c } } end,
--   buttons = function(x) return { { id, label, bg, fg } } end,
--   act = function(id, x) end,                     -- a button; return nothing
--   rename = function(x, name) end,                -- optional: tapping the name renames it
-- }
-- Used as dofile(".../devview.lua")(hollow)(spec, ...)
return function(hollow) local ui, theme = hollow.ui, hollow.theme
return function(spec, startName)
  local index, btns = 1, {}
  if type(startName) == "string" then
    for i, x in ipairs(spec.list()) do if x.name == startName then index = i end end
  end

  local function bar(x, y, w, frac, col)
    frac = math.max(0, math.min(1, frac or 0))
    ui.fill(x, y, w, 1, theme.panel)
    ui.fill(x, y, math.floor(w * frac + 0.5), 1, col)
  end

  local function draw()
    local w, h = term.getSize()
    ui.clear(theme.bg)
    btns = {}
    local list = spec.list()
    if #list == 0 then
      ui.header(spec.title)
      for i, l in ipairs(ui.wrap(spec.empty, w - 3)) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
      return
    end
    index = math.max(1, math.min(index, #list))
    local x = list[index]
    ui.header(spec.title, #list > 1 and (index .. " of " .. #list) or nil)
    local st, fg, bg = spec.status(x)
    ui.fill(1, 2, w, 1, bg)
    ui.text(2, 2, ui.trunc(x.label, w - #st - 4), fg, bg)
    ui.text(w - #st, 2, st, fg, bg)
    local y = 4
    local labelW = 12
    for _, r in ipairs(spec.rows(x)) do
      if y > h - 2 then break end
      if r.text then
        for _, l in ipairs(ui.wrap(r.text, w - 3)) do
          if y <= h - 2 then ui.text(2, y, l, r.colour or theme.dim, theme.bg); y = y + 1 end
        end
      elseif r[1] == "" then
        y = y + 1
      else
        local value = tostring(r[2])
        ui.text(2, y, r[1], theme.dim, theme.bg)
        local bw = w - labelW - #value - 4
        if r[3] and bw >= 4 then bar(labelW + 2, y, bw, r[3], r[4] or theme.ok) end
        ui.text(w - #value, y, value, theme.text, theme.bg)
        y = y + 1
      end
    end
    ui.fill(1, h, w, 1, theme.panel)
    local items = {}
    if #list > 1 then
      items[#items + 1] = { id = "_prev", label = "\17", bg = theme.bg, fg = theme.text }
      items[#items + 1] = { id = "_next", label = "\16", bg = theme.bg, fg = theme.text }
    end
    for _, b in ipairs(spec.buttons and spec.buttons(x) or {}) do items[#items + 1] = b end
    if #items > 0 then btns = ui.buttonRow(2, h, items, w) end
  end

  draw()
  while true do
    local e, a, mx, my = os.pullEvent()
    if e == spec.event or e == "term_resize" then draw()
    elseif e == "mouse_click" then
      local list = spec.list()
      local id = ui.hitAny(btns, mx, my)
      if id == "_prev" then index = index - 1; if index < 1 then index = #list end
      elseif id == "_next" then index = index % math.max(1, #list) + 1
      elseif id and list[index] then spec.act(id, list[index])
      elseif my == 2 and list[index] and spec.rename then
        local n = ui.prompt("Name", "A name for " .. list[index].label .. ":", list[index].label)
        if n then spec.rename(list[index], n) end
      end
      draw()
    elseif e == "mouse_scroll" then
      local n = #spec.list()
      if n > 1 then index = (index - 1 + (a > 0 and 1 or -1)) % n + 1; draw() end
    end
  end
end
end
]] },
  { path = "hollow/lib/disks.lua", data = [[
-- HollowOS disks: floppy disks in attached Disk Drives become extra storage.
-- Pictures, App Store apps, a picture wallpaper and update backups go on the computer while it has
-- room (keeping RESERVE free for updates), and on a disk when it doesn't.
local D = {}
D.RESERVE = 150 * 1024

local ROOT = { images = "/images", store = "/hollow/store", backup = "/hollow/.backup", data = "/hollow/data" }

-- every drive with a disk in it: { name, mount, label, free, size }
function D.list()
  local out = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "drive" and disk.hasData(n) then
      local mount = "/" .. disk.getMountPath(n)
      local ok, free = pcall(fs.getFreeSpace, mount)
      local cap = fs.getCapacity and select(2, pcall(fs.getCapacity, mount)) or nil
      out[#out + 1] = { name = n, mount = mount, label = disk.getLabel(n), free = ok and free or 0,
        size = type(cap) == "number" and cap or nil }
    end
  end
  table.sort(out, function(a, b) return a.mount < b.mount end)
  return out
end

local function folderOn(d, kind) return d.mount .. "/hollow/" .. kind end

-- A folder with room for `size` bytes of `kind` (images, store, backup, data), or nil if nothing has room.
-- keepReserve = false lets it use the computer's reserve too.
function D.place(kind, size, keepReserve)
  size = size or 0
  local reserve = keepReserve == false and 4096 or D.RESERVE
  -- the Recycle Bin on the computer gives way before anything goes elsewhere
  if fs.getFreeSpace("/") - size <= reserve and fs.exists("/hollow/trash") then
    pcall(function() dofile("/hollow/lib/trash.lua").makeRoom(size + reserve + 1) end)
  end
  if fs.getFreeSpace("/") - size > reserve then
    if not fs.exists(ROOT[kind]) then fs.makeDir(ROOT[kind]) end
    return ROOT[kind], false
  end
  local best = nil
  for _, d in ipairs(D.list()) do
    if d.free - size > 2048 and (not best or d.free > best.free) then best = d end
  end
  if best then
    local f = folderOn(best, kind)
    if not fs.exists(f) then fs.makeDir(f) end
    return f, true
  end
  return nil
end

-- every folder that may hold `kind`: the computer's first, then each disk's
function D.folders(kind)
  local out = { ROOT[kind] }
  for _, d in ipairs(D.list()) do
    local f = folderOn(d, kind)
    if fs.isDir(f) then out[#out + 1] = f end
  end
  return out
end

-- free space on the computer and every disk, in bytes
function D.totals()
  local free = fs.getFreeSpace("/")
  local n = 0
  for _, d in ipairs(D.list()) do free = free + d.free; n = n + 1 end
  return free, n
end

return D
]] },
  { path = "hollow/lib/gatemap.lua", data = [[
-- HollowOS: draws the Stargate network as a map. Your gate in the middle, every address in the
-- book around it, a dotted line to each; the gate being dialled or connected glows red.
-- Used as dofile(".../gatemap.lua")(hollow).draw(x, y, w, h, tick) -> taps { {x1, x2, y, entry} }
return function(hollow)
  local ui, theme = hollow.ui, hollow.theme
  local M = {}

  local function line(x0, y0, x1, y1, fg, bg)
    local dx, dy = math.abs(x1 - x0), -math.abs(y1 - y0)
    local sx, sy = x0 < x1 and 1 or -1, y0 < y1 and 1 or -1
    local err = dx + dy
    local n = 0
    while true do
      if n % 2 == 0 then
        term.setCursorPos(x0, y0)
        term.setTextColour(fg); term.setBackgroundColour(bg)
        term.write("\183")
      end
      n = n + 1
      if x0 == x1 and y0 == y1 then break end
      local e2 = 2 * err
      if e2 >= dy then err = err + dy; x0 = x0 + sx end
      if e2 <= dx then err = err + dx; y0 = y0 + sy end
    end
  end

  local function shortDim(d)
    if not d then return nil end
    d = tostring(d):gsub("^.*:", ""):gsub("_", " ")
    return d
  end
  M.shortDim = shortDim

  -- the gate being dialled or connected to, by name
  function M.active()
    local sgc = hollow.sgc
    local s = sgc and sgc.state
    if not s then return nil end
    if s.dialing then return s.dialing, "dialing" end
    if s.open and sgc.lastTarget then return sgc.lastTarget, "open" end
    return nil
  end

  -- The entries to show: the gate's own book (or, without one, the names it sends)
  function M.entries()
    local sgc = hollow.sgc
    if not sgc then return {} end
    if sgc.book then return sgc.book end
    local out = {}
    for _, n in ipairs((sgc.state and sgc.state.names) or {}) do out[#out + 1] = { name = n } end
    return out
  end

  function M.draw(x0, y0, w, h, tick, maxNodes)
    local taps = {}
    local list = M.entries()
    local sgc = hollow.sgc
    local home = sgc and sgc.home
    local s = sgc and sgc.state
    ui.fill(x0, y0, w, h, theme.bg)
    if #list == 0 then
      ui.center(y0 + math.floor(h / 2), "No addresses yet", theme.dim, theme.bg)
      return taps
    end
    -- favourites first, then the rest, as many as fit
    local fav, rest = {}, {}
    for _, e in ipairs(list) do
      if sgc.isFav and sgc.isFav(e.name) then fav[#fav + 1] = e else rest[#rest + 1] = e end
    end
    local nodes = {}
    for _, e in ipairs(fav) do nodes[#nodes + 1] = e end
    for _, e in ipairs(rest) do nodes[#nodes + 1] = e end
    local cap = maxNodes or math.max(4, math.min(24, math.floor((w + h) / 3)))
    local hidden = math.max(0, #nodes - cap)
    while #nodes > cap do table.remove(nodes) end

    local cx, cy = x0 + math.floor(w / 2), y0 + math.floor(h / 2)
    local rx, ry = math.max(4, math.floor(w / 2) - 10), math.max(2, math.floor(h / 2) - 1)
    local act, how = M.active()
    local pos = {}
    for i, e in ipairs(nodes) do
      local a = (i - 1) / #nodes * math.pi * 2 - math.pi / 2
      pos[i] = { x = cx + math.floor(math.cos(a) * rx + 0.5), y = cy + math.floor(math.sin(a) * ry + 0.5) }
    end
    -- lines first, so the names sit on top
    for i, e in ipairs(nodes) do
      local live = act and e.name == act
      local col = live and (tick and theme.err or colors.orange) or theme.dim
      if live or w >= 30 then line(cx, cy, pos[i].x, pos[i].y, col, theme.bg) end
    end
    -- the gates
    for i, e in ipairs(nodes) do
      local p = pos[i]
      local live = act and e.name == act
      local sameWorld = home and home.dim and e.dim == home.dim
      local fg = live and colors.white or ((sgc.isFav and sgc.isFav(e.name)) and colors.yellow or (sameWorld and colors.cyan or theme.text))
      local bg = live and (tick and theme.err or colors.orange) or theme.bg
      local label = e.name
      local room = p.x >= cx and (x0 + w - p.x - 1) or (p.x - x0 - 1)
      label = ui.trunc(label, math.max(3, math.min(14, room)))
      ui.text(p.x, p.y, "\7", live and colors.white or fg, bg)
      local lx = p.x >= cx and p.x + 2 or p.x - #label - 1
      lx = math.max(x0, math.min(x0 + w - #label, lx))
      ui.text(lx, p.y, label, fg, bg)
      taps[#taps + 1] = { x1 = math.min(lx, p.x), x2 = math.max(lx + #label - 1, p.x), y = p.y, entry = e }
    end
    -- home
    local homeLabel = " " .. ((home and home.name) or "HOME") .. " "
    local inc = s and s.incoming
    ui.text(cx - math.floor(#homeLabel / 2), cy, homeLabel, colors.white, inc and (tick and theme.err or theme.bg) or theme.accent)
    if hidden > 0 then ui.text(x0, y0 + h - 1, "+" .. hidden .. " more", theme.dim, theme.bg) end
    if act and h >= 6 then
      local t = (how == "dialing" and "DIALING " or "CONNECTED TO ") .. act:upper()
      ui.text(x0 + w - #t, y0, t, theme.err, theme.bg)
    elseif inc and h >= 6 then
      ui.text(x0 + w - 18, y0, "INCOMING WORMHOLE", theme.err, theme.bg)
    end
    return taps
  end

  return M
end
]] },
  { path = "hollow/lib/html.lua", data = [[
-- HollowOS HTML renderer: turns a web page into lines of coloured text with clickable links.
-- No CSS, no JavaScript, no images: headings, paragraphs, lists, links, tables (as rows),
-- preformatted text and the common inline styles.

local html = {}

-- URLs ------------------------------------------------------------------------

function html.parseURL(u)
  local scheme, rest = u:match("^(%a[%w+.-]*)://(.*)$")
  if not scheme then return nil end
  local host, path = rest:match("^([^/?#]*)(.*)$")
  if path == "" then path = "/" end
  return { scheme = scheme:lower(), host = host, path = path }
end

local function normalisePath(path)
  local query = path:match("[?#].*$") or ""
  local p = path:sub(1, #path - #query)
  local out = {}
  for seg in (p .. "/"):gmatch("([^/]*)/") do
    if seg == ".." then if #out > 0 then table.remove(out) end
    elseif seg ~= "." and seg ~= "" then out[#out + 1] = seg end
  end
  local s = "/" .. table.concat(out, "/")
  if p:sub(-1) == "/" and s ~= "/" then s = s .. "/" end
  return s .. query
end

-- Resolves a link against the page it's on. Returns nil for links we can't follow.
function html.resolve(base, href)
  href = href:gsub("^%s+", ""):gsub("%s+$", "")
  if href == "" then return base end
  if href:match("^%a[%w+.-]*:") then
    local scheme = href:match("^(%a[%w+.-]*):"):lower()
    if scheme == "http" or scheme == "https" or scheme == "hollow" then return href end
    return nil -- mailto:, javascript: and friends
  end
  local b = html.parseURL(base)
  if not b then return nil end
  if href:sub(1, 2) == "//" then return b.scheme .. ":" .. href end
  local origin = b.scheme .. "://" .. b.host
  if href:sub(1, 1) == "/" then return origin .. normalisePath(href) end
  if href:sub(1, 1) == "#" then return (base:gsub("#.*$", "")) .. href end
  local basePath = b.path:gsub("[?#].*$", "")
  if href:sub(1, 1) == "?" then return origin .. basePath .. href end
  local dir = basePath:match("^(.*/)") or "/"
  return origin .. normalisePath(dir .. href)
end

function html.urlencode(s)
  return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

function html.urldecode(s)
  return (s:gsub("%+", " "):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

-- Text ------------------------------------------------------------------------

local NAMED = {
  amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", copy = "(c)", reg = "(R)",
  trade = "TM", hellip = "...", mdash = "-", ndash = "-", lsquo = "'", rsquo = "'", ldquo = '"',
  rdquo = '"', bull = "\7", middot = "\183", laquo = "\171", raquo = "\187", times = "x",
  deg = "\176", euro = "EUR", pound = "\163", larr = "<-", rarr = "->", uarr = "^", darr = "v",
}

-- A Unicode code point as something the ComputerCraft font can show.
local WIDE = {
  [8216] = "'", [8217] = "'", [8218] = ",", [8220] = '"', [8221] = '"', [8211] = "-", [8212] = "-",
  [8226] = "\7", [8230] = "...", [8364] = "EUR", [8482] = "TM", [8592] = "<-", [8594] = "->",
  [8593] = "^", [8595] = "v", [9654] = "\16", [9664] = "\17", [10003] = "v", [10007] = "x",
  [160] = " ", [8203] = "", [65279] = "",
}
local function cpChar(cp)
  if cp < 32 then return " " end
  if cp < 127 then return string.char(cp) end
  if cp < 256 then return string.char(cp) end
  return WIDE[cp] or "?"
end

local function decodeUTF8(s)
  return (s:gsub("[\192-\247][\128-\191]+", function(seq)
    local c = seq:byte(1)
    local n = c >= 240 and 4 or c >= 224 and 3 or 2
    if #seq < n then return "?" end
    local cp = c % (2 ^ (7 - n))
    for i = 2, n do cp = cp * 64 + seq:byte(i) % 64 end
    return cpChar(cp) .. seq:sub(n + 1)
  end))
end

function html.entities(s)
  return (s:gsub("&(#?[%w]+);?", function(e)
    if e:sub(1, 1) == "#" then
      local n = e:sub(2, 2):lower() == "x" and tonumber(e:sub(3), 16) or tonumber(e:sub(2))
      if n then return cpChar(n) end
      return "&" .. e
    end
    return NAMED[e:lower()] or ("&" .. e)
  end))
end

-- Layout ----------------------------------------------------------------------

local SKIP = { script = true, style = true, head = true, noscript = true, svg = true, template = true,
  iframe = true, canvas = true, select = true, textarea = true, object = true, video = true, audio = true }
local BLOCK = { p = 1, div = 0, section = 0, article = 0, main = 0, header = 0, footer = 0, nav = 0,
  aside = 0, form = 0, ul = 1, ol = 1, dl = 1, table = 1, tr = 0, blockquote = 1, figure = 1,
  figcaption = 0, details = 0, summary = 0, dt = 0, dd = 0, center = 0, address = 1, fieldset = 1 }
local VOID = { br = true, hr = true, img = true, input = true, meta = true, link = true, wbr = true,
  source = true, area = true, base = true, col = true, embed = true, param = true, track = true }

-- colours: theme roles passed in so pages match the HollowOS palette
-- returns doc = { title = ..., lines = { { runs = { {text, fg, link} } , indent } }, links = { url, ... } }
function html.render(src, baseURL, width, theme, yield)
  local doc = { title = nil, lines = {}, links = {}, base = baseURL }
  local line, lineLen = {}, 0
  local indent = 0
  local skip, pre, bold, ital, heading = 0, 0, 0, 0, 0
  local link = nil
  local listStack = {}
  local pendingSpace = false
  local blankWanted = false
  local tokens = 0

  local function pushLine()
    doc.lines[#doc.lines + 1] = { runs = line, indent = indent }
    line, lineLen = {}, 0
    pendingSpace = false
  end
  local function lineEmpty() return lineLen == 0 end
  local function breakLine()
    if not lineEmpty() then pushLine() end
    pendingSpace = false
  end
  local function blankLine()
    breakLine()
    local last = doc.lines[#doc.lines]
    if last and #last.runs > 0 then doc.lines[#doc.lines + 1] = { runs = {}, indent = 0 } end
  end

  local function style()
    if link then return theme.link, link end
    if heading > 0 then return theme.heading end
    if bold > 0 then return theme.strong end
    if ital > 0 then return theme.em end
    if pre > 0 then return theme.code end
    return theme.text
  end

  local avail = function() return width - indent end

  local function addRun(text, fg, lnk)
    local last = line[#line]
    if last and last.fg == fg and last.link == lnk then last.text = last.text .. text
    else line[#line + 1] = { text = text, fg = fg, link = lnk } end
    lineLen = lineLen + #text
  end

  local function addWord(word)
    local fg, lnk = style()
    local need = #word + ((pendingSpace and not lineEmpty()) and 1 or 0)
    if lineLen + need > avail() and not lineEmpty() then pushLine() end
    if pendingSpace and not lineEmpty() then addRun(" ", lnk and fg or theme.text, lnk) end
    pendingSpace = false
    while #word > avail() do
      addRun(word:sub(1, avail() - lineLen), fg, lnk)
      word = word:sub(avail() - lineLen + 1)
      pushLine()
    end
    addRun(word, fg, lnk)
  end

  local function addText(t)
    if skip > 0 then return end
    t = decodeUTF8(html.entities(t))
    if pre > 0 then
      local first = true
      for part in (t .. "\n"):gmatch("([^\n]*)\n") do
        if not first then pushLine() end
        first = false
        part = part:gsub("\t", "    ")
        local fg = style()
        while #part > 0 do
          local room = avail() - lineLen
          if room <= 0 then pushLine(); room = avail() end
          addRun(part:sub(1, room), fg, link)
          part = part:sub(room + 1)
        end
      end
      return
    end
    if t:match("^%s") then pendingSpace = true end
    for word in t:gmatch("%S+") do
      addWord(word)
      pendingSpace = true
    end
    if not t:match("%s$") then pendingSpace = false end
  end

  local function attr(tag, name)
    return tag:match(name .. '%s*=%s*"([^"]*)"') or tag:match(name .. "%s*=%s*'([^']*)'")
      or tag:match(name .. "%s*=%s*([^%s>\"']+)")
  end

  local pos, n = 1, #src
  local titleText = nil
  while pos <= n do
    tokens = tokens + 1
    if yield and tokens % 1500 == 0 then yield() end
    local lt = src:find("<", pos, true)
    if not lt then addText(src:sub(pos)); break end
    if lt > pos then addText(src:sub(pos, lt - 1)) end
    if src:sub(lt, lt + 3) == "<!--" then
      local e = src:find("-->", lt + 4, true)
      pos = e and e + 3 or n + 1
    elseif src:sub(lt + 1, lt + 1) == "!" or src:sub(lt + 1, lt + 1) == "?" then
      local e = src:find(">", lt, true)
      pos = e and e + 1 or n + 1
    else
      -- find the end of the tag, stepping over quoted attribute values
      local i, q = lt + 1, nil
      while i <= n do
        local c = src:sub(i, i)
        if q then if c == q then q = nil end
        elseif c == '"' or c == "'" then q = c
        elseif c == ">" then break end
        i = i + 1
      end
      local tag = src:sub(lt + 1, i - 1)
      pos = i + 1
      local closing = tag:sub(1, 1) == "/"
      local name = (closing and tag:sub(2) or tag):match("^%s*([%w%-]+)")
      if not name then
        addText("<")
        pos = lt + 1
      else
        name = name:lower()
        if not closing and (name == "script" or name == "style" or name == "title" or name == "textarea") then
          -- raw text: jump straight to the closing tag
          local e1, e2 = src:lower():find("</" .. name .. "%s*>", pos)
          local body = e1 and src:sub(pos, e1 - 1) or ""
          pos = e2 and e2 + 1 or n + 1
          if name == "title" and not titleText then titleText = decodeUTF8(html.entities(body)):gsub("%s+", " ") end
        elseif SKIP[name] then
          if closing then skip = math.max(0, skip - 1) elseif not tag:match("/%s*$") then skip = skip + 1 end
        elseif skip == 0 then
          if name == "br" then
            if lineEmpty() then doc.lines[#doc.lines + 1] = { runs = {}, indent = indent } else pushLine() end
          elseif name == "hr" then
            breakLine()
            line[1] = { text = string.rep("\140", avail()), fg = theme.rule }
            lineLen = avail()
            pushLine()
          elseif name:match("^h[1-6]$") then
            if closing then heading = math.max(0, heading - 1); blankLine()
            else blankLine(); heading = heading + 1
              if name == "h1" or name == "h2" then addRun(name == "h1" and "\4 " or "\7 ", theme.heading) end
            end
          elseif name == "a" then
            if closing then link = nil
            else
              local href = attr(tag, "href")
              if href then
                local url = html.resolve(baseURL, html.entities(href))
                -- DuckDuckGo wraps results in a redirect: go straight to the real page
                if url and url:find("duckduckgo.com/l/", 1, true) then
                  local real = url:match("[?&]uddg=([^&]+)")
                  if real then url = html.urldecode(real) end
                end
                if url then
                  doc.links[#doc.links + 1] = url
                  link = #doc.links
                end
              end
            end
          elseif name == "b" or name == "strong" then bold = math.max(0, bold + (closing and -1 or 1))
          elseif name == "i" or name == "em" or name == "cite" or name == "q" then ital = math.max(0, ital + (closing and -1 or 1))
          elseif name == "pre" then
            breakLine()
            pre = math.max(0, pre + (closing and -1 or 1))
            if closing then blankLine() end
          elseif name == "code" or name == "kbd" or name == "samp" or name == "tt" then
            -- inline code: just a colour
            if pre == 0 then ital = math.max(0, ital + (closing and -1 or 1)) end
          elseif name == "li" then
            if not closing then
              breakLine()
              local top = listStack[#listStack]
              if top and top.ordered then
                top.n = top.n + 1
                addRun(top.n .. ". ", theme.bullet)
              else
                addRun("\7 ", theme.bullet)
              end
              pendingSpace = false
            end
          elseif name == "ul" or name == "ol" then
            if closing then
              breakLine() -- finish the last item while it still has the list's indent
              table.remove(listStack)
              indent = math.max(0, indent - 2)
              if #listStack == 0 then blankLine() end
            else
              if #listStack == 0 then blankLine() else breakLine() end
              listStack[#listStack + 1] = { ordered = name == "ol", n = tonumber(attr(tag, "start") or "") and tonumber(attr(tag, "start")) - 1 or 0 }
              indent = math.min(indent + 2, math.floor(width / 3))
            end
          elseif name == "td" or name == "th" then
            if not closing and not lineEmpty() then addRun("  ", theme.text) end
            if name == "th" then bold = math.max(0, bold + (closing and -1 or 1)) end
          elseif name == "img" then
            local alt = attr(tag, "alt")
            if alt and alt ~= "" then addWord("[" .. decodeUTF8(html.entities(alt)) .. "]") end
          elseif name == "input" then
            local ty = (attr(tag, "type") or "text"):lower()
            local v = attr(tag, "value") or attr(tag, "placeholder")
            if (ty == "submit" or ty == "button") and v then addWord("[" .. v .. "]") end
          elseif name == "button" then
            addRun(closing and "]" or "[", theme.rule)
          elseif BLOCK[name] then
            if BLOCK[name] == 1 then blankLine() else breakLine() end
          end
        end
      end
    end
  end
  breakLine()
  -- trim blank lines at the ends
  while doc.lines[1] and #doc.lines[1].runs == 0 do table.remove(doc.lines, 1) end
  while doc.lines[#doc.lines] and #doc.lines[#doc.lines].runs == 0 do table.remove(doc.lines) end
  doc.title = titleText and titleText:gsub("^%s+", ""):gsub("%s+$", "") or nil
  return doc
end

-- Plain text (and Lua files, markdown, JSON...) shown as-is, wrapped.
function html.renderText(src, width, theme)
  local doc = { lines = {}, links = {} }
  src = decodeUTF8(src):gsub("\r\n", "\n"):gsub("\t", "    ")
  for l in (src .. "\n"):gmatch("([^\n]*)\n") do
    repeat
      doc.lines[#doc.lines + 1] = { runs = { { text = l:sub(1, width), fg = theme.code } }, indent = 0 }
      l = l:sub(width + 1)
    until #l == 0
  end
  return doc
end

return html
]] },
  { path = "hollow/lib/maprender.lua", data = [[
-- HollowOS map drawing, shared by the Map app and the map monitor board.
-- Top-down, north up. A character cell is taller than it is wide, so a row covers 1.5x the
-- blocks a column does, which keeps distances looking right.

local M = {}
M.SCALES = { 1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024 }
local ROW = 1.5

local PLAYER_COLOURS = { colors.lime, colors.orange, colors.pink, colors.cyan, colors.yellow, colors.red, colors.magenta, colors.green }

function M.playerColour(name)
  local h = 0
  for i = 1, #name do h = (h * 31 + name:byte(i)) % 1000003 end
  return PLAYER_COLOURS[h % #PLAYER_COLOURS + 1]
end

-- The scale and centre that fit every marker (in `dim`) in a w x h area.
function M.fit(markers, w, h, dim)
  local minx, maxx, minz, maxz
  for _, m in ipairs(markers) do
    if not dim or not m.dim or m.dim == dim then
      minx = math.min(minx or m.x, m.x); maxx = math.max(maxx or m.x, m.x)
      minz = math.min(minz or m.z, m.z); maxz = math.max(maxz or m.z, m.z)
    end
  end
  if not minx then return 0, 0, 4 end
  local cx, cz = (minx + maxx) / 2, (minz + maxz) / 2
  for _, s in ipairs(M.SCALES) do
    if (maxx - minx) / s <= w - 4 and (maxz - minz) / (s * ROW) <= h - 2 then return cx, cz, s end
  end
  return cx, cz, M.SCALES[#M.SCALES]
end

local function glyph(m)
  if m.kind == "me" then return "@", colors.white
  elseif m.kind == "player" then return m.name:sub(1, 1):upper(), M.playerColour(m.name)
  elseif m.kind == "waypoint" then return "\4", m.colour or colors.yellow
  elseif m.kind == "pocket" then return "\7", colors.lightBlue
  else return "\7", colors.cyan end
end
M.glyph = glyph

-- Draws the map into the rectangle x0, y0, w, h of the current terminal.
-- view = { cx, cz, scale, dim, labels, selected }. Returns the drawn markers with screen positions.
function M.draw(ui, theme, x0, y0, w, h, view, markers)
  local s = view.scale
  ui.fill(x0, y0, w, h, theme.bg)

  -- grid: chunk lines, or bigger steps when zoomed out
  local step = 16
  while step / s < 4 do step = step * 2 end
  local left = view.cx - (w / 2) * s
  local top = view.cz - (h / 2) * s * ROW
  -- a dot where grid lines cross: enough to judge distance without clutter
  local cols, rows = {}, {}
  for col = 0, w - 1 do
    local wx = left + col * s
    if math.floor(wx / step) ~= math.floor((wx + s) / step) then cols[#cols + 1] = col end
  end
  for row = 0, h - 1 do
    local wz = top + row * s * ROW
    if math.floor(wz / step) ~= math.floor((wz + s * ROW) / step) then rows[#rows + 1] = row end
  end
  -- the ground, where it's been scanned (view.terrain = lib/terrain.lua's table)
  local ground = {}
  local T = view.terrain
  if T and (T.count > 0 or T.ov) then
    local bgHex = colors.toBlit(theme.bg)
    for row = 0, h - 1 do
      local wz = top + (row + 0.5) * s * ROW
      local line, any = {}, false
      ground[row] = {}
      for col = 0, w - 1 do
        local c = T.at(view.dim, left + (col + 0.5) * s, wz)
        line[col + 1] = c or bgHex
        if c then any = true; ground[row][col] = c end
      end
      if any then
        local bg = table.concat(line)
        term.setCursorPos(x0, y0 + row)
        term.blit(string.rep(" ", w), string.rep(colors.toBlit(theme.text), w), bg)
      end
    end
  end
  for _, row in ipairs(rows) do
    for _, col in ipairs(cols) do
      local c = ground[row] and ground[row][col]
      if not c then ui.text(x0 + col, y0 + row, "+", theme.panel, theme.bg) end
    end
  end

  -- markers: waypoints first, then computers, players, me on top
  local order = { waypoint = 1, computer = 2, pocket = 2, player = 3, me = 4 }
  local list = {}
  for _, m in ipairs(markers) do
    if not view.dim or not m.dim or m.dim == view.dim then list[#list + 1] = m end
  end
  table.sort(list, function(a, b) return (order[a.kind] or 0) < (order[b.kind] or 0) end)
  local drawn = {}
  for _, m in ipairs(list) do
    local sx = math.floor((m.x - left) / s)
    local sy = math.floor((m.z - top) / (s * ROW))
    local g, col = glyph(m)
    local off = false
    if sx < 0 then sx, g, off = 0, "\27", true elseif sx > w - 1 then sx, g, off = w - 1, "\26", true end
    if sy < 0 then sy, g, off = 0, "\24", true elseif sy > h - 1 then sy, g, off = h - 1, "\25", true end
    local sel = view.selected and view.selected == m.name
    ui.text(x0 + sx, y0 + sy, g, sel and theme.bg or col, sel and col or theme.bg)
    if view.labels and not off then
      local label = m.name
      if sx + 2 + #label <= w then ui.text(x0 + sx + 2, y0 + sy, label, col, theme.bg)
      elseif sx - 1 - #label >= 0 then ui.text(x0 + sx - #label - 1, y0 + sy, label, col, theme.bg) end
    end
    drawn[#drawn + 1] = { x = x0 + sx, y = y0 + sy, marker = m, off = off }
  end

  -- north arrow and scale
  ui.text(x0 + w - 2, y0, "\24N", theme.dim, theme.bg)
  local scaleTxt = step .. " blocks"
  if #scaleTxt + 4 < w then ui.text(x0 + w - #scaleTxt - 3, y0 + h - 1, ". " .. scaleTxt, theme.dim, theme.bg) end
  return drawn
end

-- The world position at a screen cell.
function M.toWorld(view, x0, y0, w, h, sx, sy)
  local s = view.scale
  local left = view.cx - (w / 2) * s
  local top = view.cz - (h / 2) * s * ROW
  return math.floor(left + (sx - x0 + 0.5) * s), math.floor(top + (sy - y0 + 0.5) * s * ROW)
end

return M
]] },
  { path = "hollow/lib/picture.lua", data = [[
-- HollowOS picture drawing: turns RGB pixels into the best picture a CC screen can show.
-- Each character cell shows 2 x 3 "pixels" (CC's drawing characters), and the screen's 16 colours
-- are swapped for the 16 that suit the picture best. picture.render() gives blit rows and a palette.

local picture = {}

-- Median cut: the 16 colours that best cover the picture.
local function palette16(r, g, b, n, yield, want)
  want = want or 16
  local idx = {}
  local step = math.max(1, math.floor(n / 6000)) -- a sample is plenty
  for i = 1, n, step do idx[#idx + 1] = i end
  local boxes = { idx }
  while #boxes < want do
    -- split the box with the widest colour range
    local best, bestRange, bestCh = nil, -1, nil
    for bi, box in ipairs(boxes) do
      if #box > 1 then
        local mins, maxs = { 255, 255, 255 }, { 0, 0, 0 }
        for _, i in ipairs(box) do
          local c = { r[i], g[i], b[i] }
          for k = 1, 3 do
            if c[k] < mins[k] then mins[k] = c[k] end
            if c[k] > maxs[k] then maxs[k] = c[k] end
          end
        end
        for k = 1, 3 do
          local range = maxs[k] - mins[k]
          if range > bestRange then best, bestRange, bestCh = bi, range, k end
        end
      end
    end
    if not best or bestRange <= 0 then break end
    local box = table.remove(boxes, best)
    local ch = ({ r, g, b })[bestCh]
    table.sort(box, function(x, y) return ch[x] < ch[y] end)
    local half = math.floor(#box / 2)
    local a, c = {}, {}
    for i = 1, #box do if i <= half then a[#a + 1] = box[i] else c[#c + 1] = box[i] end end
    boxes[#boxes + 1] = a
    boxes[#boxes + 1] = c
    yield()
  end
  local pal = {}
  for _, box in ipairs(boxes) do
    local sr, sg, sb = 0, 0, 0
    for _, i in ipairs(box) do sr, sg, sb = sr + r[i], sg + g[i], sb + b[i] end
    local k = math.max(1, #box)
    pal[#pal + 1] = { sr / k, sg / k, sb / k }
  end
  -- a few rounds of k-means: move each colour to the middle of the pixels closest to it
  for _ = 1, 4 do
    local sums = {}
    for c = 1, #pal do sums[c] = { 0, 0, 0, 0 } end
    for _, i in ipairs(idx) do
      local best, bd = 1, math.huge
      for c = 1, #pal do
        local p = pal[c]
        local dr, dg, db = r[i] - p[1], g[i] - p[2], b[i] - p[3]
        local d = dr * dr * 3 + dg * dg * 4 + db * db * 2
        if d < bd then best, bd = c, d end
      end
      local s = sums[best]
      s[1], s[2], s[3], s[4] = s[1] + r[i], s[2] + g[i], s[3] + b[i], s[4] + 1
    end
    for c = 1, #pal do
      local s = sums[c]
      if s[4] > 0 then pal[c] = { s[1] / s[4], s[2] / s[4], s[3] / s[4] } end
    end
    yield()
  end
  while #pal < want do pal[#pal + 1] = { 0, 0, 0 } end
  return pal
end

local function nearest(pal, R, G, B)
  local best, bd = 1, math.huge
  for i = 1, 16 do
    local p = pal[i]
    local dr, dg, db = R - p[1], G - p[2], B - p[3]
    local d = dr * dr * 3 + dg * dg * 4 + db * db * 2
    if d < bd then best, bd = i, d end
  end
  return best
end

local HEX = "0123456789abcdef"

-- opts.dither: nil = decide by the picture (photos yes, flat drawings no), true or false.
-- render(w, h, r, g, b, cols, rows, yield, keep, opts) -> { rows = { {text, fg, bg}, ... }, palette = { [i] = {r,g,b} },
-- x, y offsets to centre it }. The picture is fitted into cols x rows character cells.
-- keep: { [colour] = {r, g, b} } colours to leave as they are (the top bar's); the picture uses
-- them too, and picks the rest.
function picture.render(w, h, r, g, b, cols, rows, yield, keep, opts)
  opts = opts or {}
  yield = yield or function() end
  -- fit (keeping its shape: a pixel here is about square) and scale with nearest neighbour
  local pw, ph = cols * 2, rows * 3
  local s = math.min(pw / w, ph / h)
  local tw, th = math.max(2, math.floor(w * s)), math.max(3, math.floor(h * s))
  tw, th = tw - tw % 2, th - th % 3
  -- opts.fill: cover the whole area (cropping the edges), like a wallpaper
  local fill = opts.fill
  local fs_, ox, oy
  if fill then
    fs_ = math.max(pw / w, ph / h)
    tw, th = pw, ph
    ox, oy = (w * fs_ - tw) / 2, (h * fs_ - th) / 2
  end
  local R, G, B = {}, {}, {}
  for y = 0, th - 1 do
    local sy = fill and math.min(h - 1, math.floor((y + oy) / fs_)) * w or math.min(h - 1, math.floor(y * h / th)) * w
    for x = 0, tw - 1 do
      local sx = fill and math.floor((x + ox) / fs_) or math.floor(x * w / tw)
      local i = sy + math.min(w - 1, sx) + 1
      local k = y * tw + x + 1
      R[k], G[k], B[k] = r[i], g[i], b[i]
    end
  end
  yield()
  local kept, nKeep = {}, 0
  for c, rgb in pairs(keep or {}) do
    local slot = math.floor(math.log(c) / math.log(2) + 0.5) + 1
    kept[slot] = rgb; nKeep = nKeep + 1
  end
  local picked = (16 - nKeep > 0) and palette16(R, G, B, tw * th, yield, 16 - nKeep) or {}
  local pal, k = {}, 1
  for slot = 1, 16 do
    if kept[slot] then pal[slot] = kept[slot]
    else pal[slot] = picked[k]; k = k + 1 end
  end
  -- each pixel's colour; first, how far off plain matching would be
  local P = {}
  local errSum = 0
  for k = 1, tw * th do
    local c = nearest(pal, R[k], G[k], B[k])
    P[k] = c
    local p = pal[c]
    errSum = errSum + math.abs(R[k] - p[1]) + math.abs(G[k] - p[2]) + math.abs(B[k] - p[3])
    if k % 4000 == 0 then yield() end
  end
  local avgErr = errSum / (tw * th)
  local dither = opts.dither
  if dither == nil then
    -- photos and gradients have lots of distinct colours; drawings and pixel art have few
    local seen, distinct = {}, 0
    for k = 1, tw * th, 3 do
      local key = math.floor(R[k] / 8) * 1024 + math.floor(G[k] / 8) * 32 + math.floor(B[k] / 8)
      if not seen[key] then seen[key] = true; distinct = distinct + 1 end
    end
    dither = distinct > 48 and avgErr > 4
  end
  if dither then
    -- Floyd-Steinberg, back and forth along the rows, a little softened so it isn't noisy
    local er, eg, eb = {}, {}, {}
    for k = 1, tw * th do er[k], eg[k], eb[k] = 0, 0, 0 end
    local soft = 0.8
    for y = 0, th - 1 do
      local ltr = y % 2 == 0
      local x0, x1, dx = 0, tw - 1, 1
      if not ltr then x0, x1, dx = tw - 1, 0, -1 end
      for x = x0, x1, dx do
        local k = y * tw + x + 1
        local cr = math.max(0, math.min(255, R[k] + er[k]))
        local cg = math.max(0, math.min(255, G[k] + eg[k]))
        local cb = math.max(0, math.min(255, B[k] + eb[k]))
        local c = nearest(pal, cr, cg, cb)
        P[k] = c
        local p = pal[c]
        -- capped, so a colour the palette can't match doesn't spray odd dots around
        local function cap(v) return math.max(-36, math.min(36, v)) end
        local qr, qg, qb = cap((cr - p[1]) * soft), cap((cg - p[2]) * soft), cap((cb - p[3]) * soft)
        local function push(xx, yy, f)
          if xx >= 0 and xx < tw and yy < th then
            local j = yy * tw + xx + 1
            er[j], eg[j], eb[j] = er[j] + qr * f, eg[j] + qg * f, eb[j] + qb * f
          end
        end
        push(x + dx, y, 7 / 16)
        push(x - dx, y + 1, 3 / 16)
        push(x, y + 1, 5 / 16)
        push(x + dx, y + 1, 1 / 16)
      end
      if y % 6 == 0 then yield() end
    end
  end
  -- each 2 x 3 cell: its two main colours, then which pixels take which
  local out = {}
  local cw, chh = tw / 2, th / 3
  for cy = 0, chh - 1 do
    local text, fg, bg = {}, {}, {}
    for cx = 0, cw - 1 do
      local px = {}
      for dy = 0, 2 do
        for dx = 0, 1 do
          px[#px + 1] = P[(cy * 3 + dy) * tw + cx * 2 + dx + 1]
        end
      end
      local count = {}
      for _, c in ipairs(px) do count[c] = (count[c] or 0) + 1 end
      local c1, c2, n1, n2 = px[6], nil, -1, -1
      for c, n in pairs(count) do
        if n > n1 then c2, n2 = c1, n1; c1, n1 = c, n
        elseif n > n2 then c2, n2 = c, n end
      end
      if not c2 or n2 <= 0 then c2 = c1 end
      -- pixels in other colours go to whichever of the two is closer
      local bits = {}
      for i, c in ipairs(px) do
        if c == c1 then bits[i] = 1
        elseif c == c2 then bits[i] = 0
        else
          local p, a1, a2 = pal[c], pal[c1], pal[c2]
          local d1 = (p[1] - a1[1]) ^ 2 + (p[2] - a1[2]) ^ 2 + (p[3] - a1[3]) ^ 2
          local d2 = (p[1] - a2[1]) ^ 2 + (p[2] - a2[2]) ^ 2 + (p[3] - a2[3]) ^ 2
          bits[i] = d1 <= d2 and 1 or 0
        end
      end
      -- the drawing characters can't light the bottom-right pixel: make it the background
      local f, bk = c1, c2
      if bits[6] == 1 then
        for i = 1, 6 do bits[i] = 1 - bits[i] end
        f, bk = c2, c1
      end
      local v = 0
      for i = 1, 5 do if bits[i] == 1 then v = v + 2 ^ (i - 1) end end
      text[#text + 1] = string.char(128 + v)
      fg[#fg + 1] = HEX:sub(f, f)
      bg[#bg + 1] = HEX:sub(bk, bk)
    end
    out[#out + 1] = { table.concat(text), table.concat(fg), table.concat(bg) }
    if cy % 4 == 0 then yield() end
  end
  return {
    rows = out, palette = pal, kept = kept, cols = cw, lines = chh, dithered = dither,
    x = math.floor((cols - cw) / 2) + 1, y = math.floor((rows - chh) / 2) + 1,
  }
end

-- Draw a rendered picture on t (the current terminal if nil), with its palette.
function picture.draw(pic, t, bgIndex)
  t = t or term.current()
  for i = 1, 16 do
    local p = pic.palette[i]
    if not (pic.kept and pic.kept[i]) then
      t.setPaletteColour(2 ^ (i - 1), p[1] / 255, p[2] / 255, p[3] / 255)
    end
  end
  -- the darkest colour fills around the picture
  local dark, dv = 1, math.huge
  for i = 1, 16 do
    local p = pic.palette[i]
    local v = p[1] + p[2] + p[3]
    if v < dv then dark, dv = i, v end
  end
  t.setBackgroundColour(2 ^ (dark - 1))
  t.clear()
  for i, row in ipairs(pic.rows) do
    t.setCursorPos(pic.x, pic.y + i - 1)
    t.blit(row[1], row[2], row[3])
  end
  return 2 ^ (dark - 1)
end

return picture
]] },
  { path = "hollow/lib/png.lua", data = [=[
-- HollowOS PNG decoder: inflate + PNG, in plain Lua, streaming.
-- png.decode(data, tw, th, opts) reads a PNG (a string) and shrinks it to fit tw x th pixels as it
-- goes (row by row, so even big images don't need much memory). Returns w, h and r, g, b tables
-- (index = y * w + x + 1, values 0-255), or nil and an error. opts.yield is called now and then
-- (CC stops programs that run too long without yielding); opts.bg is the colour behind transparency.

local band, bor, rshift, lshift = bit32.band, bit32.bor, bit32.rshift, bit32.lshift
local byte, char = string.byte, string.char

local png = {}

-- Inflate (RFC 1951) -------------------------------------------------------------------

local LBASE = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 }
local LEXT = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 }
local DBASE = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 }
local DEXT = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 }
local CLORDER = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }

-- A Huffman table as a lookup: code bits (read LSB first) -> symbol, for every length.
local function huffman(lengths, n)
  local count = {}
  for i = 0, 15 do count[i] = 0 end
  for i = 0, n - 1 do count[lengths[i] or 0] = count[lengths[i] or 0] + 1 end
  count[0] = 0
  local nextCode, code = {}, 0
  for bits = 1, 15 do
    code = lshift(code + count[bits - 1], 1)
    nextCode[bits] = code
  end
  -- map: [len] = { [reversed code] = symbol }
  local map, maxLen = {}, 0
  for sym = 0, n - 1 do
    local len = lengths[sym] or 0
    if len > 0 then
      local c = nextCode[len]
      nextCode[len] = c + 1
      local r = 0
      for _ = 1, len do r = bor(lshift(r, 1), band(c, 1)); c = rshift(c, 1) end
      map[len] = map[len] or {}
      map[len][r] = sym
      if len > maxLen then maxLen = len end
    end
  end
  return { map = map, max = maxLen }
end

local fixedLit, fixedDist
local function fixedTables()
  if fixedLit then return fixedLit, fixedDist end
  local l = {}
  for i = 0, 143 do l[i] = 8 end
  for i = 144, 255 do l[i] = 9 end
  for i = 256, 279 do l[i] = 7 end
  for i = 280, 287 do l[i] = 8 end
  fixedLit = huffman(l, 288)
  local d = {}
  for i = 0, 29 do d[i] = 5 end
  fixedDist = huffman(d, 30)
  return fixedLit, fixedDist
end

-- inflate(data, start, sink, yield): sink(byteValue) for every output byte.
local function inflate(data, start, sink, yield)
  local pos, bitbuf, bitcnt = start, 0, 0
  local len = #data
  local function bits(n)
    while bitcnt < n do
      if pos > len then error("the image data ends too early", 0) end
      bitbuf = bitbuf + lshift(byte(data, pos), bitcnt)
      pos = pos + 1
      bitcnt = bitcnt + 8
    end
    local v = band(bitbuf, lshift(1, n) - 1)
    bitbuf = rshift(bitbuf, n)
    bitcnt = bitcnt - n
    return v
  end
  local function decode(h)
    local code, l = 0, 0
    local map = h.map
    while l < h.max do
      code = code + lshift(bits(1), l)
      l = l + 1
      local m = map[l]
      if m then
        local s = m[code]
        if s then return s end
      end
    end
    error("bad compressed data", 0)
  end
  -- the 32 KiB window for back-references
  local win, wpos = {}, 0
  local count = 0
  local function out(b)
    win[wpos] = b
    wpos = band(wpos + 1, 32767)
    sink(b)
    count = count + 1
    if count >= 20000 then count = 0; yield() end
  end
  repeat
    local final = bits(1)
    local kind = bits(2)
    if kind == 0 then
      bitbuf, bitcnt = 0, 0
      local n = byte(data, pos) + byte(data, pos + 1) * 256
      pos = pos + 4
      for i = 0, n - 1 do out(byte(data, pos + i)) end
      pos = pos + n
    else
      local lit, dist
      if kind == 1 then lit, dist = fixedTables()
      elseif kind == 2 then
        local hlit, hdist, hclen = bits(5) + 257, bits(5) + 1, bits(4) + 4
        local cl = {}
        for i = 1, hclen do cl[CLORDER[i]] = bits(3) end
        local clh = huffman(cl, 19)
        local lens, i = {}, 0
        while i < hlit + hdist do
          local sym = decode(clh)
          if sym < 16 then lens[i] = sym; i = i + 1
          elseif sym == 16 then
            local prev = lens[i - 1] or 0
            for _ = 1, 3 + bits(2) do lens[i] = prev; i = i + 1 end
          elseif sym == 17 then
            for _ = 1, 3 + bits(3) do lens[i] = 0; i = i + 1 end
          else
            for _ = 1, 11 + bits(7) do lens[i] = 0; i = i + 1 end
          end
        end
        local ll, dl = {}, {}
        for j = 0, hlit - 1 do ll[j] = lens[j] end
        for j = 0, hdist - 1 do dl[j] = lens[hlit + j] end
        lit, dist = huffman(ll, hlit), huffman(dl, hdist)
      else
        error("bad compressed data", 0)
      end
      while true do
        local sym = decode(lit)
        if sym < 256 then out(sym)
        elseif sym == 256 then break
        else
          sym = sym - 257
          local length = LBASE[sym + 1] + bits(LEXT[sym + 1])
          local ds = decode(dist)
          local d = DBASE[ds + 1] + bits(DEXT[ds + 1])
          local from = band(wpos - d, 32767)
          for _ = 1, length do
            out(win[from])
            from = band(from + 1, 32767)
          end
        end
      end
    end
  until final == 1
end
png.inflate = inflate

-- PNG ------------------------------------------------------------------------------------

local function u32(s, i)
  local a, b, c, d = byte(s, i, i + 3)
  return ((a * 256 + b) * 256 + c) * 256 + d
end

function png.isPNG(data) return data:sub(1, 8) == "\137PNG\r\n\26\n" end

function png.size(data)
  if not png.isPNG(data) then return nil end
  return u32(data, 17), u32(data, 21)
end

function png.decode(data, tw, th, opts)
  opts = opts or {}
  local yield = opts.yield or function() end
  local bgR, bgG, bgB = (opts.bg or { 22, 20, 43 })[1], (opts.bg or { 22, 20, 43 })[2], (opts.bg or { 22, 20, 43 })[3]
  if not png.isPNG(data) then return nil, "That isn't a PNG image" end
  local pos = 9
  local W, H, depth, ctype, interlace
  local plte, trns = nil, nil
  local idat = {}
  while pos <= #data do
    local clen = u32(data, pos)
    local ctyp = data:sub(pos + 4, pos + 7)
    local body = data:sub(pos + 8, pos + 7 + clen)
    if ctyp == "IHDR" then
      W, H = u32(body, 1), u32(body, 5)
      depth, ctype, interlace = byte(body, 9), byte(body, 10), byte(body, 13)
    elseif ctyp == "PLTE" then plte = body
    elseif ctyp == "tRNS" then trns = body
    elseif ctyp == "IDAT" then idat[#idat + 1] = body
    elseif ctyp == "IEND" then break end
    pos = pos + 12 + clen
  end
  if not W then return nil, "The PNG has no header" end
  if interlace ~= 0 then return nil, "Interlaced PNGs aren't supported (save it again without interlacing)" end
  local channels = ({ [0] = 1, [2] = 3, [3] = 1, [4] = 2, [6] = 4 })[ctype]
  if not channels then return nil, "Unknown PNG colour type" end
  local bpp = math.max(1, math.floor(channels * depth / 8))   -- bytes per pixel, for filtering
  local stride = math.ceil(W * channels * depth / 8)          -- bytes per row
  local zdata = table.concat(idat)

  -- the size to shrink to, keeping the shape
  local scale = math.min(tw / W, th / H, 1)
  local ow, oh = math.max(1, math.floor(W * scale + 0.5)), math.max(1, math.floor(H * scale + 0.5))
  local sr, sg, sb, sn = {}, {}, {}, {}
  for i = 1, ow * oh do sr[i], sg[i], sb[i], sn[i] = 0, 0, 0, 0 end
  local colOut = {}
  for x = 0, W - 1 do colOut[x] = math.min(ow - 1, math.floor(x * ow / W)) end

  local prev, cur = {}, {}
  for i = 1, stride do prev[i] = 0 end
  local row, inRow, filter = 0, -1, 0  -- inRow -1: next byte is the filter type
  local maxv = lshift(1, depth) - 1

  local function sample(i)
    -- value of sample i (0-based) in the current row, for depths below 8
    if depth == 8 then return cur[i + 1] end
    if depth == 16 then return cur[i * 2 + 1] end
    local bitpos = i * depth
    local b = cur[math.floor(bitpos / 8) + 1]
    local shift = 8 - depth - (bitpos % 8)
    return band(rshift(b, shift), maxv)
  end

  local function finishRow()
    local oy = math.min(oh - 1, math.floor(row * oh / H))
    local base = oy * ow
    for x = 0, W - 1 do
      local r, g, b, a
      if ctype == 2 then
        r, g, b, a = sample(x * 3), sample(x * 3 + 1), sample(x * 3 + 2), 255
      elseif ctype == 6 then
        r, g, b, a = sample(x * 4), sample(x * 4 + 1), sample(x * 4 + 2), sample(x * 4 + 3)
      elseif ctype == 0 then
        local v = sample(x)
        if depth < 8 then v = math.floor(v * 255 / maxv) end
        r, g, b, a = v, v, v, 255
      elseif ctype == 4 then
        local v = sample(x * 2)
        r, g, b, a = v, v, v, sample(x * 2 + 1)
      else -- palette
        local p = sample(x)
        r, g, b = byte(plte, p * 3 + 1) or 0, byte(plte, p * 3 + 2) or 0, byte(plte, p * 3 + 3) or 0
        a = trns and byte(trns, p + 1) or 255
      end
      if a < 255 then
        r = math.floor((r * a + bgR * (255 - a)) / 255)
        g = math.floor((g * a + bgG * (255 - a)) / 255)
        b = math.floor((b * a + bgB * (255 - a)) / 255)
      end
      local k = base + colOut[x] + 1
      sr[k] = sr[k] + r; sg[k] = sg[k] + g; sb[k] = sb[k] + b; sn[k] = sn[k] + 1
    end
    prev, cur = cur, prev
    row = row + 1
    if row % 8 == 0 then yield(row / H) end
  end

  local function sink(v)
    if row >= H then return end
    if inRow < 0 then
      filter = v
      inRow = 0
      return
    end
    inRow = inRow + 1
    local i = inRow
    local a = i > bpp and cur[i - bpp] or 0
    local up = prev[i]
    if filter == 1 then v = band(v + a, 255)
    elseif filter == 2 then v = band(v + up, 255)
    elseif filter == 3 then v = band(v + math.floor((a + up) / 2), 255)
    elseif filter == 4 then
      local c = i > bpp and prev[i - bpp] or 0
      local p = a + up - c
      local pa, pb, pc = math.abs(p - a), math.abs(p - up), math.abs(p - c)
      local pr = (pa <= pb and pa <= pc) and a or (pb <= pc and up or c)
      v = band(v + pr, 255)
    end
    cur[i] = v
    if inRow == stride then
      finishRow()
      inRow = -1
    end
  end

  -- zlib wrapper: 2 header bytes, then deflate
  local ok, err = pcall(inflate, zdata, 3, sink, function() yield(row / H) end)
  if not ok then return nil, err end
  for i = 1, ow * oh do
    local n = sn[i]
    if n > 0 then sr[i], sg[i], sb[i] = sr[i] / n, sg[i] / n, sb[i] / n
    else sr[i], sg[i], sb[i] = bgR, bgG, bgB end
  end
  return ow, oh, sr, sg, sb
end

return png
]=] },
  { path = "hollow/lib/questbook.lua", data = [[
-- HollowOS quest book: a modpack's Ember's Questing quests (converted by tools/questbook.py and put
-- on GitHub), read one chapter at a time and kept in memory. Progress is kept by HollowOS, per book,
-- and shared with the other computers on your network.
-- Use: local qb = dofile("/hollow/lib/questbook.lua")(hollow)
-- Made once and kept on the hollow table, so the Quests app and the monitor board share it.
return function(hollow)
if hollow.questbook then return hollow.questbook end

local cfg = hollow.config
cfg.quests = cfg.quests or {}
local qc = cfg.quests
local DEFAULT = "https://raw.githubusercontent.com/Darkmoon-Hollow-Development/HollowOS/main/questbooks/chevron_ten/"
qc.url = qc.url or DEFAULT
qc.done = qc.done or {}

local qb = { index = nil, chapters = {}, err = nil, DEFAULT = DEFAULT }
hollow.questbook = qb

local function key() return qc.url end
local function doneSet()
  qc.done[key()] = qc.done[key()] or {}
  return qc.done[key()]
end

local function get(url)
  if not http then return nil, "HTTP is turned off for computers on this server" end
  local ok, res, e = pcall(http.get, { url = url .. "?t=" .. math.floor(os.epoch("utc") / 60000), binary = true })
  if not ok or not res then return nil, tostring(e or res or "no answer") end
  local body = res.readAll()
  res.close()
  return body
end

local function parse(body)
  body = (body or ""):gsub("^%-%-[^\n]*\n", "")
  local t = textutils.unserialize(body)
  if type(t) ~= "table" then return nil end
  return t
end

-- The book's chapter list (downloaded once)
function qb.loadIndex(force)
  if qb.index and not force then return qb.index end
  local body, e = get(qc.url .. "index.lua")
  if not body then qb.err = "Couldn't download the quest book: " .. tostring(e); return nil end
  local t = parse(body)
  if not t or type(t.chapters) ~= "table" then qb.err = "That isn't a HollowOS quest book (index.lua)"; return nil end
  qb.index, qb.err = t, nil
  if force then qb.chapters = {} end
  return t
end

function qb.chapter(id)
  if qb.chapters[id] then return qb.chapters[id] end
  local body, e = get(qc.url .. id .. ".lua")
  if not body then qb.err = "Couldn't download the chapter: " .. tostring(e); return nil end
  local t = parse(body)
  if not t or type(t.quests) ~= "table" then qb.err = "That chapter file is broken"; return nil end
  t.byId = {}
  for _, q in ipairs(t.quests) do t.byId[q.id] = q; q.chapter = id end
  qb.chapters[id] = t
  return t
end

function qb.setBook(url)
  if url:sub(-1) ~= "/" then url = url .. "/" end
  qc.url = url
  hollow.saveConfig()
  qb.index, qb.chapters = nil, {}
end

-- Progress ----------------------------------------------------------------------

function qb.isDone(chapterId, questId)
  local d = doneSet()[chapterId]
  return d ~= nil and d[questId] == true
end
-- done in any chapter (dependencies can point at another chapter's quest)
function qb.doneAnywhere(questId)
  for _, d in pairs(doneSet()) do if d[questId] then return true end end
  return false
end

function qb.setDone(chapterId, questId, done, fromNetwork)
  local set = doneSet()
  set[chapterId] = set[chapterId] or {}
  set[chapterId][questId] = done or nil
  hollow.saveConfig()
  os.queueEvent("hollow_quests")
  -- tell the rest of the network (same book), so a team shares progress
  if not fromNetwork and hollow.net and hollow.net.quest then pcall(hollow.net.quest, key(), chapterId, questId, done) end
end

-- called by the network service when another computer ticks a quest
function qb.remote(book, chapterId, questId, done)
  if book ~= key() then return end
  qb.setDone(chapterId, questId, done, true)
end

function qb.doneCount(chapterId)
  local n = 0
  for _ in pairs(doneSet()[chapterId] or {}) do n = n + 1 end
  return n
end

function qb.total()
  local done, all = 0, 0
  for _, c in ipairs((qb.index and qb.index.chapters) or {}) do
    all = all + (c.count or 0)
    done = done + math.min(c.count or 0, qb.doneCount(c.id))
  end
  return done, all
end

-- Pins: quests you're keeping an eye on, as "chapter/quest" ------------------------
qc.pins = qc.pins or {}
local function pinSet()
  qc.pins[key()] = qc.pins[key()] or {}
  return qc.pins[key()]
end
function qb.isPinned(q) return pinSet()[q.chapter .. "/" .. q.id] == true end
function qb.togglePin(q)
  local set, k = pinSet(), q.chapter .. "/" .. q.id
  set[k] = (not set[k]) or nil
  hollow.saveConfig()
  os.queueEvent("hollow_quests")
end
-- pinned quests (loads their chapters); done ones drop off the end
function qb.pinned()
  local out = {}
  for k in pairs(pinSet()) do
    local ch, id = k:match("^([^/]+)/(.+)$")
    local c = ch and qb.chapter(ch)
    if c and c.byId[id] then out[#out + 1] = c.byId[id] end
  end
  table.sort(out, function(a, b)
    local da, db = qb.isDone(a.chapter, a.id), qb.isDone(b.chapter, b.id)
    if da ~= db then return db end
    return a.title < b.title
  end)
  return out
end

-- Every chapter (downloads the ones not loaded yet; tick(i, n) shows progress)
function qb.loadAll(tick)
  for i, c in ipairs((qb.index and qb.index.chapters) or {}) do
    if tick then tick(i, #qb.index.chapters) end
    qb.chapter(c.id)
  end
end

-- Quests whose title, description or task items mention the text
function qb.find(text)
  text = text:lower()
  local out = {}
  for _, c in ipairs((qb.index and qb.index.chapters) or {}) do
    local ch = qb.chapters[c.id]
    for _, q in ipairs(ch and ch.quests or {}) do
      local hay = q.title:lower() .. " " .. table.concat(q.desc or {}, " "):lower()
      for _, t in ipairs(q.tasks or {}) do hay = hay .. " " .. tostring(t.item or t.block or t.entity or t.adv or ""):lower() end
      if hay:find(text, 1, true) then out[#out + 1] = q end
    end
  end
  return out
end

-- Import from Ember's Questing ---------------------------------------------------
-- The mod keeps everyone's progress in the world's data/embersquesting_progress.dat (gzip + NBT).
-- HollowOS can read a copy of that file: dragged onto the computer's screen, or put in its folder.

local function gunzip(data, tick)
  if data:byte(1) ~= 0x1f or data:byte(2) ~= 0x8b then return data end
  local band = bit32.band
  local flg, pos = data:byte(4), 11
  if band(flg, 4) ~= 0 then pos = pos + 2 + data:byte(pos) + data:byte(pos + 1) * 256 end
  if band(flg, 8) ~= 0 then pos = data:find("\0", pos, true) + 1 end
  if band(flg, 16) ~= 0 then pos = data:find("\0", pos, true) + 1 end
  if band(flg, 2) ~= 0 then pos = pos + 2 end
  local png = dofile("/hollow/lib/png.lua")
  local parts, buf, n = {}, {}, 0
  png.inflate(data, pos, function(b)
    n = n + 1
    buf[n] = string.char(b)
    if n >= 4096 then parts[#parts + 1] = table.concat(buf); buf, n = {}, 0 end
  end, tick or function() end)
  parts[#parts + 1] = table.concat(buf, "", 1, n)
  return table.concat(parts)
end

-- A small NBT reader: compounds become tables, lists become arrays; numbers we don't need are skipped
local function readNBT(s)
  local pos = 1
  local function u8() local b = s:byte(pos); pos = pos + 1; return b end
  local function u16() local a, b = s:byte(pos, pos + 1); pos = pos + 2; return a * 256 + b end
  local function i32()
    local a, b, c, d = s:byte(pos, pos + 3); pos = pos + 4
    local v = ((a * 256 + b) * 256 + c) * 256 + d
    if v >= 2147483648 then v = v - 4294967296 end
    return v
  end
  local function str() local l = u16(); local v = s:sub(pos, pos + l - 1); pos = pos + l; return v end
  local payload
  payload = function(t)
    if t == 1 then local v = u8(); return v >= 128 and v - 256 or v
    elseif t == 2 then local v = u16(); return v >= 32768 and v - 65536 or v
    elseif t == 3 then return i32()
    elseif t == 4 then pos = pos + 8; return 0
    elseif t == 5 then pos = pos + 4; return 0
    elseif t == 6 then pos = pos + 8; return 0
    elseif t == 7 then local n = i32(); pos = pos + n; return {}
    elseif t == 8 then return str()
    elseif t == 9 then
      local et, n = u8(), i32()
      local out = {}
      for i = 1, n do out[i] = payload(et) end
      return out
    elseif t == 10 then
      local out = {}
      while true do
        local tt = u8()
        if tt == 0 or tt == nil then return out end
        local k = str()
        out[k] = payload(tt)
      end
    elseif t == 11 then local n = i32(); pos = pos + 4 * n; return {}
    elseif t == 12 then local n = i32(); pos = pos + 8 * n; return {}
    end
    error("not an NBT file")
  end
  local t = u8()
  str()
  return payload(t)
end

-- Read embersquesting_progress.dat. Returns a list of { owner = uuid, quests = { "chapter/quest", ... } },
-- most quests first, or nil and a reason.
function qb.readProgress(data, tick)
  local ok, raw = pcall(gunzip, data, tick)
  if not ok then return nil, "That file isn't Ember's Questing progress (it didn't unzip)" end
  local ok2, root = pcall(readNBT, raw)
  if not ok2 or type(root) ~= "table" then return nil, "That file isn't Ember's Questing progress" end
  local owners = (root.data or root).owners
  if type(owners) ~= "table" then return nil, "No quest progress in that file" end
  local out = {}
  for uuid, o in pairs(owners) do
    local list = {}
    for id, q in pairs((type(o) == "table" and o.quests) or {}) do
      if type(q) == "table" and (q.completed == 1 or (q.completions or 0) > 0) then list[#list + 1] = id end
    end
    if #list > 0 then out[#out + 1] = { owner = uuid, quests = list } end
  end
  table.sort(out, function(a, b) return #a.quests > #b.quests end)
  if #out == 0 then return nil, "Nobody has finished a quest in that file yet" end
  return out
end

-- Mark a list of "chapter/quest" ids done; returns how many were new. Shares them in one go.
function qb.importDone(list)
  local set = doneSet()
  local new, shared = 0, {}
  for _, id in ipairs(list) do
    local ch, q = id:match("^([^/]+)/(.+)$")
    if ch then
      set[ch] = set[ch] or {}
      if not set[ch][q] then set[ch][q] = true; new = new + 1 end
      shared[#shared + 1] = id
    end
  end
  hollow.saveConfig()
  os.queueEvent("hollow_quests")
  if hollow.net and hollow.net.questBulk then pcall(hollow.net.questBulk, key(), shared) end
  return new
end
function qb.remoteBulk(book, list)
  if book ~= key() then return end
  local set = doneSet()
  for _, id in ipairs(list) do
    local ch, q = tostring(id):match("^([^/]+)/(.+)$")
    if ch then set[ch] = set[ch] or {}; set[ch][q] = true end
  end
  hollow.saveConfig()
  os.queueEvent("hollow_quests")
end

-- Names and tasks ---------------------------------------------------------------

function qb.pretty(id)
  id = tostring(id or "?")
  local rs = hollow.storage
  if rs and rs.byName and rs.byName[id] then return rs.byName[id].label end
  local last = id:match("([^:/]+)$") or id
  last = last:gsub("_", " ")
  return (last:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end

-- How many of an item storage has (nil when there's no storage to look in)
local function inStorage(item)
  local rs = hollow.storage
  if not rs or rs.err or not rs.byName or not rs.updated then return nil end
  return rs.amount(item)
end

-- One line describing a task, and whether HollowOS can see it's done (true/false/nil = can't tell)
function qb.task(t)
  local n = t.n or 1
  local cnt = n > 1 and (n .. " x ") or ""
  if t.t == "item" then
    local have = inStorage(t.item)
    local line = "Get " .. cnt .. qb.pretty(t.item)
    if have then return line .. " (" .. math.min(have, n) .. "/" .. n .. " in storage)", have >= n end
    return line, nil
  elseif t.t == "craft" then return "Craft " .. cnt .. qb.pretty(t.item), nil
  elseif t.t == "advancement" then return "Advancement: " .. qb.pretty(t.adv), nil
  elseif t.t == "place_block" then return "Place " .. cnt .. qb.pretty(t.block), nil
  elseif t.t == "kill" then return "Defeat " .. cnt .. qb.pretty(t.entity), nil
  elseif t.t == "observe" then return "Look at " .. qb.pretty(t.block), nil
  elseif t.t == "location" then
    if t.structure then return "Find " .. qb.pretty(t.structure), nil end
    if t.biome then return "Visit " .. qb.pretty(t.biome), nil end
    if t.dimension then return "Go to " .. qb.pretty(t.dimension), nil end
    return "Go somewhere", nil
  end
  return tostring(t.t), nil
end

function qb.reward(r)
  if r.t == "xp" then return r.n .. " XP" end
  if r.t == "item" then return (r.n > 1 and (r.n .. " x ") or "") .. qb.pretty(r.item) end
  return "?"
end

-- "done", "ready" (every task looks done from storage), "open" or "locked"
function qb.status(q)
  if qb.isDone(q.chapter, q.id) then return "done" end
  for _, d in ipairs(q.deps or {}) do if not qb.doneAnywhere(d) then return "locked" end end
  if q.any and #q.any > 0 then
    local ok = false
    for _, d in ipairs(q.any) do if qb.doneAnywhere(d) then ok = true end end
    if not ok then return "locked" end
  end
  local all, seen = true, false
  for _, t in ipairs(q.tasks or {}) do
    local _, ok = qb.task(t)
    if ok == nil or ok == false then all = false end
    seen = true
  end
  if seen and all then return "ready" end
  return "open"
end

-- The next quests to do in a loaded chapter (ready first, then open), at most n
function qb.next(chapterId, n)
  local c = qb.chapters[chapterId]
  if not c then return {} end
  local ready, open = {}, {}
  for _, q in ipairs(c.quests) do
    local s = qb.status(q)
    if s == "ready" then ready[#ready + 1] = q elseif s == "open" and not q.optional then open[#open + 1] = q end
  end
  for _, q in ipairs(open) do ready[#ready + 1] = q end
  while #ready > (n or 5) do table.remove(ready) end
  return ready
end

return qb
end
]] },
  { path = "hollow/lib/radarscope.lua", data = [[
-- HollowOS radar scope: draws Create: Radars contacts on a round screen, north up.
-- scope.draw(x, y, w, h, opts) draws on the current terminal and returns the blips' screen spots.
-- opts: tracks (list), range (blocks), sweep (degrees, or nil to animate), selected (track id),
--       filter ({ [category] = false } hides it), theme, ui.

local scope = {}

scope.COLOURS = {
  PLAYER = colors.white, HOSTILE = colors.red, MOB = colors.orange, ANIMAL = colors.lime,
  VS2 = colors.cyan, PROJECTILE = colors.yellow, CONTRAPTION = colors.magenta, ITEM = colors.lightGray, MISC = colors.gray,
}
scope.LETTERS = {
  PLAYER = "P", HOSTILE = "H", MOB = "M", ANIMAL = "a", VS2 = "S", PROJECTILE = "*", CONTRAPTION = "C", ITEM = ".", MISC = "?",
}

local animated = 0

function scope.draw(x0, y0, w, h, opts)
  local theme, ui = opts.theme, opts.ui
  local bg = colors.black
  ui.fill(x0, y0, w, h, bg)
  -- characters are about 2:3, so the circle is wider in characters than it is tall
  local ry = (h - 1) / 2
  local rx = math.min((w - 1) / 2, ry * 1.5)
  ry = rx / 1.5
  local cx, cy = x0 + (w - 1) / 2, y0 + (h - 1) / 2
  local range = math.max(1, opts.range or 64)
  local function put(px, py, ch, fg)
    px, py = math.floor(px + 0.5), math.floor(py + 0.5)
    if px >= x0 and px < x0 + w and py >= y0 and py < y0 + h then ui.text(px, py, ch, fg, bg) end
  end
  -- rings at a third, two thirds and the full range
  for _, k in ipairs({ 1 / 3, 2 / 3, 1 }) do
    local steps = math.max(24, math.floor(rx * k * 8))
    for s = 0, steps - 1 do
      local a = s / steps * math.pi * 2
      put(cx + math.sin(a) * rx * k, cy - math.cos(a) * ry * k, ".", colors.green)
    end
  end
  -- cross hairs
  for i = -math.floor(rx), math.floor(rx) do if i ~= 0 then put(cx + i, cy, "-", colors.gray) end end
  for i = -math.floor(ry), math.floor(ry) do if i ~= 0 then put(cx, cy + i, "|", colors.gray) end end
  -- the perimeter ring, if one is set
  if opts.zone and opts.zone > 0 and opts.zone < range then
    local k = opts.zone / range
    local steps = math.max(24, math.floor(rx * k * 8))
    for s = 0, steps - 1 do
      local a = s / steps * math.pi * 2
      put(cx + math.sin(a) * rx * k, cy - math.cos(a) * ry * k, "\7", colors.red)
    end
  end
  put(cx, cy - ry, "N", colors.lime)
  put(cx + rx, cy, "E", colors.green); put(cx, cy + ry, "S", colors.green); put(cx - rx, cy, "W", colors.green)
  -- the sweep: the radar's real angle if it has one, or a turning line
  local sweep = opts.sweep
  if not sweep then animated = (animated + 9) % 360; sweep = animated end
  local sa = math.rad(sweep)
  for s = 1, math.floor(rx) do
    local f = s / rx
    put(cx + math.sin(sa) * rx * f, cy - math.cos(sa) * ry * f, s % 2 == 0 and "+" or "\7", colors.lime)
  end
  put(cx, cy, "@", colors.white)
  -- range labels
  local lbl = math.floor(range) .. "m"
  if w > #lbl + 2 then ui.text(x0 + w - #lbl, y0 + h - 1, lbl, colors.green, bg) end
  -- contacts
  local spots = {}
  for _, t in ipairs(opts.tracks or {}) do
    if not (opts.filter and opts.filter[t.category] == false) and t.dist then
      local f = math.min(1, t.dist / range)
      local a = math.rad(t.bearing or 0)
      local px, py = cx + math.sin(a) * rx * f, cy - math.cos(a) * ry * f
      local sel = opts.selected == t.id
      local col = scope.COLOURS[t.category] or colors.white
      local ch = scope.LETTERS[t.category] or "?"
      px, py = math.floor(px + 0.5), math.floor(py + 0.5)
      if px >= x0 and px < x0 + w and py >= y0 and py < y0 + h then
        if sel then ui.text(px, py, ch, colors.black, col)
        else ui.text(px, py, ch, col, bg) end
        spots[#spots + 1] = { id = t.id, x = px, y = py }
      end
    end
  end
  return spots
end

return scope
]] },
  { path = "hollow/lib/screenbuf.lua", data = [[
-- HollowOS screen buffer: stops flicker.
-- Everything is drawn into an invisible window, and the real screen is updated in one go
-- (only when something actually changed) by calling flush(). So the screen never shows a
-- half-drawn frame, like an app that has just cleared itself and not drawn the rest yet.
local B = {}

function B.new(parent, x, y, w, h)
  if not w then w, h = parent.getSize() end
  local win = window.create(parent, x or 1, y or 1, w, h, false)
  local dirty = true
  local buf = {}
  for k, f in pairs(win) do buf[k] = f end
  for _, k in ipairs({ "write", "blit", "clear", "clearLine", "scroll", "setPaletteColour", "setPaletteColor",
      "setCursorColour", "setCursorColor" }) do
    local f = win[k]
    if f then buf[k] = function(...) dirty = true; return f(...) end end
  end
  local cx, cy, cb
  local setPos, setBlink = win.setCursorPos, win.setCursorBlink
  function buf.setCursorPos(a, b)
    if a ~= cx or b ~= cy then cx, cy = a, b; dirty = true end
    return setPos(a, b)
  end
  function buf.setCursorBlink(b)
    if b ~= cb then cb = b; dirty = true end
    return setBlink(b)
  end
  -- copy what changed onto the real screen
  function buf.flush(force)
    if dirty or force then
      dirty = false
      win.setVisible(true)
      win.setVisible(false)
    end
  end
  function buf.isDirty() return dirty end
  function buf.raw() return win end
  return buf
end

return B
]] },
  { path = "hollow/lib/sha256.lua", data = [[
-- Pure-Lua SHA-256 (uses CC: Tweaked's bit32). Used to store passwords as salted hashes.

local band, bxor, bnot = bit32.band, bit32.bxor, bit32.bnot
local rrot, rshift = bit32.rrotate, bit32.rshift
local MOD = 4294967296

local K = {
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function pad(msg)
  local len = #msg
  local zeros = (64 - (len + 9) % 64) % 64
  local bits = len * 8
  local tail = {}
  for i = 7, 0, -1 do tail[#tail + 1] = string.char(math.floor(bits / 2 ^ (8 * i)) % 256) end
  return msg .. "\128" .. string.rep("\0", zeros) .. table.concat(tail)
end

local function sha256(msg)
  msg = pad(msg)
  local h0, h1, h2, h3 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
  local h4, h5, h6, h7 = 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
  local w = {}
  for chunk = 1, #msg, 64 do
    for i = 0, 15 do
      local a, b, c, d = msg:byte(chunk + i * 4, chunk + i * 4 + 3)
      w[i + 1] = ((a * 256 + b) * 256 + c) * 256 + d
    end
    for j = 17, 64 do
      local x, y = w[j - 15], w[j - 2]
      local s0 = bxor(rrot(x, 7), rrot(x, 18), rshift(x, 3))
      local s1 = bxor(rrot(y, 17), rrot(y, 19), rshift(y, 10))
      w[j] = (w[j - 16] + s0 + w[j - 7] + s1) % MOD
    end
    local a, b, c, d, e, f, g, h = h0, h1, h2, h3, h4, h5, h6, h7
    for j = 1, 64 do
      local S1 = bxor(rrot(e, 6), rrot(e, 11), rrot(e, 25))
      local ch = bxor(band(e, f), band(bnot(e), g))
      local t1 = (h + S1 + ch + K[j] + w[j]) % MOD
      local S0 = bxor(rrot(a, 2), rrot(a, 13), rrot(a, 22))
      local maj = bxor(band(a, b), band(a, c), band(b, c))
      local t2 = (S0 + maj) % MOD
      h, g, f, e, d, c, b, a = g, f, e, (d + t1) % MOD, c, b, a, (t1 + t2) % MOD
    end
    h0, h1, h2, h3 = (h0 + a) % MOD, (h1 + b) % MOD, (h2 + c) % MOD, (h3 + d) % MOD
    h4, h5, h6, h7 = (h4 + e) % MOD, (h5 + f) % MOD, (h6 + g) % MOD, (h7 + h) % MOD
  end
  return string.format("%08x%08x%08x%08x%08x%08x%08x%08x", h0, h1, h2, h3, h4, h5, h6, h7)
end

return sha256
]] },
  { path = "hollow/lib/terrain.lua", data = [[
-- HollowOS terrain: what the ground looks like from above, for the Map. Filled in by Advanced
-- Peripherals Geo Scanners (on this computer, on other HollowOS computers, and on turtles), one
-- 16x16 chunk at a time, and shared over rednet. Each chunk is 256 blit colours, row by row
-- (z, then x); a space is a column nobody has scanned yet.
-- Use: local terrain = dofile("/hollow/lib/terrain.lua")(hollow)
return function(hollow)
if hollow.terrain then return hollow.terrain end

local T = { chunks = {}, dirty = false, count = 0, ov = nil }
-- ov: a coarser map imported from Xaero's World Map or JourneyMap: { res = blocks per cell, dim, tiles = { ["rx,rz"] = string } },
-- one 512x512-block region per tile, (512/res)^2 colours. Scanned chunks are drawn over it.
hollow.terrain = T
local FILE = "/hollow/data/terrain.db"
local MAX_CHUNKS = 400 -- about 110K on disk at most

-- Block -> colour (blit). Only colours HollowOS's themes leave alone are used for the land, so a
-- map looks the same in every colour scheme.
local RULES = {
  { "lava", "1" }, { "water", "9" }, { "kelp", "9" }, { "seagrass", "9" }, { "bubble_column", "9" },
  { "blue_ice", "3" }, { "packed_ice", "3" }, { "ice", "3" },
  { "powder_snow", "0" }, { "snow", "0" },
  { "red_sand", "1" }, { "terracotta", "1" }, { "sandstone", "4" }, { "sand", "4" }, { "end_stone", "4" },
  { "maple_leaves", "e" }, { "leaves", "d" }, { "vine", "d" }, { "cactus", "d" }, { "lily_pad", "d" },
  { "grass_block", "5" }, { "moss", "5" }, { "mycelium", "a" }, { "grass", "5" }, { "fern", "5" }, { "flower", "5" },
  { "farmland", "c" }, { "podzol", "c" }, { "dirt", "c" }, { "mud", "c" }, { "rooted", "c" },
  { "log", "c" }, { "wood", "c" }, { "planks", "c" }, { "stripped", "c" }, { "crop", "5" }, { "wheat", "4" },
  { "netherrack", "e" }, { "nether_wart", "e" }, { "crimson", "e" }, { "warped", "9" }, { "magma", "1" },
  { "soul", "c" }, { "basalt", "7" }, { "blackstone", "7" }, { "obsidian", "7" }, { "deepslate", "7" },
  { "clay", "8" }, { "gravel", "8" }, { "stone", "8" }, { "andesite", "8" }, { "diorite", "8" },
  { "granite", "8" }, { "cobble", "8" }, { "tuff", "8" }, { "calcite", "0" }, { "ore", "8" },
  { "glass", "3" },
}
local DYES = { white = "0", orange = "1", magenta = "2", light_blue = "3", yellow = "4", lime = "5", pink = "6",
  gray = "7", light_gray = "8", cyan = "9", purple = "a", blue = "b", brown = "c", green = "d", red = "e", black = "f" }
local DYE_ORDER = { "light_gray", "light_blue", "white", "orange", "magenta", "yellow", "lime", "pink", "gray",
  "cyan", "purple", "blue", "brown", "green", "red", "black" }
local SKIP = { ["minecraft:air"] = true, ["minecraft:cave_air"] = true, ["minecraft:void_air"] = true,
  ["minecraft:light"] = true, ["minecraft:barrier"] = true, ["minecraft:structure_void"] = true }

local cache = {}
function T.colourOf(name)
  if cache[name] then return cache[name] end
  local n = name:lower():gsub("^[^:]+:", "")
  local out = nil
  -- dyed blocks (wool, concrete, terracotta, glass...) take their dye's colour
  for _, dye in ipairs(DYE_ORDER) do
    if n:sub(1, #dye + 1) == dye .. "_" then out = DYES[dye]; break end
  end
  if not out then
    for _, r in ipairs(RULES) do
      if r[2] and n:find(r[1], 1, true) then out = r[2]; break end
    end
  end
  out = out or "7" -- anything else: built things, mostly
  cache[name] = out
  return out
end

local function key(dim, cx, cz) return (dim or "minecraft:overworld") .. "|" .. cx .. "," .. cz end
local BLANK = string.rep(" ", 256)

function T.load()
  local f = fs.open(FILE, "r")
  if not f then return end
  local t = textutils.unserialize(f.readAll() or "")
  f.close()
  if type(t) == "table" then
    T.chunks = t
    T.count = 0
    for _ in pairs(t) do T.count = T.count + 1 end
  end
end

function T.save()
  if not T.dirty then return end
  T.dirty = false
  local data = textutils.serialize(T.chunks, { compact = true })
  if fs.getFreeSpace("/hollow/data") < #data + 50000 and not fs.exists(FILE) then return end
  local f = fs.open(FILE, "w")
  if f then f.write(data); f.close() end
end

-- Keep the store small: drop the chunks farthest from (x, z)
local function trim(dim, x, z)
  if T.count <= MAX_CHUNKS then return end
  local list = {}
  for k in pairs(T.chunks) do
    local d, cx, cz = k:match("^(.-)|(%-?%d+),(%-?%d+)$")
    local dist = (d == dim) and ((tonumber(cx) * 16 - x) ^ 2 + (tonumber(cz) * 16 - z) ^ 2) or math.huge
    list[#list + 1] = { k = k, d = dist }
  end
  table.sort(list, function(a, b) return a.d > b.d end)
  for i = 1, T.count - MAX_CHUNKS do T.chunks[list[i].k] = nil end
  T.count = MAX_CHUNKS
end

local function fromOverview(dim, x, z)
  local ov = T.ov
  if not ov or (ov.dim or "minecraft:overworld") ~= (dim or "minecraft:overworld") then return nil end
  local rx, rz = math.floor(x / 512), math.floor(z / 512)
  local tile = ov.tiles[rx .. "," .. rz]
  if not tile then return nil end
  local n = 512 / ov.res
  local i = math.floor((z - rz * 512) / ov.res) * n + math.floor((x - rx * 512) / ov.res) + 1
  local ch = tile:sub(i, i)
  if ch == " " or ch == "" then return nil end
  return ch
end

-- The colour at world x, z (nil when unknown)
function T.at(dim, x, z)
  x, z = math.floor(x), math.floor(z)
  local cx, cz = math.floor(x / 16), math.floor(z / 16)
  local c = T.chunks[key(dim, cx, cz)]
  if c then
    local i = (z - cz * 16) * 16 + (x - cx * 16) + 1
    local ch = c:sub(i, i)
    if ch ~= " " then return ch end
  end
  return fromOverview(dim, x, z)
end

function T.known() return T.count > 0 or T.ov ~= nil end

-- Import a map made by tools/journeymap.py (a .hmap file). Returns the number of regions, or nil and why.
local OVFILE = "/hollow/data/overview.hmap"
local function decode(rle)
  local out = {}
  for ch, n in rle:gmatch("(.)(%d+),") do out[#out + 1] = string.rep(ch, tonumber(n)) end
  return table.concat(out)
end
function T.loadOverview(text, keep)
  local t = textutils.unserialize(text or "")
  if type(t) ~= "table" or t.format ~= "hollow-map" or type(t.tiles) ~= "table" then return nil, "That isn't a HollowOS map file (.hmap)" end
  local tiles, n = {}, 0
  for k, rle in pairs(t.tiles) do tiles[k] = decode(rle); n = n + 1 end
  T.ov = { res = t.res or 8, dim = t.dim, tiles = tiles, name = t.name }
  if keep then
    local dir = dofile("/hollow/lib/disks.lua").place("data", #text, false) or "/hollow/data"
    local path = dir .. "/overview.hmap"
    if hollow.config.map and hollow.config.map.overview and fs.exists(hollow.config.map.overview) then fs.delete(hollow.config.map.overview) end
    local f = fs.open(path, "w")
    if f then f.write(text); f.close() end
    hollow.config.map = hollow.config.map or {}
    hollow.config.map.overview = path
    hollow.saveConfig()
  end
  os.queueEvent("hollow_map")
  return n
end
function T.dropOverview()
  local p = hollow.config.map and hollow.config.map.overview
  if p and fs.exists(p) then fs.delete(p) end
  if hollow.config.map then hollow.config.map.overview = nil; hollow.saveConfig() end
  T.ov = nil
  os.queueEvent("hollow_map")
end

-- Put columns in: cols = { [x .. "," .. z] = blit colour } in world coordinates.
-- Returns the keys of the chunks that changed, for sharing.
function T.put(dim, cols)
  local byChunk = {}
  for k, col in pairs(cols) do
    local x, z = k:match("^(%-?%d+),(%-?%d+)$")
    x, z = tonumber(x), tonumber(z)
    local cx, cz = math.floor(x / 16), math.floor(z / 16)
    local ck = key(dim, cx, cz)
    byChunk[ck] = byChunk[ck] or {}
    byChunk[ck][(z - cz * 16) * 16 + (x - cx * 16) + 1] = col
  end
  local changed = {}
  local lx, lz = 0, 0
  for ck, set in pairs(byChunk) do
    local old = T.chunks[ck]
    if not old then T.count = T.count + 1 end
    local t = {}
    local src = old or BLANK
    for i = 1, 256 do t[i] = set[i] or src:sub(i, i) end
    local new = table.concat(t)
    if new ~= old then T.chunks[ck] = new; changed[#changed + 1] = ck; T.dirty = true end
    local _, cx, cz = ck:match("^(.-)|(%-?%d+),(%-?%d+)$")
    lx, lz = tonumber(cx) * 16, tonumber(cz) * 16
  end
  trim(dim, lx, lz)
  if #changed > 0 then os.queueEvent("hollow_map") end
  return changed
end

-- A Geo Scanner's scan(radius) result, taken at world position (ox, oy, oz): the highest solid
-- block in each column becomes that column's colour.
function T.fromScan(dim, ox, oy, oz, blocks)
  local top = {}
  for _, b in ipairs(blocks or {}) do
    if type(b) == "table" and b.name and not SKIP[b.name] then
      local k = (ox + b.x) .. "," .. (oz + b.z)
      local t = top[k]
      if not t or b.y > t.y then top[k] = { y = b.y, name = b.name } end
    end
  end
  local cols = {}
  for k, t in pairs(top) do cols[k] = T.colourOf(t.name) end
  return T.put(dim, cols)
end

-- Chunks by key, for sending to other computers
function T.pack(keys)
  local out = {}
  for _, k in ipairs(keys) do out[k] = T.chunks[k] end
  return out
end

-- Chunks from another computer: known columns overwrite, unknown ones keep ours
function T.merge(packed)
  local any = false
  for k, s in pairs(packed or {}) do
    if type(k) == "string" and type(s) == "string" and #s == 256 then
      local old = T.chunks[k]
      local new = s
      if old then
        local t = {}
        for i = 1, 256 do
          local c = s:sub(i, i)
          t[i] = (c == " ") and old:sub(i, i) or c
        end
        new = table.concat(t)
      else T.count = T.count + 1 end
      if new ~= old then T.chunks[k] = new; any = true; T.dirty = true end
    end
  end
  if any then os.queueEvent("hollow_map") end
  return any
end

function T.clear()
  T.chunks, T.count, T.dirty = {}, 0, true
  T.save()
  os.queueEvent("hollow_map")
end

T.load()
do
  local p = hollow.config.map and hollow.config.map.overview
  local f = p and fs.open(p, "r")
  if f then local text = f.readAll(); f.close(); pcall(T.loadOverview, text, false) end
end
return T
end
]] },
  { path = "hollow/lib/theme.lua", data = [[
-- HollowOS theme: the Darkmoon Hollow palette.
-- CC: Tweaked lets us remap all 16 terminal colours to any RGB value, so the
-- colour names below are just slots; the hex values are the real brand colours.

local theme = {}

theme.palette = {
  [colors.black]     = 0x16142B, -- hollow-900   deepest background
  [colors.gray]      = 0x2A2650, -- hollow-750   panels, cards
  [colors.blue]      = 0x3F257C, -- moonfire-900 top bar, headers
  [colors.purple]    = 0x8656F3, -- moonfire-500 primary accent
  [colors.magenta]   = 0xC93FB8, -- logo magenta alt accent
  [colors.lightBlue] = 0xBFD3FF, -- moonlight    secondary accent, the moon
  [colors.white]     = 0xF3F1FA, -- hollow-50    main text
  [colors.lightGray] = 0x9D97BB, -- hollow-300   dim text
  [colors.pink]      = 0xF0A6DC,
  [colors.cyan]      = 0x6FC9DB,
  [colors.green]     = 0x5CCB8A,
  [colors.lime]      = 0x9BE36A,
  [colors.yellow]    = 0xF4D35E,
  [colors.orange]    = 0xF39A4C,
  [colors.red]       = 0xEF5B6B,
  [colors.brown]     = 0x8A6A4F,
}

-- Roles used by the UI
theme.bg      = colors.black
theme.panel   = colors.gray
theme.bar     = colors.blue
theme.text    = colors.white
theme.dim     = colors.lightGray
theme.moon    = colors.lightBlue
theme.ok      = colors.green
theme.warn    = colors.orange
theme.err     = colors.red
theme.accent  = colors.purple
theme.onAccent = colors.white

theme.accents = {
  { id = "moonfire",  label = "Moonfire",  color = colors.purple,    on = colors.white },
  { id = "magenta",   label = "Magenta",   color = colors.magenta,   on = colors.white },
  { id = "moonlight", label = "Moonlight", color = colors.lightBlue, on = colors.black },
}

function theme.setAccent(id)
  for _, a in ipairs(theme.accents) do
    if a.id == id then
      theme.accent, theme.onAccent, theme.accentId = a.color, a.on, a.id
      return true
    end
  end
  theme.accent, theme.onAccent, theme.accentId = colors.purple, colors.white, "moonfire"
  return false
end

-- Colour schemes: change the base colours (and, for Light, which slots are background and text)
local BASE = {}
for c, hex in pairs(theme.palette) do BASE[c] = hex end
theme.schemes = {
  { id = "hollow",  label = "Darkmoon Hollow" },
  { id = "windows", label = "Windows blue", palette = {
      [colors.black] = 0x0B1A2E, [colors.gray] = 0x18324F, [colors.blue] = 0x07111F,
      [colors.lightGray] = 0x9DB2C9, [colors.lightBlue] = 0x7CC4FF, [colors.white] = 0xF2F6FB, [colors.purple] = 0x2F7FE0 } },
  { id = "dark",    label = "Dark", palette = {
      [colors.black] = 0x191919, [colors.gray] = 0x2C2C2C, [colors.blue] = 0x101010,
      [colors.lightGray] = 0x9E9E9E, [colors.lightBlue] = 0xCFE3FF, [colors.white] = 0xF0F0F0 } },
  { id = "light",   label = "Light", light = true, palette = {
      [colors.white] = 0xF3F4F6, [colors.black] = 0x1B1D22, [colors.gray] = 0xDCE1E8, [colors.blue] = 0xC3CDDA,
      [colors.lightGray] = 0x5B6270, [colors.lightBlue] = 0x1F5FBF } },
}
theme.schemeId = "hollow"

function theme.setScheme(id)
  local sc = theme.schemes[1]
  for _, s in ipairs(theme.schemes) do if s.id == id then sc = s end end
  for c, hex in pairs(BASE) do theme.palette[c] = hex end
  for c, hex in pairs(sc.palette or {}) do theme.palette[c] = hex end
  theme.schemeId = sc.id
  theme.light = sc.light or false
  if sc.light then
    -- Light: the white slot becomes the background and the black slot the text
    theme.bg, theme.text = colors.white, colors.black
  else
    theme.bg, theme.text = colors.black, colors.white
  end
end

function theme.apply(t)
  t = t or theme.screen or term.native()
  for c, hex in pairs(theme.palette) do t.setPaletteColour(c, hex) end
end

function theme.reset(t)
  t = t or theme.screen or term.native()
  for i = 0, 15 do
    local c = 2 ^ i
    t.setPaletteColour(c, term.nativePaletteColour(c))
  end
end

theme.setAccent("moonfire")
return theme
]] },
  { path = "hollow/lib/trash.lua", data = [[
-- HollowOS Recycle Bin: deleted files and folders go to a "hollow/trash" folder on the same drive
-- (so it doesn't take extra room), and can be put back. Emptied oldest-first when the computer is
-- short of room.
local T = {}

local function mountOf(path)
  path = "/" .. fs.combine(path, "")
  local m = path:match("^/(disk%d*)/") or path:match("^/(disk%d*)$")
  return m and ("/" .. m) or ""
end
local function binOf(path) return mountOf(path) .. "/hollow/trash" end
local function indexFile(bin) return bin .. "/index" end

local function load(bin)
  local f = fs.open(indexFile(bin), "r")
  if not f then return {} end
  local t = textutils.unserialize(f.readAll() or "") or {}
  f.close()
  return t
end
local function save(bin, list)
  if not fs.exists(bin) then fs.makeDir(bin) end
  local f = fs.open(indexFile(bin), "w")
  f.write(textutils.serialize(list))
  f.close()
end

local function sizeOf(p)
  if not fs.isDir(p) then return fs.getSize(p) end
  local n = 0
  for _, c in ipairs(fs.list(p)) do n = n + sizeOf(fs.combine(p, c)) end
  return n
end

-- every bin: the computer's, then each disk's
local function bins()
  local out = { "/hollow/trash" }
  for _, n in ipairs(fs.list("/")) do
    if n:match("^disk%d*$") and fs.isDir("/" .. n .. "/hollow/trash") then out[#out + 1] = "/" .. n .. "/hollow/trash" end
  end
  return out
end

-- Move a file or folder to the bin. Returns true, or false and why.
function T.put(path)
  path = "/" .. fs.combine(path, "")
  if not fs.exists(path) then return false, "It's not there" end
  if fs.isReadOnly(path) then return false, "That's read-only" end
  if path:match("/hollow/trash") then fs.delete(path); return true end
  local bin = binOf(path)
  if not fs.exists(bin) then fs.makeDir(bin) end
  local list = load(bin)
  local id = tostring(os.epoch("utc")) .. "_" .. fs.getName(path)
  local ok, err = pcall(fs.move, path, bin .. "/" .. id)
  if not ok then return false, tostring(err) end
  table.insert(list, 1, { id = id, from = path, name = fs.getName(path), size = sizeOf(bin .. "/" .. id),
    dir = fs.isDir(bin .. "/" .. id), time = textutils.formatTime(os.time(), false), day = os.day() })
  save(bin, list)
  os.queueEvent("hollow_trash")
  return true
end

-- everything in every bin, newest first: { id, from, name, size, dir, time, day, bin }
function T.list()
  local out = {}
  for _, bin in ipairs(bins()) do
    for _, e in ipairs(load(bin)) do
      if fs.exists(bin .. "/" .. e.id) then e.bin = bin; out[#out + 1] = e end
    end
  end
  table.sort(out, function(a, b) return a.id > b.id end)
  return out
end

local function drop(e)
  local list = load(e.bin)
  for i = #list, 1, -1 do if list[i].id == e.id then table.remove(list, i) end end
  save(e.bin, list)
end

-- Put it back where it was (or beside it, if that name is taken now)
function T.restore(e)
  local to = e.from
  local k = 2
  while fs.exists(to) do to = e.from:gsub("(%.?[^./]*)$", "-" .. k .. "%1", 1); k = k + 1 end
  local dir = fs.getDir(to)
  if dir ~= "" and not fs.exists(dir) then fs.makeDir(dir) end
  local ok, err = pcall(fs.move, e.bin .. "/" .. e.id, to)
  if not ok then return false, tostring(err) end
  drop(e)
  os.queueEvent("hollow_trash")
  return true, to
end

function T.remove(e)
  if fs.exists(e.bin .. "/" .. e.id) then fs.delete(e.bin .. "/" .. e.id) end
  drop(e)
  os.queueEvent("hollow_trash")
end

function T.empty()
  for _, bin in ipairs(bins()) do if fs.exists(bin) then fs.delete(bin) end end
  os.queueEvent("hollow_trash")
end

function T.size()
  local n, c = 0, 0
  for _, e in ipairs(T.list()) do n = n + (e.size or 0); c = c + 1 end
  return n, c
end

-- Make room on the computer: delete the oldest things in its bin until `want` bytes are free
function T.makeRoom(want)
  local list = load("/hollow/trash")
  while #list > 0 and fs.getFreeSpace("/") < want do
    local e = table.remove(list)
    if fs.exists("/hollow/trash/" .. e.id) then fs.delete("/hollow/trash/" .. e.id) end
  end
  if fs.exists("/hollow/trash") then save("/hollow/trash", list) end
end

return T
]] },
  { path = "hollow/lib/ui.lua", data = [[
-- HollowOS UI toolkit. Every function draws on the *current* terminal, so apps
-- running inside their own window get correctly clipped output.

local ui = {}
local theme

function ui.init(t) theme = t end

function ui.size() return term.getSize() end

function ui.fill(x, y, w, h, bg)
  if w <= 0 or h <= 0 then return end
  term.setBackgroundColor(bg)
  local s = string.rep(" ", w)
  for i = 0, h - 1 do
    term.setCursorPos(x, y + i)
    term.write(s)
  end
end

function ui.text(x, y, s, fg, bg)
  if bg then term.setBackgroundColor(bg) end
  if fg then term.setTextColor(fg) end
  term.setCursorPos(x, y)
  term.write(s)
end

function ui.center(y, s, fg, bg, x0, w0)
  local w = w0 or (term.getSize())
  x0 = x0 or 1
  ui.text(x0 + math.max(0, math.floor((w - #s) / 2)), y, s, fg, bg)
end

function ui.clear(bg)
  term.setBackgroundColor(bg or theme.bg)
  term.setTextColor(theme.text)
  term.clear()
  term.setCursorPos(1, 1)
end

function ui.trunc(s, n)
  s = tostring(s)
  if n <= 0 then return "" end
  if #s <= n then return s end
  if n <= 2 then return s:sub(1, n) end
  return s:sub(1, n - 1) .. "\187"
end

function ui.pad(s, n) s = ui.trunc(s, n); return s .. string.rep(" ", n - #s) end

function ui.wrap(s, width)
  local lines = {}
  for para in (s .. "\n"):gmatch("(.-)\n") do
    local line = ""
    for word in para:gmatch("%S+") do
      while #word > width do
        if #line > 0 then lines[#lines + 1] = line; line = "" end
        lines[#lines + 1] = word:sub(1, width)
        word = word:sub(width + 1)
      end
      if #line == 0 then line = word
      elseif #line + 1 + #word <= width then line = line .. " " .. word
      else lines[#lines + 1] = line; line = word end
    end
    lines[#lines + 1] = line
  end
  return lines
end

function ui.formatBytes(n)
  if not n then return "?" end
  if n < 1024 then return n .. "B" end
  if n < 1024 * 1024 then return string.format("%.1fK", n / 1024) end
  return string.format("%.1fM", n / 1024 / 1024)
end

function ui.formatDuration(sec)
  sec = math.floor(sec)
  local h, m, s = math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60
  if h > 0 then return string.format("%dh %02dm", h, m) end
  return string.format("%dm %02ds", m, s)
end

-- Buttons -------------------------------------------------------------------

function ui.button(x, y, label, bg, fg)
  local s = " " .. label .. " "
  ui.text(x, y, s, fg or theme.onAccent, bg or theme.accent)
  return { x = x, y = y, w = #s, h = 1, label = label }
end

function ui.hit(r, x, y)
  return r and x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + (r.h or 1)
end

-- Lays out buttons left to right; buttons that would overflow are skipped.
-- items = { {id=, label=, bg=, fg=}, ... }  returns { id = rect }
function ui.buttonRow(x, y, items, maxX)
  maxX = maxX or (term.getSize())
  local rects = {}
  for _, it in ipairs(items) do
    local w = #it.label + 2
    if x + w - 1 > maxX then break end
    local r = ui.button(x, y, it.label, it.bg, it.fg)
    r.id = it.id
    rects[it.id] = r
    x = x + w + 1
  end
  return rects
end

function ui.hitAny(rects, x, y)
  for id, r in pairs(rects) do
    if ui.hit(r, x, y) then return id end
  end
end

-- App header ----------------------------------------------------------------

function ui.header(title, sub, subFg)
  local w = term.getSize()
  ui.fill(1, 1, w, 1, theme.panel)
  ui.text(1, 1, " ", nil, theme.accent)
  ui.text(3, 1, ui.trunc(title, w - 3), theme.text, theme.panel)
  -- Windows layout: minimise and close buttons on the right of the title bar
  local cur = term.current()
  local ctl = (cur.hollowControls and w >= 24) and 7 or 0
  if ctl > 0 then
    ui.text(w - 6, 1, " _ ", theme.text, theme.panel)
    ui.text(w - 2, 1, " \215 ", colors.white, theme.err)
  end
  if sub and #sub > 0 then
    local room = w - (#title + 5) - ctl
    if room > 3 then
      local s = ui.trunc(sub, room)
      ui.text(w - #s - ctl, 1, s, subFg or theme.dim, theme.panel)
    end
  end
end

-- Text input ----------------------------------------------------------------
-- Returns the text on Enter. On a mouse click it returns nil plus a table
-- { buf, button, x, y } so the caller can handle buttons and resume input.
function ui.input(x, y, w, opts)
  opts = opts or {}
  local buf = opts.default or ""
  local fg, bg = opts.fg or theme.text, opts.bg or theme.panel
  local pull = opts.raw and os.pullEventRaw or os.pullEvent
  local function draw()
    local shown = opts.mask and string.rep(opts.mask, #buf) or buf
    if #shown > w - 1 then shown = shown:sub(#shown - (w - 2)) end
    term.setBackgroundColor(bg)
    term.setTextColor(fg)
    term.setCursorPos(x, y)
    term.write(shown .. string.rep(" ", w - #shown))
    term.setCursorPos(x + #shown, y)
    term.setCursorBlink(true)
  end
  draw()
  while true do
    local e, a, b, c = pull()
    if e == "char" or e == "paste" then
      if not opts.max or #buf + #a <= opts.max then buf = buf .. a end
      draw()
    elseif e == "key" then
      if a == keys.backspace then buf = buf:sub(1, -2); draw()
      elseif a == keys.enter or a == keys.numPadEnter then
        term.setCursorBlink(false)
        return buf
      end
    elseif e == "mouse_click" then
      term.setCursorBlink(false)
      return nil, { buf = buf, button = a, x = b, y = c }
    elseif e == "term_resize" then
      draw()
    end
  end
end

-- Dialogs -------------------------------------------------------------------

local function box(title, lines, height)
  local w, h = term.getSize()
  local bw = math.min(w - 2, math.max(24, #title + 6))
  for _, l in ipairs(lines) do bw = math.min(w - 2, math.max(bw, #l + 4)) end
  local bh = height or (#lines + 4)
  local bx = math.floor((w - bw) / 2) + 1
  local by = math.max(1, math.floor((h - bh) / 2) + 1)
  ui.fill(bx, by, bw, bh, theme.panel)
  ui.fill(bx, by, bw, 1, theme.bar)
  ui.text(bx, by, " ", nil, theme.accent)
  ui.text(bx + 2, by, ui.trunc(title, bw - 3), theme.text, theme.bar)
  for i, l in ipairs(lines) do ui.text(bx + 2, by + 1 + i, l, theme.text, theme.panel) end
  return bx, by, bw, bh
end

function ui.alert(title, msg)
  local w = term.getSize()
  local lines = ui.wrap(msg or "", math.min(w - 6, 40))
  local bx, by, bw, bh = box(title, lines, #lines + 5)
  local ok = ui.button(bx + bw - 7, by + bh - 2, "OK")
  while true do
    local e, a, x, y = os.pullEvent()
    if e == "mouse_click" and ui.hit(ok, x, y) then return end
    if e == "key" and (a == keys.enter or a == keys.space) then return end
  end
end

function ui.confirm(title, msg, yesLabel, danger)
  local w = term.getSize()
  local lines = ui.wrap(msg or "", math.min(w - 6, 40))
  local bx, by, bw, bh = box(title, lines, #lines + 5)
  yesLabel = yesLabel or "Yes"
  local no = ui.button(bx + bw - 6 - #yesLabel - 6, by + bh - 2, "No", theme.bg, theme.text)
  local yes = ui.button(bx + bw - 3 - #yesLabel, by + bh - 2, yesLabel, danger and theme.err or theme.accent, theme.onAccent)
  while true do
    local e, a, x, y = os.pullEvent()
    if e == "mouse_click" then
      if ui.hit(yes, x, y) then return true end
      if ui.hit(no, x, y) then return false end
    elseif e == "key" then
      if a == keys.enter or a == keys.y then return true end
      if a == keys.n or a == keys.backspace then return false end
    end
  end
end

-- Returns the entered string, or nil if cancelled.
function ui.prompt(title, msg, default, mask)
  local w = term.getSize()
  local lines = msg and ui.wrap(msg, math.min(w - 6, 40)) or {}
  local bx, by, bw, bh = box(title, lines, #lines + 7)
  local fy = by + #lines + 3
  ui.fill(bx + 2, fy, bw - 4, 1, theme.bg)
  local cancel = ui.button(bx + bw - 16, by + bh - 2, "Cancel", theme.bg, theme.text)
  local ok = ui.button(bx + bw - 6, by + bh - 2, "OK")
  local buf = default or ""
  while true do
    local v, click = ui.input(bx + 2, fy, bw - 4, { default = buf, mask = mask, bg = theme.bg })
    if v then return v end
    buf = click.buf
    if ui.hit(ok, click.x, click.y) then return buf end
    if ui.hit(cancel, click.x, click.y) then return nil end
  end
end

-- Pick one option from a list. Returns the index or nil.
function ui.choose(title, options)
  local w, h = term.getSize()
  -- as wide as the longest option (up to the screen), as tall as fits; the rest scrolls
  local wide = title
  for _, o in ipairs(options) do if #o + 2 > #wide then wide = o .. "  " end end
  local maxRows = math.max(1, h - 6)
  local visible = math.min(#options, maxRows)
  local scrolls = #options > visible
  local bx, by, bw, bh = box(title, { wide }, visible + 5)
  local top = 0
  local rows, up, down
  local function draw()
    ui.fill(bx + 1, by + 1, bw - 2, bh - 2, theme.panel)
    rows = {}
    for i = 1, visible do
      local idx = i + top
      local o = options[idx]
      if not o then break end
      rows[#rows + 1] = { idx = idx, x = bx + 1, y = by + 1 + i, w = bw - 2, h = 1 }
      ui.text(bx + 2, by + 1 + i, ui.pad(ui.trunc(o, bw - 4 - (scrolls and 2 or 0)), bw - 4 - (scrolls and 2 or 0)), theme.text, theme.panel)
    end
    up, down = nil, nil
    if scrolls then
      if top > 0 then
        up = { x = bx + bw - 3, y = by + 2, w = 2, h = 1 }
        ui.text(up.x, up.y, "\30", theme.onAccent, theme.accent)
      end
      if top + visible < #options then
        down = { x = bx + bw - 3, y = by + 1 + visible, w = 2, h = 1 }
        ui.text(down.x, down.y, "\31", theme.onAccent, theme.accent)
      end
      ui.text(bx + 2, by + bh - 2, (top + 1) .. "-" .. math.min(top + visible, #options) .. " of " .. #options, theme.dim, theme.panel)
    end
    return ui.button(bx + bw - 10, by + bh - 2, "Cancel", theme.bg, theme.text)
  end
  local cancel = draw()
  while true do
    local e, a, x, y = os.pullEvent()
    if e == "mouse_click" then
      if ui.hit(cancel, x, y) then return nil end
      if up and ui.hit(up, x, y) then top = math.max(0, top - visible); cancel = draw()
      elseif down and ui.hit(down, x, y) then top = math.min(#options - visible, top + visible); cancel = draw()
      else
        for _, r in ipairs(rows) do if ui.hit(r, x, y) then return r.idx end end
      end
    elseif e == "mouse_scroll" and scrolls then
      top = math.max(0, math.min(#options - visible, top + a)); cancel = draw()
    elseif e == "key" and a == keys.down and scrolls then
      top = math.min(#options - visible, top + 1); cancel = draw()
    elseif e == "key" and a == keys.up and scrolls then
      top = math.max(0, top - 1); cancel = draw()
    end
  end
end

-- Art -----------------------------------------------------------------------

-- Moon art: '#' = lit crescent, '.' = the moon's shadowed side.
ui.moonSmall = {
  " ##.. ",
  "##....",
  "##....",
  " ##.. ",
}
ui.moonBig = {
  "    ####    ",
  "  ####....  ",
  " ####...... ",
  "#####.......",
  " ####...... ",
  "  ####....  ",
  "    ####    ",
}

function ui.drawArt(x, y, art, color, shadow)
  shadow = shadow or theme.panel
  for i, row in ipairs(art) do
    for j = 1, #row do
      local c = row:sub(j, j)
      if c == "#" then ui.text(x + j - 1, y + i - 1, " ", nil, color)
      elseif c == "." then ui.text(x + j - 1, y + i - 1, " ", nil, shadow) end
    end
  end
end

return ui
]] },
  { path = "hollow/lib/wm.lua", data = [[
-- HollowOS window manager: one full-screen window per app below a top bar,
-- each app running in its own coroutine. Clicking a tab switches apps.
-- Background services (Stargate link, security, monitor boards) run without a tab
-- and keep running while the screen is locked.

return function(env)
  local theme, ui, allApps, hollow = env.theme, env.ui, env.apps, env.hollow
  -- the apps the signed-in user may open (guests and users see fewer)
  local function visibleApps()
    local out = {}
    for _, a in ipairs(allApps) do
      if not hollow.canOpen or hollow.canOpen(a.id) then out[#out + 1] = a end
    end
    return out
  end
  local apps = allApps
  -- the desktop's own order and hidden apps (right-click a tile to change them)
  local function deskCfg()
    local c = hollow.config
    c.desktop = c.desktop or {}
    c.desktop.order = c.desktop.order or {}
    c.desktop.hidden = c.desktop.hidden or {}
    return c.desktop
  end
  local function desktopApps(includeHidden)
    local d = deskCfg()
    local list, byId, out, used = visibleApps(), {}, {}, {}
    for _, a in ipairs(list) do byId[a.id] = a end
    for _, id in ipairs(d.order) do
      if byId[id] and not used[id] then out[#out + 1] = byId[id]; used[id] = true end
    end
    for _, a in ipairs(list) do if not used[a.id] then out[#out + 1] = a end end
    if includeHidden then return out end
    local shown = {}
    for _, a in ipairs(out) do if not d.hidden[a.id] then shown[#shown + 1] = a end end
    return shown
  end
  local real = env.display or term.native()
  local W, H = real.getSize()
  -- draw everything off-screen and show it in one go each time round the loop: no flicker
  local native = dofile("/hollow/lib/screenbuf.lua").new(real)
  theme.screen = native

  local procs = {}     -- apps with tabs
  local desktopPage, desktopPages, desktopNav = 1, 1, nil
  local services = {}  -- background, no tab
  local locker = nil   -- the lock screen while locked
  local focused = nil  -- nil = desktop
  local menu = nil
  local tabRects, menuBtn, desktopTiles = {}, nil, {}
  local statusChips = {}
  local updateBtn, noticeBtn, clockBtn = nil, nil, nil
  local widgetBtn = nil
  hollow.notices = hollow.notices or { list = {}, unread = 0 }
  local toast, toastTimer
  local clockTimer
  local running = true
  local nextPid = 1

  local wm = {}

  local INPUT = { mouse_click = true, mouse_up = true, mouse_drag = true, mouse_scroll = true,
    char = true, key = true, key_up = true, paste = true, terminate = true }

  -- Drawing ------------------------------------------------------------------

  -- Layout: "windows" (taskbar at the bottom, Start menu) or "classic" (bar at the top)
  -- "phone" (status bar on top, navigation bar at the bottom): the default on pocket computers
  local function isPhone()
    local l = hollow.config.layout
    return l == "phone" or (l == nil and pocket ~= nil)
  end
  local function isWin() return hollow.config.layout ~= "classic" and not isPhone() end
  local function BY() return isWin() and H or 1 end        -- the bar's row (the status bar on a phone)
  local function APPY() return (isWin() and not isPhone()) and 1 or 2 end -- the top row of an app
  local function APPH() return isPhone() and H - 2 or H - 1 end           -- an app's height
  local function TOP() return isWin() and 1 or 2 end       -- desktop area: TOP()..BOTTOM()
  local function BOTTOM() return (isWin() or isPhone()) and H - 1 or H end
  local navBtns = {}
  local toastRect = nil

  -- Phone: a status bar on top (time, alerts; tap for the notification shade) and a navigation
  -- bar at the bottom: back (close this app), home, and recent apps
  local function drawPhoneBars()
    local prev = term.redirect(native)
    ui.fill(1, 1, W, 1, theme.bar)
    local t = textutils.formatTime(os.time(), false)
    local open = menu and menu.quick
    ui.text(2, 1, t, theme.text, open and theme.panel or theme.bar)
    clockBtn = { x = 1, y = 1, w = W, h = 1 }
    local right = ""
    local unread = hollow.notices.unread
    if hollow.config.quiet then right = right .. "z " end
    if hollow.security and hollow.security.locked then right = right .. "LOCK " end
    if hollow.net and (hollow.net.unread or 0) > 0 then right = right .. "@" .. hollow.net.unread .. " " end
    if unread > 0 then right = right .. "\4" .. (unread > 99 and "99+" or tostring(unread)) end
    if #right > 0 then ui.text(W - #right, 1, right, unread > 0 and colors.yellow or theme.dim, theme.bar) end
    -- navigation bar
    ui.fill(1, H, W, 1, theme.bar)
    local third = math.floor(W / 3)
    local function nb(id, label, x, w)
      local active = (id == "recent" and menu and menu.recents)
      ui.text(x + math.floor((w - #label) / 2), H, label, active and theme.moon or theme.text, theme.bar)
      navBtns[id] = { x = x, y = H, w = w, h = 1 }
    end
    navBtns = {}
    nb("back", "<", 1, third)
    nb("home", "O", 1 + third, W - 2 * third)
    nb("recent", "[]", 1 + W - third, third)
    term.redirect(prev)
  end

  local function drawBar()
    if locker then return end
    if isPhone() then drawPhoneBars(); return end
    local by = BY()
    local win = isWin()
    local prev = term.redirect(native)
    ui.fill(1, by, W, 1, theme.bar)
    local label
    if win then label = (W >= 30) and " \4 Start " or " \4 "
    else label = (W >= 30 and #procs < 3) and " \7 Hollow " or " \7 " end
    menuBtn = { x = 1, y = by, w = #label, h = 1 }
    local startOpen = menu and not menu.quick and not menu.tile and not menu.widgets
    if startOpen then ui.text(1, by, label, theme.text, theme.panel)
    else ui.text(1, by, label, theme.onAccent, theme.accent) end
    -- Windows layout: the Widgets button, just right of Start
    widgetBtn = nil
    if win and W >= 20 then
      local wl = W >= 46 and " \15 Widgets " or " \15 "
      local open = menu and menu.widgets
      ui.text(menuBtn.w + 1, by, wl, open and theme.text or theme.moon, open and theme.panel or theme.bar)
      widgetBtn = { x = menuBtn.w + 1, y = by, w = #wl, h = 1 }
    end

    local right
    updateBtn, noticeBtn, clockBtn = nil, nil, nil
    local updateReady = hollow.updater and hollow.updater.ready
    local barToast = toast and not win -- the Windows layout shows pop-ups as a box above the taskbar
    if barToast then right = " " .. toast .. " "
    elseif updateReady then right = W >= 40 and " Restart to update " or " Update "
    else
      right = " " .. textutils.formatTime(os.time(), W < 40) .. " "
      if hollow.security and hollow.security.locked then right = " LOCKDOWN" .. right end
    end
    right = ui.trunc(right, math.max(0, math.floor(W / 2)))
    local rx = W - #right + 1
    -- unread alerts: a badge just left of the clock (room is kept for it before the tabs)
    local unread = hollow.notices.unread
    local badge = (unread > 0 and not barToast) and (" \4" .. (unread > 99 and "99+" or tostring(unread)) .. " ") or ""
    local bx = rx - #badge

    local x = menuBtn.w + 2 + (widgetBtn and widgetBtn.w or 0)
    tabRects = {}
    local n = #procs
    if n > 0 then
      local avail = bx - x - 1
      -- each tab is " title x" plus a 1-cell gap = title + 4
      local per = math.min(W >= 40 and 12 or 7, math.floor(avail / n) - 4)
      local first, last = 1, n
      if per < 3 then
        -- not enough room for every tab: show a window that contains the focused one
        per = 3
        local fit = math.max(1, math.floor(avail / (per + 4)))
        local fi = 1
        for i, p in ipairs(procs) do if p == focused then fi = i end end
        first = math.max(1, math.min(fi - math.floor(fit / 2), n - fit + 1))
        last = math.min(n, first + fit - 1)
      end
      if first > 1 then ui.text(x - 1, by, "\171", theme.moon, theme.bar) end
      for i = first, last do
        local p = procs[i]
        local t = " " .. ui.trunc(p.title, per) .. " \215"
        local isF = (p == focused)
        ui.text(x, by, t, isF and theme.text or theme.dim, isF and theme.panel or theme.bar)
        if isF then ui.text(x, by, " ", nil, theme.accent) end
        tabRects[#tabRects + 1] = { x = x, y = by, w = #t, h = 1, proc = p, closeX = x + #t - 1 }
        x = x + #t + 1
      end
      if last < n then ui.text(math.min(x, bx - 1), by, "\187", theme.moon, theme.bar) end
    end
    local alert = (not barToast) and hollow.security and hollow.security.locked
    if updateReady and not barToast then
      ui.text(rx, by, right, theme.onAccent, theme.accent)
      updateBtn = { x = rx, y = by, w = #right, h = 1 }
    else
      local open = menu and menu.quick
      ui.text(rx, by, right, alert and theme.err or (barToast and theme.moon or theme.text), open and theme.panel or theme.bar)
      clockBtn = { x = rx, y = by, w = #right, h = 1 }
    end
    if #badge > 0 and bx > menuBtn.w + 1 then
      ui.text(bx, by, badge, colors.black, colors.yellow)
      noticeBtn = { x = bx, y = by, w = #badge, h = 1 }
    end
    term.redirect(prev)
  end

  -- Windows layout: a pop-up box in the bottom right corner, above the taskbar
  local function drawToast()
    toastRect = nil
    if not toast or not (isWin() or isPhone()) or locker then return end
    local bw = isPhone() and W or math.min(W - 2, 30)
    local lines = ui.wrap(toast, bw - 2)
    while #lines > 4 do table.remove(lines) end
    local bh = #lines + 2
    local x, y = W - bw, H - bh
    if isPhone() then x, y, bh = 1, 2, #lines + 1 end
    local prev = term.redirect(native)
    ui.fill(x, y, bw, bh, theme.panel)
    ui.fill(x, y, bw, 1, theme.accent)
    ui.text(x + 1, y, ui.trunc(hollow.name or "HollowOS", bw - 4), theme.onAccent, theme.accent)
    ui.text(x + bw - 2, y, "\215", theme.onAccent, theme.accent)
    for i, l in ipairs(lines) do ui.text(x + 1, y + i, l, theme.text, theme.panel) end
    term.redirect(prev)
    toastRect = { x = x, y = y, w = bw, h = bh }
  end

  -- deterministic star field
  local stars = {}
  do
    local seed = 1337 + os.getComputerID()
    local function rnd(n) seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n end
    for i = 1, math.floor(W * H / 22) do
      stars[i] = { x = rnd(W) + 1, y = rnd(H - 1) + 1, c = (rnd(5) == 0) and "+" or "." }
    end
  end

  -- Wallpaper: "stars" (default), "moon", "plain", "gradient" or "picture" (set from Images)
  local wallpaperPic = nil
  local function loadWallpaper()
    wallpaperPic = nil
    if hollow.config.wallpaper ~= "picture" then return end
    local f = fs.open(hollow.config.wallpaperPath or "/hollow/data/wallpaper.dat", "rb")
    if not f then return end
    local t = textutils.unserialize(f.readAll())
    f.close()
    if type(t) == "table" and type(t.rows) == "table" then wallpaperPic = t end
  end
  local function wallpaper()
    local wp = hollow.config.wallpaper or "stars"
    if wp == "picture" and not wallpaperPic then return "stars" end
    return wp
  end
  loadWallpaper()
  local WALLPAPERS = { { "stars", "Stars" }, { "moon", "Moon" }, { "plain", "Plain" }, { "gradient", "Gradient" } }

  -- the short status chips along the bottom of the desktop
  function wm.statusChips()
    local out = {}
    local function add(text, fg, bg, app) out[#out + 1] = { text = text, fg = fg, bg = bg, app = app } end
    local sec = hollow.security
    if sec and sec.locked then add("LOCKDOWN", colors.white, theme.err, "security") end
    local fi = hollow.fission
    if fi and fi.level == "danger" then add("MELTDOWN IMMINENT", colors.white, theme.err, "fission")
    elseif fi and fi.level == "lost" then add("Reactor lost", colors.white, theme.err, "fission") end
    local g = hollow.sgc
    if g and g.state then
      local s = g.state
      if s.incoming then add("Gate: incoming", colors.white, theme.err, "stargate")
      elseif s.dialing then add("Gate: dialing", colors.black, colors.yellow, "stargate")
      elseif s.open then add("Gate: open", colors.black, colors.lightBlue, "stargate")
      else add("Gate: idle", theme.text, theme.panel, "stargate") end
    end
    local pw = hollow.power
    if pw and pw.capacity and pw.capacity > 0 then
      local f = pw.stored / pw.capacity
      add("Power " .. math.floor(f * 100 + 0.5) .. "%", colors.black, f < 0.15 and theme.err or (f < 0.4 and colors.yellow or theme.ok), "power")
    end
    local rs = hollow.storage
    if rs and rs.updated and not rs.err then
      local low = 0
      for _ in pairs(rs.low or {}) do low = low + 1 end
      if low > 0 then add("Storage: " .. low .. " low", colors.black, colors.orange, "storage")
      else add("Storage ok", theme.text, theme.panel, "storage") end
    end
    local col = hollow.colony
    if col and col.name and not col.err then
      if col.underRaid or col.underAttack then add("RAID", colors.white, theme.err, "colony")
      else add("Colony " .. (col.amount or 0) .. "/" .. (col.max or 0), theme.text, theme.panel, "colony") end
    end
    local rd = hollow.radar
    if rd and rd.radars and #rd.radars > 0 then
      local n = #rd.list
      add("Radar " .. n, n > 0 and colors.black or theme.text, n > 0 and colors.lime or theme.panel, "radar")
    end
    if (hollow.questsReady or 0) > 0 then
      add("Quests: " .. hollow.questsReady .. " ready", colors.black, colors.yellow, "quests")
    end
    local tm = hollow.timers
    if tm and tm.list then
      local n = 0
      for _, t in ipairs(tm.list()) do if t.endsAt and tm.remaining(t) > 0 then n = n + 1 end end
      if n > 0 then add("Timers " .. n, colors.black, colors.cyan, "timers") end
    end
    return out
  end

  -- Phone home screen: a search bar, a grid of 3 icons across (swipe or scroll for more pages),
  -- page dots, and a dock of favourite apps above the navigation bar
  local phoneSearch = nil
  local DOCK = { "base", "messages", "map", "quests" }
  local function drawPhoneHome()
    local prev = term.redirect(native)
    local top, bot = 2, H - 1
    ui.fill(1, top, W, bot - top + 1, theme.bg)
    for _, st in ipairs(stars) do
      if st.y >= top and st.y <= bot - 4 then ui.text(st.x, st.y, st.c, (st.c == "+") and theme.moon or theme.panel, theme.bg) end
    end
    desktopTiles, statusChips = {}, {}
    -- search bar
    local sw = math.min(W - 2, 22)
    local sx = math.floor((W - sw) / 2) + 1
    ui.fill(sx, top + 1, sw, 1, theme.panel)
    ui.text(sx + 1, top + 1, "\26 Search", theme.dim, theme.panel)
    phoneSearch = { x = sx, y = top + 1, w = sw, h = 1 }
    -- the dock
    local visible, byId = desktopApps(), {}
    for _, a in ipairs(visibleApps()) do byId[a.id] = a end
    local dock = {}
    for _, id in ipairs(hollow.config.dock or DOCK) do if byId[id] and #dock < 4 then dock[#dock + 1] = byId[id] end end
    local inDock = {}
    for _, a in ipairs(dock) do inDock[a.id] = true end
    local dockY = bot - 2
    ui.fill(1, dockY, W, 3, theme.panel)
    if #dock > 0 then
      local slot = math.floor(W / #dock)
      for i, a in ipairs(dock) do
        local ix = 1 + (i - 1) * slot + math.floor((slot - 4) / 2)
        ui.fill(ix, dockY + 1, 4, 1, a.bg)
        ui.text(ix + 1, dockY + 1, a.icon:sub(1, 2), a.fg, a.bg)
        local nm = ui.trunc(a.name, slot - 1)
        ui.text(1 + (i - 1) * slot + math.floor((slot - #nm) / 2), dockY + 2, nm, theme.dim, theme.panel)
        desktopTiles[#desktopTiles + 1] = { x = 1 + (i - 1) * slot, y = dockY, w = slot, h = 3, app = a }
      end
    end
    -- the grid
    local grid = {}
    for _, a in ipairs(visible) do if not inDock[a.id] then grid[#grid + 1] = a end end
    local cols = math.max(2, math.floor(W / 8))
    local cw = math.floor(W / cols)
    local gy0 = top + 3
    -- tiles are 3 rows with a gap between; the page dots sit just above the dock
    local rowsFit = math.max(1, math.floor((dockY - 1 - gy0 + 1) / 4))
    local perPage = cols * rowsFit
    local pages = math.max(1, math.ceil(#grid / perPage))
    desktopPage = math.max(1, math.min(desktopPage, pages))
    desktopPages = pages
    for i = 1, perPage do
      local a = grid[(desktopPage - 1) * perPage + i]
      if not a then break end
      local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
      local x, y = 1 + c * cw, gy0 + r * 4
      local ix = x + math.floor((cw - 4) / 2)
      ui.fill(ix, y, 4, 2, a.bg)
      ui.text(ix + 1, y, a.icon:sub(1, 2), a.fg, a.bg)
      local nm = ui.trunc(a.name, cw - 1)
      ui.text(x + math.floor((cw - #nm) / 2), y + 2, nm, theme.text, theme.bg)
      desktopTiles[#desktopTiles + 1] = { x = x, y = y, w = cw, h = 3, app = a }
    end
    -- page dots
    desktopNav = nil
    if pages > 1 then
      local dots = ""
      for i = 1, pages do dots = dots .. (i == desktopPage and "\7" or "\183") end
      local line = "\17 " .. dots .. " \16"
      local lx = math.floor((W - #line) / 2) + 1
      ui.text(lx, dockY - 1, line, theme.dim, theme.bg)
      desktopNav = { prev = { x = lx - 1, y = dockY - 1, w = 3, h = 1 }, next = { x = lx + #line - 2, y = dockY - 1, w = 3, h = 1 } }
    end
    term.redirect(prev)
  end

  local function drawDesktop()
    if isPhone() then drawPhoneHome(); return end
    local apps = desktopApps()
    local prev = term.redirect(native)
    local top, bot = TOP(), BOTTOM()
    local wp = wallpaper()
    local function bandAt(y)
      if wp ~= "gradient" then return theme.bg end
      local rows = bot - top + 1
      return ({ theme.bar, theme.panel, theme.bg })[math.min(3, math.floor((y - top) / rows * 3) + 1)]
    end
    ui.fill(1, top, W, bot - top + 1, theme.bg)
    if wp == "stars" then
      for _, s in ipairs(stars) do
        if s.y >= top and s.y <= bot then ui.text(s.x, s.y, s.c, (s.c == "+") and theme.moon or theme.panel, theme.bg) end
      end
    elseif wp == "gradient" then
      -- bands from the bar's colour down to the background
      for y = top, bot do ui.fill(1, y, W, 1, bandAt(y)) end
    elseif wp == "picture" and wallpaperPic then
      local pic = wallpaperPic
      for i, row in ipairs(pic.rows) do
        local y = top + (pic.y or 1) + i - 2
        if y >= top and y <= bot then
          term.setCursorPos(pic.x or 1, y)
          term.blit(row[1], row[2], row[3])
        end
      end
    end

    desktopTiles = {}
    -- tiles are 3 rows (2-row icon, then the name); try roomy layouts first, then tighter ones
    local tileW, stepY = 10, 4
    local function colsFor(width) return math.max(1, math.floor((width - 2) / (tileW + 1))) end
    local function fits(width) return top + 1 + (math.ceil(#apps / colsFor(width)) - 1) * stepY + 2 <= bot - 1 end
    local layouts = { { 10, 5 }, { 10, 4 }, { 8, 4 }, { 10, 3 }, { 8, 3 } }
    local chosen = false
    for _, l in ipairs(layouts) do
      tileW, stepY = l[1], l[2]
      if fits(W) then chosen = true; break end
    end
    if not chosen then tileW, stepY = 10, 4 end -- too many for one screen: pages
    local tileH = 4
    -- the moon only shows when every tile still fits beside it
    local showMoon = (wp == "stars" or wp == "moon") and chosen and W >= 40 and H >= 14 and fits(W - 15)
    if showMoon then ui.drawArt(W - 13, top + 1, ui.moonBig, theme.moon) end
    local cols = colsFor(showMoon and (W - 15) or W)
    local x0, y0 = 3, top + 1
    local rowsFit = math.max(1, math.floor((bot - 3 - y0) / stepY) + 1)
    local perPage = chosen and #apps or cols * rowsFit
    local pages = math.max(1, math.ceil(#apps / perPage))
    desktopPage = math.max(1, math.min(desktopPage, pages))
    desktopPages = pages
    local first = (desktopPage - 1) * perPage
    local pageApps = {}
    for i = first + 1, math.min(#apps, first + perPage) do pageApps[#pageApps + 1] = apps[i] end
    -- Windows layout: icons go down the left in columns, like a Windows desktop
    local rowsN = chosen and math.max(1, math.ceil(#pageApps / cols)) or rowsFit
    for i, app in ipairs(pageApps) do
      local c = (i - 1) % cols
      local r = math.floor((i - 1) / cols)
      if isWin() then c, r = math.floor((i - 1) / rowsN), (i - 1) % rowsN end
      local x = x0 + c * (tileW + 1)
      local y = y0 + r * stepY
      if y + tileH - 2 <= bot - 1 then
        local ix = x + math.floor((tileW - 4) / 2)
        if wp ~= "picture" and wp ~= "gradient" then ui.fill(x, y, tileW + 1, 3, theme.bg) end -- no stars inside a tile
        ui.fill(ix, y, 4, 2, app.bg)
        ui.text(ix + 1, y, app.icon:sub(1, 2), app.fg, app.bg)
        local nm = ui.trunc(app.name, tileW)
        ui.text(x + math.floor((tileW - #nm) / 2), y + 2, nm, theme.text, bandAt(y + 2))
        desktopTiles[#desktopTiles + 1] = { x = x, y = y, w = tileW, h = 3, app = app }
      end
    end

    local name = hollow.user and hollow.user() or hollow.config.user
    local who = name and ("\2 " .. name) or ""
    desktopNav = nil
    statusChips = {}
    -- bottom row: status chips on the left; page arrows and who's signed in on the right
    local nav = pages > 1 and (" \17 " .. desktopPage .. "/" .. pages .. " \16 ") or ""
    if #who > 0 and W < 30 + #who then who = "" end
    local rx = W - #who + 1
    if #who > 0 then ui.text(rx, bot, who, theme.dim, theme.bg); rx = rx - 1 end
    if #nav > 0 then
      local nx = rx - #nav
      ui.text(nx, bot, nav, theme.onAccent, theme.accent)
      desktopNav = { prev = { x = nx, y = bot, w = 3, h = 1 }, next = { x = nx + #nav - 3, y = bot, w = 3, h = 1 } }
      rx = nx - 1
    end
    -- live status of what's connected, as chips; click one to open its app
    local x = 2
    local limit = rx - 1
    local chips = wm.statusChips()
    if #chips == 0 and limit - x >= 15 then ui.text(x, bot, "Darkmoon Hollow", theme.dim, theme.bg) end
    for _, c in ipairs(chips) do
      local t = " " .. c.text .. " "
      if x + #t - 1 > limit then break end
      ui.text(x, bot, t, c.fg, c.bg)
      statusChips[#statusChips + 1] = { x = x, y = bot, w = #t, h = 1, app = c.app }
      x = x + #t + 1
    end
    term.redirect(prev)
  end

  local function drawMenu()
    if not menu then return end
    local prev = term.redirect(native)
    ui.fill(menu.x, menu.y, menu.w, menu.h, theme.panel)
    for _, it in ipairs(menu.items) do
      if it.sep then
        ui.text(it.x, it.y, string.rep("\140", it.w), theme.bg, theme.panel)
      else
        if it.app then ui.text(it.x + 1, it.y, " ", nil, it.app.bg) end
        ui.text(it.x + 3, it.y, ui.trunc(it.label, it.w - 4), it.color or theme.text, theme.panel)
      end
    end
    term.redirect(prev)
  end

  local function restoreCursor()
    if locker then locker.win.restoreCursor()
    elseif focused and not menu then focused.win.restoreCursor()
    else native.setCursorBlink(false) end
  end

  function wm.redraw()
    if locker then
      for _, p in ipairs(procs) do p.win.setVisible(false) end
      locker.win.setVisible(true)
      locker.win.redraw()
      locker.win.restoreCursor()
      return
    end
    drawBar()
    if focused then
      for _, p in ipairs(procs) do if p ~= focused then p.win.setVisible(false) end end
      focused.win.setVisible(true)
      focused.win.redraw()
    else
      for _, p in ipairs(procs) do p.win.setVisible(false) end
      theme.apply(native) -- an app (like Images) may have changed the colours
      drawDesktop()
    end
    drawMenu()
    restoreCursor()
  end

  -- Processes ----------------------------------------------------------------

  local function resume(p, ev)
    if p.dead then return end
    if p.filter ~= nil and p.filter ~= ev[1] and ev[1] ~= "terminate" then return end
    local prev = term.redirect(p.win)
    local ok, res = coroutine.resume(p.co, table.unpack(ev, 1, ev.n))
    term.redirect(prev)
    if not ok then
      p.dead = true
      p.err = res
    elseif coroutine.status(p.co) == "dead" then
      p.dead = true
    else
      p.filter = res
    end
  end

  local altHeld = false
  local pendingShot = false
  -- F2 (or Screenshot in the quick panel): save the whole screen as a .bimg picture for Images
  local function screenshot()
    local frame = {}
    for y = 1, H do
      local t, f, b = native.getLine(y)
      frame[y] = { t, f, b }
    end
    local pal = {}
    for i = 0, 15 do
      local r, g, b = native.getPaletteColour(2 ^ i)
      pal[i] = { r, g, b }
    end
    frame.palette = pal
    local data = textutils.serialize({ frame, version = "1.0.0", title = "HollowOS screenshot", creator = "HollowOS" }, { compact = true })
    local dir = dofile("/hollow/lib/disks.lua").place("images", #data, false) or "/images"
    if not fs.exists(dir) then fs.makeDir(dir) end
    local base = "screenshot-day" .. os.day()
    local p, k = fs.combine(dir, base .. ".bimg"), 2
    while fs.exists(p) do p = fs.combine(dir, base .. "-" .. k .. ".bimg"); k = k + 1 end
    local ok = pcall(function() local f = fs.open(p, "wb"); f.write(data); f.close() end)
    wm.notify(ok and ("Screenshot saved: " .. fs.getName(p) .. " (in Images)") or "No room for a screenshot", 4)
  end
  -- is the app showing ui.header's _ and x buttons right now?
  local function titleButtons(p)
    local ok, text, _, bg = pcall(p.win.getLine, 1)
    if not ok or not text then return false end
    return text:sub(-3) == " \215 " and bg:sub(-2, -2) == colours.toBlit(theme.err)
  end

  local function focus(p)
    focused = p
    wm.redraw()
  end

  local function reap()
    local changed = false
    for i = #procs, 1, -1 do
      local p = procs[i]
      if p.dead then
        p.win.setVisible(false)
        table.remove(procs, i)
        if focused == p then focused = procs[math.min(i, #procs)] end
        changed = true
      end
    end
    for i = #services, 1, -1 do
      local s = services[i]
      if s.dead then
        table.remove(services, i)
        if s.err then
          hollow.serviceErrors = hollow.serviceErrors or {}
          hollow.serviceErrors[s.title] = tostring(s.err)
          wm.notify(s.title .. " stopped")
        end
      end
    end
    if locker and locker.dead then
      locker = nil
      changed = true
    end
    if changed then wm.redraw() end
  end

  local function appEnv()
    return setmetatable({ shell = env.shell, hollow = hollow }, { __index = _G })
  end

  function wm.launch(title, fn, ...)
    local p = { pid = nextPid, title = title }
    nextPid = nextPid + 1
    p.win = window.create(native, 1, APPY(), W, APPH(), false)
    p.win.hollowControls = isWin() -- ui.header draws _ and x on the title bar
    p.win.setBackgroundColor(theme.bg)
    p.win.setTextColor(theme.text)
    p.win.clear()
    p.co = coroutine.create(function(...)
      local ok, err = pcall(fn, ...)
      if not ok and err ~= "Terminated" then
        term.setBackgroundColor(theme.bg)
        term.setTextColor(theme.err)
        print()
        print(tostring(err))
        term.setTextColor(theme.dim)
        print("Press any key to close.")
        os.pullEvent("key")
      end
    end)
    procs[#procs + 1] = p
    focused = p
    wm.redraw()
    resume(p, table.pack(...))
    reap()
    if not p.dead and focused == p then restoreCursor() end
    return p.pid
  end

  function wm.launchFile(title, path, ...)
    return wm.launch(title, function(...)
      local fn, err = loadfile(path, nil, appEnv())
      if not fn then error(err, 0) end
      return fn(...)
    end, ...)
  end

  -- A background service: no tab, never focused, gets every non-input event.
  function wm.service(title, path)
    local s = { title = title, service = true }
    s.win = window.create(native, 1, 1, W, H, false)
    s.co = coroutine.create(function()
      local fn, err = loadfile(path, nil, appEnv())
      if not fn then error(err, 0) end
      return fn()
    end)
    services[#services + 1] = s
    resume(s, { n = 0 })
    reap()
  end

  -- Shows the lock screen. fn draws it and returns once the user has unlocked.
  -- Apps and services keep running behind it.
  function wm.lock(fn)
    if locker then return end
    menu = nil
    locker = { title = "lock" }
    locker.win = window.create(native, 1, 1, W, H, true)
    locker.co = coroutine.create(fn)
    wm.redraw()
    resume(locker, { n = 0 })
    reap()
  end

  function wm.isLocked() return locker ~= nil end

  function wm.openApp(id, ...)
    for _, a in ipairs(apps) do
      if a.id == id then
        if hollow.canOpen and not hollow.canOpen(id) then
          wm.notify(a.name .. " needs an admin account", 4)
          return
        end
        return wm.launchFile(a.name, a.path, ...)
      end
    end
  end

  function wm.processes()
    local list = {}
    for _, p in ipairs(procs) do list[#list + 1] = { pid = p.pid, title = p.title, focused = (p == focused) } end
    return list
  end

  function wm.services()
    local list = {}
    for _, s in ipairs(services) do list[#list + 1] = s.title end
    return list
  end

  function wm.kill(pid)
    for _, p in ipairs(procs) do if p.pid == pid then p.dead = true end end
    reap()
  end

  function wm.setTitle(title)
    for _, p in ipairs(procs) do
      if coroutine.running() == p.co then p.title = title end
    end
    drawBar()
  end

  function wm.notify(msg, seconds)
    -- everything goes in the list; alerts (shown 4 seconds or longer) also count as unread
    local n = hollow.notices
    local important = (seconds or 3) >= 4
    table.insert(n.list, 1, { text = msg, day = os.day(), time = textutils.formatTime(os.time(), false), important = important })
    while #n.list > 100 do table.remove(n.list) end
    if important then n.unread = n.unread + 1 end
    os.queueEvent("hollow_notices")
    if hollow.config.quiet then os.queueEvent("hollow_notices"); drawBar(); return end -- Quiet mode: listed, no pop-up
    toast = msg
    toastTimer = os.startTimer(seconds or 3)
    drawBar()
    restoreCursor()
  end

  function wm.stop() running = false end

  -- Menu ---------------------------------------------------------------------

  local menuFilter = ""
  -- Start search finds more than apps: settings, your files (on the computer and disks) and quests
  local SETTINGS = { "Accent colour", "Colours", "Layout", "Disk space", "Wallpaper", "Accounts", "Password",
    "Auto-lock", "Sounds", "Backup to disk", "Updates", "Name" }
  local TEXT = { lua = true, txt = true, md = true, json = true, cfg = true, log = true }
  local function searchMore(q, out)
    for _, n in ipairs(SETTINGS) do
      if n:lower():find(q, 1, true) then out[#out + 1] = { label = "Settings: " .. n, action = "s_settings" } end
    end
    -- files: everything but the system folders, a few levels down
    local found, seen = 0, 0
    local function walk(dir, depth)
      if depth > 4 or found >= 5 or seen > 400 then return end
      local ok, list = pcall(fs.list, dir)
      if not ok then return end
      for _, n in ipairs(list) do
        local p = fs.combine(dir, n)
        seen = seen + 1
        if p ~= "rom" and p ~= "hollow" and not p:match("^disk%d*/hollow/trash") then
          local isDir = fs.isDir(p)
          if n:lower():find(q, 1, true) and found < 5 then
            found = found + 1
            out[#out + 1] = { label = (isDir and "Folder: " or "File: ") .. n, action = "s_file", path = "/" .. p, isDir = isDir }
          end
          if isDir then walk(p, depth + 1) end
        end
      end
    end
    walk("", 1)
    local qb = hollow.questbook
    if qb and qb.index then
      local n = 0
      for _, c in pairs(qb.chapters or {}) do
        for _, quest in ipairs(c.quests or {}) do
          if n < 4 and quest.title:lower():find(q, 1, true) then
            n = n + 1
            out[#out + 1] = { label = "Quest: " .. quest.title, action = "s_quests" }
          end
        end
      end
    end
  end

  local function openMenu()
    local appItems, actions = {}, {}
    local q = menuFilter:lower()
    for _, a in ipairs(visibleApps()) do
      if q == "" or a.name:lower():find(q, 1, true) or a.id:find(q, 1, true) then
        appItems[#appItems + 1] = { label = a.name, app = a }
      end
    end
    if #q >= 2 then searchMore(q, appItems) end
    if q == "" then
      actions[#actions + 1] = { label = "Desktop", action = "desktop" }
      local hidden = 0
      for _ in pairs(deskCfg().hidden) do hidden = hidden + 1 end
      if hidden > 0 then actions[#actions + 1] = { label = "Unhide " .. hidden .. " app" .. (hidden == 1 and "" or "s"), action = "unhide" } end
      actions[#actions + 1] = { label = "Lock", action = "lock" }
      actions[#actions + 1] = { label = "Restart", action = "reboot", color = theme.warn }
      actions[#actions + 1] = { label = "Shut down", action = "shutdown", color = theme.err }
    end
    local colW = 14
    for _, it in ipairs(appItems) do colW = math.max(colW, #it.label + 5) end
    local top = 2
    local items = {}
    local win = isWin()
    if win and q == "" then
      -- Start menu header: who's signed in, and a hint
      local name = hollow.user and hollow.user() or hollow.config.user
      items[#items + 1] = { label = (name or "HollowOS") .. "  (type to search)", x = 1, y = 2, w = colW, color = theme.moon, inert = true, header = true }
      top = 3
    end
    if q ~= "" then
      -- what's been typed, as the first row
      items[#items + 1] = { search = true, label = "> " .. menuFilter .. "_", x = 1, y = 2, w = colW, color = theme.moon }
      top = 3
      if #appItems == 0 then items[#items + 1] = { label = "Nothing matches", x = 1, y = 3, w = colW, color = theme.dim, inert = true } end
    end
    local per = math.max(1, H - top)
    local maxCols = math.max(1, math.floor(W / colW))
    -- too many for the screen (pockets, turtles): list the first ones and say how to find the rest
    local room = maxCols * per - (#actions > 0 and (#actions + 1) or 0)
    if #appItems > room then
      -- Settings stays reachable
      local settings
      for i, it in ipairs(appItems) do if it.app.id == "settings" then settings = table.remove(appItems, i); break end end
      while #appItems > math.max(0, room - (settings and 2 or 1)) do table.remove(appItems) end
      if settings then appItems[#appItems + 1] = settings end
      appItems[#appItems + 1] = { label = "Type to find more", inert = true, color = theme.dim }
    end
    -- apps fill columns top to bottom; the actions go under a line at the end
    local cols = { {} }
    for _, it in ipairs(appItems) do
      if #cols[#cols] >= per then cols[#cols + 1] = {} end
      table.insert(cols[#cols], it)
    end
    if #actions > 0 then
      if #cols[#cols] + 1 + #actions > per then cols[#cols + 1] = {} end
      if #cols[#cols] > 0 then table.insert(cols[#cols], { sep = true }) end
      for _, it in ipairs(actions) do table.insert(cols[#cols], it) end
    end
    local mh = (top - 2)
    for c, col in ipairs(cols) do
      for i, it in ipairs(col) do
        it.x, it.y, it.w = 1 + (c - 1) * colW, top + i - 1, colW
        items[#items + 1] = it
      end
      mh = math.max(mh, (top - 2) + #col)
    end
    if #appItems == 0 and q ~= "" then mh = 2 end
    local mw = math.min(W, colW * #cols)
    for _, it in ipairs(items) do if it.search or it.header then it.w = mw end end
    local mhh = math.max(1, mh)
    local my = 2
    if win then
      -- the Start menu opens upwards from the taskbar
      my = H - mhh
      for _, it in ipairs(items) do it.y = it.y + (my - 2) end
    end
    menu = { items = items, x = 1, y = my, w = mw, h = mhh }
    wm.redraw()
  end

  -- Phone: recent apps (the right-hand navigation button)
  local function openRecents()
    local items = {}
    local function add(it) it.x, it.y, it.w = 1, 2 + #items, W; items[#items + 1] = it end
    add({ label = "Recent apps", inert = true, color = theme.moon })
    if #procs == 0 then add({ label = "Nothing open", inert = true, color = theme.dim }) end
    for i = #procs, 1, -1 do
      local p = procs[i]
      add({ label = (p == focused and "\16 " or "  ") .. p.title, action = "r_focus", proc = p })
    end
    if #procs > 0 then add({ sep = true }); add({ label = "Close all", action = "r_closeall", color = theme.err }) end
    menu = { items = items, x = 1, y = 2, w = W, h = #items, recents = true, quick = false, tile = true }
    wm.redraw()
  end

  -- the quick panel, from the clock
  local function openQuick()
    local cfg = hollow.config
    local pw = isPhone() and W or math.min(W, 24)
    local x = W - pw + 1
    local items = {}
    local function add(it) it.x, it.y, it.w = x, 2 + #items, pw; items[#items + 1] = it end
    add({ label = "Day " .. os.day() .. ", " .. textutils.formatTime(os.time(), false), inert = true, color = theme.moon })
    add({ sep = true })
    add({ label = "Sounds: " .. (cfg.sounds == false and "off" or "on"), action = "q_sounds" })
    add({ label = "Quiet mode: " .. (cfg.quiet and "on" or "off"), action = "q_quiet", color = cfg.quiet and theme.warn or nil })
    local accentName = theme.accentId
    for _, a in ipairs(theme.accents) do if a.id == theme.accentId then accentName = a.label end end
    add({ label = "Colour: " .. tostring(accentName), action = "q_accent" })
    local unread = hollow.notices.unread
    add({ label = "Alerts" .. (unread > 0 and (" (" .. unread .. " new)") or ""), action = "q_alerts" })
    add({ label = "Settings", action = "q_settings" })
    add({ label = "Screenshot (F2)", action = "q_shot" })
    add({ sep = true })
    add({ label = "Lock", action = "lock" })
    add({ label = "Restart", action = "reboot", color = theme.warn })
    add({ label = "Shut down", action = "shutdown", color = theme.err })
    -- Phone: the shade also lists the latest alerts
    if isPhone() then
      local list = hollow.notices.list or {}
      if #list > 0 then
        add({ sep = true })
        for i = 1, math.min(4, #list) do
          local n = list[i]
          add({ label = ui.trunc(tostring(n.text or n.msg or n), W - 4), action = "q_alerts", color = theme.dim })
        end
      end
    end
    local my = 2
    if isWin() then
      my = H - #items
      for _, it in ipairs(items) do it.y = it.y + (my - 2) end
    end
    menu = { items = items, x = x, y = my, w = pw, h = #items, quick = true }
    wm.redraw()
  end

  -- Widgets: a panel of live cards (Windows layout), each opens its app
  local function openWidgets()
    local pw = math.min(W, 32)
    local items = {}
    local function add(it) it.x, it.y, it.w = 1, 2 + #items, pw; items[#items + 1] = it end
    local function card(label, value, app, color)
      local room = pw - 4 - #label
      add({ label = label .. string.rep(" ", math.max(1, room - #value)) .. value, action = "w_open", app_ = app, color = color })
    end
    add({ label = "Day " .. os.day() .. ", " .. textutils.formatTime(os.time(), false), inert = true, color = theme.moon })
    add({ sep = true })
    local pwr = hollow.power
    if pwr and pwr.capacity and pwr.capacity > 0 then
      local f = pwr.stored / pwr.capacity
      card("Power", math.floor(f * 100 + 0.5) .. "%", "power", f < 0.15 and theme.err or nil)
    end
    local rs = hollow.storage
    if rs and rs.updated and not rs.err then
      local low = 0
      for _ in pairs(rs.low or {}) do low = low + 1 end
      card("Storage", low > 0 and (low .. " low") or "ok", "storage", low > 0 and theme.warn or nil)
    end
    local qb = hollow.questbook
    if qb and qb.index then
      local d, a = qb.total()
      card("Quests", d .. "/" .. a .. ((hollow.questsReady or 0) > 0 and (", " .. hollow.questsReady .. " ready") or ""), "quests", (hollow.questsReady or 0) > 0 and colors.yellow or nil)
    end
    local g = hollow.sgc
    if g and g.state then
      local st = g.state
      card("Stargate", st.incoming and "INCOMING" or (st.open and "open" or (st.dialing and "dialing" or "idle")), "stargate", st.incoming and theme.err or nil)
    end
    if hollow.security then card("Security", hollow.security.locked and "LOCKDOWN" or "secure", "security", hollow.security.locked and theme.err or nil) end
    local col = hollow.colony
    if col and col.name and not col.err then card("Colony", (col.amount or 0) .. "/" .. (col.max or 0) .. " citizens", "colony") end
    local rd = hollow.radar
    if rd and rd.radars and #rd.radars > 0 then card("Radar", #rd.list .. " contacts", "radar") end
    local tbs = hollow.turbines
    if tbs and #tbs.list > 0 then
      local fe = tbs.production
      card("Turbines", (fe >= 1e6 and string.format("%.1fM", fe / 1e6) or (fe >= 1e3 and string.format("%.1fk", fe / 1e3) or tostring(math.floor(fe)))) .. " FE/t", "turbines")
    end
    local fi = hollow.fission
    if fi and fi.name and fi.level ~= "off" then
      local t = fi.level == "danger" and "MELTDOWN IMMINENT" or (fi.active and (math.floor(fi.temp) .. " K") or (fi.scrammed and "SCRAMMED" or "off"))
      card("Fission", t, "fission", (fi.level == "danger" or fi.level == "lost") and theme.err or nil)
    end
    local cm = hollow.cameras
    if cm then
      local n = #cm.all()
      if n > 0 then card("Cameras", n .. " watching", "cameras") end
    end
    local tm = hollow.timers
    if tm and tm.list then
      local soon
      for _, t in ipairs(tm.list()) do
        if t.endsAt and tm.remaining(t) > 0 and (not soon or tm.remaining(t) < tm.remaining(soon)) then soon = t end
      end
      if soon then
        local r = math.floor(tm.remaining(soon))
        card("Timer", (soon.name or "timer") .. " " .. math.floor(r / 60) .. ":" .. string.format("%02d", r % 60), "timers")
      end
    end
    local net = hollow.net
    if net and net.ready and net.ready() then
      local on = 0
      for _, p in ipairs(net.list()) do if p.online then on = on + 1 end end
      card("Network", on .. " online", "network")
      if net.unread > 0 then card("Messages", net.unread .. " new", "messages", colors.yellow) end
    end
    if hollow.notices.unread > 0 then card("Alerts", hollow.notices.unread .. " new", "alerts", colors.yellow) end
    card("Disk", math.floor(fs.getFreeSpace("/") / 1024) .. "K free", "settings", fs.getFreeSpace("/") < 120000 and theme.warn or nil)
    local my = 2
    if isWin() then
      my = H - #items
      for _, it in ipairs(items) do it.y = it.y + (my - 2) end
    end
    menu = { items = items, x = 1, y = my, w = pw, h = #items, widgets = true }
    wm.redraw()
  end

  -- right-click a desktop tile
  local function openTileMenu(app, tx, ty)
    local mw = 18
    local items = {}
    local x = math.max(1, math.min(tx, W - mw + 1))
    local list = { { label = app.name, inert = true, color = theme.moon }, { label = "Open", action = "t_open" },
      { label = "Move left", action = "t_left" }, { label = "Move right", action = "t_right" },
      { label = "Move to front", action = "t_front" }, { label = "Hide", action = "t_hide", color = theme.warn } }
    local y = math.min(ty, BOTTOM() - #list + 1)
    for i, it in ipairs(list) do it.x, it.y, it.w, it.appId = x, y + i - 1, mw, app.id; items[i] = it end
    menu = { items = items, x = x, y = y, w = mw, h = #items, tile = true }
    wm.redraw()
  end

  -- right-click an empty spot on the desktop
  local function openDeskMenu(tx, ty)
    local mw = 30
    local cfg = hollow.config
    local wpName = "Stars"
    for _, w in ipairs(WALLPAPERS) do if w[1] == wallpaper() then wpName = w[2] end end
    if wallpaper() == "picture" then wpName = "Picture" end
    local scName = theme.schemeId
    for _, sc in ipairs(theme.schemes) do if sc.id == theme.schemeId then scName = sc.label end end
    local list = { { label = "Desktop", inert = true, color = theme.moon },
      { label = "Refresh", action = "d_refresh" },
      { label = "Wallpaper: " .. wpName, action = "d_wallpaper" },
      { label = "Picture wallpaper...", action = "d_picture" },
      { label = "Colours: " .. scName, action = "d_scheme" },
      { label = "Layout: " .. (isPhone() and "Phone" or (isWin() and "Windows" or "Classic")), action = "d_layout" },
      { label = "Settings", action = "q_settings" } }
    local hidden = 0
    for _ in pairs(deskCfg().hidden) do hidden = hidden + 1 end
    if hidden > 0 then list[#list + 1] = { label = "Unhide " .. hidden .. " app" .. (hidden == 1 and "" or "s"), action = "unhide" } end
    local x = math.max(1, math.min(tx, W - mw + 1))
    local y = math.max(TOP(), math.min(ty, BOTTOM() - #list + 1))
    local items = {}
    for i, it in ipairs(list) do it.x, it.y, it.w = x, y + i - 1, mw; items[i] = it end
    menu = { items = items, x = x, y = y, w = mw, h = #items, tile = true, desk = { tx, ty } }
    wm.redraw()
  end

  local function moveTile(id, how)
    local d = deskCfg()
    local ids = {}
    for _, a in ipairs(desktopApps(true)) do ids[#ids + 1] = a.id end
    local i
    for k, v in ipairs(ids) do if v == id then i = k end end
    if not i then return end
    if how == "left" and i > 1 then ids[i], ids[i - 1] = ids[i - 1], ids[i]
    elseif how == "right" and i < #ids then ids[i], ids[i + 1] = ids[i + 1], ids[i]
    elseif how == "front" then table.remove(ids, i); table.insert(ids, 1, id) end
    d.order = ids
    hollow.saveConfig()
  end

  local function closeMenu()
    menu = nil
    menuFilter = ""
    wm.redraw()
  end

  local function doAction(action, it)
    local cfg = hollow.config
    if action == "q_sounds" then cfg.sounds = (cfg.sounds == false); hollow.saveConfig(); openQuick()
    elseif action == "q_quiet" then
      cfg.quiet = not cfg.quiet or nil; hollow.saveConfig(); openQuick()
    elseif action == "q_accent" then
      local list, nxt = theme.accents, 1
      for i, a in ipairs(list) do if a.id == theme.accentId then nxt = i % #list + 1 end end
      hollow.setAccent(list[nxt].id); openQuick()
    elseif action == "q_alerts" then
      for _, p in ipairs(procs) do if p.title == "Alerts" then focus(p); return end end
      wm.openApp("alerts")
    elseif action == "w_open" then wm.openApp(it.app_)
    elseif action == "r_focus" and it.proc then focus(it.proc)
    elseif action == "r_closeall" then
      for _, p in ipairs(procs) do p.dead = true end
      reap(); focus(nil)
    elseif action == "s_settings" then wm.openApp("settings")
    elseif action == "s_quests" then wm.openApp("quests")
    elseif action == "s_file" then
      local ext = it.path:match("%.(%w+)$")
      ext = ext and ext:lower()
      if it.isDir then wm.openApp("files", it.path)
      elseif ext and TEXT[ext] then wm.openApp("editor", it.path)
      elseif ext == "png" or ext == "bimg" or ext == "nfp" then wm.openApp("images")
      else wm.openApp("files", fs.getDir(it.path) == "" and "/" or ("/" .. fs.getDir(it.path))) end
    elseif action == "q_settings" then wm.openApp("settings")
    elseif action == "q_shot" then menu = nil; wm.redraw(); pendingShot = true
    elseif action == "t_open" then wm.openApp(it.appId)
    elseif action == "t_left" or action == "t_right" or action == "t_front" then
      moveTile(it.appId, action:sub(3)); wm.redraw()
    elseif action == "t_hide" then
      deskCfg().hidden[it.appId] = true; hollow.saveConfig(); wm.redraw()
      wm.notify("Hidden from the desktop. It's still in the menu.", 3)
    elseif action == "d_refresh" then
      for _, p in ipairs(procs) do resume(p, { "term_resize", n = 1 }) end
      wm.redraw()
    elseif action == "d_wallpaper" then
      local cur, nxt = wallpaper(), 1
      for i, w in ipairs(WALLPAPERS) do if w[1] == cur then nxt = i % #WALLPAPERS + 1 end end
      cfg.wallpaper = WALLPAPERS[nxt][1]; hollow.saveConfig(); loadWallpaper()
      openDeskMenu(it.x, it.y - 2)
    elseif action == "d_picture" then
      if wallpaperPic then
        cfg.wallpaper = "picture"; hollow.saveConfig(); wm.redraw()
      else
        wm.openApp("images")
        wm.notify("Pick a PNG in Images, then press Wallpaper.", 5)
      end
    elseif action == "d_scheme" then
      local list, nxt = theme.schemes, 1
      for i, sc in ipairs(list) do if sc.id == theme.schemeId then nxt = i % #list + 1 end end
      hollow.setScheme(list[nxt].id)
      openDeskMenu(it.x, it.y - 4)
    elseif action == "d_layout" then
      -- Windows -> Classic -> Phone -> Windows
      cfg.layout = isPhone() and "windows" or (isWin() and "classic" or "phone"); hollow.saveConfig()
      os.queueEvent("hollow_layout")
    elseif action == "unhide" then
      deskCfg().hidden = {}; hollow.saveConfig(); wm.redraw()
    elseif action == "desktop" then focus(nil)
    elseif action == "lock" then
      hollow.lockScreen()
    elseif action == "reboot" then
      if #procs == 0 or hollow.confirmNative("Restart", "Close all apps and restart?") then os.reboot() end
      wm.redraw()
    elseif action == "shutdown" then
      if #procs == 0 or hollow.confirmNative("Shut down", "Close all apps and shut down?") then os.shutdown() end
      wm.redraw()
    end
  end

  local function menuClick(x, y)
    local m = menu
    menu = nil
    menuFilter = ""
    wm.redraw()
    for _, it in ipairs(m.items) do
      if not it.sep and y == it.y and x >= it.x and x < it.x + it.w then
        if it.app then wm.openApp(it.app.id) elseif it.action then doAction(it.action, it) end
        return
      end
    end
  end

  local function barClick(x)
    if noticeBtn and ui.hit(noticeBtn, x, BY()) then
      for _, p in ipairs(procs) do
        if p.title == "Alerts" then focus(p); return end
      end
      wm.openApp("alerts")
      return
    end
    if updateBtn and ui.hit(updateBtn, x, BY()) then
      if hollow.confirmNative("Restart to update", (hollow.name or "HollowOS") .. " " .. tostring(hollow.updater.installed)
          .. " is installed. Close all apps and restart now?") then os.reboot() end
      wm.redraw()
      return
    end
    if ui.hit(menuBtn, x, BY()) then
      if menu and not menu.quick and not menu.tile and not menu.widgets then closeMenu() else menu = nil; openMenu() end
      return
    end
    if widgetBtn and ui.hit(widgetBtn, x, BY()) then
      if menu and menu.widgets then closeMenu() else menu = nil; openWidgets() end
      return
    end
    if clockBtn and ui.hit(clockBtn, x, BY()) then
      if toast then toast, toastTimer = nil, nil end
      if menu and menu.quick then closeMenu() else menu = nil; openQuick() end
      return
    end
    for _, r in ipairs(tabRects) do
      if x >= r.x and x < r.x + r.w then
        if x >= r.closeX then
          r.proc.dead = true
          reap()
        elseif r.proc == focused and isWin() then
          focus(nil) -- like Windows: clicking the app you're in minimises it
        else
          focus(r.proc)
        end
        return
      end
    end
  end

  local function desktopClick(x, y, button)
    if isPhone() and phoneSearch and ui.hit(phoneSearch, x, y) then menuFilter = ""; openMenu(); return end
    for _, c in ipairs(statusChips) do
      if ui.hit(c, x, y) then wm.openApp(c.app); return end
    end
    if button == 2 then
      for _, t in ipairs(desktopTiles) do
        if ui.hit(t, x, y) then openTileMenu(t.app, x, y); return end
      end
      openDeskMenu(x, y)
      return
    end
    if desktopNav then
      if ui.hit(desktopNav.prev, x, y) then desktopPage = math.max(1, desktopPage - 1); wm.redraw(); return end
      if ui.hit(desktopNav.next, x, y) then desktopPage = math.min(desktopPages, desktopPage + 1); wm.redraw(); return end
    end
    for _, t in ipairs(desktopTiles) do
      if ui.hit(t, x, y) then wm.openApp(t.app.id); return end
    end
  end

  local function broadcast(ev)
    local list = {}
    for _, s in ipairs(services) do list[#list + 1] = s end
    for _, p in ipairs(procs) do list[#list + 1] = p end
    for _, p in ipairs(list) do resume(p, ev) end
  end

  -- Main loop ----------------------------------------------------------------

  function wm.run(opts)
    opts = opts or {}
    native.setBackgroundColor(theme.bg)
    native.clear()
    clockTimer = os.startTimer(1)
    for _, s in ipairs(opts.services or {}) do wm.service(s.title, s.path) end
    if opts.lockFn then wm.lock(opts.lockFn) else wm.redraw() end
    native.flush(true)
    local lastInput = os.clock()

    while running do
      local ev = table.pack(os.pullEventRaw())
      local e = ev[1]
      if INPUT[e] then lastInput = os.clock() end
      -- lock by itself after a while with nobody using it (Settings > Auto-lock)
      if e == "timer" and ev[2] == clockTimer and not locker and opts.autoLock then
        local mins = opts.autoLock()
        if mins and mins > 0 and os.clock() - lastInput >= mins * 60 then
          lastInput = os.clock()
          hollow.lockScreen()
        end
      end

      if locker then
        if INPUT[e] then
          resume(locker, ev)
        elseif e == "timer" and ev[2] == clockTimer then
          clockTimer = os.startTimer(1)
        elseif e == "timer" and ev[2] == toastTimer then
          toast, toastTimer = nil, nil
        elseif e ~= "hollow_redraw" then
          resume(locker, ev)
          broadcast(ev)
        end

      elseif e == "mouse_click" or e == "mouse_up" or e == "mouse_drag" or e == "mouse_scroll" then
        local x, y = ev[3], ev[4]
        if menu and not (isPhone() and (y == 1 or y == H)) then
          if e == "mouse_click" then menuClick(x, y) end
        elseif isPhone() and (y == 1 or y == H) then
          if e == "mouse_click" then
            if y == 1 then
              if toast then toast, toastTimer = nil, nil end
              if menu and menu.quick then closeMenu() else menu = nil; openQuick() end
            elseif ui.hit(navBtns.back or {}, x, y) then
              -- back: close what's open, or the app you're in (and go to the one before)
              if menu then closeMenu()
              elseif focused then focused.dead = true; reap() end
            elseif ui.hit(navBtns.home or {}, x, y) then menu = nil; focus(nil)
            elseif ui.hit(navBtns.recent or {}, x, y) then
              if menu and menu.recents then closeMenu() else menu = nil; openRecents() end
            end
          end
        elseif toast and toastRect and e == "mouse_click" and ui.hit(toastRect, x, y) then
          -- a click on the pop-up closes it; anywhere but its x opens Alerts
          local closeX = x >= toastRect.x + toastRect.w - 3 and y == toastRect.y
          toast, toastTimer, toastRect = nil, nil, nil
          wm.redraw()
          if not closeX then
            local found = false
            for _, p in ipairs(procs) do if p.title == "Alerts" then focus(p); found = true end end
            if not found then wm.openApp("alerts") end
          end
        elseif y == BY() then
          if e == "mouse_click" then barClick(x) end
        elseif focused and isWin() and e == "mouse_click" and y == APPY() and x >= W - 6 and titleButtons(focused) then
          if x >= W - 2 then focused.dead = true; reap()  -- x: close
          elseif x <= W - 4 then focus(nil) end          -- _: minimise to the desktop
        elseif focused then
          resume(focused, { e, ev[2], x, y - APPY() + 1, n = 4 })
        elseif e == "mouse_click" then
          desktopClick(x, y, ev[2])
        elseif e == "mouse_scroll" and desktopPages > 1 then
          desktopPage = math.max(1, math.min(desktopPages, desktopPage + ev[2]))
          wm.redraw()
        end

      elseif (e == "key" or e == "key_up") and (ev[2] == keys.leftAlt or ev[2] == keys.rightAlt) then
        altHeld = (e == "key")
        if focused then resume(focused, ev) end

      elseif e == "key" and ev[2] == keys.f2 and not locker then
        pendingShot = true

      elseif e == "key" and ev[2] == keys.tab and altHeld and #procs > 0 then
        -- Alt+Tab: the next open app (and round to the first)
        local nxt = 1
        for i, p in ipairs(procs) do if p == focused then nxt = i % #procs + 1 end end
        menu = nil
        focus(procs[nxt])

      elseif e == "char" or e == "key" or e == "key_up" or e == "paste" or e == "terminate" then
        if menu and (menu.quick or menu.tile or menu.widgets) then
          if e == "key" or e == "char" then closeMenu() end
        elseif menu then
          -- type to search the apps; Enter opens the first match
          if e == "char" then menuFilter = menuFilter .. ev[2]; openMenu()
          elseif e == "key" and ev[2] == keys.backspace then
            if menuFilter == "" then closeMenu() else menuFilter = menuFilter:sub(1, -2); openMenu() end
          elseif e == "key" and (ev[2] == keys.enter or ev[2] == keys.numPadEnter) then
            local first
            for _, it in ipairs(menu.items) do if it.app or (it.action and not it.inert and not it.search) then first = it; break end end
            closeMenu()
            if first and first.app then wm.openApp(first.app.id) elseif first then doAction(first.action, first) end
          elseif e == "key" and (ev[2] == keys.tab or ev[2] == keys.delete or ev[2] == keys.up or ev[2] == keys.down
              or ev[2] == keys.left or ev[2] == keys.right or ev[2] == keys.home) then
            closeMenu()
          end
        elseif focused then
          resume(focused, ev)
        end

      elseif e == "timer" and ev[2] == clockTimer then
        clockTimer = os.startTimer(1)
        if not focused and not menu then wm.redraw() else drawBar() end
        restoreCursor()

      elseif e == "timer" and ev[2] == toastTimer then
        toast, toastTimer, toastRect = nil, nil, nil
        if isWin() or isPhone() then wm.redraw() else drawBar() end
        restoreCursor()

      elseif e == "hollow_wallpaper" then
        loadWallpaper()
        wm.redraw()

      elseif e == "hollow_restyle" then
        -- new colour scheme: the screen, apps and monitors all draw again
        theme.apply(native)
        for _, p in ipairs(procs) do
          theme.apply(p.win) -- each window keeps its own copy of the colours
          p.win.setBackgroundColour(theme.bg); p.win.clear()
          resume(p, { "term_resize", n = 1 })
        end
        for _, sv in ipairs(services) do if sv.win then theme.apply(sv.win) end end
        if locker then theme.apply(locker.win) end
        wm.redraw()

      elseif e == "hollow_layout" then
        -- Settings changed the layout: move every app window and draw it all again
        for _, p in ipairs(procs) do
          p.win.reposition(1, APPY(), W, APPH())
          p.win.hollowControls = isWin()
          resume(p, { "term_resize", n = 1 })
        end
        menu = nil
        wm.redraw()

      elseif e == "hollow_redraw" then
        wm.redraw()

      else
        broadcast(ev)
      end

      reap()
      if toast and (isWin() or isPhone()) and not menu then drawToast() end
      restoreCursor()
      native.flush()
      if pendingShot and not menu then pendingShot = false; screenshot() end
    end
  end

  return wm
end
]] },
  { path = "hollow/services/announce.lua", data = [[
-- HollowOS service: base announcements.
-- hollow.announce(text) plays the PA chime on every speaker, puts a banner across every monitor
-- board, posts it in Minecraft chat (with an Advanced Peripherals Chat Box), pops it up on this
-- computer, and sends it to your other HollowOS computers (same network code).
-- It also announces things by itself: an incoming wormhole, a lockdown and its end, a meltdown
-- warning and a colony raid. Each can be turned off in the Announce app.

local cfg = hollow.config
cfg.announce = cfg.announce or {}
local ac = cfg.announce
if ac.speakers == nil then ac.speakers = true end
if ac.screens == nil then ac.screens = true end
if ac.chat == nil then ac.chat = true end
if ac.network == nil then ac.network = true end
ac.auto = ac.auto or {}
for _, k in ipairs({ "incoming", "lockdown", "meltdown", "raid" }) do
  if ac.auto[k] == nil then ac.auto[k] = true end
end

local an = { history = {} }
-- the automatic announcements, in plain words (the Announce app lists them)
an.AUTO = {
  { id = "incoming", label = "Incoming wormhole", text = "Unscheduled offworld activation" },
  { id = "lockdown", label = "Lockdown and all clear", text = "Security lockdown in effect" },
  { id = "meltdown", label = "Meltdown warning", text = "Warning: fission reactor meltdown imminent. Evacuate the reactor area." },
  { id = "raid", label = "Colony raid", text = "Colony under attack" },
}
local AUTOTEXT = {}
for _, a in ipairs(an.AUTO) do AUTOTEXT[a.id] = a.text end

local function colourFor(text)
  local t = text:lower()
  if t:find("clear") or t:find("lifted") then return colors.green end
  if t:find("warning") or t:find("lockdown") or t:find("attack") or t:find("offworld") or t:find("evacuate") then return colors.red end
  return colors.purple
end

-- opts: { remote = true (it came from another computer: don't send it on), from = label }
function hollow.announce(text, opts)
  opts = opts or {}
  text = tostring(text or ""):gsub("%s+", " ")
  if text == "" then return false end
  table.insert(an.history, 1, { text = text, time = textutils.formatTime(os.time(), false), from = opts.from })
  while #an.history > 30 do table.remove(an.history) end
  if ac.speakers and hollow.sounds and hollow.sounds.pa then hollow.sounds.pa() end
  if ac.screens and hollow.monitorBoards and hollow.monitorBoards.banner then
    hollow.monitorBoards.banner(text, 12, colourFor(text))
  end
  hollow.notify((opts.from and (opts.from .. ": ") or "Announcement: ") .. text, 8)
  if not opts.remote then
    if ac.chat and hollow.chatbox and hollow.chatbox.broadcast then hollow.chatbox.broadcast(text) end
    if ac.network and hollow.net and hollow.net.announce then pcall(hollow.net.announce, text) end
  end
  os.queueEvent("hollow_announce")
  return true
end
hollow.announcements = an

local function auto(id, text)
  if ac.auto[id] then hollow.announce(text or AUTOTEXT[id]) end
end

while true do
  local e, a, b = os.pullEvent()
  if e == "hollow_sgc_incoming" then auto("incoming")
  elseif e == "hollow_fission_danger" then auto("meltdown")
  elseif e == "hollow_colony_raid" then auto("raid")
  elseif e == "hollow_log" and type(a) == "string" then
    if a:find("^LOCKDOWN") then auto("lockdown", "Security lockdown in effect. " .. a:gsub("^LOCKDOWN:%s*", ""))
    elseif a:find("^Lockdown lifted") then auto("lockdown", "All clear: the lockdown has been lifted")
    end
  end
end
]] },
  { path = "hollow/services/automation.lua", data = [[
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
]] },
  { path = "hollow/services/calendar.lua", data = [[
-- HollowOS service: Calendar reminders. Events happen on a Minecraft day at a Minecraft time; this
-- pops up (and chimes) when one starts, and a little before if asked. Repeating events come back.
local cfg = hollow.config
cfg.calendar = cfg.calendar or {}
local cal = cfg.calendar
cal.events = cal.events or {}

local C = {}
hollow.calendar = C

-- "hh:mm" (24h) -> Minecraft hours (0-24)
function C.parseTime(s)
  local h, m = tostring(s or ""):match("^(%d%d?):(%d%d)$")
  if not h then h = tostring(s or ""):match("^(%d%d?)$"); m = "0" end
  h, m = tonumber(h), tonumber(m)
  if not h or h > 23 or m > 59 then return nil end
  return h + m / 60
end

-- the next time an event happens, as an absolute "day + hours/24", or nil if it's over
local function nextAt(e, nowAbs)
  local at = e.day + e.time / 24
  if e["repeat"] == "daily" then
    while at < nowAbs - 0.0001 do at = at + 1 end
  elseif e["repeat"] == "weekly" then
    while at < nowAbs - 0.0001 do at = at + 7 end
  end
  return at
end
local function now() return os.day() + os.time() / 24 end
C.nextAt = function(e) return nextAt(e, now()) end
C.now = now

function C.add(e)
  e.id = tostring(os.epoch("utc"))
  cal.events[#cal.events + 1] = e
  hollow.saveConfig()
  os.queueEvent("hollow_calendar")
end
function C.remove(id)
  for i = #cal.events, 1, -1 do if cal.events[i].id == id then table.remove(cal.events, i) end end
  hollow.saveConfig()
  os.queueEvent("hollow_calendar")
end

-- upcoming events, soonest first: { e = event, at = absolute day }
function C.upcoming(limit)
  local out, t = {}, now()
  for _, e in ipairs(cal.events) do
    local at = nextAt(e, t)
    if at >= t - 0.0001 then out[#out + 1] = { e = e, at = at } end
  end
  table.sort(out, function(a, b) return a.at < b.at end)
  while limit and #out > limit do table.remove(out) end
  return out
end

-- tidy: one-off events more than a day past are removed
local function tidy()
  local t, changed = now(), false
  for i = #cal.events, 1, -1 do
    local e = cal.events[i]
    if (e["repeat"] or "none") == "none" and e.day + e.time / 24 < t - 1 then table.remove(cal.events, i); changed = true end
  end
  if changed then hollow.saveConfig() end
end

local fired = {} -- "id@at" -> true
local function check()
  local t = now()
  for _, e in ipairs(cal.events) do
    local at = nextAt(e, t - 0.01)
    local key = e.id .. "@" .. string.format("%.3f", at)
    -- Minecraft time moves ~72x real time: an hour of game time is 50 real seconds
    if t >= at and t - at < 0.02 and not fired[key] then
      fired[key] = true
      hollow.notify("Now: " .. e.title, 8)
      if hollow.sounds then pcall(hollow.sounds.chime) end
    end
    if (e.warn or 0) > 0 then
      local wkey = key .. "w"
      local wat = at - e.warn / 24
      if t >= wat and t < at and not fired[wkey] then
        fired[wkey] = true
        hollow.notify("In " .. e.warn .. " hour" .. (e.warn == 1 and "" or "s") .. ": " .. e.title, 6)
      end
    end
  end
end

tidy()
local timer = os.startTimer(2)
while true do
  local ev, a = os.pullEvent()
  if ev == "timer" and a == timer then
    pcall(check)
    timer = os.startTimer(2)
  end
end
]] },
  { path = "hollow/services/cameras.lua", data = [[
-- HollowOS service: Hollow Cameras.
-- Finds every camera connected to this computer (peripheral type "hollow_camera": anything with
-- getFrame and getEntities), raises motion alerts, and lets other HollowOS computers with the same
-- share code (a pocket, another base computer) watch and turn these cameras over rednet.
--
-- The camera's Lua methods: getFrame(w, h) -> rows of blit colours, getEntities(), getInfo(),
-- getName() / setName(name), getRotation() -> yaw, pitch, zoom, setRotation(yaw, pitch), setZoom(z),
-- getFacing(), getId(). Event: camera_motion (peripheral, camera name, kind, entity name, distance).
--
-- Camera Screens (peripheral type "hollow_camera_screen": anything with setCamera) show a camera's
-- real in-game picture, drawn by the mod on the player's game. HollowOS only chooses what they
-- show: setCamera(cameraId or nil), getCamera() -> cameraId, getName() / setName(name).

local PROTOCOL = "hollow_cam"
local LIST_EVERY = 30   -- seconds between asking the network which cameras it has
local FORGET = 95       -- seconds before a computer that stopped answering is dropped
local WAIT = 2          -- seconds to wait for another computer to answer

local cfg = hollow.config
cfg.cameras = cfg.cameras or {}
local cc = cfg.cameras
-- players alert; mobs are only logged (like the radar)
if cc.alerts == nil then cc.alerts = { player = true } end
if cc.sharp == nil then cc.sharp = true end

local cams = { list = {}, screens = {}, remote = {}, log = {}, updated = nil }
hollow.cameras = cams

local KINDS = { player = "Player", hostile = "Hostile mob", passive = "Animal", item = "Item" }
cams.KINDS = KINDS
-- what a computer on the network may ask a camera to do
local ALLOWED = { getFrame = true, getEntities = true, getInfo = true, getRotation = true, getName = true,
  setRotation = true, setZoom = true, setName = true, getFacing = true, getId = true,
  setCamera = true, getCamera = true }

local function has(methods, m) for _, x in ipairs(methods) do if x == m then return true end end end
local function code() return cfg.share and cfg.share.code end
function cams.networkReady() return code() ~= nil and code() ~= "" end

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
  return rednet.isOpen()
end

local function send(to, msg)
  if not cams.networkReady() or not openModems() then return false end
  msg.code, msg.from = code(), os.getComputerID()
  if to then rednet.send(to, msg, PROTOCOL) else rednet.broadcast(msg, PROTOCOL) end
  return true
end

local function find()
  local out, screens = {}, {}
  for _, n in ipairs(peripheral.getNames()) do
    local m = peripheral.getMethods(n) or {}
    if has(m, "getFrame") and has(m, "getEntities") then
      local ok, info = pcall(peripheral.call, n, "getInfo")
      info = (ok and type(info) == "table") and info or {}
      if info.id == nil and has(m, "getId") then
        local ok2, id = pcall(peripheral.call, n, "getId")
        if ok2 then info.id = id end
      end
      out[#out + 1] = { name = n, label = tostring(info.name or n), info = info }
    elseif has(m, "setCamera") then
      local ok, nm = pcall(peripheral.call, n, "getName")
      local ok2, showing = pcall(peripheral.call, n, "getCamera")
      screens[#screens + 1] = { name = n, label = tostring(ok and nm or n), showing = ok2 and showing or nil }
    end
  end
  table.sort(out, function(a, b) return a.label:lower() < b.label:lower() end)
  table.sort(screens, function(a, b) return a.label:lower() < b.label:lower() end)
  return out, screens
end

local function brief()
  local t = {}
  for _, c in ipairs(cams.list) do t[#t + 1] = { name = c.name, label = c.label, info = c.info } end
  local sc = {}
  for _, c in ipairs(cams.screens) do sc[#sc + 1] = { name = c.name, label = c.label, showing = c.showing } end
  return t, sc
end

function cams.refresh()
  cams.list, cams.screens = find()
  cams.updated = os.clock()
  os.queueEvent("hollow_cameras")
end

-- Every camera this computer can watch: its own, then the network's.
-- Each: { key, name, label, src (computer id, nil for here), from (computer label), info }
function cams.all()
  local out = {}
  for _, c in ipairs(cams.list) do
    out[#out + 1] = { key = "here/" .. c.name, name = c.name, label = c.label, info = c.info }
  end
  local ids = {}
  for id in pairs(cams.remote) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local r = cams.remote[id]
    for _, c in ipairs(r.cams or {}) do
      out[#out + 1] = { key = id .. "/" .. c.name, name = c.name, label = c.label, src = id, from = r.label, info = c.info }
    end
  end
  return out
end

-- Every Camera Screen: here, then the network's. Each: { key, name, label, src, from, showing }
function cams.allScreens()
  local out = {}
  for _, c in ipairs(cams.screens) do out[#out + 1] = { key = "here/" .. c.name, name = c.name, label = c.label, showing = c.showing } end
  local ids = {}
  for id in pairs(cams.remote) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local r = cams.remote[id]
    for _, c in ipairs(r.screens or {}) do
      out[#out + 1] = { key = id .. "/" .. c.name, name = c.name, label = c.label, src = id, from = r.label, showing = c.showing }
    end
  end
  return out
end

-- A camera's id for Camera Screens (the mod's id, or nil if this camera doesn't have one)
function cams.idOf(cam)
  if cam.info and cam.info.id ~= nil then return cam.info.id end
  local ok, id = cams.call(cam, "getId")
  if ok and id ~= nil then cam.info = cam.info or {}; cam.info.id = id; return id end
end

-- Shows a camera (or nothing, cam = nil) on a Camera Screen
function cams.show(screen, cam)
  local id = nil
  if cam then
    id = cams.idOf(cam)
    if id == nil then return false, "this camera has no id (update the Hollow Cameras mod)" end
  end
  local ok, err = cams.call(screen, "setCamera", id)
  if ok then
    screen.showing = id
    if not screen.src then cams.refresh() end
  end
  return ok, err
end

-- Calls a camera's method, here or on another computer. Returns ok, result...
-- For another computer this waits up to WAIT seconds; any other events that arrive meanwhile are
-- put back in the queue, so clicks and timers aren't lost.
local nextId = 0
function cams.call(cam, method, ...)
  if not cam.src then
    return pcall(peripheral.call, cam.name, method, ...)
  end
  nextId = nextId + 1
  local myId = nextId
  if not send(cam.src, { op = "call?", name = cam.name, method = method, args = table.pack(...), id = myId }) then
    return false, "Set the same share code (Network) on both computers to watch cameras over the network"
  end
  local timer = os.startTimer(WAIT)
  local held = {}
  local result
  while true do
    local ev = table.pack(os.pullEventRaw())
    if ev[1] == "rednet_message" and ev[4] == PROTOCOL and type(ev[3]) == "table" and ev[3].op == "call"
      and ev[3].id == myId and ev[2] == cam.src then
      local m = ev[3]
      result = { m.ok, table.unpack(m.result or {}, 1, m.result and m.result.n or 0) }
      result.n = 1 + (m.result and m.result.n or 0)
      break
    elseif ev[1] == "timer" and ev[2] == timer then
      result = { false, "no answer from " .. ((cams.remote[cam.src] or {}).label or ("computer " .. cam.src)), n = 2 }
      break
    elseif ev[1] == "terminate" then
      held[#held + 1] = ev
      result = { false, "stopped", n = 2 }
      break
    else
      held[#held + 1] = ev
    end
  end
  os.cancelTimer(timer)
  for _, ev in ipairs(held) do os.queueEvent(table.unpack(ev, 1, ev.n)) end
  return table.unpack(result, 1, result.n)
end

-- Turns a camera by yaw/pitch degrees and changes zoom by a factor. Returns the new yaw, pitch, zoom.
function cams.turn(cam, dyaw, dpitch, zoomBy)
  local ok, yaw, pitch, zoom = cams.call(cam, "getRotation")
  if not ok then return nil, yaw end
  yaw, pitch, zoom = tonumber(yaw) or 0, tonumber(pitch) or 0, tonumber(zoom) or 1
  if (dyaw or 0) ~= 0 or (dpitch or 0) ~= 0 then
    local ok2, y2, p2 = cams.call(cam, "setRotation", yaw + (dyaw or 0), pitch + (dpitch or 0))
    if ok2 then yaw, pitch = tonumber(y2) or yaw + (dyaw or 0), tonumber(p2) or pitch + (dpitch or 0) end
  end
  if zoomBy and zoomBy ~= 1 then
    local ok3, z2 = cams.call(cam, "setZoom", math.max(1, math.min(4, zoom * zoomBy)))
    if ok3 then zoom = tonumber(z2) or zoom end
  end
  return yaw, pitch, zoom
end

local function trusted(name)
  if not name then return false end
  if cfg.user and cfg.user:lower() == tostring(name):lower() then return true end
  for _, t in ipairs((cfg.intruders and cfg.intruders.trusted) or {}) do
    if t:lower() == tostring(name):lower() then return true end
  end
  return false
end
cams.trusted = trusted

local function alert(text, bad)
  hollow.notify(text, 6)
  if hollow.security then pcall(hollow.security.addLog, text, bad and "alert" or "info") end
end

local function onMotion(per, camName, kind, who, distance)
  kind = tostring(kind or "")
  local entry = { at = os.clock(), time = textutils.formatTime(os.time(), false), day = os.day(), camera = tostring(camName or per),
    kind = kind, who = tostring(who or "?"), dist = tonumber(distance) and math.floor(tonumber(distance)) or nil }
  table.insert(cams.log, 1, entry)
  while #cams.log > 80 do table.remove(cams.log) end
  os.queueEvent("hollow_cameras")
  local friend = kind == "player" and trusted(who)
  if cc.alerts[kind] and not friend then
    local text = "Camera " .. entry.camera .. ": " .. entry.who .. (KINDS[kind] and kind ~= "player" and (" (" .. KINDS[kind] .. ")") or "")
      .. (entry.dist and (", " .. entry.dist .. " m") or "")
    alert(text, kind == "player" or kind == "hostile")
    -- tell the pocket and the other computers too
    send(nil, { op = "motion", text = text, camera = entry.camera, kind = kind, who = entry.who, dist = entry.dist })
    if kind == "player" and cc.lockdown and hollow.security and not hollow.security.locked then
      pcall(hollow.security.lock, "Camera " .. entry.camera .. ": " .. entry.who)
    end
  end
end

local function onMessage(from, m)
  if type(m) ~= "table" or not cams.networkReady() or m.code ~= code() then return end
  if m.op == "list?" then
    local cl, sc = brief()
    send(from, { op = "list", label = os.getComputerLabel() or ("Computer #" .. os.getComputerID()), cams = cl, screens = sc })
  elseif m.op == "list" then
    local sc = type(m.screens) == "table" and m.screens or {}
    if (type(m.cams) == "table" and #m.cams > 0) or #sc > 0 then
      cams.remote[from] = { label = tostring(m.label or ("Computer #" .. from)), cams = type(m.cams) == "table" and m.cams or {}, screens = sc, seen = os.clock() }
    else
      cams.remote[from] = nil
    end
    os.queueEvent("hollow_cameras")
  elseif m.op == "call?" then
    if (m.id or 0) == 0 then return end
    local ok, res
    if not ALLOWED[m.method] then ok, res = false, { "not allowed", n = 1 }
    else
      local here = false
      for _, c in ipairs(cams.list) do if c.name == m.name then here = true end end
      for _, c in ipairs(cams.screens) do if c.name == m.name then here = true end end
      if not here then ok, res = false, { "no such camera", n = 1 }
      else
        local args = type(m.args) == "table" and m.args or { n = 0 }
        local r = table.pack(pcall(peripheral.call, m.name, m.method, table.unpack(args, 1, args.n or #args)))
        ok, res = r[1], { n = r.n - 1 }
        for i = 2, r.n do res[i - 1] = r[i] end
      end
    end
    send(from, { op = "call", id = m.id, ok = ok, result = res })
    if m.method == "setName" or m.method == "setCamera" then cams.refresh(); cams.ask() end
  elseif m.op == "motion" then
    local text = tostring(m.text or "Camera: motion")
    table.insert(cams.log, 1, { at = os.clock(), time = textutils.formatTime(os.time(), false), day = os.day(), camera = tostring(m.camera or "?"),
      kind = tostring(m.kind or ""), who = tostring(m.who or "?"), dist = tonumber(m.dist), from = (cams.remote[from] or {}).label })
    while #cams.log > 80 do table.remove(cams.log) end
    if cc.alerts[m.kind] then hollow.notify(text, 6) end
    os.queueEvent("hollow_cameras")
  end
end

function cams.ask()
  local cl, sc = brief()
  if #cl > 0 or #sc > 0 then send(nil, { op = "list", label = os.getComputerLabel() or ("Computer #" .. os.getComputerID()), cams = cl, screens = sc }) end
  send(nil, { op = "list?" })
end

cams.refresh()
openModems()
cams.ask()
local timer = os.startTimer(LIST_EVERY)
local infoTimer = os.startTimer(10)
while true do
  local e, a, b, c, d, f = os.pullEvent()
  if e == "camera_motion" then pcall(onMotion, a, b, c, d, f)
  elseif e == "rednet_message" and c == PROTOCOL then pcall(onMessage, a, b)
  elseif e == "peripheral" or e == "peripheral_detach" then
    local before = #cams.list + #cams.screens
    cams.refresh()
    if #cams.list + #cams.screens ~= before then openModems(); cams.ask() end
  elseif e == "timer" and a == timer then
    local now = os.clock()
    for id, r in pairs(cams.remote) do if now - r.seen > FORGET then cams.remote[id] = nil end end
    cams.ask()
    timer = os.startTimer(LIST_EVERY)
  elseif e == "timer" and a == infoTimer then
    pcall(cams.refresh)
    infoTimer = os.startTimer(10)
  end
end
]] },
  { path = "hollow/services/chatbox.lua", data = [[
-- HollowOS service: in-game chat, through an Advanced Peripherals Chat Box.
--
-- Commands: trusted players (you, and the Trusted list in Security) type "!help" in Minecraft
-- chat, or "$help" to keep the command hidden from everyone else. Replies go only to the player
-- who asked. Anyone else's commands are ignored (and logged).
-- Alerts: red alerts (lockdowns, meltdowns, raids, intruders...) go privately to every trusted
-- player who has turned them on with "!alerts on" (the owner gets them by default).
-- Announcements (hollow.announce) go to everyone in chat.

local cfg = hollow.config
cfg.chat = cfg.chat or {}
local cc = cfg.chat
cc.prefix = cc.prefix or "!"
cc.subs = cc.subs or {}            -- [player] = true/false: wants red alerts in chat
if cc.enabled == nil then cc.enabled = true end

local cb = { box = nil, lastError = nil, log = {} }
hollow.chatbox = cb

local NAME = "HollowOS"
local GAP = 1.1      -- seconds between messages (the Chat Box has a cooldown)

local function find()
  for _, n in ipairs(peripheral.getNames()) do
    local t = peripheral.getType(n)
    if t == "chatBox" or t == "chat_box" then return n end
  end
end

local function trusted(name)
  if not name then return false end
  name = tostring(name):lower()
  if cfg.user and cfg.user:lower() == name then return true end
  for _, t in ipairs((cfg.intruders and cfg.intruders.trusted) or {}) do
    if t:lower() == name then return true end
  end
  return false
end
cb.trusted = trusted
local function wantsAlerts(p)
  if cc.subs[p] ~= nil then return cc.subs[p] end
  return cfg.user ~= nil and cfg.user:lower() == p:lower()
end

-- outgoing messages wait their turn
local queue, timer = {}, nil
local function pump()
  if timer or #queue == 0 then return end
  cb.box = find()
  if not cb.box then queue = {}; return end
  local m = table.remove(queue, 1)
  local ok, res, err
  if m.to then
    ok, res, err = pcall(peripheral.call, cb.box, "sendMessageToPlayer", m.text, m.to, NAME, "[]", "&5")
  else
    ok, res, err = pcall(peripheral.call, cb.box, "sendMessage", m.text, NAME, "[]", "&5")
  end
  if not ok or res == nil then cb.lastError = tostring(not ok and res or err) else cb.lastError = nil end
  timer = os.startTimer(GAP)
end
local function say(to, text)
  if not cc.enabled then return end
  for line in (tostring(text) .. "\n"):gmatch("(.-)\n") do
    if line ~= "" then queue[#queue + 1] = { to = to, text = line:sub(1, 250) } end
  end
  while #queue > 30 do table.remove(queue, 1) end
  pump()
end
function cb.send(player, text) say(player, text) end
function cb.broadcast(text) say(nil, text) end
function cb.present() return find() ~= nil end

-- Status lines ---------------------------------------------------------------------------------
local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end
local function short(n)
  n = n or 0
  if n >= 1e12 then return string.format("%.1fT", n / 1e12) end
  if n >= 1e9 then return string.format("%.1fG", n / 1e9) end
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fk", n / 1e3) end
  return tostring(math.floor(n + 0.5))
end

local function gateLine()
  local sgc = hollow.sgc
  local s = sgc and sgc.state
  if not s then return "Gate: not connected" end
  local t = "Gate: " .. tostring(s.status or "?")
  if s.dialing then t = t .. " (" .. s.dialing .. ", " .. (s.locked or 0) .. " locked)" end
  if s.message then t = t .. " " .. s.message end
  return t .. ", iris " .. tostring(s.iris or "?"):lower()
end
local function powerLine()
  local pw = hollow.power
  if not pw or not pw.capacity or pw.capacity <= 0 then return nil end
  local t = "Power: " .. pct(pw.stored / pw.capacity) .. " (" .. short(pw.stored) .. " FE)"
  local eta, what = pw.eta and pw.eta()
  if eta then t = t .. ", " .. what .. " in " .. math.floor(eta / 60) .. " min" end
  return t
end
local function reactorLines()
  local out = {}
  local fr = hollow.fusion
  if fr and fr.name and not fr.err then
    out[#out + 1] = "Fusion: " .. (fr.ignited and "ignited" or "cold") .. ", " .. short(fr.production) .. " FE/t"
  end
  local fi = hollow.fission
  if fi and fi.name and (not fi.err or fi.level == "lost") then
    local st = fi.level == "danger" and "MELTDOWN IMMINENT" or (fi.level == "lost" and "LOST" or (fi.active and "active" or (fi.scrammed and "SCRAMMED" or "off")))
    out[#out + 1] = string.format("Fission: %s, %d K, damage %.1f%%, coolant %s", st, math.floor(fi.temp), fi.damage, pct(fi.coolant))
  end
  local tb = hollow.turbines
  if tb and #tb.list > 0 then out[#out + 1] = "Turbines: " .. #tb.list .. ", " .. short(tb.production) .. " FE/t" end
  return out
end
local function securityLine()
  local sec = hollow.security
  if not sec then return nil end
  return sec.locked and ("Security: LOCKDOWN (" .. tostring(sec.reason) .. ")") or "Security: secure"
end

-- Commands -------------------------------------------------------------------------------------
local HELP = {
  "status - everything at a glance",
  "gate | dial <name> | close | iris | abort",
  "power | reactors | scram",
  "lockdown [reason] | unlock",
  "find <item> - how many in storage",
  "trains - where the trains are",
  "announce <words> - to the whole base",
  "alerts on|off - red alerts here in chat",
}

local function matchName(list, word)
  word = word:lower()
  for _, n in ipairs(list) do if n:lower() == word then return n end end
  for _, n in ipairs(list) do if n:lower():find(word, 1, true) == 1 then return n end end
  for _, n in ipairs(list) do if n:lower():find(word, 1, true) then return n end end
end

local function run(player, line)
  local cmd, rest = line:match("^(%S+)%s*(.*)$")
  cmd = (cmd or ""):lower()
  local p = cc.prefix
  local function reply(t) say(player, t) end
  local function log(t, kind)
    table.insert(cb.log, 1, { time = textutils.formatTime(os.time(), false), player = player, text = line })
    while #cb.log > 40 do table.remove(cb.log) end
    if t and hollow.security then pcall(hollow.security.addLog, t, kind or "info") end
    os.queueEvent("hollow_chatbox")
  end
  if cmd == "help" or cmd == "" then
    reply("Commands (" .. p .. " or $ to hide them):")
    for _, l in ipairs(HELP) do reply(p .. l) end
    log()
  elseif cmd == "status" then
    local lines = { gateLine(), securityLine(), powerLine() }
    for _, l in ipairs(reactorLines()) do lines[#lines + 1] = l end
    local col = hollow.colony
    if col and col.name and not col.err then
      lines[#lines + 1] = "Colony " .. col.name .. ": " .. tostring(col.amount or "?") .. " citizens" .. ((col.underRaid or col.underAttack) and ", UNDER ATTACK" or "")
    end
    for _, l in ipairs(lines) do if l then reply(l) end end
    log()
  elseif cmd == "gate" then reply(gateLine()); log()
  elseif cmd == "dial" then
    local sgc = hollow.sgc
    if not (sgc and sgc.state) then reply("The gate isn't connected"); return end
    if hollow.security and hollow.security.locked then reply("Can't dial in a lockdown"); return end
    local name = rest ~= "" and matchName(sgc.names and sgc.names() or {}, rest)
    if not name then reply("No address called \"" .. rest .. "\". Try " .. p .. "dial Abydos"); return end
    sgc.send("dial", name)
    reply("Dialing " .. name)
    log(player .. " dialed " .. name .. " from chat")
  elseif cmd == "close" or cmd == "iris" or cmd == "abort" then
    local sgc = hollow.sgc
    if not (sgc and sgc.state) then reply("The gate isn't connected"); return end
    sgc.send(cmd)
    reply(cmd == "iris" and "Iris toggled" or (cmd == "close" and "Closing the wormhole" or "Dialing stopped"))
    log(player .. " sent \"" .. cmd .. "\" to the gate from chat")
  elseif cmd == "power" then reply(powerLine() or "No power storage connected"); log()
  elseif cmd == "reactors" then
    local l = reactorLines()
    if #l == 0 then reply("No reactors or turbines connected") end
    for _, x in ipairs(l) do reply(x) end
    log()
  elseif cmd == "scram" then
    local done = {}
    if hollow.fission and hollow.fission.active then hollow.fission.scram("chat, by " .. player); done[#done + 1] = "fission" end
    if hollow.fusion and hollow.fusion.injection and hollow.fusion.injection > 0 then hollow.fusion.scram("chat, by " .. player); done[#done + 1] = "fusion" end
    reply(#done > 0 and ("SCRAM: " .. table.concat(done, " and ")) or "Nothing was running")
    log()
  elseif cmd == "lockdown" then
    local sec = hollow.security
    if not sec then reply("Security isn't running"); return end
    if sec.locked then reply("Already locked down"); return end
    sec.lock((rest ~= "" and rest or "from chat") .. " (" .. player .. ")")
    reply("Lockdown on")
    log()
  elseif cmd == "unlock" then
    local sec = hollow.security
    if not (sec and sec.locked) then reply("There's no lockdown"); return end
    sec.unlock(player .. ", from chat")
    reply("Lockdown lifted")
    log()
  elseif cmd == "trains" then
    local cr = hollow.create
    if not cr or #cr.stations == 0 then reply("No train stations connected"); return end
    for _, st in ipairs(cr.stations) do
      local t = st.present and ("here: " .. (st.train or "a train")) or (st.imminent and ("arriving: " .. (st.train or "a train"))
        or (st.enroute and ("on its way: " .. (st.train or "a train")) or "empty"))
      reply(st.station .. ": " .. t)
    end
    log()
  elseif cmd == "find" then
    local rs = hollow.storage
    if not rs or not rs.name then reply("No storage connected"); return end
    if rest == "" then reply("Find what? " .. p .. "find iron"); return end
    local word, found = rest:lower(), 0
    for _, it in ipairs(rs.items) do
      if (it.label or it.name):lower():find(word, 1, true) or it.name:lower():find(word, 1, true) then
        reply((it.label or it.name) .. ": " .. it.amount)
        found = found + 1
        if found >= 5 then break end
      end
    end
    if found == 0 then reply("None in storage: " .. rest) end
    log()
  elseif cmd == "announce" then
    if rest == "" then reply("Announce what? " .. p .. "announce Dinner in the mess hall"); return end
    if hollow.announce then hollow.announce(rest .. " (" .. player .. ")") end
    log()
  elseif cmd == "alerts" then
    local on = rest:lower()
    if on == "on" or on == "off" then
      cc.subs[player] = on == "on"
      hollow.saveConfig()
      reply("Alerts in chat: " .. on)
    else
      reply("Alerts in chat are " .. (wantsAlerts(player) and "on" or "off") .. ". " .. p .. "alerts on or " .. p .. "alerts off")
    end
    log()
  else
    reply("Unknown command. " .. p .. "help lists them")
  end
end

local function onChat(player, message, hidden)
  if not cc.enabled or type(message) ~= "string" then return end
  local line
  if message:sub(1, #cc.prefix) == cc.prefix then line = message:sub(#cc.prefix + 1)
  elseif message:sub(1, 1) == "$" then line = message:sub(2) end
  if not line then return end
  if not trusted(player) then
    if hollow.security then pcall(hollow.security.addLog, "Chat command from " .. tostring(player) .. " (not trusted) ignored", "info") end
    return
  end
  run(player, line)
end

local lastAlert = {}
while true do
  local e, a, b, c, d = os.pullEvent()
  if e == "chat" then pcall(onChat, a, b, d)
  elseif e == "timer" and a == timer then timer = nil; pump()
  elseif e == "hollow_log" and b == "alert" and cc.enabled and find() then
    -- the same alert twice within a few seconds (a pop-up and its log entry) goes once
    if not (lastAlert.text == a and os.clock() - (lastAlert.t or 0) < 5) then
      lastAlert = { text = a, t = os.clock() }
      local sent = {}
      local people = { cfg.user }
      for _, t in ipairs((cfg.intruders and cfg.intruders.trusted) or {}) do people[#people + 1] = t end
      for _, p in ipairs(people) do
        if p and not sent[p:lower()] and wantsAlerts(p) then
          sent[p:lower()] = true
          say(p, "ALERT: " .. a)
        end
      end
    end
  end
end
]] },
  { path = "hollow/services/colony.lua", data = [[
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
]] },
  { path = "hollow/services/create.lua", data = [[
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
]] },
  { path = "hollow/services/discord.lua", data = [[
-- HollowOS service: posts alerts to a Discord channel through a webhook.
-- Everything important already goes through the security log (lockdowns, sensors, wormholes,
-- raids, SCRAMs, low power or stock, updates); this forwards those entries.

local cfg = hollow.config
cfg.discord = cfg.discord or {}
local dc = cfg.discord
dc.level = dc.level or "alerts"   -- "alerts" (red entries only) or "all"

local queue = {}
local dis = { lastError = nil, sent = 0 }
hollow.discord = dis

local COLOURS = { alert = 0xEF5B6B, ok = 0x5CCB8A, info = 0x8656F3 }

local function post(text, kind)
  if not http then return false, "The internet is turned off for computers on this server" end
  if not dc.url or not dc.url:match("^https://[%w%.]*discord%.com/api/webhooks/") and not dc.url:match("^https://[%w%.]*discordapp%.com/api/webhooks/") then
    return false, "No Discord webhook set"
  end
  local body = textutils.serializeJSON({
    username = "HollowOS",
    embeds = { {
      title = (kind == "alert" and "Alert" or (kind == "ok" and "All clear" or "Notice")),
      description = text,
      color = COLOURS[kind] or COLOURS.info,
      footer = { text = (os.getComputerLabel() or ("Computer #" .. os.getComputerID())) .. " - HollowOS " .. hollow.version },
    } },
  })
  local ok, res, err = pcall(http.post, dc.url, body, { ["Content-Type"] = "application/json" })
  if not ok then return false, tostring(res) end
  if not res then return false, tostring(err) end
  res.close()
  return true
end

-- For the Alerts app's Test button.
function dis.test()
  queue[#queue + 1] = { text = "HollowOS is connected to this channel.", kind = "ok", test = true }
  os.queueEvent("hollow_discord")
end

local timer = nil
local function pump()
  if timer or #queue == 0 then return end
  local item = table.remove(queue, 1)
  local ok, err = post(item.text, item.kind)
  if ok then
    dis.sent = dis.sent + 1
    dis.lastError = nil
    if item.test then hollow.notify("Discord: test message sent") end
  else
    dis.lastError = err
    if item.test then hollow.notify("Discord: " .. tostring(err), 5) end
  end
  os.queueEvent("hollow_discord_status")
  timer = os.startTimer(2) -- Discord allows about 30 messages a minute per webhook: stay well under
end

while true do
  local e, a, b = os.pullEvent()
  if e == "hollow_log" then
    local text, kind = a, b
    if dc.url and (kind == "alert" or dc.level == "all") then
      queue[#queue + 1] = { text = text, kind = kind }
      while #queue > 20 do table.remove(queue, 1) end
      pump()
    end
  elseif e == "hollow_discord" then
    pump()
  elseif e == "timer" and a == timer then
    timer = nil
    pump()
  end
end
]] },
  { path = "hollow/services/fission.lua", data = [[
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
]] },
  { path = "hollow/services/fusion.lua", data = [[
-- HollowOS service: watches a Mekanism Fusion Reactor through a Fusion Reactor Logic Adapter
-- (peripheral "fusionReactorLogicAdapter"; a Fusion Reactor Port also works).
-- Mekanism reports energy in joules; HollowOS shows FE (1 FE = 2.5 J, Mekanism's default).
-- Safety: if the casing gets too hot, the injection rate is set to 0 (SCRAM) so the reaction dies down.

local cfg = hollow.config
local POLL = 1
local J_PER_FE = 2.5

cfg.fusion = cfg.fusion or {}
local fc = cfg.fusion
if fc.autoScram == nil then fc.autoScram = true end
fc.scramAt = fc.scramAt or 90        -- % of the maximum casing temperature
fc.lowFuelAt = fc.lowFuelAt or 10    -- % fuel left before a warning

local fr = {
  name = nil, err = nil,
  formed = false, ignited = false, cooled = false,
  plasma = 0, case = 0, ignitionTemp = nil, maxPlasma = nil, maxCase = nil,
  production = 0, injection = 0, minInjection = 0,
  deuterium = 0, tritium = 0, fuel = 0, water = 0, steam = 0,  -- fill fractions 0..1
  hohlraum = false, scrammed = false, history = {},
}
hollow.fusion = fr

local function find()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "fusionReactorLogicAdapter" then return n end
  end
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "fusionReactorPort" then return n end
  end
end

local function call(m, ...)
  local ok, v = pcall(peripheral.call, fr.name, m, ...)
  if ok then return v end
  return nil
end

local function log(text, kind)
  if hollow.security then hollow.security.addLog(text, kind) end
end

-- Stops feeding fuel so the reaction dies down. Returns true if it worked.
function fr.scram(why)
  if not fr.name then return false end
  local ok = pcall(peripheral.call, fr.name, "setInjectionRate", 0)
  if ok then
    fr.injection = 0
    fr.scrammed = true
    log("FUSION SCRAM: " .. (why or "manual"), "alert")
    hollow.notify("Fusion SCRAM: " .. (why or "manual"), 5)
    os.queueEvent("hollow_fusion")
  end
  return ok
end

-- rate must be even, 0..98 (Mekanism's limits)
function fr.setInjection(rate)
  if not fr.name then return false, "No reactor" end
  rate = math.max(0, math.min(98, math.floor(rate / 2) * 2))
  local ok, err = pcall(peripheral.call, fr.name, "setInjectionRate", rate)
  if ok then
    fr.injection = rate
    if rate > 0 then fr.scrammed = false end
    os.queueEvent("hollow_fusion")
    return true
  end
  return false, tostring(err)
end

local warned = {}
local function warnOnce(key, cond, text, kind)
  if cond and not warned[key] then
    warned[key] = true
    hollow.notify(text, 4)
    log(text, kind or "info")
  elseif not cond then
    warned[key] = nil
  end
end

local function refresh()
  fr.name = find()
  if not fr.name then
    fr.err, fr.formed = "No Fusion Reactor Logic Adapter attached", false
    os.queueEvent("hollow_fusion")
    return
  end
  fr.formed = call("isFormed") ~= false
  if not fr.formed then
    fr.err = "The reactor isn't formed"
    os.queueEvent("hollow_fusion")
    return
  end
  fr.err = nil
  fr.water = call("getWaterFilledPercentage") or 0
  fr.cooled = fr.water > 0
  fr.plasma = call("getPlasmaTemperature") or 0
  fr.case = call("getCaseTemperature") or 0
  fr.ignitionTemp = call("getIgnitionTemperature", fr.cooled)
  fr.maxPlasma = call("getMaxPlasmaTemperature", fr.cooled)
  fr.maxCase = call("getMaxCasingTemperature", fr.cooled)
  fr.production = (tonumber(call("getProductionRate")) or 0) / J_PER_FE
  fr.injection = call("getInjectionRate") or 0
  fr.minInjection = call("getMinInjectionRate", fr.cooled) or 0
  fr.deuterium = call("getDeuteriumFilledPercentage") or 0
  fr.tritium = call("getTritiumFilledPercentage") or 0
  fr.fuel = call("getDTFuelFilledPercentage") or 0
  fr.steam = call("getSteamFilledPercentage") or 0
  local h = call("getHohlraum")
  fr.hohlraum = type(h) == "table" and (h.count or 0) > 0
  local wasIgnited = fr.ignited
  fr.ignited = fr.production > 0 or (fr.ignitionTemp and fr.plasma >= fr.ignitionTemp) or false

  -- production history for the graph (last 60 readings)
  table.insert(fr.history, fr.production)
  while #fr.history > 60 do table.remove(fr.history, 1) end

  if fr.ignited and not wasIgnited then log("Fusion reactor ignited", "ok") end
  if wasIgnited and not fr.ignited then log("Fusion reaction stopped", "info") end

  -- safety
  local caseFrac = (fr.maxCase and fr.maxCase > 0) and fr.case / fr.maxCase or 0
  if fc.autoScram and fr.injection > 0 and caseFrac * 100 >= fc.scramAt then
    fr.scram(string.format("casing at %d%% of max", math.floor(caseFrac * 100)))
  end
  warnOnce("hot", caseFrac >= 0.75, "Fusion casing hot: " .. math.floor(caseFrac * 100) .. "% of max", "alert")
  local fuelLow = fr.ignited and math.min(fr.deuterium, fr.tritium) * 100 < fc.lowFuelAt
  warnOnce("fuel", fuelLow, "Fusion fuel low", "info")
  warnOnce("steam", fr.cooled and fr.steam > 0.95, "Fusion steam tank full: steam isn't being taken out", "info")
  os.queueEvent("hollow_fusion")
end

refresh()
local timer = os.startTimer(POLL)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    refresh()
    timer = os.startTimer(POLL)
  elseif e == "peripheral" or e == "peripheral_detach" then
    refresh()
  end
end
]] },
  { path = "hollow/services/map.lua", data = [[
-- HollowOS service: everything the Map shows.
--   me        this computer's position: from GPS (gps.locate) or set by hand in the Map app
--   players   from an Advanced Peripherals Player Detector (playerDetector), if one is attached
--   beacons   other HollowOS computers sharing their position over rednet ("hollow_map")
--   waypoints saved places (in the config)

local cfg = hollow.config
local PROTOCOL = "hollow_map"
local PLAYERS_EVERY = 2
local GPS_EVERY = 60
local BEACON_EVERY = 10
local BEACON_TTL = 45

cfg.map = cfg.map or {}
local mc = cfg.map
mc.waypoints = mc.waypoints or {}   -- { { name, x, y, z, dim, colour } }
mc.dim = mc.dim or "minecraft:overworld"
if mc.share == nil then mc.share = true end

local map = {
  me = mc.home and { x = mc.home.x, y = mc.home.y, z = mc.home.z, source = "set" } or nil,
  players = {},  -- name -> { x, y, z, dim, health }
  beacons = {},  -- id -> { label, x, y, z, dim, seen, pocket }
  detector = nil,
}
hollow.map = map

local function changed() os.queueEvent("hollow_map") end

-- Short dimension names for lists.
function map.dimName(d)
  d = tostring(d or "?")
  local n = d:match(":(.+)$") or d
  n = n:gsub("_", " ")
  return n
end

-- Distance and compass direction from this computer.
function map.bearing(x, z)
  if not map.me then return nil end
  local dx, dz = x - map.me.x, z - map.me.z
  local dist = math.floor(math.sqrt(dx * dx + dz * dz) + 0.5)
  if dist < 2 then return dist, "here" end
  local ang = math.deg(math.atan2(dx, -dz)) % 360 -- 0 = north (-z), 90 = east (+x)
  local dirs = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
  return dist, dirs[math.floor((ang + 22.5) / 45) % 8 + 1]
end

function map.setHome(x, y, z, dim)
  mc.home = { x = x, y = y, z = z }
  if dim then mc.dim = dim end
  map.me = { x = x, y = y, z = z, source = "set" }
  hollow.saveConfig()
  changed()
end

function map.clearHome()
  mc.home = nil
  map.me = nil
  hollow.saveConfig()
  os.queueEvent("hollow_map_gps")
end

function map.addWaypoint(w)
  table.insert(mc.waypoints, w)
  hollow.saveConfig()
  changed()
end

function map.removeWaypoint(i)
  table.remove(mc.waypoints, i)
  hollow.saveConfig()
  changed()
end

-- Every marker to draw, in this dimension or all: { kind, name, x, y, z, dim, colour, info }
function map.markers()
  local list = {}
  if map.me then
    list[#list + 1] = { kind = "me", name = os.getComputerLabel() or "This computer", x = map.me.x, y = map.me.y,
      z = map.me.z, dim = mc.dim }
  end
  for _, w in ipairs(mc.waypoints) do
    list[#list + 1] = { kind = "waypoint", name = w.name, x = w.x, y = w.y, z = w.z, dim = w.dim or mc.dim, colour = w.colour }
  end
  for name, p in pairs(map.players) do
    list[#list + 1] = { kind = "player", name = name, x = p.x, y = p.y, z = p.z, dim = p.dim, health = p.health }
  end
  for id, b in pairs(map.beacons) do
    list[#list + 1] = { kind = b.pocket and "pocket" or "computer", name = b.label or ("#" .. id), x = b.x, y = b.y,
      z = b.z, dim = b.dim }
  end
  return list
end

-- Position sources -----------------------------------------------------------------

local function locate()
  if mc.home then return end
  if not gps then return end
  local x, y, z = gps.locate(2)
  if x then
    local was = map.me
    map.me = { x = math.floor(x), y = math.floor(y), z = math.floor(z), source = "gps" }
    if not was or was.x ~= map.me.x or was.z ~= map.me.z then changed() end
  end
end

local function pollPlayers()
  local det
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "playerDetector" then det = peripheral.wrap(n); map.detector = n; break end
  end
  if not det then
    if map.detector then map.detector = nil; map.players = {}; changed() end
    return
  end
  local ok, names = pcall(det.getOnlinePlayers)
  if not ok or type(names) ~= "table" then return end
  local now = {}
  for _, name in ipairs(names) do
    local ok2, p = pcall(det.getPlayerPos, name)
    if ok2 and type(p) == "table" and p.x then
      now[name] = { x = math.floor(p.x), y = math.floor(p.y or 0), z = math.floor(p.z), dim = p.dimension, health = p.health }
    end
  end
  map.players = now
  changed()
end

local function openModems()
  local any = false
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" then
      if not rednet.isOpen(n) then pcall(rednet.open, n) end
      any = true
    end
  end
  return any
end

local function beacon()
  if not mc.share or not map.me or not openModems() then return end
  rednet.broadcast({ type = "pos", label = os.getComputerLabel() or ("#" .. os.getComputerID()),
    x = map.me.x, y = map.me.y, z = map.me.z, dim = mc.dim, pocket = pocket ~= nil }, PROTOCOL)
end

-- Terrain: an Advanced Peripherals Geo Scanner on this computer (or turtle) fills in the ground
-- around it for the Map, and every HollowOS computer shares what it has.
local terrain = dofile(hollow.root .. "/lib/terrain.lua")(hollow)
local SCAN_EVERY = 20
mc.terrain = (mc.terrain ~= false)

local function scanner()
  for _, n in ipairs(peripheral.getNames()) do
    local t = peripheral.getType(n)
    if t == "geoScanner" or t == "geo_scanner" then return peripheral.wrap(n), n end
  end
end
map.scanner = function() return scanner() ~= nil end

local function shareChunks(keys)
  if #keys == 0 or not openModems() then return end
  -- in batches, so no single message is huge
  for i = 1, #keys, 32 do
    local part = {}
    for k = i, math.min(#keys, i + 31) do part[#part + 1] = keys[k] end
    rednet.broadcast({ type = "terrain", chunks = terrain.pack(part) }, PROTOCOL)
  end
end

local lastScanPos = nil
local function scan()
  local sc = scanner()
  if not sc then return end
  -- a turtle moves: find where it is now before scanning
  local x, y, z
  if turtle then
    x, y, z = gps.locate(1)
    if not x then return end
    x, y, z = math.floor(x), math.floor(y), math.floor(z)
  elseif map.me then
    x, y, z = map.me.x, map.me.y, map.me.z
  else return end
  -- a computer that hasn't moved only needs to look again now and then (things get built)
  local here = x .. "," .. y .. "," .. z
  if lastScanPos == here and math.random(6) > 1 then return end
  local r = mc.scanRadius or 16
  local ok, blocks, err = pcall(sc.scan, r)
  if (not ok or not blocks) and r > 8 then ok, blocks, err = pcall(sc.scan, 8); if ok and blocks then mc.scanRadius = 8 end end
  if not ok or type(blocks) ~= "table" then map.scanError = tostring(err or blocks); return end
  map.scanError = nil
  lastScanPos = here
  local changed = terrain.fromScan(mc.dim, x, y, z, blocks)
  shareChunks(changed)
end

-- Main --------------------------------------------------------------------------------
-- One timer drives everything and is re-armed after each round: gps.locate waits a couple of
-- seconds and swallows other events meanwhile, so separate timers could be lost.

local last = { players = -100, gps = -100, beacon = -100, scan = -100, save = os.clock() }
-- ask the others for the terrain they know
if openModems() then rednet.broadcast({ type = "terrain?" }, PROTOCOL) end
local tick = os.startTimer(0)
while true do
  local e, a, b, c = os.pullEvent()
  if e == "timer" and a == tick then
    local now = os.clock()
    if now - last.players >= PLAYERS_EVERY then
      last.players = now
      pollPlayers()
      for id, bc in pairs(map.beacons) do
        if now - bc.seen > BEACON_TTL then map.beacons[id] = nil; changed() end
      end
    end
    if now - last.beacon >= BEACON_EVERY then last.beacon = now; beacon() end
    if now - last.gps >= GPS_EVERY then last.gps = now; locate() end
    if mc.terrain and now - last.scan >= SCAN_EVERY then last.scan = now; pcall(scan) end
    if now - last.save >= 60 then last.save = now; pcall(terrain.save) end
    tick = os.startTimer(1)
  elseif e == "hollow_map_gps" then
    last.gps = -100
  elseif e == "rednet_message" and c == PROTOCOL and type(b) == "table" and b.type == "pos"
      and tonumber(b.x) and tonumber(b.z) and a ~= os.getComputerID() then
    map.beacons[a] = { label = tostring(b.label or ("#" .. a)), x = tonumber(b.x), y = tonumber(b.y) or 0,
      z = tonumber(b.z), dim = b.dim and tostring(b.dim) or nil, seen = os.clock(), pocket = b.pocket == true }
    changed()
  elseif e == "rednet_message" and c == PROTOCOL and type(b) == "table" and b.type == "terrain" and a ~= os.getComputerID() then
    terrain.merge(b.chunks)
  elseif e == "rednet_message" and c == PROTOCOL and type(b) == "table" and b.type == "terrain?" and a ~= os.getComputerID() then
    -- a computer that just started wants the map: send what we have (only if we scan ourselves,
    -- so a whole network doesn't answer at once)
    if scanner() then
      local keys = {}
      for k in pairs(terrain.chunks) do keys[#keys + 1] = k end
      shareChunks(keys)
    end
  elseif e == "playerJoin" or e == "playerLeave" or e == "playerChangedDimension"
      or e == "peripheral" or e == "peripheral_detach" then
    last.players = -100
  end
end
]] },
  { path = "hollow/services/mekanism.lua", data = [[
-- HollowOS service: more Mekanism multiblocks and machines.
--   Thermoelectric Boilers (boilerValve): temperature, boil rate, water, steam and coolant tanks.
--   Supercritical Phase Shifters (spsPort): polonium in, antimatter out, process rate.
--   Digital Miners (digitalMiner): running or not, blocks left to mine, radius and height range,
--     energy; start, stop and reset.
-- Several valves or ports on one multiblock count once. Anything a version of Mekanism doesn't
-- have is just left out.

local POLL = 1
local J_PER_FE = 2.5
local cfg = hollow.config
cfg.mek = cfg.mek or {}
local mc = cfg.mek
mc.names = mc.names or {}   -- peripheral name -> name you gave it

local mk = { boilers = {}, sps = {}, miners = {} }
hollow.mek = mk

local function call(name, m, ...)
  local ok, v = pcall(peripheral.call, name, m, ...)
  if ok then return v end
  return nil
end
local function num(name, m, ...) local v = call(name, m, ...); return tonumber(v) end

local function log(text, kind)
  if hollow.security then pcall(hollow.security.addLog, text, kind) end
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

function mk.rename(name, label)
  mc.names[name] = (label and label ~= "") and label or nil
  hollow.saveConfig()
  os.queueEvent("hollow_mek")
end

local function names(ty)
  local out = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == ty then out[#out + 1] = n end
  end
  table.sort(out)
  return out
end

-- give each one a name: what you called it, or "Boiler 2"
local function label(list, base)
  for i, x in ipairs(list) do
    x.label = mc.names[x.name] or (#list == 1 and base or (base .. " " .. i))
  end
end

local function boilers()
  local out, seen = {}, {}
  for _, n in ipairs(names("boilerValve")) do
    local b = { name = n, formed = call(n, "isFormed") ~= false }
    if b.formed then
      b.temp = num(n, "getTemperature") or 0
      b.boil = num(n, "getBoilRate") or 0
      b.maxBoil = num(n, "getMaxBoilRate") or 0
      b.capacity = num(n, "getBoilCapacity")
      b.water = num(n, "getWaterFilledPercentage") or 0
      b.steam = num(n, "getSteamFilledPercentage") or 0
      b.heated = num(n, "getHeatedCoolantFilledPercentage")
      b.cooled = num(n, "getCooledCoolantFilledPercentage")
      b.superheaters = num(n, "getSuperheaters")
      b.loss = num(n, "getEnvironmentalLoss")
      local key = table.concat({ tostring(call(n, "getLength")), tostring(call(n, "getHeight")), tostring(b.superheaters), string.format("%.3f", b.temp) }, "/")
      if seen[key] then b = nil else seen[key] = true end
    end
    if b then out[#out + 1] = b end
  end
  label(out, "Boiler")
  for _, b in ipairs(out) do
    if b.formed then
      warnOnce(b.name .. "water", b.boil > 0 and b.water < 0.1, b.label .. ": water nearly gone (" .. math.floor(b.water * 100) .. "%), it will stop making steam", "alert")
      warnOnce(b.name .. "steam", b.steam > 0.95, b.label .. ": steam tank full, nothing is taking the steam", "info")
    end
  end
  return out
end

local function sps()
  local out, seen = {}, {}
  for _, n in ipairs(names("spsPort")) do
    local s = { name = n, formed = call(n, "isFormed") ~= false }
    if s.formed then
      s.rate = num(n, "getProcessRate") or 0
      s.input = num(n, "getInputFilledPercentage") or 0
      s.output = num(n, "getOutputFilledPercentage") or 0
      local o = call(n, "getOutput")
      s.antimatter = type(o) == "table" and tonumber(o.amount) or nil
      s.outputCap = num(n, "getOutputCapacity")
      s.coils = num(n, "getCoils")
      local key = table.concat({ tostring(s.coils), string.format("%.4f", s.input), string.format("%.4f", s.output) }, "/")
      if seen[key] then s = nil else seen[key] = true end
    end
    if s then out[#out + 1] = s end
  end
  label(out, "SPS")
  for _, s in ipairs(out) do
    if s.formed then
      warnOnce(s.name .. "in", s.input < 0.01 and s.rate == 0, s.label .. ": out of polonium", "info")
      warnOnce(s.name .. "out", s.output > 0.95, s.label .. ": antimatter tank full", "info")
    end
  end
  return out
end

local wasRunning = {}
local function miners()
  local out = {}
  for _, n in ipairs(names("digitalMiner")) do
    local m = { name = n }
    m.running = call(n, "isRunning") == true
    m.toMine = num(n, "getToMine") or 0
    m.radius = num(n, "getRadius")
    m.minY, m.maxY = num(n, "getMinY"), num(n, "getMaxY")
    m.energy = num(n, "getEnergyFilledPercentage") or 0
    m.usage = num(n, "getEnergyUsage")
    if m.usage then m.usage = m.usage / J_PER_FE end
    m.silk = call(n, "getSilkTouch")
    m.state = call(n, "getState")
    out[#out + 1] = m
  end
  label(out, "Digital Miner")
  for _, m in ipairs(out) do
    if wasRunning[m.name] and not m.running and m.toMine == 0 then
      hollow.notify(m.label .. " has finished mining", 6)
      log(m.label .. " has finished mining", "ok")
    end
    warnOnce(m.name .. "power", m.running and m.energy < 0.05, m.label .. ": out of power", "info")
    wasRunning[m.name] = m.running
  end
  return out
end

-- Digital Miner controls (start, stop, reset, setRadius, setMinY, setMaxY, setSilkTouch)
function mk.minerDo(m, method, ...)
  local ok, err = pcall(peripheral.call, m.name, method, ...)
  os.queueEvent("hollow_mek_poll")
  return ok, err
end

local function refresh()
  mk.boilers, mk.sps, mk.miners = boilers(), sps(), miners()
  os.queueEvent("hollow_mek")
end

refresh()
local timer = os.startTimer(POLL)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    pcall(refresh)
    timer = os.startTimer(POLL)
  elseif e == "peripheral" or e == "peripheral_detach" or e == "hollow_mek_poll" then
    pcall(refresh)
  end
end
]] },
  { path = "hollow/services/monitors.lua", data = [[
-- HollowOS service: status boards on monitors.
-- Each monitor gets a board picked in the Monitors app: gate, security, storage or base.
-- The text size is chosen to fit the board on whatever size monitor it's on.
-- Monitors can be next to the computer, on wired modems, or on another computer running
-- HollowOS Display over wireless/ender modems (boards are drawn here and sent as finished
-- screen lines, protocol "hollow_display", paired with a display code).

local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local screenbuf = dofile("/hollow/lib/screenbuf.lua")
cfg.monitors = cfg.monitors or {}

local BOARDS = {
  { id = "none",     label = "Nothing" },
  { id = "gate",     label = "Stargate status",  minW = 24, minH = 10 },
  { id = "security", label = "Security status",  minW = 24, minH = 10 },
  { id = "storage",  label = "Storage (RS)",     minW = 24, minH = 12 },
  { id = "fusion",   label = "Fusion reactor",   minW = 26, minH = 13 },
  { id = "fission",  label = "Fission reactor",  minW = 26, minH = 13 },
  { id = "reactors", label = "Reactors & turbines", minW = 26, minH = 8 },
  { id = "trains",   label = "Train departures", minW = 26, minH = 8 },
  { id = "gatemap",  label = "Gate network map", minW = 30, minH = 10 },
  { id = "kinetics", label = "Create kinetics",  minW = 26, minH = 8 },
  { id = "map",      label = "Map",              minW = 30, minH = 12 },
  { id = "colony",   label = "MineColonies",     minW = 26, minH = 12 },
  { id = "power",    label = "Power",            minW = 24, minH = 10 },
  { id = "radar",    label = "Radar",            minW = 30, minH = 14 },
  { id = "cameras",  label = "Cameras",          minW = 20, minH = 8 },
  { id = "quests",   label = "Quests",           minW = 26, minH = 10 },
  { id = "world",    label = "World",            minW = 24, minH = 10 },
  { id = "overview", label = "Base overview",    minW = 44, minH = 15 },
  { id = "base",     label = "Clock and name",   minW = 16, minH = 5 },
}
local byId = {}
for _, b in ipairs(BOARDS) do byId[b.id] = b end

local PROTOCOL = "hollow_display"
local REMOTE_TIMEOUT = 30 -- seconds without a hello before a display counts as gone
local screens = {} -- [name] = { mon, buf, board, scale }
local remotes = {} -- [key] = { id, mon, label, sizes, colour, seen, board, w, h, scale, buf, sent }
local tick = false
local identifyUntil = 0

local mb = { boards = BOARDS }
hollow.monitorBoards = mb

-- An announcement banner across every board, for a few seconds (hollow.announce uses it)
function mb.banner(text, seconds, colour)
  mb.bannerNow = { text = tostring(text), untilT = os.clock() + (seconds or 12), colour = colour }
  os.queueEvent("hollow_monitors_redraw")
end

local function remoteKey(id, mon) return "remote:" .. id .. ":" .. mon end

function mb.list()
  local list = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "monitor" then list[#list + 1] = n end
  end
  table.sort(list)
  local rlist = {}
  for key in pairs(remotes) do rlist[#rlist + 1] = key end
  table.sort(rlist)
  for _, k in ipairs(rlist) do list[#list + 1] = k end
  return list
end

-- What the Monitors app shows for a monitor.
function mb.info(name)
  local r = remotes[name]
  if r then
    local online = os.clock() - r.seen < REMOTE_TIMEOUT
    return { remote = true, label = (r.label or ("#" .. r.id)) .. " / " .. r.mon, colour = r.colour, online = online }
  end
  local ok, colour = pcall(peripheral.call, name, "isColour")
  return { remote = false, label = name, colour = ok and colour, online = true }
end

function mb.get(name)
  if hollow.display == name or cfg.display == name then return "desktop" end
  return cfg.monitors[name] or "none"
end

function mb.set(name, board)
  if board == "desktop" then
    if remotes[name] then return end -- the desktop can't run on a remote display
    cfg.display = name
    cfg.monitors[name] = nil
  else
    if cfg.display == name then cfg.display = nil end
    cfg.monitors[name] = board ~= "none" and board or nil
  end
  hollow.saveConfig()
  os.queueEvent("hollow_monitors")
end

function mb.setCode(code)
  cfg.displayCode = (code and code ~= "") and code or nil
  hollow.saveConfig()
end

function mb.identify()
  identifyUntil = os.clock() + 4
  os.queueEvent("hollow_monitors")
end

-- Drawing helpers --------------------------------------------------------------

local function bar(x, y, w, frac, col)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, col)
end

local qbook = nil -- the quest book (lib/questbook.lua), loaded the first time a board needs it

local function title(w, text, right)
  ui.fill(1, 1, w, 1, theme.bar)
  ui.text(1, 1, " ", nil, theme.accent)
  ui.text(3, 1, ui.trunc(text, w - 3), theme.text, theme.bar)
  if right and #right + #text + 5 <= w then ui.text(w - #right, 1, right, theme.dim, theme.bar) end
end

local function bigRow(y, w, text, fg, bg)
  ui.fill(1, y, w, 3, bg)
  ui.center(y + 1, ui.trunc(text, w - 2), fg, bg)
end

local function fe(n)
  if not n then return "?" end
  if n >= 1e9 then return string.format("%.1fG", n / 1e9) end
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fk", n / 1e3) end
  return tostring(math.floor(n))
end

local function clock() return textutils.formatTime(os.time(), false) end

-- Boards -------------------------------------------------------------------------

-- Buttons along one row: { {id, label, bg, fg}, ... }; adds them to scr.hits
local function boardButtons(scr, y, w, items)
  local x = 2
  for _, b in ipairs(items) do
    local t = " " .. b.label .. " "
    if x + #t - 1 > w then break end
    ui.text(x, y, t, b.fg or colors.black, b.bg or theme.accent)
    scr.hits[#scr.hits + 1] = { x1 = x, x2 = x + #t - 1, y = y, action = b.id }
    x = x + #t + 1
  end
end

local HIST_COL = { alert = theme.err, ok = theme.ok, dial = colors.yellow, warn = colors.orange, info = theme.dim }

local function drawGate(w, h, scr)
  title(w, "STARGATE COMMAND", clock())
  local link = hollow.sgc
  local s = link and link.state
  scr.hits = {}
  if not s then
    bigRow(3, w, "NO LINK", theme.text, theme.panel)
    local lines = ui.wrap((link and link.err) or "Starting...", w - 2)
    for i, l in ipairs(lines) do if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end end
    return
  end
  local now = os.clock()
  local locked = hollow.security and hollow.security.locked

  -- big status: what the gate is doing
  local status = tostring(s.status or "?"):upper()
  local bg, fg = theme.panel, theme.text
  if s.destruct then bg, fg, status = tick and theme.err or colors.orange, colors.white, "SELF-DESTRUCT T-" .. s.destruct
  elseif s.incoming then bg, fg, status = tick and theme.err or theme.bg, colors.white, "INCOMING WORMHOLE"
  elseif s.dialing then bg, fg, status = colors.yellow, colors.black, "DIALING"
  elseif s.open then bg, fg, status = colors.lightBlue, colors.black, "WORMHOLE OPEN" end
  local big = h >= 16
  if big then bigRow(3, w, status, fg, bg) else ui.fill(1, 2, w, 1, bg); ui.center(2, ui.trunc(status, w - 2), fg, bg) end
  local y = big and 7 or 3

  -- chevrons while dialling (and once it's open: all lit)
  local total = (s.total and s.total > 0) and s.total or ((s.open or s.incoming) and 7) or nil
  if (s.dialing or s.open or s.incoming) and total and y <= h then
    local lit = s.dialing and (s.locked or 0) or total
    local cw = 3
    local span = total * (cw + 1) - 1
    local x0 = math.max(2, math.floor((w - span) / 2) + 1)
    if span > w - 2 then cw = 1; span = total * 2 - 1; x0 = math.max(2, math.floor((w - span) / 2) + 1) end
    for i = 1, total do
      local on = i <= lit
      local blinkNext = s.dialing and i == lit + 1 and tick
      ui.text(x0 + (i - 1) * (cw + 1), y, string.rep(" ", cw), nil,
        on and colors.orange or (blinkNext and colors.yellow or theme.panel))
    end
    y = y + 1
    if s.dialing and y <= h then
      local t = "CHEVRON " .. (s.locked or 0) .. " OF " .. (s.total or "?") .. " LOCKED"
      ui.center(y, ui.trunc(t, w - 2), colors.yellow, theme.bg)
      y = y + 1
    end
    if s.dialing and s.dialing ~= "..." and y <= h then
      ui.center(y, ui.trunc(tostring(s.dialing), w - 2), theme.moon, theme.bg)
      y = y + 1
    end
    y = y + 1
  end

  -- iris and power
  if y <= h then
    local iris = tostring(s.iris or "?"):upper()
    ui.text(2, y, "IRIS", theme.dim, theme.bg)
    ui.text(9, y, iris, iris:find("CLOS") and colors.orange or theme.text, theme.bg)
    if s.energy and s.maxEnergy and s.maxEnergy > 0 then
      local t = fe(s.energy) .. " FE"
      ui.text(w - #t, y, t, theme.text, theme.bg)
      if y + 1 <= h then bar(2, y + 1, w - 2, s.energy / s.maxEnergy, theme.accent) end
      y = y + 1
    end
    y = y + 2
  end
  if y <= h and (s.detail or s.message) then
    ui.text(2, y, ui.trunc(tostring(s.detail or s.message), w - 2), theme.moon, theme.bg)
    y = y + 2
  end

  -- the bottom: controls; above them, the address book (tap twice to dial) and recent activity
  local bottom = h
  -- in a lockdown only the safe buttons stay: stop, close the gate, close the iris
  ui.fill(1, h, w, 1, locked and theme.err or theme.panel)
  local items = {}
  if s.dialing then items[#items + 1] = { id = "gate_abort", label = "ABORT", bg = colors.yellow } end
  if s.open or s.incoming then items[#items + 1] = { id = "gate_close", label = "CLOSE GATE", bg = theme.err, fg = colors.white } end
  local closed = tostring(s.iris or ""):find("CLOS")
  if not closed then items[#items + 1] = { id = "gate_iris", label = "CLOSE IRIS", bg = colors.orange }
  elseif not locked then items[#items + 1] = { id = "gate_iris", label = "OPEN IRIS", bg = theme.ok } end
  boardButtons(scr, h, w, items)
  if locked then
    local t = "LOCKDOWN"
    local used = 2
    for _, it in ipairs(items) do used = used + #it.label + 3 end
    if used + #t + 1 <= w then ui.text(w - #t, h, t, colors.white, theme.err) end
  end
  bottom = h - 2
  if y > bottom then return end

  local names = link.names and link.names() or (s.names or {})
  local hist = link.history or {}
  local wide = w >= 50
  local listW = wide and math.floor(w / 2) - 1 or w - 1
  local histX = wide and listW + 3 or 2
  local rowsAvail = bottom - y
  -- narrow boards: addresses only when idle, recent activity otherwise
  local showList = #names > 0 and (wide or not (s.dialing or s.open or s.incoming))
  local showHist = #hist > 0 and (wide or not showList)

  if showList then
    ui.text(2, y, "ADDRESSES", theme.dim, theme.bg)
    local armedNow = scr.armed and now < scr.armed.untilT
    local hint = locked and "" or (armedNow and "TAP AGAIN TO DIAL" or "TAP TWICE TO DIAL")
    local per = math.max(1, rowsAvail - 1)
    local pages = math.max(1, math.ceil(#names / per))
    local pagerW = pages > 1 and (#tostring(pages) * 2 + 6) or 0
    if 12 + #hint + pagerW <= listW then ui.text(12, y, hint, armedNow and colors.yellow or theme.dim, theme.bg) end
    scr.page = math.max(1, math.min(scr.page or 1, pages))
    local first = (scr.page - 1) * per
    for i = 1, per do
      local n = names[first + i]
      if not n then break end
      local yy = y + i
      local armed = scr.armed and scr.armed.name == n and now < scr.armed.untilT
      local rowBg = armed and colors.yellow or theme.bg
      ui.fill(2, yy, listW, 1, rowBg)
      ui.text(3, yy, ui.trunc(n, listW - 2), armed and colors.black or theme.text, rowBg)
      if link.isFav and link.isFav(n) then ui.text(2, yy, "*", armed and colors.black or colors.yellow, rowBg) end
      if not locked and not s.dialing and not s.open and not s.incoming then
        scr.hits[#scr.hits + 1] = { x1 = 2, x2 = listW + 1, y = yy, action = "gate_pick", value = n }
      end
    end
    if pages > 1 then
      local p = "\17 " .. scr.page .. "/" .. pages .. " \16"
      ui.text(listW - #p + 1, y, p, theme.moon, theme.bg)
      scr.hits[#scr.hits + 1] = { x1 = listW - #p + 1, x2 = listW - #p + 2, y = y, action = "prev" }
      scr.hits[#scr.hits + 1] = { x1 = listW - 1, x2 = listW + 1, y = y, action = "next" }
    end
  end
  if showHist then
    local hx, hw = showList and histX or 2, showList and (w - histX) or (w - 2)
    ui.text(hx, y, "RECENT ACTIVITY", theme.dim, theme.bg)
    for i = 1, rowsAvail - 1 do
      local e = hist[i]
      if not e then break end
      local t = e.time .. " "
      ui.text(hx, y + i, t, theme.dim, theme.bg)
      ui.text(hx + #t, y + i, ui.trunc(e.text, hw - #t), HIST_COL[e.kind] or theme.text, theme.bg)
    end
  end
  -- what a tap did
  if scr.flash and now < scr.flash.untilT then
    local t = " " .. ui.trunc(scr.flash.text, w - 4) .. " "
    ui.text(math.floor((w - #t) / 2) + 1, h - 1, t, colors.black, scr.flash.ok and theme.ok or colors.yellow)
  end
end

local LOG_COL = { alert = theme.err, ok = theme.ok, info = theme.dim }

-- The keypad for lifting a lockdown with the monitor PIN.
local function drawPinPad(w, h, scr)
  local pad = scr.pinPad
  ui.fill(1, 2, w, h - 1, theme.bg)
  local now = os.clock()
  if pad.noPin then
    -- no PIN yet: say so plainly, full screen
    if h >= 14 then bigRow(3, w, "NO PIN SET", colors.black, colors.yellow)
    else ui.fill(1, 2, w, 1, colors.yellow); ui.center(2, "NO PIN SET", colors.black, colors.yellow) end
    local y = h >= 14 and 7 or 4
    local lines = ui.wrap("To lift a lockdown here, first set a monitor PIN on the computer this monitor is connected to: open Security, then Options, then Monitor PIN (lift lockdown). Or lift it in the Security app on that computer.", w - 2)
    for i, l in ipairs(lines) do if y + i - 1 <= h - 2 then ui.text(2, y + i - 1, l, theme.text, theme.bg) end end
    ui.fill(1, h, w, 1, theme.panel)
    ui.text(2, h, " OK ", colors.black, theme.ok)
    for yy = 2, h do scr.hits[#scr.hits + 1] = { x1 = 1, x2 = w, y = yy, action = "pin_cancel" } end
    return
  end
  local locked = pad.blockedUntil and now < pad.blockedUntil
  local msg = locked and ("Too many tries: wait " .. math.ceil(pad.blockedUntil - now) .. "s")
    or (pad.msg and now < (pad.msgUntil or 0) and pad.msg) or "ENTER PIN TO LIFT LOCKDOWN"
  ui.center(3, ui.trunc(msg, w - 2), (locked or pad.msg) and theme.err or theme.text, theme.bg)
  local shown = string.rep("\7 ", #pad.entry)
  ui.fill(math.max(1, math.floor(w / 2) - 8), 5, 17, 1, theme.panel)
  ui.center(5, shown ~= "" and shown or "_", theme.moon, theme.panel)
  local keys_ = { { "1", "2", "3" }, { "4", "5", "6" }, { "7", "8", "9" }, { "<", "0", "OK" } }
  local kw = math.max(3, math.min(7, math.floor((w - 4) / 3)))
  local kh = (h - 9) >= 12 and 2 or 1
  local x0 = math.floor((w - (kw * 3 + 2)) / 2) + 1
  for r_, row in ipairs(keys_) do
    local y = 7 + (r_ - 1) * (kh + 1)
    if y + kh - 1 > h - 1 then break end
    for c, k in ipairs(row) do
      local x = x0 + (c - 1) * (kw + 1)
      local bg = k == "OK" and theme.ok or (k == "<" and colors.orange or theme.panel)
      ui.fill(x, y, kw, kh, bg)
      local label = k == "<" and "\27" or k
      ui.text(x + math.floor((kw - #label) / 2), y + math.floor((kh - 1) / 2), label, k == "OK" and colors.black or theme.text, bg)
      for yy = y, y + kh - 1 do scr.hits[#scr.hits + 1] = { x1 = x, x2 = x + kw - 1, y = yy, action = "pin_key", value = k } end
    end
  end
  ui.fill(1, h, w, 1, theme.panel)
  ui.text(2, h, " CANCEL ", colors.white, theme.err)
  scr.hits[#scr.hits + 1] = { x1 = 2, x2 = 9, y = h, action = "pin_cancel" }
end

local function drawSecurity(w, h, scr)
  title(w, "BASE SECURITY", clock())
  local sec = hollow.security
  scr.hits = {}
  if not sec then bigRow(3, w, "STARTING", theme.text, theme.panel); return end
  -- the keypad, while someone is typing a PIN (it closes itself after 30 seconds untouched)
  if scr.pinPad then
    if not sec.locked or os.clock() - scr.pinPad.touched > 30 then scr.pinPad = nil
    else drawPinPad(w, h, scr); return end
  end
  local big = h >= 14
  local y
  if sec.locked then
    if big then bigRow(3, w, "LOCKDOWN", colors.white, tick and theme.err or theme.bg)
    else ui.fill(1, 2, w, 1, tick and theme.err or theme.bg); ui.center(2, "LOCKDOWN", colors.white, tick and theme.err or theme.bg) end
    y = big and 6 or 3
    ui.center(y, ui.trunc(sec.reason or "", w - 2), theme.err, theme.bg)
    y = y + 2
  else
    if big then bigRow(3, w, "SECURE", colors.black, theme.ok) else ui.fill(1, 2, w, 1, theme.ok); ui.center(2, "SECURE", colors.black, theme.ok) end
    y = big and 7 or 4
  end
  -- sensors
  local sensors = cfg.security and cfg.security.sensors or {}
  local bottom = h - 2
  for i, sn in ipairs(sensors) do
    if y > bottom then break end
    local on = sec.active[i]
    ui.text(2, y, "\7", on and theme.err or theme.ok, theme.bg)
    ui.text(4, y, ui.trunc(sn.name, w - 12), theme.text, theme.bg)
    local t = on and "TRIPPED" or "clear"
    ui.text(w - #t, y, t, on and theme.err or theme.dim, theme.bg)
    y = y + 1
  end
  if #sensors == 0 then ui.text(2, y, "No sensors set up", theme.dim, theme.bg); y = y + 1 end
  -- intruders
  local a = hollow.automation
  if a and #a.intruders > 0 and y <= bottom then
    ui.text(2, y, ui.trunc("INTRUDER: " .. table.concat(a.intruders, ", "), w - 2), tick and theme.err or colors.white, theme.bg)
    y = y + 1
  end
  -- recent events, newest first
  y = y + 1
  if y < bottom then
    ui.text(2, y, "RECENT EVENTS", theme.dim, theme.bg)
    y = y + 1
    for i = #sec.log, 1, -1 do
      if y > bottom then break end
      local e = sec.log[i]
      local t = e.time .. " "
      ui.text(2, y, t, theme.dim, theme.bg)
      ui.text(2 + #t, y, ui.trunc(e.text, w - 2 - #t), LOG_COL[e.kind] or theme.text, theme.bg)
      y = y + 1
    end
  end
  -- a lockdown button (lifting it still needs the password, on the computer)
  ui.fill(1, h, w, 1, theme.panel)
  if not sec.locked then
    local armed = scr.armed and scr.armed.name == "lock" and os.clock() < scr.armed.untilT
    local t = armed and " TAP AGAIN TO LOCK DOWN " or " LOCK DOWN "
    ui.text(2, h, t, colors.white, armed and (tick and theme.err or colors.orange) or theme.err)
    scr.hits[#scr.hits + 1] = { x1 = 2, x2 = 1 + #t, y = h, action = "sec_lock" }
  else
    -- always there during a lockdown; without a PIN it says how to set one
    local t = " LIFT LOCKDOWN "
    ui.text(2, h, t, colors.black, theme.ok)
    scr.hits[#scr.hits + 1] = { x1 = 2, x2 = 1 + #t, y = h, action = "pin_open" }
  end
  if scr.flash and os.clock() < scr.flash.untilT then
    local t = " " .. ui.trunc(scr.flash.text, w - 4) .. " "
    ui.text(math.floor((w - #t) / 2) + 1, h - 1, t, colors.black, scr.flash.ok and theme.ok or colors.yellow)
  end
end

local function drawStorage(w, h, scr)
  local rs = hollow.storage
  title(w, "STORAGE", clock())
  if not rs or rs.err then
    bigRow(3, w, "NO STORAGE", theme.text, theme.panel)
    local lines = ui.wrap((rs and rs.err) or "Starting...", w - 2)
    for i, l in ipairs(lines) do if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end end
    return
  end
  local y = 3
  local compact = h < 16 -- small monitor: one line per stat, more room for items
  if rs.maxEnergy and rs.maxEnergy > 0 then
    ui.text(2, y, "ENERGY", theme.dim, theme.bg)
    local t = fe(rs.energy) .. " / " .. fe(rs.maxEnergy) .. " FE"
    ui.text(w - #t, y, t, theme.text, theme.bg)
    if compact then y = y + 1
    else
      bar(2, y + 1, w - 2, rs.energy / rs.maxEnergy, theme.ok)
      y = y + 3
    end
  end
  if rs.total and rs.total > 0 then
    ui.text(2, y, "ITEMS", theme.dim, theme.bg)
    local t = fe(rs.used) .. " / " .. fe(rs.total)
    local frac = rs.used / rs.total
    ui.text(w - #t, y, t, frac > 0.9 and theme.err or theme.text, theme.bg)
    if compact then y = y + 2
    else
      bar(2, y + 1, w - 2, frac, frac > 0.9 and theme.err or theme.accent)
      y = y + 3
    end
  elseif compact then
    y = y + 1
  end
  -- watched items first, then everything else by amount, a page at a time
  local watch = cfg.storage and cfg.storage.watch or {}
  local rows, seen = {}, {}
  for _, wi in ipairs(watch) do
    rows[#rows + 1] = { label = wi.label or wi.name, amount = rs.amount(wi.name), low = rs.low[wi.name], watched = true }
    seen[wi.name] = true
  end
  for _, it in ipairs(rs.items) do
    if not seen[it.name] then rows[#rows + 1] = { label = it.label, amount = it.amount } end
  end

  local perPage = math.max(1, h - y)      -- the bottom row holds the arrows
  local pages = math.max(1, math.ceil(#rows / perPage))
  scr.page = math.max(1, math.min(scr.page or 1, pages))
  local first = (scr.page - 1) * perPage
  for i = 1, perPage do
    local r = rows[first + i]
    if not r then break end
    local t = fe(r.amount)
    if r.watched then ui.text(1, y, "\4", r.low and theme.err or colors.yellow, theme.bg) end
    ui.text(2, y, ui.trunc(r.label, w - #t - 4), r.low and theme.err or theme.text, theme.bg)
    ui.text(w - #t, y, t, r.low and theme.err or theme.moon, theme.bg)
    y = y + 1
  end
  if #rows == 0 then ui.text(2, y, "The network is empty", theme.dim, theme.bg) end

  -- page arrows: big enough to tap
  ui.fill(1, h, w, 1, theme.panel)
  local aw = math.max(3, math.min(7, math.floor(w / 5)))
  local canPrev, canNext = scr.page > 1, scr.page < pages
  ui.fill(1, h, aw, 1, canPrev and theme.accent or theme.panel)
  ui.center(h, "\17", canPrev and theme.onAccent or theme.bg, canPrev and theme.accent or theme.panel, 1, aw)
  ui.fill(w - aw + 1, h, aw, 1, canNext and theme.accent or theme.panel)
  ui.center(h, "\16", canNext and theme.onAccent or theme.bg, canNext and theme.accent or theme.panel, w - aw + 1, aw)
  ui.center(h, ui.trunc(scr.page .. " / " .. pages, w - aw * 2 - 2), theme.text, theme.panel, aw + 1, w - aw * 2)
  scr.hits = {
    { x1 = 1, x2 = aw, y = h, action = "prev" },
    { x1 = w - aw + 1, x2 = w, y = h, action = "next" },
  }
end

local function kelvin(k)
  if not k then return "?" end
  if k >= 1e9 then return string.format("%.2f GK", k / 1e9) end
  if k >= 1e6 then return string.format("%.1f MK", k / 1e6) end
  if k >= 1e3 then return string.format("%.1f kK", k / 1e3) end
  return string.format("%d K", math.floor(k))
end

local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end

local function drawFusion(w, h)
  local fr = hollow.fusion
  title(w, "FUSION REACTOR", clock())
  if not fr or fr.err then
    bigRow(3, w, fr and not fr.formed and fr.name and "NOT FORMED" or "NO REACTOR", theme.text, theme.panel)
    local lines = ui.wrap((fr and fr.err) or "Starting...", w - 2)
    for i, l in ipairs(lines) do if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end end
    return
  end
  local caseFrac = (fr.maxCase and fr.maxCase > 0) and fr.case / fr.maxCase or 0
  local status, fg, bg
  if fr.scrammed and fr.ignited then status, fg, bg = "SCRAM", colors.white, tick and theme.err or theme.bg
  elseif caseFrac >= 0.75 and fr.ignited then status, fg, bg = "OVERHEATING", colors.white, tick and theme.err or colors.orange
  elseif fr.ignited then status, fg, bg = "IGNITED", colors.black, colors.lightBlue
  elseif fr.scrammed then status, fg, bg = "SCRAMMED", colors.white, theme.err
  else status, fg, bg = "COLD", theme.text, theme.panel end
  bigRow(3, w, status, fg, bg)

  local y = 7
  ui.text(2, y, "OUTPUT", theme.dim, theme.bg)
  local out = fe(fr.production) .. " FE/t"
  ui.text(w - #out, y, out, fr.production > 0 and theme.ok or theme.text, theme.bg)
  y = y + 1
  -- temperatures
  local function tempRow(label, v, max, colour)
    local t = kelvin(v) .. (max and (" / " .. kelvin(max)) or "")
    ui.text(2, y, label, theme.dim, theme.bg)
    ui.text(w - #t, y, t, theme.text, theme.bg)
    bar(2, y + 1, w - 2, max and max > 0 and v / max or 0, colour)
    y = y + 2
  end
  tempRow("PLASMA", fr.plasma, fr.maxPlasma, theme.accent)
  tempRow("CASING", fr.case, fr.maxCase, caseFrac >= 0.75 and theme.err or (caseFrac >= 0.5 and colors.orange or theme.ok))
  if y <= h then
    local line = "D " .. pct(fr.deuterium) .. "  T " .. pct(fr.tritium) .. "  DT " .. pct(fr.fuel)
    ui.text(2, y, "FUEL", theme.dim, theme.bg)
    ui.text(w - #line, y, line, math.min(fr.deuterium, fr.tritium) < 0.1 and theme.err or theme.text, theme.bg)
    y = y + 1
  end
  if y <= h then
    local line = "INJECT " .. fr.injection
    if fr.cooled then line = line .. "  WATER " .. pct(fr.water) .. "  STEAM " .. pct(fr.steam) end
    ui.text(2, y, ui.trunc(line, w - 2), theme.moon, theme.bg)
    y = y + 1
  end
  -- production graph in whatever room is left
  local gh = h - y - 1
  if gh >= 3 and #fr.history > 1 then
    ui.text(2, y + 1, "OUTPUT, LAST MINUTE", theme.dim, theme.bg)
    local maxV = 0
    for _, v in ipairs(fr.history) do maxV = math.max(maxV, v) end
    local cols = w - 2
    for i = 1, cols do
      local v = fr.history[#fr.history - cols + i]
      if v and maxV > 0 then
        local hgt = math.floor(v / maxV * gh + 0.5)
        if hgt > 0 then ui.fill(1 + i, h - hgt + 1, 1, hgt, theme.panel) end
        if hgt > 0 then ui.text(1 + i, h - hgt + 1, " ", nil, theme.accent) end
      end
    end
  end
end

local function drawFission(w, h)
  local fi = hollow.fission
  title(w, "FISSION REACTOR", clock())
  if not fi or (fi.err and fi.level ~= "lost") then
    bigRow(3, w, fi and not fi.formed and fi.name and "NOT FORMED" or "NO REACTOR", theme.text, theme.panel)
    local lines = ui.wrap((fi and fi.err) or "Starting...", w - 2)
    for i, l in ipairs(lines) do if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end end
    return
  end
  if fi.level == "lost" then
    bigRow(3, w, "REACTOR LOST", colors.white, tick and theme.err or theme.bg)
    for i, l in ipairs(ui.wrap("It stopped answering during a meltdown. Stay clear: there may be radiation.", w - 2)) do
      if 6 + i <= h then ui.text(2, 6 + i, l, theme.err, theme.bg) end
    end
    return
  end
  local status, fg, bg
  if fi.level == "danger" then status, fg, bg = "MELTDOWN IMMINENT", colors.white, tick and theme.err or theme.bg
  elseif fi.active then status, fg, bg = "ACTIVE", colors.black, colors.lime
  elseif fi.scrammed then status, fg, bg = "SCRAMMED", colors.white, colors.orange
  else status, fg, bg = "OFF", theme.text, theme.panel end
  bigRow(3, w, status, fg, bg)
  local y = 7
  if fi.reasons[1] then
    ui.text(2, y, ui.trunc(fi.reasons[1]:upper(), w - 2), fi.level == "danger" and theme.err or colors.orange, theme.bg)
    y = y + 1
  end
  local function row(label, value, frac, colour)
    if y + 1 > h then return end
    ui.text(2, y, label, theme.dim, theme.bg)
    ui.text(w - #value, y, value, theme.text, theme.bg)
    bar(2, y + 1, w - 2, frac, colour)
    y = y + 2
  end
  row("TEMPERATURE", math.floor(fi.temp) .. " K", fi.temp / 1500, fi.temp >= 1150 and theme.err or (fi.temp >= 900 and colors.orange or theme.ok))
  row("DAMAGE", string.format("%.1f%%", fi.damage), fi.damage / 100, fi.damage > 0 and theme.err or theme.ok)
  row("COOLANT", pct(fi.coolant), fi.coolant, fi.coolant < 0.25 and theme.err or colors.cyan)
  if y <= h then
    local line = "FUEL " .. pct(fi.fuel) .. "  WASTE " .. pct(fi.waste) .. "  BURN " .. (math.floor(fi.actualBurn * 10 + 0.5) / 10) .. " mB/t"
    ui.text(2, y, ui.trunc(line, w - 2), theme.moon, theme.bg)
  end
end

-- Reactors: fusion, fission and every turbine, a few lines each
local function drawReactors(w, h)
  local rows = {}
  local function add(name, status, fg, bg, line, frac, col)
    rows[#rows + 1] = { name = name, status = status, fg = fg, bg = bg, line = line, frac = frac, col = col }
  end
  local total = 0
  local fr = hollow.fusion
  if fr and fr.name and not fr.err then
    local caseFrac = (fr.maxCase and fr.maxCase > 0) and fr.case / fr.maxCase or 0
    local st, fg, bg = "COLD", theme.text, theme.panel
    if fr.scrammed and fr.ignited then st, fg, bg = "SCRAM", colors.white, theme.err
    elseif fr.ignited then st, fg, bg = "IGNITED", colors.black, colors.lightBlue end
    add("FUSION", st, fg, bg, fe(fr.production) .. " FE/t  CASING " .. kelvin(fr.case), caseFrac, caseFrac >= 0.75 and theme.err or theme.ok)
    total = total + fr.production
  end
  local fi = hollow.fission
  if fi and fi.name and (not fi.err or fi.level == "lost") then
    local st, fg, bg = "OFF", theme.text, theme.panel
    if fi.level == "lost" then st, fg, bg = "LOST", colors.white, theme.err
    elseif fi.level == "danger" then st, fg, bg = "MELTDOWN IMMINENT", colors.white, tick and theme.err or theme.bg
    elseif fi.active then st, fg, bg = "ACTIVE", colors.black, colors.lime
    elseif fi.scrammed then st, fg, bg = "SCRAMMED", colors.white, colors.orange end
    add("FISSION", st, fg, bg, math.floor(fi.temp) .. " K  DAMAGE " .. string.format("%.1f%%", fi.damage) .. "  COOLANT " .. pct(fi.coolant),
      fi.temp / 1500, fi.temp >= 1150 and theme.err or (fi.temp >= 900 and colors.orange or theme.ok))
  end
  for _, t in ipairs((hollow.turbines and hollow.turbines.list) or {}) do
    if t.formed then
      local st, fg, bg = "IDLE", theme.text, theme.panel
      if t.steam > 0.95 and t.dumping == "IDLE" then st, fg, bg = "STEAM FULL", colors.white, colors.orange
      elseif t.spinning then st, fg, bg = "SPINNING", colors.black, colors.lightBlue end
      add(t.label:upper(), st, fg, bg, fe(t.production) .. " FE/t  STEAM " .. pct(t.steam), t.maxFlow > 0 and t.flow / t.maxFlow or 0, colors.cyan)
      total = total + t.production
    end
  end
  title(w, "REACTORS", fe(total) .. " FE/t")
  if #rows == 0 then
    bigRow(3, w, "NOTHING CONNECTED", theme.text, theme.panel)
    for i, l in ipairs(ui.wrap("Connect a fusion or fission reactor's logic adapter, or a turbine valve.", w - 2)) do
      if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end
    end
    return
  end
  local y = 3
  for _, r in ipairs(rows) do
    if y + 2 > h then break end
    ui.text(2, y, r.name, theme.text, theme.bg)
    ui.text(w - #r.status - 1, y, " " .. r.status .. " ", r.fg, r.bg)
    ui.text(2, y + 1, ui.trunc(r.line, w - 2), theme.dim, theme.bg)
    bar(2, y + 2, w - 2, r.frac, r.col)
    y = y + 4
  end
end

-- Trains: a departure board, one station a line
local function drawTrains(w, h)
  local cr = hollow.create
  title(w, "TRAINS", clock())
  local list = cr and cr.stations or {}
  if #list == 0 then
    bigRow(3, w, "NO STATIONS", theme.text, theme.panel)
    for i, l in ipairs(ui.wrap("Put a computer or wired modem against a Create Train Station.", w - 2)) do
      if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end
    end
    return
  end
  local stW = math.max(8, math.floor((w - 4) * 0.4))
  ui.text(2, 3, "STATION", theme.dim, theme.bg)
  ui.text(stW + 3, 3, "TRAIN", theme.dim, theme.bg)
  local y = 5
  for _, s in ipairs(list) do
    if y > h then break end
    local st, fg, bg
    if s.present then st, fg, bg = "HERE", colors.black, colors.lime
    elseif s.imminent then st, fg, bg = "ARRIVING", colors.black, tick and colors.yellow or colors.orange
    elseif s.enroute then st, fg, bg = "ON ITS WAY", colors.black, colors.lightBlue
    else st, fg, bg = "-", theme.dim, theme.bg end
    ui.text(2, y, ui.trunc(s.station:upper(), stW), theme.text, theme.bg)
    ui.text(stW + 3, y, ui.trunc((s.train or ""):upper(), math.max(1, w - stW - #st - 6)), theme.moon, theme.bg)
    ui.text(w - #st - 1, y, " " .. st .. " ", fg, bg)
    y = y + 2
  end
end

-- Kinetics: every stressometer as a big bar, then speeds
local function drawKinetics(w, h)
  local cr = hollow.create
  local over = cr and cr.overstressed()
  title(w, "KINETICS", over and "OVERSTRESSED" or clock())
  if not cr or (#cr.stress + #cr.speed + #cr.controllers == 0) then
    bigRow(3, w, "NOTHING CONNECTED", theme.text, theme.panel)
    return
  end
  local y = 3
  for _, g in ipairs(cr.stress) do
    if y + 1 > h then break end
    local f = g.capacity > 0 and g.stress / g.capacity or 0
    local v = math.floor(g.stress) .. " / " .. math.floor(g.capacity) .. " SU"
    ui.text(2, y, ui.trunc(g.label:upper(), w - #v - 4), g.over and theme.err or theme.text, theme.bg)
    ui.text(w - #v, y, v, theme.text, theme.bg)
    bar(2, y + 1, w - 2, f, g.over and (tick and theme.err or theme.bg) or (f > 0.8 and colors.orange or theme.ok))
    y = y + 3
  end
  for _, g in ipairs(cr.speed) do
    if y > h then break end
    local v = math.floor(g.rpm + 0.5) .. " RPM"
    ui.text(2, y, ui.trunc(g.label:upper(), w - #v - 4), theme.text, theme.bg)
    ui.text(w - #v, y, v, colors.cyan, theme.bg)
    y = y + 1
  end
  for _, g in ipairs(cr.controllers) do
    if y > h then break end
    local v = "SET " .. g.target .. " RPM"
    ui.text(2, y, ui.trunc(g.label:upper(), w - #v - 4), theme.text, theme.bg)
    ui.text(w - #v, y, v, colors.lightBlue, theme.bg)
    y = y + 1
  end
end

-- The Stargate network as a map
local gateMap = nil
local function drawGateMap(w, h)
  gateMap = gateMap or dofile(hollow.root .. "/lib/gatemap.lua")(hollow)
  title(w, "GATE NETWORK", clock())
  if not hollow.sgc or not hollow.sgc.state then
    bigRow(3, w, "NO GATE LINK", theme.text, theme.panel)
    return
  end
  gateMap.draw(1, 2, w, h - 1, tick)
end

local maprender = dofile(hollow.root .. "/lib/maprender.lua")

local function drawMap(w, h)
  title(w, "MAP", clock())
  local m = hollow.map
  if not m then bigRow(3, w, "STARTING", theme.text, theme.panel); return end
  local markers = m.markers()
  local dim = cfg.map and cfg.map.dim
  local cx, cz, scale = maprender.fit(markers, w, h - 1, dim)
  maprender.draw(ui, theme, 1, 2, w, h - 1, { cx = cx, cz = cz, scale = math.max(scale, 2), dim = dim, labels = true,
    terrain = ((cfg.map or {}).terrain ~= false) and hollow.terrain or nil }, markers)
  if #markers == 0 then ui.center(math.floor(h / 2), "Nothing to show yet", theme.dim, theme.bg) end
end

-- "com.minecolonies.job.builder" -> "Builder"
local function jobName(c)
  if not c.work then return "Unemployed" end
  local j = tostring(c.work.job or c.work.name or c.work.type or "?")
  j = (j:match("([%w_]+)$") or j):gsub("_", " ")
  return j:sub(1, 1):upper() .. j:sub(2)
end

-- Page arrows on the bottom row; sets scr.hits for them. Returns nothing.
local function pageArrows(w, h, scr, pages)
  ui.fill(1, h, w, 1, theme.panel)
  local aw = math.max(3, math.min(7, math.floor(w / 5)))
  local canPrev, canNext = scr.page > 1, scr.page < pages
  ui.fill(1, h, aw, 1, canPrev and theme.accent or theme.panel)
  ui.center(h, "\17", canPrev and theme.onAccent or theme.bg, canPrev and theme.accent or theme.panel, 1, aw)
  ui.fill(w - aw + 1, h, aw, 1, canNext and theme.accent or theme.panel)
  ui.center(h, "\16", canNext and theme.onAccent or theme.bg, canNext and theme.accent or theme.panel, w - aw + 1, aw)
  ui.center(h, ui.trunc(scr.page .. " / " .. pages, w - aw * 2 - 2), theme.text, theme.panel, aw + 1, w - aw * 2)
  scr.hits[#scr.hits + 1] = { x1 = 1, x2 = aw, y = h, action = "prev" }
  scr.hits[#scr.hits + 1] = { x1 = w - aw + 1, x2 = w, y = h, action = "next" }
end

local COLONY_VIEWS = {
  { id = "requests", label = "REQUESTS", short = "REQ" },
  { id = "work",     label = "WORK",     short = "WORK" },
  { id = "huts",     label = "HUTS",     short = "HUTS" },
  { id = "citizens", label = "CITIZENS", short = "CIT" },
}
local AUTO_IDLE, AUTO_EVERY = 60, 15 -- untouched for a minute: show each view for 15 seconds

-- One entry per row of the chosen view: { left, right, leftCol, rightCol, req }
local function colonyRows(col, view)
  local rows = {}
  if view == "requests" then
    local rs = hollow.storage
    for _, r in ipairs(col.requests) do
      local right, rc
      if col.wasSent(r) then right, rc = "sent", theme.ok
      elseif rs and not rs.err then
        local it = type(r.items) == "table" and r.items[1]
        local have = it and it.name and rs.amount(it.name) or 0
        if have > 0 then right, rc = fe(have) .. " in RS", theme.moon
        else right, rc = "none in RS", theme.dim end
      else right, rc = tostring(r.target or ""), theme.dim end
      rows[#rows + 1] = { left = tostring(r.count or 1) .. "x " .. col.label(r), right = right,
        leftCol = theme.text, rightCol = rc, req = r }
    end
  elseif view == "work" then
    for _, o in ipairs(col.workOrders) do
      local what = tostring(o.workOrderType or ""):lower()
      what = what ~= "" and (what:sub(1, 1):upper() .. what:sub(2) .. " ") or ""
      rows[#rows + 1] = {
        left = what .. tostring(o.buildingName or o.type or "?") .. " \26" .. tostring(o.targetLevel or "?"),
        right = o.isClaimed and "claimed" or "waiting",
        leftCol = theme.text, rightCol = o.isClaimed and theme.ok or colors.yellow,
      }
    end
  elseif view == "huts" then
    local list = {}
    for _, b in ipairs(col.buildings) do list[#list + 1] = b end
    table.sort(list, function(a, b)
      if (a.isWorkingOn and true or false) ~= (b.isWorkingOn and true or false) then return a.isWorkingOn and true or false end
      return tostring(a.name or a.type) < tostring(b.name or b.type)
    end)
    for _, b in ipairs(list) do
      local lvl = tostring(b.level or 0) .. "/" .. tostring(b.maxLevel or "?")
      rows[#rows + 1] = { left = tostring(b.name or b.type or "?"),
        right = (b.isWorkingOn and "building " or "lvl ") .. lvl,
        leftCol = b.built == false and theme.dim or theme.text,
        rightCol = b.isWorkingOn and colors.yellow or theme.moon }
    end
  elseif view == "citizens" then
    local list = {}
    for _, c in ipairs(col.citizens) do
      local hurt = c.health and c.maxHealth and c.health < c.maxHealth * 0.5
      local hungry = c.betterFood or (c.saturation and c.saturation < 4)
      local idle = c.isIdle and c.work
      local rank = hurt and 1 or (hungry and 2 or (idle and 3 or 4))
      local right, rc = jobName(c), theme.moon
      if hurt then right, rc = "hurt", theme.err
      elseif hungry then right, rc = "hungry", colors.orange
      elseif idle then right, rc = "idle", colors.yellow
      elseif c.isAsleep then right, rc = "asleep", theme.dim end
      list[#list + 1] = { rank = rank, left = tostring(c.name or "?"), right = right, leftCol = theme.text, rightCol = rc }
    end
    table.sort(list, function(a, b) if a.rank ~= b.rank then return a.rank < b.rank end return a.left < b.left end)
    rows = list
  end
  return rows
end

local function drawColony(w, h, scr)
  local col = hollow.colony
  title(w, col and col.name and ui.trunc(col.name:upper(), w - 12) or "COLONY", clock())
  if not col or col.err then
    bigRow(3, w, "NO COLONY", theme.text, theme.panel)
    local lines = ui.wrap((col and col.err) or "Starting...", w - 2)
    for i, l in ipairs(lines) do if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end end
    return
  end
  scr.hits = {}
  local now = os.clock()
  scr.lastTouch = scr.lastTouch or -AUTO_IDLE
  scr.view = scr.view or "requests"

  -- status: big on tall monitors, one line on short ones
  local hap = tonumber(col.happiness) or 0
  local hapCol = hap >= 7 and theme.ok or (hap >= 4 and colors.yellow or theme.err)
  local y = 3
  local status, sfg, sbg
  if col.underRaid or col.underAttack then
    status, sfg, sbg = col.underRaid and "RAID!" or "UNDER ATTACK", colors.white, tick and theme.err or theme.bg
  else
    status, sfg, sbg = col.amount .. " / " .. col.max .. " CITIZENS", colors.black, hapCol
  end
  if h >= 18 then bigRow(y, w, status, sfg, sbg); y = y + 4
  else ui.fill(1, y - 1, w, 1, sbg); ui.center(y - 1, ui.trunc(status, w - 2), sfg, sbg); y = y + 0 end

  -- happiness and problems
  local hv = "HAPPY " .. string.format("%.1f", hap)
  ui.text(2, y, hv, hapCol, theme.bg)
  bar(3 + #hv, y, w - #hv - 3, hap / 10, hapCol)
  y = y + 1
  local probs = {}
  local function add(n, word, c) if n and n > 0 then probs[#probs + 1] = { n .. " " .. word, c } end end
  add(col.hurt, "HURT", theme.err); add(col.hungry, "HUNGRY", colors.orange); add(col.idle, "IDLE", colors.yellow)
  add(col.graves, "GRAVES", theme.err); add(col.sites, "SITES", theme.moon)
  if #(col.visitors or {}) > 0 then add(#col.visitors, "VISITORS", theme.moon) end
  local x = 2
  if #probs == 0 then ui.text(2, y, "ALL GOOD", theme.ok, theme.bg) end
  for _, p in ipairs(probs) do
    if x + #p[1] - 1 > w then break end
    ui.text(x, y, p[1], p[2], theme.bg)
    x = x + #p[1] + 2
  end
  y = y + (h >= 16 and 2 or 1)

  -- views: tap to switch; they cycle by themselves when nobody is using the monitor
  local counts = { requests = #col.requests, work = #col.workOrders, huts = #col.buildings, citizens = #col.citizens }
  if now - scr.lastTouch > AUTO_IDLE then
    scr.viewSince = scr.viewSince or now
    if now - scr.viewSince >= AUTO_EVERY then
      local cur = 1
      for i, v in ipairs(COLONY_VIEWS) do if v.id == scr.view then cur = i end end
      for step = 1, #COLONY_VIEWS do
        local v = COLONY_VIEWS[(cur + step - 1) % #COLONY_VIEWS + 1]
        if counts[v.id] > 0 or step == #COLONY_VIEWS then scr.view = v.id; break end
      end
      scr.viewSince, scr.page = now, 1
    end
  end
  local full = 0
  for _, v in ipairs(COLONY_VIEWS) do full = full + #v.label + #tostring(counts[v.id]) + 3 end
  local useShort = full > w
  local noCounts = false
  if useShort then
    local short = 0
    for _, v in ipairs(COLONY_VIEWS) do short = short + #v.short + #tostring(counts[v.id]) + 3 end
    noCounts = short > w
  end
  ui.fill(1, y, w, 1, theme.panel)
  x = 1
  for _, v in ipairs(COLONY_VIEWS) do
    local t = " " .. (useShort and v.short or v.label) .. (noCounts and "" or (" " .. counts[v.id])) .. " "
    if x + #t - 1 > w then break end
    local on = v.id == scr.view
    ui.text(x, y, t, on and theme.onAccent or theme.text, on and theme.accent or theme.panel)
    scr.hits[#scr.hits + 1] = { x1 = x, x2 = x + #t - 1, y = y, action = "view", value = v.id }
    x = x + #t
  end
  y = y + 1

  -- the list, a page at a time
  local rows = colonyRows(col, scr.view)
  local sendAll = scr.view == "requests" and #rows > 0 and hollow.storage and not hollow.storage.err and w >= 20 and h - y >= 4
  local perPage = math.max(1, h - y - (sendAll and 1 or 0))
  local pages = math.max(1, math.ceil(#rows / perPage))
  scr.page = math.max(1, math.min(scr.page or 1, pages))
  local first = (scr.page - 1) * perPage
  for i = 1, perPage do
    local r = rows[first + i]
    if not r then break end
    local right = ui.trunc(r.right or "", math.max(6, math.min(#(r.right or ""), w - 14)))
    ui.text(2, y, ui.trunc(r.left, w - #right - 4), r.leftCol, theme.bg)
    ui.text(w - #right, y, right, r.rightCol, theme.bg)
    if r.req then scr.hits[#scr.hits + 1] = { x1 = 1, x2 = w, y = y, action = "send", req = r.req } end
    y = y + 1
  end
  -- the requests view gets a SEND ALL button (sends what's in storage, crafts the rest)
  if sendAll then
    ui.fill(1, h - 1, w, 1, theme.ok)
    ui.center(h - 1, "SEND ALL (craft what's missing)", colors.black, theme.ok, 1, w)
    scr.hits[#scr.hits + 1] = { x1 = 1, x2 = w, y = h - 1, action = "sendall" }
  end
  if #rows == 0 then
    local empty = { requests = "Nobody needs anything", work = "No work orders", huts = "No huts yet", citizens = "No citizens yet" }
    ui.text(2, y, empty[scr.view], theme.dim, theme.bg)
  end
  pageArrows(w, h, scr, pages)
  -- what a tap did, for a few seconds
  if scr.flash and now < scr.flash.untilT then
    local t = " " .. ui.trunc(scr.flash.text, w - 4) .. " "
    ui.text(math.floor((w - #t) / 2) + 1, h - 1, t, scr.flash.ok and colors.black or colors.white, scr.flash.ok and theme.ok or theme.err)
  end
end

local function drawPower(w, h)
  local pw = hollow.power
  title(w, "POWER", clock())
  if not pw or #pw.devices == 0 then
    bigRow(3, w, "NO STORAGE", theme.text, theme.panel)
    local lines = ui.wrap("Connect batteries, energy cells or an induction matrix port.", w - 2)
    for i, l in ipairs(lines) do if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end end
    return
  end
  local frac = pw.capacity > 0 and pw.stored / pw.capacity or 0
  local col = frac < 0.15 and theme.err or (frac < 0.4 and colors.yellow or theme.ok)
  local fg = col == theme.err and colors.white or colors.black
  if frac < 0.15 and pw.rate < 0 and not tick then col, fg = theme.bg, theme.err end
  bigRow(3, w, pct(frac) .. " STORED", fg, col)
  local y = 7
  ui.text(2, y, "STORED", theme.dim, theme.bg)
  local s = fe(pw.stored) .. " / " .. fe(pw.capacity) .. " FE"
  ui.text(w - #s, y, s, theme.text, theme.bg)
  y = y + 1
  ui.text(2, y, "RATE", theme.dim, theme.bg)
  local r = (pw.rate < 0 and "-" or "+") .. fe(math.abs(pw.rate)) .. " FE/t"
  ui.text(w - #r, y, r, pw.rate > 0.5 and theme.ok or (pw.rate < -0.5 and theme.err or theme.text), theme.bg)
  y = y + 1
  local t, kind = pw.eta()
  if t and y <= h then
    t = math.floor(t)
    local d = t >= 3600 and string.format("%dh %02dm", math.floor(t / 3600), math.floor(t % 3600 / 60))
      or string.format("%dm %02ds", math.floor(t / 60), t % 60)
    ui.text(2, y, kind == "full" and "FULL IN" or "EMPTY IN", theme.dim, theme.bg)
    ui.text(w - #d, y, d, kind == "full" and theme.ok or theme.err, theme.bg)
  end
  y = y + 2
  for _, d in ipairs(pw.devices) do
    if y + 1 > h then break end
    local f = d.capacity > 0 and d.stored / d.capacity or 0
    local p = pct(f)
    ui.text(2, y, ui.trunc(d.label, w - #p - 3), theme.text, theme.bg)
    ui.text(w - #p, y, p, theme.moon, theme.bg)
    bar(2, y + 1, w - 2, f, f < 0.15 and theme.err or (f < 0.4 and colors.yellow or theme.ok))
    y = y + 2
  end
end

local function drawBase(w, h)
  local name = os.getComputerLabel() or "Darkmoon Hollow"
  title(w, ui.trunc(name, w - 3))
  local mid = math.max(3, math.floor(h / 2))
  ui.center(mid, clock(), theme.text, theme.bg)
  if mid + 1 <= h then ui.center(mid + 1, "Day " .. os.day(), theme.dim, theme.bg) end
  if h >= 7 then ui.center(h, "Darkmoon Hollow", theme.accent, theme.bg) end
end

-- Radar: the Create: Radars scope, with counts along the bottom.
local radarScope = nil
-- Quests: the quest book's progress and what's next (tap to show the next chapter)
local function drawQuests(w, h, scr)
  qbook = qbook or dofile("/hollow/lib/questbook.lua")(hollow)
  local qb = qbook
  title(w, "QUESTS", clock())
  if not qb.index and not qb.tried then qb.tried = true; qb.loadIndex() end
  if not qb.index then
    for i, l in ipairs(ui.wrap(qb.err or "Loading the quest book...", w - 2)) do
      if 2 + i <= h then ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    end
    return
  end
  local done, all = qb.total()
  local y = 3
  ui.text(2, y, ui.trunc(qb.index.title or "Quests", w - 12), theme.moon, theme.bg)
  local pct = done .. "/" .. all .. " "
  ui.text(w - #pct, y, pct, theme.text, theme.bg)
  y = y + 1
  ui.fill(2, y, w - 2, 1, theme.panel)
  ui.fill(2, y, math.floor((w - 2) * (all > 0 and done / all or 0) + 0.5), 1, theme.ok)
  y = y + 2
  -- the chapter: the one picked in the app, or the first one that isn't finished
  local chapters = qb.index.chapters
  scr.qch = scr.qch or (cfg.quests and cfg.quests.chapter)
  if not scr.qch then
    for _, c in ipairs(chapters) do if qb.doneCount(c.id) < (c.count or 0) then scr.qch = c.id; break end end
  end
  local c
  for _, x in ipairs(chapters) do if x.id == scr.qch then c = x end end
  c = c or chapters[1]
  if not c then return end
  scr.hits = { { x1 = 1, x2 = w, y = y, action = "quest_chapter" } }
  local d = math.min(c.count or 0, qb.doneCount(c.id))
  local right = d .. "/" .. (c.count or 0)
  ui.fill(1, y, w, 1, theme.panel)
  ui.text(2, y, ui.trunc(c.title, w - #right - 4), theme.text, theme.panel)
  ui.text(w - #right, y, right, theme.dim, theme.panel)
  y = y + 2
  if not qb.chapters[c.id] then qb.chapter(c.id) end
  local list = qb.next(c.id, math.max(1, h - y))
  if #list == 0 then ui.text(2, y, d >= (c.count or 0) and "Chapter complete!" or "Nothing to do here right now", theme.ok, theme.bg) end
  for _, q in ipairs(list) do
    if y > h then break end
    local s = qb.status(q)
    ui.text(2, y, s == "ready" and "!" or "\7", s == "ready" and colors.yellow or theme.moon, theme.bg)
    local tag = s == "ready" and "READY" or ""
    ui.text(4, y, ui.trunc(q.title, w - 5 - #tag), theme.text, theme.bg)
    if #tag > 0 then ui.text(w - #tag, y, tag, colors.yellow, theme.bg) end
    y = y + 1
  end
end

-- Cameras: every camera on this computer, side by side (pictures refresh once a second)
local camImg = nil
local camFrames = {} -- name -> { rows, sharp, w, h, t }
local function drawCameras(w, h)
  local cm = hollow.cameras
  local list = cm and cm.list or {}
  title(w, "CAMERAS", clock())
  if #list == 0 then
    bigRow(3, w, "NO CAMERAS", theme.text, theme.panel)
    for i, l in ipairs(ui.wrap("Connect a Hollow Cameras camera to this computer.", w - 2)) do
      if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end
    end
    return
  end
  camImg = camImg or dofile("/hollow/lib/camimg.lua")
  local ah = h - 1
  local n = #list
  local best, bestScore = 1, -1
  for cols = 1, n do
    local rows = math.ceil(n / cols)
    local tw, th = math.floor((w - (cols - 1)) / cols), math.floor((ah - (rows - 1)) / rows)
    local score = math.min(tw / 2, th)
    if tw >= 8 and th >= 3 and score > bestScore then best, bestScore = cols, score end
  end
  local cols = best
  local rows = math.ceil(n / cols)
  local tw, th = math.floor((w - (cols - 1)) / cols), math.floor((ah - (rows - 1)) / rows)
  if th < 3 then rows = math.max(1, math.floor((ah + 1) / 4)); th = math.floor((ah - (rows - 1)) / rows) end
  local now = os.clock()
  local sharp = (cfg.cameras or {}).sharp ~= false
  for i, c in ipairs(list) do
    if i > cols * rows then break end
    local x = 1 + ((i - 1) % cols) * (tw + 1)
    local y = 2 + math.floor((i - 1) / cols) * (th + 1)
    ui.fill(x, y, tw, 1, theme.panel)
    ui.text(x + 1, y, ui.trunc(c.label, tw - 2), theme.text, theme.panel)
    local f = camFrames[c.name]
    if not f or f.w ~= tw or f.h ~= th - 1 or now - f.t >= 1 then
      local rw, rh, sh = camImg.request(tw, th - 1, sharp)
      local ok, rows2 = pcall(peripheral.call, c.name, "getFrame", rw, rh)
      f = { rows = ok and type(rows2) == "table" and rows2 or (f and f.rows), sharp = sh, w = tw, h = th - 1, t = now }
      camFrames[c.name] = f
    end
    if f.rows then camImg.draw(x, y + 1, tw, th - 1, f.rows, f.sharp)
    else ui.fill(x, y + 1, tw, th - 1, colors.black) end
  end
end

local function drawRadar(w, h)
  local rd = hollow.radar
  local n = rd and #rd.list or 0
  title(w, "RADAR", clock())
  if not rd or #rd.radars == 0 then
    bigRow(3, w, "NO RADAR", theme.text, theme.panel)
    for i, l in ipairs(ui.wrap("Connect a Create: Radars radar to this computer.", w - 2)) do
      if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end
    end
    return
  end
  radarScope = radarScope or dofile("/hollow/lib/radarscope.lua")
  local rc = cfg.radar or {}
  local r1 = rd.radars[1]
  radarScope.draw(1, 2, w, h - 2, { tracks = rd.list, range = (rd.range or 64) / (rc.zoom or 1),
    sweep = r1 and r1.rotation, filter = rc.filter, theme = theme, ui = ui, zone = rc.zone and rc.zone.radius })
  -- the counts
  ui.fill(1, h, w, 1, theme.panel)
  local x = 2
  local hostile = (rd.counts.HOSTILE or 0) + (rd.counts.PROJECTILE or 0)
  local head = n .. " CONTACT" .. (n == 1 and "" or "S")
  ui.text(x, h, head, hostile > 0 and colors.orange or theme.ok, theme.panel)
  x = x + #head + 2
  for _, c in ipairs({ "PLAYER", "HOSTILE", "VS2", "PROJECTILE", "MOB", "ANIMAL" }) do
    local k = rd.counts[c]
    if k then
      local t = radarScope.LETTERS[c] .. k
      if x + #t > w then break end
      ui.text(x, h, t, radarScope.COLOURS[c], theme.panel)
      x = x + #t + 1
    end
  end
end

-- World: from an Environment Detector. Read every few seconds, not every frame (each read waits a tick).
local worldCache = { at = -100 }
local function worldData()
  if os.clock() - worldCache.at < 4 then return worldCache.data end
  worldCache.at = os.clock()
  local d
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "environmentDetector" then d = n; break end
  end
  if not d then worldCache.data = nil; return nil end
  local function call(m) local ok, v = pcall(peripheral.call, d, m); if ok then return v end; return nil end
  worldCache.data = {
    rain = call("isRaining"), thunder = call("isThunder"),
    moonId = call("getMoonId"), moonName = call("getMoonName"),
    biome = call("getBiome"), dim = call("getDimension") or call("getDimensionName"),
    sky = call("getSkyLightLevel"), block = call("getBlockLightLevel"),
    slime = call("isSlimeChunk"), sleep = call("canSleepHere"),
  }
  return worldCache.data
end

local function prettyId(id)
  if not id then return nil end
  local n = (tostring(id):match(":(.+)$") or tostring(id)):gsub("_", " ")
  return (n:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end

local MOON_ART = { "( )", "(  ", "(| ", "(||", "(O)", "||)", " |)", "  )" }

local function drawWorld(w, h)
  title(w, "WORLD", clock())
  local d = worldData()
  if not d then
    bigRow(3, w, "NO DETECTOR", theme.text, theme.panel)
    for i, l in ipairs(ui.wrap("Connect an Advanced Peripherals Environment Detector to this computer.", w - 2)) do
      if 6 + i <= h then ui.text(2, 6 + i, l, theme.dim, theme.bg) end
    end
    return
  end
  local weather, bg, fg = "CLEAR", colors.yellow, colors.black
  if d.thunder then weather, bg, fg = "THUNDERSTORM", tick and colors.purple or colors.magenta, colors.white
  elseif d.rain then weather, bg, fg = "RAIN", colors.blue, colors.white end
  local big = h >= 14
  if big then bigRow(3, w, weather, fg, bg) else ui.fill(1, 2, w, 1, bg); ui.center(2, weather, fg, bg) end
  local y = big and 7 or 4
  local function row(label, value, col)
    if value == nil or y > h then return end
    ui.text(2, y, label, theme.dim, theme.bg)
    local v = ui.trunc(tostring(value), w - #label - 3)
    ui.text(w - #v, y, v, col or theme.text, theme.bg)
    y = y + 1
  end
  local t = os.time()
  local night = t >= 18.5 or t < 5.5
  row("TIME", textutils.formatTime(t, false) .. (night and " NIGHT" or " DAY"), night and theme.moon or colors.yellow)
  if d.moonId or d.moonName then
    row("MOON", (d.moonId and (MOON_ART[(d.moonId % 8) + 1] .. " ") or "") .. (prettyId(d.moonName) or ""):upper(), theme.moon)
  end
  row("BIOME", d.biome and prettyId(d.biome):upper())
  row("DIMENSION", d.dim and prettyId(d.dim):upper())
  if d.sky or d.block then
    local mobs = d.block == 0 and (not d.sky or d.sky < 8)
    row("LIGHT", "SKY " .. tostring(d.sky or "?") .. " BLOCK " .. tostring(d.block or "?"), mobs and theme.err or theme.text)
    if mobs then row("", "MOBS CAN SPAWN", tick and theme.err or colors.orange) end
  end
  if d.slime ~= nil then row("SLIME CHUNK", d.slime and "YES" or "NO", d.slime and theme.ok or theme.dim) end
  if d.sleep ~= nil then row("CAN SLEEP", d.sleep and "YES" or "NOT NOW", d.sleep and theme.ok or theme.dim) end
end

-- Base overview: a tile per system HollowOS can see. Tap a tile to show that board for a while.
local function overviewTiles()
  local t = {}
  local function add(board, name, value, sub, bg, fg) t[#t + 1] = { board = board, name = name, value = value, sub = sub, bg = bg, fg = fg or colors.black } end
  local g = hollow.sgc
  if g and (g.state or g.err) then
    local s = g.state
    if not s then add("gate", "STARGATE", "NO LINK", nil, theme.panel, theme.text)
    elseif s.destruct then add("gate", "STARGATE", "DESTRUCT", "T-" .. s.destruct, tick and theme.err or colors.orange, colors.white)
    elseif s.incoming then add("gate", "STARGATE", "INCOMING", "iris " .. tostring(s.iris):lower(), tick and theme.err or theme.bg, colors.white)
    elseif s.dialing then add("gate", "STARGATE", "DIALING", (s.locked or 0) .. "/" .. (s.total or "?") .. " chevrons", colors.yellow)
    elseif s.open then add("gate", "STARGATE", "OPEN", "iris " .. tostring(s.iris):lower(), colors.lightBlue)
    else add("gate", "STARGATE", "IDLE", "iris " .. tostring(s.iris):lower(), theme.panel, theme.text) end
  end
  local sec = hollow.security
  if sec then
    local n = cfg.security and cfg.security.sensors and #cfg.security.sensors or 0
    if sec.locked then add("security", "SECURITY", "LOCKDOWN", nil, tick and theme.err or theme.bg, colors.white)
    else add("security", "SECURITY", "SECURE", n .. " sensor" .. (n == 1 and "" or "s"), theme.ok) end
  end
  local pw = hollow.power
  if pw and pw.capacity > 0 then
    local f = pw.stored / pw.capacity
    local rate = (pw.rate >= 0 and "+" or "-") .. fe(math.abs(pw.rate)) .. " FE/t"
    add("power", "POWER", pct(f), rate, f < 0.15 and theme.err or (f < 0.4 and colors.yellow or theme.ok), f < 0.15 and colors.white or colors.black)
  end
  local rs = hollow.storage
  if rs and not rs.err and rs.updated then
    local low = 0
    for _ in pairs(rs.low or {}) do low = low + 1 end
    local used = (rs.total and rs.total > 0) and pct(rs.used / rs.total) .. " full" or (#rs.items .. " kinds")
    if low > 0 then add("storage", "STORAGE", low .. " LOW", used, colors.orange)
    else add("storage", "STORAGE", "OK", used, theme.panel, theme.text) end
  end
  local fr = hollow.fusion
  if fr and fr.name and not fr.err then
    if fr.scrammed then add("fusion", "FUSION", "SCRAM", nil, theme.err, colors.white)
    elseif fr.ignited then add("fusion", "FUSION", "BURNING", fe(fr.production) .. " FE/t", theme.ok)
    elseif fr.formed then add("fusion", "FUSION", "COLD", nil, theme.panel, theme.text) end
  end
  local fi = hollow.fission
  if fi and fi.name and (not fi.err or fi.level == "lost") then
    if fi.level == "danger" then add("fission", "FISSION", "MELTDOWN", "IMMINENT", tick and theme.err or theme.bg, colors.white)
    elseif fi.level == "lost" then add("fission", "FISSION", "LOST", nil, theme.err, colors.white)
    elseif fi.active then add("fission", "FISSION", "ACTIVE", math.floor(fi.temp) .. " K", fi.level == "warn" and colors.orange or theme.ok)
    elseif fi.scrammed then add("fission", "FISSION", "SCRAM", nil, colors.orange, colors.white)
    else add("fission", "FISSION", "OFF", nil, theme.panel, theme.text) end
  end
  local mek = hollow.mek
  if mek and #mek.miners > 0 then
    local on, left = 0, 0
    for _, m in ipairs(mek.miners) do if m.running then on = on + 1 end; left = left + m.toMine end
    add(nil, #mek.miners == 1 and "MINER" or "MINERS", on > 0 and "MINING" or "STOPPED", left .. " blocks left", on > 0 and theme.ok or theme.panel, on > 0 and nil or theme.text)
  end
  if mek and #mek.sps > 0 then
    local rate = 0
    for _, x in ipairs(mek.sps) do if x.formed then rate = rate + x.rate end end
    add(nil, "SPS", rate > 0 and "RUNNING" or "IDLE", string.format("%.3f mB/t", rate), rate > 0 and colors.magenta or theme.panel, rate > 0 and colors.black or theme.text)
  end
  local cr = hollow.create
  if cr and #cr.stations > 0 then
    local here, coming = 0, 0
    for _, s in ipairs(cr.stations) do
      if s.present then here = here + 1 elseif s.imminent or s.enroute then coming = coming + 1 end
    end
    add("trains", "TRAINS", here .. " IN", coming > 0 and (coming .. " coming") or nil, theme.ok)
  end
  if cr and #cr.stress > 0 then
    local g = cr.overstressed()
    if g then add("kinetics", "KINETICS", "OVERSTRESSED", g.label, tick and theme.err or theme.bg, colors.white)
    else
      local used, cap = 0, 0
      for _, x in ipairs(cr.stress) do used = used + x.stress; cap = cap + x.capacity end
      add("kinetics", "KINETICS", cap > 0 and (math.floor(used / cap * 100 + 0.5) .. "%") or "OK", "stress used", theme.ok)
    end
  end
  local tbs = hollow.turbines
  if tbs and #tbs.list > 0 then
    local full = false
    for _, t in ipairs(tbs.list) do if t.formed and t.steam > 0.95 and t.dumping == "IDLE" then full = true end end
    local label = #tbs.list == 1 and "TURBINE" or "TURBINES"
    if full then add("reactors", label, "STEAM FULL", nil, colors.orange)
    elseif tbs.production > 0 then add("reactors", label, "SPINNING", fe(tbs.production) .. " FE/t", theme.ok)
    else add("reactors", label, "IDLE", nil, theme.panel, theme.text) end
  end
  local col = hollow.colony
  if col and col.name and not col.err then
    if col.underRaid or col.underAttack then add("colony", "COLONY", "RAID!", nil, tick and theme.err or theme.bg, colors.white)
    else
      local hap = tonumber(col.happiness) or 0
      add("colony", "COLONY", col.amount .. "/" .. col.max, #col.requests .. " request" .. (#col.requests == 1 and "" or "s"),
        hap >= 7 and theme.ok or (hap >= 4 and colors.yellow or theme.err))
    end
  end
  local a = hollow.automation
  if a and cfg.intruders and cfg.intruders.enabled then
    if #a.intruders > 0 then add("security", "INTRUDERS", tostring(#a.intruders), a.intruders[1], tick and theme.err or theme.bg, colors.white)
    else add("security", "INTRUDERS", "NONE", "radius " .. cfg.intruders.radius, theme.panel, theme.text) end
  end
  local rdr = hollow.radar
  if rdr and #rdr.radars > 0 then
    local n = #rdr.list
    local bad = (rdr.counts.HOSTILE or 0) + (rdr.counts.PROJECTILE or 0)
    add("radar", "RADAR", tostring(n), bad > 0 and (bad .. " hostile") or ("contact" .. (n == 1 and "" or "s")), theme.panel, theme.text)
  end
  -- Quests: only once the Quests app has been used on this computer
  local qc = cfg.quests
  if qc and (qc.chapter or (qc.done and qc.done[qc.url] and next(qc.done[qc.url]))) then
    qbook = qbook or dofile("/hollow/lib/questbook.lua")(hollow)
    local qb = qbook
    if not qb.index and not qb.tried then qb.tried = true; qb.loadIndex() end
    if qb.index then
      local done, all = qb.total()
      local ready, chTitle = 0, nil
      local ch = qc.chapter
      if ch then
        if not qb.chapters[ch] and not qb.triedCh then qb.triedCh = true; qb.chapter(ch) end
        local c = qb.chapters[ch]
        if c then
          chTitle = c.title
          for _, q in ipairs(c.quests) do if qb.status(q) == "ready" then ready = ready + 1 end end
        end
      end
      if ready > 0 then add("quests", "QUESTS", done .. "/" .. all, ready .. " ready to hand in", colors.yellow, colors.black)
      else add("quests", "QUESTS", done .. "/" .. all, chTitle or "quests done", theme.panel, theme.text) end
    end
  end
  local wd = worldData()
  if wd then
    local t = os.time()
    local night = t >= 18.5 or t < 5.5
    if wd.thunder then add("world", "WORLD", "STORM", night and "night" or "day", colors.purple, colors.white)
    elseif wd.rain then add("world", "WORLD", "RAIN", night and "night" or "day", colors.blue, colors.white)
    else add("world", "WORLD", "CLEAR", night and "night" or "day", colors.yellow) end
  end
  local n = hollow.notices
  if n then
    local last = n.list[1]
    add(nil, "ALERTS", n.unread > 0 and (n.unread .. " NEW") or "NONE", last and last.text or nil,
      n.unread > 0 and colors.yellow or theme.panel, n.unread > 0 and colors.black or theme.text)
  end
  return t
end

local function drawOverview(w, h, scr)
  local name = os.getComputerLabel() or "DARKMOON HOLLOW"
  title(w, ui.trunc(name:upper(), w - 12), clock())
  scr.hits = {}
  local tiles = overviewTiles()
  local gap = 1
  local cols = math.max(1, math.min(#tiles, math.floor((w - 1) / 15)))
  local tw = math.floor((w - 1 - gap * (cols - 1)) / cols)
  local rowsN = math.ceil(#tiles / cols)
  local th = math.max(3, math.min(5, math.floor((h - 2) / math.max(1, rowsN)) - 1))
  for i, t in ipairs(tiles) do
    local c = (i - 1) % cols
    local rr = math.floor((i - 1) / cols)
    local x = 2 + c * (tw + gap)
    local y = 3 + rr * (th + 1)
    if y + th - 1 > h then break end
    ui.fill(x, y, tw, th, t.bg)
    ui.text(x + 1, y, ui.trunc(t.name, tw - 2), t.fg == colors.white and colors.white or (t.bg == theme.panel and theme.dim or colors.black), t.bg)
    local vy = y + math.floor((th - 1) / 2) + (th >= 4 and 0 or 0)
    if th == 3 then vy = y + 1 end
    ui.text(x + math.max(1, math.floor((tw - #t.value) / 2)), vy, ui.trunc(t.value, tw - 2), t.fg, t.bg)
    if t.sub and th >= 3 and y + th - 1 > vy then
      ui.text(x + 1, y + th - 1, ui.trunc(t.sub, tw - 2), t.bg == theme.panel and theme.dim or t.fg, t.bg)
    end
    if t.board then
      for yy = y, y + th - 1 do scr.hits[#scr.hits + 1] = { x1 = x, x2 = x + tw - 1, y = yy, action = "open", value = t.board } end
    end
  end
  if #tiles == 0 then
    for i, l in ipairs(ui.wrap("Nothing to show yet: connect a Stargate link, sensors, batteries, an RS Bridge, a fusion reactor or a colony.", w - 2)) do
      if 3 + i <= h then ui.text(2, 3 + i, l, theme.dim, theme.bg) end
    end
  end
end

local DRAW = { quests = drawQuests, radar = drawRadar, cameras = drawCameras, world = drawWorld, overview = drawOverview, gate = drawGate, security = drawSecurity, storage = drawStorage, fusion = drawFusion, fission = drawFission, reactors = drawReactors, trains = drawTrains, kinetics = drawKinetics, gatemap = drawGateMap, map = drawMap, colony = drawColony, power = drawPower, base = drawBase }

-- Screens --------------------------------------------------------------------------

-- Any app can run on a monitor: the board id is "app:<app id>". Apps are made for a computer
-- screen, so they get the largest text that still gives a pocket-computer-sized screen or more.
local APP_MIN = { minW = 39, minH = 13 }
local function appOf(board)
  local id = type(board) == "string" and board:match("^app:(.+)$")
  if not id then return nil end
  for _, a in ipairs(hollow.apps or {}) do if a.id == id then return a end end
end
mb.appOf = appOf

-- Largest text scale where the board fits. sizeAt(scale) -> w, h
local function bestScale(board, sizeAt)
  local b = byId[board] or (appOf(board) and APP_MIN) or {}
  for sc = 5, 0.5, -0.5 do
    local w, h = sizeAt(sc)
    if w and w >= (b.minW or 10) and h >= (b.minH or 4) then return sc end
  end
  return 0.5
end

-- Apps on monitors ---------------------------------------------------------------------

local function appEnv()
  return setmetatable({ shell = shell, hollow = hollow, onMonitor = true }, { __index = _G })
end

-- Runs one step of a screen's app with an event, drawing into its window.
local function stepApp(scr, ev)
  local ap = scr.app
  if not ap or ap.dead then return end
  if ap.filter and ev[1] ~= ap.filter and ev[1] ~= "terminate" then return end
  local prev = term.redirect(ap.win)
  local ok, res = coroutine.resume(ap.co, table.unpack(ev, 1, ev.n or #ev))
  ap.win.restoreCursor()
  term.redirect(prev)
  if not ok then ap.dead, ap.err = true, tostring(res)
  elseif coroutine.status(ap.co) == "dead" then ap.dead = true
  else ap.filter = res end
  if ap.dead then
    local p2 = term.redirect(ap.win)
    local w, h = ap.win.getSize()
    ui.fill(1, h - 1, w, 2, theme.panel)
    ui.text(2, h - 1, ui.trunc(ap.err and ("Stopped: " .. ap.err) or (ap.name .. " closed"), w - 2), ap.err and theme.err or theme.dim, theme.panel)
    ui.text(2, h, "Tap to start it again", theme.moon, theme.panel)
    term.redirect(p2)
  end
  if ap.win.flush then ap.win.flush() end
end

local function startApp(scr, win)
  local a = appOf(scr.board)
  if not a then return end
  win.setBackgroundColor(theme.bg); win.setTextColor(theme.text); win.clear(); win.setCursorPos(1, 1)
  local ap = { name = a.name, win = win }
  ap.co = coroutine.create(function()
    local fn, err = loadfile(a.path, nil, appEnv())
    if not fn then error(err, 0) end
    return fn()
  end)
  scr.app = ap
  stepApp(scr, { n = 0 })
end

-- Every event the service sees goes to the apps too (timers, rednet, HollowOS events...).
local function feedApps(ev)
  for _, scr in pairs(screens) do if scr.app then stepApp(scr, ev) end end
  for _, r in pairs(remotes) do if r.app then stepApp(r, ev) end end
end

-- A touch on an app's monitor is a click (left button) and a release.
local function tapApp(scr, x, y)
  if scr.app.dead then startApp(scr, scr.app.win); return end
  stepApp(scr, { "mouse_click", 1, x, y, n = 4 })
  stepApp(scr, { "mouse_up", 1, x, y, n = 4 })
end

-- Screensaver: drifting stars, the moon and the time, after cfg.monitorSaver minutes untouched.
-- Anything urgent (lockdown, the gate busy, a raid, a hostile on radar) wakes it.
local function urgent()
  if hollow.security and hollow.security.locked then return true end
  local s = hollow.sgc and hollow.sgc.state
  if s and (s.incoming or s.dialing or s.open) then return true end
  local col = hollow.colony
  if col and (col.underRaid or col.underAttack) then return true end
  local fi = hollow.fission
  if fi and (fi.level == "danger" or fi.level == "lost") then return true end
  if hollow.create and hollow.create.overstressed and hollow.create.overstressed() then return true end
  local rd = hollow.radar
  if rd and rd.counts and ((rd.counts.PLAYER or 0) > 0) and rd.radars and #rd.radars > 0 then return true end
  return false
end
local function saving(scr)
  if not cfg.monitorSaver then return false end
  scr.wake = scr.wake or os.clock()
  if urgent() then scr.wake = os.clock(); return false end
  return os.clock() - scr.wake > cfg.monitorSaver * 60
end
local function drawSaver(w, h)
  ui.fill(1, 1, w, h, colors.black)
  local t = os.clock()
  -- stars drift slowly left; each has its own speed
  for i = 1, math.max(8, math.floor(w * h / 40)) do
    local sp = (i % 3) + 1
    local x = math.floor((i * 37 - t * sp * 0.6) % w) + 1
    local y = (i * 53) % h + 1
    ui.text(x, y, (i % 7 == 0) and "+" or ".", (i % 5 == 0) and theme.moon or colors.gray, colors.black)
  end
  local tm = textutils.formatTime(os.time(), false)
  local y = math.floor(h / 2)
  if w >= 20 and h >= 12 and ui.moonBig then
    ui.drawArt(math.floor((w - 9) / 2), math.max(1, y - 6), ui.moonBig, theme.moon)
    y = y + 2
  end
  ui.center(y, tm, theme.text, colors.black)
  ui.center(math.min(h, y + 1), "tap to wake", colors.gray, colors.black)
end

local function render(board, name, w, h, scr)
  if board ~= "identify" and saving(scr) then scr.hits = nil; scr.asleep = true; drawSaver(w, h); return end
  scr.asleep = false
  ui.fill(1, 1, w, h, theme.bg)
  if board == "identify" then
    local mid = math.max(1, math.floor(h / 2))
    ui.center(mid, ui.trunc(name, w), theme.text, theme.bg)
    ui.center(mid + 1, "(" .. w .. "x" .. h .. ")", theme.dim, theme.bg)
  else
    scr.hits = nil
    -- the overview's tiles open a system's board for a minute (or until BACK)
    local sub = board == "overview" and scr.override and os.clock() < scr.override.untilT and scr.override.board
    if not sub then scr.override = nil end
    local ok, err = pcall(DRAW[sub or board] or DRAW.base, w, h, scr)
    if not ok then ui.text(1, 1, ui.trunc(tostring(err), w), theme.err, theme.bg) end
    local bn = mb.bannerNow
    if bn and os.clock() < bn.untilT then
      -- the announcement, centred over the board, flashing its edge
      local lines = ui.wrap(bn.text, math.max(4, w - 4))
      local bh = math.min(h, #lines + 2)
      local by = math.max(1, math.floor((h - bh) / 2) + 1)
      local edge = (math.floor(os.clock() * 2) % 2 == 0) and (bn.colour or theme.err) or theme.bg
      ui.fill(1, by, w, bh, edge)
      ui.fill(2, by, math.max(1, w - 2), bh, bn.colour or theme.err)
      for i, l in ipairs(lines) do
        if i <= bh - 2 then ui.center(by + i, l, colors.white, bn.colour or theme.err) end
      end
    elseif bn then
      mb.bannerNow = nil
    end
    if sub then
      scr.hits = scr.hits or {}
      local b = " \17 BACK "
      ui.text(w - #b + 1, 1, b, theme.onAccent, theme.accent)
      scr.hits[#scr.hits + 1] = { x1 = w - #b + 1, x2 = w, y = 1, action = "back" }
    end
  end
end

local function boardFor(name)
  if os.clock() < identifyUntil then return "identify" end
  return mb.get(name)
end

-- Local monitors (next to the computer or on wired modems)
local function syncLocal()
  local present = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "monitor" then
      present[n] = true
      local board = boardFor(n)
      if board == "desktop" then
        screens[n] = nil
      else
        local scr = screens[n]
        if not scr or scr.board ~= board then
          local mon = peripheral.wrap(n)
          if mon.isColour() then
            theme.apply(mon)
            local sc = 1
            if board ~= "none" and board ~= "identify" then
              sc = bestScale(board, function(x) mon.setTextScale(x); return mon.getSize() end)
            end
            mon.setTextScale(sc)
            local w, h = mon.getSize()
            scr = { mon = mon, board = board, buf = screenbuf.new(mon, 1, 1, w, h), w = w, h = h }
            screens[n] = scr
            if board == "none" then
              mon.setBackgroundColor(theme.bg)
              mon.clear()
            elseif appOf(board) then
              startApp(scr, scr.buf)
              scr.buf.flush(true)
            end
          else
            screens[n] = nil
          end
        end
      end
    end
  end
  for n in pairs(screens) do if not present[n] then screens[n] = nil end end
end

local function drawLocal()
  for n, scr in pairs(screens) do
    if scr.board ~= "none" and not scr.app then
      local prev = term.redirect(scr.buf)
      render(scr.board, n, scr.w, scr.h, scr)
      term.redirect(prev)
      scr.buf.flush()
    end
  end
end

-- Remote displays -------------------------------------------------------------------

-- An invisible terminal the boards draw into; we read the lines back and send them.
local function offscreen(w, h)
  local stub = {}
  for k in pairs(term.native()) do stub[k] = function() end end
  stub.getSize = function() return w, h end
  stub.isColour = function() return true end
  stub.isColor = stub.isColour
  stub.getCursorPos = function() return 1, 1 end
  stub.getPaletteColour = function(c) return term.nativePaletteColour(c) end
  stub.getPaletteColor = stub.getPaletteColour
  stub.getTextColour = function() return colors.white end
  stub.getBackgroundColour = function() return colors.black end
  stub.getTextColor, stub.getBackgroundColor = stub.getTextColour, stub.getBackgroundColour
  return window.create(stub, 1, 1, w, h, false)
end

local function send(id, msg)
  pcall(rednet.send, id, msg, PROTOCOL)
end

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
end

local function onHello(id, msg)
  if not cfg.displayCode or msg.code ~= cfg.displayCode then
    send(id, { type = "denied", reason = cfg.displayCode and "wrong code" or "no display code set on HollowOS" })
    return
  end
  local first = false
  for _, m in ipairs(msg.screens or {}) do
    local key = remoteKey(id, m.name)
    local r = remotes[key]
    if not r then r = { id = id, mon = m.name }; remotes[key] = r; first = true end
    r.label = msg.label
    r.colour = m.colour
    local sizes = m.sizes or {}
    if textutils.serialize(sizes) ~= textutils.serialize(r.sizes or {}) then
      r.board = nil -- a new size: lay it out again
    end
    r.sizes = sizes
    r.seen = os.clock()
    r.full = true -- send whole screens again
    -- a pocket computer picks its own board (the Base app)
    if type(m.want) == "string" and (byId[m.want] or appOf(m.want)) and m.want ~= "desktop" and m.want ~= "identify" then
      if cfg.monitors[key] ~= m.want then cfg.monitors[key] = m.want; hollow.saveConfig(); r.board = nil end
    end
  end
  -- what a pocket can pick from
  local boards, apps = {}, {}
  for _, b in ipairs(BOARDS) do if b.id ~= "none" then boards[#boards + 1] = { id = b.id, label = b.label } end end
  for _, a in ipairs(hollow.apps or {}) do if a.id ~= "monitors" then apps[#apps + 1] = { id = a.id, name = a.name } end end
  send(id, { type = "welcome", palette = theme.palette, label = os.getComputerLabel() or ("Computer #" .. os.getComputerID()),
    boards = boards, apps = apps })
  if first then os.queueEvent("hollow_monitors") end
end

local function drawRemote()
  for key, r in pairs(remotes) do
    if os.clock() - r.seen > REMOTE_TIMEOUT * 4 then
      remotes[key] = nil
      os.queueEvent("hollow_monitors")
    elseif r.colour and os.clock() - r.seen <= REMOTE_TIMEOUT then
      local board = boardFor(key)
      if board == "desktop" then board = "none" end
      if r.board ~= board then
        r.board = board
        local sc = 1
        if board ~= "none" and board ~= "identify" then
          sc = bestScale(board, function(x)
            local z = r.sizes[tostring(x)]
            if z then return z[1], z[2] end
          end)
        end
        local z = r.sizes[tostring(sc)]
        if not z then for _, any in pairs(r.sizes) do z = any; break end end
        z = z or { 20, 8 }
        r.scale, r.w, r.h = sc, z[1], z[2]
        r.buf = offscreen(r.w, r.h)
        r.sent = {}
        r.full = true
        r.app = nil
        if appOf(board) then startApp(r, r.buf) end
      end
      local rows = {}
      local any = false
      if board ~= "none" then
        if not r.app then
          local prev = term.redirect(r.buf)
          render(board, r.label and (r.label .. " / " .. r.mon) or key, r.w, r.h, r)
          term.redirect(prev)
        end
        for y = 1, r.h do
          local t, f, b = r.buf.getLine(y)
          local line = t .. f .. b
          if r.full or r.sent[y] ~= line then
            rows[y] = { t, f, b }
            r.sent[y] = line
            any = true
          end
        end
      end
      if any or r.full then
        send(r.id, { type = "frame", mon = r.mon, scale = r.scale, w = r.w, h = r.h, clear = r.full, rows = rows })
        r.full = false
      end
    end
  end
end

-- A tap on a board: returns true if it hit something.
local function touch(scr, x, y)
  scr.lastTouch = os.clock()
  scr.wake = os.clock()
  if scr.asleep then scr.asleep = false; return true end -- the first tap only wakes it
  if scr.override then scr.override.untilT = os.clock() + 60 end
  for _, hit in ipairs(scr.hits or {}) do
    if y == hit.y and x >= hit.x1 and x <= hit.x2 then
      if hit.action == "prev" then scr.page = (scr.page or 1) - 1
      elseif hit.action == "next" then scr.page = (scr.page or 1) + 1
      elseif hit.action == "view" then scr.view, scr.page = hit.value, 1
      elseif hit.action == "open" then scr.override, scr.page, scr.view = { board = hit.value, untilT = os.clock() + 60 }, 1, nil
      elseif hit.action == "back" then scr.override, scr.page = nil, 1
      elseif hit.action == "pin_open" and hollow.security and hollow.security.locked then
        if hollow.security.hasPin and hollow.security.hasPin() then
          scr.pinPad = { entry = "", touched = os.clock(), tries = 0 }
        else
          scr.pinPad = { noPin = true, touched = os.clock() }
        end
      elseif hit.action == "pin_cancel" then
        scr.pinPad = nil
      elseif hit.action == "pin_key" and scr.pinPad then
        local pad, sec = scr.pinPad, hollow.security
        pad.touched = os.clock()
        if pad.blockedUntil and os.clock() < pad.blockedUntil then
          -- wait it out
        elseif hit.value == "<" then pad.entry = pad.entry:sub(1, -2)
        elseif hit.value == "OK" then
          if sec.checkPin(pad.entry) then
            sec.unlock("monitor PIN")
            scr.pinPad = nil
            scr.flash = { text = "Lockdown lifted", ok = true, untilT = os.clock() + 4 }
          else
            pad.tries = pad.tries + 1
            pad.entry = ""
            pad.msg, pad.msgUntil = "WRONG PIN", os.clock() + 2
            if pad.tries >= 3 then
              pad.blockedUntil, pad.tries = os.clock() + 30, 0
              sec.addLog("Wrong lockdown PIN 3 times on a monitor", "alert")
            end
          end
        elseif #pad.entry < 8 then pad.entry = pad.entry .. hit.value end
      elseif hit.action == "sec_lock" and hollow.security and not hollow.security.locked then
        if scr.armed and scr.armed.name == "lock" and os.clock() < scr.armed.untilT then
          scr.armed = nil
          hollow.security.lock("Lock down button on a monitor")
        else
          scr.armed = { name = "lock", untilT = os.clock() + 5 }
        end
      elseif hit.action:sub(1, 5) == "gate_" and hollow.sgc then
        local link = hollow.sgc
        if hit.action == "gate_pick" then
          -- first tap picks it, a second tap within 5 seconds dials
          if scr.armed and scr.armed.name == hit.value and os.clock() < scr.armed.untilT then
            link.send("dial", hit.value)
            scr.armed = nil
            scr.flash = { text = "Dialing " .. hit.value, ok = true, untilT = os.clock() + 4 }
            if hollow.security then hollow.security.addLog("Dialed " .. hit.value .. " from a monitor", "info") end
          else
            scr.armed = { name = hit.value, untilT = os.clock() + 5 }
          end
        elseif hit.action == "gate_iris" then
          link.send("iris"); scr.flash = { text = "Iris...", ok = true, untilT = os.clock() + 3 }
        elseif hit.action == "gate_close" then
          link.send("close"); scr.flash = { text = "Closing the gate", ok = true, untilT = os.clock() + 3 }
        elseif hit.action == "gate_abort" then
          link.send("abort"); scr.flash = { text = "Aborting", ok = true, untilT = os.clock() + 3 }
        end
      elseif hit.action == "quest_chapter" and qbook and qbook.index then
        -- the next chapter
        local chs = qbook.index.chapters
        local cur = 1
        for i, c in ipairs(chs) do if c.id == scr.qch then cur = i end end
        scr.qch = chs[cur % #chs + 1].id
      elseif hit.action == "sendall" and hollow.colony then
        local s, c = hollow.colony.sendAll()
        scr.flash = { text = "Sent " .. s .. (c > 0 and (", crafting " .. c) or ""), ok = true, untilT = os.clock() + 4 }
      elseif hit.action == "send" and hollow.colony then
        local col = hollow.colony
        if col.wasSent(hit.req) then
          scr.flash = { text = "Already sent", ok = true, untilT = os.clock() + 3 }
        else
          local n, err = col.send(hit.req)
          scr.flash = { text = n and ("Sent " .. n .. " " .. col.label(hit.req)) or tostring(err), ok = n ~= nil, untilT = os.clock() + 4 }
        end
      end
      return true
    end
  end
end

-- Main --------------------------------------------------------------------------------

openModems()
syncLocal()
drawLocal()
local timer = os.startTimer(0.5)
local fullTimer = os.startTimer(10)
while true do
  local ev = table.pack(os.pullEvent())
  local e, a, b, c = ev[1], ev[2], ev[3], ev[4]
  if e ~= "monitor_touch" then feedApps(ev) end
  if e == "timer" and a == timer then
    tick = not tick
    syncLocal()
    drawLocal()
    drawRemote()
    timer = os.startTimer(0.5)
  elseif e == "timer" and a == fullTimer then
    -- resend whole screens now and then, in case a frame got lost
    for _, r in pairs(remotes) do r.full = true end
    fullTimer = os.startTimer(10)
  elseif e == "rednet_message" and c == PROTOCOL and type(b) == "table" then
    if b.type == "hello" then onHello(a, b)
    elseif b.type == "find" then
      -- a pocket looking for bases: answer if it has the right code
      if cfg.displayCode and b.code == cfg.displayCode then
        send(a, { type = "here", label = os.getComputerLabel() or ("Computer #" .. os.getComputerID()) })
      end
    elseif b.type == "touch" and cfg.displayCode and b.code == cfg.displayCode then
      local r = remotes[remoteKey(a, tostring(b.mon))]
      if r and r.app then tapApp(r, tonumber(b.x) or 0, tonumber(b.y) or 0); drawRemote()
      elseif r and touch(r, tonumber(b.x) or 0, tonumber(b.y) or 0) then drawRemote() end
    end
  elseif e == "monitor_touch" then
    local scr = screens[a]
    if scr and scr.app then tapApp(scr, b, c)
    elseif scr and touch(scr, b, c) then drawLocal() end
  elseif e == "hollow_restyle" then
    -- a new colour scheme: set every monitor up again in the new colours
    for k in pairs(screens) do screens[k] = nil end
    for _, r in pairs(remotes) do r.board = nil end
  elseif e == "peripheral" or e == "peripheral_detach" or e == "monitor_resize" or e == "hollow_monitors" then
    openModems()
    -- start the boards again (new size, new board); a running app keeps going unless its monitor changed size
    -- Setting a monitor's text scale fires monitor_resize too, so only start again if the
    -- size really changed. (Otherwise boards and apps restarted over and over: the flicker.)
    for k, scr in pairs(screens) do
      local resized = false
      if e == "monitor_resize" and k == a then
        local ok, w, h = pcall(peripheral.call, k, "getSize")
        resized = not ok or w ~= scr.w or h ~= scr.h
      end
      if resized or (e ~= "monitor_resize" and not scr.app) then screens[k] = nil end
    end
    for _, r in pairs(remotes) do if not r.app then r.board = nil end end
    syncLocal()
    drawLocal()
    drawRemote()
  end
end
]] },
  { path = "hollow/services/network.lua", data = [[
-- HollowOS service: your network of HollowOS computers (and pockets and displays) over rednet.
-- Every computer with the same network code (the Share code in Alerts) says hello every 15 seconds,
-- so the Network app can list them; they can be updated, restarted or restyled from one place,
-- and users can send each other messages with delivered and read receipts.

local PROTOCOL = "hollow_net"
local HELLO = 15
local cfg = hollow.config
cfg.share = cfg.share or {}

local net = { peers = {}, inbox = {}, outbox = {}, unread = 0 }
hollow.net = net

local BOX = "/hollow/data/messages.db"

local function save()
  local f = fs.open(BOX, "w")
  if f then f.write(textutils.serialize({ inbox = net.inbox, outbox = net.outbox })); f.close() end
end
local function load()
  local f = fs.open(BOX, "r")
  if not f then return end
  local t = textutils.unserialize(f.readAll() or "")
  f.close()
  if type(t) == "table" then net.inbox, net.outbox = t.inbox or {}, t.outbox or {} end
  net.unread = 0
  for _, m in ipairs(net.inbox) do if not m.read then net.unread = net.unread + 1 end end
end

local function code() return cfg.share.code end
function net.ready() return code() ~= nil and code() ~= "" end

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
  return rednet.isOpen()
end
function net.hasModem() return openModems() end

local function label() return os.getComputerLabel() or ("Computer #" .. os.getComputerID()) end
local function me() return (hollow.user and hollow.user()) or cfg.user or "?" end

local function send(to, msg)
  if not net.ready() or not openModems() then return false end
  msg.code = code()
  msg.from = os.getComputerID()
  if to then rednet.send(to, msg, PROTOCOL) else rednet.broadcast(msg, PROTOCOL) end
  return true
end

local function hello()
  send(nil, { type = "hello", label = label(), user = me(), version = hollow.version, edition = hollow.name,
    pocket = pocket ~= nil, uptime = math.floor(os.clock()), locked = hollow.security and hollow.security.locked or false })
end

-- Commands to another computer (or nil for all of them): "update", "restart", or
-- "style" with { scheme, accent, layout }
function net.command(to, cmd, args)
  return send(to, { type = "cmd", cmd = cmd, args = args })
end

-- A message to a computer id (or nil for everyone). Returns the message.
function net.message(to, text, toLabel)
  local m = { toLabel = toLabel, mid = os.getComputerID() .. "-" .. os.epoch("utc"), to = to, text = text, user = me(),
    time = textutils.formatTime(os.time(), false), day = os.day(), state = "sent" }
  if not send(to, { type = "msg", mid = m.mid, text = text, user = m.user, label = label(), time = m.time, day = m.day, all = to == nil }) then
    m.state = "not sent"
  end
  table.insert(net.outbox, 1, m)
  while #net.outbox > 50 do table.remove(net.outbox) end
  save()
  os.queueEvent("hollow_messages")
  return m
end

-- Stargate address books, shared between your bases: [computer id] = { label, book, at }
net.gatebooks = {}
function net.shareBook(book, home)
  return send(nil, { type = "gatebook", book = book, home = home, label = label() })
end

-- An announcement for every HollowOS computer on the network
function net.announce(text) return send(nil, { type = "announce", text = text, label = label() }) end

-- Mark every message as read (and tell the senders)
function net.markRead()
  local changed = false
  for _, m in ipairs(net.inbox) do
    if not m.read then
      m.read = true
      changed = true
      send(m.fromId, { type = "read", mid = m.mid })
    end
  end
  net.unread = 0
  if changed then save(); os.queueEvent("hollow_messages") end
end

-- Quest progress: shared with every computer on the network that uses the same quest book
function net.quest(book, chapterId, questId, done)
  return send(nil, { type = "quest", book = book, chapter = chapterId, quest = questId, done = done and true or false, user = me() })
end

function net.questBulk(book, list)
  return send(nil, { type = "quest_bulk", book = book, list = list, user = me() })
end

function net.deleteAll(which)
  if which == "inbox" then net.inbox = {} else net.outbox = {} end
  save()
  os.queueEvent("hollow_messages")
end

local function onMessage(id, m)
  if type(m) ~= "table" or m.code ~= code() or id == os.getComputerID() then return end
  if m.type == "hello" then
    net.peers[id] = { id = id, label = tostring(m.label or id), user = m.user, version = m.version, edition = m.edition,
      pocket = m.pocket, uptime = m.uptime, locked = m.locked, seen = os.clock() }
    os.queueEvent("hollow_network")
  elseif m.type == "quest" and type(m.book) == "string" and type(m.quest) == "string" then
    local ok, qb = pcall(function() return dofile("/hollow/lib/questbook.lua")(hollow) end)
    if ok and qb then
      local was = qb.isDone(m.chapter, m.quest)
      qb.remote(m.book, m.chapter, m.quest, m.done)
      if m.done and not was then hollow.notify(tostring(m.user or "Someone") .. " finished a quest", 3) end
    end
  elseif m.type == "quest_bulk" and type(m.book) == "string" and type(m.list) == "table" then
    local ok, qb = pcall(function() return dofile("/hollow/lib/questbook.lua")(hollow) end)
    if ok and qb then qb.remoteBulk(m.book, m.list) end
  elseif m.type == "hello?" then
    hello()
  elseif m.type == "cmd" then
    -- "Remote control: off" in the Network app refuses everything but update checks
    if cfg.share.control == false and m.cmd ~= "update" then return end
    local who = (net.peers[id] and net.peers[id].label) or ("#" .. id)
    if hollow.security then pcall(hollow.security.addLog, "Network: " .. tostring(m.cmd) .. " from " .. who, "info") end
    if m.cmd == "update" and hollow.updater then
      hollow.notify("Checking for updates (asked by " .. who .. ")", 4)
      hollow.updater.check(true)
    elseif m.cmd == "restart" then
      hollow.notify("Restarting (asked by " .. who .. ")", 3)
      sleep(2)
      os.reboot()
    elseif m.cmd == "style" and type(m.args) == "table" then
      -- (a pocket keeps its phone layout)
      if m.args.layout and not pocket then cfg.layout = (m.args.layout == "classic") and "classic" or nil; hollow.saveConfig(); os.queueEvent("hollow_layout") end
      if m.args.accent then hollow.setAccent(m.args.accent) end
      if m.args.scheme then hollow.setScheme(m.args.scheme) end
    end
  elseif m.type == "gatebook" and type(m.book) == "table" then
    net.gatebooks[id] = { label = tostring(m.label or ("Computer #" .. id)), book = m.book, home = m.home, at = os.clock() }
    os.queueEvent("hollow_gatebooks")
  elseif m.type == "announce" and type(m.text) == "string" then
    if hollow.announce and not hollow.config.noRemoteAnnounce then hollow.announce(m.text:sub(1, 200), { remote = true, from = m.label }) end
  elseif m.type == "msg" and type(m.text) == "string" then
    for _, x in ipairs(net.inbox) do if x.mid == m.mid then return end end
    table.insert(net.inbox, 1, { mid = m.mid, fromId = id, user = m.user, label = m.label, text = m.text:sub(1, 500),
      time = m.time, day = m.day, all = m.all })
    while #net.inbox > 50 do table.remove(net.inbox) end
    net.unread = net.unread + 1
    save()
    send(id, { type = "delivered", mid = m.mid })
    hollow.notify("Message from " .. tostring(m.user or m.label) .. ": " .. m.text:sub(1, 80), 6)
    os.queueEvent("hollow_messages")
  elseif (m.type == "delivered" or m.type == "read") and m.mid then
    for _, x in ipairs(net.outbox) do
      if x.mid == m.mid then
        x.readers = x.readers or {}
        if m.type == "read" then x.state = "read"; x.readers[id] = "read"
        elseif x.state ~= "read" then x.state = "delivered"; x.readers[id] = x.readers[id] or "delivered" end
      end
    end
    save()
    os.queueEvent("hollow_messages")
  end
end

-- The list of computers heard from in the last minute, newest first
function net.list()
  local out = {}
  for id, p in pairs(net.peers) do
    p.online = os.clock() - p.seen < HELLO * 4
    out[#out + 1] = p
  end
  table.sort(out, function(a, b)
    if a.online ~= b.online then return a.online end
    return a.label:lower() < b.label:lower()
  end)
  return out
end

function net.refresh()
  send(nil, { type = "hello?" })
  hello()
end

load()
openModems()
hello()
local timer = os.startTimer(HELLO)
while true do
  local e, a, b, c = os.pullEvent()
  if e == "timer" and a == timer then
    hello()
    timer = os.startTimer(HELLO)
  elseif e == "rednet_message" and c == PROTOCOL then
    onMessage(a, b)
  elseif e == "peripheral" then
    openModems()
  end
end
]] },
  { path = "hollow/services/power.lua", data = [[
-- HollowOS service: every energy storage the computer can see.
--   Any Forge-energy block (batteries, cells, capacitors): CC: Tweaked's getEnergy / getEnergyCapacity, in FE.
--   Mekanism (induction matrix port, energy cubes...): getEnergy / getMaxEnergy, in joules (2.5 J = 1 FE),
--     plus getLastInput / getLastOutput on the induction matrix.
-- Rates are worked out from how the stored energy changes between readings.

local POLL = 2
local J_PER_FE = 2.5
local SKIP = { fusionReactorLogicAdapter = true, fusionReactorPort = true, fissionReactorLogicAdapter = true, fissionReactorPort = true, turbineValve = true, boilerValve = true, spsPort = true, digitalMiner = true, rsBridge = true, rs_bridge = true }

local pw = {
  devices = {},   -- sorted list: { name, type, stored, capacity, rate (FE/t), input, output }
  stored = 0, capacity = 0, rate = 0,
  updated = nil,
  history = {},   -- one sample every 10 s for the last hour: { stored, capacity, rate }
}
local lastSample = 0
hollow.power = pw
local prev = {} -- name -> { stored, clock }

local function has(methods, m) for _, x in ipairs(methods) do if x == m then return true end end end

local function nice(name, ty)
  if ty and ty ~= "" and not name:find(ty, 1, true) then
    local t = ty:match(":(.+)$") or ty
    t = t:gsub("_", " "):gsub("(%l)(%u)", "%1 %2")
    return t:sub(1, 1):upper() .. t:sub(2) .. " (" .. name .. ")"
  end
  local t = name:gsub("_%d+$", ""):gsub("_", " "):gsub("(%l)(%u)", "%1 %2")
  return t:sub(1, 1):upper() .. t:sub(2)
end

local function read(name)
  local ty = peripheral.getType(name)
  if SKIP[ty] then return nil end
  local methods = peripheral.getMethods(name) or {}
  if not has(methods, "getEnergy") then return nil end
  local function call(m) local ok, v = pcall(peripheral.call, name, m); if ok then return tonumber(v) end end
  local d = { name = name, type = ty, label = nice(name, ty) }
  if has(methods, "getMaxEnergy") then -- Mekanism, in joules
    d.stored = (call("getEnergy") or 0) / J_PER_FE
    d.capacity = (call("getMaxEnergy") or 0) / J_PER_FE
    if has(methods, "getLastInput") then
      d.input = (call("getLastInput") or 0) / J_PER_FE
      d.output = (call("getLastOutput") or 0) / J_PER_FE
    end
  elseif has(methods, "getEnergyCapacity") then -- Forge energy, through CC: Tweaked
    d.stored = call("getEnergy") or 0
    d.capacity = call("getEnergyCapacity") or 0
  else
    return nil
  end
  if d.capacity <= 0 then return nil end
  -- rate from the change since the last reading (FE per tick)
  local now = os.clock()
  local p = prev[name]
  if d.input and d.output then
    d.rate = d.input - d.output
  elseif p and now > p.clock then
    -- smoothed, so one uneven reading doesn't make the number jump around
    local raw = (d.stored - p.stored) / ((now - p.clock) * 20)
    d.rate = (p.rate or raw) * 0.5 + raw * 0.5
  else
    d.rate = 0
  end
  prev[name] = { stored = d.stored, clock = now, rate = d.rate }
  return d
end

local lowWarned = false
local function refresh()
  local list = {}
  local stored, cap, rate = 0, 0, 0
  for _, name in ipairs(peripheral.getNames()) do
    local d = read(name)
    if d then
      list[#list + 1] = d
      stored, cap, rate = stored + d.stored, cap + d.capacity, rate + (d.rate or 0)
    end
  end
  table.sort(list, function(a, b) return a.capacity > b.capacity end)
  pw.devices, pw.stored, pw.capacity, pw.rate = list, stored, cap, rate
  pw.updated = os.clock()
  -- history for the graph
  local now = os.epoch("utc")
  if cap > 0 and now - lastSample >= 10000 then
    lastSample = now
    pw.history[#pw.history + 1] = { stored = stored, capacity = cap, rate = rate, t = now }
    while #pw.history > 360 do table.remove(pw.history, 1) end
  end
  -- a warning when the bank runs low
  local frac = cap > 0 and stored / cap or 1
  if cap > 0 and frac < 0.1 and rate < 0 and not lowWarned then
    lowWarned = true
    hollow.notify("Power low: " .. math.floor(frac * 100) .. "% and draining", 6)
    if hollow.security then hollow.security.addLog("Power low: " .. math.floor(frac * 100) .. "% stored", "alert") end
  elseif frac > 0.2 then
    lowWarned = false
  end
  os.queueEvent("hollow_power")
end

-- "2h 14m" until full or empty at the current rate, or nil
function pw.eta()
  if pw.rate > 0.5 and pw.capacity > pw.stored then
    return (pw.capacity - pw.stored) / pw.rate / 20, "full"
  elseif pw.rate < -0.5 and pw.stored > 0 then
    return pw.stored / -pw.rate / 20, "empty"
  end
end

refresh()
local timer = os.startTimer(POLL)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    refresh()
    timer = os.startTimer(POLL)
  elseif e == "peripheral" or e == "peripheral_detach" then
    refresh()
  end
end
]] },
  { path = "hollow/services/quests.lua", data = [[
-- HollowOS service: quest alerts. Once the Quests app has been used, it checks your pinned quests
-- and the chapter you're on every 30 seconds, and pops up when one becomes ready to hand in
-- (your storage has everything it needs). hollow.questsReady is the count, for the desktop chip.
local cfg = hollow.config
local seen = nil -- quest keys that were ready last time

local function used()
  local qc = cfg.quests
  return qc and (qc.chapter or (qc.pins and qc.pins[qc.url] and next(qc.pins[qc.url])))
end

local function check()
  if not used() or not hollow.storage or hollow.storage.err then hollow.questsReady = nil; return end
  local qb = dofile("/hollow/lib/questbook.lua")(hollow)
  if not qb.index and not qb.loadIndex() then return end
  local list = {}
  for _, q in ipairs(qb.pinned()) do list[#list + 1] = q end
  local ch = cfg.quests.chapter and qb.chapter(cfg.quests.chapter)
  for _, q in ipairs(ch and ch.quests or {}) do list[#list + 1] = q end
  local now, n = {}, 0
  for _, q in ipairs(list) do
    local k = q.chapter .. "/" .. q.id
    if not now[k] and qb.status(q) == "ready" then
      now[k] = true
      n = n + 1
      if seen and not seen[k] then hollow.notify("Quest ready: " .. q.title .. " (storage has everything)", 6) end
    end
  end
  seen = now -- the first check only learns what's already ready, so there's no burst of pop-ups
  hollow.questsReady = n
end

local timer = os.startTimer(20)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    pcall(check)
    timer = os.startTimer(30)
  elseif e == "hollow_quests" then
    pcall(check)
  end
end
]] },
  { path = "hollow/services/radar.lua", data = [[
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
]] },
  { path = "hollow/services/security.lua", data = [[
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
]] },
  { path = "hollow/services/sgclink.lua", data = [[
-- HollowOS service: keeps a live link to a Stargate dialing computer. Works with both of
-- Eclipse Gate's dialing programs, found automatically:
--   sgc         rednet protocol "sgc"; set a remote code with K on that computer
--   dialserver  rednet protocol "chevron_dial"; uses the PIN from "dialserver config"
-- The code or PIN is typed into HollowOS's Stargate app (stored as cfg.sgcCode).
--
-- A busy dialing computer drops many requests: while it waits on the Stargate (a game tick
-- per call), ComputerCraft throws away other events, ours included. So a missed answer is
-- normal here. We resend quickly, keep showing the last good status, retry commands until
-- they're answered, and only call the link lost after a long silence.

local cfg = hollow.config
local POLL = 1          -- seconds between status requests
local TIMEOUT = 2       -- seconds before a request counts as dropped and is sent again
local STALE = 6         -- seconds without an answer before the status is marked as old
local LOST = 45         -- seconds without any answer before we look for the dialing computer again
local TRIES = 8         -- attempts for a command (dial, iris, close, abort)
local NAMES_EVERY = 10  -- dialserver: refresh the address list this often

local KINDS = {
  sgc = { protocol = "sgc", title = "SGC dialing computer" },
  dialserver = { protocol = "chevron_dial", title = "Dial Server" },
}

local link = {
  state = nil,      -- the dialing computer's last snapshot (same shape for both programs)
  err = nil,        -- why there's no link, in plain words
  server = nil,     -- computer ID of the dialing computer
  kind = nil,       -- "sgc" or "dialserver"
  updated = nil,    -- os.clock() of the last good answer
  stale = false,    -- true while recent requests have gone unanswered
  stats = { sent = 0, answered = 0, late = 0, missed = 0, lastReply = nil },
}
hollow.sgc = link

-- Favourite addresses: starred ones come first everywhere (the app, the Stargate board, and
-- so the pocket's Base remote too)
cfg.gateFavs = cfg.gateFavs or {}
function link.isFav(n) return cfg.gateFavs[n] == true end
function link.toggleFav(n)
  cfg.gateFavs[n] = (not cfg.gateFavs[n]) or nil
  hollow.saveConfig()
  os.queueEvent("hollow_sgc")
end
function link.names()
  local all = (link.state and link.state.names) or {}
  local favs, rest = {}, {}
  for _, n in ipairs(all) do
    if cfg.gateFavs[n] then favs[#favs + 1] = n else rest[#rest + 1] = n end
  end
  for _, n in ipairs(rest) do favs[#favs + 1] = n end
  return favs
end

local queue = {}
local waiting = nil -- { id, timer, msg, at }
local pollTimer
local names, namesAt = {}, -100
local foundAt = nil -- when we found the current dialing computer

local function openModems()
  local any = false
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" then
      if not rednet.isOpen(n) then pcall(rednet.open, n) end
      any = true
    end
  end
  return any
end

local function changed() os.queueEvent("hollow_sgc") end

local function fail(msg)
  link.state = nil
  link.stale = false
  if link.err ~= msg then
    link.err = msg
    changed()
  end
end

-- Apps call this. cmd: "dial" (with name), "iris", "close", "abort", "status".
-- extra: more fields for the message (symbols, label)
function link.send(cmd, name, extra)
  queue[#queue + 1] = { cmd = cmd, name = name, extra = extra, tries = 0 }
  os.queueEvent("hollow_sgc_wake")
end

-- The Milky Way glyphs, in the order HollowOS's DHD shows them (the point of origin is added by
-- the dialing computer)
link.GLYPHS = {
  "Andromeda", "Aquarius", "Aries", "Auriga", "Bootes", "Cancer", "Canis Minor", "Capricornus", "Centaurus",
  "Cetus", "Corona Australis", "Crater", "Equuleus", "Eridanus", "Gemini", "Hydra", "Leo", "Leo Minor", "Libra",
  "Lynx", "Microscopium", "Monoceros", "Norma", "Orion", "Pegasus", "Perseus", "Pisces", "Piscis Austrinus",
  "Sagittarius", "Scorpius", "Sculptor", "Scutum", "Serpens Caput", "Sextans", "Taurus", "Triangulum", "Virgo",
}

-- Needs the SGC dialing computer (not a Dial Server), updated to know these commands.
function link.canBook() return link.kind == "sgc" end
function link.dialSymbols(symbols, label) link.send("dial", nil, { symbols = symbols, label = label }) end
function link.addAddress(name, symbols) link.send("add", name, { symbols = symbols }) end
function link.fetchBook() link.send("book") end

function link.connected() return link.state ~= nil and link.err == nil end

function link.title() return link.kind and KINDS[link.kind].title or "dialing computer" end

function link.diagnostics()
  local st = link.stats
  local s = string.format("sent %d, answered %d, dropped %d", st.sent, st.answered + st.late, st.missed)
  if st.lastReply then s = s .. string.format(", reply %.1fs", st.lastReply) end
  return s
end

-- Finds a dialing computer. rednet.lookup waits about two seconds per protocol and
-- swallows other events meanwhile, so this only runs from the poll timer.
local function discover()
  local id = tonumber(cfg.sgcId)
  for _, kind in ipairs({ "sgc", "dialserver" }) do
    local found = rednet.lookup(KINDS[kind].protocol)
    if found and (not id or found == id) then return found, kind end
  end
  if id then return id, cfg.sgcKind or "sgc" end
end

local function request(allowLookup)
  if waiting then return end
  if not cfg.sgcCode or cfg.sgcCode == "" then return fail("No remote code or PIN set") end
  if not openModems() then return fail("No modem attached") end
  if not link.server then
    if not allowLookup then return end
    local id, kind = discover()
    if not id then return fail("No dialing computer found (sgc or dialserver)") end
    link.server, link.kind = id, kind
    names, namesAt = {}, -100
    foundAt = os.clock()
  end
  local item = table.remove(queue, 1) or { cmd = "status" }
  if link.kind == "dialserver" and item.cmd == "status" and os.clock() - namesAt > NAMES_EVERY then
    item = { cmd = "list" } -- dialserver has no names in its status: ask for the list now and then
  end
  local msg = { cmd = item.cmd, name = item.name }
  for k, v in pairs(item.extra or {}) do msg[k] = v end
  if link.kind == "dialserver" then msg.pin = cfg.sgcCode else msg.code = cfg.sgcCode end
  rednet.send(link.server, msg, KINDS[link.kind].protocol)
  link.stats.sent = link.stats.sent + 1
  item.tries = (item.tries or 0) + 1
  if not link.state and link.stats.answered + link.stats.late == 0 then
    local waitMsg = "Waiting for " .. KINDS[link.kind].title .. " #" .. link.server .. " to answer..."
    if link.err ~= waitMsg then link.err = waitMsg; changed() end
  end
  waiting = { id = link.server, timer = os.startTimer(TIMEOUT), item = item, at = os.clock() }
end

-- dialserver's status reply, turned into the same shape sgc.lua sends.
local function fromDialserver(r)
  local status = tostring(r.status or "?")
  local incoming = status == "OFFWORLD ACTIVATION"
  local open = incoming or status == "WORMHOLE ESTABLISHED"
  local dialed = type(r.dialed) == "table" and r.dialed or {}
  local dialing = status == "DIALING"
  return {
    status = status, iris = tostring(r.iris or "none"):upper(),
    energy = tonumber(r.energy), maxEnergy = tonumber(r.max),
    dialing = dialing and (#dialed > 0 and table.concat(dialed, " ") or "...") or nil,
    locked = #dialed, total = dialing and math.max(7, #dialed) or nil,
    incoming = incoming, open = open,
    message = (open and r.open and r.open ~= "--:--") and ("OPEN " .. r.open) or nil,
    names = names,
  }
end

-- What the gate has been doing, newest first, for the board and the app.
link.history = {}
local lastDialing
local function note(text, kind)
  table.insert(link.history, 1, { text = text, kind = kind or "info", time = textutils.formatTime(os.time(), false), at = os.clock() })
  while #link.history > 30 do table.remove(link.history) end
end

local function trackHistory(before, now)
  if not now then return end
  before = before or {}
  if now.dialing and not before.dialing then
    lastDialing = now.dialing ~= "..." and now.dialing or nil
    note("Dialing out" .. (lastDialing and (": " .. lastDialing) or ""), "dial")
  end
  if now.dialing and now.dialing ~= "..." then lastDialing = now.dialing end
  if now.incoming and not before.incoming then note("Incoming wormhole", "alert") end
  if now.open and not before.open and not now.incoming then
    note("Wormhole open" .. (lastDialing and (" to " .. lastDialing) or ""), "ok")
  end
  if (before.open or before.incoming) and not (now.open or now.incoming) then
    note(before.incoming and "Incoming wormhole closed" or "Wormhole closed", "info")
  end
  if before.dialing and not now.dialing and not now.open and not now.incoming then
    note("Dialing stopped", "info")
  end
  if before.iris and now.iris and before.iris ~= now.iris and not now.iris:find("MOVING") and not now.iris:find("ING$") then
    note("Iris " .. now.iris:lower(), now.iris:find("CLOS") and "warn" or "info")
  end
  if now.destruct and not before.destruct then note("SELF-DESTRUCT ARMED", "alert") end
end

local function accept(newState)
  local before = link.state
  pcall(trackHistory, before, newState)
  -- the gate we dialled, kept while its wormhole is open (for the Gate Network map)
  if type(newState) == "table" then
    if newState.dialing then link.lastTarget = newState.dialing
    elseif not newState.open then link.lastTarget = nil end
  end
  link.state = newState
  link.err = nil
  changed()
  -- tell the rest of HollowOS about wormholes starting and ending
  local wasIn = before and before.incoming
  local nowIn = newState and newState.incoming
  if nowIn and not wasIn then os.queueEvent("hollow_sgc_incoming") end
  local wasOpen = before and (before.open or before.incoming)
  local nowOpen = newState and (newState.open or newState.incoming)
  if wasOpen and not nowOpen then os.queueEvent("hollow_sgc_closed") end
end

-- b = the reply; late = it came after we'd stopped waiting for it
local function onReply(b, late)
  local cmd = "status"
  if waiting then
    cmd = waiting.item.cmd
    os.cancelTimer(waiting.timer)
    link.stats.lastReply = os.clock() - waiting.at
    waiting = nil
  end
  link.updated = os.clock()
  link.stale = false
  if late then link.stats.late = link.stats.late + 1 else link.stats.answered = link.stats.answered + 1 end

  if link.kind == "dialserver" then
    if b.ok then
      local r = b.result and b.result[1]
      if type(r) == "table" and r.status ~= nil then
        accept(fromDialserver(r))
      elseif type(r) == "table" then
        names = r
        namesAt = os.clock()
        if link.state then link.state.names = names; changed() end
      else
        link.send("status") -- an action worked: show its effect straight away
        if type(r) == "string" then hollow.notify(r) end
      end
    else
      if b.err == "Wrong PIN" then fail("Wrong PIN for the Dial Server (see 'dialserver config' on it)")
      elseif cmd == "status" or cmd == "list" then fail(tostring(b.err))
      else hollow.notify("Gate: " .. tostring(b.err), 4) end
    end
  else
    if cmd == "book" then
      if b.ok and type(b.book) == "table" then
        link.book, link.bookAt, link.bookOld, link.bookAsked = b.book, os.clock(), nil, nil
        link.home = { symbols = b.home, name = b.homeName, dim = b.homeDim, x = b.homeX, z = b.homeZ }
        if hollow.net and hollow.net.shareBook then pcall(hollow.net.shareBook, b.book, link.home) end
      elseif b.ok then
        link.bookOld = true -- an older SGC program that doesn't send its book
      end
      os.queueEvent("hollow_sgc_book")
    end
    if cmd == "add" and b.ok then
      hollow.notify("Added to the gate's address book", 3)
      link.send("book")
    end
    if not b.ok and b.err ~= "WRONG CODE" and b.err ~= "REMOTE OFF ON THIS COMPUTER" and cmd ~= "status" then
      -- a command it turned down (a bad address, one that's already in the book): say so, the link is fine
      hollow.notify("Gate: " .. tostring(b.err):lower(), 5)
      if b.state then accept(b.state) end
    elseif b.ok then accept(b.state)
    else
      fail(b.err == "WRONG CODE" and "Wrong remote code"
        or b.err == "REMOTE OFF ON THIS COMPUTER" and "Remote is off on the dialing computer (press K on it)"
        or tostring(b.err))
    end
  end
  if #queue > 0 then request() end
end

local function onTimeout()
  local w = waiting
  waiting = nil
  link.stats.missed = link.stats.missed + 1
  -- a command that got no answer most likely never arrived: send it again
  if w.item.cmd ~= "status" and w.item.cmd ~= "list" then
    if (w.item.tries or 1) < TRIES then
      table.insert(queue, 1, w.item)
    else
      hollow.notify("The dialing computer didn't take the " .. w.item.cmd .. " command", 5)
    end
  end
  local lastHeard = link.updated or foundAt or os.clock()
  if os.clock() - lastHeard > STALE and link.state and not link.stale then
    link.stale = true
    changed()
  end
  if os.clock() - lastHeard > LOST then
    link.server, link.kind = nil, nil -- look for it again
    fail("Dialing computer #" .. tostring(w.id) .. " not answering")
  else
    request() -- try again straight away
  end
end

pollTimer = os.startTimer(0)
while true do
  local e, a, b, c = os.pullEvent()
  if e == "timer" and a == pollTimer then
    -- the address book, now and then (for the Gate Book, the map, and your other bases)
    if link.kind == "sgc" and link.state and not link.bookOld and (not link.bookAt or os.clock() - link.bookAt > 300)
        and not link.bookAsked then
      link.bookAsked = os.clock()
      link.fetchBook()
    elseif link.bookAsked and os.clock() - link.bookAsked > 60 then
      link.bookAsked = nil
    end
    request(true)
    pollTimer = os.startTimer(POLL)
  elseif e == "hollow_sgc_wake" then
    request()
  elseif e == "hollow_sgc_reset" then
    if waiting then os.cancelTimer(waiting.timer); waiting = nil end
    link.server, link.kind, link.updated = nil, nil, nil
    link.stats = { sent = 0, answered = 0, late = 0, missed = 0, lastReply = nil }
    request(false)
  elseif e == "timer" and waiting and a == waiting.timer then
    onTimeout()
  elseif e == "rednet_message" and link.server and a == link.server and type(b) == "table" and b.ok ~= nil
      and link.kind and c == KINDS[link.kind].protocol then
    onReply(b, waiting == nil)
  elseif e == "peripheral" or e == "peripheral_detach" then
    openModems()
  end
end
]] },
  { path = "hollow/services/share.lua", data = [[
-- HollowOS service: shares alerts between HollowOS computers over rednet (wireless or ender
-- modems, or cable). A pocket computer can show the base's alerts wherever you are.
-- Both ends need the same share code, so other players' computers can't send you fake alerts.

local PROTOCOL = "hollow_alert"
local cfg = hollow.config
cfg.share = cfg.share or {}
local sc = cfg.share

local share = { received = 0, sent = 0 }
hollow.share = share

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
  return rednet.isOpen()
end

function share.ready() return sc.code ~= nil and sc.code ~= "" end
function share.hasModem() return openModems() end

local function label() return os.getComputerLabel() or ("Computer #" .. os.getComputerID()) end

openModems()
while true do
  local e, a, b, c = os.pullEvent()
  if e == "hollow_log" then
    local text, kind = a, b
    -- only alerts (red security-log entries), and never ones that came from another computer
    if sc.send and share.ready() and kind == "alert" and not tostring(text):find("^%[from ") then
      if openModems() then
        rednet.broadcast({ code = sc.code, text = text, from = label(), kind = kind }, PROTOCOL)
        share.sent = share.sent + 1
      end
    end
  elseif e == "rednet_message" and c == PROTOCOL then
    local id, msg = a, b
    if sc.receive and share.ready() and type(msg) == "table" and msg.code == sc.code
        and id ~= os.getComputerID() and type(msg.text) == "string" then
      share.received = share.received + 1
      hollow.notify(tostring(msg.from or ("#" .. id)) .. ": " .. msg.text:sub(1, 200), 6)
    end
  elseif e == "peripheral" then
    openModems()
  end
end
]] },
  { path = "hollow/services/sounds.lua", data = [[
-- HollowOS service: plays alerts through any speaker connected to the computer.
-- Red alerts (lockdowns, intruders, raids, incoming wormholes, low power...) get an alarm;
-- other important pop-ups (timers, landings, updates) get a chime. Settings > Alert sounds.

local cfg = hollow.config
local snd = {}
hollow.sounds = snd

local function speakers()
  local list = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "speaker" then list[#list + 1] = peripheral.wrap(n) end
  end
  return list
end

-- a tune is { {instrument, pitch, pause}, ... }; pitches are 0-24 note-block steps
local ALARM = { { "bit", 18, 0.15 }, { "bit", 12, 0.15 }, { "bit", 18, 0.15 }, { "bit", 12, 0.15 }, { "bit", 18, 0.15 }, { "bit", 12, 0 } }
local CHIME = { { "chime", 12, 0.2 }, { "chime", 19, 0 } }
-- the "ding-dong-ding" before an announcement
local PA = { { "bell", 16, 0.35 }, { "bell", 12, 0.35 }, { "bell", 9, 0.6 }, { "bell", 16, 0 } }

local queue = {}
local function play(tune)
  if cfg.sounds == false then return end
  if cfg.quiet and tune == CHIME then return end -- Quiet mode (the quick panel): no chimes
  if #speakers() == 0 then return end
  for _, n in ipairs(tune) do queue[#queue + 1] = n end
  os.queueEvent("hollow_sound")
end

function snd.test() play(CHIME) end
function snd.alarm() play(ALARM) end
function snd.chime() play(CHIME) end
function snd.pa() queue = {}; play(PA) end

local lastAlarm = -10
local timer = nil
local function step()
  if timer or #queue == 0 then return end
  local n = table.remove(queue, 1)
  for _, sp in ipairs(speakers()) do pcall(sp.playNote, n[1], 2, n[2]) end
  if n[3] > 0 then timer = os.startTimer(n[3]) else step() end
end

while true do
  local e, a, b = os.pullEvent()
  if e == "hollow_log" and b == "alert" then
    lastAlarm = os.clock()
    -- a lockdown already sounds the Security siren
    local siren = hollow.security and hollow.security.locked and not (cfg.security and cfg.security.siren == false)
    if not siren and os.clock() - (snd.lastAlarmPlayed or -10) > 2 then
      snd.lastAlarmPlayed = os.clock()
      queue = {} -- an alarm beats a chime that's still playing
      play(ALARM)
    end
  elseif e == "hollow_notices" then
    -- the pop-up for the same alert arrives alongside the log entry: don't chime over the alarm
    local n = hollow.notices and hollow.notices.list[1]
    if n and n.important and os.clock() - lastAlarm > 1 and #queue == 0 then play(CHIME) end
  elseif e == "hollow_sound" then
    step()
  elseif e == "timer" and a == timer then
    timer = nil
    step()
  end
end
]] },
  { path = "hollow/services/startapp.lua", data = [[
-- HollowOS service: opens an edition's main app when the computer starts (HollowOS Pocket: Base).
local p = hollow.profile
if p and p.startApp and hollow.open then
  sleep(0.2) -- let the desktop draw first
  pcall(hollow.open, p.startApp)
end
]] },
  { path = "hollow/services/storage.lua", data = [[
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
]] },
  { path = "hollow/services/timers.lua", data = [[
-- HollowOS service: countdown timers (real time, kept across restarts) and daily alarms
-- (in-game time). Each one pops up an alert when it goes off.
local cfg = hollow.config
cfg.timers = cfg.timers or {}
local list = cfg.timers
local tm = {}
hollow.timers = tm

local function now() return os.epoch("utc") / 1000 end

function tm.list() return list end
function tm.remaining(t) return math.max(0, (t.endsAt or 0) - now()) end

function tm.addCountdown(name, seconds)
  list[#list + 1] = { kind = "countdown", name = name, seconds = seconds, endsAt = now() + seconds }
  hollow.saveConfig()
  os.queueEvent("hollow_timers")
end

function tm.addAlarm(name, hour)
  list[#list + 1] = { kind = "alarm", name = name, hour = hour, lastDay = nil }
  hollow.saveConfig()
  os.queueEvent("hollow_timers")
end

function tm.remove(i)
  table.remove(list, i)
  hollow.saveConfig()
  os.queueEvent("hollow_timers")
end

function tm.restart(i)
  local t = list[i]
  if t and t.kind == "countdown" then
    t.endsAt, t.done = now() + t.seconds, nil
    hollow.saveConfig()
    os.queueEvent("hollow_timers")
  end
end

local function check()
  local changed = false
  for _, t in ipairs(list) do
    if t.kind == "countdown" and not t.done and now() >= (t.endsAt or 0) then
      t.done = true
      changed = true
      hollow.notify("Timer: " .. t.name .. " is done", 8)
    elseif t.kind == "alarm" then
      local inWindow = (os.time() - t.hour) % 24 < 0.25
      if inWindow and t.lastDay ~= os.day() then
        t.lastDay = os.day()
        changed = true
        hollow.notify("Alarm: " .. t.name, 8)
      end
    end
  end
  if changed then hollow.saveConfig() end
  os.queueEvent("hollow_timers")
end

local timer = os.startTimer(1)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    check()
    timer = os.startTimer(1)
  end
end
]] },
  { path = "hollow/services/turbines.lua", data = [=[
-- HollowOS service: watches Mekanism Industrial Turbines through their Turbine Valves
-- (peripheral "turbineValve"). One entry per turbine, however many valves it has.
-- Mekanism reports energy in joules; HollowOS shows FE (1 FE = 2.5 J, Mekanism's default).

local POLL = 1
local J_PER_FE = 2.5

local tb = { list = {}, production = 0, maxProduction = 0 }
hollow.turbines = tb

local DUMPING = { "IDLE", "DUMPING_EXCESS", "DUMPING" }
tb.DUMPING_NAMES = { IDLE = "Keep steam", DUMPING_EXCESS = "Dump extra steam", DUMPING = "Dump all steam" }

local function log(text, kind)
  if hollow.security then pcall(hollow.security.addLog, text, kind) end
end

local function valves()
  local out = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "turbineValve" then out[#out + 1] = n end
  end
  table.sort(out)
  return out
end

local function call(name, m, ...)
  local ok, v = pcall(peripheral.call, name, m, ...)
  if ok then return v end
  return nil
end

local labels = {}  -- valve name -> "Turbine 1", ... (stable while they stay connected)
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

-- Sets what the turbine does with steam it can't use: "IDLE", "DUMPING_EXCESS" or "DUMPING"
function tb.setDumping(t, mode)
  local ok, err = pcall(peripheral.call, t.name, "setDumpingMode", mode)
  if ok then t.dumping = mode; os.queueEvent("hollow_turbines") end
  return ok, err
end
function tb.nextDumping(mode)
  for i, m in ipairs(DUMPING) do if m == mode then return DUMPING[i % #DUMPING + 1] end end
  return DUMPING[1]
end

local function refresh()
  local list, total, totalMax = {}, 0, 0
  local seen = {}
  for _, n in ipairs(valves()) do
    -- several valves on one turbine report the same thing; keep one per turbine (by its size and
    -- blade count, plus the energy it holds, which only matches for the same turbine)
    local formed = call(n, "isFormed") ~= false
    local t = { name = n, formed = formed }
    if formed then
      t.energy = (tonumber(call(n, "getEnergy")) or 0) / J_PER_FE
      t.maxEnergy = (tonumber(call(n, "getMaxEnergy")) or 0) / J_PER_FE
      t.production = (tonumber(call(n, "getProductionRate")) or 0) / J_PER_FE
      t.maxProduction = (tonumber(call(n, "getMaxProduction")) or 0) / J_PER_FE
      t.flow = tonumber(call(n, "getFlowRate")) or 0
      t.maxFlow = tonumber(call(n, "getMaxFlowRate")) or 0
      t.steam = tonumber(call(n, "getSteamFilledPercentage")) or 0
      t.steamIn = tonumber(call(n, "getLastSteamInputRate")) or 0
      t.dumping = call(n, "getDumpingMode") or "IDLE"
      t.blades = tonumber(call(n, "getBlades")) or 0
      t.coils = tonumber(call(n, "getCoils")) or 0
      t.vents = tonumber(call(n, "getVents")) or 0
      t.condensers = tonumber(call(n, "getCondensers")) or 0
      local key = table.concat({ tostring(call(n, "getLength")), tostring(call(n, "getHeight")), t.blades, t.coils, math.floor(t.energy) }, "/")
      if seen[key] then t = nil else seen[key] = true end
    end
    if t then
      list[#list + 1] = t
      if t.formed then total = total + t.production; totalMax = totalMax + t.maxProduction end
    end
  end
  -- names: Turbine 1, 2, ... in the order they were found, kept while connected
  local used = {}
  for _, t in ipairs(list) do if labels[t.name] then used[labels[t.name]] = true end end
  local k = 1
  for _, t in ipairs(list) do
    if not labels[t.name] then
      while used["Turbine " .. k] do k = k + 1 end
      labels[t.name] = "Turbine " .. k
      used[labels[t.name]] = true
    end
    t.label = #list == 1 and "Turbine" or labels[t.name]
    t.spinning = (t.production or 0) > 0
    if t.formed then
      warnOnce(t.name .. "steam", t.steam > 0.95 and t.dumping == "IDLE", t.label .. ": steam tank full, the steam has nowhere to go", "alert")
      warnOnce(t.name .. "full", t.maxEnergy > 0 and t.energy >= t.maxEnergy * 0.99 and t.steamIn > 0,
        t.label .. ": energy buffer full, so it has stopped making power: take power out", "info")
    end
  end
  tb.list, tb.production, tb.maxProduction = list, total, totalMax
  os.queueEvent("hollow_turbines")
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
]=] },
  { path = "hollow/services/turtleagent.lua", data = [[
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
]] },
  { path = "hollow/services/updater.lua", data = [[
-- HollowOS service: updates HollowOS from its GitHub repo.
-- The repo has manifest.lua at its root: the version, and every file with its SHA-256.
-- An update downloads every changed file, checks each hash, and only then swaps them in.
-- /hollow/data (settings, password, logs) is never touched.

local cfg = hollow.config
cfg.update = cfg.update or {}
local uc = cfg.update

-- First start after an update: show what's new (not on a brand-new install).
if cfg.seenVersion ~= hollow.version then
  local updated = cfg.seenVersion ~= nil
  cfg.seenVersion = hollow.version
  hollow.saveConfig()
  if updated and hollow.open then pcall(hollow.open, "whatsnew") end
end
-- an edition (HollowOS Pocket) updates from its own repo
local defaultRepo = (hollow.profile and hollow.profile.repo) or "Darkmoon-Hollow-Development/HollowOS"
if not uc.repo or (hollow.profile and hollow.profile.repo and uc.repo ~= defaultRepo) then uc.repo = defaultRepo end
uc.branch = uc.branch or "main"
uc.mode = uc.mode or "auto"         -- "auto" installs, "ask" tells you, "manual" only when you check
local FIRST_CHECK = 20               -- seconds after boot
local EVERY = 6 * 3600 * 1000        -- between checks, in real-world milliseconds
local STAGE = hollow.root .. "/.update"
local BACKUP = hollow.root .. "/.backup"
cfg.updateBackup = cfg.updateBackup or BACKUP
-- the backup may be on a disk (when the computer was short of room)
if cfg.updateBackup ~= BACKUP and fs.exists(cfg.updateBackup) then BACKUP = cfg.updateBackup end

local up = {
  current = hollow.version,
  latest = nil,      -- version on GitHub, once checked
  manifest = nil,
  state = "idle",    -- idle, checking, downloading, installing, ready (restart needed), error
  message = nil,
  progress = nil,    -- { done, total }
  ready = false,
}
hollow.updater = up

-- Files come from one exact commit, so a download never mixes two versions and GitHub's
-- five-minute cache of branch files doesn't matter. `ref` is set by up.check().
local ref = nil
local function raw(path)
  return "https://raw.githubusercontent.com/" .. uc.repo .. "/" .. (ref or uc.branch) .. "/" .. path
end

local function say(state, message)
  up.state, up.message = state, message
  os.queueEvent("hollow_update")
end

-- "1.10.2" > "1.9.9"
function up.newer(a, b)
  local function parts(v) local t = {}; for n in tostring(v):gmatch("%d+") do t[#t + 1] = tonumber(n) end; return t end
  local x, y = parts(a), parts(b)
  for i = 1, math.max(#x, #y) do
    local p, q = x[i] or 0, y[i] or 0
    if p ~= q then return p > q end
  end
  return false
end

local function get(url)
  if not http then return nil, "the internet is turned off for computers on this server" end
  local ok, res, err = pcall(http.get, { url = url, binary = true,
    headers = { ["User-Agent"] = "HollowOS/" .. hollow.version } })
  if not ok then return nil, tostring(res) end
  if not res then return nil, tostring(err) end
  local body = res.readAll() or ""
  res.close()
  return body
end

local function localHash(path)
  if not fs.exists(path) or fs.isDir(path) then return nil end
  local f = fs.open(path, "rb")
  local s = f.readAll() or ""
  f.close()
  return hollow.sha256(s)
end

-- The commit the branch points at now (GitHub's API answers with just the hash).
local function latestCommit()
  if not http then return nil end
  local ok, res = pcall(http.get, { url = "https://api.github.com/repos/" .. uc.repo .. "/commits/" .. uc.branch,
    headers = { ["Accept"] = "application/vnd.github.sha", ["User-Agent"] = "HollowOS/" .. hollow.version } })
  if not ok or not res then return nil end
  local sha = (res.readAll() or ""):match("^%x+$")
  res.close()
  return sha and #sha >= 7 and sha or nil
end

-- Fetches the manifest. Returns it, or nil and why.
function up.fetchManifest()
  ref = latestCommit() -- nil: fall back to the branch
  local body, err = get(raw("manifest.lua"))
  if not body then return nil, "Couldn't reach GitHub: " .. tostring(err) end
  local m = textutils.unserialize(body)
  if type(m) ~= "table" or not m.version or type(m.files) ~= "table" then
    return nil, "The repo's manifest.lua is missing or broken"
  end
  return m
end

-- Checks GitHub. If `install` (or auto mode), installs a newer version too.
function up.check(install)
  if up.state == "checking" or up.state == "downloading" or up.state == "installing" then return end
  say("checking", "Checking " .. uc.repo .. "...")
  local m, err = up.fetchManifest()
  uc.lastCheck = os.epoch("utc")
  hollow.saveConfig()
  if not m then say("error", err); return end
  up.manifest, up.latest = m, m.version
  if up.ready then say("ready", (hollow.name or "HollowOS") .. " " .. up.installed .. " is installed. Restart to finish."); return end
  if not up.newer(m.version, up.current) then
    say("idle", (hollow.name or "HollowOS") .. " " .. up.current .. " is up to date.")
    return
  end
  if install or uc.mode == "auto" then
    up.install()
  else
    say("available", (hollow.name or "HollowOS") .. " " .. m.version .. " is available.")
    hollow.notify("Update available: HollowOS " .. m.version, 6)
  end
end

local function fileOK(path, data, want)
  return hollow.sha256(data) == want
end

-- Downloads, checks and installs the manifest's version.
function up.install()
  local m = up.manifest
  if not m then return end
  -- what's changed
  local todo = {}
  for _, f in ipairs(m.files) do
    if type(f.path) == "string" and f.path:match("^[%w_%-/%.]+$") and not f.path:find("..", 1, true)
        and (f.path:sub(1, 7) == "hollow/" or f.path == "startup.lua") and f.path:sub(1, 12) ~= "hollow/data/" then
      if localHash("/" .. f.path) ~= f.sha256 then todo[#todo + 1] = f end
    end
  end
  -- the last update's backup and any half-finished download only take up room: clear them first
  if fs.exists(STAGE) then fs.delete(STAGE) end
  if fs.exists(BACKUP) then fs.delete(BACKUP) end
  if cfg.updateBackup and fs.exists(cfg.updateBackup) then fs.delete(cfg.updateBackup) end
  BACKUP = hollow.root .. "/.backup"
  -- room needed: how much bigger the changed files get (they replace the old ones)
  local need, old = 0, 0
  for _, f in ipairs(todo) do
    local cur = fs.exists("/" .. f.path) and fs.getSize("/" .. f.path) or 0
    old = old + cur
    need = need + (f.size or 0) - cur
  end
  -- the Recycle Bin gives way first (oldest first)
  if need > fs.getFreeSpace("/") - 2048 then pcall(function() dofile("/hollow/lib/trash.lua").makeRoom(need + 4096) end) end
  local free = fs.getFreeSpace("/")
  if need > free - 2048 then
    say("error", "Not enough disk space for the update (" .. math.ceil(need / 1024) .. "K more needed, "
      .. math.floor(free / 1024) .. "K free). Delete big files you don't need (old pictures in /images, "
      .. "programs in the root folder), then press Check now.")
    return
  end
  -- download everything into memory first and check every file, so nothing changes unless all of it is good
  say("downloading", "Downloading " .. (hollow.name or "HollowOS") .. " " .. m.version .. "...")
  local got = {}
  for i, f in ipairs(todo) do
    up.progress = { done = i - 1, total = #todo }
    os.queueEvent("hollow_update")
    local data, err = get(raw(f.path))
    if not data then say("error", "Download failed (" .. f.path .. "): " .. tostring(err)); return end
    if not fileOK(f.path, data, f.sha256) then
      say("error", "Download of " .. f.path .. " didn't match its checksum. Nothing was changed.")
      return
    end
    got[i] = data
  end
  up.progress = nil

  -- swap the files in, keeping the old ones in /hollow/.backup if there's room for them
  say("installing", "Installing " .. (hollow.name or "HollowOS") .. " " .. m.version .. "...")
  local backup = fs.getFreeSpace("/") - math.max(0, need) > old + 8192
  -- no room on the computer: a disk will do
  if not backup then
    local dir = dofile("/hollow/lib/disks.lua").place("backup", old + 8192)
    if dir and dir:match("^/disk") then BACKUP = dir; backup = true end
  end
  cfg.updateBackup = BACKUP
  hollow.saveConfig()
  for i, f in ipairs(todo) do
    local dest = "/" .. f.path
    if fs.exists(dest) then
      if backup then fs.copy(dest, BACKUP .. "/" .. f.path) end
      fs.delete(dest)
    end
    local h = fs.open(dest, "wb")
    h.write(got[i])
    h.close()
    got[i] = nil
  end
  -- files the new version no longer has (apps, libraries and services only)
  local keep = {}
  for _, f in ipairs(m.files) do keep["/" .. f.path] = true end
  for _, dir in ipairs({ "/hollow/apps", "/hollow/lib", "/hollow/services" }) do
    if fs.isDir(dir) then
      for _, name in ipairs(fs.list(dir)) do
        local p = dir .. "/" .. name
        if not keep[p] and not fs.isDir(p) then
          if backup then fs.move(p, BACKUP .. p) else fs.delete(p) end
        end
      end
    end
  end
  up.ready, up.installed = true, m.version
  if hollow.security then hollow.security.addLog("HollowOS updated to " .. m.version, "ok") end
  say("ready", (hollow.name or "HollowOS") .. " " .. m.version .. " is installed. Restart to finish.")
  hollow.notify((hollow.name or "HollowOS") .. " " .. m.version .. " installed: restart to finish", 8)
  os.queueEvent("hollow_redraw")
end

-- Puts back the files the last update replaced.
function up.rollback()
  if not fs.exists(BACKUP) then return false end
  local function walk(dir)
    for _, name in ipairs(fs.list(BACKUP .. dir)) do
      local p = dir .. "/" .. name
      if fs.isDir(BACKUP .. p) then walk(p)
      else
        if fs.exists(p) then fs.delete(p) end
        fs.copy(BACKUP .. p, p)
      end
    end
  end
  walk("")
  return true
end

function up.setMode(mode) uc.mode = mode; hollow.saveConfig() end

-- Main ----------------------------------------------------------------------

local timer = os.startTimer(FIRST_CHECK)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    local due = not uc.lastCheck or os.epoch("utc") - uc.lastCheck >= EVERY
    if uc.mode ~= "manual" and due and not up.ready then up.check(false) end
    timer = os.startTimer(600) -- look again in ten minutes whether a check is due
  elseif e == "hollow_update_check" then
    up.check(a == "install")
  elseif e == "hollow_update_install" then
    up.install()
  end
end
]] },
  { path = "startup.lua", data = [[
-- HollowOS by Darkmoon Hollow Development
shell.run("/hollow/boot.lua")
]] }
}

local DISPLAY = [[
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
]]

local args = { ... }
local function col(c) if term.isColour() then term.setTextColour(c) end end

if term.isColour() then
  term.setPaletteColour(colours.purple, 0x8656F3)
  term.setPaletteColour(colours.lightBlue, 0xBFD3FF)
end
term.clear(); term.setCursorPos(1, 1)
col(colours.purple); print("Darkmoon Hollow")
col(colours.lightBlue); print("HollowOS " .. VERSION .. " installer")
col(colours.white); print()

local function keepStartup(marker)
  if fs.exists("/startup.lua") then
    local f = fs.open("/startup.lua", "r"); local s = f.readAll(); f.close()
    if not s:find(marker, 1, true) then
      if fs.exists("/startup.old.lua") then fs.delete("/startup.old.lua") end
      fs.move("/startup.lua", "/startup.old.lua")
      col(colours.lightGrey); print("Your old startup.lua was saved as startup.old.lua")
    end
  end
end

if args[1] == "display" then
  print("This sets up HollowOS Display: this computer shows the status boards a HollowOS computer sends it, on its own monitors. It needs a wireless or ender modem.")
  write("Install? (y/n) ")
  if read():lower():sub(1, 1) ~= "y" then print("Cancelled."); return end
  keepStartup("hollow-display")
  local f = fs.open("/hollow-display.lua", "w"); f.write(DISPLAY); f.close()
  f = fs.open("/startup.lua", "w"); f.write('shell.run("/hollow-display.lua")\n'); f.close()
  col(colours.lime); print("HollowOS Display installed.")
  col(colours.white)
  write("Start it now? (y/n) ")
  if read():lower():sub(1, 1) == "y" then shell.run("/hollow-display.lua") end
  return
end

if args[1] == "uninstall" then
  write("Remove HollowOS from this computer? (y/n) ")
  if read():lower():sub(1, 1) ~= "y" then print("Cancelled."); return end
  fs.delete("/hollow")
  if fs.exists("/startup.lua") then
    local f = fs.open("/startup.lua", "r"); local s = f.readAll(); f.close()
    if s:find("hollow/boot.lua", 1, true) then fs.delete("/startup.lua") end
  end
  if fs.exists("/startup.old.lua") and not fs.exists("/startup.lua") then fs.move("/startup.old.lua", "/startup.lua") end
  col(colours.lime); print("HollowOS removed. Reboot to finish.")
  return
end

if not term.isColour() then
  col(colours.white)
  print("HollowOS needs an Advanced Computer (gold).")
  return
end

local updating = fs.exists("/hollow/boot.lua")
print(updating and "This updates HollowOS. Your settings and password are kept."
               or "This installs HollowOS and makes it start when the computer boots.")
write((updating and "Update" or "Install") .. "? (y/n) ")
if read():lower():sub(1, 1) ~= "y" then print("Cancelled."); return end

-- keep an existing, non-HollowOS startup program
keepStartup("hollow/boot.lua")
-- an old update's backup and leftover downloads only take up disk space
for _, p in ipairs({ "/hollow/.backup", "/hollow/.update" }) do if fs.exists(p) then fs.delete(p) end end

local w = term.getSize()
local _, y = term.getCursorPos()
for i, file in ipairs(FILES) do
  local f = fs.open("/" .. file.path, "w")
  f.write(file.data)
  f.close()
  term.setCursorPos(1, y)
  term.clearLine()
  col(colours.lightGrey)
  write(("[%d/%d] %s"):format(i, #FILES, file.path):sub(1, w))
end
fs.makeDir("/hollow/data")
print(); print()
col(colours.lime); print("HollowOS " .. VERSION .. " installed.")
col(colours.white)
write("Reboot now? (y/n) ")
if read():lower():sub(1, 1) == "y" then os.reboot() end
