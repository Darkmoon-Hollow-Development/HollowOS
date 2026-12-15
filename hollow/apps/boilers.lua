-- HollowOS Boilers: Mekanism Thermoelectric Boilers. Temperature, how much water it's boiling
-- (and the most it can), and its water, steam and coolant tanks. Tap the name to rename it.
local mk = hollow.mek
local theme = hollow.theme
local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end
local function short(n)
  n = n or 0
  if n >= 1e6 then return string.format("%.2fM", n / 1e6) end
  if n >= 1e4 then return string.format("%.1fk", n / 1e3) end
  return tostring(math.floor(n + 0.5))
end

dofile(hollow.root .. "/lib/devview.lua")(hollow)({
  title = "Boilers", event = "hollow_mek",
  empty = "No boilers yet. Put a Boiler Valve in a Thermoelectric Boiler's wall and connect it to this computer: touching it, or through wired modems (right-click each modem so it turns red).",
  list = function() return mk and mk.boilers or {} end,
  status = function(b)
    if not b.formed then return "NOT FORMED", theme.text, theme.panel end
    if b.boil > 0 and b.water < 0.1 then return "WATER LOW", colors.white, theme.err end
    if b.steam > 0.95 then return "STEAM FULL", colors.white, colors.orange end
    if b.boil > 0 then return "BOILING", colors.black, colors.lightBlue end
    return "IDLE", theme.text, theme.panel
  end,
  rows = function(b)
    if not b.formed then return { { text = "Finish building it: the valve can't see a whole boiler." } } end
    local r = {
      { "Boiling", short(b.boil) .. " / " .. short(b.maxBoil) .. " mB/t", b.maxBoil > 0 and b.boil / b.maxBoil or 0, colors.cyan },
      { "Temperature", math.floor(b.temp) .. " K", math.min(1, b.temp / 2000), b.temp > 1500 and colors.orange or theme.ok },
      { "Water", pct(b.water), b.water, b.water < 0.1 and theme.err or colors.blue },
      { "Steam", pct(b.steam), b.steam, b.steam > 0.95 and colors.orange or colors.lightGray },
    }
    if b.heated then r[#r + 1] = { "Hot coolant", pct(b.heated), b.heated, colors.red } end
    if b.cooled then r[#r + 1] = { "Coolant out", pct(b.cooled), b.cooled, colors.lightBlue } end
    r[#r + 1] = { "" }
    local more = {}
    if b.superheaters then more[#more + 1] = b.superheaters .. " superheating elements" end
    if b.capacity then more[#more + 1] = "can boil " .. short(b.capacity) .. " mB/t" end
    if #more > 0 then r[#r + 1] = { text = table.concat(more, ", ") } end
    if b.boil > 0 and b.water < 0.1 then r[#r + 1] = { text = "It's running out of water: pump more in, or it stops making steam.", colour = colors.orange }
    elseif b.steam > 0.95 then r[#r + 1] = { text = "The steam has nowhere to go: connect a turbine, or take steam out.", colour = colors.orange }
    elseif b.formed and b.boil == 0 and b.temp < 373 then r[#r + 1] = { text = "Too cold to boil: it needs heat (a fission reactor's hot coolant, or resistive heaters).", colour = colors.orange } end
    return r
  end,
  act = function() end,
  rename = function(b, n) mk.rename(b.name, n) end,
}, ...)
