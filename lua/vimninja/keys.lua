-- Turns what the user types into the compact string the rules read (rules.lua). Fed from vim.on_key.
--
-- What vim.on_key reports (checked on Neovim 0.11 with feedkeys(…, 'xt')):
--   * `typed` is what the user pressed, before mappings; keys a mapping, a macro or `.` produce come with `typed` empty.
--   * A key that is mapped arrives with `typed` set on its first resulting key only (j -> gj: key g, typed j; then
--     key j, typed '').
--   * A mapping of several keys arrives as one call with all of them in `typed` (<Space>xx, or jk -> <Esc>).
--   * The mode is the one the key is read in: `$` of `d$` comes in mode `no`, Insert-mode text in `i`.
--
-- Only keys typed in Normal, Visual and Operator-pending mode go into the string as themselves. Insert-mode text, the
-- command line and searches are each one stand-in byte, so `ko` typed in a word, or `:s/xxx/`, is never a habit. The
-- text of an Insert-mode visit is kept only as a number standing for it (two visits that typed the same text get the
-- same number); nothing typed is ever written anywhere.

local R = require('vimninja.rules')

local M = {}

local MAX = 200 -- bytes kept
local GAP_MS = 2000 -- a pause this long starts a new stretch: habits are what you do in one go

---@class vimninja.KeyState
local S = {
  buf = '',
  last = 0,
  arg = 0, -- keys still to come that are another key's argument (the x of fx, the a of "a)
  insert = nil, ---@type string[]|nil  text typed in the current Insert-mode visit
  opaque = 0, -- until this time (ms), keys belong to a mapping that reads them itself (flash's s, then the label)
  ids = {}, ---@type table<string, integer>
  next_id = 0,
}

M.state = S

function M.reset()
  S.buf, S.arg, S.insert, S.ids, S.next_id, S.opaque = '', 0, nil, {}, 0, 0
end

--- The cursor landed or the mode changed: a mapping that was reading keys is done.
function M.unblock() S.opaque = 0 end

local MAP_MODE = { n = 'n', v = 'x', V = 'x', ['\22'] = 'x' }

local function push(b)
  S.buf = S.buf .. b
  if #S.buf > MAX then S.buf = S.buf:sub(-MAX) end
end

local function last_byte() return S.buf:sub(-1) end

--- Split Vim key notation into keys: '<Space>xx' -> { '<Space>', 'x', 'x' }.
local function split(kt)
  local out, i = {}, 1
  while i <= #kt do
    local a, b = kt:find('^<[^<>]+>', i)
    if a then
      local k = kt:sub(a, b)
      out[#out + 1] = k == '<lt>' and '<' or k
      i = b + 1
    else
      out[#out + 1] = kt:sub(i, i)
      i = i + 1
    end
  end
  return out
end

local ARROW = { ['<Left>'] = R.LEFT, ['<Right>'] = R.RIGHT, ['<Up>'] = R.UP, ['<Down>'] = R.DOWN }
local ESCAPE = { ['<Esc>'] = true, ['<C-[>'] = true, ['<C-C>'] = true }
local BACKSPACE = { ['<BS>'] = true, ['<C-H>'] = true }
local TEXT_KEYS = { ['<Space>'] = true, ['<Tab>'] = true, ['<CR>'] = true }

-- keys whose next key is an argument, not a command: fx, ra, ma, 'a, "a, @a; and the first halves of two-key
-- commands (gg, gj, zt, ]d, ZZ), so gg followed by jjjj is a run of j, and gd$ isn't d$
local TAKES_ARG = {
  f = 1,
  F = 1,
  t = 1,
  T = 1,
  r = 1,
  m = 1,
  ["'"] = 1,
  ['`'] = 1,
  ['"'] = 1,
  ['@'] = 1,
  g = 1,
  z = 1,
  ['['] = 1,
  [']'] = 1,
  Z = 1,
}

local function printable(k) return #k == 1 and k:byte() >= 32 and k:byte() < 127 end

local function close_insert()
  if not S.insert then return end
  local text = table.concat(S.insert)
  S.insert = nil
  local id = S.ids[text]
  if not id then
    id = 128 + (S.next_id % 127)
    S.next_id = S.next_id + 1
    S.ids[text] = id
  end
  push(string.char(id))
  push(R.ESC)
end

local function insert_key(k, keys)
  if not S.insert then S.insert = {} end
  if ESCAPE[k] then
    close_insert()
  elseif BACKSPACE[k] then
    push(R.BS)
  elseif ARROW[k] then
    push(ARROW[k])
  elseif printable(k) or TEXT_KEYS[k] then
    S.insert[#S.insert + 1] = k
    if last_byte() ~= R.TEXT then push(R.TEXT) end
  else
    -- Ctrl-w, Ctrl-n, a completion key, a multi-key mapping: something other than typing or backspacing
    push(R.OTHER)
  end
  return keys
end

local function normal_key(k, leader)
  if S.opaque > 0 then
    push(R.OTHER)
  elseif S.arg > 0 then
    S.arg = S.arg - 1
    push(R.OTHER)
  elseif ESCAPE[k] then
    push(R.ESC)
  elseif ARROW[k] then
    push(ARROW[k])
  elseif leader and k == leader then
    -- a leader key typed on its own: what follows is a mapping's keys (which-key reads them one by one)
    push(R.OTHER)
    S.arg = 2
  elseif printable(k) then
    push(k)
    if TAKES_ARG[k] then
      S.arg = 1
    elseif k == 'q' and vim.fn.reg_recording() == '' then
      S.arg = 1 -- qa starts recording; a q while recording stops it
    end
  else
    push(R.OTHER)
  end
end

--- The leader as typed (keytrans form), or nil when it is unset or a plain motion would be hidden by it.
local function leader_key()
  local l = vim.g.mapleader
  if type(l) ~= 'string' or l == '' then return nil end
  local k = vim.fn.keytrans(l)
  return k ~= '' and k or nil
end

--- Feed one vim.on_key call. Returns true when something was added (the caller then waits for a pause to look).
---@param key string
---@param typed string|nil
---@param mode string    nvim_get_mode().mode
---@param now integer    ms
---@param bundled? boolean  one of several keys that arrived in one call
function M.feed(key, typed, mode, now, bundled)
  if not typed or typed == '' then return false end
  -- read by a plugin inside an autocommand (which-key in Operator-pending mode reads the key after d, then feeds the
  -- whole sequence again): the copy it feeds is what counts, so dd is d, d and not d, d, d
  if not bundled and vim.fn.state():find('x', 1, true) then return false end
  -- a pause starts a new stretch; keys that waited behind a blocked one (below) are not a pause
  local keys = split(vim.fn.keytrans(typed))
  if not bundled and #keys == 1 and now - S.last > GAP_MS then M.reset() end
  S.last = now
  local before = S.buf
  local m = mode:sub(1, 1)
  local result = vim.fn.keytrans(key)

  -- Several keys in one call: a mapping of several keys (<Space>ff, jk -> <Esc>), or keys that waited behind one
  -- (a blocked key in hardtime.nvim, a completion menu: "jjjj:", "<C-N><Esc>"), which are read one by one.
  local whole = false
  if #keys > 1 then
    local mm = (m == 'i' or m == 'R') and 'i' or mode:sub(1, 2) == 'no' and 'o' or MAP_MODE[m] or 'n'
    local ok, map = pcall(vim.fn.maparg, vim.fn.keytrans(typed), mm, false, true)
    whole = ok and type(map) == 'table' and not vim.tbl_isempty(map)
    if not whole then
      local added = false
      for _, k in ipairs(keys) do
        local raw = k == '<' and '<' or vim.api.nvim_replace_termcodes(k, true, false, true)
        added = M.feed(raw, raw, mode, now, true) or added
      end
      return added or S.buf ~= before
    end
  end

  if m == 'i' or m == 'R' then
    if #keys > 1 then
      -- a mapping typed in Insert mode: jk -> <Esc> leaves it; anything else is one "other" key
      insert_key(ESCAPE[result] and '<Esc>' or '<C-Mapping>')
    else
      insert_key(keys[1])
    end
  elseif m == 'c' then
    if last_byte() ~= R.CMDLINE then push(R.CMDLINE) end
  elseif m == 'n' or m == 'v' or m == 'V' or m == '\22' then
    if S.insert then close_insert() end
    if #keys > 1 then
      if ESCAPE[result] then
        push(R.ESC)
      else
        push(R.OTHER)
      end
      S.arg = 0
    else
      local k = keys[1]
      if S.opaque > 0 and now > S.opaque then S.opaque = 0 end
      -- mapped to something else: a key with a new job (flash's s) is not the Vim key, and may read the next keys
      if S.opaque == 0 and result ~= k and #k == 1 then
        local mm = mode:sub(1, 2) == 'no' and 'o' or MAP_MODE[m] or 'n'
        if require('vimninja.maps').taken(k, mm) then
          push(R.OTHER)
          S.arg = 0
          S.opaque = now + 3000
          return true
        end
      end
      normal_key(k, leader_key())
    end
  else
    -- terminal, select, prompts: not editing text with Vim's keys
    return false
  end
  return S.buf ~= before
end

--- Leaving Insert mode some way on_key didn't see as Esc (Ctrl-o, a completion plugin, a mouse click).
function M.left_insert()
  if S.insert then close_insert() end
end

--- The habits found so far; drops what they cover so one run of j is one habit.
---@return vimninja.Match[]
function M.take()
  local found = R.scan(S.buf)
  if #found == 0 then return found end
  local stop = 0
  for _, f in ipairs(found) do
    if f.e > stop then stop = f.e end
  end
  S.buf = S.buf:sub(stop + 1)
  return found
end

M.split = split

return M
