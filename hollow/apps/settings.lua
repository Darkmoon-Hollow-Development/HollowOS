-- HollowOS Settings
local ui, theme = hollow.ui, hollow.theme
local cfg = hollow.config
local rows = {}

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Settings")
  rows = {}
  local y = 3
  -- one blank line between rows when they fit, none when they don't
  local gap = (h >= 3 + 8 * 2 + 3) and 2 or 1
  local function item(id, label, value, valueCol)
    ui.fill(1, y, w, 1, theme.panel)
    local v = ui.trunc(value, math.max(4, math.floor(w / 3)))
    ui.text(2, y, ui.trunc(label, w - #v - 4), theme.text, theme.panel)
    ui.text(w - #v - 1, y, v, valueCol or theme.moon, theme.panel)
    rows[#rows + 1] = { id = id, x = 1, y = y, w = w, h = 1 }
    y = y + gap
  end
  local accentLabel = "Moonfire"
  for _, a in ipairs(theme.accents) do if a.id == theme.accentId then accentLabel = a.label end end
  item("accent", "Accent colour", accentLabel, theme.accent)
  item("label", "Computer name", os.getComputerLabel() or "(none)")
  item("user", "Username", cfg.user or "-")
  item("password", "Password", hollow.hasPassword() and "Change" or "Not set")
  item("login", "Ask for password at boot", (cfg.requireLogin and hollow.hasPassword()) and "On" or "Off")
  item("splash", "Boot splash", cfg.splash and "On" or "Off")
  local up = hollow.updater
  if up then
    local modes = { auto = "Automatic", ask = "Ask first", manual = "Only when I check" }
    item("upmode", "Updates", modes[cfg.update.mode] or "Automatic")
    local label, col = "Check now", theme.moon
    if up.ready then label, col = "Restart to finish", theme.ok
    elseif up.state == "available" then label, col = "Install " .. tostring(up.latest), theme.ok
    elseif up.state == "checking" then label = "Checking..."
    elseif up.state == "downloading" then
      label = "Downloading" .. (up.progress and (" " .. up.progress.done .. "/" .. up.progress.total) or "...")
    elseif up.state == "installing" then label = "Installing..." end
    item("update", "HollowOS " .. hollow.version, label, col)
    if up.message and y <= h then
      for _, l in ipairs(ui.wrap(up.message, w - 2)) do
        if y > h then break end
        ui.text(2, y, l, up.state == "error" and theme.err or theme.dim, theme.bg)
        y = y + 1
      end
      y = y + 1
    end
  end
  if y <= h then
    ui.text(2, y, ui.trunc("HollowOS " .. hollow.version .. " \7 Darkmoon Hollow", w - 2), theme.dim, theme.bg)
  end
end

local function changePassword()
  if hollow.hasPassword() then
    local cur = ui.prompt("Password", "Current password:", "", "\7")
    if not cur then return end
    if not hollow.checkPassword(cur) then ui.alert("Password", "That's not your current password."); return end
  end
  local pw = ui.prompt("Password", "New password (leave empty to remove it):", "", "\7")
  if not pw then return end
  if pw ~= "" then
    local again = ui.prompt("Password", "Type it again:", "", "\7")
    if again ~= pw then ui.alert("Password", "The passwords didn't match. Nothing changed."); return end
  end
  hollow.setPassword(pw)
  if pw ~= "" then cfg.requireLogin = true; hollow.saveConfig() end
  hollow.notify(pw == "" and "Password removed" or "Password changed")
end

local function act(id)
  if id == "accent" then
    local opts = {}
    for i, a in ipairs(theme.accents) do opts[i] = a.label end
    local i = ui.choose("Accent colour", opts)
    if i then hollow.setAccent(theme.accents[i].id) end
  elseif id == "label" then
    local v = ui.prompt("Computer name", "Shown on the login screen and in the world:", os.getComputerLabel() or "")
    if v then os.setComputerLabel(v ~= "" and v or nil) end
  elseif id == "user" then
    local v = ui.prompt("Username", nil, cfg.user or "")
    if v and v ~= "" then cfg.user = v; hollow.saveConfig() end
  elseif id == "password" then
    changePassword()
  elseif id == "login" then
    if not hollow.hasPassword() then
      ui.alert("No password", "Set a password first.")
    else
      cfg.requireLogin = not cfg.requireLogin
      hollow.saveConfig()
    end
  elseif id == "upmode" then
    local i = ui.choose("Updates from GitHub", { "Automatic (install by itself)", "Ask first", "Only when I check" })
    if i then hollow.updater.setMode(({ "auto", "ask", "manual" })[i]) end
  elseif id == "update" then
    local up = hollow.updater
    if up.ready then
      if ui.confirm("Restart", "Close all apps and restart to finish the update?", "Restart") then os.reboot() end
    elseif up.state == "available" then os.queueEvent("hollow_update_install")
    elseif up.state ~= "checking" and up.state ~= "downloading" and up.state ~= "installing" then
      os.queueEvent("hollow_update_check", "install")
    end
  elseif id == "splash" then
    cfg.splash = not cfg.splash
    hollow.saveConfig()
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    for _, r in ipairs(rows) do
      if ui.hit(r, x, y) then act(r.id); break end
    end
    draw()
  elseif e == "term_resize" or e == "hollow_update" then draw()
  end
end
