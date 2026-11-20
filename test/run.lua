-- Runs every *_spec.lua in this folder inside a headless Neovim, with the state directory in a temporary folder.
-- usage (from the plugin's folder): nvim --headless --clean -u NONE -l test/run.lua [filter]

local here = vim.fs.dirname(vim.fs.normalize(debug.getinfo(1, 'S').source:sub(2)))
local root = vim.fs.dirname(here)
vim.opt.rtp:prepend(root)
package.path = here .. '/?.lua;' .. package.path

local state = vim.fn.tempname()
vim.fn.mkdir(state, 'p')
vim.env.XDG_STATE_HOME = state

vim.o.showmode = false
vim.o.shortmess = vim.o.shortmess .. 'sS'
vim.o.more = false

local t = require('helpers')
local filter = arg and arg[1]

local specs = vim.fn.glob(here .. '/*_spec.lua', false, true)
table.sort(specs)
for _, file in ipairs(specs) do
  local name = vim.fn.fnamemodify(file, ':t:r')
  if not filter or name:find(filter, 1, true) then
    t.file(name)
    dofile(file)
  end
end

local failed = t.report()
-- leave the way a user does (timers stopped, :qall), not os.exit() with timers still open
pcall(function() require('vimninja.coach').stop() end)
pcall(function() require('vimninja.ui').close_hint() end)
vim.fn.delete(state, 'rf')
io.stdout:flush()
vim.cmd(failed > 0 and 'cquit 1' or 'qall!')
