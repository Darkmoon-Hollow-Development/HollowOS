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
