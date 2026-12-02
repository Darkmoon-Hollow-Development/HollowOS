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
