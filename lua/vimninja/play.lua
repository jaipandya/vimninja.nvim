-- Plays a round of goals in your own Neovim: a tab of its own, the goal's text in a scratch
-- buffer, and either the target in a diff split beside it (an edit: Neovim's diff shows what's left to change) or the
-- spot to reach, highlighted (a move). The winbar says the goal, your keys and par. Every key you type there counts;
-- the last Esc of an edit doesn't (as on the site). When the text (and the cursor, for a move) matches in Normal mode,
-- the goal is done and the next one loads. At the end, a result card: keys against par, stars, and the course's
-- route where you went over.
--
-- Nothing is mapped: you practise with your own keys and config. :VimNinja skip skips a goal; closing the tab (:q)
-- stops the round.

local M = {}

local ns = vim.api.nvim_create_namespace('vimninja.play')
local key_ns = vim.api.nvim_create_namespace('vimninja.play.keys')

local FT = {
  ts = 'typescript',
  tsx = 'typescriptreact',
  js = 'javascript',
  py = 'python',
  md = 'markdown',
  go = 'go',
  rs = 'rust',
  json = 'json',
  html = 'html',
  text = 'text',
}

---@class vimninja.Result
---@field keys integer
---@field par integer
---@field stars integer
---@field skipped boolean
---@field goal vimninja.Goal

---@class vimninja.Round
---@field title string
---@field goals vimninja.Goal[]
---@field i integer
---@field keys integer
---@field last_key string|nil
---@field results vimninja.Result[]
---@field tab integer
---@field win integer
---@field buf integer
---@field twin integer|nil
---@field tbuf integer|nil
---@field done_at integer|nil
---@field golf boolean       golf counts every key, the last Esc too (as on the site)
---@field on_done fun(results: vimninja.Result[], round: vimninja.Round)|nil
---@field group integer
---@field loading boolean

local round = nil ---@type vimninja.Round|nil

function M.active() return round end

--- Stars, as the site gives them.
function M.stars(keys, par)
  local eff = keys > 0 and math.min(1, par / keys) or 0
  return eff >= 0.95 and 3 or eff >= 0.7 and 2 or 1
end

local function plain(note) return (note or ''):gsub('%[%[(.-)%]%]', '%1') end

local function bar_escape(s) return (s:gsub('%%', '%%%%')) end

local function set_winbar()
  local r = round
  if not r or not vim.api.nvim_win_is_valid(r.win) then return end
  local g = r.goals[r.i]
  -- the goal's own words when it has them (a lesson's instruction, a golf hole's prompt)
  local what = g.note and plain(g.note)
    or g.kind == 'move' and 'Move the cursor to the highlighted spot'
    or 'Match the target →'
  local done = r.done_at and ('  ✓ ' .. r.keys .. (r.keys == 1 and ' key' or ' keys')) or ''
  -- what must always show: where you are and your keys against par; then, as the window allows, what to do, the
  -- round's name, and how to skip or stop (the window is half as wide beside a target)
  local width = vim.api.nvim_win_get_width(r.win)
  local where = ('%d/%d'):format(r.i, #r.goals)
  local score = ('keys %d · par %d%s'):format(r.keys, g.par, done)
  local help = ':VimNinja skip · :q stops'
  local fits = function(...)
    local n = 0
    for _, s in ipairs({ ... }) do
      n = n + vim.fn.strdisplaywidth(s) + 3
    end
    return n + 4 <= width
  end
  -- an instruction too long for the window is shortened, not dropped
  local room = width - vim.fn.strdisplaywidth(where) - vim.fn.strdisplaywidth(score) - 14
  if vim.fn.strdisplaywidth(what) > room and room >= 12 then what = vim.fn.strcharpart(what, 0, room - 1) .. '…' end
  local show_what = fits(where, score, what)
  local show_title = show_what and fits(r.title, where, score, what)
  local show_help = show_title and fits(r.title, where, score, what, help)
  local left = '%#VimNinjaBarTitle# ◆ '
    .. (show_title and (bar_escape(r.title) .. ' ') or '')
    .. '%#VimNinjaBar#'
    .. where
    .. (show_what and (' · ' .. bar_escape(what)) or '')
  local right = '%#VimNinjaBarKeys# '
    .. bar_escape(score)
    .. ' '
    .. (show_help and ('  %#VimNinjaBarMuted#' .. help .. ' ') or '')
  vim.wo[r.win].winbar = left .. '%=' .. right
end

local function lines_now() return vim.api.nvim_buf_get_lines(round.buf, 0, -1, false) end

local function same(a, b)
  if #a ~= #b then return false end
  for i = 1, #a do
    if a[i] ~= b[i] then return false end
  end
  return true
end

--- The target spot of a move, highlighted (an empty line gets a one-cell block so there's something to see).
local function mark_target(g)
  vim.api.nvim_buf_clear_namespace(round.buf, ns, 0, -1)
  if g.kind ~= 'move' then return end
  local line, col = g.to[1], g.to[2]
  local text = g.start[line + 1] or ''
  if #text == 0 then
    vim.api.nvim_buf_set_extmark(
      round.buf,
      ns,
      line,
      0,
      { virt_text = { { ' ', 'VimNinjaTarget' } }, virt_text_pos = 'overlay', priority = 200 }
    )
  else
    local stop = col + 1
    -- a whole character (multi-byte safe)
    local ok, n = pcall(vim.str_utf_end, text, col + 1)
    if ok and n then stop = col + 1 + n end
    vim.api.nvim_buf_set_extmark(
      round.buf,
      ns,
      line,
      col,
      { end_col = math.min(stop, #text), hl_group = 'VimNinjaTarget', priority = 200 }
    )
  end
  vim.api.nvim_buf_set_extmark(round.buf, ns, line, 0, { sign_text = '◆', sign_hl_group = 'VimNinjaIcon' })
end

local function close_target()
  local r = round
  if r.twin and vim.api.nvim_win_is_valid(r.twin) then pcall(vim.api.nvim_win_close, r.twin, true) end
  r.twin, r.tbuf = nil, nil
  if vim.api.nvim_win_is_valid(r.win) then vim.api.nvim_win_call(r.win, function() vim.cmd('silent! diffoff') end) end
end

local function show_target(g)
  local r = round
  if g.kind ~= 'edit' then return close_target() end
  if not (r.twin and vim.api.nvim_win_is_valid(r.twin)) then
    r.tbuf = vim.api.nvim_create_buf(false, true)
    vim.bo[r.tbuf].bufhidden = 'wipe'
    vim.api.nvim_win_call(r.win, function()
      vim.cmd('rightbelow vsplit')
      r.twin = vim.api.nvim_get_current_win()
      vim.api.nvim_win_set_buf(r.twin, r.tbuf)
    end)
    vim.wo[r.twin].winbar = '%#VimNinjaBarTitle# Target %#VimNinjaBarMuted# (read only)'
    vim.wo[r.twin].number = vim.wo[r.win].number
    vim.wo[r.twin].relativenumber = false
    vim.api.nvim_set_current_win(r.win)
  end
  vim.bo[r.tbuf].modifiable = true
  vim.api.nvim_buf_set_lines(r.tbuf, 0, -1, false, g.target)
  vim.bo[r.tbuf].modifiable = false
  vim.bo[r.tbuf].filetype = vim.bo[r.buf].filetype
  vim.api.nvim_win_call(r.twin, function() vim.cmd('diffthis') end)
  vim.api.nvim_win_call(r.win, function() vim.cmd('diffthis') end)
end

--- Start a fresh undo history: u can't undo into the previous goal (or the prelude that set this one up).
local function fresh_undo(buf, win)
  -- the same text written again with undo off: the history goes, the text and cursor stay
  local cur = vim.api.nvim_win_get_cursor(win)
  local ul = vim.bo[buf].undolevels
  vim.bo[buf].undolevels = -1
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
  vim.bo[buf].undolevels = ul
  pcall(vim.api.nvim_win_set_cursor, win, cur)
end

local function load_goal()
  local r = round
  local g = r.goals[r.i]
  r.loading = true
  r.keys, r.last_key, r.done_at = 0, nil, nil
  vim.api.nvim_set_current_win(r.win)
  vim.cmd('stopinsert')
  vim.bo[r.buf].modifiable = true
  vim.bo[r.buf].filetype = FT[g.lang or 'ts'] or 'text'
  vim.api.nvim_buf_set_lines(r.buf, 0, -1, false, g.start)
  vim.api.nvim_win_set_cursor(r.win, { g.cursor[1] + 1, g.cursor[2] })
  if g.prelude and g.prelude ~= '' then
    -- the earlier goals' routes, so a . or n repeats what they did; not typed, so not counted
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(g.prelude, true, false, true), 'xn', false)
    vim.cmd('stopinsert')
  end
  fresh_undo(r.buf, r.win)
  mark_target(g)
  show_target(g)
  set_winbar()
  r.loading = false
end

local finish

local function check()
  local r = round
  if not r or r.loading or r.done_at then return end
  if vim.api.nvim_get_current_buf() ~= r.buf then return end
  if vim.api.nvim_get_mode().mode ~= 'n' then return end
  local g = r.goals[r.i]
  if not same(lines_now(), g.target) then return end
  if g.kind == 'move' then
    local c = vim.api.nvim_win_get_cursor(r.win)
    if c[1] - 1 ~= g.to[1] or c[2] ~= g.to[2] then return end
  end
  -- the last Esc of an edit isn't counted (golf counts it)
  local keys = r.keys
  if g.kind == 'edit' and not r.golf and r.last_key == '<Esc>' and keys > 0 then keys = keys - 1 end
  r.keys = keys
  r.done_at = vim.uv.now()
  r.results[#r.results + 1] = { keys = keys, par = g.par, stars = M.stars(keys, g.par), skipped = false, goal = g }
  set_winbar()
  vim.defer_fn(function()
    if round ~= r then return end
    if r.i < #r.goals then
      r.i = r.i + 1
      load_goal()
    else
      finish()
    end
  end, 650)
end

local function on_key(_, typed)
  local r = round
  if not r or r.loading or r.done_at or not typed or typed == '' then return end
  if vim.api.nvim_get_current_buf() ~= r.buf then return end
  local mode = vim.api.nvim_get_mode().mode
  if mode:sub(1, 1) == 'c' then return end
  -- a key read by a plugin inside an autocommand (which-key, after d, reads the keys that follow and then feeds them
  -- back): the copy it feeds is what's counted, so di[ is three keys however long you paused after the d
  if vim.fn.state():find('x', 1, true) then return end
  local k = vim.fn.keytrans(typed)
  -- the : of a :VimNinja command isn't a key of the answer; nor is Esc in Normal mode with nothing pending (it does
  -- nothing, and Vim users press it out of habit)
  if (k == ':' or k == '<Esc>') and mode == 'n' then return end
  -- several keys in one call (keys fed back by which-key, a mapping such as jk for Esc): each one was pressed
  local pressed = require('vimninja.keys').split(k)
  r.keys = r.keys + math.max(1, #pressed)
  r.last_key = pressed[#pressed] or k
  vim.schedule(set_winbar)
end

local function cleanup()
  local r = round
  if not r then return end
  round = nil
  vim.on_key(nil, key_ns)
  pcall(vim.api.nvim_del_augroup_by_id, r.group)
  if r.tab and vim.api.nvim_tabpage_is_valid(r.tab) and #vim.api.nvim_list_tabpages() > 1 then
    pcall(vim.api.nvim_command, 'tabclose ' .. vim.api.nvim_tabpage_get_number(r.tab))
  end
end

finish = function()
  local r = round
  if not r then return end
  local results = r.results
  local on_done = r.on_done
  cleanup()
  if on_done then on_done(results, r) end
end

--- Skip the goal in front (it counts as not done).
function M.skip()
  local r = round
  if not r then
    return vim.notify('VimNinja: no round is being played.', vim.log.levels.INFO, { title = 'VimNinja' })
  end
  local g = r.goals[r.i]
  r.results[#r.results + 1] = { keys = r.keys, par = g.par, stars = 0, skipped = true, goal = g }
  if r.i < #r.goals then
    r.i = r.i + 1
    load_goal()
  else
    finish()
  end
end

--- Stop the round (closing its tab does the same); what's done so far still counts.
function M.stop()
  if round then finish() end
end

---@param opts { title: string, goals: vimninja.Goal[], golf?: boolean, on_done?: fun(results: vimninja.Result[], round: vimninja.Round) }
function M.start(opts)
  if round then cleanup() end
  if #opts.goals == 0 then
    return vim.notify('VimNinja: nothing to practise here yet.', vim.log.levels.INFO, { title = 'VimNinja' })
  end
  require('vimninja.ui').close_hint()
  vim.cmd('tabnew')
  local buf = vim.api.nvim_get_current_buf()
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  -- named for the tab and the statusline ("VimNinja: Words"), unique so a second round never clashes
  local name = 'VimNinja: ' .. opts.title
  if vim.fn.bufexists(name) == 1 then name = name .. ' (' .. buf .. ')' end
  pcall(vim.api.nvim_buf_set_name, buf, name)
  round = {
    title = opts.title,
    goals = opts.goals,
    i = 1,
    keys = 0,
    results = {},
    tab = vim.api.nvim_get_current_tabpage(),
    win = vim.api.nvim_get_current_win(),
    buf = buf,
    golf = opts.golf == true,
    on_done = opts.on_done,
    group = vim.api.nvim_create_augroup('vimninja.play', { clear = true }),
    loading = false,
  }
  vim.wo[round.win].signcolumn = 'yes'
  vim.wo[round.win].wrap = false
  vim.on_key(on_key, key_ns)
  vim.api.nvim_create_autocmd({ 'TextChanged', 'CursorMoved', 'ModeChanged' }, {
    group = round.group,
    buffer = buf,
    callback = function() vim.schedule(check) end,
  })
  -- the tab closed (:q, :tabclose): the round stops; what's done so far is kept
  vim.api.nvim_create_autocmd('BufWipeout', {
    group = round.group,
    buffer = buf,
    callback = function()
      vim.schedule(function()
        if round and round.buf == buf then finish() end
      end)
    end,
  })
  load_goal()
end

-- tests
M._check = function() check() end
M._finish = function() finish() end

return M
