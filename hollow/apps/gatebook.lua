-- HollowOS Gate Book: every Stargate address, with its glyphs, world and place. Your gate's own
-- address book, plus the ones your other bases share (HollowOS computers with the same network
-- code). Tap one to dial it, see its glyphs, star it, or copy another base's address into yours.
local ui, theme = hollow.ui, hollow.theme
local sgc = hollow.sgc
local net = hollow.net
local rows, btns = {}, {}
local scroll, filter = 0, "all"

local function shortDim(d)
  if not d then return nil end
  return (tostring(d):gsub("^.*:", ""):gsub("_", " "))
end
local function key(symbols)
  if type(symbols) ~= "table" then return "" end
  local t = {}
  for i = 1, math.min(6, #symbols) do t[i] = tostring(symbols[i]):lower() end
  return table.concat(t, ",")
end

-- { name, symbols, dim, x, z, mine = true | from = "Base label" }
local function collect()
  local out, have = {}, {}
  for _, e in ipairs((sgc and sgc.book) or {}) do
    out[#out + 1] = { name = e.name, symbols = e.symbols, dim = e.dim, x = e.x, z = e.z, mine = true }
    have[key(e.symbols)] = true
  end
  for _, b in pairs((net and net.gatebooks) or {}) do
    for _, e in ipairs(b.book or {}) do
      local k = key(e.symbols)
      if not have[k] then
        have[k] = true
        out[#out + 1] = { name = e.name, symbols = e.symbols, dim = e.dim, x = e.x, z = e.z, from = b.label }
      end
    end
  end
  table.sort(out, function(a, b)
    local fa, fb = sgc and sgc.isFav(a.name), sgc and sgc.isFav(b.name)
    if fa ~= fb then return fa end
    return a.name:lower() < b.name:lower()
  end)
  local shown = {}
  for _, e in ipairs(out) do
    if filter == "all" or (filter == "mine" and e.mine) or (filter == "shared" and e.from) then shown[#shown + 1] = e end
  end
  return shown, out
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  rows, btns = {}, {}
  local list, all = collect()
  ui.header("Gate Book", #all > 0 and (#all .. " addresses") or nil)
  if not sgc or not sgc.state then
    ui.text(2, 3, "Not connected to the gate.", theme.err, theme.bg)
  elseif not sgc.canBook() then
    for i, l in ipairs(ui.wrap("The Gate Book needs the SGC dialing computer: a Dial Server only sends names.", w - 3)) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
  elseif sgc.bookOld then
    for i, l in ipairs(ui.wrap("Your dialing computer's SGC program is too old to send its address book. Update it (run its installer again).", w - 3)) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
  elseif #list == 0 then
    ui.text(2, 3, sgc.book and "No addresses here." or "Getting the address book...", theme.dim, theme.bg)
  end
  local per = h - 3
  scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
  for i = 1, per do
    local e = list[i + scroll]
    if not e then break end
    local y = 2 + i
    local fav = sgc and sgc.isFav(e.name)
    local right = e.from and ("from " .. e.from) or (shortDim(e.dim) or "")
    ui.text(2, y, fav and "*" or " ", colors.yellow, theme.bg)
    ui.text(4, y, ui.trunc(e.name, w - #right - 6), e.from and colors.lightBlue or theme.text, theme.bg)
    ui.text(w - #right, y, right, theme.dim, theme.bg)
    rows[#rows + 1] = { y = y, e = e }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local function tab(id, label) return { id = id, label = label, bg = filter == id and theme.accent or theme.bg, fg = filter == id and theme.onAccent or theme.text } end
  btns = ui.buttonRow(2, h, { tab("all", "All"), tab("mine", "This gate"), tab("shared", "Other bases"), { id = "refresh", label = "Refresh", bg = theme.bg, fg = theme.text } }, w)
end

local function open(e)
  local glyphs = type(e.symbols) == "table" and table.concat(e.symbols, ", ") or "?"
  local opts, acts = {}, {}
  opts[#opts + 1] = "Dial " .. e.name; acts[#acts + 1] = "dial"
  if e.from then opts[#opts + 1] = "Add to this gate's book"; acts[#acts + 1] = "add" end
  if e.mine then opts[#opts + 1] = (sgc.isFav(e.name) and "Unstar" or "Star (keep at the top)"); acts[#acts + 1] = "fav" end
  opts[#opts + 1] = "Glyphs: " .. glyphs; acts[#acts + 1] = "glyphs"
  local where = shortDim(e.dim)
  if where then
    opts[#opts + 1] = "In " .. where .. (e.x and (" at X " .. e.x .. ", Z " .. e.z) or ""); acts[#acts + 1] = "none"
  end
  local i = ui.choose(e.name, opts)
  if not i then return end
  local a = acts[i]
  if a == "dial" then
    local s = sgc.state
    if s and (s.dialing or s.open or s.incoming) then ui.alert("The gate is busy", "Close the wormhole first."); return end
    if hollow.security and hollow.security.locked then ui.alert("Lockdown", "Can't dial in a lockdown."); return end
    if e.mine then sgc.send("dial", e.name) else sgc.dialSymbols(e.symbols, e.name) end
    hollow.notify("Dialing " .. e.name, 3)
  elseif a == "add" then sgc.addAddress(e.name, e.symbols)
  elseif a == "fav" then sgc.toggleFav(e.name)
  elseif a == "glyphs" then ui.alert(e.name, glyphs .. "\n\n(then the point of origin)")
  end
end

if sgc and sgc.canBook() then sgc.fetchBook() end
draw()
while true do
  local ev, a, x, y = os.pullEvent()
  if ev == "hollow_sgc_book" or ev == "hollow_gatebooks" or ev == "term_resize" then draw()
  elseif ev == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif ev == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "refresh" then if sgc and sgc.canBook() then sgc.fetchBook() end
    elseif id then filter, scroll = id, 0
    else
      for _, r in ipairs(rows) do if r.y == y then open(r.e); break end end
    end
    draw()
  end
end
