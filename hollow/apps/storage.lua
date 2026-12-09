-- HollowOS Storage: browse a Refined Storage network through an Advanced Peripherals RS Bridge.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local rs = hollow.storage

local query = ""
local onlyWatched = false
local sel, scroll = nil, 0
local shown = {}
local btns, listY, listH = {}, 4, 0

local function short(n)
  if not n then return "?" end
  if n >= 1e9 then return string.format("%.1fG", n / 1e9) end
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e4 then return string.format("%.1fk", n / 1e3) end
  return tostring(math.floor(n))
end

local function filter()
  shown = {}
  local q = query:lower()
  if onlyWatched then
    for _, w in ipairs(cfg.storage.watch) do
      local it = rs.byName[w.name] or { name = w.name, label = w.label or w.name, amount = 0 }
      if q == "" or it.label:lower():find(q, 1, true) then shown[#shown + 1] = it end
    end
  else
    for _, it in ipairs(rs.items) do
      if q == "" or it.label:lower():find(q, 1, true) or it.name:lower():find(q, 1, true) then
        shown[#shown + 1] = it
      end
    end
  end
  if sel and not shown[sel] then sel = nil end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Storage", rs and (rs.name or "") or "")
  btns = {}
  if not rs or rs.err then
    ui.text(2, 3, rs and rs.err or "The storage service isn't running.", theme.err, theme.bg)
    local lines = ui.wrap("Place an RS Bridge (Advanced Peripherals) touching your Refined Storage network, and connect it to this computer: next to it, or through wired modems.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 4 + i, l, theme.dim, theme.bg) end
    return
  end
  -- summary
  local parts = {}
  if rs.maxEnergy and rs.maxEnergy > 0 then parts[#parts + 1] = "Energy " .. short(rs.energy) .. "/" .. short(rs.maxEnergy) end
  if rs.total and rs.total > 0 then parts[#parts + 1] = "Items " .. short(rs.used) .. "/" .. short(rs.total)
  else parts[#parts + 1] = #rs.items .. " kinds" end
  ui.text(2, 2, ui.trunc(table.concat(parts, "   "), w - 2), theme.moon, theme.bg)
  -- search line
  ui.fill(1, 3, w, 1, theme.panel)
  if query == "" then ui.text(2, 3, "Type to search", theme.dim, theme.panel)
  else ui.text(2, 3, ui.trunc("Search: " .. query, w - 14), theme.text, theme.panel) end
  local mode = onlyWatched and "Watched" or "All"
  btns.mode = ui.button(w - #mode - 2, 3, mode, theme.bar, theme.text)
  btns.mode.id = "mode"

  filter()
  listY, listH = 4, h - 4
  for i = 1, listH do
    local idx = i + scroll
    local it = shown[idx]
    if not it then break end
    local y = listY + i - 1
    local isSel = idx == sel
    local low = rs.low[it.name]
    local bg = isSel and theme.accent or theme.bg
    local fg = isSel and theme.onAccent or (low and theme.err or theme.text)
    ui.fill(1, y, w, 1, bg)
    local mark = rs.isWatched(it.name) and "\4" or " "
    ui.text(1, y, mark, isSel and fg or colors.yellow, bg)
    local amt = short(it.amount)
    ui.text(3, y, ui.trunc(it.label, w - #amt - 5), fg, bg)
    ui.text(w - #amt, y, amt, isSel and fg or (low and theme.err or theme.moon), bg)
  end
  if #shown == 0 then
    ui.text(3, listY, onlyWatched and "Nothing watched yet. Select an item and press Watch." or "No items match.", theme.dim, theme.bg)
  end

  ui.fill(1, h, w, 1, theme.panel)
  local it = sel and shown[sel]
  if it then
    local r = ui.buttonRow(2, h, {
      { id = "export", label = "Export" },
      { id = "craft", label = "Craft", bg = theme.bg, fg = theme.text },
      { id = "watch", label = rs.isWatched(it.name) and "Unwatch" or "Watch", bg = theme.bg, fg = colors.yellow },
    }, w)
    for k, v in pairs(r) do btns[k] = v end
  else
    ui.text(2, h, #shown .. " shown", theme.dim, theme.panel)
  end
end

local function act(id)
  local it = sel and shown[sel]
  if id == "mode" then onlyWatched = not onlyWatched; sel, scroll = nil, 0; return end
  if not it then return end
  if id == "export" then
    local n = tonumber(ui.prompt("Export " .. it.label, "How many? (" .. it.amount .. " stored)", "64") or "")
    if not n or n <= 0 then return end
    local dirs = { "up", "down", "north", "south", "east", "west" }
    local i = ui.choose("Into the chest on the bridge's...", dirs)
    if not i then return end
    local moved, err = rs.export(it.name, math.floor(n), dirs[i])
    hollow.notify(moved > 0 and ("Exported " .. moved .. " " .. it.label) or ("Export failed" .. (err and (": " .. err) or "")), 4)
  elseif id == "craft" then
    local n = tonumber(ui.prompt("Craft " .. it.label, "How many?", "1") or "")
    if not n or n <= 0 then return end
    local ok, err = rs.craft(it.name, math.floor(n))
    hollow.notify(ok and ("Crafting " .. n .. " " .. it.label) or ("Can't craft" .. (err and (": " .. err) or "")), 4)
  elseif id == "watch" then
    if rs.isWatched(it.name) then rs.setWatch(it.name, it.label, false)
    else
      local min = ui.prompt("Watch " .. it.label, "Warn when it drops below (empty = just show it on the board):", "")
      if min == nil then return end
      local auto = false
      if tonumber(min) and it.craftable ~= false then
        auto = ui.confirm("Auto-craft", "When it drops below " .. tonumber(min) .. ", ask the network to craft it back up? (It needs a pattern for it.)", "Auto-craft")
      end
      rs.setWatch(it.name, it.label, tonumber(min), auto)
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  local w, h = term.getSize()
  if e == "hollow_storage" or e == "term_resize" then draw()
  elseif e == "char" then query = query .. a; sel, scroll = nil, 0; draw()
  elseif e == "key" then
    if a == keys.backspace then query = query:sub(1, -2); sel, scroll = nil, 0
    elseif a == keys.down then sel = math.min(#shown, (sel or 0) + 1)
    elseif a == keys.up then sel = math.max(1, (sel or 2) - 1) end
    if sel then
      if sel <= scroll then scroll = sel - 1 elseif sel > scroll + listH then scroll = sel - listH end
    end
    draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    elseif y >= listY and y < listY + listH then
      local idx = y - listY + 1 + scroll
      sel = shown[idx] and idx or nil
    end
    draw()
  elseif e == "mouse_scroll" then
    scroll = math.max(0, math.min(math.max(0, #shown - listH), scroll + a))
    draw()
  end
end
