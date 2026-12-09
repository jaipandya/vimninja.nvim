-- VimNinja for Neovim: a coach that watches how you edit and, now and then, shows a faster way, with the lesson on
-- vimninja.com that teaches it. It never maps or blocks a key and never goes online. :help vimninja

local M = {}

M.version = '1.2.0'

local started = false

---@param opts? vimninja.Options
function M.setup(opts)
  local config = require('vimninja.config')
  config.set(opts)
  started = true
  local coach = require('vimninja.coach')
  if config.options.coach then
    coach.start()
  else
    coach.stop()
  end
  if config.options.remind then vim.defer_fn(function() M.remind() end, 1500) end
end

--- Start with the defaults unless setup() was called (plugin/vimninja.lua calls this once Neovim has started).
function M.autostart()
  if started or vim.g.vimninja_autostart == false then return end
  M.setup()
end

function M.is_set_up() return started end

--- For a statusline: the tip showing right now, or ''.
---   lualine: sections = { lualine_x = { function() return require('vimninja').status() end } }
function M.status() return require('vimninja.ui').status() end

--- The reminder (setup({ remind = true })): once a day at most, never once today's review is done, and only the day
--- after a practice.
function M.remind()
  local store = require('vimninja.store')
  local practice = require('vimninja.practice')
  if practice.done_today() or store.data.reminded == store.today() then return end
  -- while you practise, the day after a practice keeps it going; once you stop, the comeback days
  -- (2, 5, 12 and 30 days after the last practice, then nothing), unless the account has the comeback emails on, which
  -- then do that job. Days are counted on the local calendar.
  local last = practice.last_ms()
  if not last then return end
  local function day_no(t)
    local d = os.date('*t', t)
    return math.floor(os.time({ year = d.year, month = d.month, day = d.day, hour = 12 }) / 86400)
  end
  local away = day_no(os.time()) - day_no(math.floor(last / 1000))
  local comeback = not store.data.email_reminders and (away == 2 or away == 5 or away == 12 or away == 30)
  if away ~= 1 and not comeback then return end
  store.data.reminded = store.today()
  store.save_soon()
  local due = practice.due_count(os.time() * 1000)
  local what = due > 0 and (due .. (due == 1 and ' command is' or ' commands are') .. ' fading')
    or 'Your Daily 5 is waiting'
  vim.notify(what .. ': two minutes with :VimNinja today', vim.log.levels.INFO, { title = 'VimNinja' })
end

--- For a statusline: today's review while it's waiting ("◆ Daily 5", "◆ 3 fading"), '' once it's done. Cheap: no I/O.
---   lualine: sections = { lualine_x = { function() return require('vimninja').today() end } }
function M.today()
  local ok, practice = pcall(require, 'vimninja.practice')
  if not ok or not started then return '' end
  if practice.done_today() then return '' end
  local due = practice.due_count(os.time() * 1000)
  return due > 0 and ('◆ ' .. due .. ' fading') or '◆ Daily 5'
end

local commands = {
  home = function() require('vimninja.ui').home() end,
  tip = function() require('vimninja.ui').tip() end,
  habits = function() require('vimninja.ui').habits() end,
  today = function() require('vimninja.practice').today() end,
  practice = function() require('vimninja.practice').practice() end,
  learn = function() require('vimninja.practice').learn() end,
  golf = function() require('vimninja.practice').golf() end,
  keys = function() require('vimninja.ui').keys() end,
  skip = function() require('vimninja.play').skip() end,
  stop = function() require('vimninja.play').stop() end,
  connect = function() require('vimninja.ui').connect() end,
  disconnect = function()
    local account = require('vimninja.account')
    if not account.get() then
      return vim.notify('VimNinja isn’t connected to an account.', vim.log.levels.INFO, { title = 'VimNinja' })
    end
    account.disconnect()
    vim.notify(
      'VimNinja is disconnected: this Neovim makes no more requests.',
      vim.log.levels.INFO,
      { title = 'VimNinja' }
    )
  end,
  pause = function()
    require('vimninja.coach').pause()
    vim.notify('VimNinja paused until :VimNinja resume or the next start.', vim.log.levels.INFO, { title = 'VimNinja' })
  end,
  resume = function()
    local coach = require('vimninja.coach')
    coach.resume()
    if not coach.watching then M.setup(require('vimninja.config').options) end
    vim.notify('VimNinja is watching again.', vim.log.levels.INFO, { title = 'VimNinja' })
  end,
}
M.commands = commands

function M.command(args)
  local sub = vim.trim(args or '')
  if sub == '' then sub = 'home' end
  local fn = commands[sub]
  if not fn then
    vim.notify(
      'VimNinja: no such command "'
        .. sub
        .. '". Try :VimNinja, today, practice, learn, golf, keys, tip, habits, connect, disconnect, pause or resume.',
      vim.log.levels.WARN,
      { title = 'VimNinja' }
    )
    return
  end
  fn()
end

function M.complete(arglead)
  local out = {}
  -- while a round is played, its own two first
  local list = require('vimninja.play').active() and { 'skip', 'stop' } or {}
  vim.list_extend(
    list,
    { 'today', 'practice', 'learn', 'golf', 'keys', 'tip', 'habits', 'connect', 'disconnect', 'pause', 'resume' }
  )
  for _, k in ipairs(list) do
    if k:find(arglead, 1, true) == 1 then out[#out + 1] = k end
  end
  return out
end

return M
