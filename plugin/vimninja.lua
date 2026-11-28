if vim.g.loaded_vimninja then return end
vim.g.loaded_vimninja = true

if vim.fn.has('nvim-0.10') == 0 then
  vim.api.nvim_create_user_command(
    'VimNinja',
    function() vim.notify('VimNinja needs Neovim 0.10 or newer.', vim.log.levels.WARN) end,
    {}
  )
  return
end

vim.api.nvim_create_user_command('VimNinja', function(o) require('vimninja').command(o.args) end, {
  nargs = '?',
  desc = 'VimNinja: home, today, practice, learn, golf, tip, habits, connect, pause',
  complete = function(arglead) return require('vimninja').complete(arglead) end,
})

-- Start the coach with the defaults when no setup() call does it first (a plugin manager calls setup() right after
-- loading this file; vim.pack and plain packages don't).
local function start()
  vim.schedule(function() require('vimninja').autostart() end)
end
if vim.v.vim_did_enter == 1 then
  start()
else
  vim.api.nvim_create_autocmd('VimEnter', { once = true, callback = start })
end
