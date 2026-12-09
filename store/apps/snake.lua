-- Snake for HollowOS (from the HollowOS app store). Arrow keys or WASD; tap a side to turn.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
cfg.store = cfg.store or {}
local best = cfg.store.snakeBest or 0
local w, h = term.getSize()
local top = 1 -- the title bar is row 1; the field is rows 2 to h
local snake, dir, food, alive, score, speed

local function placeFood()
  repeat
    food = { x = math.random(1, w), y = math.random(top + 1, h) }
    local hit = false
    for _, s in ipairs(snake) do if s.x == food.x and s.y == food.y then hit = true end end
  until not hit
end

local function reset()
  w, h = term.getSize()
  snake = { { x = math.floor(w / 2), y = math.floor(h / 2) } }
  dir = { 1, 0 }
  score, alive, speed = 0, true, 0.15
  placeFood()
end

local function draw()
  ui.clear(theme.bg)
  ui.header("Snake", "score " .. score .. "  best " .. best)
  ui.text(food.x, food.y, "\4", colors.red, theme.bg)
  for i, s in ipairs(snake) do ui.text(s.x, s.y, i == 1 and "@" or "o", i == 1 and colors.lime or colors.green, theme.bg) end
  if not alive then
    ui.center(math.floor(h / 2), " Game over: " .. score .. " ", colors.white, theme.err)
    ui.center(math.floor(h / 2) + 2, "Press a key or tap to play again", theme.dim, theme.bg)
  end
end

local function turn(dx, dy)
  if dx ~= -dir[1] or dy ~= -dir[2] then dir = { dx, dy } end
end

reset()
draw()
local timer = os.startTimer(speed)
while true do
  local e, a, x, y = os.pullEvent()
  if e == "timer" and a == timer then
    if alive then
      local hd = snake[1]
      local n = { x = hd.x + dir[1], y = hd.y + dir[2] }
      if n.x < 1 or n.x > w or n.y <= top or n.y > h then alive = false end
      for _, s in ipairs(snake) do if s.x == n.x and s.y == n.y then alive = false end end
      if alive then
        table.insert(snake, 1, n)
        if n.x == food.x and n.y == food.y then
          score = score + 1
          speed = math.max(0.06, speed - 0.004)
          placeFood()
        else
          table.remove(snake)
        end
      elseif score > best then
        best = score; cfg.store.snakeBest = best; hollow.saveConfig()
      end
      draw()
    end
    timer = os.startTimer(speed)
  elseif e == "key" then
    if not alive then reset(); draw()
    elseif a == keys.up or a == keys.w then turn(0, -1)
    elseif a == keys.down or a == keys.s then turn(0, 1)
    elseif a == keys.left or a == keys.a then turn(-1, 0)
    elseif a == keys.right or a == keys.d then turn(1, 0) end
  elseif e == "mouse_click" or e == "monitor_touch" then
    if not alive then reset(); draw()
    else
      local hd = snake[1]
      if dir[1] ~= 0 then turn(0, y < hd.y and -1 or 1) else turn(x < hd.x and -1 or 1, 0) end
    end
  elseif e == "term_resize" then reset(); draw()
  end
end
