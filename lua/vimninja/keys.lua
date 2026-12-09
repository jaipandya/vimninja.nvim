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
--
-- Beside the string, two more of the same length say, for each byte, the mode its key was typed in and what the cursor
-- was like when it was pressed (rules.lua lists both). Some faster ways are only the same edit from some spots: b then
-- cw is ciw only from the middle of a word, x then i is r only away from the end of the line.

local R = require('vimninja.rules')

local M = {}

local MAX = 200 -- bytes kept
local GAP_MS = 2000 -- a pause this long starts a new stretch: habits are what you do in one go

---@class vimninja.KeyState
local S = {
  buf = '',
  mode = '', -- one byte per byte of buf: the mode its key was typed in (rules.lua M.MODE)
  mark = '', -- one byte per byte of buf: the cursor when its key was pressed (rules.lua M.MARK)
  base = 0, -- bytes dropped from the front of buf so far (a byte's place for good is base + its index)
  text_at = nil, ---@type integer|nil  where the current Insert-mode visit's text stand-in is, for good
  clean = true, -- the current Insert-mode visit has only typed text so far (no Backspace, arrow, completion…)
  last = 0,
  arg = 0, -- keys still to come that are another key's argument (the x of fx, the a of "a)
  insert = nil, ---@type string[]|nil  text typed in the current Insert-mode visit
  opaque = 0, -- until this time (ms), keys belong to a mapping that reads them itself (flash's s, then the label)
  ids = {}, ---@type table<string, integer>
  next_id = 0,
}

M.state = S

function M.reset()
  S.buf, S.mode, S.mark, S.arg, S.insert, S.ids, S.next_id, S.opaque = '', '', '', 0, nil, {}, 0, 0
  S.base, S.text_at, S.clean = 0, nil, true
end

--- The cursor landed or the mode changed: a mapping that was reading keys is done.
function M.unblock() S.opaque = 0 end

local MAP_MODE = { n = 'n', v = 'x', V = 'x', ['\22'] = 'x' }

local MODE_OF = { n = R.MODE.NORMAL, v = R.MODE.VISUAL, V = R.MODE.VISUAL, ['\22'] = R.MODE.VISUAL }

--- The mode as rules.lua writes it, from nvim_get_mode().mode.
local function mode_byte(mode)
  if mode:sub(1, 2) == 'no' then return R.MODE.PENDING end
  local m = mode:sub(1, 1)
  if m == 'i' or m == 'R' then return R.MODE.INSERT end
  if m == 'c' then return R.MODE.CMDLINE end
  return MODE_OF[m] or R.MODE.UNKNOWN
end

local cur_mode = R.MODE.UNKNOWN -- the mode of the key being read (set by M.feed)

local function push(b, mark)
  S.buf = S.buf .. b
  S.mode = S.mode .. cur_mode
  S.mark = S.mark .. (mark or R.MARK.NONE)
  if #S.buf > MAX then
    local drop = #S.buf - MAX
    S.buf, S.mode, S.mark = S.buf:sub(drop + 1), S.mode:sub(drop + 1), S.mark:sub(drop + 1)
    S.base = S.base + drop
  end
end

--- Change the mark of the byte at a place for good (if it is still in the string).
local function remark(at, mark)
  local i = at - S.base
  if i >= 1 and i <= #S.mark then S.mark = S.mark:sub(1, i - 1) .. mark .. S.mark:sub(i + 1) end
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
  -- one character typed and nothing else (no Backspace, arrow or completion): what r{char} does
  if #S.insert == 1 and S.clean and S.text_at then
    local i = S.text_at - S.base
    local was = i >= 1 and S.mark:sub(i, i) or ''
    remark(S.text_at, was == R.MARK.ENTER and R.MARK.ENTER_ONE or R.MARK.ONE)
  end
  S.insert, S.text_at = nil, nil
  local id = S.ids[text]
  if not id then
    id = 128 + (S.next_id % 127)
    S.next_id = S.next_id + 1
    S.ids[text] = id
  end
  push(string.char(id))
  push(R.ESC)
end

-- Insert-mode Enter mappings that still make a plain new line when no menu is open: completion plugins (accept an
-- item, else Enter) and pairs plugins (split a pair, else Enter). Anything else may add text (an "end" after Enter).
local PLAIN_ENTER_SOURCE = { '/blink/cmp/', '/lua/cmp/', '/mini/pairs', '/mini.pairs/', '/nvim-autopairs/' }
local PLAIN_ENTER_RHS = { 'MiniPairs%.cr', 'MPairs%.' }

local function enter_is_plain()
  local ok, map = pcall(vim.fn.maparg, '<CR>', 'i', false, true)
  if not ok or type(map) ~= 'table' or vim.tbl_isempty(map) then return true end
  local info = type(map.callback) == 'function' and debug.getinfo(map.callback, 'S') or nil
  local src = info and info.source or ''
  for _, p in ipairs(PLAIN_ENTER_SOURCE) do
    if src:find(p, 1, true) then return true end
  end
  local rhs = type(map.rhs) == 'string' and map.rhs or ''
  for _, p in ipairs(PLAIN_ENTER_RHS) do
    if rhs:find(p) then return true end
  end
  return false
end

--- Enter as the first key after A is o: the same new line, the same indent, unless 'formatoptions' continues a
--- comment after Enter but not after o (or the other way round), Enter picks from a completion menu, or a mapping of
--- Enter adds text of its own.
local function enter_opens_line()
  local fo = vim.bo.formatoptions
  return (fo:find('r', 1, true) ~= nil) == (fo:find('o', 1, true) ~= nil)
    and vim.fn.pumvisible() == 0
    and enter_is_plain()
end

local function insert_key(k, cursor)
  if not S.insert then
    S.insert, S.clean, S.text_at = {}, true, nil
  end
  if ESCAPE[k] then
    close_insert()
  elseif BACKSPACE[k] then
    S.clean = false
    push(R.BS)
  elseif ARROW[k] then
    S.clean = false
    push(ARROW[k])
  elseif printable(k) or TEXT_KEYS[k] then
    local first = #S.insert == 0 and S.clean
    S.insert[#S.insert + 1] = k
    if last_byte() ~= R.TEXT then
      local mark = nil
      if first and k == '<CR>' and cursor and enter_opens_line() then mark = R.MARK.ENTER end
      push(R.TEXT, mark)
      if first then S.text_at = S.base + #S.buf end
    end
  else
    -- Ctrl-w, Ctrl-n, a completion key, a multi-key mapping: something other than typing or backspacing
    S.clean = false
    push(R.OTHER)
  end
end

--- A keyword character (as 'iskeyword' says for this buffer)?
local function keyword(ch) return ch ~= '' and vim.fn.match(ch, [[^\k$]]) == 0 end

--- The characters just before and at the cursor, read from a few bytes around it (never the whole line: a minified
--- file can be one very long line).
local function around_cursor()
  local row, col = unpack(vim.api.nvim_win_get_cursor(0)) -- col in bytes
  local len = vim.fn.col('$') - 1
  local from, to = math.max(0, col - 4), math.min(len, col + 4)
  local ok, got = pcall(vim.api.nvim_buf_get_text, 0, row - 1, from, row - 1, to, {})
  local text = ok and got[1] or ''
  local head, tail = text:sub(1, col - from), text:sub(col - from + 1)
  local here = vim.fn.strcharpart(tail, 0, 1)
  local before = head ~= '' and vim.fn.strcharpart(head, vim.fn.strchars(head) - 1, 1) or ''
  return before, here, col, len
end

--- What the cursor is like as `k` is pressed, for the keys whose faster way depends on it (rules.lua M.MARK).
---@param mapped boolean  the key is mapped (LazyVim's j is gj)
local function cursor_mark(k, mapped)
  local m = cur_mode
  if k == 'b' or k == 'B' or k == 'x' then
    if m ~= R.MODE.NORMAL then return nil end
    local before, here, col, len = around_cursor()
    if k == 'x' then
      -- on the line's last character (or an empty line): x leaves the cursor one to the left
      return (here == '' or col + #here >= len) and R.MARK.EOL or R.MARK.MID
    end
    local inside
    if k == 'b' then
      inside = keyword(here) and keyword(before)
    else
      inside = here:match('%S') ~= nil and before:match('%S') ~= nil
    end
    return inside and R.MARK.MID or R.MARK.EDGE
  elseif k == 'j' or k == 'k' then
    if m ~= R.MODE.NORMAL and m ~= R.MODE.VISUAL then return nil end
    local row, last = vim.api.nvim_win_get_cursor(0)[1], vim.api.nvim_buf_line_count(0)
    -- on the last line j goes nowhere (on the first, k)
    if (k == 'j' and row == last) or (k == 'k' and row == 1) then return R.MARK.EDGE end
    -- mapped to gj (LazyVim) on a line that wraps: it may move within the line, not to the next one
    if mapped and vim.wo.wrap then
      local info = vim.fn.getwininfo(vim.api.nvim_get_current_win())[1]
      local room = vim.api.nvim_win_get_width(0) - (info and info.textoff or 0)
      if vim.fn.virtcol('$') - 1 > room then return R.MARK.WRAP end
    end
    return R.MARK.MID
  elseif k == 'd' then
    if m ~= R.MODE.NORMAL then return nil end
    local below = vim.api.nvim_buf_line_count(0) - vim.api.nvim_win_get_cursor(0)[1]
    return tostring(math.min(below, 9)) -- lines below the cursor (9: nine or more)
  end
  return nil
end

local function normal_key(k, leader, cursor, mapped)
  -- after i or a in Visual or Operator-pending mode comes a text object's name: i" is not the register ", if is not f
  local object = (cur_mode == R.MODE.VISUAL or cur_mode == R.MODE.PENDING)
    and (last_byte() == 'i' or last_byte() == 'a')
    and (S.mode:sub(-1) == R.MODE.VISUAL or S.mode:sub(-1) == R.MODE.PENDING)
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
    push(k, cursor and not object and cursor_mark(k, mapped) or nil)
    if object then return end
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
  cur_mode = mode_byte(mode)
  -- the cursor is where this key found it only for a key typed on its own (keys that arrive together were typed
  -- before the earlier ones ran)
  local cursor = not bundled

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
      insert_key(keys[1], cursor)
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
      normal_key(k, leader_key(), cursor, result ~= k)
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
  local found = R.scan(S.buf, S.mode, S.mark)
  if #found == 0 then return found end
  local stop = 0
  for _, f in ipairs(found) do
    if f.e > stop then stop = f.e end
  end
  S.buf, S.mode, S.mark = S.buf:sub(stop + 1), S.mode:sub(stop + 1), S.mark:sub(stop + 1)
  S.base = S.base + stop
  return found
end

M.split = split

return M
