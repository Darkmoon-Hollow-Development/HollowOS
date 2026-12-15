-- HollowOS Demo: a pretend Stargate, in place of the link to a real dialing computer.
-- Same hollow.sgc as the real service, so the Stargate app, the boards and the pocket work as usual:
-- dialing locks a chevron a second, a wormhole stays open for 38 seconds, the iris opens and
-- closes, and every few minutes another gate dials in.

local cfg = hollow.config
cfg.gateFavs = cfg.gateFavs or {}
cfg.sgcCode = cfg.sgcCode or "demo"

local NAMES = { "Earth (SGC)", "Abydos", "Chulak", "Dakara", "Atlantis", "Tollana", "Langara", "Vis Uban",
  "Argos", "Cimmeria", "P3X-888", "Othala", "Kheb", "Heliopolis" }
local OPEN_FOR = 38

local link = {
  state = nil, err = nil, server = 0, kind = "sgc", updated = nil, stale = false,
  stats = { sent = 0, answered = 0, late = 0, missed = 0, lastReply = 0.05 },
  history = {}, demo = true,
}
hollow.sgc = link

local g = { status = "IDLE", iris = "OPENED", energy = 7.2e6, maxEnergy = 1e7 }
local nextIncoming = os.clock() + 150

function link.isFav(n) return cfg.gateFavs[n] == true end
function link.toggleFav(n)
  cfg.gateFavs[n] = (not cfg.gateFavs[n]) or nil
  hollow.saveConfig()
  os.queueEvent("hollow_sgc")
end
function link.names()
  local favs, rest = {}, {}
  for _, n in ipairs(NAMES) do
    if cfg.gateFavs[n] then favs[#favs + 1] = n else rest[#rest + 1] = n end
  end
  for _, n in ipairs(rest) do favs[#favs + 1] = n end
  return favs
end
-- the address book with glyphs and worlds, for the DHD, Gate Book and Gate Network map
local GLYPHS = {
  "Andromeda", "Aquarius", "Aries", "Auriga", "Bootes", "Cancer", "Canis Minor", "Capricornus", "Centaurus",
  "Cetus", "Corona Australis", "Crater", "Equuleus", "Eridanus", "Gemini", "Hydra", "Leo", "Leo Minor", "Libra",
  "Lynx", "Microscopium", "Monoceros", "Norma", "Orion", "Pegasus", "Perseus", "Pisces", "Piscis Austrinus",
  "Sagittarius", "Scorpius", "Sculptor", "Scutum", "Serpens Caput", "Sextans", "Taurus", "Triangulum", "Virgo",
}
link.GLYPHS = GLYPHS
link.kind = "sgc"
local function makeBook()
  local book = {}
  for i, n in ipairs(NAMES) do
    local sym = {}
    for k = 1, 6 do sym[k] = GLYPHS[(i * 7 + k * 5) % #GLYPHS + 1] end
    local dim = (i <= 3) and "minecraft:overworld" or ("demo:" .. n:lower():gsub("[^%w]+", "_"))
    book[#book + 1] = { name = n, symbols = sym, dim = dim, x = (i * 397) % 4000 - 2000, z = (i * 811) % 4000 - 2000 }
  end
  return book
end
link.book = makeBook()
link.home = { name = "Earth (SGC)", dim = "minecraft:overworld", x = 0, z = 0 }
function link.canBook() return true end
function link.fetchBook() os.queueEvent("hollow_sgc_book") end
function link.addAddress(name, symbols)
  NAMES[#NAMES + 1] = name
  link.book[#link.book + 1] = { name = name, symbols = symbols, dim = "demo:" .. name:lower():gsub("[^%w]+", "_") }
  hollow.notify("Added to the gate's address book", 3)
  os.queueEvent("hollow_sgc_book")
end
function link.dialSymbols(symbols, label)
  link.send("dial", label or "DHD")
end

function link.connected() return true end
function link.title() return "Demo Stargate" end
function link.diagnostics() return "demo: no real gate" end

local function note(text, kind)
  table.insert(link.history, 1, { text = text, kind = kind or "info", time = textutils.formatTime(os.time(), false), at = os.clock() })
  while #link.history > 30 do table.remove(link.history) end
end

local function snapshot()
  local open = g.status == "OPEN" or g.status == "INCOMING"
  local left = g.until_ and math.max(0, math.ceil(g.until_ - os.clock())) or nil
  return {
    status = g.status == "OPEN" and "WORMHOLE ESTABLISHED" or (g.status == "INCOMING" and "OFFWORLD ACTIVATION" or g.status),
    iris = g.iris, energy = g.energy, maxEnergy = g.maxEnergy,
    dialing = g.status == "DIALING" and g.target or nil, locked = g.locked or 0, total = g.status == "DIALING" and 7 or nil,
    incoming = g.status == "INCOMING", open = open,
    message = open and left and string.format("OPEN %d:%02d", math.floor(left / 60), left % 60) or nil,
    detail = g.status == "IDLE" and "Gate idle. Pick an address to dial." or nil,
    names = NAMES,
  }
end

local function publish()
  local before = link.state
  link.state = snapshot()
  link.updated = os.clock()
  os.queueEvent("hollow_sgc")
  local wasIn, nowIn = before and before.incoming, link.state.incoming
  if nowIn and not wasIn then os.queueEvent("hollow_sgc_incoming") end
  local wasOpen = before and (before.open or before.incoming)
  if wasOpen and not (link.state.open or link.state.incoming) then os.queueEvent("hollow_sgc_closed") end
end

local function close(why)
  if g.status == "OPEN" or g.status == "INCOMING" then
    note(g.status == "INCOMING" and "Incoming wormhole closed" or "Wormhole closed", "info")
  end
  g.status, g.target, g.locked, g.until_ = "IDLE", nil, 0, nil
  link.lastTarget = nil
  if why then note(why, "info") end
end

function link.send(cmd, name)
  link.stats.sent = link.stats.sent + 1
  link.stats.answered = link.stats.answered + 1
  if cmd == "dial" and name then
    if g.status ~= "IDLE" then hollow.notify("Gate: busy", 3); return end
    g.status, g.target, g.locked, g.nextLock = "DIALING", name, 0, os.clock() + 1
    link.lastTarget = name
    note("Dialing out: " .. name, "dial")
  elseif cmd == "abort" then
    if g.status == "DIALING" then close("Dialing stopped") end
  elseif cmd == "close" then
    close()
  elseif cmd == "iris" then
    local closing = not g.iris:find("CLOS")
    g.iris = closing and "CLOSING" or "OPENING"
    g.irisDone = os.clock() + 1.5
    g.irisTo = closing and "CLOSED" or "OPENED"
  end
  publish()
end

local function tick()
  local t = os.clock()
  -- the gate's power slowly recharges and is used by wormholes
  if g.status == "OPEN" then g.energy = math.max(0, g.energy - 4000) else g.energy = math.min(g.maxEnergy, g.energy + 2500) end
  if g.irisDone and t >= g.irisDone then
    g.iris, g.irisDone = g.irisTo, nil
    note("Iris " .. g.iris:lower(), g.iris == "CLOSED" and "warn" or "info")
  end
  if g.status == "DIALING" and t >= g.nextLock then
    g.locked = g.locked + 1
    g.nextLock = t + 1
    if g.locked >= 7 then
      g.status, g.until_ = "OPEN", t + OPEN_FOR
      note("Wormhole open to " .. g.target, "ok")
    end
  elseif (g.status == "OPEN" or g.status == "INCOMING") and g.until_ and t >= g.until_ then
    close()
  elseif g.status == "IDLE" and t >= nextIncoming then
    g.status, g.until_ = "INCOMING", t + 25
    note("Incoming wormhole", "alert")
    nextIncoming = t + 240 + math.random(0, 120)
  end
  publish()
end

note("Demo gate ready", "info")
publish()
local timer = os.startTimer(0.5)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    pcall(tick)
    timer = os.startTimer(0.5)
  end
end
