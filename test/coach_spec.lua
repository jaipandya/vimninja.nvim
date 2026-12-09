-- The coach as a user meets it: real keys typed into a real buffer, through vim.on_key.
local t = require('helpers')

require('vimninja').setup({ interval = 0, pause_ms = 100000 })
local coach = require('vimninja.coach')
local keys = require('vimninja.keys')
local store = require('vimninja.store')
local ui = require('vimninja.ui')

local shown = {}
ui.hint = function(def, title, try, first) shown[#shown + 1] = { id = def.id, title = title, try = try, first = first } end

local function fresh()
  os.remove(store.path())
  store.data = { v = 1, days = {}, tips = {}, last_tip_at = 0 }
  store.delta = {}
  coach.pending = nil
  shown = {}
  keys.reset()
  coach.paused = false
  require('vimninja.config').set({ interval = 0, pause_ms = 100000 })
  pcall(vim.keymap.del, 'n', 's')
  pcall(vim.keymap.del, 'n', 'S')
  pcall(vim.keymap.del, 'i', 'jk')
  pcall(vim.keymap.del, 'n', '<leader>xx')
  pcall(vim.keymap.del, 'n', 'j')
  pcall(vim.keymap.del, 'n', 'x')
  vim.g.mapleader = nil
  require('vimninja.maps').forget()
  t.buffer()
end
t.before_each(fresh)

--- Type keys, then what the coach finds in them (ids, sorted).
local function found(k)
  t.type(k)
  local out = {}
  for _, m in ipairs(keys.take()) do
    out[#out + 1] = m.id
  end
  table.sort(out)
  return out
end

t.it('j eight times is one habit, with the count', function()
  t.type('jjjjjjjj')
  local m = keys.take()
  t.eq(1, #m)
  t.eq('mash-jk', m[1].id)
  t.eq(8, m[1].m.count)
end)

t.it('a count first is the good habit', function()
  t.eq({}, found('5jjjjj'))
  t.eq({}, found('8j'))
end)

t.it(
  'text typed in Insert mode is never a habit',
  function() t.eq({}, found('ikosher dollar xxxx jjjjjj llll<Esc>')) end
)

t.it('the command line and searches are never habits', function()
  t.eq({}, found(':let g:x = "jjjjjj xxx ko"<CR>'))
  t.eq({}, found('/xxxx<CR>'))
end)

t.it('compound habits, typed for real', function()
  t.eq({ 'dollar-a' }, found('$a!<Esc>'))
  fresh()
  t.eq({ 'caret-i' }, found('0ihi <Esc>'))
  fresh()
  t.eq({}, found('10ix<Esc>'))
  fresh()
  t.eq({ 'd-dollar' }, found('wd$'))
  fresh()
  t.eq({ 'ko' }, found('jkofoo<Esc>'))
  fresh()
  t.eq({ 'dd-o' }, found('ddofoo<Esc>'))
  fresh()
  t.eq({ 'cl' }, found('clXY<Esc>'))
  fresh()
  t.eq({ 'visual-word' }, found('viwd'))
end)

t.it("x after f is the f's argument, not a delete", function()
  t.eq({}, found('fxxx'))
  fresh()
  t.eq({ 'mash-x' }, found('xxx'))
end)

t.it('a register name or a mark is not a command', function()
  t.eq({}, found('"xyy'))
  fresh()
  t.eq({}, found('mxjk'))
end)

t.it(
  'backspacing a word away in Insert mode',
  function() t.eq({ 'insert-backspace' }, found('Ahello<BS><BS><BS><BS><BS><Esc>')) end
)

t.it('arrow keys', function()
  t.eq({ 'arrows' }, found('<Down><Down><Down>'))
  fresh()
  -- one arrow past an auto-closed bracket is fine
  t.eq({}, found('A()<Left><Right><Esc>'))
end)

t.it('the same change twice, where . would do', function()
  t.eq({ 'use-dot' }, found('A;<Esc>jA;<Esc>'))
  fresh()
  t.eq({}, found('A;<Esc>jA,<Esc>'))
end)

t.it('leaving Insert mode through a mapping (jk) counts as Esc', function()
  vim.keymap.set('i', 'jk', '<Esc>')
  t.eq({ 'use-dot' }, found('A;jkjA;jk'))
end)

t.it('a leader mapping is one key, not its letters', function()
  vim.g.mapleader = ' '
  vim.keymap.set('n', '<leader>xx', function() end)
  t.eq({}, found(' xxx'))
end)

t.it('a leader typed alone hides the next keys (which-key reads them one by one)', function()
  vim.g.mapleader = ' '
  t.eq({}, found(' xxx'))
end)

t.it('macros and . replay nothing the user typed', function()
  t.type('qaxq')
  keys.reset()
  t.eq({}, found('@a@@@@'))
  fresh()
  t.type('x')
  keys.reset()
  t.eq({}, found('....'))
end)

t.it('a long pause starts afresh', function()
  t.type('jjj')
  keys.state.last = keys.state.last - 5000
  t.eq({}, found('jj'))
end)

t.it('only in buffers you edit: not in file trees, help or scratch lists', function()
  vim.bo.buftype = 'nofile'
  t.eq({}, found('jjjjjjjj'))
end)

t.it('pause stops watching', function()
  coach.pause()
  t.eq({}, found('jjjjjjjj'))
  coach.resume()
  t.eq({ 'mash-jk' }, found('jjjjjjjj'))
end)

-- what happens after a habit is found

t.it('a habit shows a tip and is counted', function()
  t.type('jjjjjjjj')
  coach.analyse()
  t.eq(1, #shown)
  t.eq('mash-jk', shown[1].id)
  t.eq('j × 8', shown[1].title)
  t.eq('8j  or  }', shown[1].try)
  t.eq(true, shown[1].first)
  t.eq(1, store.totals(1)['mash-jk'])
end)

t.it('the first tip says so once', function()
  t.type('jjjjjjjj')
  coach.analyse()
  t.type('xxx')
  coach.analyse()
  t.eq(true, shown[1].first)
  t.eq(false, shown[2].first)
end)

t.it('one tip at most every interval; the rest are still counted', function()
  require('vimninja.config').set({ interval = 600, pause_ms = 100000 })
  t.type('jjjjjjjj')
  coach.analyse()
  t.type('xxx')
  coach.analyse()
  t.eq(1, #shown)
  t.eq(1, store.totals(1)['mash-x'])
end)

t.it('the same tip at most once a day', function()
  t.type('jjjjjjjj')
  coach.analyse()
  t.type('kkkkkkkk')
  coach.analyse()
  t.eq(1, #shown)
  t.eq(2, store.totals(1)['mash-jk'])
end)

t.it('"got it": never shown again, still counted', function()
  store.tip('mash-jk').got_it = true
  t.type('jjjjjjjj')
  coach.analyse()
  t.eq(0, #shown)
  t.eq(1, store.totals(1)['mash-jk'])
end)

t.it('"stop watching": not shown, not counted', function()
  store.tip('mash-jk').off = true
  t.type('jjjjjjjj')
  coach.analyse()
  t.eq(0, #shown)
  t.eq(nil, store.totals(1)['mash-jk'])
end)

t.it('setup({ rules = { id = false } }) turns a habit off', function()
  require('vimninja.config').set({ interval = 0, pause_ms = 100000, rules = { ['mash-jk'] = false } })
  t.type('jjjjjjjj')
  coach.analyse()
  t.eq(0, #shown)
end)

t.it('a tip whose key your config took (flash on s) is never shown or counted', function()
  vim.keymap.set('n', 's', function() end, { desc = 'Flash' })
  t.type('clXY<Esc>')
  coach.analyse()
  t.eq(0, #shown)
  t.eq(nil, store.totals(1)['cl'])
end)

t.it('only the suggestions that still work are offered (S taken, cc kept)', function()
  vim.keymap.set('n', 'S', function() end, { desc = 'Flash Treesitter' })
  t.type('ddofoo<Esc>')
  coach.analyse()
  t.eq('cc', shown[1].try)
end)

t.it("a mapping that keeps the key's meaning (j -> gj without a count) still counts", function()
  vim.keymap.set('n', 'j', "v:count == 0 ? 'gj' : 'j'", { expr = true })
  t.type('jjjjjjjj')
  coach.analyse()
  t.eq('mash-jk', shown[1] and shown[1].id)
  t.eq('8j  or  }', shown[1].try)
end)

t.it("an error while watching never reaches the user's typing; five stop the coach", function()
  local real = keys.feed
  keys.feed = function() error('boom') end
  for _ = 1, 5 do
    t.type('j')
  end
  keys.feed = real
  t.eq(false, coach.watching)
  t.eq(5, coach.errors)
  coach.errors = 0
  coach.start()
  t.eq(true, coach.watching)
end)

-- mappings from real configs (checked in LazyVim with hardtime, flash and which-key)

t.it('a key with a new job that reads the next keys itself (flash s + search) hides those keys', function()
  vim.keymap.set('n', 's', function()
    vim.fn.getcharstr()
    vim.fn.getcharstr()
    vim.fn.getcharstr()
  end, { desc = 'Flash' })
  t.eq({}, found('sxxx'))
  keys.unblock()
  t.eq({ 'mash-x' }, found('xxx'))
end)

t.it('the hidden stretch ends by itself after a while', function()
  vim.keymap.set('n', 's', function() end, { desc = 'Flash' })
  t.type('s')
  keys.state.opaque = vim.uv.now() - 1
  t.eq({ 'mash-x' }, found('xxx'))
end)

t.it('pass-through mappings (hardtime, which-key) keep counting', function()
  vim.keymap.set('n', 'x', function() return 'x' end, { expr = true, desc = 'which_key_ignore' })
  t.eq({ 'mash-x' }, found('xxx'))
end)

t.it('maps.keeps_meaning: what counts as the same key', function()
  local maps = require('vimninja.maps')
  t.eq(true, maps.keeps_meaning({}, 'j'))
  t.eq(true, maps.keeps_meaning({ rhs = "v:count == 0 ? 'gj' : 'j'" }, 'j'))
  t.eq(true, maps.keeps_meaning({ callback = function() end, desc = 'which-key-trigger' }, 'g'))
  t.eq(false, maps.keeps_meaning({ callback = function() end, desc = 'Flash' }, 's'))
  t.eq(false, maps.keeps_meaning({ rhs = '<Cmd>bprevious<CR>' }, 'H'))
end)

t.it('nothing typed ever reaches the state file', function()
  t.type('Asecret-word;<Esc>jAsecret-word;<Esc>')
  coach.analyse()
  t.eq('use-dot', shown[1] and shown[1].id)
  store.save()
  local raw = table.concat(vim.fn.readfile(store.path()), '\n')
  t.eq(nil, raw:find('secret', 1, true))
  t.truthy(raw:find('A…<Esc>, j, then .', 1, true), raw)
end)

t.it('two-key commands are one: gg then j × 7 is a run of seven; gd$ is not d$', function()
  t.type('ggjjjjjjj')
  local m = keys.take()
  t.eq('mash-jk', m[1] and m[1].id)
  t.eq(7, m[1].m.count)
  fresh()
  t.eq({}, found('gjgjgjgjgj'))
end)

t.it('keys that waited behind a blocked one arrive together and are read one by one (hardtime)', function()
  -- what Neovim reported in LazyVim with hardtime blocking j: one call, typed "jjjj"
  local before = keys.state.buf
  keys.feed('j', 'jjjjjj', 'n', vim.uv.now())
  t.eq(before .. 'jjjjjj', keys.state.buf)
  t.eq('mash-jk', keys.take()[1].id)
end)

t.it('a completion key and Esc together still leave Insert mode', function()
  t.type('A')
  keys.feed(vim.keycode('<Esc>'), vim.keycode('<C-n><Esc>'), 'i', vim.uv.now())
  t.eq(require('vimninja.rules').ESC, keys.state.buf:sub(-1))
  t.type('<Esc>')
end)

t.it('with hardtime.nvim running, its habits are counted but the tip is left to it', function()
  package.loaded['hardtime'] = { is_plugin_enabled = true }
  t.type('jjjjjjjj')
  coach.analyse()
  t.eq(0, #shown)
  t.eq(1, store.totals(1)['mash-jk'])
  -- habits hardtime doesn't know still get their tip
  t.type('ddofoo<Esc>')
  coach.analyse()
  t.eq('dd-o', shown[1] and shown[1].id)
  package.loaded['hardtime'] = { is_plugin_enabled = false }
  fresh()
  t.type('jjjjjjjj')
  coach.analyse()
  t.eq('mash-jk', shown[1] and shown[1].id)
  package.loaded['hardtime'] = nil
end)

t.it('keys held back until the next key (hardtime: "jjjj<Esc>") keep their j and their place in the stretch', function()
  t.type('jjj')
  keys.state.last = keys.state.last - 5000 -- the user waited; the held keys arrive with the next key
  keys.feed(vim.keycode('<Esc>'), vim.keycode('jjjj<Esc>'), 'n', vim.uv.now())
  local m = keys.take()
  t.eq('mash-jk', m[1] and m[1].id)
  t.eq(7, m[1].m.count)
end)

t.it('a key a plugin reads inside an autocommand is not counted (its replay is)', function()
  local seen
  vim.api.nvim_create_autocmd('User', {
    pattern = 'VnProbe',
    once = true,
    callback = function() seen = keys.feed('d', 'd', 'no', vim.uv.now()) end,
  })
  vim.api.nvim_exec_autocmds('User', { pattern = 'VnProbe' })
  t.eq(false, seen)
end)

-- tips wait for Normal mode

t.it('a tip found while typing in Insert mode waits until Esc', function()
  require('vimninja.config').set({ interval = 0, pause_ms = 100 })
  t.type('ddofoo<Esc>')
  local real = coach.mode
  coach.mode = function() return 'i' end -- the pause came while still typing "foo"
  coach.analyse()
  coach.mode = real
  t.eq(0, #shown)
  t.eq('dd-o', coach.pending and coach.pending.def.id)
  t.type('i<Esc>') -- back to Normal mode: ModeChanged *:n
  vim.wait(400, function() return #shown > 0 end)
  t.eq('dd-o', shown[1] and shown[1].id)
  t.eq(nil, coach.pending)
end)

t.it('a tip that waited is dropped if it may no longer show', function()
  t.type('ddofoo<Esc>')
  local real = coach.mode
  coach.mode = function() return 'i' end
  coach.analyse()
  coach.mode = real
  store.choose('dd-o', 'got_it', true)
  coach.show_pending()
  t.eq(0, #shown)
end)

t.it('typing keeps the coach waiting: it looks only once you pause', function()
  require('vimninja.config').set({ interval = 0, pause_ms = 150 })
  t.type('jjjjjjjj')
  for _ = 1, 4 do
    vim.wait(80)
    t.type('w')
  end
  t.eq(0, #shown)
  vim.wait(400, function() return #shown > 0 end)
  t.eq('mash-jk', shown[1] and shown[1].id)
end)

-- several Neovims share one state file

t.it('another Neovim\'s "got it" holds here too', function()
  store.load()
  local other = { v = 1, days = {}, tips = { ['mash-jk'] = { got_it = true, changed = os.time() } }, last_tip_at = 0 }
  vim.fn.mkdir(vim.fs.dirname(store.path()), 'p')
  vim.fn.writefile({ vim.json.encode(other) }, store.path())
  t.type('jjjjjjjj')
  coach.analyse()
  t.eq(0, #shown)
end)

t.it("another Neovim's tip counts toward the interval", function()
  require('vimninja.config').set({ interval = 600, pause_ms = 100000 })
  store.load()
  vim.fn.mkdir(vim.fs.dirname(store.path()), 'p')
  vim.fn.writefile({ vim.json.encode({ v = 1, days = {}, tips = {}, last_tip_at = os.time() - 60 }) }, store.path())
  t.type('jjjjjjjj')
  coach.analyse()
  t.eq(0, #shown)
end)

t.it(
  'inside VS Code (VSCode Neovim), its file buffers (buftype=acwrite) are watched; elsewhere acwrite is not',
  function()
    vim.bo.buftype = 'acwrite'
    t.eq({}, found('jjjjjjjj'))
    fresh()
    vim.g.vscode = true
    vim.bo.buftype = 'acwrite'
    t.eq({ 'mash-jk' }, found('jjjjjjjj'))
    vim.g.vscode = nil
  end
)
