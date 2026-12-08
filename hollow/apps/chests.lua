-- HollowOS Chests: storage without Refined Storage. Every chest, barrel or other inventory on this
-- computer's wired network, searched together; pull items into one "output" chest.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
cfg.chests = cfg.chests or {}
local cc = cfg.chests

local items, invs = {}, {}     -- items: { name, label, count, where = { {inv, slot, count}, ... } }
local slotsUsed, slotsTotal = 0, 0
local search, scroll, sel = "", 0, nil
local rows, btns, searchBox = {}, {}, nil
local scanning = false

local SKIP = { rsBridge = true, rs_bridge = true, meBridge = true, me_bridge = true, colonyIntegrator = true }

local function pretty(id)
  local n = (id:match(":(.+)$") or id):gsub("_", " ")
  return (n:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end

local function short(name)
  return name:match(":(.+)$") or name
end

local function scan()
  scanning = true
  local byName = {}
  items, invs = {}, {}
  slotsUsed, slotsTotal = 0, 0
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.hasType(n, "inventory") and not SKIP[peripheral.getType(n)] then
      local okL, list = pcall(peripheral.call, n, "list")
      local okS, size = pcall(peripheral.call, n, "size")
      if okL and type(list) == "table" then
        invs[#invs + 1] = n
        if n ~= cc.output then
          slotsTotal = slotsTotal + (okS and size or 0)
          for slot, it in pairs(list) do
            slotsUsed = slotsUsed + 1
            local e = byName[it.name]
            if not e then
              e = { name = it.name, label = pretty(it.name), count = 0, where = {} }
              byName[it.name] = e
              items[#items + 1] = e
            end
            e.count = e.count + it.count
            e.where[#e.where + 1] = { inv = n, slot = slot, count = it.count }
          end
        end
      end
    end
  end
  table.sort(items, function(a, b) return a.count > b.count end)
  scanning = false
end

local function filtered()
  if search == "" then return items end
  local q, out = search:lower(), {}
  for _, it in ipairs(items) do
    if it.label:lower():find(q, 1, true) or it.name:find(q, 1, true) then out[#out + 1] = it end
  end
  return out
end

local function fmt(n)
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e4 then return string.format("%.1fk", n / 1e3) end
  return tostring(n)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local info = #invs .. " inventor" .. (#invs == 1 and "y" or "ies")
  if slotsTotal > 0 then info = info .. ", " .. math.floor(slotsUsed / slotsTotal * 100) .. "% full" end
  ui.header("Chests", info)
  -- search
  ui.fill(2, 3, w - 2, 1, theme.panel)
  ui.text(3, 3, search ~= "" and search or "Type to search...", search ~= "" and theme.text or theme.dim, theme.panel)
  searchBox = { x = 2, y = 3, w = w - 2, h = 1 }
  rows = {}
  local list = filtered()
  local top, bottom = 5, h - 1
  local per = bottom - top + 1
  scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
  if scanning then ui.text(3, top, "Scanning...", theme.dim, theme.bg)
  elseif #invs == 0 then
    for i, l in ipairs(ui.wrap("No chests found. Put a wired modem on each chest or barrel, cable them to this computer and right-click each modem so it turns red.", w - 3)) do
      ui.text(2, top + i - 1, l, theme.dim, theme.bg)
    end
  elseif #list == 0 then ui.text(3, top, search ~= "" and "Nothing matches." or "The chests are empty.", theme.dim, theme.bg) end
  for i = 1, per do
    local it = list[i + scroll]
    if not it or scanning then break end
    local y = top + i - 1
    local on = sel == it.name
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, w, 1, bg)
    local c = fmt(it.count)
    ui.text(2, y, ui.trunc(it.label, w - #c - 4), on and theme.onAccent or theme.text, bg)
    ui.text(w - #c, y, c, on and theme.onAccent or theme.moon, bg)
    rows[#rows + 1] = { name = it.name, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local bItems = { { id = "rescan", label = "Rescan" } }
  bItems[#bItems + 1] = { id = "output", label = "Output: " .. (cc.output and short(cc.output) or "set"), bg = theme.bar, fg = theme.text }
  if sel then bItems[#bItems + 1] = { id = "get", label = "Get", bg = theme.ok, fg = colors.black } end
  btns = ui.buttonRow(2, h, bItems, w)
end

local function getItem()
  local it
  for _, x in ipairs(items) do if x.name == sel then it = x end end
  if not it then return end
  if not cc.output or not peripheral.isPresent(cc.output) then
    ui.alert("Get", "Pick an output chest first (Output: set). That's where items you take go.")
    return
  end
  local want = tonumber(ui.prompt("Get " .. it.label, "How many? (you have " .. it.count .. ")", tostring(math.min(64, it.count))))
  if not want or want < 1 then return end
  local moved = 0
  for _, wh in ipairs(it.where) do
    if moved >= want then break end
    local ok, n = pcall(peripheral.call, wh.inv, "pushItems", cc.output, wh.slot, want - moved)
    if ok and n then moved = moved + n end
  end
  if moved == 0 then hollow.notify("Couldn't move any: is the output chest full, or on another network?", 5)
  else hollow.notify("Moved " .. moved .. " " .. it.label .. " to " .. short(cc.output)) end
  scan()
end

local function pickOutput()
  if #invs == 0 then return end
  local opts, vals = { "None" }, { false }
  for _, n in ipairs(invs) do opts[#opts + 1] = n; vals[#vals + 1] = n end
  local i = ui.choose("Output chest (items you take go here)", opts)
  if not i then return end
  cc.output = vals[i] or nil
  hollow.saveConfig()
  scan()
end

draw()
scan()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "char" then search = search .. a; scroll = 0; draw()
  elseif e == "key" then
    if a == keys.backspace then search = search:sub(1, -2); scroll = 0; draw()
    elseif a == keys.delete then search = ""; draw()
    elseif a == keys.enter and sel then getItem(); draw() end
  elseif e == "paste" then search = search .. a; draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "rescan" then scanning = true; draw(); scan()
    elseif id == "output" then pickOutput()
    elseif id == "get" then getItem()
    elseif ui.hit(searchBox, x, y) then search = ""
    else
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then sel = (sel == r.name) and nil or r.name end end
    end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif e == "peripheral" or e == "peripheral_detach" then scan(); draw()
  elseif e == "term_resize" then draw()
  end
end
