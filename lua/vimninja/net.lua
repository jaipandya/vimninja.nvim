-- Requests to vimninja.com's API, made only after the user connects (or asks to): curl, run without blocking Neovim.
-- The API knows this client by its header (`x-vimninja-client: neovim`; no Origin, like any program).

local M = {}

--- Where the API is: vimninja.com, or a local site for tests (VIMNINJA_SITE=http://localhost:4321).
function M.site()
  local s = vim.env.VIMNINJA_SITE
  return (s and s ~= '') and s:gsub('/+$', '') or 'https://www.vimninja.com'
end

function M.has_curl() return vim.fn.executable('curl') == 1 end

---@param path string        e.g. 'start' (under /api/ext/v1/)
---@param body table
---@param token string|nil
---@param cb fun(status: integer, data: table|nil)   status 0: no answer (offline, curl missing)
function M.post(path, body, token, cb)
  local done = vim.schedule_wrap(cb)
  if not M.has_curl() then return done(0, nil) end
  local args = {
    'curl',
    '-sS',
    '--max-time',
    '20',
    '-X',
    'POST',
    '-H',
    'content-type: application/json',
    '-H',
    'x-vimninja-client: neovim',
    -- this build's reminder follows the device rule (init.lua M.remind)
    '-H',
    'x-vimninja-remind: 1',
    '--data-binary',
    '@-',
    '-w',
    '\n%{http_code}',
    M.site() .. '/api/ext/v1/' .. path,
  }
  if token then
    table.insert(args, 3, '-H')
    table.insert(args, 4, 'authorization: Bearer ' .. token)
  end
  local ok, err = pcall(vim.system, args, { stdin = vim.json.encode(body), text = true }, function(r)
    if r.code ~= 0 then return done(0, nil) end
    local out = r.stdout or ''
    local text, code = out:match('^(.*)\n(%d+)%s*$')
    local status = tonumber(code) or 0
    local okj, data = pcall(vim.json.decode, text or '', { luanil = { object = true, array = true } })
    done(status, okj and type(data) == 'table' and data or nil)
  end)
  if not ok then done(0, nil) end
  return err
end

return M
