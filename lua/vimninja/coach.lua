-- Watches the keys (vim.on_key, never a mapping: nothing the user presses is ever changed or swallowed), waits for a
-- pause, finds habits, counts them, and now and then shows one tip.
--
-- When a tip may show: the habit's rule is on, the user hasn't said "got it" to it, it wasn't shown today, the last
-- tip was at least `interval` seconds ago, and at least one of its suggestions works in the user's config.

local keys = require('vimninja.keys')
local store = require('vimninja.store')
local tips = require('vimninja.tips')
local config = require('vimninja.config')

local M = {}

M.ns = vim.api.nvim_create_namespace('vimninja')
M.watching = false
M.paused = false
M.errors = 0
M.last_error = nil ---@type string|nil

local idle = nil ---@type uv.uv_timer_t|nil
local group = nil ---@type integer|nil

--- Is a buffer one where the user edits text? File trees, pickers, help and terminals aren't.
local function editing_buffer()
  -- (inside VS Code, VSCode Neovim gives every file's buffer buftype=acwrite: those are files being edited too)
  local bt = vim.bo.buftype
  return (bt == '' or (bt == 'acwrite' and vim.g.vscode ~= nil)) and vim.bo.modifiable
end

local taken = require('vimninja.maps').taken

--- The suggestions that work in this config, joined for display; nil when none does.
---@param def vimninja.TipDef
---@param m table
---@return string|nil
function M.try_text(def, m)
  local out = {}
  for _, alt in ipairs(def.try(m)) do
    local ok = true
    for seq in alt[2]:gmatch('%S+') do
      if taken(seq) or (#seq > 1 and taken(seq:sub(1, 1))) then ok = false end
    end
    if ok then out[#out + 1] = alt[1] end
  end
  if #out == 0 then return nil end
  return table.concat(out, '  or  ')
end

--- The headline for a habit: "j × 8", or what it was.
function M.title(def, m)
  if m.count and m.key then return ('%s × %d'):format(m.key, m.count) end
  if m.count and def.id == 'mash-x' then return ('x × %d'):format(m.count) end
  if m.count and def.id == 'dd-again' then return ('dd × %d'):format(m.count) end
  return def.habit
end

--- hardtime.nvim is running: it hints at (or blocks) some habits itself, and two hints for one habit is noise.
function M.hardtime_active()
  local ht = package.loaded['hardtime']
  return type(ht) == 'table' and ht.is_plugin_enabled == true
end

--- Does another coach running in this Neovim hint at this habit itself? Some habits only in some forms (the match
--- says so).
---@param def vimninja.TipDef
---@param m table
function M.defers(def, m)
  if m.defer ~= nil then return m.defer == true end
  return def.defer == true
end

local function rule_on(id)
  local r = config.options.rules
  if r and r[id] == false then return false end
  return not store.tip(id).off
end

--- Count every habit found; return the one tip worth showing now, if any.
---@param found vimninja.Match[]
---@return { def: vimninja.TipDef, try: string, title: string }|nil
function M.consider(found, now)
  store.refresh() -- another Neovim may have shown a tip or heard "got it" since
  local today = store.today(now)
  local best = nil
  for _, f in ipairs(found) do
    local def = tips.by_id[f.id]
    if def and rule_on(f.id) then
      local try = M.try_text(def, f.m)
      if try then
        store.count(f.id)
        local st = store.tip(f.id)
        st.try = try
        if not st.got_it and st.shown ~= today and not (M.defers(def, f.m) and M.hardtime_active()) then
          best = { def = def, try = try, title = M.title(def, f.m), e = f.e }
        end
      end
    end
  end
  if not best then return nil end
  if now - (store.data.last_tip_at or 0) < config.options.interval then return nil end
  return best
end

--- A tip found while the user was typing text or a command waits until they are back in Normal mode.
M.pending = nil ---@type { def: vimninja.TipDef, try: string, title: string }|nil

--- The current mode (a function so tests can stand in for Insert mode: a headless script can't stay in it).
M.mode = function() return vim.api.nvim_get_mode().mode end

local function normal_mode() return M.mode() == 'n' end

local function show(pick)
  local now = os.time()
  local st = store.tip(pick.def.id)
  st.shown = store.today(now)
  store.data.last_tip_at = now
  store.data.last = { id = pick.def.id, try = pick.try, title = pick.title, at = now }
  local first = not store.data.welcomed
  store.data.welcomed = true
  store.save_soon()
  require('vimninja.ui').hint(pick.def, pick.title, pick.try, first)
end

function M.analyse()
  if M.paused or not M.watching then return end
  local found = keys.take()
  if #found == 0 then return end
  local pick = M.consider(found, os.time())
  if not pick then return end
  if normal_mode() then
    M.pending = nil
    show(pick)
  else
    M.pending = pick
  end
end

--- Back in Normal mode: the tip that waited shows after a pause, if it still may.
function M.show_pending()
  local pick = M.pending
  if not pick or M.paused or not normal_mode() then return end
  M.pending = nil
  store.refresh()
  local st = store.tip(pick.def.id)
  if st.got_it or st.off or st.shown == store.today() then return end
  if os.time() - (store.data.last_tip_at or 0) < config.options.interval then return end
  show(pick)
end

local function fail(err)
  M.errors = M.errors + 1
  M.last_error = tostring(err)
  if M.errors >= 5 then
    M.stop()
    vim.schedule(
      function()
        vim.notify(
          'VimNinja stopped watching after an error: ' .. M.last_error .. '\nRun :checkhealth vimninja',
          vim.log.levels.WARN,
          { title = 'VimNinja' }
        )
      end
    )
  end
end

local active_checked = -math.huge -- when (vim.uv.now()) today was last marked as a day you edited

local function on_key(key, typed)
  if M.paused or typed == nil or typed == '' then return end
  if vim.fn.reg_executing() ~= '' then return end
  if not editing_buffer() then return end
  local now_ms = vim.uv.now()
  if now_ms - active_checked > 60000 then
    active_checked = now_ms
    pcall(store.mark_active)
  end
  local ok, res = pcall(keys.feed, key, typed, vim.api.nvim_get_mode().mode, vim.uv.now())
  if not ok then return fail(res) end
  -- every key restarts the wait (not only keys that changed the string): look only once the user pauses
  if idle then
    idle:stop()
    idle:start(config.options.pause_ms, 0, function()
      vim.schedule(function()
        local ok2, err = pcall(M.analyse)
        if not ok2 then fail(err) end
      end)
    end)
  end
end

function M.start()
  if M.watching then return end
  store.load()
  idle = assert(vim.uv.new_timer())
  vim.on_key(on_key, M.ns)
  group = vim.api.nvim_create_augroup('vimninja', { clear = true })
  vim.api.nvim_create_autocmd('ModeChanged', {
    group = group,
    pattern = '[iR]*:[^iR]*',
    callback = function() keys.left_insert() end,
  })
  vim.api.nvim_create_autocmd('ModeChanged', {
    group = group,
    pattern = '*:n',
    callback = function()
      if M.pending then
        vim.defer_fn(function()
          local ok, err = pcall(M.show_pending)
          if not ok then fail(err) end
        end, config.options.pause_ms)
      end
    end,
  })
  vim.api.nvim_create_autocmd('BufEnter', {
    group = group,
    callback = function()
      keys.reset()
      require('vimninja.maps').forget()
    end,
  })
  -- a key the config gave another job (flash's s) may read the keys after it; they end when the cursor lands
  vim.api.nvim_create_autocmd(
    { 'CursorMoved', 'CursorMovedI', 'ModeChanged' },
    { group = group, callback = function() keys.unblock() end }
  )
  vim.api.nvim_create_autocmd('VimLeavePre', { group = group, callback = function() store.save() end })
  M.watching = true
end

function M.stop()
  if not M.watching then return end
  vim.on_key(nil, M.ns)
  if idle then
    idle:stop()
    idle:close()
    idle = nil
  end
  if group then pcall(vim.api.nvim_del_augroup_by_id, group) end
  group = nil
  keys.reset()
  store.save()
  M.watching = false
end

function M.pause()
  M.paused = true
  keys.reset()
end

function M.resume() M.paused = false end

return M
