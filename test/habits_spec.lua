-- The Neovim-only habits, typed for real: each one where its faster way is the same edit, and never where it isn't
-- (the end of a line, the last line of the file, a selection, an operator's motion).
local t = require('helpers')

require('vimninja').setup({ interval = 0, pause_ms = 100000 })
local coach = require('vimninja.coach')
local keys = require('vimninja.keys')
local store = require('vimninja.store')
local tips = require('vimninja.tips')
local ui = require('vimninja.ui')

local shown = {}
ui.hint = function(def, title, try) shown[#shown + 1] = { id = def.id, title = title, try = try } end

local CODE = {
  'local total = compute(alpha, beta) -- "done" here',
  'second line of text',
  'third line',
  'fourth line',
  'fifth line',
}

local function fresh(lines, pos)
  os.remove(store.path())
  store.data = { v = 1, days = {}, tips = {}, last_tip_at = 0 }
  store.delta = {}
  coach.pending = nil
  shown = {}
  keys.reset()
  require('vimninja.config').set({ interval = 0, pause_ms = 100000 })
  require('vimninja.maps').forget()
  t.buffer(lines or CODE)
  if pos then vim.api.nvim_win_set_cursor(0, pos) end
  vim.cmd('stopinsert')
end
t.before_each(fresh)

--- Type keys from a fresh start (text and cursor), then what the coach finds: ids, and the first match's details.
local function found(k, lines, pos)
  fresh(lines, pos)
  t.type(k)
  local out, first = {}, nil
  for _, m in ipairs(keys.take()) do
    out[#out + 1] = m.id
    first = first or m.m
  end
  table.sort(out)
  return out, first or {}
end

--- What the tip would say for the first match.
local function says(k, lines, pos)
  fresh(lines, pos)
  t.type(k)
  local m = keys.take()[1]
  if not m then return nil end
  return coach.try_text(tips.by_id[m.id], m.m)
end

t.it('every new habit has a tip, a free page and a sample its tip can be shown with', function()
  for _, def in ipairs(tips.list) do
    t.truthy(coach.try_text(def, def.sample or {}), def.id)
  end
end)

t.it('y$: Y, in Neovim', function()
  t.eq({ 'y-dollar' }, found('wy$'))
  t.eq('Y', says('wy$'))
  t.eq({}, found('2y$'))
  -- a selection yanked, then $: not y$
  t.eq({}, found('vjy$'))
  t.eq({ 'visual-word' }, found('viwy$'))
end)

t.it("y$: no tip where Y isn't y$ (the mapping removed, so Y is yy again), and Y never blinds the coach", function()
  t.eq('Y', coach.try_text(tips.by_id['y-dollar'], {}))
  vim.keymap.del('n', 'Y')
  require('vimninja.maps').forget()
  t.eq(nil, coach.try_text(tips.by_id['y-dollar'], {}))
  vim.keymap.set('n', 'Y', 'y$', { desc = ':help Y-default' })
  require('vimninja.maps').forget()
  -- Neovim's own Y is Vim's meaning here: the keys after it are still read
  t.eq({ 'mash-jk' }, found('Yjjjjj'))
  -- a counter wrapped round it (it gives the key back): still y$
  vim.keymap.set('n', 'Y', function() return 'y$' end, { expr = true, desc = 'which_key_ignore' })
  require('vimninja.maps').forget()
  t.eq('Y', coach.try_text(tips.by_id['y-dollar'], {}))
  -- Y given another job
  vim.keymap.set('n', 'Y', '<Cmd>echo<CR>')
  require('vimninja.maps').forget()
  t.eq(nil, coach.try_text(tips.by_id['y-dollar'], {}))
  vim.keymap.set('n', 'Y', 'y$', { desc = ':help Y-default' })
  require('vimninja.maps').forget()
end)

t.it('j then O: o, but not from the last line (j goes nowhere there)', function()
  t.eq({ 'j-shift-o' }, found('jOok<Esc>'))
  t.eq('o', says('jOok<Esc>'))
  t.eq({}, found('jOok<Esc>', nil, { 5, 0 }))
  t.eq({}, found('3jOok<Esc>'))
end)

t.it('f or t, then one step: the other one of the pair', function()
  local out, m = found('f(h')
  t.eq({ 'find-step' }, out)
  t.eq('t', m.to)
  t.eq('t{char}', says('f(h'))
  t.eq('f{char}', says('t(l'))
  t.eq('T{char}', says('F(l', nil, { 1, 30 }))
  t.eq('F{char}', says('T(h', nil, { 1, 30 }))
  -- an operator's motion, a count, a crawl
  t.eq({}, found('df(h'))
  t.eq({}, found('2f(h'))
  t.eq({}, found('f(hh'))
end)

t.it('v, a motion, an operator: the operator and the motion', function()
  t.eq({ 'visual-motion' }, found('vt(d'))
  t.eq('dt{char}', says('vt(d'))
  t.eq('yf{char}', says('vf(y'))
  t.eq('ci(', says('vi(c', nil, { 1, 25 }))
  t.eq('di"', says('vi"d', nil, { 1, 42 }))
  t.eq('ya"', says('va"y', nil, { 1, 42 }))
  t.eq('d2f{char}', says('v2fed'))
  t.eq('dip', says('vipd'))
  t.eq('dip', says('Vipd'))
  -- V makes lines of other objects, and a selection moved by hand is no one motion
  t.eq({}, found('Vi(d', nil, { 1, 25 }))
  t.eq({}, found('vjd'))
  t.eq({}, found('vlld'))
  -- iw keeps its own habit
  t.eq({ 'visual-word' }, found('viwd'))
end)

t.it('V, j or k or G, an operator: the operator on the lines', function()
  t.eq({ 'visual-lines' }, found('Vjd'))
  t.eq('dj', says('Vjd'))
  t.eq('d3j', says('Vjjjd'))
  t.eq('d2j', says('V2jd'))
  t.eq('y4j', says('V3jjy'))
  t.eq('>k', says('Vk>', nil, { 3, 0 }))
  t.eq('dG', says('VGd'))
  -- one habit for one action: not a crawl as well
  t.eq({ 'visual-lines' }, found('Vjjjjd'))
  -- from the second-last line, the second j goes nowhere: d2j would delete nothing
  t.eq({}, found('Vjjd', nil, { 4, 0 }))
  t.eq({}, found('Vjkd'))
  t.eq({}, found('gVjd'))
end)

t.it('delete, then insert where the text was: c', function()
  t.eq({ 'delete-insert' }, found('dt(iok<Esc>'))
  t.eq('ct{char}', says('dt(iok<Esc>'))
  t.eq('cF{char}', says('dF(iok<Esc>', nil, { 1, 30 }))
  t.eq('cb', says('dbiok<Esc>', nil, { 1, 9 }))
  t.eq('c0', says('d0iok<Esc>', nil, { 1, 9 }))
  t.eq('ci(', says('di(iok<Esc>', nil, { 1, 25 }))
  t.eq('ci"', says('di"iok<Esc>', nil, { 1, 42 }))
  t.eq('c2t{char}', says('d2t iok<Esc>'))
  t.eq('C', says('Daok<Esc>', nil, { 1, 9 }))
  t.eq('C', says('DAok<Esc>', nil, { 1, 9 }))
  -- d$ then a is C, one habit, not d$ as well
  t.eq({ 'delete-insert' }, found('d$aok<Esc>', nil, { 1, 9 }))
end)

t.it("delete, then insert: never where c isn't the same edit", function()
  -- de, dw and diw then i differ from ce, cw and ciw at the end of a line
  t.eq({}, found('deiok<Esc>'))
  t.eq({}, found('dwiok<Esc>'))
  t.eq({}, found('diwiok<Esc>'))
  -- d$ leaves the cursor on the last character: i inserts before it
  t.eq({ 'd-dollar' }, found('d$iok<Esc>', nil, { 1, 9 }))
  -- nothing typed after i; a selection deleted
  t.eq({}, found('dt(i<Esc>'))
  t.eq({}, found('vlldiok<Esc>'))
end)

t.it('b from inside a word, then to its end: the word as a text object', function()
  t.eq({ 'back-then-word' }, found('bcwok<Esc>', nil, { 1, 9 }))
  t.eq('ciw', says('bcwok<Esc>', nil, { 1, 9 }))
  t.eq('ciw', says('bceok<Esc>', nil, { 1, 9 }))
  t.eq('diw', says('bde', nil, { 1, 9 }))
  t.eq('yiw', says('bye', nil, { 1, 9 }))
  t.eq('ciW', says('BcWok<Esc>', nil, { 1, 9 }))
  -- from a word's first letter b goes to the word before: that's a different word
  t.eq({}, found('bcwok<Esc>', nil, { 1, 6 }))
  t.eq({}, found('bcwok<Esc>', nil, { 1, 5 }))
  -- dw and yw take the space after the word as well: not diw, not daw either
  t.eq({}, found('bdw', nil, { 1, 9 }))
  t.eq({}, found('byw', nil, { 1, 9 }))
end)

t.it('one character swapped the long way: r', function()
  t.eq({ 'replace-char' }, found('sX<Esc>'))
  t.eq('r{char}', says('sX<Esc>'))
  t.eq({ 'replace-char' }, found('clX<Esc>'))
  t.eq({ 'replace-char' }, found('xiX<Esc>', nil, { 1, 3 }))
  -- on the line's last character x then a puts the cursor back, and x then i doesn't
  t.eq({ 'replace-char' }, found('xaX<Esc>', nil, { 2, 18 }))
  t.eq({}, found('xiX<Esc>', nil, { 2, 18 }))
  t.eq({}, found('xaX<Esc>', nil, { 1, 3 }))
  -- more than one character, a Backspace, two deleted
  t.eq({}, found('sXY<Esc>'))
  t.eq({}, found('sX<BS>Y<Esc>'))
  t.eq({}, found('xxiX<Esc>'))
  t.eq({}, found('2sX<Esc>'))
end)

t.it('dd three times: dd then dots, or a count where there are that many lines', function()
  local out, m = found('dddddd')
  t.eq({ 'dd-again' }, out)
  t.eq(3, m.count)
  t.eq('3dd  or  dd..', says('dddddd'))
  t.eq('4dd  or  dd...', says('dddddddd'))
  t.eq({}, found('dddd'))
  -- from the second-last line 3dd deletes nothing, and dd.. does what dd dd dd did
  t.eq({ 'dd-again' }, (found('dddddd', nil, { 4, 0 })))
  t.eq('dd..', says('dddddd', nil, { 4, 0 }))
  t.eq({}, found('2dddddd'))
end)

t.it('A then Enter: o', function()
  t.eq({ 'a-enter' }, found('A<CR>ok<Esc>'))
  t.eq('o', says('A<CR>ok<Esc>'))
  t.eq({ 'a-enter' }, found('$a<CR>ok<Esc>'))
  t.eq({}, found('Anew<CR>more<Esc>'))
end)

t.it("A then Enter: not where Enter and o continue a comment differently ('formatoptions')", function()
  vim.bo.formatoptions = 'r'
  t.type('A<CR>ok<Esc>')
  t.eq({}, vim.tbl_map(function(m) return m.id end, keys.take()))
  fresh()
  vim.bo.formatoptions = 'ro'
  t.type('A<CR>ok<Esc>')
  t.eq({ 'a-enter' }, vim.tbl_map(function(m) return m.id end, keys.take()))
end)

t.it('A then Enter: not where a mapping of Enter may add text of its own', function()
  vim.keymap.set('i', '<CR>', '<CR>end<Up><End>')
  t.type('A<CR>ok<Esc>')
  t.eq({}, vim.tbl_map(function(m) return m.id end, keys.take()))
  vim.keymap.del('i', '<CR>')
end)

t.it("with j and k mapped to gj and gk (LazyVim), a line that wraps isn't left by j", function()
  vim.keymap.set({ 'n', 'x' }, 'j', "v:count == 0 ? 'gj' : 'j'", { expr = true })
  vim.keymap.set({ 'n', 'x' }, 'k', "v:count == 0 ? 'gk' : 'k'", { expr = true })
  vim.wo.wrap = true
  local long = { string.rep('word ', 40), 'second', 'third', 'fourth' }
  -- gj stays on the long line: jO opens above it, not below; Vjd deletes it alone
  t.eq({}, found('jOok<Esc>', long))
  t.eq({}, found('Vjd', long))
  t.eq({}, found('koX<Esc>', long, { 1, 150 }))
  -- on short lines gj is j
  t.eq({ 'j-shift-o' }, found('jOok<Esc>', long, { 2, 0 }))
  t.eq({ 'visual-lines' }, found('Vjd', long, { 2, 0 }))
  t.eq({ 'ko' }, found('kok<Esc>', long, { 3, 0 }))
  vim.keymap.del({ 'n', 'x' }, 'j')
  vim.keymap.del({ 'n', 'x' }, 'k')
  -- plain j always goes to the next line, wrapped or not
  t.eq({ 'j-shift-o' }, found('jOok<Esc>', long))
end)

t.it('k then o: not from the first line (k goes nowhere there)', function()
  t.eq({}, found('kok<Esc>'))
  t.eq({ 'ko' }, found('kok<Esc>', nil, { 2, 0 }))
end)

t.it('x and b read only the text around the cursor: a very long line is no slower', function()
  local line = string.rep('abcdefghij', 100000) .. ' end'
  t.eq({ 'replace-char' }, (found('xiX<Esc>', { line }, { 1, 500000 })))
  t.eq({ 'back-then-word' }, (found('bde', { line }, { 1, 500000 })))
  -- and the end of that line still counts as its end
  t.eq({}, (found('xiX<Esc>', { line }, { 1, #line - 1 })))
end)

t.it('w or b five times or more: a count, or f', function()
  local out, m = found('wwwww')
  t.eq({ 'mash-word' }, out)
  t.eq('w', m.key)
  t.eq(5, m.count)
  t.eq('5w  or  f{char}', says('wwwww'))
  t.eq('5b  or  F{char}', says('bbbbb', nil, { 1, 40 }))
  t.eq({}, found('wwww'))
  t.eq({}, found('3wwwww'))
  -- dw, then more w: the first was an operator's
  t.eq({}, found('dwwwww'))
end)

t.it('a text object after i or a is not a register or a mark: the keys after it still count', function()
  t.eq({ 'mash-x' }, found('di"xxx', nil, { 1, 42 }))
  t.eq({ 'mash-jk' }, found("vi'<Esc>jjjjj"))
end)

t.it('the tip for a new habit, end to end', function()
  t.type('dt(iok<Esc>')
  coach.analyse()
  t.eq(1, #shown)
  t.eq('delete-insert', shown[1].id)
  t.eq('Delete, then insert', shown[1].title)
  t.eq('ct{char}', shown[1].try)
  t.eq(1, store.totals(1)['delete-insert'])
end)

t.it('dd × 3 as the headline', function()
  t.type('dddddd')
  coach.analyse()
  t.eq('dd × 3', shown[1].title)
end)

t.it('a habit another coach in this Neovim hints at is left to it, form by form', function()
  local vm = tips.by_id['visual-motion']
  t.eq(true, coach.defers(vm, { defer = true }))
  t.eq(false, coach.defers(vm, { defer = false }))
  t.eq(false, coach.defers(vm, {}))
  t.eq(true, coach.defers(tips.by_id['find-step'], {}))
  -- a habit hinted at in some forms only: each of its rules' matches says which
  for _, id in ipairs({ 'visual-motion', 'visual-lines', 'delete-insert' }) do
    t.eq('some', tips.by_id[id].defer, id)
  end
  local _, m = found('vt(d')
  t.eq(true, m.defer)
  _, m = found('vi(d', nil, { 1, 25 })
  t.eq(false, m.defer)
end)
