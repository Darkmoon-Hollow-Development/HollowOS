-- HollowOS Stargate: remote control for the Stargate Command dialing computer (sgc.lua).
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local link = hollow.sgc

local sel, scroll = 1, 0
local showLog = false
local btns, listY, listH = {}, 0, 0
local setupBtn

local function setCode()
  local code = ui.prompt("Code or PIN",
    "SGC program: the remote code set with K on the dialing computer. Dial Server: its PIN (from 'dialserver config', 1234 at first).", "", "\7")
  if code and code ~= "" then
    cfg.sgcCode = code
    hollow.saveConfig()
    os.queueEvent("hollow_sgc_reset")
  end
end

local function fe(n)
  if not n then return "?" end
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fk", n / 1e3) end
  return tostring(math.floor(n))
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local s = link and link.state
  ui.header("Stargate", (link and link.server) and (link.title() .. " #" .. link.server) or "")
  btns, setupBtn = {}, nil

  if not link then
    ui.text(2, 3, "The Stargate link service isn't running.", theme.err, theme.bg)
    return
  end

  if not s then
    ui.text(2, 3, "Not connected", theme.text, theme.bg)
    local lines = ui.wrap(link.err or "Connecting...", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 3 + i, l, theme.dim, theme.bg) end
    local y = 5 + #lines
    if link.server or link.stats.sent > 0 then
      ui.text(2, y, ui.trunc("Link: #" .. tostring(link.server or "?") .. "  " .. link.diagnostics(), w - 2), theme.moon, theme.bg)
      y = y + 1
    end
    local help = ui.wrap("Works with both dialing programs. If the dialing computer runs 'sgc', open it and press K "
      .. "to set a remote code. In Eclipse Gate's Stargate Command base that's the computer labelled 'Stargate "
      .. "Command' under the big screen on the control room's south wall, not the SGC Stations by the window. If it "
      .. "runs 'dialserver', use its PIN. The two computers talk through modems: wired on the same cable, or wireless or ender.", w - 3)
    for i, l in ipairs(help) do if y + i <= h - 2 then ui.text(2, y + i, l, theme.dim, theme.bg) end end
    setupBtn = ui.button(2, h, cfg.sgcCode and "Change code/PIN" or "Set code or PIN")
    return
  end

  -- status row
  local status = tostring(s.status or "?"):upper()
  local bg, fg = theme.panel, theme.text
  if s.destruct then bg, fg = theme.err, colors.white; status = "SELF-DESTRUCT T-" .. s.destruct
  elseif s.incoming then bg, fg = theme.err, colors.white
  elseif s.dialing then bg, fg = colors.yellow, colors.black
  elseif s.open then bg, fg = colors.lightBlue, colors.black end
  ui.fill(1, 2, w, 1, bg)
  ui.text(2, 2, ui.trunc(status, w - 2), fg, bg)
  if link.stale and link.updated then
    local t = "last heard " .. math.floor(os.clock() - link.updated) .. "s ago"
    if #status + #t + 4 <= w then ui.text(w - #t, 2, t, fg, bg) end
  end

  local iris = tostring(s.iris or "?"):upper()
  ui.text(2, 3, "Iris", theme.dim, theme.bg)
  ui.text(8, 3, ui.trunc(iris, 14), iris:find("CLOSED") and colors.orange or theme.text, theme.bg)
  if s.energy and s.maxEnergy and s.maxEnergy > 0 and w >= 34 then
    local bw = math.max(6, w - 34)
    local t = fe(s.energy) .. " FE"
    ui.text(23, 3, "Power", theme.dim, theme.bg)
    ui.fill(29, 3, bw, 1, theme.panel)
    ui.fill(29, 3, math.floor(bw * math.min(1, s.energy / s.maxEnergy) + 0.5), 1, theme.accent)
    ui.text(w - #t, 3, t, theme.text, theme.bg)
  end
  local line4
  if s.dialing then line4 = "Dialing " .. tostring(s.dialing) .. "  " .. (s.locked or 0) .. "/" .. (s.total or "?")
  else line4 = tostring(s.detail or s.message or "") end
  ui.text(2, 4, ui.trunc(line4, w - 2), s.dialing and colors.yellow or theme.moon, theme.bg)

  -- address book, or recent activity
  ui.fill(1, 5, w, 1, theme.panel)
  ui.text(2, 5, showLog and "Recent activity" or "Address book", theme.dim, theme.panel)
  if showLog then
    local hist = link.history or {}
    local cnt = #hist .. (#hist == 1 and " event" or " events")
    ui.text(w - #cnt, 5, cnt, theme.dim, theme.panel)
    listY, listH = 6, h - 6
    local COL = { alert = theme.err, ok = theme.ok, dial = colors.yellow, warn = colors.orange, info = theme.text }
    for i = 1, listH do
      local e = hist[i]
      if not e then break end
      ui.text(2, listY + i - 1, e.time, theme.dim, theme.bg)
      ui.text(3 + #e.time, listY + i - 1, ui.trunc(e.text, w - 3 - #e.time), COL[e.kind] or theme.text, theme.bg)
    end
    if #hist == 0 then ui.text(3, listY, "Nothing yet since HollowOS started.", theme.dim, theme.bg) end
  else
  local names = link.names()
  local cnt = #names .. " gates"
  ui.text(w - #cnt, 5, cnt, theme.dim, theme.panel)
  listY, listH = 6, h - 6
  sel = math.max(1, math.min(sel, #names))
  if sel <= scroll then scroll = sel - 1 elseif sel > scroll + listH then scroll = sel - listH end
  for i = 1, listH do
    local idx = i + scroll
    local n = names[idx]
    if n then
      local isSel = idx == sel
      ui.fill(1, listY + i - 1, w, 1, isSel and theme.accent or theme.bg)
      local fav = link.isFav(n)
      if fav then ui.text(1, listY + i - 1, "*", colors.yellow, isSel and theme.accent or theme.bg) end
      ui.text(3, listY + i - 1, ui.trunc(n, w - 4), isSel and theme.onAccent or theme.text, isSel and theme.accent or theme.bg)
    end
  end
  if #names == 0 then ui.text(3, listY, "No addresses on the dialing computer.", theme.dim, theme.bg) end
  end

  ui.fill(1, h, w, 1, theme.panel)
  local busy = s.dialing or s.open or s.incoming
  btns = ui.buttonRow(2, h, {
    { id = "dial", label = "Dial", bg = busy and theme.bg or theme.ok, fg = busy and theme.dim or colors.black },
    { id = "iris", label = "Iris", bg = colors.orange, fg = colors.black },
    { id = "close", label = "Close", bg = theme.err, fg = colors.white },
    { id = "abort", label = "Stop", bg = colors.yellow, fg = colors.black },
    { id = "log", label = showLog and "Addresses" or "Log", bg = theme.bg, fg = theme.text },
    { id = "fav", label = "*", bg = theme.bg, fg = colors.yellow },
    { id = "code", label = "Code", bg = theme.bg, fg = theme.text },
  }, w)
end

local function act(id)
  local s = link.state
  if id == "fav" then
    local n = link.names()[sel]
    if n then link.toggleFav(n); hollow.notify(link.isFav(n) and ("Starred " .. n) or ("Unstarred " .. n), 2) end
  elseif id == "dial" then
    local n = link.names()[sel]
    if n and ui.confirm("Dial", "Dial " .. n .. "?", "Dial") then
      link.send("dial", n)
      hollow.notify("Dialing " .. n)
    end
  elseif id == "iris" then link.send("iris")
  elseif id == "close" then
    if ui.confirm("Close gate", "Shut down the wormhole?", "Close", true) then link.send("close") end
  elseif id == "abort" then link.send("abort")
  elseif id == "log" then showLog = not showLog
  elseif id == "code" then setCode()
  end
end

draw()
local timer = os.startTimer(1)
while true do
  local e, a, x, y = os.pullEvent()
  local w, h = term.getSize()
  if e == "hollow_sgc" or e == "term_resize" then draw()
  elseif e == "timer" and a == timer then draw(); timer = os.startTimer(1)
  elseif e == "mouse_click" then
    if setupBtn and ui.hit(setupBtn, x, y) then setCode()
    else
      local id = ui.hitAny(btns, x, y)
      if id then act(id)
      elseif not showLog and y >= listY and y < listY + listH then sel = y - listY + 1 + scroll end
    end
    draw()
  elseif e == "mouse_scroll" then
    scroll = math.max(0, scroll + a)
    local names = link.state and link.state.names or {}
    scroll = math.min(scroll, math.max(0, #names - listH))
    draw()
  elseif e == "key" then
    if a == keys.down then sel = sel + 1
    elseif a == keys.up then sel = math.max(1, sel - 1)
    elseif a == keys.enter then act("dial")
    elseif a == keys.f then act("fav") end
    draw()
  end
end
