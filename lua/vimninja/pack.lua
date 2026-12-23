-- The course's free content for Neovim (data/pack.json, built from the course on vimninja.com): lessons' exercises,
-- drill goals and golf holes, each proven to end on its target in real Neovim.

local M = {}

local data = nil

local function has_pack(dir) return vim.uv.fs_stat(vim.fs.joinpath(dir, 'data', 'pack.json')) ~= nil end

local function root()
  local src = debug.getinfo(1, 'S').source:sub(2)
  -- lua/vimninja/pack.lua -> the plugin's folder
  local dir = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(src)))
  if has_pack(dir) then return dir end
  -- Installed as a rock (rocks.nvim, Lux, LuaRocks): the Lua files sit in a tree of their own, the rest of the plugin
  -- (plugin/, doc/, data/) in a folder on 'runtimepath'.
  for _, f in ipairs(vim.api.nvim_get_runtime_file('plugin/vimninja.lua', true)) do
    local d = vim.fs.dirname(vim.fs.dirname(f))
    if has_pack(d) then return d end
  end
  return dir
end

---@class vimninja.Goal
---@field kind 'move'|'edit'
---@field start string[]
---@field cursor integer[]   {line, col}, 0-based
---@field target string[]
---@field to? integer[]
---@field prelude? string
---@field keys string
---@field par integer
---@field note? string
---@field lang? string

---@return table|nil, string|nil
function M.get()
  if data then return data end
  local path = vim.fs.joinpath(root(), 'data', 'pack.json')
  local f = io.open(path, 'r')
  if not f then return nil, 'VimNinja’s practice pack is missing (' .. path .. ').' end
  local ok, d = pcall(vim.json.decode, f:read('*a'), { luanil = { object = true, array = true } })
  f:close()
  if not ok or type(d) ~= 'table' or d.v ~= 1 then
    return nil, 'VimNinja’s practice pack can’t be read. Reinstall the plugin.'
  end
  data = d
  return data
end

--- Today's number, counted from a day (UTC midnight, ms), as the site counts golf days.
function M.day_number(launch_ms, now) return math.floor(((now or os.time()) * 1000 - launch_ms) / 86400000) end

--- The site's hole of the day: the same one on vimninja.com, the same number. The holes come in seasons: from its first
--- UTC midnight, a season's holes come round one a day, in its order.
---@return table|nil hole, integer number, boolean missing  (missing: today's hole plays differently in Neovim)
function M.golf_today(now)
  local d = M.get()
  if not d then return nil, 0, false end
  local ms = (now or os.time()) * 1000
  local day = M.day_number(d.golfLaunch, now)
  local season = d.golfSeasons[1]
  for _, s in ipairs(d.golfSeasons) do
    if ms >= s.from then season = s end
  end
  local count = #season.holes
  local id = season.holes[math.floor((ms - season.from) / 86400000) % count + 1]
  for _, h in ipairs(d.golf) do
    if h.id == id then return h, day + 1, false end
  end
  return nil, day + 1, true
end

function M.drill(id)
  for _, x in ipairs((M.get() or {}).drills or {}) do
    if x.id == id then return x end
  end
end

function M.lesson(slug)
  for _, x in ipairs((M.get() or {}).lessons or {}) do
    if x.slug == slug then return x end
  end
end

--- `n` goals from drills, a different set each day (rotating through each drill's goals), spread across the drills.
---@param ids string[]
function M.drill_goals(ids, n, now)
  local d = M.get()
  if not d then return {} end
  local day = M.day_number(0, now)
  local lists = {}
  for _, id in ipairs(ids) do
    local x = M.drill(id)
    if x and #x.goals > 0 then lists[#lists + 1] = x end
  end
  local out = {}
  local i = 0
  while #out < n and #lists > 0 and i < n * 4 do
    local x = lists[(i % #lists) + 1]
    local k = ((day * n + math.floor(i / #lists)) % #x.goals) + 1
    local g = vim.deepcopy(x.goals[k])
    g.drill = x.id
    out[#out + 1] = g
    i = i + 1
  end
  return out
end

-- tests
function M._set(d) data = d end

return M
