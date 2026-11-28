-- A small test harness: describe/it, expect, and typing keys as a user would (feedkeys with 't', so on_key sees them
-- as typed).

local M = {}

local passed, failed, current_file, current = 0, 0, '', ''
local failures = {}
local befores = {}

function M.file(name)
  current_file = name
  befores = {}
  io.stdout:write('\n' .. name .. '\n')
end

function M.before_each(fn) befores[#befores + 1] = fn end

function M.it(name, fn)
  current = name
  for _, b in ipairs(befores) do
    b()
  end
  local ok, err = xpcall(fn, debug.traceback)
  if ok then
    passed = passed + 1
    io.stdout:write('  ok    ' .. name .. '\n')
  else
    failed = failed + 1
    failures[#failures + 1] = current_file .. ' › ' .. name .. '\n' .. tostring(err)
    io.stdout:write('  FAIL  ' .. name .. '\n')
  end
end

local function show(v) return type(v) == 'string' and string.format('%q', v) or vim.inspect(v) end

function M.eq(want, got, what)
  if not vim.deep_equal(want, got) then
    error(('%sexpected %s\n     got %s'):format(what and (what .. ': ') or '', show(want), show(got)), 2)
  end
end

function M.truthy(v, what)
  if not v then error((what or 'expected a true value') .. ', got ' .. show(v), 2) end
end

function M.report()
  io.stdout:write(('\n%d passed, %d failed\n'):format(passed, failed))
  for _, f in ipairs(failures) do
    io.stdout:write('\n' .. f .. '\n')
  end
  return failed
end

--- Type keys as the user would (Vim notation), executed right away.
function M.type(keys) vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), 'xt', false) end

--- A fresh, normal file buffer with some text, cursor on line 1.
function M.buffer(lines)
  vim.cmd('silent! %bwipeout!')
  vim.cmd('enew!')
  vim.bo.buftype = ''
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines or {
    'one two three four five',
    'alpha beta gamma',
    'xxxx yyyy',
    'line four',
    'line five',
    'line six',
    'line seven',
    'line eight',
    'line nine',
    'line ten',
    'line eleven',
    'line twelve',
    'line thirteen',
    'line fourteen',
    'line fifteen',
  })
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
end

return M
