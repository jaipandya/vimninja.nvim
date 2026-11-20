local M = {}

---@class vimninja.Options
M.defaults = {
  --- Watch how you edit and suggest a faster way now and then.
  coach = true,
  --- Seconds between two tips, at the least. A tip is also shown at most once a day.
  interval = 10 * 60,
  --- How a tip shows: 'auto' (your notification plugin when you have one, else a small window at the bottom right),
  --- 'float', or 'notify' (vim.notify).
  ui = 'auto',
  --- How long the small window stays, in ms.
  hint_ms = 8000,
  --- How long you pause before VimNinja looks at what you just did, in ms.
  pause_ms = 600,
  --- Turn single habits off: rules = { arrows = false }. Ids: :help vimninja-habits
  rules = {},
  --- When Neovim starts, a notice (once a day at most) if today's review is waiting. Off unless you turn it on.
  remind = false,
}

---@type vimninja.Options
M.options = vim.deepcopy(M.defaults)

---@param opts? table
function M.set(opts)
  M.options = vim.tbl_deep_extend('force', vim.deepcopy(M.defaults), opts or {})
  local o = M.options
  if type(o.interval) ~= 'number' or o.interval < 0 then o.interval = M.defaults.interval end
  if type(o.hint_ms) ~= 'number' or o.hint_ms < 1000 then o.hint_ms = M.defaults.hint_ms end
  if type(o.pause_ms) ~= 'number' or o.pause_ms < 100 then o.pause_ms = M.defaults.pause_ms end
  if o.ui ~= 'auto' and o.ui ~= 'float' and o.ui ~= 'notify' then o.ui = 'auto' end
end

return M
