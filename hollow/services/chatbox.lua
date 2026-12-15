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
