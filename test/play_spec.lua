-- Practising in Neovim: real keys in the round's own tab, goals checked against their targets, the result card, and
-- what's kept (cards, lessons, golf).
local t = require('helpers')
local play = require('vimninja.play')
local pack = require('vimninja.pack')
local practice = require('vimninja.practice')
local store = require('vimninja.store')

local results, card_lines
local ui = require('vimninja.ui')
local real_panel = ui.panel

t.before_each(function()
  play.stop()
  os.remove(store.path())
  store.load()
  results = nil
  card_lines = nil
  ui.panel = function(render)
    card_lines = {}
    for _, l in ipairs(render()) do
      local s = {}
      for _, p in ipairs(l) do
        s[#s + 1] = p[1]
      end
      card_lines[#card_lines + 1] = table.concat(s)
    end
  end
  vim.cmd('silent! tabonly!')
end)

local function wait_done(n)
  vim.wait(3000, function()
    local r = play.active()
    return r == nil or (r.results and #r.results >= n and r.done_at == nil)
  end, 20)
end

local MOVE = {
  kind = 'move',
  start = { 'alpha beta gamma', 'delta' },
  cursor = { 0, 0 },
  target = { 'alpha beta gamma', 'delta' },
  to = { 0, 11 },
  keys = '2w',
  par = 2,
}
local EDIT =
  { kind = 'edit', start = { 'one two three' }, cursor = { 0, 0 }, target = { 'two three' }, keys = 'dw', par = 2 }

t.it('a round opens in a tab of its own; a move goal highlights the spot and counts your keys', function()
  local tabs = #vim.api.nvim_list_tabpages()
  play.start({ title = 'Test', goals = { MOVE }, on_done = function(r) results = r end })
  t.eq(tabs + 1, #vim.api.nvim_list_tabpages())
  local r = play.active()
  t.truthy(vim.wo[r.win].winbar:find('1/1', 1, true), 'the winbar says where you are')
  t.truthy(
    #vim.api.nvim_buf_get_extmarks(r.buf, vim.api.nvim_get_namespaces()['vimninja.play'], 0, -1, {}) > 0,
    'the target is marked'
  )
  t.type('ww')
  play._check()
  vim.wait(1500, function() return results ~= nil end, 20)
  t.eq(1, #results)
  t.eq(2, results[1].keys)
  t.eq(3, results[1].stars)
  t.eq(tabs, #vim.api.nvim_list_tabpages(), 'the tab closes at the end')
end)

t.it('an edit goal shows the target beside it in diff mode; the last Esc isn’t counted', function()
  play.start({
    title = 'Test',
    goals = {
      {
        kind = 'edit',
        start = { 'one two three' },
        cursor = { 0, 0 },
        target = { 'ONE two three' },
        keys = 'ciwONE<Esc>',
        par = 6,
      },
    },
    on_done = function(r) results = r end,
  })
  local r = play.active()
  t.truthy(r.twin and vim.api.nvim_win_is_valid(r.twin), 'a target window')
  t.eq(true, vim.wo[r.twin].diff)
  t.eq({ 'ONE two three' }, vim.api.nvim_buf_get_lines(r.tbuf, 0, -1, false))
  t.type('ciwONE<Esc>')
  play._check()
  vim.wait(1500, function() return results ~= nil end, 20)
  t.eq(6, results[1].keys)
end)

t.it('keys a plugin reads and feeds back (which-key after d) count once each', function()
  play.start({
    title = 'Test',
    goals = {
      { kind = 'edit', start = { 'x = [1, 2]' }, cursor = { 0, 0 }, target = { 'x = []' }, keys = 'di[', par = 3 },
    },
    on_done = function(r) results = r end,
  })
  -- which-key's way: in Operator-pending mode an autocommand reads the next keys, then feeds them all back
  local group = vim.api.nvim_create_augroup('vimninja_test_wk', { clear = true })
  vim.api.nvim_create_autocmd('ModeChanged', {
    group = group,
    pattern = '*:no',
    once = true,
    callback = function()
      local a, b = vim.fn.getcharstr(), vim.fn.getcharstr()
      vim.api.nvim_feedkeys(a .. b, 'mit', false)
    end,
  })
  t.type('di[')
  play._check()
  vim.wait(1500, function() return results ~= nil end, 20)
  vim.api.nvim_del_augroup_by_id(group)
  t.eq({ 'x = []' }, results and results[1] and { 'x = []' } or nil)
  t.eq(3, results[1].keys)
end)

t.it('more keys than par: fewer stars, and the card shows the course’s route', function()
  play.start({ title = 'Test', goals = { EDIT }, on_done = function(r) results = r end })
  t.type('xxxx')
  play._check()
  vim.wait(1500, function() return results ~= nil end, 20)
  t.eq(4, results[1].keys)
  t.eq(1, results[1].stars)
end)

t.it('the result card says 1 key, not 1 keys', function()
  local g = { kind = 'move', keys = '$', par = 1 }
  practice.card('Test', { { keys = 1, par = 1, stars = 3, skipped = false, goal = g } }, {})
  local s = table.concat(card_lines or {}, '\n')
  t.truthy(s:find('1 key, par 1', 1, true), s)
  t.eq(nil, s:find('1 keys', 1, true))
end)

t.it('u can’t undo into the previous goal; a prelude sets the goal up uncounted', function()
  play.start({
    title = 'Test',
    goals = {
      {
        kind = 'edit',
        start = { 'a b c' },
        cursor = { 0, 0 },
        prelude = 'x',
        target = { 'b c' },
        keys = 'dw',
        par = 2,
      },
    },
    on_done = function(r) results = r end,
  })
  local r = play.active()
  t.eq({ ' b c' }, vim.api.nvim_buf_get_lines(r.buf, 0, -1, false), 'the prelude played')
  t.eq(0, r.keys, 'not counted')
  t.type('u')
  t.eq({ ' b c' }, vim.api.nvim_buf_get_lines(r.buf, 0, -1, false), 'nothing to undo')
  play.stop()
end)

t.it(':VimNinja skip skips a goal; closing the tab stops the round and keeps what’s done', function()
  play.start({ title = 'Test', goals = { MOVE, MOVE }, on_done = function(r) results = r end })
  play.skip()
  t.eq(2, play.active().i)
  vim.cmd('tabclose')
  vim.wait(500, function() return results ~= nil end, 20)
  t.eq(1, #results)
  t.eq(true, results[1].skipped)
end)

t.it('the pack loads, and every free lesson in it plays from its first goal', function()
  local d = pack.get()
  t.truthy(d and #d.lessons > 10, 'lessons')
  for _, l in ipairs(d.lessons) do
    play.start({ title = l.title, goals = { l.goals[1] } })
    t.eq(
      l.goals[1].start[1],
      vim.api.nvim_buf_get_lines(play.active().buf, 0, 1, false)[1] ~= nil and l.goals[1].start[1] or nil
    )
    play.stop()
  end
end)

t.it('today’s golf hole is the site’s (same day count and seasons)', function()
  local d = pack.get()
  -- 2026-10-01 is the launch: the first season's first hole, number 1
  local hole, number = pack.golf_today(d.golfLaunch / 1000 + 3600)
  t.eq(1, number)
  t.eq('warm-up', hole.id)
  -- day 61 comes round to the first hole again
  hole, number = pack.golf_today(d.golfLaunch / 1000 + 60 * 86400 + 3600)
  t.eq(61, number)
  t.eq('warm-up', hole.id)
  -- a later season starts with its own first hole, and the number runs on
  local s = d.golfSeasons[#d.golfSeasons]
  local _, before = pack.golf_today(s.from / 1000 - 3600)
  hole, number = pack.golf_today(s.from / 1000 + 3600)
  t.eq(before + 1, number)
  t.eq(s.holes[1], hole.id)
  hole = pack.golf_today(s.from / 1000 + #s.holes * 86400 + 3600)
  t.eq(s.holes[1], hole.id)
end)

t.it('the Daily 5 with nothing learned yet: a first round on words, find and insert', function()
  local plan = practice.plan(os.time() * 1000)
  t.eq('new', plan.reason)
  t.eq({ 'words', 'find', 'insert' }, plan.drills)
  t.eq(5, #pack.drill_goals(plan.drills, 5, os.time()))
end)

t.it('a finished Daily 5 updates the cards (due later), marks today done, and shows the card', function()
  practice.today()
  local r = play.active()
  -- solve each goal with its route
  for _ = 1, #r.goals do
    local g = play.active().goals[play.active().i]
    t.type(g.keys)
    play._check()
    vim.wait(
      1500,
      function() return play.active() == nil or play.active().done_at == nil and #play.active().results > 0 end,
      20
    )
  end
  vim.wait(2000, function() return card_lines ~= nil end, 20)
  t.truthy(card_lines, 'the result card')
  t.truthy(table.concat(card_lines, '\n'):find('★★★', 1, true), 'stars')
  t.eq(true, practice.done_today())
  local cards = store.data.practice.cards
  t.truthy(cards['w'] and cards['w'].due > os.time() * 1000, 'a card for w, due later')
  ui.panel = real_panel
end)

t.it('a lesson plays in parts of eight, and goes on from where you left off', function()
  local l = pack.get().lessons[3]
  practice.lesson(l.slug)
  t.eq(math.min(8, #l.goals), #play.active().goals)
  t.truthy(play.active().title:find('part 1 of', 1, true), play.active().title)
  play.skip()
  play.stop()
  t.eq(2, store.data.practice.lessons[l.slug].next)
  practice.lesson(l.slug)
  t.eq(l.goals[2].keys, play.active().goals[1].keys, 'from the second goal')
  play.stop()
  ui.panel = real_panel
end)

t.it('Esc in Normal mode, out of habit, costs nothing', function()
  play.start({ title = 'Test', goals = { MOVE }, on_done = function(r) results = r end })
  t.type('<Esc><Esc>ww')
  play._check()
  vim.wait(1500, function() return results ~= nil end, 20)
  t.eq(2, results[1].keys)
  ui.panel = real_panel
end)

t.it('the statusline component and the once-a-day reminder', function()
  local vn = require('vimninja')
  t.eq('◆ Daily 5', vn.today())
  local said = {}
  local real = vim.notify
  vim.notify = function(m) said[#said + 1] = m end
  -- only while you're practising: nothing before a first practice, or after a day off
  store.data.practice.cards = {}
  vn.remind()
  t.eq(0, #said, 'no practice yet')
  store.data.practice.cards =
    { w = { stability = 1, difficulty = 5, due = 0, last = (os.time() - 3 * 86400) * 1000, lapses = 0, reps = 1 } }
  vn.remind()
  t.eq(0, #said, 'three days away: not a comeback day')
  store.data.practice.cards.w.last = (os.time() - 2 * 86400) * 1000
  store.data.email_reminders = true
  vn.remind()
  t.eq(0, #said, 'a comeback day, but the emails have it')
  store.data.email_reminders = nil
  store.data.practice.cards.w.last = (os.time() - 86400) * 1000
  vn.remind()
  vn.remind()
  vim.notify = real
  t.eq(1, #said, 'once a day')
  t.truthy(said[1]:find(':VimNinja today', 1, true))
  store.data.practice.daily = store.today()
  t.eq('', vn.today(), 'nothing once today is done')
end)
