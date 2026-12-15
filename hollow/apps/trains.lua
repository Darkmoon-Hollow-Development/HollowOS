-- HollowOS Trains: Create train stations connected to this computer. Which train is at each
-- station, arriving or on its way, its schedule, and a log of arrivals and departures.
-- Tap a station to rename it or its train, or to send the train somewhere.
local ui, theme = hollow.ui, hollow.theme
local cr = hollow.create
local btns, rows = {}, {}
local page = "stations" -- or "log"
local scroll = 0

local function status(s)
  if s.present then return "TRAIN HERE", colors.black, colors.lime end
  if s.imminent then return "ARRIVING", colors.black, colors.yellow end
  if s.enroute then return "ON ITS WAY", colors.black, colors.lightBlue end
  return "EMPTY", theme.text, theme.panel
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, rows = {}, {}
  if not cr then ui.header("Trains"); ui.text(2, 3, "The Create service isn't running.", theme.err, theme.bg); return end
  local list = cr.stations
  if page == "log" then
    ui.header("Trains", "arrivals and departures")
    local per = h - 3
    scroll = math.max(0, math.min(scroll, math.max(0, #cr.log - per)))
    if #cr.log == 0 then ui.text(2, 3, "Nothing yet.", theme.dim, theme.bg) end
    for i = 1, per do
      local l = cr.log[i + scroll]
      if not l then break end
      ui.text(2, 2 + i, l.time, theme.dim, theme.bg)
      ui.text(3 + #l.time, 2 + i, ui.trunc(l.station .. ": " .. l.text, w - #l.time - 3), theme.text, theme.bg)
    end
  else
    ui.header("Trains", #list > 0 and (#list .. " station" .. (#list == 1 and "" or "s")) or nil)
    if #list == 0 then
      local text = "No train stations yet. Put a ComputerCraft computer (or a wired modem) against a Create Train Station: it shows up here, with the train that's there or on its way."
      for i, l in ipairs(ui.wrap(text, w - 3)) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    end
    local per = math.floor((h - 3) / 3)
    scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
    local y = 3
    for i = scroll + 1, #list do
      if y + 1 > h - 1 then break end
      local s = list[i]
      local st, fg, bg = status(s)
      ui.fill(1, y, w, 1, theme.panel)
      ui.text(2, y, ui.trunc(s.station, w - #st - 5), theme.text, theme.panel)
      ui.text(w - #st - 1, y, " " .. st .. " ", fg, bg)
      local line
      if s.train then
        line = s.train
        if s.present and s.stops and #s.stops > 0 then line = line .. "  \26 " .. table.concat(s.stops, ", ") end
        if s.present and not s.hasSchedule then line = line .. "  (no schedule)" end
      elseif s.assembling then line = "Assembly mode"
      else line = "Waiting for a train" end
      ui.text(2, y + 1, ui.trunc(line, w - 2), s.train and theme.text or theme.dim, theme.bg)
      rows[#rows + 1] = { y1 = y, y2 = y + 1, s = s }
      y = y + 3
    end
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "stations", label = "Stations", bg = page == "stations" and theme.accent or theme.bg, fg = page == "stations" and theme.onAccent or theme.text },
    { id = "log", label = "Log", bg = page == "log" and theme.accent or theme.bg, fg = page == "log" and theme.onAccent or theme.text },
    { id = "arrivals", label = "Pop-ups: " .. (hollow.config.create.arrivals and "on" or "off"), bg = theme.bg, fg = theme.text },
  }
  btns = ui.buttonRow(2, h, items, w)
end

-- every station name HollowOS knows, for picking where to send a train
local function knownStations(except)
  local names, seen = {}, {}
  for _, s in ipairs(cr.stations) do
    if s.station ~= except and not seen[s.station] then seen[s.station] = true; names[#names + 1] = s.station end
  end
  for _, l in ipairs(cr.log) do
    if l.station ~= except and not seen[l.station] then seen[l.station] = true; names[#names + 1] = l.station end
  end
  return names
end

local function sendMenu(s)
  local route = {}
  while true do
    local opts = knownStations()
    opts[#opts + 1] = "Type a station's name..."
    local title = #route == 0 and "Send " .. (s.train or "the train") .. " to" or ("Then (" .. table.concat(route, ", ") .. ")")
    if #route > 0 then opts[#opts + 1] = "That's all: go" end
    local i = ui.choose(title, opts)
    if not i then return end
    local pick = opts[i]
    if pick == "That's all: go" then break end
    if pick == "Type a station's name..." then
      pick = ui.prompt("Station", "The station's name, exactly as in Create:", "")
      if not pick or pick == "" then return end
    end
    route[#route + 1] = pick
  end
  local how = ui.choose(table.concat(route, ", "), { "Once", "Over and over" })
  if not how then return end
  local ok, err = cr.sendTrain(s, route, 5, how == 2)
  if ok then hollow.notify((s.train or "The train") .. " is off to " .. route[1], 4)
  else ui.alert("Couldn't send it", tostring(err)) end
end

local function stationMenu(s)
  local opts = {}
  local acts = {}
  if s.present then
    opts[#opts + 1] = "Send " .. (s.train or "the train") .. " somewhere"; acts[#acts + 1] = "send"
    opts[#opts + 1] = "Rename the train"; acts[#acts + 1] = "train"
  end
  opts[#opts + 1] = "Rename the station"; acts[#acts + 1] = "station"
  if s.present and s.stops and #s.stops > 0 then
    opts[#opts + 1] = "Its schedule: " .. table.concat(s.stops, ", ") .. (s.cyclic and " (repeats)" or ""); acts[#acts + 1] = "none"
  end
  local i = ui.choose(s.station, opts)
  if not i then return end
  local a = acts[i]
  if a == "send" then sendMenu(s)
  elseif a == "train" then
    local n = ui.prompt("Rename train", "A new name for " .. (s.train or "the train") .. ":", s.train or "")
    if n and n ~= "" then local ok, err = cr.renameTrain(s, n); if not ok then ui.alert("Couldn't rename it", tostring(err)) end end
  elseif a == "station" then
    local n = ui.prompt("Rename station", "A new name for this station:", s.station)
    if n and n ~= "" then local ok, err = cr.renameStation(s, n); if not ok then ui.alert("Couldn't rename it", tostring(err)) end end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_create" or e == "term_resize" then draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "stations" or id == "log" then page, scroll = id, 0
    elseif id == "arrivals" then
      hollow.config.create.arrivals = not hollow.config.create.arrivals
      hollow.saveConfig()
    elseif not id and page == "stations" then
      for _, r in ipairs(rows) do
        if y >= r.y1 and y <= r.y2 then stationMenu(r.s); break end
      end
    end
    draw()
  end
end
