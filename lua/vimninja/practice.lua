-- What you can practise in Neovim from the course's pack (pack.lua), played by play.lua:
--
--   :VimNinja today      the Daily 5: five goals on the commands that are fading, scheduled as the site schedules them
--   :VimNinja practice   a drill of your choice: five goals on real code, a different set each day
--   :VimNinja learn      a free lesson's exercises, goal by goal
--   :VimNinja golf       today's golf hole, the same one as on vimninja.com
--
-- Results stay on this computer (the state file); connected, the Daily 5's cards go to your account too, so the site
-- and the extension schedule the same reviews.

local pack = require('vimninja.pack')
local play = require('vimninja.play')
local store = require('vimninja.store')
local fsrs = require('vimninja.fsrs')

local M = {}

local FIRST_ROUND = { 'words', 'find', 'insert' }
local DAY_MS = 86400000

local function notify(msg, level) vim.notify(msg, level or vim.log.levels.INFO, { title = 'VimNinja' }) end

local function practice()
  store.data.practice = store.data.practice or { cards = {}, lessons = {}, golf = {} }
  return store.data.practice
end

local function loaded()
  local d, err = pack.get()
  if not d then notify(err, vim.log.levels.WARN) end
  return d
end

-- ── the plan (chosen as vimninja.com chooses it) ────────────────────────────────────────

--- Today's commands: those due, most overdue first; topped up with the ones held least well.
function M.plan(now_ms)
  local d = pack.get()
  if not d then return { drills = {}, commands = {}, reason = 'new' } end
  local cards = practice().cards
  local eligible = {}
  for _, x in ipairs(d.drills) do
    for _, c in ipairs(x.commands) do
      eligible[c] = true
    end
  end
  local due, rest = {}, {}
  for c, card in pairs(cards) do
    if eligible[c] and type(card) == 'table' then
      if (card.due or 0) <= now_ms then
        due[#due + 1] = { c, card.due or 0 }
      else
        rest[#rest + 1] = { c, fsrs.retrievability(card.stability or 1, (now_ms - (card.last or now_ms)) / DAY_MS) }
      end
    end
  end
  table.sort(due, function(a, b) return a[2] < b[2] end)
  table.sort(rest, function(a, b) return a[2] < b[2] end)
  local commands = {}
  for _, x in ipairs(due) do
    if #commands < 5 then commands[#commands + 1] = x[1] end
  end
  local reason = #commands > 0 and 'due' or (next(cards) and 'weakest' or 'new')
  for _, x in ipairs(rest) do
    if #commands < 5 then commands[#commands + 1] = x[1] end
  end
  if reason == 'new' then return { drills = FIRST_ROUND, commands = {}, reason = 'new' } end
  -- the fewest drills that cover the most of today's commands (three at most)
  local left = {}
  for _, c in ipairs(commands) do
    left[c] = true
  end
  local picked = {}
  while next(left) and #picked < 3 do
    local best, bestn = nil, 0
    for _, x in ipairs(d.drills) do
      if not vim.tbl_contains(picked, x.id) then
        local n = 0
        for _, c in ipairs(x.commands) do
          if left[c] then n = n + 1 end
        end
        if n > bestn then
          best, bestn = x, n
        end
      end
    end
    if not best then break end
    picked[#picked + 1] = best.id
    for _, c in ipairs(best.commands) do
      left[c] = nil
    end
  end
  return { drills = #picked > 0 and picked or FIRST_ROUND, commands = commands, reason = reason }
end

--- What's due today, for the home screen and the statusline.
function M.due_count(now_ms)
  local n = 0
  for _, card in pairs(practice().cards) do
    if type(card) == 'table' and (card.due or 0) <= now_ms then n = n + 1 end
  end
  return n
end

function M.done_today() return practice().daily == store.today() end

--- The last practice this plugin knows (ms): the latest card review. nil before any.
function M.last_ms()
  local last
  for _, card in pairs(practice().cards) do
    if type(card.last) == 'number' and (not last or card.last > last) then last = card.last end
  end
  return last
end

--- Grade each drill's commands by how the round went (the site's rule: at par is good, near it hard, far off again).
local function grade(results)
  local per = {}
  for _, r in ipairs(results) do
    local id = r.goal.drill
    if id then
      per[id] = per[id] or { stars = 0, n = 0 }
      per[id].stars = per[id].stars + (r.skipped and 0 or r.stars)
      per[id].n = per[id].n + 1
    end
  end
  local now = os.time() * 1000
  local changed = {}
  local cards = practice().cards
  for id, p in pairs(per) do
    local avg = p.stars / p.n
    local g = avg >= 2.75 and 3 or avg >= 1.75 and 2 or 1
    local x = pack.drill(id)
    for _, c in ipairs(x and x.commands or {}) do
      cards[c] = fsrs.review(cards[c], g, now)
      changed[c] = cards[c]
    end
  end
  return changed
end

-- ── the result card ──────────────────────────────────────────────────────────────────────────────────────────────

local function n_keys(n) return n == 1 and '1 key' or (n .. ' keys') end

local function result_card(title, results, opts)
  local ui = require('vimninja.ui')
  local played, stars, keys, par = 0, 0, 0, 0
  for _, r in ipairs(results) do
    if not r.skipped then
      played = played + 1
      stars = stars + r.stars
      keys = keys + r.keys
      par = par + r.goal.par
    end
  end
  local lines = {
    { { '' } },
    {
      { ' ' .. ui.ICON .. ' ', 'VimNinjaIcon' },
      { title, 'VimNinjaTitle' },
      {
        played > 0 and ('   %d of %d done · %s, par %d'):format(played, #results, n_keys(keys), par)
          or '   nothing done',
        'VimNinjaMuted',
      },
    },
    { { '' } },
  }
  for i, r in ipairs(results) do
    local row = { { (' %2d  '):format(i), 'VimNinjaMuted' } }
    if r.skipped then
      vim.list_extend(
        row,
        { { 'skipped', 'VimNinjaMuted' }, { '    the route: ', 'VimNinjaMuted' }, { r.goal.keys, 'VimNinjaKeys' } }
      )
    else
      vim.list_extend(row, {
        {
          ('%s%s'):format(string.rep('★', r.stars), string.rep('☆', 3 - r.stars)),
          r.stars == 3 and 'VimNinjaOk' or 'VimNinjaCount',
        },
        { ('  %s, par %d'):format(n_keys(r.keys), r.goal.par) },
      })
      -- over par: the route the course takes
      if r.keys > r.goal.par then
        vim.list_extend(row, { { '    the route: ', 'VimNinjaMuted' }, { r.goal.keys, 'VimNinjaKeys' } })
      end
    end
    lines[#lines + 1] = row
  end
  lines[#lines + 1] = { { '' } }
  if opts.footer then
    vim.list_extend(lines, ui.para(opts.footer))
    lines[#lines + 1] = { { '' } }
  end
  local keys_ = {}
  if opts.again then keys_[#keys_ + 1] = { 'a', 'again' } end
  if opts.next then keys_[#keys_ + 1] = { 'n', opts.next_label or 'next' } end
  if opts.lesson then keys_[#keys_ + 1] = { 'o', 'the lesson on vimninja.com' } end
  keys_[#keys_ + 1] = { 'q', 'close' }
  lines[#lines + 1] = ui.keyhelp(keys_)
  ui.panel(function() return lines end, {
    a = opts.again,
    n = opts.next,
    o = opts.lesson and function() ui.open_url(opts.lesson, 'result') end or nil,
  })
end

M.card = result_card

-- ── the four ways in ─────────────────────────────────────────────────────────────────────────────────────────────

function M.today()
  if not loaded() then return end
  local now = os.time() * 1000
  local plan = M.plan(now)
  local goals = pack.drill_goals(plan.drills, 5, os.time())
  local title = plan.reason == 'new' and 'Five goals to start'
    or plan.reason == 'due' and 'Today’s review'
    or 'Five goals on what’s fading'
  play.start({
    title = title,
    goals = goals,
    on_done = function(results, round)
      local changed = grade(results)
      -- done for today: the round played to its end (a goal or two skipped is fine), not stopped halfway
      local any = false
      for _, r in ipairs(results) do
        any = any or not r.skipped
      end
      if any and #results == #round.goals then practice().daily = store.today() end
      store.save()
      local footer = 'Each command comes back just as you’d start to forget it.'
      local account = require('vimninja.account')
      if account.get() and next(changed) then
        footer = footer .. ' Your review on vimninja.com has these results too.'
        account.push_cards(changed, function() end)
      end
      result_card(title, results, { footer = footer, again = function() M.today() end })
    end,
  })
end

function M.drill(id)
  if not loaded() then return end
  local x = pack.drill(id)
  if not x then return notify('VimNinja: no drill called ' .. tostring(id) .. '.', vim.log.levels.WARN) end
  play.start({
    title = x.label,
    goals = pack.drill_goals({ id }, 5, os.time() + math.random(0, 999) * 86400),
    on_done = function(results)
      local changed = grade(results)
      store.save()
      local account = require('vimninja.account')
      if account.get() and next(changed) then account.push_cards(changed, function() end) end
      result_card(x.label, results, {
        again = function() M.drill(id) end,
        next = function() M.practice() end,
        next_label = 'another drill',
        lesson = '/learn/' .. x.lesson,
      })
    end,
  })
end

function M.practice()
  local d = loaded()
  if not d then return end
  vim.ui.select(d.drills, {
    prompt = 'VimNinja: practise',
    format_item = function(x) return ('%-22s %s'):format(x.label, x.keys) end,
  }, function(x)
    if x then M.drill(x.id) end
  end)
end

local PART = 8

--- A lesson's parts: its goals eight at a time, so a sitting stays a few minutes.
local function parts(l) return math.max(1, math.ceil(#l.goals / PART)) end

--- Play a lesson from where you left off (the next part), or from its first part once it's done.
function M.lesson(slug, from)
  if not loaded() then return end
  local l = pack.lesson(slug)
  if not l then return notify('VimNinja: that lesson isn’t in Neovim’s pack.', vim.log.levels.WARN) end
  local p = practice().lessons[slug] or {}
  from = from or ((not p.done and p.next and p.next <= #l.goals) and p.next or 1)
  local goals = {}
  for k = from, math.min(#l.goals, from + PART - 1) do
    goals[#goals + 1] = l.goals[k]
  end
  local part, total = math.floor((from - 1) / PART) + 1, parts(l)
  local title = total > 1 and ('%s · part %d of %d'):format(l.title, part, total) or l.title
  play.start({
    title = title,
    goals = goals,
    on_done = function(results)
      local done, stars = 0, 0
      for _, r in ipairs(results) do
        if not r.skipped then
          done = done + 1
          stars = stars + r.stars
        end
      end
      local q = practice().lessons[slug] or {}
      local reached = from + #results
      if reached > #l.goals then
        q.done, q.next = true, nil
      elseif #results > 0 then
        q.next = math.max(q.next or 1, reached)
      end
      if done > 0 then q.stars = math.max(q.stars or 0, math.floor(stars / done + 0.5)) end
      practice().lessons[slug] = q
      store.save()
      local d = pack.get()
      local nxt
      for i, x in ipairs(d.lessons) do
        if x.slug == slug then nxt = d.lessons[i + 1] end
      end
      local more = reached <= #l.goals
      result_card(title, results, {
        footer = more
            and ('Next time this lesson goes on from part ' .. (math.floor((reached - 1) / PART) + 1) .. '. Its pictures and demos are on vimninja.com (o).')
          or 'Lesson done. Its pictures and demos are on vimninja.com (o).',
        again = function() M.lesson(slug, from) end,
        next = more and function() M.lesson(slug, reached) end or (nxt and function() M.lesson(nxt.slug) end) or nil,
        next_label = more and 'next part' or (nxt and ('next lesson: ' .. nxt.title)) or nil,
        lesson = '/learn/' .. slug,
      })
    end,
  })
end

--- The lesson to go on with (the first free lesson not done, and its part) and how many are done, for the home
--- screen. nil when the pack isn't there.
---@return { title: string, part: integer, parts: integer, done: integer, total: integer }|nil
function M.next_lesson()
  local d = pack.get()
  if not d then return nil end
  local p = practice().lessons
  local done, first = 0, nil
  for _, x in ipairs(d.lessons) do
    local q = p[x.slug] or {}
    if q.done then
      done = done + 1
    elseif not first then
      first = { title = x.title, part = q.next and (math.floor((q.next - 1) / PART) + 1) or 1, parts = parts(x) }
    end
  end
  return {
    title = first and first.title or '',
    part = first and first.part or 0,
    parts = first and first.parts or 0,
    done = done,
    total = #d.lessons,
  }
end

function M.learn()
  local d = loaded()
  if not d then return end
  local p = practice().lessons
  vim.ui.select(d.lessons, {
    prompt = 'VimNinja: the free lessons',
    format_item = function(x)
      local q = p[x.slug] or {}
      local total = parts(x)
      local state = q.done and '✓ done'
        or q.next and ('part %d of %d'):format(math.floor((q.next - 1) / PART) + 1, total)
        or (total == 1 and '1 part' or (total .. ' parts'))
      return ('%-12s %-34s %s'):format(x.track, x.title, state)
    end,
  }, function(x)
    if x then M.lesson(x.slug) end
  end)
end

function M.golf()
  if not loaded() then return end
  local hole, number, missing = pack.golf_today()
  if not hole then
    return notify(
      missing and ('Today’s hole (#' .. number .. ') plays differently in Neovim: play it on vimninja.com/golf.')
        or 'VimNinja: no golf hole today.'
    )
  end
  local key = store.today() .. ':' .. hole.id
  local best = practice().golf[key]
  local goal = vim.deepcopy(hole.goal)
  goal.note = hole.prompt
  play.start({
    title = ('Golf #%d · %s'):format(number, hole.title),
    goals = { goal },
    golf = true,
    on_done = function(results)
      local r = results[1]
      local footer = hole.prompt
      if r and not r.skipped then
        if not best or r.keys < best then practice().golf[key] = r.keys end
        footer = footer .. (best and (' Your best today: ' .. math.min(best, r.keys) .. ' keys.') or '')
        store.save()
      end
      result_card(
        ('Golf #%d · %s'):format(number, hole.title),
        results,
        { footer = footer, again = function() M.golf() end }
      )
    end,
  })
end

return M
