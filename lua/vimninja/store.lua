-- What the coach remembers between sessions, in stdpath('state')/vimninja/state.json: how often each habit was seen
-- per day, and what the user said about each tip. Never anything typed, never a file name.
--
-- Several Neovims share the file (tmux panes, a second window), so a save never just writes what this one holds: it
-- reads the file, adds this session's new counts to it, keeps the newest choice per tip ("got it" in one pane holds in
-- every pane), and the latest tip time (so the 10-minute limit is shared). `refresh()` reads it before a tip is shown.

local M = {}

local KEEP_DAYS = 60
local VERSION = 1

---@class vimninja.TipState
---@field shown? string     day it was last shown (YYYY-MM-DD)
---@field got_it? boolean   never show it again (still counted)
---@field off? boolean      stop watching for it (not counted)
---@field changed? integer  os.time() of the last got_it/off choice (the newest wins across Neovims)
---@field try? string       the last suggestion, as shown

---@class vimninja.State
---@field v integer
---@field days table<string, table<string, integer>>
---@field tips table<string, vimninja.TipState>
---@field last_tip_at integer  os.time() of the last tip shown
---@field last? { id: string, try: string, at: integer, title: string }
---@field welcomed? boolean    the first tip came with its explanation
---@field reminded? string     the day of the last "today's review is waiting" notice
---@field email_reminders? boolean  the account's comeback emails are on (from sync): comeback days are theirs
---@field practice vimninja.Practice

---@class vimninja.Practice
---@field cards table<string, vimninja.Card>   the course's memory cards, per command (as the site's)
---@field lessons table<string, { done?: boolean, stars?: integer, next?: integer }>
---@field golf table<string, integer>          best keys per hole and day ("<day>:<id>")
---@field daily? string                        the day today's Daily 5 was done

local function empty_practice() return { cards = {}, lessons = {}, golf = {} } end

local function empty() return { v = VERSION, days = {}, tips = {}, last_tip_at = 0, practice = empty_practice() } end

local function clean_practice(p)
  p = type(p) == 'table' and p or {}
  return {
    cards = type(p.cards) == 'table' and p.cards or {},
    lessons = type(p.lessons) == 'table' and p.lessons or {},
    golf = type(p.golf) == 'table' and p.golf or {},
    daily = type(p.daily) == 'string' and p.daily or nil,
  }
end

---@type vimninja.State
M.data = empty()

--- Counts added since the last save: what this Neovim adds to the file.
---@type table<string, table<string, integer>>
M.delta = {}

local timer = nil ---@type uv.uv_timer_t|nil

function M.path() return vim.fs.joinpath(vim.fn.stdpath('state'), 'vimninja', 'state.json') end

function M.today(t)
  return os.date('%Y-%m-%d', t or os.time()) --[[@as string]]
end

local function tbl(v) return type(v) == 'table' and v or {} end

--- The file as it is now (an empty state when missing; a broken one is set aside).
---@return vimninja.State
local function read()
  local path = M.path()
  local f = io.open(path, 'r')
  if not f then return empty() end
  local raw = f:read('*a')
  f:close()
  local ok, data = pcall(vim.json.decode, raw, { luanil = { object = true, array = true } })
  if ok and type(data) == 'table' and data.v == VERSION then
    local days = {}
    for day, counts in pairs(tbl(data.days)) do
      if type(day) == 'string' then
        days[day] = {}
        for id, n in pairs(tbl(counts)) do
          if type(id) == 'string' and tonumber(n) then days[day][id] = tonumber(n) end
        end
      end
    end
    local tips = {}
    for id, st in pairs(tbl(data.tips)) do
      if type(id) == 'string' and type(st) == 'table' then tips[id] = st end
    end
    return {
      v = VERSION,
      days = days,
      tips = tips,
      last_tip_at = tonumber(data.last_tip_at) or 0,
      last = type(data.last) == 'table' and data.last or nil,
      welcomed = data.welcomed == true,
      practice = clean_practice(data.practice),
      reminded = type(data.reminded) == 'string' and data.reminded or nil,
    }
  end
  if raw ~= '' then os.rename(path, path .. '.broken') end
  return empty()
end

local function prune(data)
  local cutoff = M.today(os.time() - KEEP_DAYS * 86400)
  for day in pairs(data.days) do
    if day < cutoff then data.days[day] = nil end
  end
end

--- The file's state with this Neovim's unsaved part on top.
---@param base vimninja.State
---@param mine vimninja.State
local function merge(base, mine)
  for day, counts in pairs(M.delta) do
    base.days[day] = base.days[day] or {}
    for id, n in pairs(counts) do
      base.days[day][id] = (base.days[day][id] or 0) + n
    end
  end
  for id, st in pairs(mine.tips) do
    local b = base.tips[id] or {}
    -- the newer choice wins; a choice without a time (made before times were kept) loses to one with a time
    if (st.changed or 0) >= (b.changed or 0) then
      b.got_it, b.off, b.changed = st.got_it, st.off, st.changed
    end
    if st.shown and (not b.shown or st.shown > b.shown) then b.shown = st.shown end
    b.try = st.try or b.try
    base.tips[id] = b
  end
  base.last_tip_at = math.max(base.last_tip_at or 0, mine.last_tip_at or 0)
  if mine.last and (not base.last or (mine.last.at or 0) > (base.last.at or 0)) then base.last = mine.last end
  base.welcomed = base.welcomed or mine.welcomed
  if mine.reminded and (not base.reminded or mine.reminded > base.reminded) then base.reminded = mine.reminded end
  -- practice: the newer card, the best golf score, a lesson done anywhere is done, the latest Daily 5
  local bp, mp = clean_practice(base.practice), clean_practice(mine.practice)
  for cmd, c in pairs(mp.cards) do
    local b = bp.cards[cmd]
    if not b or (tonumber(c.last) or 0) > (tonumber(b.last) or 0) then bp.cards[cmd] = c end
  end
  for slug, l in pairs(mp.lessons) do
    local b = bp.lessons[slug] or {}
    local done = b.done or l.done or nil
    -- where to go on from: the furthest reached, unless the lesson is done
    local nxt = (not done) and math.max(b.next or 0, l.next or 0) or nil
    bp.lessons[slug] =
      { done = done, stars = math.max(b.stars or 0, l.stars or 0), next = (nxt and nxt > 0) and nxt or nil }
  end
  for k, n in pairs(mp.golf) do
    if not bp.golf[k] or n < bp.golf[k] then bp.golf[k] = n end
  end
  if mp.daily and (not bp.daily or mp.daily > bp.daily) then bp.daily = mp.daily end
  base.practice = bp
  prune(base)
  return base
end

--- Start from the file.
function M.load()
  M.delta = {}
  M.data = read()
  prune(M.data)
end

--- Take in what other Neovims saved, keeping what this one hasn't saved yet.
function M.refresh() M.data = merge(read(), M.data) end

function M.save()
  if timer then
    timer:stop()
    timer:close()
    timer = nil
  end
  M.refresh()
  M.delta = {}
  local path = M.path()
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  local tmp = path .. '.' .. vim.uv.os_getpid() .. '.tmp'
  local f = io.open(tmp, 'w')
  if not f then return false end
  f:write(vim.json.encode(M.data))
  f:close()
  return os.rename(tmp, path) ~= nil
end

--- Save a moment later (several habits in a row make one write).
function M.save_soon()
  if timer then return end
  timer = assert(vim.uv.new_timer())
  timer:start(2000, 0, vim.schedule_wrap(function() M.save() end))
end

---@param id string
---@return vimninja.TipState
function M.tip(id)
  local t = M.data.tips[id]
  if not t then
    t = {}
    M.data.tips[id] = t
  end
  return t
end

--- The user's choice about a tip: got_it or off, true or false. The newest choice wins across Neovims.
function M.choose(id, field, value)
  local t = M.tip(id)
  t[field] = value and true or false
  t.changed = os.time()
  M.save_soon()
end

function M.count(id)
  local day = M.today()
  local d = M.data.days[day] or {}
  M.data.days[day] = d
  d[id] = (d[id] or 0) + 1
  local dd = M.delta[day] or {}
  M.delta[day] = dd
  dd[id] = (dd[id] or 0) + 1
  M.save_soon()
end

--- Times each habit was seen over the last `n` days (today included).
---@return table<string, integer>
function M.totals(n)
  local cutoff = M.today(os.time() - (n - 1) * 86400)
  local out = {}
  for day, counts in pairs(M.data.days) do
    if day >= cutoff then
      for id, c in pairs(counts) do
        out[id] = (out[id] or 0) + c
      end
    end
  end
  return out
end

return M
