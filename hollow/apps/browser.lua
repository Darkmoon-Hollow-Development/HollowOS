-- HollowOS Browser: a text-mode web browser.
-- Pages come in through ComputerCraft's http API, so what it can reach depends on the
-- server's CC: Tweaked http settings. No images, styles or JavaScript: just the words and links.

local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local html = dofile(hollow.root .. "/lib/html.lua")

local HOME = "hollow:home"
local SEARCH = "https://lite.duckduckgo.com/lite/?q="
local MAX_BYTES = 512 * 1024
local AGENT = "HollowOS-Browser/" .. hollow.version .. " (ComputerCraft)"

cfg.browser = cfg.browser or {}
local bc = cfg.browser
bc.bookmarks = bc.bookmarks or {
  { title = "Darkmoon Hollow", url = "https://darkmoonhollow.xyz/" },
  { title = "Darkmoon Relay (issue tracker)", url = "https://relay.darkmoonhollow.xyz/" },
  { title = "Drakmoon Chronicles", url = "https://drakmoonchronicles.com/" },
  { title = "CC: Tweaked documentation", url = "https://tweaked.cc/" },
}

local pageTheme = {
  text = theme.text, link = colors.cyan, heading = theme.accent, strong = colors.white,
  em = theme.dim, code = colors.lime, bullet = theme.accent, rule = theme.panel,
}

local page = { url = HOME, doc = nil, src = nil, kind = "html", title = "Home", scroll = 0 }
local history = {}   -- { url, scroll } of pages before this one
local loading = nil  -- url being fetched
local status = nil   -- one-off message for the status line
local btns, addr, linkHits = {}, nil, {}

-- Pages ------------------------------------------------------------------------

local function esc(s) return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end

local function homeHTML()
  local t = { "<title>Home</title><h1>HollowOS Browser</h1>",
    "<p>Type an address or a search into the bar at the top. Links are in this colour; click one to follow it.</p>",
    "<h2>Bookmarks</h2><ul>" }
  for _, b in ipairs(bc.bookmarks) do
    t[#t + 1] = '<li><a href="' .. esc(b.url) .. '">' .. esc(b.title) .. "</a></li>"
  end
  t[#t + 1] = "</ul><p>Press <b>*</b> to bookmark the page you're on (or remove it).</p>"
  t[#t + 1] = "<h2>Good to know</h2><ul><li>Text only: no images, styles or JavaScript, so web apps won't work.</li>"
  t[#t + 1] = "<li><b>Save</b> (bottom right) stores the page in /downloads: handy for Lua programs.</li>"
  t[#t + 1] = "<li>Keys: Backspace goes back, arrow keys and Page Up/Down scroll, F5 reloads.</li></ul>"
  return table.concat(t)
end

local function errorHTML(url, why, detail)
  return "<title>Can't open page</title><h1>Can't open this page</h1><p><b>" .. esc(url) .. "</b></p><p>"
    .. esc(why) .. "</p>" .. (detail and ("<p><i>" .. esc(detail) .. "</i></p>") or "")
end

-- Rendering ------------------------------------------------------------------------

local function contentWidth() local w = term.getSize(); return w - 1 end

local function layout()
  local w = contentWidth()
  local yieldFn = function() os.queueEvent("browser_yield"); os.pullEvent("browser_yield") end
  if page.kind == "text" then page.doc = html.renderText(page.src, w, pageTheme)
  else page.doc = html.render(page.src, page.url, w, pageTheme, yieldFn) end
  if page.kind == "html" then page.title = page.doc.title or page.url end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, linkHits = {}, {}
  -- toolbar
  ui.fill(1, 1, w, 1, theme.panel)
  local x = 1
  local function tool(id, label, enabled)
    local fg = enabled == false and theme.bg or theme.text
    ui.text(x, 1, " " .. label .. " ", fg, theme.panel)
    btns[id] = { x = x, y = 1, w = #label + 2, h = 1 }
    x = x + #label + 2
  end
  tool("back", "\27", #history > 0)
  tool("reload", loading and "x" or "@")
  tool("home", "H")
  local marked = false
  for _, b in ipairs(bc.bookmarks) do if b.url == page.url then marked = true end end
  tool("mark", "*")
  if marked then ui.text(btns.mark.x + 1, 1, "*", colors.yellow, theme.panel) end
  local ax = x + 1
  local aw = w - ax
  addr = { x = ax, y = 1, w = aw, h = 1 }
  ui.fill(ax, 1, aw, 1, theme.bg)
  local shown = loading or page.url
  if shown == HOME then shown = "" end
  if #shown > aw - 1 then shown = shown:sub(1, aw - 2) .. "\187" end
  ui.text(ax + 1, 1, shown ~= "" and shown or "Search or type an address", shown ~= "" and theme.text or theme.dim, theme.bg)

  -- page
  local top, rows = 2, h - 2
  local lines = page.doc and page.doc.lines or {}
  page.scroll = math.max(0, math.min(page.scroll, math.max(0, #lines - rows)))
  for i = 1, rows do
    local l = lines[i + page.scroll]
    if l then
      local cx = 1 + (l.indent or 0)
      for _, r in ipairs(l.runs) do
        ui.text(cx, top + i - 1, r.text, r.fg or theme.text, theme.bg)
        if r.link then
          linkHits[#linkHits + 1] = { x = cx, y = top + i - 1, w = #r.text, h = 1, link = r.link }
        end
        cx = cx + #r.text
      end
    end
  end
  -- scrollbar
  if #lines > rows then
    ui.fill(w, top, 1, rows, theme.panel)
    local size = math.max(1, math.floor(rows * rows / #lines))
    local pos = math.floor((rows - size) * page.scroll / math.max(1, #lines - rows) + 0.5)
    ui.fill(w, top + pos, 1, size, theme.accent)
  end

  -- status line
  ui.fill(1, h, w, 1, theme.panel)
  local left = status or (loading and ("Loading " .. loading .. "...")) or page.title or ""
  local right = ""
  if #lines > rows then right = math.min(#lines, page.scroll + rows) .. "/" .. #lines .. " " end
  local save = ui.button(w - 5, h, "Save", theme.bar, theme.text)
  btns.save = save
  ui.text(2, h, ui.trunc(left, w - #right - 10), status and theme.moon or theme.dim, theme.panel)
  ui.text(w - 6 - #right, h, right, theme.dim, theme.panel)
end

-- Loading --------------------------------------------------------------------------

local function show(url, src, kind, scroll)
  page = { url = url, src = src, kind = kind or "html", scroll = scroll or 0, title = url }
  status = "Laying out the page..."
  draw()
  layout()
  status = nil
  hollow.setTitle(ui.trunc(page.title or "Browser", 14))
end

-- Fetches url. Returns body, contentType, or nil, reason, detail.
local function fetch(url)
  if not http then return nil, "The internet is turned off for computers on this server.",
    "An admin can turn it on in CC: Tweaked's server config (http enabled)." end
  if http.checkURL then
    local ok, why = http.checkURL(url)
    if not ok then return nil, "This server doesn't allow that address.", why end
  end
  loading = url
  draw()
  http.request({ url = url, headers = { ["User-Agent"] = AGENT, ["Accept"] = "text/html,text/plain;q=0.9,*/*;q=0.5" } })
  while true do
    local e, a, b, c = os.pullEvent()
    if e == "http_success" and a == url then
      loading = nil
      local headers = b.getResponseHeaders and b.getResponseHeaders() or {}
      local body = b.readAll() or ""
      b.close()
      local ctype = ""
      for k, v in pairs(headers) do if k:lower() == "content-type" then ctype = v:lower() end end
      if #body > MAX_BYTES then body = body:sub(1, MAX_BYTES) end
      return body, ctype
    elseif e == "http_failure" and a == url then
      loading = nil
      if c then
        -- an error page (404 and so on) still has something to show
        local body = c.readAll() or ""
        local code = c.getResponseCode and c.getResponseCode()
        c.close()
        if #body > 0 then return body, "text/html", code end
      end
      return nil, "The page couldn't be loaded.", tostring(b)
    elseif e == "mouse_click" and ui.hit(btns.reload, b, c) then
      loading = nil
      return nil, "Stopped."
    elseif e == "term_resize" then
      draw()
    end
  end
end

local function looksLikeHTML(ctype, body)
  if ctype:find("html", 1, true) then return true end
  if ctype ~= "" and not ctype:find("xml", 1, true) then return false end
  return body:sub(1, 600):lower():find("<html", 1, true) or body:sub(1, 600):lower():find("<!doctype html", 1, true)
end

local function open(url, keepHistory, scroll)
  if keepHistory ~= false and page.url then
    history[#history + 1] = { url = page.url, scroll = page.scroll }
    if #history > 50 then table.remove(history, 1) end
  end
  if url == HOME then show(HOME, homeHTML(), "html", scroll); return end
  local body, ctype, detail = fetch(url)
  if not body then
    show(url, errorHTML(url, ctype or "Unknown error", detail), "html")
    return
  end
  page.raw = body
  if looksLikeHTML(ctype or "", body) then show(url, body, "html", scroll)
  elseif (ctype or ""):find("^text/") or (ctype or ""):find("json") or (ctype or ""):find("lua") or ctype == "" or (ctype or ""):find("javascript") then
    show(url, body, "text", scroll)
    page.title = url:match("([^/]+)$") or url
  else
    show(url, errorHTML(url, "This is a " .. ctype .. " file, which can't be shown as text.",
      "Press Save to store it in /downloads."), "html")
  end
  page.raw = body
end

local function go(input)
  input = input:gsub("^%s+", ""):gsub("%s+$", "")
  if input == "" then return end
  local url
  if input:match("^%a[%w+.-]*://") or input:match("^hollow:") then url = input
  elseif input:find(" ", 1, true) or not input:find(".", 1, true) then url = SEARCH .. html.urlencode(input)
  else url = "https://" .. input end
  open(url)
end

local function back()
  local prev = table.remove(history)
  if prev then open(prev.url, false, prev.scroll) end
end

local function savePage()
  if not page.raw and page.url ~= HOME then return end
  local name = (page.url:gsub("[?#].*$", ""):match("([^/]+)$") or "page")
  if not name:find(".", 1, true) then name = name .. (page.kind == "html" and ".html" or ".txt") end
  local path = ui.prompt("Save page", "Save to (a name alone goes in /downloads):", name)
  if not path or path == "" then return end
  if not path:find("/", 1, true) then path = "/downloads/" .. path end
  local f = fs.open(path, "w")
  if not f then ui.alert("Save page", "Couldn't write " .. path .. "."); return end
  f.write(page.raw or page.src or "")
  f.close()
  hollow.notify("Saved " .. path)
end

local function toggleBookmark()
  if page.url == HOME then return end
  for i, b in ipairs(bc.bookmarks) do
    if b.url == page.url then
      table.remove(bc.bookmarks, i)
      hollow.saveConfig()
      hollow.notify("Bookmark removed")
      return
    end
  end
  bc.bookmarks[#bc.bookmarks + 1] = { title = ui.trunc(page.title or page.url, 40), url = page.url }
  hollow.saveConfig()
  hollow.notify("Bookmarked")
end

-- Main -------------------------------------------------------------------------------

local start = ...
if start then go(start) else show(HOME, homeHTML()) end
draw()
while true do
  local e, a, x, y = os.pullEvent()
  local w, h = term.getSize()
  local rows = h - 2
  if e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "back" then back()
    elseif id == "reload" then open(page.url, false, page.scroll)
    elseif id == "home" then open(HOME)
    elseif id == "mark" then toggleBookmark()
    elseif id == "save" then savePage()
    elseif ui.hit(addr, x, y) then
      ui.fill(addr.x, 1, addr.w, 1, theme.bg)
      local v = ui.input(addr.x + 1, 1, addr.w - 1, { default = page.url ~= HOME and page.url or "", bg = theme.bg })
      if v then go(v) end
    else
      for _, hit in ipairs(linkHits) do
        if ui.hit(hit, x, y) then
          local url = page.doc.links[hit.link]
          if url then
            if url:find("#", 1, true) and url:gsub("#.*$", "") == page.url:gsub("#.*$", "") then
              page.scroll = 0 -- a jump within this page: go to the top
            else
              open(url)
            end
          end
          break
        end
      end
    end
    draw()
  elseif e == "mouse_scroll" then
    page.scroll = page.scroll + a * 3
    draw()
  elseif e == "key" then
    if a == keys.down then page.scroll = page.scroll + 1
    elseif a == keys.up then page.scroll = page.scroll - 1
    elseif a == keys.pageDown or a == keys.space then page.scroll = page.scroll + rows - 1
    elseif a == keys.pageUp then page.scroll = page.scroll - rows + 1
    elseif a == keys.home then page.scroll = 0
    elseif a == keys["end"] then page.scroll = 1e9
    elseif a == keys.backspace then back()
    elseif a == keys.f5 then open(page.url, false, page.scroll) end
    draw()
  elseif e == "term_resize" then
    layout()
    draw()
  end
end
