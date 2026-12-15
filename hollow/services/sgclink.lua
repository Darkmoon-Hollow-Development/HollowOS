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
