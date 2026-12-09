-- HollowOS Colony: your MineColonies colony at a glance.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local col = hollow.colony

local PAGES = {
  { id = "overview", label = "Status" },
  { id = "citizens", label = "Citizens" },
  { id = "buildings", label = "Huts" },
  { id = "requests", label = "Requests" },
  { id = "orders", label = "Work" },
}
local page = "overview"
local scroll, sel = 0, nil
local tabs, btns, rows = {}, {}, {}

local function cc() return cfg.colony end

-- "com.minecolonies.job.builder" -> "Builder"
local function jobName(c)
  if not c.work then return "unemployed" end
  local j = tostring(c.work.job or c.work.name or c.work.type or "?")
  j = j:match("([%w_]+)$") or j
  j = j:gsub("_", " ")
  return j:sub(1, 1):upper() .. j:sub(2)
end

local function bar(x, y, w, frac, colour)
  frac = math.max(0, math.min(1, frac or 0))
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * frac + 0.5), 1, colour)
end

local function drawTabs(w)
  tabs = {}
  local total = 0
  for _, p in ipairs(PAGES) do total = total + #p.label + 3 end
  if col and #col.requests > 0 then total = total + #tostring(#col.requests) + 1 end
  local short = total > w
  local x = 1
  ui.fill(1, 2, w, 1, theme.bg)
  for _, p in ipairs(PAGES) do
    local label = short and p.label:sub(1, 3) or p.label
    if p.id == "requests" and col and #col.requests > 0 then label = label .. " " .. #col.requests end
    local on = p.id == page
    local t = " " .. label .. " "
    if x + #t - 1 > w then break end
    ui.text(x, 2, t, on and theme.onAccent or theme.text, on and theme.accent or theme.panel)
    tabs[p.id] = { x = x, y = 2, w = #t, h = 1 }
    x = x + #t + 1
  end
end

local function list(w, h, items, line)
  rows = {}
  local top = 3
  local n = h - top
  scroll = math.max(0, math.min(scroll, math.max(0, #items - n)))
  for i = 1, n do
    local idx = i + scroll
    local it = items[idx]
    if not it then break end
    local y = top + i - 1
    local isSel = sel == idx
    local bg = isSel and theme.accent or ((i % 2 == 0) and theme.bg or theme.panel)
    ui.fill(1, y, w, 1, bg)
    line(it, y, bg, isSel)
    rows[#rows + 1] = { x = 1, y = y, w = w, h = 1, idx = idx }
  end
  if #items == 0 then ui.text(2, top + 1, "Nothing here.", theme.dim, theme.bg) end
end

local function drawOverview(w, h)
  local y = 4
  if col.underRaid or col.underAttack then
    ui.fill(1, y, w, 3, theme.err)
    ui.center(y + 1, col.underRaid and "RAID IN PROGRESS" or "UNDER ATTACK", colors.white, theme.err)
    y = y + 4
  end
  local function stat(label, value, colour)
    if y > h - 1 then return end
    ui.text(2, y, label, theme.dim, theme.bg)
    ui.text(w - #tostring(value), y, tostring(value), colour or theme.text, theme.bg)
    y = y + 1
  end
  local hap = tonumber(col.happiness) or 0
  ui.text(2, y, "Happiness", theme.dim, theme.bg)
  local hv = string.format("%.1f / 10", hap)
  if w >= 34 then bar(14, y, w - 14 - #hv - 2, hap / 10, hap >= 7 and theme.ok or (hap >= 4 and colors.yellow or theme.err)) end
  ui.text(w - #hv, y, hv, theme.text, theme.bg)
  y = y + 1
  stat("Citizens", col.amount .. " / " .. col.max)
  stat("Building sites", col.sites)
  stat("Open requests", #col.requests, #col.requests > 0 and colors.yellow or theme.text)
  stat("Work orders", #col.workOrders)
  y = y + 1
  local function n(k, one, many) return k .. " " .. (k == 1 and one or many) end
  local warn = {}
  if col.idle > 0 then warn[#warn + 1] = { n(col.idle, "worker", "workers") .. " idle", colors.yellow } end
  if col.hungry > 0 then warn[#warn + 1] = { n(col.hungry, "citizen", "citizens") .. " hungry", colors.orange } end
  if col.hurt > 0 then warn[#warn + 1] = { n(col.hurt, "citizen", "citizens") .. " hurt", theme.err } end
  if col.graves > 0 then warn[#warn + 1] = { n(col.graves, "grave", "graves") .. " to collect", theme.err } end
  if not col.active then warn[#warn + 1] = { "Colony inactive (no one has visited lately)", theme.dim } end
  if #warn == 0 then warn[1] = { "All good.", theme.ok } end
  for _, wv in ipairs(warn) do
    if y > h then break end
    ui.text(2, y, "\7 " .. wv[1], wv[2], theme.bg)
    y = y + 1
  end
end

local function drawCitizens(w, h)
  list(w, h, col.citizens, function(c, y, bg, isSel)
    local fg = isSel and theme.onAccent or theme.text
    local state = tostring(c.state or "?")
    local stateCol = isSel and fg or (c.isIdle and colors.yellow or (c.isAsleep and theme.dim or theme.moon))
    ui.text(2, y, ui.trunc(c.name or "?", math.floor(w * 0.4)), fg, bg)
    ui.text(math.floor(w * 0.4) + 3, y, ui.trunc(jobName(c), math.floor(w * 0.3)), isSel and fg or theme.dim, bg)
    local right = ui.trunc(state, w - math.floor(w * 0.7) - 4)
    if c.health and c.maxHealth and c.health < c.maxHealth * 0.5 then right, stateCol = "hurt", theme.err end
    ui.text(w - #right, y, right, stateCol, bg)
  end)
end

local function drawBuildings(w, h)
  list(w, h, col.buildings, function(b, y, bg, isSel)
    local fg = isSel and theme.onAccent or (b.built and theme.text or theme.dim)
    local lvl = "lvl " .. tostring(b.level or 0) .. "/" .. tostring(b.maxLevel or "?")
    if b.isWorkingOn then lvl = "building \26 " .. lvl end
    ui.text(2, y, ui.trunc(b.name or b.type or "?", w - #lvl - 4), fg, bg)
    ui.text(w - #lvl, y, lvl, isSel and fg or (b.isWorkingOn and colors.yellow or theme.moon), bg)
  end)
end

local function drawRequests(w, h)
  list(w, h - 1, col.requests, function(r, y, bg, isSel)
    local fg = isSel and theme.onAccent or theme.text
    local count = tostring(r.count or 1) .. "x "
    local target = ui.trunc(tostring(r.target or ""), math.floor(w * 0.35))
    ui.text(2, y, count, isSel and fg or colors.yellow, bg)
    ui.text(2 + #count, y, ui.trunc(col.label(r), w - #count - #target - 5), fg, bg)
    ui.text(w - #target, y, target, isSel and fg or theme.dim, bg)
    if col.wasSent(r) then ui.text(1, y, "\26", theme.ok, bg) end
  end)
  ui.fill(1, h, w, 1, theme.panel)
  local items = {}
  local req = sel and col.requests[sel]
  if req and hollow.storage and not hollow.storage.err then
    local name = req.items and req.items[1] and req.items[1].name
    local have = name and hollow.storage.amount(name) or 0
    items[#items + 1] = { id = "send", label = "Send (" .. have .. ")", bg = have > 0 and theme.accent or theme.bar, fg = have > 0 and theme.onAccent or theme.dim }
  end
  local to = cc().sendTo and (cc().sendTo:match(":(.+)$") or cc().sendTo) or ("bridge " .. cc().sendSide)
  items[#items + 1] = { id = "side", label = "To: " .. to, bg = theme.bar, fg = theme.text }
  if #col.requests > 0 and hollow.storage and not hollow.storage.err then
    items[#items + 1] = { id = "sendall", label = "Send all", bg = theme.ok, fg = colors.black }
  end
  items[#items + 1] = { id = "auto", label = "Auto: " .. (cc().autoSend and "on" or "off"), bg = theme.bar, fg = cc().autoSend and theme.ok or theme.text }
  btns = ui.buttonRow(2, h, items, w)
end

local function drawOrders(w, h)
  list(w, h, col.workOrders, function(o, y, bg, isSel)
    local fg = isSel and theme.onAccent or theme.text
    local what = tostring(o.workOrderType or ""):lower()
    what = what == "build" and "build" or (what == "upgrade" and "upgrade" or (what == "repair" and "repair" or (what == "remove" and "remove" or what)))
    local right = (o.isClaimed and "claimed" or "waiting")
    ui.text(2, y, ui.trunc((o.buildingName or o.type or "?") .. " \26 lvl " .. tostring(o.targetLevel or "?"), w - #right - #what - 6), fg, bg)
    ui.text(w - #right - #what - 2, y, what, isSel and fg or theme.dim, bg)
    ui.text(w - #right, y, right, isSel and fg or (o.isClaimed and theme.ok or colors.yellow), bg)
  end)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, rows = {}, {}
  if not col then
    ui.header("Colony")
    ui.text(2, 3, "The colony service isn't running.", theme.err, theme.bg)
    return
  end
  if col.err then
    ui.header("Colony")
    ui.text(2, 3, col.err, theme.err, theme.bg)
    local help = ui.wrap("Place an Advanced Peripherals Colony Integrator inside your MineColonies colony and connect it to this computer: touching it, or through wired modems. You need to be an officer or owner of the colony.", w - 3)
    for i, l in ipairs(help) do ui.text(2, 4 + i, l, theme.dim, theme.bg) end
    return
  end
  ui.header(col.name or "Colony", (col.underRaid or col.underAttack) and "UNDER ATTACK" or (col.style or ""))
  if col.underRaid or col.underAttack then
    local t = "UNDER ATTACK"
    ui.text(w - #t, 1, t, theme.err, theme.panel)
  end
  drawTabs(w)
  if page == "overview" then drawOverview(w, h)
  elseif page == "citizens" then drawCitizens(w, h)
  elseif page == "buildings" then drawBuildings(w, h)
  elseif page == "requests" then drawRequests(w, h)
  elseif page == "orders" then drawOrders(w, h) end
end

local function act(id)
  if id == "send" then
    local req = sel and col.requests[sel]
    if req then
      local n, err = col.send(req)
      hollow.notify(n and ("Sent " .. n .. " " .. col.label(req)) or ("Not sent: " .. tostring(err)), 4)
    end
  elseif id == "sendall" then
    local s, c = col.sendAll()
    hollow.notify("Sent " .. s .. " request" .. (s == 1 and "" or "s") .. (c > 0 and (", crafting " .. c .. " more") or ""), 5)
  elseif id == "auto" then
    if not cc().autoSend and not ui.confirm("Auto-send",
      "Send every request's items from Refined Storage to " .. col.target()
      .. " as soon as the colony asks?", "Turn on") then return end
    cc().autoSend = not cc().autoSend
    hollow.saveConfig()
  elseif id == "side" then
    -- inventories on the network first (best: a rack in the Warehouse), then the bridge's sides
    local opts, vals = {}, {}
    local invs = hollow.storage and hollow.storage.inventories and hollow.storage.inventories() or {}
    for _, n in ipairs(invs) do
      local t = tostring(peripheral.getType(n))
      local kind = (n:find("rack") or t:find("rack")) and "Warehouse rack " or ((n:find("stash") or t:find("stash")) and "Stash " or "")
      opts[#opts + 1] = kind .. n; vals[#vals + 1] = { to = n }
    end
    for _, sd in ipairs({ "up", "down", "north", "south", "east", "west" }) do
      opts[#opts + 1] = "RS Bridge side: " .. sd; vals[#vals + 1] = { side = sd }
    end
    local i = ui.choose("Send requested items to", opts)
    if i then
      cc().sendTo = vals[i].to
      cc().picked = true
      if vals[i].side then cc().sendSide = vals[i].side end
      hollow.saveConfig()
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_colony" or e == "hollow_storage" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local tab = ui.hitAny(tabs, x, y)
    if tab then page, scroll, sel = tab, 0, nil
    else
      local id = ui.hitAny(btns, x, y)
      if id then act(id)
      else
        sel = nil
        for _, r in ipairs(rows) do if ui.hit(r, x, y) then sel = r.idx end end
      end
    end
    draw()
  elseif e == "mouse_scroll" then
    scroll = math.max(0, scroll + a)
    draw()
  end
end
