-- 2048 for HollowOS (from the HollowOS app store). Arrow keys or WASD, or swipe by tapping a side.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
cfg.store = cfg.store or {}
local N = 4
local grid, score, over, won
local COL = { [2] = colors.lightGray, [4] = colors.white, [8] = colors.orange, [16] = colors.orange, [32] = colors.red,
  [64] = colors.red, [128] = colors.yellow, [256] = colors.yellow, [512] = colors.lime, [1024] = colors.green, [2048] = colors.cyan }

local function empty()
  local out = {}
  for y = 1, N do for x = 1, N do if grid[y][x] == 0 then out[#out + 1] = { x, y } end end end
  return out
end
local function spawn()
  local e = empty()
  if #e == 0 then return end
  local c = e[math.random(#e)]
  grid[c[2]][c[1]] = math.random(10) == 1 and 4 or 2
end
local function reset()
  grid = {}
  for y = 1, N do grid[y] = { 0, 0, 0, 0 } end
  score, over, won = 0, false, false
  spawn(); spawn()
end

-- slide one row to the left; returns the new row and points
local function slide(row)
  local t = {}
  for _, v in ipairs(row) do if v ~= 0 then t[#t + 1] = v end end
  local out, pts, i = {}, 0, 1
  while i <= #t do
    if t[i + 1] and t[i] == t[i + 1] then
      out[#out + 1] = t[i] * 2; pts = pts + t[i] * 2
      if t[i] * 2 == 2048 then won = true end
      i = i + 2
    else out[#out + 1] = t[i]; i = i + 1 end
  end
  while #out < N do out[#out + 1] = 0 end
  return out, pts
end

local function move(dx, dy)
  local moved = false
  for k = 1, N do
    local row = {}
    for i = 1, N do
      local x, y
      if dx == -1 then x, y = i, k elseif dx == 1 then x, y = N + 1 - i, k
      elseif dy == -1 then x, y = k, i else x, y = k, N + 1 - i end
      row[i] = grid[y][x]
    end
    local new, pts = slide(row)
    score = score + pts
    for i = 1, N do
      local x, y
      if dx == -1 then x, y = i, k elseif dx == 1 then x, y = N + 1 - i, k
      elseif dy == -1 then x, y = k, i else x, y = k, N + 1 - i end
      if grid[y][x] ~= new[i] then moved = true end
      grid[y][x] = new[i]
    end
  end
  if moved then spawn() end
  if #empty() == 0 then
    over = true
    for y = 1, N do for x = 1, N do
      if (x < N and grid[y][x] == grid[y][x + 1]) or (y < N and grid[y][x] == grid[y + 1][x]) then over = false end
    end end
  end
  if score > (cfg.store.best2048 or 0) then cfg.store.best2048 = score; hollow.saveConfig() end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("2048", "score " .. score .. "  best " .. (cfg.store.best2048 or 0))
  local cw = math.max(4, math.min(8, math.floor((w - 4) / N)))
  local ch = math.max(1, math.min(4, math.floor((h - 4) / N)))
  local x0 = math.floor((w - cw * N) / 2) + 1
  local y0 = 3
  for y = 1, N do
    for x = 1, N do
      local v = grid[y][x]
      local bg = v == 0 and theme.panel or (COL[v] or colors.purple)
      local cx, cy = x0 + (x - 1) * cw, y0 + (y - 1) * ch
      ui.fill(cx, cy, cw - 1, ch > 1 and ch - 1 or 1, bg)
      if v > 0 then
        local s = tostring(v)
        ui.text(cx + math.floor((cw - 1 - #s) / 2), cy + math.floor((math.max(1, ch - 1) - 1) / 2), s, colors.black, bg)
      end
    end
  end
  local msg = over and "No moves left! Press a key or tap to play again." or (won and "2048! Keep going?" or "Arrow keys, WASD, or tap a side")
  ui.center(math.min(h, y0 + N * ch + 1), msg, over and theme.err or theme.dim, theme.bg)
end

reset()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "key" then
    if over then reset()
    elseif a == keys.left or a == keys.a then move(-1, 0)
    elseif a == keys.right or a == keys.d then move(1, 0)
    elseif a == keys.up or a == keys.w then move(0, -1)
    elseif a == keys.down or a == keys.s then move(0, 1) end
    draw()
  elseif e == "mouse_click" or e == "monitor_touch" then
    if over then reset()
    else
      local w, h = term.getSize()
      local dx, dy = x - w / 2, (y - h / 2) * 2
      if math.abs(dx) > math.abs(dy) then move(dx < 0 and -1 or 1, 0) else move(0, dy < 0 and -1 or 1) end
    end
    draw()
  elseif e == "term_resize" then draw() end
end
