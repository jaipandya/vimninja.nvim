-- The practice pack is found however the plugin was installed: from a git clone (lua/ beside data/), or as a rock,
-- where the Lua files and the rest of the plugin (plugin/, doc/, data/) land in different folders.
local t = require('helpers')

local here = vim.fs.dirname(vim.fs.normalize(debug.getinfo(1, 'S').source:sub(2)))
local root = vim.fs.dirname(here)

t.it('installed as a rock, the pack is found through the plugin folder on runtimepath', function()
  local tmp = vim.fn.tempname()
  local lua_tree = vim.fs.joinpath(tmp, 'share', 'lua', '5.1')
  local rock = vim.fs.joinpath(tmp, 'rocks', 'vimninja.nvim', '1.0.0-1')
  vim.fn.mkdir(lua_tree, 'p')
  vim.fn.mkdir(rock, 'p')
  vim.fn.system({ 'cp', '-R', vim.fs.joinpath(root, 'lua', 'vimninja'), lua_tree })
  for _, d in ipairs({ 'plugin', 'doc', 'data' }) do
    vim.fn.system({ 'cp', '-R', vim.fs.joinpath(root, d), rock })
  end
  local script = vim.fs.joinpath(tmp, 'check.lua')
  vim.fn.writefile({
    ('package.path = %q .. package.path'):format(lua_tree .. '/?.lua;' .. lua_tree .. '/?/init.lua;'),
    ('vim.opt.rtp:prepend(%q)'):format(rock),
    'local d, err = require("vimninja.pack").get()',
    'io.stdout:write(d and ("lessons " .. #d.lessons) or ("error " .. tostring(err)))',
  }, script)
  local r = vim.system({ vim.v.progpath, '--headless', '--clean', '-u', 'NONE', '-l', script }, { text = true }):wait()
  vim.fn.delete(tmp, 'rf')
  t.truthy(r.stdout:match('^lessons %d+$'), 'stdout: ' .. r.stdout .. ' stderr: ' .. r.stderr)
end)
