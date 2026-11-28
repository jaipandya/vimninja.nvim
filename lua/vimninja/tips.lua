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
---@field review? string[]   the course's commands "add to my review" puts back (free ones: every learner's review has them)
---@field hardtime? boolean   hardtime.nvim already hints at this habit (by default): VimNinja then only counts it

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
}

---@type vimninja.TipDef[]
M.list = {
  {
    id = 'arrows',
    review = { 'h', 'j', 'k', 'l' },
    hardtime = true,
    habit = 'Arrow keys',
    try = function() return { { 'h j k l', 'h j k l' } } end,
    why = 'Your fingers never leave the home row.',
    page = P.hjkl,
  },
  {
    id = 'mash-jk',
    review = { 'j', 'k' },
    hardtime = true,
    habit = 'j or k, again and again',
    try = function(m)
      return { { m.count .. m.key, m.key }, { m.key == 'j' and '}' or '{', m.key == 'j' and '}' or '{' } }
    end,
    why = 'A count jumps straight there, and { } jump a paragraph.',
    page = P.hjkl,
  },
  {
    id = 'mash-hl',
    review = { 'w', 'b', 'e', 'f' },
    hardtime = true,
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
    hardtime = true,
    habit = '$ then a',
    try = function() return { { 'A', 'A' } } end,
    why = 'A moves to the end and appends in one key, and . can repeat it.',
    page = P.insert,
  },
  {
    id = 'caret-i',
    review = { 'I' },
    hardtime = true,
    habit = '^ then i',
    try = function() return { { 'I', 'I' } } end,
    why = 'I inserts at the start of the line in one key.',
    page = P.insert,
  },
  {
    id = 'c-dollar',
    hardtime = true,
    habit = 'c$',
    try = function() return { { 'C', 'C' } } end,
    why = 'C is c$: one key, same change.',
    page = P.compound,
  },
  {
    id = 'd-dollar',
    hardtime = true,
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
    habit = 'Select a word, then act on it',
    try = function(m) return { { m.op .. 'iw', m.op .. 'iw' } } end,
    why = "An operator on a text object can be repeated with . and a selection can't.",
    page = P.delete_word,
  },
  {
    id = 'esc-i-hop',
    hardtime = true,
    habit = 'Esc, step right, i',
    try = function() return { { 'a', 'a' } } end,
    why = 'a inserts after the cursor: no hop needed.',
    page = P.insert,
  },
  {
    id = 'use-dot',
    review = { '.' },
    habit = 'The same change, typed again',
    try = function(m) return { { ('%s, %s, then .'):format(m.change, m.move), '.' } } end,
    why = 'The dot command repeats your last change: one key to move, one to repeat.',
    page = P.dot,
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
