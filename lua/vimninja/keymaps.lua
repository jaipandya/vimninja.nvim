-- Your keys: the Vim keys your config (LazyVim, a plugin, your own mappings) gave another job, read from
-- your config as it is, and a short round on the new ones worth practising: flash's jump, surround, comments.
--
-- Moving into a distribution, these are the keys that misfire on day one: `s` jumps instead of changing a character,
-- Ctrl-h moves to the window on the left. Nothing is changed: this only reads your mappings.

local maps = require('vimninja.maps')

local M = {}

--- Vim keys whose meaning a config commonly changes, with what they do in plain Vim.
M.KEYS = {
  { lhs = 's', vim = 'changes the character under the cursor (cl)' },
  { lhs = 'S', vim = 'changes the whole line (cc)' },
  { lhs = 'H', vim = 'cursor to the top of the window' },
  { lhs = 'L', vim = 'cursor to the bottom of the window' },
  { lhs = 'M', vim = 'cursor to the middle of the window' },
  { lhs = '<C-h>', vim = 'one character left' },
  { lhs = '<C-j>', vim = 'one line down' },
  { lhs = '<C-l>', vim = 'redraws the screen' },
  { lhs = '<C-s>', vim = 'nothing (or freezes some terminals)' },
  { lhs = '<Space>', vim = 'one character right' },
  { lhs = 'Q', vim = 'replays the last recorded macro' },
  { lhs = 'q', vim = 'starts recording a macro' },
  { lhs = 'x', vim = 'deletes the character under the cursor' },
  { lhs = 'K', vim = 'looks the word up in the manual' },
  { lhs = 'gs', vim = 'sleeps for a second' },
  { lhs = ',', vim = 'repeats the last f/t backwards' },
  { lhs = ';', vim = 'repeats the last f/t' },
}

--- The global mappings, read from a fresh buffer: a plugin window's own keys (Lazy's, a file tree's) don't count.
local function global_map(lhs)
  local buf = vim.api.nvim_create_buf(false, true)
  local ok, map = pcall(vim.api.nvim_buf_call, buf, function() return vim.fn.maparg(lhs, 'n', false, true) end)
  pcall(vim.api.nvim_buf_delete, buf, { force = true })
  return ok and type(map) == 'table' and not vim.tbl_isempty(map) and map or nil
end

local function describe(map)
  if map.desc and map.desc ~= '' then return map.desc end
  if type(map.rhs) == 'string' and map.rhs ~= '' then return map.rhs end
  return 'a function (no description)'
end

---@return { lhs: string, vim: string, now: string }[]
function M.changed()
  local out = {}
  for _, k in ipairs(M.KEYS) do
    local map = global_map(k.lhs)
    if map and not maps.keeps_meaning(map, k.lhs) then
      out[#out + 1] = { lhs = k.lhs, vim = k.vim, now = describe(map) }
    end
  end
  return out
end

-- ── the round: the new keys worth practising ─────────────────────────────────────────────────────────────────────

local SAMPLE = {
  'export function total(orders: Order[]) {',
  '  let sum = 0;',
  '  for (const order of orders) {',
  '    sum += order.price * order.quantity;',
  '  }',
  '  return sum;',
  '}',
}

--- The text after typing `keys` (with the user's mappings) on `lines` at `cursor`, in a hidden scratch window.
local function play_on(lines, cursor, keys, ft)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].filetype = ft
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  local win = vim.api.nvim_open_win(
    buf,
    false,
    { relative = 'editor', row = 0, col = 0, width = 60, height = #lines, hide = true, noautocmd = true }
  )
  local ok = pcall(vim.api.nvim_win_call, win, function()
    vim.api.nvim_win_set_cursor(win, { cursor[1] + 1, cursor[2] })
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), 'xm', false)
    vim.cmd('stopinsert')
  end)
  local got = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  pcall(vim.api.nvim_win_close, win, true)
  pcall(vim.api.nvim_buf_delete, buf, { force = true })
  return ok and got or nil
end

--- Goals for the keys this config has: flash's jump, surround (mini.surround, nvim-surround), comment toggling.
---@return vimninja.Goal[]
function M.goals()
  local goals = {}
  local s = global_map('s')
  if s and (s.desc or ''):lower():find('flash', 1, true) then
    goals[#goals + 1] = {
      kind = 'move',
      start = SAMPLE,
      cursor = { 0, 0 },
      target = SAMPLE,
      to = { 3, 17 },
      keys = 's + 2 letters + the label',
      par = 4,
      note = 'Flash: s, the first two letters of “price”, then the label that appears',
    }
  end
  -- surround: whichever the config has (LazyVim's mini.surround extra: gsa; mini.surround: sa; nvim-surround: ys)
  for _, sur in ipairs({
    { lhs = 'gsa', keys = 'gsaiw"' },
    { lhs = 'sa', keys = 'saiw"' },
    { lhs = 'ys', keys = 'ysiw"' },
  }) do
    if global_map(sur.lhs) then
      local target = play_on(SAMPLE, { 5, 9 }, sur.keys, 'typescript')
      if target and table.concat(target, '\n') ~= table.concat(SAMPLE, '\n') then
        goals[#goals + 1] = {
          kind = 'edit',
          start = SAMPLE,
          cursor = { 5, 9 },
          target = target,
          keys = sur.keys,
          par = #sur.keys - 1,
          note = 'Surround “sum” with quotes: ' .. sur.lhs .. ', the word (iw), then "',
        }
      end
      break
    end
  end
  -- comments: Neovim's own gc since 0.10 (or a plugin's)
  if global_map('gcc') or vim.fn.has('nvim-0.10') == 1 then
    local target = play_on(SAMPLE, { 1, 2 }, 'gcc', 'typescript')
    if target and table.concat(target, '\n') ~= table.concat(SAMPLE, '\n') then
      goals[#goals + 1] = {
        kind = 'edit',
        start = SAMPLE,
        cursor = { 1, 2 },
        target = target,
        keys = 'gcc',
        par = 3,
        note = 'Comment out this line: gcc',
      }
    end
  end
  for _, g in ipairs(goals) do
    g.lang = 'ts'
  end
  return goals
end

return M
