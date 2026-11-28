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
  t.eq({ 'days', 'last_tip_at', 'practice', 'tips', 'v' }, k)
end)
