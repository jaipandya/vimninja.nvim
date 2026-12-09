-- Connecting from Neovim. Without a site: what it says. With one (VIMNINJA_SITE=http://localhost:4321, the local site
-- running): the whole thing, as a learner does it: a code, approved on the site by a signed-in account, claimed;
-- a command added to the review; disconnecting revokes the token.
local t = require('helpers')
local account = require('vimninja.account')
local net = require('vimninja.net')

local function fresh()
  account._reset()
  os.remove(account.path())
end

t.it('not connected: no account, and "add to my review" says how to connect', function()
  fresh()
  t.eq(nil, account.get())
  local said
  account.add_to_review({ 'A' }, function(ok, msg) said = { ok, msg } end)
  t.eq(false, said[1])
  t.truthy(said[2]:find(':VimNinja connect', 1, true))
end)

t.it('a broken account file reads as not connected', function()
  fresh()
  vim.fn.mkdir(vim.fs.dirname(account.path()), 'p')
  vim.fn.writefile({ '{ nope' }, account.path())
  t.eq(nil, account.get())
end)

local site = vim.env.VIMNINJA_SITE
local up = false
-- only a site on this computer: the check signs up a throwaway account
local here_only = site
  and (
    site:match('^https?://localhost[:/]')
    or site:match('^https?://127%.0%.0%.1[:/]')
    or site:match('^https?://%[::1%]')
  )
if here_only and net.has_curl() then
  up = vim.system({ 'curl', '-s', '-o', '/dev/null', '-w', '%{http_code}', '--max-time', '5', site }):wait().stdout
    == '200'
end
if not up then
  io.stdout:write('  (no site at VIMNINJA_SITE: connecting end to end is not checked)\n')
  return
end

local jar = vim.fn.tempname()
local function curl(args)
  local r = vim
    .system(
      vim.list_extend({
        'curl',
        '-s',
        '-b',
        jar,
        '-c',
        jar,
        '-H',
        'origin: ' .. site,
        '-H',
        'content-type: application/json',
        '-w',
        '\n%{http_code}',
      }, args),
      { text = true }
    )
    :wait()
  local body, code = (r.stdout or ''):match('^(.*)\n(%d+)$')
  return tonumber(code), body
end

t.it('connect end to end: code, approval on the site, claim; the token kept for the user only', function()
  fresh()
  vim.env.VIMNINJA_NO_OPEN = '1'
  local email = ('nvim-%d@example.com'):format(os.time() * 1000 + math.random(999))
  local code = curl({
    '-X',
    'POST',
    site .. '/api/auth/sign-up/email',
    '--data',
    vim.json.encode({ email = email, password = 'burrito-nvim-42', name = 'Neovim Tester' }),
  })
  t.eq(200, code, 'sign up')
  -- a password account signs in from the link that confirms its address: the local site's outbox has it
  local _, kept = curl({ site .. '/api/dev/outbox?to=' .. email })
  local link
  for _, m in ipairs(vim.json.decode(kept)) do
    if m.kind == 'verify' then link = m.url end
  end
  t.truthy(link, 'a confirm link')
  t.eq(302, (curl({ link })), 'confirm')
  local c = account.connect(function() end)
  vim.wait(10000, function() return c.state ~= 'starting' end)
  t.eq('waiting', c.state, c.message)
  t.truthy(c.code and c.code:match('^%w%w%w%w%-%w%w%w%w$'), 'a code')
  t.truthy(account.last_opened and account.last_opened:find('/connect?code=' .. c.code, 1, true), 'the approval page')
  local approved = curl({ '-X', 'POST', site .. '/api/ext/approve', '--data', vim.json.encode({ code = c.code }) })
  t.eq(200, approved, 'approve')
  vim.wait(20000, function() return c.state ~= 'waiting' end, 200)
  t.eq('done', c.state, c.message)
  local a = account.get()
  t.eq('Neovim Tester', a and a.name)
  t.eq(tonumber('600', 8), bit.band(vim.uv.fs_stat(account.path()).mode, tonumber('777', 8)))
end)

t.it('add to my review: the command is due now in the account', function()
  -- (connected by the test before)
  local a = account.get()
  t.truthy(a, 'connected')
  local done
  account.add_to_review({ 'A' }, function(ok, msg) done = { ok, msg } end)
  vim.wait(15000, function() return done ~= nil end, 100)
  t.eq(true, done[1], done[2])
  t.truthy(done[2]:find('A is in your daily review', 1, true))
  local status, body
  net.post('sync', {}, a.token, function(s, d)
    status, body = s, d
  end)
  vim.wait(10000, function() return status ~= nil end, 100)
  t.eq(200, status)
  local card = body.mastery.cards['A']
  t.truthy(card, 'a card for A')
  t.truthy(card.due <= os.time() * 1000 + 1000, 'due now')
end)

t.it('disconnect: forgotten here, and the token stops working on the site', function()
  local a = account.get()
  local token = a.token
  local finished = false
  account.disconnect(function() finished = true end)
  t.eq(nil, account.get())
  vim.wait(10000, function() return finished end, 100)
  local status
  net.post('sync', {}, token, function(s) status = s end)
  vim.wait(10000, function() return status ~= nil end, 100)
  t.eq(401, status)
  os.remove(jar)
end)
