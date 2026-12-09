-- A vimninja.com account, connected from Neovim (optional): the same device-code sign-in as the browser extension
-- `:VimNinja connect` asks for a code, opens vimninja.com/connect in the browser where the learner
-- approves it signed in, and claims a token. Until then, VimNinja makes no request at all.
--
-- What connecting is for: "add to my review" puts the command a tip suggests into the learner's daily review on
-- vimninja.com (and in the extension), so the habit gets practised, not just noticed.
--
-- The token lives in stdpath('data')/vimninja/account.json, readable by the user only (0600), and goes only to
-- vimninja.com's API, in the Authorization header.

local net = require('vimninja.net')
local fsrs = require('vimninja.fsrs')

local M = {}

---@class vimninja.Account
---@field token string
---@field name string
---@field connected_at integer

local cached = nil ---@type vimninja.Account|false|nil

function M.path() return vim.fs.joinpath(vim.fn.stdpath('data'), 'vimninja', 'account.json') end

---@return vimninja.Account|nil
function M.get()
  if cached ~= nil then return cached or nil end
  local f = io.open(M.path(), 'r')
  if not f then
    cached = false
    return nil
  end
  local raw = f:read('*a')
  f:close()
  local ok, a = pcall(vim.json.decode, raw)
  cached = (ok and type(a) == 'table' and type(a.token) == 'string' and a.token ~= '') and a or false
  return cached or nil
end

local function save(a)
  cached = a or false
  local path = M.path()
  if not a then
    os.remove(path)
    return
  end
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  -- written readable by the user only, from the start (not chmod after: no moment it's readable by others)
  local fd = assert(vim.uv.fs_open(path, 'w', tonumber('600', 8)))
  vim.uv.fs_write(fd, vim.json.encode(a))
  vim.uv.fs_close(fd)
  vim.uv.fs_chmod(path, tonumber('600', 8))
end

function M.forget() save(nil) end

--- The browser, unless the tests said not to open one.
local function open(url)
  if vim.env.VIMNINJA_NO_OPEN == '1' then
    M.last_opened = url
    return true
  end
  local ok, cmd = pcall(vim.ui.open, url)
  return ok and cmd ~= nil
end

---@class vimninja.Connecting
---@field code string|nil
---@field url string|nil
---@field state 'starting'|'waiting'|'done'|'failed'|'cancelled'
---@field message string|nil
---@field cancel fun()
---@field opened? boolean   the browser opened the approval page

--- Connect: a code, the approval page, then waiting for the claim. `on` hears every change (the panel redraws).
---@param on fun(c: vimninja.Connecting)
---@return vimninja.Connecting
function M.connect(on)
  local c = { state = 'starting', cancel = function() end } ---@type vimninja.Connecting
  local timer = nil ---@type uv.uv_timer_t|nil
  local function stop()
    if timer then
      timer:stop()
      timer:close()
      timer = nil
    end
  end
  local function set(state, message)
    c.state, c.message = state, message
    if state ~= 'waiting' then stop() end
    on(c)
  end
  c.cancel = function()
    if c.state == 'starting' or c.state == 'waiting' then set('cancelled') end
  end
  if not net.has_curl() then
    vim.schedule(function() set('failed', 'VimNinja connects with curl, and curl isn’t installed.') end)
    return c
  end

  net.post('start', { browser = 'neovim' }, nil, function(status, data)
    if c.state ~= 'starting' then return end
    if status ~= 200 or not data or type(data.device) ~= 'string' then
      return set(
        'failed',
        status == 0 and 'vimninja.com didn’t answer. Check your connection and try again.'
          or status == 429 and 'Too many tries. Wait a minute and try again.'
          or ('vimninja.com said no (' .. status .. '). Try again in a moment.')
      )
    end
    c.code = data.code
    c.url = ('%s/connect?code=%s&utm_source=neovim&utm_medium=plugin&utm_content=connect'):format(net.site(), data.code)
    c.opened = open(c.url)
    local deadline = (tonumber(data.expiresAt) or 0) / 1000
    set('waiting')
    local busy = false
    timer = assert(vim.uv.new_timer())
    local every = math.max(2, tonumber(data.interval) or 3) * 1000
    timer:start(
      every,
      every,
      vim.schedule_wrap(function()
        if c.state ~= 'waiting' or busy then return end
        if deadline > 0 and os.time() > deadline then
          return set('failed', 'The code ran out (they last ten minutes). Connect again for a new one.')
        end
        busy = true
        net.post('claim', { device = data.device }, nil, function(s, d)
          busy = false
          if c.state ~= 'waiting' then return end
          if s == 200 and d and type(d.token) == 'string' then
            -- the name, for :VimNinja to say who it's connected as
            net.post('sync', {}, d.token, function(s2, d2)
              save({
                token = d.token,
                name = (s2 == 200 and d2 and type(d2.name) == 'string' and d2.name ~= '') and d2.name or 'your account',
                connected_at = os.time(),
              })
              set('done')
            end)
          elseif s == 410 then
            set('failed', 'The code ran out or was already used. Connect again for a new one.')
          end
          -- 202 (not approved yet), 429 or no answer: ask again at the next tick
        end)
      end)
    )
  end)
  return c
end

--- Disconnect: the token stops working on the site (best effort) and is deleted here at once.
function M.disconnect(cb)
  local a = M.get()
  M.forget()
  if not a then return cb and cb() end
  net.post('disconnect', {}, a.token, function()
    if cb then cb() end
  end)
end

--- Put commands back in the learner's review on vimninja.com, due now.
---@param commands string[]
---@param cb fun(ok: boolean, message: string)
function M.add_to_review(commands, cb)
  local a = M.get()
  if not a then return cb(false, 'Connect first (:VimNinja connect): your review lives on vimninja.com.') end
  if #commands == 0 then return cb(false, 'This one has no drill in the review yet.') end
  local function gone(status)
    if status == 401 then
      M.forget()
      cb(false, 'This Neovim was disconnected from your account. :VimNinja connect to connect again.')
      return true
    end
    return false
  end
  -- the account's cards first, so a command already learned is put back, not started over
  net.post('sync', {}, a.token, function(status, data)
    if gone(status) then return end
    if status ~= 200 or not data then return cb(false, 'vimninja.com didn’t answer. Try again in a moment.') end
    local have = (type(data.mastery) == 'table' and type(data.mastery.cards) == 'table') and data.mastery.cards or {}
    local now = os.time() * 1000
    local cards = {}
    for _, cmd in ipairs(commands) do
      local card = type(have[cmd]) == 'table' and have[cmd] or nil
      cards[cmd] = fsrs.again_now(card, now)
    end
    net.post('sync', { cards = cards }, a.token, function(s2)
      if gone(s2) then return end
      if s2 ~= 200 then return cb(false, 'That didn’t go through. Try again in a moment.') end
      cb(
        true,
        table.concat(commands, ' ')
          .. (#commands == 1 and ' is' or ' are')
          .. ' in your daily review now, on vimninja.com.'
      )
    end)
  end)
end

--- Practice results (the course's memory cards) to the account, as the extension's sync sends them. Quiet: offline
--- or disconnected, they stay here and go with the next one.
---@param cards table<string, vimninja.Card>
function M.push_cards(cards, cb)
  local a = M.get()
  if not a or not next(cards) then return cb and cb(false) end
  net.post('sync', { cards = cards }, a.token, function(status, data)
    if status == 401 then M.forget() end
    -- whether the account has the comeback emails on: the start-up line then leaves those days to them
    if status == 200 and type(data) == 'table' and data.emailReminders ~= nil then
      local store = require('vimninja.store')
      store.data.email_reminders = data.emailReminders == true
      store.save_soon()
    end
    if cb then cb(status == 200) end
  end)
end

-- tests
function M._reset() cached = nil end

return M
