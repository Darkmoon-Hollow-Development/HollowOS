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
