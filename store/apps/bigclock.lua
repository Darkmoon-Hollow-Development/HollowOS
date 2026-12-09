-- Big Clock for HollowOS (from the HollowOS app store): the time in big digits. Good on a monitor.
local ui, theme = hollow.ui, hollow.theme
local DIGITS = {
  ["0"] = { "###", "# #", "# #", "# #", "###" }, ["1"] = { " # ", "## ", " # ", " # ", "###" },
  ["2"] = { "###", "  #", "###", "#  ", "###" }, ["3"] = { "###", "  #", " ##", "  #", "###" },
  ["4"] = { "# #", "# #", "###", "  #", "  #" }, ["5"] = { "###", "#  ", "###", "  #", "###" },
  ["6"] = { "###", "#  ", "###", "# #", "###" }, ["7"] = { "###", "  #", "  #", " # ", " # " },
  ["8"] = { "###", "# #", "###", "# #", "###" }, ["9"] = { "###", "# #", "###", "  #", "###" },
  [":"] = { " ", "#", " ", "#", " " }, [" "] = { " ", " ", " ", " ", " " },
}
local real = false -- false: Minecraft time; true: real-world time (UTC)

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local t = real and os.date("!%H:%M") or textutils.formatTime(os.time(), true)
  if #t == 4 then t = "0" .. t end
  -- width of the digits at scale s
  local function width(s) local n = 0; for c in t:gmatch(".") do n = n + (#DIGITS[c][1] + 1) * s end; return n end
  local s = 1
  while width(s + 1) <= w - 2 and 5 * (s + 1) <= h - 4 do s = s + 1 end
  local x = math.floor((w - width(s)) / 2) + 1
  local y = math.floor((h - 5 * s) / 2)
  for c in t:gmatch(".") do
    local g = DIGITS[c] or DIGITS[" "]
    for r = 1, 5 do
      for k = 1, #g[r] do
        if g[r]:sub(k, k) == "#" then ui.fill(x + (k - 1) * s, y + (r - 1) * s, s, s, theme.accent) end
      end
    end
    x = x + (#g[1] + 1) * s
  end
  local sub = real and "Real time (UTC)" or ("Minecraft day " .. os.day())
  ui.center(math.min(h, y + 5 * s + 1), sub .. "  (tap to switch)", theme.dim, theme.bg)
end

draw()
local timer = os.startTimer(1)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then draw(); timer = os.startTimer(1)
  elseif e == "mouse_click" or e == "monitor_touch" then real = not real; draw()
  elseif e == "term_resize" then draw() end
end
