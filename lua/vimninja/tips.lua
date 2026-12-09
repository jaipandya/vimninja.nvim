-- The tips the coach can give: one per habit, in the words of the site's coach, each with the
-- free page on vimninja.com that teaches the better way.
--
-- `try(m)` lists the better ways as { text, keys }: `keys` is the Normal-mode sequence the suggestion relies on. The
-- coach drops a suggestion whose keys the user's config has taken for something else (LazyVim's flash takes `s`, so
-- `cl -> s` would teach a key that jumps instead), and drops the tip if none is left.

local M = {}

---@class vimninja.Page
---@field path string   path on vimninja.com
---@field title string

---@alias vimninja.Alt { [1]: string, [2]: string } text, the Normal-mode key sequences it needs (space-separated; '' = none)

---@class vimninja.TipDef
---@field id string
---@field habit string                         what the user did, in a few words (the habits list)
---@field try fun(m: table): vimninja.Alt[]    the better ways, given what the rule matched
---@field why string
---@field page vimninja.Page
---@field sample? table     a match as its rule reports it, for :checkhealth (a habit with no details needs none)
---@field review? string[]   the course's commands "add to my review" puts back (free ones: every learner's review has them)
---@field defer? boolean|'some'  another coach running in this Neovim already hints at this habit: VimNinja only counts
---                          it; 'some': only some of its forms, and each match says whether it is one (m.defer)

local lesson = function(slug, title) return { path = '/learn/' .. slug, title = title } end
local howto = function(slug, title) return { path = '/how-to/' .. slug, title = title } end

-- free pages only: a tip must never lead to a Pro wall
local P = {
  hjkl = lesson('hjkl', 'Move without the mouse'),
  words = lesson('words', 'Jump by words'),
  insert = lesson('insert', 'Six ways into Insert mode'),
  compound = lesson('compound', 'Compound commands'),
  dot = lesson('dot', 'Meet the dot command'),
  delete_word = howto('delete-a-word', 'How to delete a word in Vim'),
  delete_eol = howto('delete-to-end-of-line', 'How to delete to the end of a line in Vim'),
  find = lesson('find', 'Leap within a line'),
  copy_line = howto('copy-a-line', 'How to copy a line in Vim'),
  replace_char = howto('replace-a-character', 'How to replace a character in Vim'),
  select_text = howto('select-text', 'How to select text in Vim (Visual mode)'),
  select_lines = howto('select-a-line', 'How to select lines in Vim'),
  delete_line = howto('delete-a-line', 'How to delete a line in Vim'),
}

---@type vimninja.TipDef[]
M.list = {
  {
    id = 'arrows',
    review = { 'h', 'j', 'k', 'l' },
    defer = true,
    habit = 'Arrow keys',
    try = function() return { { 'h j k l', 'h j k l' } } end,
    why = 'Your fingers never leave the home row.',
    page = P.hjkl,
  },
  {
    id = 'mash-jk',
    sample = { key = 'j', count = 6 },
    review = { 'j', 'k' },
    defer = true,
    habit = 'j or k, again and again',
    try = function(m)
      return { { m.count .. m.key, m.key }, { m.key == 'j' and '}' or '{', m.key == 'j' and '}' or '{' } }
    end,
    why = 'A count jumps straight there, and { } jump a paragraph.',
    page = P.hjkl,
  },
  {
    id = 'mash-hl',
    sample = { key = 'l', count = 4 },
    review = { 'w', 'b', 'e', 'f' },
    defer = true,
    habit = 'h or l, again and again',
    try = function(m)
      if m.key == 'l' then return { { 'w', 'w' }, { 'e', 'e' }, { 'f{char}', 'f' } } end
      return { { 'b', 'b' }, { 'F{char}', 'F' } }
    end,
    why = 'Jump by words, or straight to a character, instead of crawling.',
    page = P.words,
  },
  {
    id = 'mash-x',
    sample = { count = 3 },
    habit = 'x x x',
    try = function() return { { 'dw', 'dw' }, { 'de', 'de' }, { 'dt{char}', 'dt' } } end,
    why = 'One operator and a motion delete the lot, and . repeats it.',
    page = P.delete_word,
  },
  {
    id = 'insert-backspace',
    habit = 'Backspace, many times',
    try = function() return { { 'Ctrl-w (in Insert mode)', '' }, { 'Esc then ciw', 'ciw' } } end,
    why = 'Ctrl-w takes back a whole word; ciw replaces one.',
    page = P.delete_word,
  },
  {
    id = 'dollar-a',
    review = { 'A' },
    defer = true,
    habit = '$ then a',
    try = function() return { { 'A', 'A' } } end,
    why = 'A moves to the end and appends in one key, and . can repeat it.',
    page = P.insert,
  },
  {
    id = 'caret-i',
    review = { 'I' },
    defer = true,
    habit = '^ then i',
    try = function() return { { 'I', 'I' } } end,
    why = 'I inserts at the start of the line in one key.',
    page = P.insert,
  },
  {
    id = 'c-dollar',
    defer = true,
    habit = 'c$',
    try = function() return { { 'C', 'C' } } end,
    why = 'C is c$: one key, same change.',
    page = P.compound,
  },
  {
    id = 'd-dollar',
    defer = true,
    habit = 'd$',
    try = function() return { { 'D', 'D' } } end,
    why = 'D is d$: one key, same result.',
    page = P.delete_eol,
  },
  {
    id = 'ko',
    habit = 'k then o',
    try = function() return { { 'O', 'O' } } end,
    why = 'O opens a line above without moving first.',
    page = P.insert,
  },
  {
    id = 'dd-o',
    habit = 'dd then o',
    try = function() return { { 'cc', 'cc' }, { 'S', 'S' } } end,
    why = 'Change the whole line in place, and keep its indentation.',
    page = P.compound,
  },
  {
    id = 'cl',
    habit = 'cl',
    try = function() return { { 's', 's' } } end,
    why = 's changes the character under the cursor.',
    page = P.compound,
  },
  {
    id = 'visual-word',
    sample = { op = 'd' },
    habit = 'Select a word, then act on it',
    try = function(m) return { { m.op .. 'iw', m.op .. 'iw' } } end,
    why = "An operator on a text object can be repeated with . and a selection can't.",
    page = P.delete_word,
  },
  {
    id = 'esc-i-hop',
    defer = true,
    habit = 'Esc, step right, i',
    try = function() return { { 'a', 'a' } } end,
    why = 'a inserts after the cursor: no hop needed.',
    page = P.insert,
  },
  {
    id = 'use-dot',
    sample = { change = 'A…<Esc>', move = 'j' },
    review = { '.' },
    habit = 'The same change, typed again',
    try = function(m) return { { ('%s, %s, then .'):format(m.change, m.move), '.' } } end,
    why = 'The dot command repeats your last change: one key to move, one to repeat.',
    page = P.dot,
  },
  -- Neovim only (the website's coach doesn't look for these)
  {
    id = 'y-dollar',
    defer = true,
    habit = 'y$',
    try = function() return { { 'Y', 'Y' } } end,
    why = 'In Neovim, Y is y$: one key, like D and C.',
    page = P.copy_line,
  },
  {
    id = 'j-shift-o',
    defer = true,
    habit = 'j then O',
    try = function() return { { 'o', 'o' } } end,
    why = 'o opens a line below without moving first.',
    page = P.insert,
  },
  {
    id = 'find-step',
    sample = { to = 't' },
    defer = true,
    habit = 'f or t, then one step',
    try = function(m) return { { m.to .. '{char}', m.to } } end,
    why = 't stops just before the character and f lands on it: pick the one you need.',
    page = P.find,
  },
  {
    id = 'visual-motion',
    defer = 'some',
    sample = { op = 'd', motion = 't{char}' },
    habit = 'Select with v, then act on it',
    try = function(m) return { { m.op .. m.motion, m.op } } end,
    why = 'An operator and a motion do it in one go, and . can repeat it.',
    page = P.select_text,
  },
  {
    id = 'visual-lines',
    defer = 'some',
    sample = { op = 'd', motion = '2j' },
    habit = 'Select lines, then act on them',
    try = function(m) return { { m.op .. m.motion, m.op } } end,
    why = 'An operator takes the lines straight away, and . can repeat it.',
    page = P.select_lines,
  },
  {
    id = 'delete-insert',
    defer = 'some',
    sample = { change = 'ct{char}' },
    habit = 'Delete, then insert',
    try = function(m) return { { m.change, m.change == 'C' and 'C' or 'c' } } end,
    why = 'c deletes and starts Insert mode in one go, and . repeats both.',
    page = P.compound,
  },
  {
    id = 'back-then-word',
    sample = { better = 'ciw' },
    habit = 'b, then change the word',
    try = function(m) return { { m.better, m.better } } end,
    why = 'A text object takes the whole word from anywhere inside it.',
    page = P.delete_word,
  },
  {
    id = 'replace-char',
    habit = 'One character, retyped',
    try = function() return { { 'r{char}', 'r' } } end,
    why = 'r replaces the character under the cursor and stays in Normal mode.',
    page = P.replace_char,
  },
  {
    id = 'dd-again',
    sample = { count = 3, enough = true },
    habit = 'dd, again and again',
    try = function(m)
      local dot = { 'dd' .. string.rep('.', m.count - 1), 'dd .' }
      if not m.enough then return { dot } end
      return { { m.count .. 'dd', 'dd' }, dot }
    end,
    why = 'With . you repeat dd and stop when it looks right; a count does it in one go.',
    page = P.delete_line,
  },
  {
    id = 'a-enter',
    habit = 'A then Enter',
    try = function() return { { 'o', 'o' } } end,
    why = 'o opens a new line below in one key.',
    page = P.insert,
  },
  {
    id = 'mash-word',
    sample = { key = 'w', count = 6 },
    habit = 'w or b, again and again',
    try = function(m)
      local back = m.key == 'b' or m.key == 'B'
      return { { m.count .. m.key, m.key }, { back and 'F{char}' or 'f{char}', back and 'F' or 'f' } }
    end,
    why = 'A count jumps the words in one go, and f lands right on a character.',
    page = P.find,
  },
}

---@type table<string, vimninja.TipDef>
M.by_id = {}
for _, t in ipairs(M.list) do
  M.by_id[t.id] = t
end

M.site = 'https://www.vimninja.com'

--- A page on vimninja.com, tagged so the site can count visits from Neovim (never `utm_medium=app`: the site reads that
--- as an AI assistant's app and hides prices).
---@param path string
---@param where string
function M.url(path, where)
  local content = where:lower():gsub('[^a-z0-9-]', '-'):sub(1, 32)
  return ('%s%s?utm_source=neovim&utm_medium=plugin&utm_content=%s'):format(M.site, path, content)
end

return M
