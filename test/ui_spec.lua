-- What the user sees: the tip as it happens, :VimNinja, :VimNinja tip, :VimNinja habits, :checkhealth.
local t = require('helpers')

package.loaded['vimninja.ui'] = nil -- coach_spec replaced ui.hint
local ui = require('vimninja.ui')
local store = require('vimninja.store')
local tips = require('vimninja.tips')
local config = require('vimninja.config')
require('vimninja').setup({ interval = 0, pause_ms = 100000 })

-- headless Neovim's own screen size; tests that change it put it back (a redraw after a resize without a UI can
-- crash Neovim 0.11's grid code: seen in :checkhealth)
local COLS, LINES = vim.o.columns, vim.o.lines

local function floats()
  local out = {}
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(w).relative ~= '' then out[#out + 1] = w end
  end
  return out
end

-- a panel's text, each line break and the indent after it as one space: what it says, wherever a narrow screen wraps it
local function text(win)
  local s = table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false), '\n')
  return (s:gsub('\n%s*', ' '))
end

local function press(k) vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(k, true, false, true), 'xt', false) end

t.before_each(function()
  ui.close_hint()
  ui.close_panel()
  os.remove(store.path())
  store.data = { v = 1, days = {}, tips = {}, last_tip_at = 0 }
  store.delta = {}
  config.set({ interval = 0, pause_ms = 100000 })
  vim.o.columns, vim.o.lines = COLS, LINES
  t.buffer()
end)

t.it('a tip shows in a small window that takes no focus, and says what to type', function()
  local win = vim.api.nvim_get_current_win()
  ui.hint(tips.by_id['mash-jk'], 'j × 8', '8j  or  }', false)
  local f = floats()
  t.eq(1, #f)
  t.eq(win, vim.api.nvim_get_current_win())
  t.eq(false, vim.api.nvim_win_get_config(f[1]).focusable)
  local s = text(f[1])
  t.truthy(s:find('j × 8', 1, true), 'title')
  t.truthy(s:find('8j  or  }', 1, true), 'suggestion')
  t.truthy(s:find(':VimNinja tip', 1, true), 'how to see more')
  t.eq('◆ 8j  or  }', ui.status())
end)

t.it('it goes away by itself', function()
  config.set({ interval = 0, hint_ms = 1000 })
  ui.hint(tips.by_id['mash-x'], 'x × 4', 'dw', false)
  t.eq(1, #floats())
  vim.wait(1500, function() return #floats() == 0 end)
  t.eq(0, #floats())
  t.eq('', ui.status())
end)

t.it('the first tip explains how often tips come', function()
  config.set({ interval = 600 })
  ui.hint(tips.by_id['mash-x'], 'x × 4', 'dw', true)
  t.truthy(text(floats()[1]):find('one at most every 10 minutes', 1, true))
  config.set({ interval = 60 })
  t.eq(': one at most every minute', ui.every())
  config.set({ interval = 0 })
  t.eq('', ui.every())
end)

t.it('a new tip replaces the old one (never two at once)', function()
  ui.hint(tips.by_id['mash-x'], 'x × 4', 'dw', false)
  ui.hint(tips.by_id['ko'], 'k then o', 'O', false)
  t.eq(1, #floats())
end)

t.it('fits a narrow terminal', function()
  vim.o.columns = 40
  ui.hint(tips.by_id['use-dot'], 'The same change, typed again', 'A…<Esc>, j, then .', true)
  local cfg = vim.api.nvim_win_get_config(floats()[1])
  ui.close_hint()
  vim.o.columns = COLS
  t.truthy(cfg.width <= 40 - 4, 'width ' .. cfg.width)
end)

t.it('wrapping never leaves an opening bracket alone at a line’s end ({ } stay together)', function()
  local why = 'A count jumps straight there, and { } jump a paragraph.'
  for w = 20, 60 do
    for _, l in ipairs(ui.wrap(why, w)) do
      t.truthy(not l:find('[%[{(]$'), ('at %d columns: %q'):format(w, l))
    end
    t.eq(why, table.concat(ui.wrap(why, w), ' '), 'every word, in order')
  end
end)

t.it('in a narrow terminal a notification’s lines fit the notifier (40% of the screen)', function()
  local got
  local real, cols = vim.notify, vim.o.columns
  vim.notify = function(msg) got = msg end
  vim.o.columns = 92
  ui.hint(tips.by_id['mash-jk'], 'j × 6', '6j  or  }', false)
  vim.o.columns = cols
  vim.notify = real
  for line in got:gmatch('[^\n]+') do
    t.truthy(vim.fn.strdisplaywidth(line) <= math.floor(92 * 0.4) - 3, 'fits: ' .. line)
  end
  t.truthy(got:find('and { }', 1, true) or got:find('{ }', 1, true), 'nothing cut: ' .. got)
end)

t.it('with a notification plugin, the tip goes through vim.notify', function()
  local got
  local real = vim.notify
  vim.notify = function(msg, _, opts) got = { msg = msg, title = opts and opts.title } end
  ui.hint(tips.by_id['mash-x'], 'x × 4', 'dw', false)
  local short = got
  ui.hint(tips.by_id['use-dot'], 'The same change, typed again', 'A…<Esc>, j, then .', true)
  vim.notify = real
  t.eq(0, #floats())
  t.truthy(got.msg:find('→  A…<Esc>, j, then .', 1, true), got.msg)
  got = short
  t.eq('VimNinja', got.title)
  t.truthy(got.msg:find('x × 4  →  dw', 1, true))
  for line in got.msg:gmatch('[^\n]+') do
    t.truthy(vim.fn.strdisplaywidth(line) <= 44, 'narrow enough: ' .. line)
  end
end)

t.it(':VimNinja tip with no tip yet explains what will happen', function()
  ui.tip()
  t.truthy(text(vim.api.nvim_get_current_win()):find('No tips yet', 1, true))
  press('q')
  t.eq(0, #floats())
end)

t.it(':VimNinja tip: the last tip, its lesson, got it, stop watching', function()
  store.data.last = { id = 'mash-jk', try = '8j  or  }', title = 'j × 8', at = os.time() - 120 }
  ui.tip()
  local s = text(vim.api.nvim_get_current_win())
  t.truthy(s:find('Try    8j  or  }', 1, true), 'try')
  t.truthy(s:find('Move without the mouse', 1, true), 'lesson title')
  t.truthy(s:find('vimninja.com/learn/hjkl', 1, true), 'lesson link')
  t.truthy(s:find('2 min ago', 1, true), 'when')
  press('g')
  t.eq(true, store.tip('mash-jk').got_it)
  t.truthy(text(vim.api.nvim_get_current_win()):find("won't show again", 1, true), 'got it said')
  press('g')
  t.eq(false, store.tip('mash-jk').got_it)
  press('x')
  t.eq(true, store.tip('mash-jk').off)
  press('x')
  t.eq(false, store.tip('mash-jk').off)
  press('<Esc>')
  t.eq(0, #floats())
end)

t.it('o opens the lesson in the browser, tagged as coming from Neovim', function()
  local opened
  local real = vim.ui.open
  vim.ui.open = function(url)
    opened = url
    return {}
  end
  store.data.last = { id = 'use-dot', try = 'x', title = 'y', at = os.time() }
  ui.tip()
  press('o')
  vim.ui.open = real
  t.eq('https://www.vimninja.com/learn/dot?utm_source=neovim&utm_medium=plugin&utm_content=tip-use-dot', opened)
  t.truthy(text(vim.api.nvim_get_current_win()):find('Opened in your browser', 1, true))
  press('q')
end)

t.it('every tip links to a free page that exists in the course', function()
  local root = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2))))
  if not vim.uv.fs_stat(root .. '/src/content') then return end -- the plugin on its own, without the website
  for _, def in ipairs(tips.list) do
    local kind, slug = def.page.path:match('^/([%w-]+)/([%w-]+)$')
    local file = kind == 'learn' and ('src/content/lessons/' .. slug .. '.ts')
      or ('src/content/howto/' .. slug .. '.ts')
    t.truthy(vim.uv.fs_stat(root .. '/' .. file), def.id .. ' -> ' .. file)
  end
end)

t.it('the website’s demos have the coach’s words (else: nvim -l scripts/editor-pages/nvim-copy.lua)', function()
  local root = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2))))
  local f = io.open(root .. '/src/content/neovim-copy.json', 'r')
  if not f then return end -- the plugin on its own, without the website
  local have = f:read('*a')
  f:close()
  _G.VIMNINJA_COPY_RETURN = true
  local want = dofile(root .. '/scripts/editor-pages/nvim-copy.lua')
  _G.VIMNINJA_COPY_RETURN = nil
  t.eq(want, have)
end)

t.it(':VimNinja habits lists what was seen, most often first', function()
  local day = store.today()
  store.data.days[day] = { ['mash-jk'] = 12, ['mash-x'] = 3 }
  store.tip('mash-jk').try = '8j  or  }'
  store.tip('mash-x').off = true
  ui.habits()
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  t.truthy(lines[4]:find('12×', 1, true) and lines[4]:find('j or k', 1, true), lines[4])
  -- the second habit, with however many rows a narrow screen gives it
  local second = table.concat(vim.list_slice(lines, 5, 6), ' ')
  t.truthy(second:find('3×', 1, true) and second:find('not watching', 1, true), second)
  -- a habit whose tip hasn't shown yet points at its lesson, rather than naming the habit twice
  t.truthy(second:find('lesson: ', 1, true) and not second:find('x x x.*x x x'), second)
  -- the cursor starts on the first habit; x toggles it
  t.eq(4, vim.api.nvim_win_get_cursor(0)[1])
  press('x')
  t.eq(true, store.tip('mash-jk').off)
  press('q')
end)

t.it(':VimNinja habits: each habit against the week before, once there are two weeks', function()
  store.data.days, store.data.active = {}, {}
  for _, n in ipairs({ 0, 1, 2, 8, 9, 13 }) do
    store.data.active[store.day(n)] = true
  end
  store.data.days[store.day(1)] = { ['mash-jk'] = 3, ['dd-again'] = 4 }
  store.data.days[store.day(9)] = { ['mash-jk'] = 9, ['mash-x'] = 6, ['dd-again'] = 4 }
  ui.habits()
  local s = text(vim.api.nvim_get_current_win())
  -- 1 a day against 3 a day
  t.truthy(s:find('↓ 67%', 1, true), s)
  -- gone this week, still listed
  t.truthy(s:find('x x x', 1, true) and s:find('gone ✓', 1, true), s)
  -- 4 on 3 days against 4 on 3 days
  t.truthy(s:find('steady', 1, true), s)
  t.truthy(s:find('per day you edited', 1, true), s)
  press('q')
end)

t.it(':VimNinja habits: until there are two weeks, it says when the comparison starts', function()
  store.data.days, store.data.active = {}, {}
  store.data.active[store.day(2)] = true
  store.data.days[store.today()] = { ['mash-jk'] = 3 }
  ui.habits()
  local s = text(vim.api.nvim_get_current_win())
  t.truthy(s:find('In 11 days, each habit shows how it compares with the week before.', 1, true), s)
  t.eq(nil, s:find('↓', 1, true))
  press('q')
end)

t.it(':VimNinja home: the trend line, only with two weeks to compare', function()
  store.data.days, store.data.active = {}, {}
  for _, n in ipairs({ 0, 1, 8, 9, 13 }) do
    store.data.active[store.day(n)] = true
  end
  store.data.days[store.day(1)] = { ['mash-jk'] = 4 }
  -- 2 a day (4 on 2 days) against 4 a day (12 on 3 days)
  store.data.days[store.day(8)] = { ['mash-jk'] = 12 }
  ui.home()
  local s = text(vim.api.nvim_get_current_win())
  t.truthy(s:find('↓ 50% fewer slow moves a day than the week before', 1, true), s)
  press('q')
  store.data.active = { [store.today()] = true }
  ui.home()
  t.eq(nil, text(vim.api.nvim_get_current_win()):find('Trend', 1, true))
  press('q')
end)

t.it('week trend words: fewer, more, about the same, none, and not on too little', function()
  local w = { ready = true, now_days = 2, before_days = 2, now = {}, before = {} }
  local function say(now, before)
    w.now, w.before = { a = now }, { a = before }
    local c = ui.week_trend(w)
    return c and c[1] or nil
  end
  t.eq('↓ 50% fewer slow moves a day than the week before', say(5, 10))
  t.eq('↑ 50% more slow moves a day than the week before', say(15, 10))
  t.eq('about as many slow moves a day as the week before', say(10, 10))
  t.eq('no slow moves this week ✓', say(0, 10))
  t.eq(nil, say(3, 4))
  w.ready = false
  t.eq(nil, say(5, 10))
  -- habit by habit
  w.ready = true
  t.eq('new', ui.trend(3, 0, w))
  t.eq(nil, ui.trend(1, 1, w))
  t.eq('gone ✓', ui.trend(0, 3, w))
end)

t.it(':VimNinja habits when nothing has been seen', function()
  ui.habits()
  t.truthy(text(vim.api.nvim_get_current_win()):find('Nothing yet', 1, true))
  press('q')
end)

t.it(':VimNinja home: state, last tip, the week; t and h open the others; p pauses', function()
  store.data.days[store.today()] = { ['mash-jk'] = 5 }
  store.data.last = { id = 'mash-jk', try = '8j  or  }', title = 'j × 8', at = os.time() }
  ui.home()
  local s = text(vim.api.nvim_get_current_win())
  t.truthy(s:find('watching how you edit', 1, true), 'state')
  t.truthy(s:find('5 slow moves spotted', 1, true), 'week')
  press('s')
  t.eq(true, require('vimninja.coach').paused)
  t.truthy(text(vim.api.nvim_get_current_win()):find('paused', 1, true))
  press('s')
  t.eq(false, require('vimninja.coach').paused)
  press('t')
  t.eq(1, #floats())
  t.truthy(text(vim.api.nvim_get_current_win()):find('Try', 1, true))
  press('q')
  t.eq(0, #floats())
end)

t.it('in an 80- or 60-column terminal every panel fits whole, its keys included (q close never cut off)', function()
  store.data.days[store.today()] = { ['mash-jk'] = 5 }
  store.data.last = { id = 'mash-jk', try = '8j  or  }', title = 'j × 8', at = os.time() }
  for _, cols in ipairs({ 80, 60 }) do
    vim.o.columns = cols
    for name, open in pairs({ home = ui.home, tip = ui.tip, habits = ui.habits }) do
      open()
      local win = vim.api.nvim_get_current_win()
      local width = vim.api.nvim_win_get_width(win)
      local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
      for _, l in ipairs(lines) do
        local fits = vim.fn.strdisplaywidth(l) <= width
        t.truthy(fits, ('%s at %d columns: %q is wider than its window (%d)'):format(name, cols, l, width))
      end
      t.truthy(table.concat(lines, '\n'):find('q close', 1, true), ('%s at %d columns says q close'):format(name, cols))
      if name == 'tip' then
        local why = 'A count jumps straight there, and { } jump a paragraph.'
        t.truthy(text(win):find(why, 1, true), 'the tip’s why, whole, however it wraps: ' .. text(win))
      end
      t.eq(#lines, vim.api.nvim_win_get_height(win), name .. ': every line shows')
      ui.close_panel()
    end
  end
  vim.o.columns = COLS
end)

t.it(':VimNinja home names the next lesson, and its part once one is under way', function()
  local lessons = require('vimninja.pack').get().lessons
  ui.home()
  local s = text(vim.api.nvim_get_current_win())
  t.truthy(s:find('next: ' .. lessons[1].title, 1, true), s)
  t.truthy(s:find('0 of ' .. #lessons .. ' lessons done', 1, true), s)
  press('q')
  store.data.practice.lessons[lessons[1].slug] = { done = true, stars = 3 }
  store.data.practice.lessons[lessons[2].slug] = { next = 9 }
  ui.home()
  s = text(vim.api.nvim_get_current_win())
  t.truthy(s:find('next: ' .. lessons[2].title .. ' · part 2 of', 1, true), s)
  t.truthy(s:find('1 of ' .. #lessons .. ' lessons done', 1, true), s)
  press('q')
  for _, l in ipairs(lessons) do
    store.data.practice.lessons[l.slug] = { done = true }
  end
  ui.home()
  t.truthy(text(vim.api.nvim_get_current_win()):find('all ' .. #lessons .. ' free lessons done', 1, true))
  press('q')
  store.data.practice.lessons = {}
end)

t.it('leaving a panel closes it', function()
  ui.home()
  vim.cmd('wincmd p')
  vim.wait(50)
  t.eq(0, #floats())
end)

t.it('the command: completion and a wrong name', function()
  local vn = require('vimninja')
  t.eq({ 'habits' }, vn.complete('h'))
  local said
  local real = vim.notify
  vim.notify = function(msg) said = msg end
  vn.command('nope')
  vim.notify = real
  t.truthy(said and said:find('no such command', 1, true))
end)

t.it(':checkhealth vimninja reports no errors', function()
  vim.cmd('checkhealth vimninja')
  -- newer Neovims fill the report after the command returns: wait for its last line (the state file)
  local buf = vim.api.nvim_get_current_buf()
  local function report() return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n') end
  vim.wait(5000, function()
    local r = report()
    return r:find('State file:', 1, true) ~= nil or r:find('Cannot write', 1, true) ~= nil
  end, 20)
  local s = report()
  t.truthy(s:find('VimNinja ' .. require('vimninja').version, 1, true), 'names its version')
  t.truthy(s:find('The coach is watching', 1, true), s)
  t.truthy(s:find('makes no network request', 1, true))
  t.eq(nil, s:find('ERROR', 1, true))
  vim.cmd('bwipeout!')
end)

t.it(':help vimninja: the help file builds its tags', function()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2)))
  vim.fn.writefile(vim.fn.readfile(root .. '/doc/vimninja.txt'), dir .. '/vimninja.txt')
  vim.cmd('helptags ' .. vim.fn.fnameescape(dir))
  local tags = table.concat(vim.fn.readfile(dir .. '/tags'), '\n')
  for _, tag in ipairs({ 'vimninja.txt', ':VimNinja', 'vimninja-habits', 'vimninja-privacy', 'vimninja-plugins' }) do
    t.truthy(tags:find(tag, 1, true), tag)
  end
end)

t.it('the help lists every habit', function()
  local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2)))
  local help = table.concat(vim.fn.readfile(root .. '/doc/vimninja.txt'), '\n')
  for _, def in ipairs(tips.list) do
    t.truthy(help:find('\n' .. def.id .. ' ', 1, true), def.id)
  end
end)

t.it("panels open with a border set by 'winborder' too", function()
  if vim.fn.exists('+winborder') == 0 then return end
  local old = vim.o.winborder
  vim.o.winborder = 'single'
  ui.home()
  t.eq(1, #floats())
  press('q')
  ui.hint(tips.by_id['mash-x'], 'x × 4', 'dw', false)
  t.eq(1, #floats())
  ui.close_hint()
  vim.o.winborder = old
end)

t.it(
  'inside VS Code, a tip goes to VimNinja for VS Code (vimninja.nvimTip), or to a VS Code notification without it',
  function()
    local calls, notes = {}, {}
    package.loaded['vscode'] = {
      action = function(name, opts)
        calls[#calls + 1] = { name = name, args = opts.args }
        opts.callback(#calls > 1 and 'command not found' or nil)
      end,
      notify = function(msg) notes[#notes + 1] = msg end,
    }
    vim.g.vscode = true
    ui.hint(tips.by_id['mash-jk'], 'j × 8', '8j  or  }', true)
    t.eq(0, #floats())
    t.eq('vimninja.nvimTip', calls[1].name)
    t.eq('mash-jk', calls[1].args[1].id)
    t.eq('/learn/hjkl', calls[1].args[1].path)
    t.eq(0, #notes)
    ui.hint(tips.by_id['mash-x'], 'x × 4', 'dw', false)
    t.truthy(notes[1] and notes[1]:find('x × 4', 1, true), 'falls back to a notification')
    vim.g.vscode = nil
    package.loaded['vscode'] = nil
  end
)
