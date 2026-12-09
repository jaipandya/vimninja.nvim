-- Is a key still what Vim means by it, in this config?
--
-- Many configs map keys without changing what they do: LazyVim's j -> `v:count == 0 ? 'gj' : 'j'`, hardtime.nvim's
-- counters on h j k l x c d y . (desc `which_key_ignore`), which-key's triggers on g and the leader
-- (`which-key-trigger`), flash.nvim's f t F T ; , (still "to the next {char}"). Others give a key a new job: flash's
-- s and S jump. Checked in LazyVim 2026-11.

local M = {}

local PASS_DESC = { ['which-key-trigger'] = true, ['which_key_ignore'] = true }
local PASS_SOURCE = { '/hardtime', '/which-key', '/precognition' }
local SAME_JOB = {
  ['/flash'] = { f = true, F = true, t = true, T = true, [';'] = true, [','] = true },
}

-- a key whose suggestion needs it to mean this (Neovim's Y is y$; with that mapping removed, Y is yy again)
local MEANS = { Y = 'y$' }

local cache = {} ---@type table<string, boolean>
local cached_at = 0

local function source(fn)
  local info = type(fn) == 'function' and debug.getinfo(fn, 'S') or nil
  return info and info.source or ''
end

--- Does this mapping (a maparg() dict) keep the meaning of `lhs`?
function M.keeps_meaning(map, lhs)
  if type(map) ~= 'table' or vim.tbl_isempty(map) then return true end
  if type(map.rhs) == 'string' and map.rhs ~= '' then
    if map.rhs:find(lhs, 1, true) then return true end
    -- <C-l> and <C-L> are the same key (Neovim's own <C-l> clears the search highlight, then redraws as <C-L>)
    if lhs:sub(1, 1) == '<' and map.rhs:lower():find(lhs:lower(), 1, true) then return true end
  end
  if map.desc and PASS_DESC[map.desc] then return true end
  -- Neovim's own mappings (Y is y$, & is :&&): what the key means in Neovim
  if type(map.desc) == 'string' and map.desc:match('^:help %S+%-default$') then return true end
  local src = source(map.callback)
  for _, p in ipairs(PASS_SOURCE) do
    if src:find(p, 1, true) then return true end
  end
  for p, keys in pairs(SAME_JOB) do
    if keys[lhs] and src:find(p, 1, true) then return true end
  end
  return false
end

--- Has the config given `lhs` another job in `mode` ('n', 'x', 'o')?
function M.taken(lhs, mode)
  mode = mode or 'n'
  local now = vim.uv.now()
  if now - cached_at > 10000 then
    cache, cached_at = {}, now
  end
  local k = mode .. '\0' .. lhs
  if cache[k] == nil then
    local ok, map = pcall(vim.fn.maparg, lhs, mode, false, true)
    if MEANS[lhs] and mode == 'n' then
      -- Neovim's own mapping, or a counter wrapped round it (which-key style, desc which_key_ignore): still y$
      local wrapped = ok
        and type(map) == 'table'
        and not vim.tbl_isempty(map)
        and map.rhs ~= MEANS[lhs]
        and M.keeps_meaning(map, lhs)
      cache[k] = not (ok and type(map) == 'table' and (map.rhs == MEANS[lhs] or wrapped))
    else
      cache[k] = ok and not M.keeps_meaning(map, lhs) or false
    end
  end
  return cache[k]
end

function M.forget() cache = {} end

return M
