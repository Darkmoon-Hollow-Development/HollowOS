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
