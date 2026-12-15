-- HollowOS SPS: Mekanism Supercritical Phase Shifters. Polonium in, antimatter out, and how fast.
local mk = hollow.mek
local theme = hollow.theme
local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end

dofile(hollow.root .. "/lib/devview.lua")(hollow)({
  title = "SPS", event = "hollow_mek",
  empty = "No SPS yet. Put an SPS Port in a Supercritical Phase Shifter's wall and connect it to this computer: touching it, or through wired modems (right-click each modem so it turns red).",
  list = function() return mk and mk.sps or {} end,
  status = function(s)
    if not s.formed then return "NOT FORMED", theme.text, theme.panel end
    if s.output > 0.95 then return "FULL", colors.white, colors.orange end
    if s.rate > 0 then return "RUNNING", colors.black, colors.magenta end
    if s.input < 0.01 then return "NO POLONIUM", theme.text, theme.panel end
    return "IDLE", theme.text, theme.panel
  end,
  rows = function(s)
    if not s.formed then return { { text = "Finish building it: the port can't see a whole SPS." } } end
    local r = {
      { "Making", string.format("%.3f mB/t", s.rate), nil },
      { "Polonium", pct(s.input), s.input, colors.lime },
      { "Antimatter", pct(s.output), s.output, colors.magenta },
    }
    if s.antimatter then r[#r + 1] = { "Stored", string.format("%.1f mB", s.antimatter), nil } end
    if s.rate > 0 and s.antimatter and s.outputCap and s.outputCap > s.antimatter then
      local secs = (s.outputCap - s.antimatter) / s.rate / 20
      r[#r + 1] = { "Full in", secs > 3600 and string.format("%.1f h", secs / 3600) or (math.floor(secs / 60) .. " min"), nil }
    end
    r[#r + 1] = { "" }
    if s.coils then r[#r + 1] = { text = s.coils .. " supercharged coils" } end
    if s.rate == 0 and s.input > 0.01 then r[#r + 1] = { text = "It has polonium but isn't running: it needs a lot of power through its coils.", colour = colors.orange } end
    if s.input < 0.01 then r[#r + 1] = { text = "Out of polonium: feed it from your fission reactor's waste (through a Thermal Evaporation Plant and isotopic centrifuge).", colour = colors.orange } end
    return r
  end,
  act = function() end,
  rename = function(s, n) mk.rename(s.name, n) end,
}, ...)
