local M = {}

function M.check()
  local h = vim.health
  h.start('VimNinja ' .. require('vimninja').version)
  local v = vim.version()
  if vim.fn.has('nvim-0.10') == 1 then
    h.ok(('Neovim %d.%d.%d'):format(v.major, v.minor, v.patch))
  else
    h.error('VimNinja needs Neovim 0.10 or newer', { 'Update Neovim: https://github.com/neovim/neovim/releases' })
    return
  end

  local config = require('vimninja.config')
  local coach = require('vimninja.coach')
  local store = require('vimninja.store')
  if not require('vimninja').is_set_up() then
    h.warn('Not started yet', { 'It starts once Neovim has started, or call require("vimninja").setup()' })
  elseif not config.options.coach then
    h.info('The coach is off (setup({ coach = false }))')
  elseif coach.paused then
    h.info('The coach is paused (:VimNinja resume)')
  elseif coach.watching then
    h.ok('The coach is watching')
  else
    h.warn('The coach is not running')
  end
  local d, err = require('vimninja.pack').get()
  if d then
    local n = 0
    for _, l in ipairs(d.lessons) do
      n = n + #l.goals
    end
    h.ok(
      ('Practice: %d lessons (%d goals), %d drills, %d golf holes, each checked in Neovim (built %s)'):format(
        #d.lessons,
        n,
        #d.drills,
        #d.golf,
        d.built
      )
    )
  else
    h.error(err or 'The practice pack is missing')
  end
  if coach.errors > 0 then
    h.warn(('%d error(s) while watching; the last: %s'):format(coach.errors, coach.last_error or '?'))
  end

  local acct = require('vimninja.account').get()
  if acct then
    h.ok(
      'Connected as '
        .. acct.name
        .. ': requests go to vimninja.com only when you connect, disconnect or add a command to your review (r).'
    )
    if not require('vimninja.net').has_curl() then
      h.warn('curl is missing: adding to your review won’t work', { 'Install curl' })
    end
  else
    h.info('Not connected: VimNinja makes no network request. Lesson links open in your browser only when you ask.')
    if not require('vimninja.net').has_curl() then
      h.info('curl isn’t installed: needed only to connect an account (:VimNinja connect)')
    end
  end
  h.info(
    'Stored on this computer: how often each habit was seen per day, your choices per tip, and your practice (lessons, reviews, golf). Never what you type.'
  )
  local path = store.path()
  local dir = vim.fs.dirname(path)
  if vim.fn.isdirectory(dir) == 0 or vim.fn.filewritable(dir) == 2 then
    h.ok('State file: ' .. vim.fn.fnamemodify(path, ':~'))
  else
    h.warn('Cannot write ' .. dir)
  end

  -- tips whose suggestions your config has taken for something else are never shown
  local tips = require('vimninja.tips')
  local hidden = {}
  for _, def in ipairs(tips.list) do
    if not coach.try_text(def, def.sample or {}) then hidden[#hidden + 1] = def.id end
  end
  if #hidden > 0 then
    h.info('Tips not shown because your keymaps use their keys for something else: ' .. table.concat(hidden, ', '))
  end

  local off = {}
  for _, def in ipairs(tips.list) do
    if store.tip(def.id).off or (config.options.rules or {})[def.id] == false then off[#off + 1] = def.id end
  end
  if #off > 0 then h.info('Habits you turned off: ' .. table.concat(off, ', ')) end

  -- looked up, not required: requiring it would load a lazy-loaded plugin
  if coach.hardtime_active() then
    local shared, some = {}, {}
    for _, def in ipairs(tips.list) do
      if def.defer == true then
        shared[#shared + 1] = def.id
      elseif def.defer == 'some' then
        some[#some + 1] = def.id
      end
    end
    h.info(
      'hardtime.nvim is running: it hints at '
        .. table.concat(shared, ', ')
        .. (#some > 0 and (' and some forms of ' .. table.concat(some, ', ')) or '')
        .. ' itself, so VimNinja counts those (:VimNinja habits) and leaves the tip to it.'
    )
  elseif package.loaded['hardtime'] or #vim.api.nvim_get_runtime_file('lua/hardtime/init.lua', false) > 0 then
    h.info('hardtime.nvim is installed but not running; VimNinja gives every tip itself.')
  end
end

return M
