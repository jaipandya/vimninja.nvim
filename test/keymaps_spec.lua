local t = require('helpers')
local km = require('vimninja.keymaps')

local function lhs_of(list)
  local out = {}
  for _, c in ipairs(list) do
    out[#out + 1] = c.lhs
  end
  table.sort(out)
  return out
end

t.it('a plain config: nothing changed', function() t.eq({}, lhs_of(km.changed())) end)

t.it('keys a config gave another job are listed with both meanings; keys that keep theirs are not', function()
  vim.keymap.set('n', 's', function() end, { desc = 'Flash' })
  vim.keymap.set('n', '<C-h>', '<C-w>h', { desc = 'Go to Left Window' })
  vim.keymap.set('n', 'j', "v:count == 0 ? 'gj' : 'j'", { expr = true, desc = 'Down' })
  vim.keymap.set('n', 'x', function() return 'x' end, { expr = true, desc = 'which_key_ignore' })
  local changed = km.changed()
  t.eq({ '<C-h>', 's' }, lhs_of(changed))
  for _, c in ipairs(changed) do
    if c.lhs == 's' then
      t.eq('Flash', c.now)
      t.truthy(c.vim:find('cl', 1, true))
    end
  end
end)

t.it('a plugin window’s own keys (buffer-local) are not the config’s', function()
  vim.keymap.set('n', 'H', function() end, { buffer = 0, desc = 'Go back to plugin list' })
  t.eq(nil, vim.tbl_contains(lhs_of(km.changed()), 'H') and 'H' or nil)
  pcall(vim.keymap.del, 'n', 'H', { buffer = 0 })
end)

t.it('the round: flash’s jump when s is Flash, and Neovim’s own gcc', function()
  local goals = km.goals()
  local notes = {}
  for _, g in ipairs(goals) do
    notes[#notes + 1] = g.note
  end
  t.truthy(table.concat(notes, '\n'):find('Flash', 1, true), 'a flash goal')
  local gcc
  for _, g in ipairs(goals) do
    if g.keys == 'gcc' then gcc = g end
  end
  t.truthy(gcc, 'a gcc goal')
  t.truthy(table.concat(gcc.target, '\n') ~= table.concat(gcc.start, '\n'), 'gcc changes the line')
  pcall(vim.keymap.del, 'n', 's')
  pcall(vim.keymap.del, 'n', '<C-h>')
  pcall(vim.keymap.del, 'n', 'j')
  pcall(vim.keymap.del, 'n', 'x')
end)
