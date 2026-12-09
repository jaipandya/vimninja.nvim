local t = require('helpers')
local store = require('vimninja.store')

local function write(data)
  vim.fn.mkdir(vim.fs.dirname(store.path()), 'p')
  local f = assert(io.open(store.path(), 'w'))
  f:write(type(data) == 'string' and data or vim.json.encode(data))
  f:close()
end

t.before_each(function()
  os.remove(store.path())
  store.load()
end)

t.it('saves and loads counts and choices', function()
  store.count('mash-x')
  store.count('mash-x')
  store.choose('ko', 'got_it', true)
  t.truthy(store.save())
  store.load()
  t.eq(2, store.totals(7)['mash-x'])
  t.eq(true, store.tip('ko').got_it)
end)

t.it(
  "lives in Neovim's state folder, never the config or the project",
  function() t.truthy(store.path():find(vim.fn.stdpath('state'), 1, true) == 1) end
)

t.it('keeps two months', function()
  write({
    v = 1,
    days = { [store.today(os.time() - 90 * 86400)] = { ko = 1 }, [store.today()] = { ko = 1 } },
    tips = {},
    last_tip_at = 0,
  })
  store.load()
  local n = 0
  for _ in pairs(store.data.days) do
    n = n + 1
  end
  t.eq(1, n)
end)

t.it('a broken file is set aside, not lost or fatal', function()
  write('{ not json')
  store.load()
  t.eq({}, store.data.days)
  t.truthy(vim.uv.fs_stat(store.path() .. '.broken'))
  os.remove(store.path() .. '.broken')
end)

t.it('an empty days list (saved as []) loads as a table', function()
  write('{"v":1,"days":[],"tips":[],"last_tip_at":0}')
  store.load()
  store.count('ko')
  t.eq(1, store.totals(1).ko)
end)

t.it('two Neovims: counts add up, the newest choice wins, nothing is lost', function()
  store.count('mash-x') -- this Neovim: one x x x
  store.choose('ko', 'got_it', true)
  -- meanwhile another Neovim saved: two j j j j j, and "stop watching" on cl
  write({
    v = 1,
    days = { [store.today()] = { ['mash-jk'] = 2 } },
    tips = { cl = { off = true, changed = os.time() } },
    last_tip_at = 42,
  })
  store.save()
  store.load()
  t.eq(1, store.totals(1)['mash-x'])
  t.eq(2, store.totals(1)['mash-jk'])
  t.eq(true, store.tip('ko').got_it)
  t.eq(true, store.tip('cl').off)
  t.eq(42, store.data.last_tip_at)
  -- saving again adds nothing twice
  store.save()
  store.load()
  t.eq(1, store.totals(1)['mash-x'])
end)

t.it('a later "show it again" beats an earlier "got it" from another Neovim', function()
  write({ v = 1, days = {}, tips = { ko = { got_it = true, changed = os.time() - 100 } }, last_tip_at = 0 })
  store.load()
  store.choose('ko', 'got_it', false)
  store.save()
  store.load()
  t.eq(false, store.tip('ko').got_it)
end)

t.it('holds only ids, days, numbers and the tips as shown', function()
  store.count('use-dot')
  store.save()
  local data = vim.json.decode(table.concat(vim.fn.readfile(store.path()), '\n'))
  local k = vim.tbl_keys(data)
  table.sort(k)
  t.eq({ 'active', 'days', 'last_tip_at', 'practice', 'tips', 'v' }, k)
end)

t.it('the days you edited are days and true, nothing else', function()
  store.mark_active()
  store.save()
  local data = vim.json.decode(table.concat(vim.fn.readfile(store.path()), '\n'))
  t.eq({ [store.today()] = true }, data.active)
end)

--- A state with habit counts and editing days, by days ago: { [n] = { id = count } }, and the days edited.
local function history(counts, edited)
  store.data.days, store.data.active = {}, {}
  for n, c in pairs(counts) do
    store.data.days[store.day(n)] = c
  end
  for _, n in ipairs(edited) do
    store.data.active[store.day(n)] = true
  end
end

t.it('weeks: this week against the one before, per day edited', function()
  history({ [1] = { ['mash-jk'] = 4 }, [9] = { ['mash-jk'] = 12 } }, { 0, 1, 2, 3, 8, 9, 13 })
  local w = store.weeks()
  t.eq(true, w.ready)
  t.eq(4, w.now_days)
  t.eq(3, w.before_days)
  t.eq(4, w.now['mash-jk'])
  t.eq(12, w.before['mash-jk'])
  -- 1 a day against 4 a day
  t.eq(-75, store.change(4, 12, w))
  -- the 14th day back is outside both weeks
  history({ [14] = { ko = 9 } }, { 0, 1, 8, 9, 14 })
  w = store.weeks()
  t.eq(nil, w.now.ko)
  t.eq(nil, w.before.ko)
end)

t.it('weeks: a week away is not progress (compared per day edited)', function()
  -- the same 2 a day both weeks, on 2 days against 6
  history({ [0] = { ['mash-jk'] = 4 }, [8] = { ['mash-jk'] = 12 } }, { 0, 1, 8, 9, 10, 11, 12, 13 })
  local w = store.weeks()
  t.eq(0, store.change(4, 12, w))
end)

t.it('weeks: nothing to compare until the coach has watched since before the earlier week', function()
  history({ [0] = { ko = 3 } }, { 0, 1, 5 })
  local w = store.weeks()
  t.eq(false, w.ready)
  t.eq(8, w.ready_in)
  t.eq(nil, store.change(3, 1, w))
  -- watched long enough, but edited on one day only in a week: still nothing to compare
  history({}, { 0, 13 })
  w = store.weeks()
  t.eq(false, w.ready)
  t.eq(nil, w.ready_in)
  -- never edited with the coach watching
  history({}, {})
  w = store.weeks()
  t.eq(false, w.ready)
  t.eq(nil, w.ready_in)
end)

t.it('weeks: a state file from before days were kept just waits two weeks', function()
  write({ v = 1, days = { [store.day(9)] = { ko = 5 } }, tips = {}, last_tip_at = 0 })
  store.load()
  t.eq({}, store.data.active)
  store.mark_active()
  local w = store.weeks()
  t.eq(false, w.ready)
  t.eq(13, w.ready_in)
end)

t.it('several Neovims: the days edited add up', function()
  write({ v = 1, days = {}, active = { [store.day(3)] = true }, tips = {}, last_tip_at = 0 })
  store.load()
  -- another Neovim saves a day of its own meanwhile
  write({ v = 1, days = {}, active = { [store.day(3)] = true, [store.day(2)] = true }, tips = {}, last_tip_at = 0 })
  store.mark_active()
  store.save()
  store.load()
  t.eq({ [store.day(3)] = true, [store.day(2)] = true, [store.today()] = true }, store.data.active)
end)

t.it('weeks: a day is a calendar day, whatever the clock', function()
  -- day(n) counts calendar days back from noon, so a clock change can't skip or repeat a day
  local seen = {}
  for n = 0, 400 do
    local d = store.day(n)
    t.eq(nil, seen[d], d)
    seen[d] = true
  end
  t.eq(store.today(), store.day(0))
end)
