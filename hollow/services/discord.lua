-- HollowOS service: posts alerts to a Discord channel through a webhook.
-- Everything important already goes through the security log (lockdowns, sensors, wormholes,
-- raids, SCRAMs, low power or stock, updates); this forwards those entries.

local cfg = hollow.config
cfg.discord = cfg.discord or {}
local dc = cfg.discord
dc.level = dc.level or "alerts"   -- "alerts" (red entries only) or "all"

local queue = {}
local dis = { lastError = nil, sent = 0 }
hollow.discord = dis

local COLOURS = { alert = 0xEF5B6B, ok = 0x5CCB8A, info = 0x8656F3 }

local function post(text, kind)
  if not http then return false, "The internet is turned off for computers on this server" end
  if not dc.url or not dc.url:match("^https://[%w%.]*discord%.com/api/webhooks/") and not dc.url:match("^https://[%w%.]*discordapp%.com/api/webhooks/") then
    return false, "No Discord webhook set"
  end
  local body = textutils.serializeJSON({
    username = "HollowOS",
    embeds = { {
      title = (kind == "alert" and "Alert" or (kind == "ok" and "All clear" or "Notice")),
      description = text,
      color = COLOURS[kind] or COLOURS.info,
      footer = { text = (os.getComputerLabel() or ("Computer #" .. os.getComputerID())) .. " - HollowOS " .. hollow.version },
    } },
  })
  local ok, res, err = pcall(http.post, dc.url, body, { ["Content-Type"] = "application/json" })
  if not ok then return false, tostring(res) end
  if not res then return false, tostring(err) end
  res.close()
  return true
end

-- For the Alerts app's Test button.
function dis.test()
  queue[#queue + 1] = { text = "HollowOS is connected to this channel.", kind = "ok", test = true }
  os.queueEvent("hollow_discord")
end

local timer = nil
local function pump()
  if timer or #queue == 0 then return end
  local item = table.remove(queue, 1)
  local ok, err = post(item.text, item.kind)
  if ok then
    dis.sent = dis.sent + 1
    dis.lastError = nil
    if item.test then hollow.notify("Discord: test message sent") end
  else
    dis.lastError = err
    if item.test then hollow.notify("Discord: " .. tostring(err), 5) end
  end
  os.queueEvent("hollow_discord_status")
  timer = os.startTimer(2) -- Discord allows about 30 messages a minute per webhook: stay well under
end

while true do
  local e, a, b = os.pullEvent()
  if e == "hollow_log" then
    local text, kind = a, b
    if dc.url and (kind == "alert" or dc.level == "all") then
      queue[#queue + 1] = { text = text, kind = kind }
      while #queue > 20 do table.remove(queue, 1) end
      pump()
    end
  elseif e == "hollow_discord" then
    pump()
  elseif e == "timer" and a == timer then
    timer = nil
    pump()
  end
end
