-- Minesweeper for HollowOS (from the HollowOS app store). Left-click to dig, right-click to flag.
local ui, theme = hollow.ui, hollow.theme
local W, H, MINES = 16, 10, 20
local board, state, x0, y0, first, done, lost

local NUMCOL = { colors.lightBlue, colors.lime, colors.red, colors.blue, colors.brown, colors.cyan, colors.white, colors.gray }

local function reset()
  local w, h = term.getSize()
  W = math.min(24, math.floor((w - 2) / 2)); H = math.min(14, h - 4)
  MINES = math.floor(W * H * 0.15)
  board, state = {}, {}
  for y = 1, H do board[y], state[y] = {}, {} for x = 1, W do board[y][x] = 0; state[y][x] = "hidden" end end
  first, done, lost = true, false, false
end

local function each(x, y, fn)
  for dy = -1, 1 do for dx = -1, 1 do
    local nx, ny = x + dx, y + dy
    if (dx ~= 0 or dy ~= 0) and nx >= 1 and ny >= 1 and nx <= W and ny <= H then fn(nx, ny) end
  end end
end

local function plant(sx, sy)
  local n = 0
  while n < MINES do
    local x, y = math.random(W), math.random(H)
    if board[y][x] ~= -1 and (math.abs(x - sx) > 1 or math.abs(y - sy) > 1) then board[y][x] = -1; n = n + 1 end
  end
  for y = 1, H do for x = 1, W do
    if board[y][x] ~= -1 then
      local c = 0
      each(x, y, function(nx, ny) if board[ny][nx] == -1 then c = c + 1 end end)
      board[y][x] = c
    end
  end end
end

local function dig(x, y)
  if state[y][x] ~= "hidden" then return end
  if first then plant(x, y); first = false end
  state[y][x] = "open"
  if board[y][x] == -1 then lost, done = true, true; return end
  if board[y][x] == 0 then each(x, y, dig) end
end

local function checkWin()
  for y = 1, H do for x = 1, W do if board[y][x] ~= -1 and state[y][x] ~= "open" then return end end end
  done = true
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local flags = 0
  for y = 1, H do for x = 1, W do if state[y][x] == "flag" then flags = flags + 1 end end end
  ui.header("Minesweeper", (MINES - flags) .. " mines left")
  x0 = math.floor((w - W * 2) / 2) + 1
  y0 = 3
  for y = 1, H do
    for x = 1, W do
      local s, v = state[y][x], board[y][x]
      local cx, cy = x0 + (x - 1) * 2, y0 + y - 1
      if s == "hidden" then
        ui.text(cx, cy, (done and v == -1) and "* " or "\127\127", (done and v == -1) and theme.err or theme.panel, theme.bg)
      elseif s == "flag" then
        ui.text(cx, cy, "F ", theme.err, theme.panel)
      elseif v == -1 then
        ui.text(cx, cy, "* ", colors.white, theme.err)
      else
        ui.text(cx, cy, v == 0 and "  " or (v .. " "), NUMCOL[v] or theme.text, theme.bg)
      end
    end
  end
  local msg = lost and "Boom! Tap or press a key for a new game." or (done and "Cleared! Tap or press a key for a new game." or "Left-click: dig   Right-click: flag")
  ui.center(math.min(h, y0 + H + 1), msg, lost and theme.err or (done and theme.ok or theme.dim), theme.bg)
end

reset()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" or e == "monitor_touch" then
    if done then reset()
    else
      local gx, gy = math.floor((x - x0) / 2) + 1, y - y0 + 1
      if gx >= 1 and gy >= 1 and gx <= W and gy <= H then
        if e == "mouse_click" and a == 2 then
          if state[gy][gx] == "hidden" then state[gy][gx] = "flag" elseif state[gy][gx] == "flag" then state[gy][gx] = "hidden" end
        else dig(gx, gy); if not lost then checkWin() end end
      end
    end
    draw()
  elseif e == "key" and done then reset(); draw()
  elseif e == "term_resize" then reset(); draw() end
end
