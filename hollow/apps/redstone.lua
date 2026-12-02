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
