-- HollowOS DHD: dial the Stargate glyph by glyph, like a Dial Home Device. Press 6, 7 or 8
-- glyphs (the point of origin is added for you), then DIAL. Save puts the address in the gate's
-- address book; Book fills in an address from it. Needs the SGC dialing computer.
local ui, theme = hollow.ui, hollow.theme
local sgc = hollow.sgc
local GLYPHS = sgc and sgc.GLYPHS or {}
local addr = {}
local btns, keys_ = {}, {}

local function used(g) for _, x in ipairs(addr) do if x == g then return true end end end

-- the book entry with this address, if there is one
local function bookName()
  for _, e in ipairs((sgc and sgc.book) or {}) do
    if type(e.symbols) == "table" and #e.symbols == #addr then
      local same = true
      for i = 1, #addr do if tostring(e.symbols[i]):lower() ~= addr[i]:lower() then same = false end end
      if same then return e.name end
    end
  end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, keys_ = {}, {}
  local s = sgc and sgc.state
  local sub
  if s and s.dialing then sub = "dialing " .. s.dialing .. " " .. (s.locked or 0) .. "/" .. (s.total or "?")
  elseif s and s.open then sub = "wormhole open"
  elseif s and s.incoming then sub = "INCOMING" end
  ui.header("DHD", sub, s and s.incoming and theme.err or nil)
  if not sgc or not sgc.state then
    ui.text(2, 3, "Not connected to the gate.", theme.err, theme.bg)
    for i, l in ipairs(ui.wrap("Link the Stargate app to your SGC dialing computer first (its remote code).", w - 3)) do ui.text(2, 4 + i, l, theme.dim, theme.bg) end
    return
  end
  if not sgc.canBook() then
    for i, l in ipairs(ui.wrap("The DHD needs the SGC dialing computer. A Dial Server can only dial addresses by name: use the Stargate app.", w - 3)) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    return
  end

  -- the address so far: a box for each chevron
  local boxW = math.max(3, math.floor((w - 1) / 8))
  for i = 1, 8 do
    local x = 1 + (i - 1) * boxW
    local g = addr[i]
    local bg = g and theme.accent or theme.panel
    ui.fill(x + 1, 2, boxW - 1, 1, bg)
    ui.text(x + 1, 2, g and ui.trunc(g, boxW - 1) or ui.trunc(tostring(i), boxW - 1), g and theme.onAccent or theme.dim, bg)
  end
  local name = #addr >= 6 and bookName()
  ui.text(2, 3, ui.trunc(#addr == 0 and "Press the glyphs of an address" or (name and ("= " .. name) or (#addr .. " glyphs" .. (#addr < 6 and " (6 to 8)" or ""))), w - 2), name and theme.ok or theme.dim, theme.bg)

  -- the glyphs, in columns
  local top, bottom = 5, h - 2
  local rows = bottom - top + 1
  local cols = math.max(1, math.ceil(#GLYPHS / rows))
  local cw = math.floor((w - 1) / cols)
  local per = math.ceil(#GLYPHS / cols)
  for i, g in ipairs(GLYPHS) do
    local c, r = math.floor((i - 1) / per), (i - 1) % per
    local x, y = 2 + c * cw, top + r
    local taken = used(g)
    local label = ui.trunc(g, cw - 1)
    ui.text(x, y, label, taken and theme.dim or theme.text, taken and theme.bg or theme.panel)
    if not taken then keys_[#keys_ + 1] = { x1 = x, x2 = x + #label - 1, y = y, g = g } end
  end

  ui.fill(1, h, w, 1, theme.panel)
  local busy = s.dialing or s.open or s.incoming
  local items = {
    { id = "dial", label = "DIAL", bg = (#addr >= 6 and not busy) and theme.err or theme.bg, fg = (#addr >= 6 and not busy) and colors.white or theme.dim },
    { id = "back", label = "\27", bg = theme.bg, fg = theme.text },
    { id = "clear", label = "Clear", bg = theme.bg, fg = theme.text },
    { id = "save", label = "Save", bg = theme.bg, fg = #addr >= 6 and theme.text or theme.dim },
    { id = "book", label = "Book", bg = theme.bg, fg = theme.text },
  }
  if busy then items[#items + 1] = { id = "close", label = s.dialing and "Stop" or "Close", bg = theme.bg, fg = theme.text } end
  btns = ui.buttonRow(2, h, items, w)
end

local function act(id)
  local s = sgc and sgc.state
  if id == "back" then table.remove(addr)
  elseif id == "clear" then addr = {}
  elseif id == "dial" then
    if #addr < 6 then hollow.notify("An address needs 6 to 8 glyphs", 3); return end
    if s and (s.dialing or s.open or s.incoming) then hollow.notify("The gate is busy", 3); return end
    if hollow.security and hollow.security.locked then hollow.notify("Can't dial in a lockdown", 3); return end
    local copy = {}
    for i, g in ipairs(addr) do copy[i] = g end
    sgc.dialSymbols(copy, bookName() or "DHD")
    hollow.notify("Dialing " .. (bookName() or table.concat(copy, " ")), 3)
  elseif id == "close" then sgc.send(s and s.dialing and "abort" or "close")
  elseif id == "save" then
    if #addr < 6 then return end
    local n = ui.prompt("Save address", "A name for it in the gate's address book:", "")
    if n and n ~= "" then
      local copy = {}
      for i, g in ipairs(addr) do copy[i] = g end
      sgc.addAddress(n, copy)
    end
  elseif id == "book" then
    local list = sgc.book or {}
    if #list == 0 then sgc.fetchBook(); hollow.notify("Getting the address book...", 3); return end
    local opts = {}
    for i, e in ipairs(list) do opts[i] = e.name end
    local i = ui.choose("Fill in", opts)
    if i and type(list[i].symbols) == "table" then
      addr = {}
      for k, g in ipairs(list[i].symbols) do addr[k] = tostring(g) end
    end
  end
end

if sgc and sgc.canBook() and not sgc.book then sgc.fetchBook() end
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_sgc" or e == "hollow_sgc_book" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      for _, k in ipairs(keys_) do
        if y == k.y and x >= k.x1 and x <= k.x2 then
          if #addr < 8 then addr[#addr + 1] = k.g else hollow.notify("8 glyphs at most", 2) end
          break
        end
      end
    end
    draw()
  elseif e == "key" then
    if a == keys.backspace then table.remove(addr); draw()
    elseif a == keys.enter then act("dial"); draw() end
  end
end
