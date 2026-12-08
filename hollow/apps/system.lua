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
