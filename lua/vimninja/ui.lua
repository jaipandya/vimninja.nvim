-- Everything VimNinja shows: the tip as it happens (a small window at the bottom right, or your notification plugin),
-- and the windows behind :VimNinja (home, the last tip, habits). Keys in those windows are the window's own; nothing
-- is mapped in your buffers.

local store = require('vimninja.store')
local tips = require('vimninja.tips')
local config = require('vimninja.config')

local M = {}

local ns = vim.api.nvim_create_namespace('vimninja.ui')

local function set_hl()
  local link = {
    VimNinjaTitle = 'Title',
    VimNinjaIcon = 'DiagnosticHint',
    VimNinjaKeys = 'Special',
    VimNinjaMuted = 'Comment',
    VimNinjaLabel = 'Comment',
    VimNinjaOk = 'DiagnosticOk',
    VimNinjaKey = 'Special',
    VimNinjaCount = 'Number',
    -- the practice tab's winbar and target (play.lua)
    VimNinjaBar = 'WinBar',
    VimNinjaBarTitle = 'Title',
    VimNinjaBarKeys = 'Number',
    VimNinjaBarMuted = 'Comment',
    VimNinjaTarget = 'IncSearch',
  }
  for name, to in pairs(link) do vim.api.nvim_set_hl(0, name, { link = to, default = true }) end
end
set_hl()
vim.api.nvim_create_autocmd('ColorScheme', { group = vim.api.nvim_create_augroup('vimninja.hl', {}), callback = set_hl })

M.ICON = '◆'

--- ": one at most every 10 minutes", or nothing when tips may come back to back.
function M.every()
  local min = math.floor(config.options.interval / 60 + 0.5)
  if min < 1 then return '' end
  return (': one at most every %s'):format(min == 1 and 'minute' or (min .. ' minutes'))
end

local function border()
  if vim.fn.exists('+winborder') == 1 and vim.o.winborder ~= '' and vim.o.winborder ~= 'none' then return nil end
  return 'rounded'
end

local function width(s)
  return vim.fn.strdisplaywidth(s)
end

--------------------------------------------------------------------------------
-- Lines made of highlighted pieces

---@alias vimninja.Piece { [1]: string, [2]?: string }
---@alias vimninja.Line vimninja.Piece[]

--- Put lines into a buffer with their highlights.
---@param buf integer
---@param lines vimninja.Line[]
local function paint(buf, lines)
  local text = {}
  for i, line in ipairs(lines) do
    local parts = {}
    for _, p in ipairs(line) do parts[#parts + 1] = p[1] end
    text[i] = table.concat(parts)
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, text)
  vim.bo[buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for i, line in ipairs(lines) do
    local col = 0
    for _, p in ipairs(line) do
      if p[2] and #p[1] > 0 then
        vim.api.nvim_buf_set_extmark(buf, ns, i - 1, col, { end_col = col + #p[1], hl_group = p[2] })
      end
      col = col + #p[1]
    end
  end
  return text
end

--- Words in lines of at most `w` columns.
---@return string[]
function M.wrap(text, w)
  local out, cur = {}, ''
  for word in text:gmatch('%S+') do
    if cur ~= '' and width(cur) + 1 + width(word) > w then
      out[#out + 1] = cur
      cur = word
    else
      cur = cur == '' and word or (cur .. ' ' .. word)
    end
  end
  if cur ~= '' then out[#out + 1] = cur end
  return out
end

--- A paragraph as lines of at most `w` columns (default 62), one space in from the border.
---@return vimninja.Line[]
function M.para(text, w)
  local out = {}
  for _, l in ipairs(M.wrap(text, math.min(w or 62, vim.o.columns - 8))) do out[#out + 1] = { { ' ' .. l } } end
  return out
end

local function line_width(line)
  local w = 0
  for _, p in ipairs(line) do w = w + width(p[1]) end
  return w
end

--------------------------------------------------------------------------------
-- The tip as it happens

local hint = { win = nil, buf = nil, timer = nil, text = '' } ---@type { win?: integer, buf?: integer, timer?: uv.uv_timer_t, text: string }

local function builtin_notify()
  local info = debug.getinfo(vim.notify, 'S')
  return info and info.source and info.source:find('vim/_editor', 1, true) ~= nil
end

function M.close_hint()
  if hint.timer then
    hint.timer:stop()
    hint.timer:close()
    hint.timer = nil
  end
  if hint.win and vim.api.nvim_win_is_valid(hint.win) then pcall(vim.api.nvim_win_close, hint.win, true) end
  hint.win = nil
  hint.text = ''
end

--- The current tip, for a statusline (empty when none is showing).
function M.status()
  return hint.text
end

---@param def vimninja.TipDef
--- Inside VS Code (VSCode Neovim: Neovim draws nothing there), the tip goes to VS Code: to VimNinja for VS Code's
--- status bar when it's installed (its `vimninja.nvimTip` command), else as a VS Code notification.
local function hint_in_vscode(def, title, try, first)
  local ok, vscode = pcall(require, 'vscode')
  if not ok then return false end
  local args = { id = def.id, title = title, try = try, why = def.why, path = def.page.path, page = def.page.title, first = first }
  vscode.action('vimninja.nvimTip', {
    args = { args }, -- (a list: the command's arguments)
    restore_selection = false,
    callback = function(err)
      if err then vscode.notify(('VimNinja: %s  →  %s. %s'):format(title, try, def.why), vim.log.levels.INFO) end
    end,
  })
  hint.text = M.ICON .. ' ' .. try
  return true
end

--- Columns a notification's line can take without being cut: 40, less in a narrow terminal (a notifier such as
--- snacks.nvim's is 40% of the screen at most, less its border and padding).
function M.notify_width()
  return math.max(20, math.min(40, math.floor(vim.o.columns * 0.4) - 3))
end

function M.hint(def, title, try, first)
  M.close_hint()
  if vim.g.vscode ~= nil and hint_in_vscode(def, title, try, first) then return end
  local footer = first and ('First tip from VimNinja' .. M.every() .. '.') or nil
  local how = config.options.ui
  if how == 'notify' or (how == 'auto' and not builtin_notify()) then
    -- notification windows are narrow and cut what doesn't fit (snacks: 40% of the screen at most, so 36 columns in a
    -- 92-column terminal): wrap the sentences to fit
    local w = M.notify_width()
    local head = title .. '  →  ' .. try
    local body = width(head) <= w and { head } or { title, '→  ' .. try }
    vim.list_extend(body, M.wrap(def.why, w))
    body[#body + 1] = ':VimNinja tip for the lesson'
    if footer then vim.list_extend(body, M.wrap(footer, w)) end
    local msg = table.concat(body, '\n')
    vim.notify(msg, vim.log.levels.INFO, { title = 'VimNinja', icon = M.ICON })
    return
  end

  local lines = {
    { { ' ' .. M.ICON .. ' ', 'VimNinjaIcon' }, { title, 'VimNinjaTitle' }, { '  →  ', 'VimNinjaMuted' }, { try, 'VimNinjaKeys' } },
    { { ' ' .. def.why } },
    { { ' ' }, { ':VimNinja tip', 'VimNinjaKey' }, { ' for the lesson', 'VimNinjaMuted' } },
  }
  if footer then table.insert(lines, { { ' ' .. footer, 'VimNinjaMuted' } }) end

  local max = math.max(20, vim.o.columns - 6)
  local w = 0
  for _, l in ipairs(lines) do w = math.max(w, line_width(l) + 1) end
  w = math.min(w, max)
  local rows = 0
  for _, l in ipairs(lines) do rows = rows + math.max(1, math.ceil(line_width(l) / w)) end

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  paint(buf, lines)
  local bottom = vim.o.lines - vim.o.cmdheight - ((vim.o.laststatus > 0) and 1 or 0)
  local ok, win = pcall(vim.api.nvim_open_win, buf, false, {
    relative = 'editor',
    anchor = 'SE',
    row = math.max(1, bottom - 1),
    col = vim.o.columns - 1,
    width = w,
    height = rows,
    style = 'minimal',
    border = border(),
    focusable = false,
    noautocmd = true,
    zindex = 45,
  })
  if not ok then return end
  vim.wo[win].wrap = true
  vim.wo[win].winhighlight = 'Normal:NormalFloat,FloatBorder:FloatBorder'
  hint.win, hint.buf = win, buf
  hint.text = M.ICON .. ' ' .. try
  hint.timer = assert(vim.uv.new_timer())
  hint.timer:start(config.options.hint_ms + (first and 4000 or 0), 0, vim.schedule_wrap(M.close_hint))
end

--------------------------------------------------------------------------------
-- Windows behind :VimNinja

---@class vimninja.Panel
---@field buf integer
---@field win integer
---@field render fun(): vimninja.Line[]
---@field rows table<integer, any>   what a row stands for (habits)

local panel = nil ---@type vimninja.Panel|nil

local function close_panel()
  if panel and vim.api.nvim_win_is_valid(panel.win) then pcall(vim.api.nvim_win_close, panel.win, true) end
  panel = nil
end
M.close_panel = close_panel

local function redraw()
  if not panel or not vim.api.nvim_win_is_valid(panel.win) then return end
  local lines = panel.render()
  paint(panel.buf, lines)
  local w = 0
  for _, l in ipairs(lines) do w = math.max(w, line_width(l)) end
  w = math.min(math.max(w + 2, 44), vim.o.columns - 4)
  local h = math.min(#lines, vim.o.lines - 6)
  vim.api.nvim_win_set_config(panel.win, {
    relative = 'editor',
    width = w,
    height = h,
    row = math.floor((vim.o.lines - h) / 2) - 1,
    col = math.floor((vim.o.columns - w) / 2),
  })
end
M.redraw = redraw

---@param render fun(): vimninja.Line[]
---@param keys table<string, fun()>
---@param opts? { cursorline?: boolean, first_row?: integer, on_close?: fun() }
local function open_panel(render, keys, opts)
  opts = opts or {}
  close_panel()
  M.close_hint()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].filetype = 'vimninja'
  local win = vim.api.nvim_open_win(buf, true, {
    relative = 'editor',
    width = 50,
    height = 5,
    row = 2,
    col = 2,
    style = 'minimal',
    border = border(),
    title = ' VimNinja ',
    title_pos = 'center',
    zindex = 50,
  })
  vim.wo[win].wrap = false
  vim.wo[win].cursorline = opts.cursorline == true
  vim.wo[win].winhighlight = 'Normal:NormalFloat,FloatBorder:FloatBorder,CursorLine:Visual'
  panel = { buf = buf, win = win, render = render, rows = {} }
  redraw()
  if opts.first_row then pcall(vim.api.nvim_win_set_cursor, win, { opts.first_row, 0 }) end
  local function map(lhs, fn)
    vim.keymap.set('n', lhs, fn, { buffer = buf, nowait = true, silent = true })
  end
  local function close()
    if opts.on_close then opts.on_close() end
    close_panel()
  end
  map('q', close)
  map('<Esc>', close)
  for lhs, fn in pairs(keys) do map(lhs, fn) end
  -- leaving the window closes it (but not the panel that replaced it: t and h open another from this one)
  vim.api.nvim_create_autocmd({ 'WinLeave', 'BufLeave' }, {
    buffer = buf,
    once = true,
    callback = function()
      vim.schedule(function()
        if panel and panel.win == win then close_panel() end
      end)
    end,
  })
  vim.api.nvim_create_autocmd('VimResized', { buffer = buf, callback = redraw })
end

local function ago(t)
  local s = os.time() - (t or 0)
  if s < 90 then return 'just now' end
  if s < 3600 then return math.floor(s / 60 + 0.5) .. ' min ago' end
  if s < 86400 * 2 then return math.floor(s / 3600 + 0.5) .. ' h ago' end
  return math.floor(s / 86400 + 0.5) .. ' days ago'
end

local function open_url(path, where)
  local url = tips.url(path, where)
  local ok, cmd = pcall(vim.ui.open, url)
  if not ok or not cmd then
    vim.notify('Open this in your browser: ' .. url, vim.log.levels.INFO, { title = 'VimNinja' })
  end
end
M.open_url = open_url

function M.keyhelp(pairs_)
  local line = {}
  for i, p in ipairs(pairs_) do
    if i > 1 then line[#line + 1] = { '   ' } end
    line[#line + 1] = { p[1], 'VimNinjaKey' }
    line[#line + 1] = { ' ' .. p[2], 'VimNinjaMuted' }
  end
  table.insert(line, 1, { ' ' })
  return line
end

--- A panel of its own (practice's result card): render() gives its lines; keys are the window's own.
function M.panel(render, keys)
  local k = {}
  for lhs, fn in pairs(keys or {}) do
    if fn then
      k[lhs] = function()
        close_panel()
        fn()
      end
    end
  end
  open_panel(render, k)
end

--------------------------------------------------------------------------------
-- :VimNinja tip

local function short_url(path)
  return 'vimninja.com' .. path
end

function M.tip()
  local note = nil ---@type string|nil
  local function render()
    local last = store.data.last
    local def = last and tips.by_id[last.id]
    if not def then
      local lines = { { { '' } }, { { ' No tips yet.', 'VimNinjaTitle' } }, { { '' } } }
      vim.list_extend(lines, M.para('VimNinja watches how you edit. When it spots a slower way of doing something, it'
        .. ' suggests the faster one' .. M.every() .. ', and the same tip once a day at most.'))
      lines[#lines + 1] = { { '' } }
      lines[#lines + 1] = M.keyhelp({ { 'q', 'close' } })
      return lines
    end
    local st = store.tip(def.id)
    local lines = {
      { { '' } },
      { { ' ' .. M.ICON .. ' ', 'VimNinjaIcon' }, { last.title, 'VimNinjaTitle' }, { '   ' .. ago(last.at), 'VimNinjaMuted' } },
      { { '' } },
      { { ' Try    ', 'VimNinjaLabel' }, { last.try, 'VimNinjaKeys' } },
      { { ' Why    ', 'VimNinjaLabel' }, { def.why } },
      { { ' Learn  ', 'VimNinjaLabel' }, { def.page.title }, { '  ' .. short_url(def.page.path), 'VimNinjaMuted' } },
      { { '' } },
    }
    if def.review then
      table.insert(lines, #lines, { { ' Review ', 'VimNinjaLabel' }, { table.concat(def.review, ' '), 'VimNinjaKeys' }, { '  can go in your daily review on vimninja.com (r)', 'VimNinjaMuted' } })
    end
    if st.off then
      lines[#lines + 1] = { { ' Not watching for this habit any more.', 'VimNinjaOk' } }
      lines[#lines + 1] = { { '' } }
    elseif st.got_it then
      lines[#lines + 1] = { { ' Got it: this tip won\'t show again. Still counted in :VimNinja habits.', 'VimNinjaOk' } }
      lines[#lines + 1] = { { '' } }
    end
    if note then
      lines[#lines + 1] = { { ' ' .. note, 'VimNinjaMuted' } }
      lines[#lines + 1] = { { '' } }
    end
    local keys_ = {
      { 'o', 'open the lesson' },
      { 'g', st.got_it and 'show it again' or 'got it' },
      { 'x', st.off and 'watch again' or 'stop watching this' },
    }
    if def.review then keys_[#keys_ + 1] = { 'r', 'add to my review' } end
    keys_[#keys_ + 1] = { 'q', 'close' }
    lines[#lines + 1] = M.keyhelp(keys_)
    return lines
  end
  local function current()
    local last = store.data.last
    return last and tips.by_id[last.id]
  end
  open_panel(render, {
    o = function()
      local def = current()
      if def then
        open_url(def.page.path, 'tip-' .. def.id)
        note = 'Opened in your browser.'
        redraw()
      end
    end,
    g = function()
      local def = current()
      if not def then return end
      store.choose(def.id, 'got_it', not store.tip(def.id).got_it)
      redraw()
    end,
    x = function()
      local def = current()
      if not def then return end
      store.choose(def.id, 'off', not store.tip(def.id).off)
      redraw()
    end,
    r = function()
      local def = current()
      if not def or not def.review then return end
      note = 'Adding it to your review…'
      redraw()
      require('vimninja.account').add_to_review(def.review, function(_, msg)
        note = msg
        redraw()
      end)
    end,
  })
end

--------------------------------------------------------------------------------
-- :VimNinja habits

function M.habits()
  local note = nil ---@type string|nil
  local function render()
    local totals = store.totals(7)
    local list = {}
    for _, def in ipairs(tips.list) do
      local st = store.tip(def.id)
      if (totals[def.id] or 0) > 0 or st.off or st.got_it then
        list[#list + 1] = { def = def, n = totals[def.id] or 0, st = st }
      end
    end
    table.sort(list, function(a, b)
      if (a.st.off and 1 or 0) ~= (b.st.off and 1 or 0) then return not a.st.off end
      if a.n ~= b.n then return a.n > b.n end
      return a.def.id < b.def.id
    end)
    local lines = {
      { { '' } },
      { { ' Habits VimNinja spotted', 'VimNinjaTitle' }, { '   last 7 days, only on this computer', 'VimNinjaMuted' } },
      { { '' } },
    }
    panel.rows = {}
    if #list == 0 then
      vim.list_extend(lines, M.para('Nothing yet. Keep editing: when VimNinja spots a slower way of doing something, it counts it here, with the faster way.'))
    else
      local wide = 0
      for _, it in ipairs(list) do wide = math.max(wide, width(it.def.habit)) end
      for _, it in ipairs(list) do
        local status = it.st.off and 'not watching' or it.st.got_it and 'tip off' or ''
        -- the better way as the tip put it; a habit whose tip hasn't shown yet points at its lesson (o opens it)
        local try, try_hl = it.st.try, 'VimNinjaKeys'
        if not try then try, try_hl = 'lesson: ' .. it.def.page.title, 'VimNinjaMuted' end
        lines[#lines + 1] = {
          { (' %4s  '):format(it.n > 0 and (it.n .. '×') or ''), 'VimNinjaCount' },
          { it.def.habit .. string.rep(' ', wide - width(it.def.habit)), it.st.off and 'VimNinjaMuted' or nil },
          { '   ' },
          { try, it.st.off and 'VimNinjaMuted' or try_hl },
          { status ~= '' and ('   ' .. status) or '', 'VimNinjaMuted' },
        }
        panel.rows[#lines] = it.def
      end
    end
    lines[#lines + 1] = { { '' } }
    if note then
      vim.list_extend(lines, M.para(note))
      lines[#lines + 1] = { { '' } }
    end
    lines[#lines + 1] = M.keyhelp({ { 'o', 'open the lesson' }, { 'g', 'tip on/off' }, { 'x', 'watch on/off' }, { 'r', 'add to my review' }, { 'q', 'close' } })
    return lines
  end
  local function at_cursor()
    if not panel then return nil end
    local row = vim.api.nvim_win_get_cursor(panel.win)[1]
    return panel.rows[row]
  end
  local function toggle(field)
    return function()
      local def = at_cursor()
      if not def then return end
      store.choose(def.id, field, not store.tip(def.id)[field])
      redraw()
    end
  end
  local function open()
    local def = at_cursor()
    if def then open_url(def.page.path, 'habits-' .. def.id) end
  end
  local function add()
    local def = at_cursor()
    if not def then return end
    if not def.review then
      note = def.habit .. ': no drill for it in the review yet. Its lesson is a key away (o).'
      return redraw()
    end
    note = 'Adding ' .. table.concat(def.review, ' ') .. ' to your review…'
    redraw()
    require('vimninja.account').add_to_review(def.review, function(_, msg)
      note = msg
      redraw()
    end)
  end
  open_panel(render, { o = open, ['<CR>'] = open, g = toggle('got_it'), x = toggle('off'), r = add }, { cursorline = true, first_row = 4 })
end

--------------------------------------------------------------------------------
-- :VimNinja

function M.home()
  local coach = require('vimninja.coach')
  local function render()
    local totals = store.totals(7)
    local sum, top, topn = 0, nil, 0
    for id, n in pairs(totals) do
      sum = sum + n
      if n > topn then top, topn = id, n end
    end
    local state
    if not config.options.coach then
      state = { 'off in your setup (coach = false)', 'VimNinjaMuted' }
    elseif coach.paused then
      state = { 'paused until you resume or restart Neovim', 'VimNinjaMuted' }
    elseif coach.watching then
      state = { 'watching how you edit', 'VimNinjaOk' }
    else
      state = { 'not running (see :checkhealth vimninja)', 'VimNinjaMuted' }
    end
    local last = store.data.last
    local lines = {
      { { '' } },
      { { ' ' .. M.ICON .. ' VimNinja', 'VimNinjaTitle' }, { '   ' }, state },
      { { '' } },
    }
    -- practice first: it's what a day with VimNinja starts with
    local practice = require('vimninja.practice')
    local now = os.time() * 1000
    if practice.done_today() then
      lines[#lines + 1] = { { ' Today       ', 'VimNinjaLabel' }, { 'Daily 5 done ✓', 'VimNinjaOk' } }
    else
      local due = practice.due_count(now)
      lines[#lines + 1] = { { ' Today       ', 'VimNinjaLabel' }, { 'Daily 5', 'VimNinjaKeys' }, { due > 0 and (' · ' .. due .. (due == 1 and ' command' or ' commands') .. ' fading') or ' · two minutes on real code', 'VimNinjaMuted' } }
    end
    lines[#lines + 1] = { { '' } }
    if last and tips.by_id[last.id] then
      lines[#lines + 1] = { { ' Last tip    ', 'VimNinjaLabel' }, { last.title }, { '  →  ', 'VimNinjaMuted' }, { last.try, 'VimNinjaKeys' }, { '   ' .. ago(last.at), 'VimNinjaMuted' } }
    else
      lines[#lines + 1] = { { ' Last tip    ', 'VimNinjaLabel' }, { 'none yet', 'VimNinjaMuted' } }
    end
    if sum > 0 then
      lines[#lines + 1] = {
        { ' This week   ', 'VimNinjaLabel' },
        { sum == 1 and '1 slow move' or (sum .. ' slow moves'), 'VimNinjaCount' },
        { ' spotted · most often: ' },
        { tips.by_id[top].habit },
      }
    else
      lines[#lines + 1] = { { ' This week   ', 'VimNinjaLabel' }, { 'nothing spotted yet', 'VimNinjaMuted' } }
    end
    local nxt = practice.next_lesson()
    if not nxt then
      lines[#lines + 1] = { { ' Learn       ', 'VimNinjaLabel' }, { 'the course is at ' }, { 'vimninja.com', 'VimNinjaKeys' } }
    elseif nxt.done == nxt.total then
      lines[#lines + 1] = { { ' Learn       ', 'VimNinjaLabel' }, { 'all ' .. nxt.total .. ' free lessons done ✓', 'VimNinjaOk' }, { '  the rest are on vimninja.com', 'VimNinjaMuted' } }
    else
      local part = nxt.parts > 1 and (' · part %d of %d'):format(nxt.part, nxt.parts) or ''
      lines[#lines + 1] = { { ' Learn       ', 'VimNinjaLabel' }, { 'next: ' }, { nxt.title, 'VimNinjaKeys' }, { part .. ('   %d of %d lessons done'):format(nxt.done, nxt.total), 'VimNinjaMuted' } }
    end
    local acct = require('vimninja.account').get()
    if acct then
      lines[#lines + 1] = { { ' Account     ', 'VimNinjaLabel' }, { 'connected as ' }, { acct.name, 'VimNinjaKeys' } }
    else
      lines[#lines + 1] = { { ' Account     ', 'VimNinjaLabel' }, { 'not connected: tips can go in your review once you are', 'VimNinjaMuted' } }
    end
    lines[#lines + 1] = { { '' } }
    lines[#lines + 1] = M.keyhelp({
      { 'd', 'Daily 5' },
      { 'p', 'practise' },
      { 'l', 'learn' },
      { 'g', 'golf' },
      { 'k', 'your keys' },
    })
    lines[#lines + 1] = M.keyhelp({
      { 't', 'last tip' },
      { 'h', 'habits' },
      { 's', coach.paused and 'resume coaching' or 'pause coaching' },
      { 'c', acct and 'disconnect' or 'connect' },
      { 'w', 'vimninja.com' },
      { 'q', 'close' },
    })
    return lines
  end
  open_panel(render, {
    t = function() M.tip() end,
    h = function() M.habits() end,
    d = function()
      close_panel()
      require('vimninja.practice').today()
    end,
    p = function()
      close_panel()
      require('vimninja.practice').practice()
    end,
    l = function()
      close_panel()
      require('vimninja.practice').learn()
    end,
    g = function()
      close_panel()
      require('vimninja.practice').golf()
    end,
    k = function() M.keys() end,
    s = function()
      if coach.paused then coach.resume() else coach.pause() end
      redraw()
    end,
    w = function() open_url('/learn', 'home') end,
    c = function()
      if require('vimninja.account').get() then
        require('vimninja.account').disconnect()
        redraw()
      else
        M.connect()
      end
    end,
  })
end

--------------------------------------------------------------------------------
-- :VimNinja keys

function M.keys()
  local km = require('vimninja.keymaps')
  local changed = km.changed()
  local goals = km.goals()
  local function render()
    local lines = { { { '' } }, { { ' Your keys', 'VimNinjaTitle' }, { '   what your config does with Vim’s keys', 'VimNinjaMuted' } }, { { '' } } }
    if #changed == 0 then
      vim.list_extend(lines, M.para('Your config keeps Vim’s keys as Vim has them: everything the course teaches works as taught.'))
    else
      local wide = 0
      for _, c in ipairs(changed) do wide = math.max(wide, width(c.lhs)) end
      lines[#lines + 1] = { { ' ' .. string.rep(' ', wide) .. '   ', 'VimNinjaLabel' }, { 'in Vim', 'VimNinjaLabel' } }
      for _, c in ipairs(changed) do
        lines[#lines + 1] = { { ' ' .. c.lhs .. string.rep(' ', wide - width(c.lhs)), 'VimNinjaKeys' }, { '   ' .. c.vim, 'VimNinjaMuted' } }
        lines[#lines + 1] = { { ' ' .. string.rep(' ', wide) .. '   → ', 'VimNinjaLabel' }, { c.now } }
      end
      lines[#lines + 1] = { { '' } }
      vim.list_extend(lines, M.para('When a lesson teaches one of these, it means Vim’s; in your files it does what your config says.'))
    end
    lines[#lines + 1] = { { '' } }
    local keys_ = {}
    if #goals > 0 then keys_[#keys_ + 1] = { 'p', ('practise the new ones (%d)'):format(#goals) } end
    keys_[#keys_ + 1] = { 'q', 'close' }
    lines[#lines + 1] = M.keyhelp(keys_)
    return lines
  end
  open_panel(render, {
    p = #goals > 0 and function()
      close_panel()
      local function round()
        require('vimninja.play').start({
          title = 'Your keys',
          goals = goals,
          on_done = function(results)
            require('vimninja.practice').card('Your keys', results, {
              footer = 'These are your config’s keys: the course teaches Vim’s, so its lessons won’t practise them.',
              again = round,
            })
          end,
        })
      end
      round()
    end or nil,
  })
end

--------------------------------------------------------------------------------
-- :VimNinja connect

function M.connect()
  local account = require('vimninja.account')
  if account.get() then
    vim.notify('VimNinja is connected as ' .. account.get().name .. '. :VimNinja disconnect to stop.', vim.log.levels.INFO, { title = 'VimNinja' })
    return
  end
  local c = nil ---@type vimninja.Connecting|nil
  local function render()
    local lines = { { { '' } }, { { ' Connect to your vimninja.com account', 'VimNinjaTitle' } }, { { '' } } }
    if not c or c.state == 'starting' then
      lines[#lines + 1] = { { ' Asking vimninja.com for a code…', 'VimNinjaMuted' } }
    elseif c.state == 'waiting' then
      lines[#lines + 1] = { { '   ' .. c.code .. '   ', 'VimNinjaKeys' } }
      lines[#lines + 1] = { { '' } }
      vim.list_extend(lines, M.para((c.opened and 'Your browser opened vimninja.com/connect. ' or 'Open ' .. c.url .. ' in your browser. ')
        .. 'Check it shows this same code, then press Connect there, signed in. This finishes on its own.'))
      lines[#lines + 1] = { { '' } }
      lines[#lines + 1] = { { ' Waiting for you to approve it…', 'VimNinjaMuted' } }
    elseif c.state == 'done' then
      lines[#lines + 1] = { { ' Connected as ', 'VimNinjaOk' }, { (account.get() or {}).name or 'your account', 'VimNinjaOk' } }
      lines[#lines + 1] = { { '' } }
      vim.list_extend(lines, M.para('In :VimNinja tip and :VimNinja habits, r now puts a command in your daily review on vimninja.com.'))
    elseif c.state == 'failed' then
      vim.list_extend(lines, M.para(c.message or 'That didn’t work. Try again in a moment.'))
    else
      lines[#lines + 1] = { { ' Stopped. Nothing was connected.', 'VimNinjaMuted' } }
    end
    lines[#lines + 1] = { { '' } }
    vim.list_extend(lines, M.para('Connecting sends nothing you type: only the commands you add to your review.'))
    lines[#lines + 1] = { { '' } }
    lines[#lines + 1] = M.keyhelp({ { 'q', (c and c.state == 'waiting') and 'stop' or 'close' } })
    return lines
  end
  open_panel(render, {}, { on_close = function()
    if c then c.cancel() end
  end })
  c = account.connect(function(state)
    -- the panel closed while waiting, and it went through: say so
    if state.state == 'done' and not (panel and panel.render == render) then
      vim.notify('VimNinja is connected as ' .. ((account.get() or {}).name or 'your account') .. '.', vim.log.levels.INFO, { title = 'VimNinja' })
    end
    redraw()
  end)
  redraw()
end

return M
