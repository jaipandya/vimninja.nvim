-- The habits, as rules over a compact string of what the user typed (built by keys.lua). Pure: no Neovim API, so the
-- tests run them on hand-written strings.
--
-- The string has one byte per key typed in Normal, Visual or Operator-pending mode (the key itself when it is one
-- printable character), and stand-ins for everything else:

local M = {}

M.LEFT, M.RIGHT, M.UP, M.DOWN = '\1', '\2', '\3', '\4'
M.OTHER = '\5' -- a special key (Ctrl-…, Space, Enter, mouse), a whole mapping, or a key's argument (the x of fx)
M.TEXT = '\6' -- text typed in Insert mode (one byte for a run of it)
M.CMDLINE = '\7' -- a command line or search, whatever was typed in it
M.BS = '\8' -- Backspace in Insert mode
M.ESC = '\27' -- leaving Insert mode (Esc, Ctrl-[, or a mapping such as jk), or Esc in Normal mode
-- Each Insert-mode visit ends with one byte from 0x80 up that stands for what was typed in it (two visits that typed
-- the same text get the same byte), so "the same change twice" can be seen without keeping the text.

local INSERT_START = 'AIaioOsScC'
local PREFIX = 'gz[]Z' -- the next key belongs to these: gj, zt, ]d, ZZ
local DIGITS = '0123456789'

---@class vimninja.Match
---@field id string
---@field s integer   first byte of the match
---@field e integer   last byte
---@field m table     what the tip text needs

local function before(s, i) return i > 1 and s:sub(i - 1, i - 1) or '' end

local function none_of(c, set) return c == '' or not set:find(c, 1, true) end

--- Every non-overlapping occurrence of a plain substring.
local function each(s, needle, fn)
  local i = 1
  while true do
    local a, b = s:find(needle, i, true)
    if not a then return end
    fn(a, b)
    i = b + 1
  end
end

--- Runs of one character, at least `min` long, that start a command (not after a count or a prefix).
local function runs(s, ch, min, fn)
  local i = 1
  while true do
    local a, b = s:find(ch .. '+', i)
    if not a then return end
    if b - a + 1 >= min and none_of(before(s, a), DIGITS .. PREFIX) then fn(a, b) end
    i = b + 1
  end
end

--- Make a stretch of the string readable in a tip: `A…<Esc>`.
function M.readable(part)
  local out = part:gsub('[\128-\255]', ''):gsub('\27', '<Esc>'):gsub('[\5\6\7]+', '…'):gsub('\8', '<BS>')
  return out
end

---@type { id: string, find: fun(s: string, add: fun(a: integer, b: integer, m?: table)) }[]
M.rules = {
  {
    id = 'arrows',
    find = function(s, add)
      local i = 1
      while true do
        local a, b = s:find('[\1\2\3\4]+', i)
        if not a or not b then return end
        if b - a + 1 >= 3 then add(a, b) end
        i = b + 1
      end
    end,
  },
  {
    id = 'mash-jk',
    find = function(s, add)
      for _, k in ipairs({ 'j', 'k' }) do
        runs(s, k, 5, function(a, b) add(a, b, { key = k, count = b - a + 1 }) end)
      end
    end,
  },
  {
    id = 'mash-hl',
    find = function(s, add)
      for _, k in ipairs({ 'h', 'l' }) do
        runs(s, k, 4, function(a, b) add(a, b, { key = k, count = b - a + 1 }) end)
      end
    end,
  },
  {
    id = 'mash-x',
    find = function(s, add)
      runs(s, 'x', 3, function(a, b) add(a, b, { count = b - a + 1 }) end)
    end,
  },
  {
    id = 'insert-backspace',
    find = function(s, add)
      local i = 1
      while true do
        local a, b = s:find('\8+', i)
        if not a or not b then return end
        if b - a + 1 >= 4 then add(a, b) end
        i = b + 1
      end
    end,
  },
  {
    id = 'dollar-a',
    find = function(s, add)
      each(s, '$a', function(a, b) add(a, b) end)
    end,
  },
  {
    id = 'caret-i',
    find = function(s, add)
      each(s, '^i', function(a, b) add(a, b) end)
      -- 0i, but not the 10i of "insert ten times"
      each(s, '0i', function(a, b)
        if none_of(before(s, a), DIGITS) then add(a, b) end
      end)
    end,
  },
  {
    id = 'c-dollar',
    find = function(s, add)
      each(s, 'c$', function(a, b)
        if none_of(before(s, a), PREFIX .. 'c') then add(a, b) end
      end)
    end,
  },
  {
    id = 'd-dollar',
    find = function(s, add)
      -- not gd$ (go to definition, then $)
      each(s, 'd$', function(a, b)
        if none_of(before(s, a), PREFIX .. 'd') then add(a, b) end
      end)
    end,
  },
  {
    id = 'ko',
    find = function(s, add)
      -- k as a motion of its own: not 3ko (O isn't three lines up), dko, gko
      each(s, 'ko', function(a, b)
        if none_of(before(s, a), DIGITS .. PREFIX .. 'dcy<>=!') then add(a, b) end
      end)
    end,
  },
  {
    id = 'dd-o',
    find = function(s, add)
      for _, o in ipairs({ 'ddo', 'ddO' }) do
        each(s, o, function(a, b)
          if none_of(before(s, a), PREFIX .. 'd') then add(a, b) end
        end)
      end
    end,
  },
  {
    id = 'cl',
    find = function(s, add)
      each(s, 'cl', function(a, b)
        if none_of(before(s, a), PREFIX .. 'dc') then add(a, b) end
      end)
    end,
  },
  {
    id = 'visual-word',
    find = function(s, add)
      for _, obj in ipairs({ 'iw', 'aw', 'e', 'w' }) do
        for _, op in ipairs({ 'd', 'c', 'y' }) do
          each(s, 'v' .. obj .. op, function(a, b)
            if none_of(before(s, a), PREFIX) then add(a, b, { op = op }) end
          end)
        end
      end
    end,
  },
  {
    id = 'esc-i-hop',
    find = function(s, add)
      each(s, '\27li', function(a, b) add(a, b) end)
      each(s, '\27hi', function(a, b) add(a, b) end)
    end,
  },
  {
    id = 'use-dot',
    -- a change (an Insert-mode visit from A, I, o, cw… to Esc, or dw/de/db/d$), a short move, the same change again
    find = function(s, add)
      local i = 1
      while i <= #s do
        local c, stop = s:sub(i, i), nil
        if INSERT_START:find(c, 1, true) and none_of(before(s, i), PREFIX .. '"') then
          stop = s:find('\27', i + 1, true)
        elseif c == 'd' and none_of(before(s, i), PREFIX .. 'd') and s:sub(i + 1, i + 1):match('^[wWeEbB$]$') then
          stop = i + 1
        end
        local found = false
        if stop and stop > i then
          local change = s:sub(i, stop)
          for len = 1, 3 do
            local move = s:sub(stop + 1, stop + len)
            if
              #move == len
              and move:match('^[jkwbnN;]+$')
              and s:sub(stop + len + 1, stop + len + #change) == change
            then
              local e = stop + len + #change
              add(i, e, { change = M.readable(change), move = move })
              i, found = e + 1, true
              break
            end
          end
        end
        if not found then i = i + 1 end
      end
    end,
  },
}

--- Every habit in the string, in the order the rules are listed.
---@param s string
---@return vimninja.Match[]
function M.scan(s)
  local out = {}
  for _, r in ipairs(M.rules) do
    r.find(s, function(a, b, m) out[#out + 1] = { id = r.id, s = a, e = b, m = m or {} } end)
  end
  return out
end

return M
