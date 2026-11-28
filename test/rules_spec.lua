local t = require('helpers')
local R = require('vimninja.rules')

local function ids(s)
  local out = {}
  for _, m in ipairs(R.scan(s)) do
    out[#out + 1] = m.id
  end
  table.sort(out)
  return out
end

local E, T, B, X = R.ESC, R.TEXT, R.BS, R.OTHER
local ID = string.char(130)

t.it('mash: five j or k, four h or l, three x', function()
  t.eq({ 'mash-jk' }, ids('jjjjj'))
  t.eq({}, ids('jjjj'))
  t.eq({ 'mash-hl' }, ids('llll'))
  t.eq({}, ids('lll'))
  t.eq({ 'mash-x' }, ids('xxx'))
end)

t.it('mash: not after a count or a prefix', function()
  t.eq({}, ids('5jjjjj'))
  t.eq({}, ids('gjjjjj'))
  t.eq({}, ids('2xxx'))
end)

t.it('mash: reports the key and how many', function()
  local m = R.scan('kkkkkkk')[1]
  t.eq('k', m.m.key)
  t.eq(7, m.m.count)
end)

t.it('arrows: three in a row, in any mode', function()
  t.eq({ 'arrows' }, ids(R.DOWN .. R.DOWN .. R.UP))
  t.eq({}, ids(R.RIGHT))
  t.eq({}, ids(R.RIGHT .. 'x' .. R.RIGHT))
end)

t.it('insert-backspace: four in a row', function()
  t.eq({ 'insert-backspace' }, ids('A' .. T .. B .. B .. B .. B .. ID .. E))
  t.eq({}, ids('A' .. T .. B .. B .. T .. B .. B .. ID .. E))
end)

t.it('compound commands', function()
  t.eq({ 'dollar-a' }, ids('$a' .. T .. ID .. E))
  t.eq({ 'caret-i' }, ids('^i' .. T .. ID .. E))
  t.eq({ 'caret-i' }, ids('0i' .. T .. ID .. E))
  t.eq({}, ids('10i' .. T .. ID .. E))
  t.eq({ 'c-dollar' }, ids('c$' .. T .. ID .. E))
  t.eq({ 'd-dollar' }, ids('d$'))
  t.eq({}, ids('gd$'))
  t.eq({ 'ko' }, ids('ko' .. T .. ID .. E))
  t.eq({}, ids('3ko' .. T .. ID .. E))
  t.eq({}, ids('dko'))
  t.eq({ 'dd-o' }, ids('ddo' .. T .. ID .. E))
  t.eq({ 'dd-o' }, ids('ddO' .. T .. ID .. E))
  t.eq({ 'cl' }, ids('cl' .. T .. ID .. E))
  t.eq({}, ids('dcl'))
end)

t.it('visual-word: select a word, then an operator', function()
  t.eq({ 'visual-word' }, ids('viwd'))
  t.eq({ 'visual-word' }, ids('vec' .. T .. ID .. E))
  t.eq('y', R.scan('vawy')[1].m.op)
  t.eq({}, ids('gviwd'))
end)

t.it('esc-i-hop', function()
  t.eq({ 'esc-i-hop' }, ids('a' .. T .. ID .. E .. 'li'))
  t.eq({}, ids('a' .. T .. ID .. E .. 'wi'))
end)

t.it('use-dot: the same change, a short move, the same change', function()
  t.eq({ 'use-dot' }, ids('A' .. T .. ID .. E .. 'jA' .. T .. ID .. E))
  t.eq({ 'use-dot' }, ids('dwwdw'))
  t.eq({ 'use-dot' }, ids('cw' .. T .. ID .. E .. 'nncw' .. T .. ID .. E))
  -- different text typed: not the same change
  t.eq({}, ids('A' .. T .. ID .. E .. 'jA' .. T .. string.char(131) .. E))
  -- too long a move between
  t.eq({}, ids('dwjjjjdw'))
  local m = R.scan('A' .. T .. ID .. E .. 'jA' .. T .. ID .. E)[1]
  t.eq('A…<Esc>', m.m.change)
  t.eq('j', m.m.move)
end)

t.it('stand-ins never look like habits', function()
  t.eq({}, ids(X .. X .. X .. X .. X))
  t.eq({}, ids(R.CMDLINE .. R.CMDLINE))
  t.eq({}, ids('f' .. X .. 'xx'))
end)
