-- Dice for HollowOS (from the HollowOS app store): roll dice or flip a coin. Tap a button.
local ui, theme = hollow.ui, hollow.theme
local result, detail = "?", "Pick something to roll"
local btns = {}
local KINDS = { { "d6", 6 }, { "d20", 20 }, { "2d6", 6, 2 }, { "d100", 100 }, { "Coin" } }

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Dice")
  local y = math.floor(h / 2) - 2
  ui.fill(math.floor(w / 2) - 6, y, 13, 3, theme.panel)
  ui.center(y + 1, result, theme.moon, theme.panel)
  ui.center(y + 4, detail, theme.dim, theme.bg)
  ui.fill(1, h, w, 1, theme.panel)
  local items = {}
  for i, k in ipairs(KINDS) do items[i] = { id = i, label = k[1] } end
  btns = ui.buttonRow(2, h, items, w)
end

local function roll(i)
  local k = KINDS[i]
  if k[1] == "Coin" then
    result = math.random(2) == 1 and "Heads" or "Tails"; detail = "Coin flip"
  else
    local n, sum, parts = k[3] or 1, 0, {}
    for _ = 1, n do local r = math.random(k[2]); sum = sum + r; parts[#parts + 1] = r end
    result = tostring(sum); detail = k[1] .. (n > 1 and (": " .. table.concat(parts, " + ")) or "")
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" or e == "monitor_touch" then
    local id = ui.hitAny(btns, x, y)
    if id then
      for _ = 1, 6 do result = tostring(math.random(KINDS[id][2] or 2)); draw(); sleep(0.05) end
      roll(id); draw()
    end
  elseif e == "key" and a == keys.space then roll(1); draw()
  elseif e == "term_resize" then draw() end
end
