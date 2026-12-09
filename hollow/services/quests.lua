-- HollowOS service: quest alerts. Once the Quests app has been used, it checks your pinned quests
-- and the chapter you're on every 30 seconds, and pops up when one becomes ready to hand in
-- (your storage has everything it needs). hollow.questsReady is the count, for the desktop chip.
local cfg = hollow.config
local seen = nil -- quest keys that were ready last time

local function used()
  local qc = cfg.quests
  return qc and (qc.chapter or (qc.pins and qc.pins[qc.url] and next(qc.pins[qc.url])))
end

local function check()
  if not used() or not hollow.storage or hollow.storage.err then hollow.questsReady = nil; return end
  local qb = dofile("/hollow/lib/questbook.lua")(hollow)
  if not qb.index and not qb.loadIndex() then return end
  local list = {}
  for _, q in ipairs(qb.pinned()) do list[#list + 1] = q end
  local ch = cfg.quests.chapter and qb.chapter(cfg.quests.chapter)
  for _, q in ipairs(ch and ch.quests or {}) do list[#list + 1] = q end
  local now, n = {}, 0
  for _, q in ipairs(list) do
    local k = q.chapter .. "/" .. q.id
    if not now[k] and qb.status(q) == "ready" then
      now[k] = true
      n = n + 1
      if seen and not seen[k] then hollow.notify("Quest ready: " .. q.title .. " (storage has everything)", 6) end
    end
  end
  seen = now -- the first check only learns what's already ready, so there's no burst of pop-ups
  hollow.questsReady = n
end

local timer = os.startTimer(20)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    pcall(check)
    timer = os.startTimer(30)
  elseif e == "hollow_quests" then
    pcall(check)
  end
end
