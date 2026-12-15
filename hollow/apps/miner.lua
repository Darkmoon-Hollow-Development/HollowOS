-- HollowOS Digital Miner: Mekanism Digital Miners. Running or not, blocks left to mine, the area it
-- mines, power; start, stop, reset, and change its radius, height range and silk touch.
local ui, theme = hollow.ui, hollow.theme
local mk = hollow.mek
local function pct(f) return math.floor((f or 0) * 100 + 0.5) .. "%" end

dofile(hollow.root .. "/lib/devview.lua")(hollow)({
  title = "Digital Miner", event = "hollow_mek",
  empty = "No Digital Miners yet. Connect one to this computer: touching it, or through wired modems (right-click each modem so it turns red).",
  list = function() return mk and mk.miners or {} end,
  status = function(m)
    if m.running then return "MINING", colors.black, colors.lime end
    if m.toMine == 0 and m.state and tostring(m.state):upper():find("FINISH") then return "FINISHED", colors.black, colors.lightBlue end
    return "STOPPED", theme.text, theme.panel
  end,
  rows = function(m)
    local r = {
      { "Blocks left", tostring(m.toMine), nil },
      { "Power", pct(m.energy), m.energy, m.energy < 0.1 and theme.err or colors.yellow },
    }
    if m.usage then r[#r + 1] = { "Uses", math.floor(m.usage + 0.5) .. " FE/t", nil } end
    if m.radius then r[#r + 1] = { "Radius", m.radius .. " blocks (" .. (m.radius * 2 + 1) .. " wide)", nil } end
    if m.minY and m.maxY then r[#r + 1] = { "Height", "Y " .. m.minY .. " to " .. m.maxY, nil } end
    if m.silk ~= nil then r[#r + 1] = { "Silk touch", m.silk and "on" or "off", nil } end
    if m.state then r[#r + 1] = { "State", (tostring(m.state):lower():gsub("_", " ")), nil } end
    if not m.running and m.toMine == 0 then
      r[#r + 1] = { "" }
      r[#r + 1] = { text = "Nothing left to mine with its filters. Reset it to search again, or change its area or filters." }
    end
    return r
  end,
  buttons = function(m)
    local b = {}
    if m.running then b[#b + 1] = { id = "stop", label = "Stop", bg = theme.err, fg = colors.white }
    else b[#b + 1] = { id = "start", label = "Start", bg = theme.ok, fg = colors.black } end
    b[#b + 1] = { id = "reset", label = "Reset", bg = theme.bg, fg = theme.text }
    b[#b + 1] = { id = "area", label = "Area", bg = theme.bg, fg = theme.text }
    return b
  end,
  act = function(id, m)
    local function try(method, ...)
      local ok, err = mk.minerDo(m, method, ...)
      if not ok then ui.alert(m.label, "Couldn't do that: " .. tostring(err)) end
      return ok
    end
    if id == "start" then try("start")
    elseif id == "stop" then try("stop")
    elseif id == "reset" then
      if ui.confirm("Reset", "Stop " .. m.label .. " and search its area again?", "Reset") then try("reset") end
    elseif id == "area" then
      while true do
        local i = ui.choose(m.label, {
          "Radius: " .. tostring(m.radius),
          "Lowest Y: " .. tostring(m.minY),
          "Highest Y: " .. tostring(m.maxY),
          "Silk touch: " .. (m.silk and "on" or "off"),
        })
        if not i then return end
        if m.running then ui.alert(m.label, "Stop it first: the area can't change while it's mining."); return end
        if i == 4 then
          if try("setSilkTouch", not m.silk) then m.silk = not m.silk end
        else
          local what = ({ "Radius (blocks around the miner)", "Lowest Y to mine", "Highest Y to mine" })[i]
          local cur = ({ m.radius, m.minY, m.maxY })[i]
          local v = tonumber(ui.prompt(m.label, what .. ":", tostring(cur or "")) or "")
          if v then
            local method = ({ "setRadius", "setMinY", "setMaxY" })[i]
            if try(method, math.floor(v)) then
              if i == 1 then m.radius = math.floor(v) elseif i == 2 then m.minY = math.floor(v) else m.maxY = math.floor(v) end
            end
          end
        end
      end
    end
  end,
  rename = function(m, n) mk.rename(m.name, n) end,
}, ...)
