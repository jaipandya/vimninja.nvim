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

--- Beside the string, one byte per byte: the mode its key was typed in. Keys that arrive together (a mapping read by
--- a plugin, then fed again) all carry the mode of the first, so a rule asks "not typed in Visual mode" of an operator
--- rather than "typed in Operator-pending mode".
M.MODE = { NORMAL = 'n', VISUAL = 'v', PENDING = 'o', INSERT = 'i', CMDLINE = 'c', UNKNOWN = '?' }

--- And one byte per byte for what the cursor was like when the key was pressed, where a faster way depends on it:
M.MARK = {
  NONE = '.', -- not looked at (or keys that arrived together, typed before the cursor got there)
  MID = '-', -- b, B: inside a word (WORD); x: not on the line's last character; j, k: a line to go to
  EDGE = '|', -- b, B: at a word's start or outside one; j: on the last line; k: on the first
  WRAP = '~', -- j, k: mapped to gj, gk on a line that wraps, so they may stay on the line
  EOL = '$', -- x: on the line's last character
  ONE = '1', -- the text of an Insert-mode visit: one character, nothing else typed
  ENTER = 'r', -- the text of an Insert-mode visit: Enter first, and Enter makes the same line as o would
  ENTER_ONE = 'R', -- both
  -- d: a digit, the lines below the cursor (9: nine or more)
}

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

--- A count typed at i: the digits and where what follows starts ('' when there are none).
local function count_at(s, i)
  local a, b = s:find('^[1-9]%d*', i)
  if a and b then return s:sub(a, b), b + 1 end
  return '', i
end

--- Text objects that act the same whether you select them first or not (iw and aw have a habit of their own).
local VISUAL_OBJECTS = { i = '()b[]{}B<>t"\'`Wp', a = '()b[]{}B<>t"\'`Wp' }
--- Text objects whose d{obj} then i inserts where c{obj} would: inside brackets and quotes, around quotes.
local DELETE_INSERT_OBJECTS = { i = '()b[]{}B<>"\'`', a = '"\'`' }

local function one_of(c, set) return c ~= '' and set:find(c, 1, true) ~= nil end

--- An Insert-mode visit that typed text, starting at i: true when its text was a single character (MARK ONE), or
--- Enter first (ENTER), as `want` asks.
local function visit_text(s, c, i, want)
  if s:sub(i, i) ~= M.TEXT then return false end
  local mk = c.mark:sub(i, i)
  if want == 'one' then
    return (mk == M.MARK.ONE or mk == M.MARK.ENTER_ONE) and (s:byte(i + 1) or 0) >= 128 and s:sub(i + 2, i + 2) == M.ESC
  elseif want == 'enter' then
    return mk == M.MARK.ENTER or mk == M.MARK.ENTER_ONE
  end
  return true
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

---@alias vimninja.Ctx { mode: string, mark: string }

---@type { id: string, find: fun(s: string, add: fun(a: integer, b: integer, m?: table), c: vimninja.Ctx) }[]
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
    find = function(s, add, c)
      -- k as a motion of its own: not 3ko (O isn't three lines up), dko, gko; and not where k stayed on the line
      -- (the first line, or gk on a line that wraps)
      each(s, 'ko', function(a, b)
        local mk = c.mark:sub(a, a)
        if none_of(before(s, a), DIGITS .. PREFIX .. 'dcy<>=!') and mk ~= M.MARK.EDGE and mk ~= M.MARK.WRAP then
          add(a, b)
        end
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
  -- Neovim only from here: the website's coach doesn't know these
  {
    id = 'y-dollar',
    find = function(s, add, c)
      -- y$ in Normal mode: not after a selection (viwy, then $), a count or a prefix
      each(s, 'y$', function(a, b)
        if c.mode:sub(a, a) == M.MODE.NORMAL and none_of(before(s, a), DIGITS .. PREFIX .. 'y') then add(a, b) end
      end)
    end,
  },
  {
    id = 'j-shift-o',
    find = function(s, add, c)
      -- j to the next line, then O above it: o, unless j had nowhere to go (on the last line)
      each(s, 'jO', function(a, b)
        if
          c.mode:sub(a, b) == 'nn'
          and c.mark:sub(a, a) == M.MARK.MID
          and none_of(before(s, a), DIGITS .. PREFIX .. 'dcy<>=!j')
        then
          add(a, b)
        end
      end)
    end,
  },
  {
    id = 'find-step',
    find = function(s, add, c)
      local TO = { fh = 't', tl = 'f', Fl = 'T', Th = 'F' }
      local i = 1
      while true do
        local a = s:find('[fFtT]' .. M.OTHER .. '[hl]', i)
        if not a then return end
        local to = TO[s:sub(a, a) .. s:sub(a + 2, a + 2)]
        local md = c.mode:sub(a, a)
        if
          to
          and (md == M.MODE.NORMAL or md == M.MODE.VISUAL)
          and c.mode:sub(a + 2, a + 2) == md
          and s:sub(a + 3, a + 3) ~= s:sub(a + 2, a + 2) -- one step, not a crawl
          and none_of(before(s, a), DIGITS .. PREFIX .. 'dcy<>=!' .. M.OTHER)
        then
          add(a, a + 2, { from = s:sub(a, a), step = s:sub(a + 2, a + 2), to = to })
        end
        i = a + 1
      end
    end,
  },
  {
    id = 'visual-motion',
    find = function(s, add, c)
      -- v, a motion or a text object, an operator: the operator and the motion, which . can repeat
      local i = 1
      while true do
        local a = s:find('[vV]', i)
        if not a then return end
        i = a + 1
        local v = s:sub(a, a)
        if c.mode:sub(a, a) == M.MODE.NORMAL and none_of(before(s, a), PREFIX) then
          local n, j = count_at(s, a + 1)
          local k, motion, ht = s:sub(j, j), nil, false
          if v == 'v' and one_of(k, 'tf') and s:sub(j + 1, j + 1) == M.OTHER then
            motion, ht = k .. '{char}', n == ''
            j = j + 2
          elseif n == '' and VISUAL_OBJECTS[k] and one_of(s:sub(j + 1, j + 1), VISUAL_OBJECTS[k]) then
            local obj = s:sub(j + 1, j + 1)
            -- V turns a selection into lines: only a paragraph stays the same
            if v == 'v' or obj == 'p' then motion = k .. obj end
            j = j + 2
          end
          local op = s:sub(j, j)
          if motion and one_of(op, 'dcy') and c.mode:sub(a + 1, j) == string.rep(M.MODE.VISUAL, j - a) then
            add(a, j, { op = op, motion = n .. motion, defer = ht })
          end
        end
      end
    end,
  },
  {
    id = 'visual-lines',
    find = function(s, add, c)
      -- V, then j or k or G, then an operator: the operator on the lines (dj, d2j, dG)
      local i = 1
      while true do
        local a = s:find('V', i, true)
        if not a then return end
        i = a + 1
        if c.mode:sub(a, a) == M.MODE.NORMAL and none_of(before(s, a), PREFIX) then
          local n, j = count_at(s, a + 1)
          local k, motion, ht = s:sub(j, j), nil, false
          if k == 'j' or k == 'k' then
            local e = j
            while s:sub(e + 1, e + 1) == k do
              e = e + 1
            end
            -- every step went somewhere (j on the last line doesn't)
            if c.mark:sub(j, e) == string.rep(M.MARK.MID, e - j + 1) then
              local lines = (tonumber(n) or 1) + (e - j)
              motion, ht = (lines > 1 and lines or '') .. k, n ~= '' and e == j
            end
            j = e + 1
          elseif k == 'G' and n == '' then
            motion, ht = 'G', true
            j = j + 1
          end
          local op = s:sub(j, j)
          if motion and one_of(op, 'dcy<>=') and c.mode:sub(a + 1, j) == string.rep(M.MODE.VISUAL, j - a) then
            add(a, j, { op = op, motion = motion, defer = ht })
          end
        end
      end
    end,
  },
  {
    id = 'delete-insert',
    find = function(s, add, c)
      -- delete, then insert where the text was: c does both (ct( ci" C), and . repeats it
      local i = 1
      while true do
        local a = s:find('[dD]', i)
        if not a then return end
        i = a + 1
        local md = c.mode:sub(a, a)
        if md ~= M.MODE.VISUAL and md ~= M.MODE.UNKNOWN and none_of(before(s, a), DIGITS .. PREFIX .. 'dcy"') then
          local n, j, motion, ins, ht = '', a + 1, nil, 'i', false
          if s:sub(a, a) == 'D' then
            motion, ins, ht = '$', 'aA', true
          else
            n, j = count_at(s, a + 1)
            local k = s:sub(j, j)
            if one_of(k, 'tTfF') and s:sub(j + 1, j + 1) == M.OTHER then
              motion, ht = k .. '{char}', n == ''
              j = j + 2
            elseif one_of(k, 'bB^') or (k == '0' and n == '') then
              motion, ht = k, n == '' and k ~= '0'
              j = j + 1
            elseif k == '$' and n == '' then
              -- d$ leaves the cursor on the last character: a (or A) appends where C would
              motion, ins, ht = '$', 'aA', true
              j = j + 1
            elseif n == '' and DELETE_INSERT_OBJECTS[k] and one_of(s:sub(j + 1, j + 1), DELETE_INSERT_OBJECTS[k]) then
              motion = k .. s:sub(j + 1, j + 1)
              j = j + 2
            end
          end
          if
            motion
            and one_of(s:sub(j, j), ins)
            and c.mode:sub(j, j) == M.MODE.NORMAL
            and visit_text(s, c, j + 1)
            and not c.mode:sub(a, j):find(M.MODE.VISUAL, 1, true)
          then
            add(a, j, { change = motion == '$' and 'C' or ('c' .. n .. motion), defer = ht })
          end
        end
      end
    end,
  },
  {
    id = 'back-then-word',
    find = function(s, add, c)
      -- b from inside a word, then an operator to its end: the word as a text object (bcw is ciw, bde is diw)
      local WORD = {
        b = { cw = 'ciw', ce = 'ciw', de = 'diw', ye = 'yiw' },
        B = { cW = 'ciW', cE = 'ciW', dE = 'diW', yE = 'yiW' },
      }
      local i = 1
      while true do
        local a = s:find('[bB]', i)
        if not a then return end
        i = a + 1
        local better = WORD[s:sub(a, a)][s:sub(a + 1, a + 2)]
        if
          better
          and c.mark:sub(a, a) == M.MARK.MID
          and c.mode:sub(a, a) == M.MODE.NORMAL
          and c.mode:sub(a + 1, a + 1) == M.MODE.NORMAL
          and none_of(before(s, a), DIGITS .. PREFIX .. 'dcy<>=!')
        then
          add(a, a + 2, { better = better })
        end
      end
    end,
  },
  {
    id = 'replace-char',
    find = function(s, add, c)
      -- one character changed for one other: r{char}, which leaves your register alone (s, cl, x then i)
      local i = 1
      while true do
        local a = s:find('[scx]', i)
        if not a then return end
        i = a + 1
        local k, j = s:sub(a, a), nil
        if c.mode:sub(a, a) == M.MODE.NORMAL and none_of(before(s, a), DIGITS .. PREFIX .. 'dcyx') then
          if k == 's' then
            j = a + 1
          elseif k == 'c' and s:sub(a + 1, a + 1) == 'l' then
            j = a + 2
          elseif k == 'x' then
            -- x then i puts the cursor back, except on the last character, where x then a does
            local ins = s:sub(a + 1, a + 1)
            local mk = c.mark:sub(a, a)
            if (ins == 'i' and mk == M.MARK.MID) or (ins == 'a' and mk == M.MARK.EOL) then j = a + 2 end
          end
        end
        if j and visit_text(s, c, j, 'one') then add(a, j + 2) end
      end
    end,
  },
  {
    id = 'dd-again',
    find = function(s, add, c)
      -- dd three times or more: dd then . repeats it anywhere; a count does it in one go, where there are that many
      -- lines to delete (`enough`: from the second-last line, 3dd deletes nothing)
      local i = 1
      while true do
        local a, b = s:find('d+', i)
        if not a or not b then return end
        i = b + 1
        local n = math.floor((b - a + 1) / 2)
        local below = tonumber(c.mark:sub(a, a))
        if
          n >= 3
          and c.mode:sub(a, a) == M.MODE.NORMAL
          and not c.mode:sub(a, b):find(M.MODE.VISUAL, 1, true)
          and none_of(before(s, a), DIGITS .. PREFIX .. '"')
        then
          local enough = below ~= nil and below >= n - 1 and (below < 9 or n - 1 <= 9)
          add(a, a + 2 * n - 1, { count = n, enough = enough })
        end
      end
    end,
  },
  {
    id = 'a-enter',
    find = function(s, add, c)
      -- A (or $a), then Enter first thing: o opens that line in one key
      for _, start in ipairs({ 'A', '$a' }) do
        each(s, start, function(a, b)
          if
            c.mode:sub(a, b) == string.rep(M.MODE.NORMAL, #start)
            and none_of(before(s, a), DIGITS .. PREFIX)
            and visit_text(s, c, b + 1, 'enter')
          then
            add(a, b + 1)
          end
        end)
      end
    end,
  },
  {
    id = 'mash-word',
    find = function(s, add, c)
      for _, k in ipairs({ 'w', 'b', 'e', 'W', 'B', 'E' }) do
        runs(s, k, 5, function(a, b)
          -- not the motion of an operator (dw, then more w)
          if c.mode:sub(a, a) ~= M.MODE.PENDING then add(a, b, { key = k, count = b - a + 1 }) end
        end)
      end
    end,
  },
}

--- Every habit in the string, in the order the rules are listed. One stretch of keys is one habit: where two
--- matches share keys, the one that starts first is kept (the longer, when they start together), so Vjjjjjd is a
--- selection of lines and not also a run of j.
---@param s string
---@param mode? string  the mode of each byte (M.MODE); unknown when left out
---@param mark? string  the cursor at each byte (M.MARK); not looked at when left out
---@return vimninja.Match[]
function M.scan(s, mode, mark)
  local c = { mode = mode or string.rep(M.MODE.UNKNOWN, #s), mark = mark or string.rep(M.MARK.NONE, #s) }
  local all = {}
  for order, r in ipairs(M.rules) do
    r.find(s, function(a, b, m) all[#all + 1] = { id = r.id, s = a, e = b, m = m or {}, order = order } end, c)
  end
  table.sort(all, function(x, y)
    if x.s ~= y.s then return x.s < y.s end
    if x.e ~= y.e then return x.e > y.e end
    return x.order < y.order
  end)
  local kept, reach = {}, 0
  for _, f in ipairs(all) do
    if f.s > reach then
      kept[#kept + 1] = f
      reach = f.e
    end
  end
  table.sort(kept, function(x, y)
    if x.order ~= y.order then return x.order < y.order end
    return x.s < y.s
  end)
  for _, f in ipairs(kept) do
    f.order = nil
  end
  return kept
end

return M
