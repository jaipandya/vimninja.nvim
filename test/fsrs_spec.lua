local t = require('helpers')
local fsrs = require('vimninja.fsrs')

local here = vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2))
local ref = vim.json.decode(table.concat(vim.fn.readfile(here .. '/fsrs-ref.json'), '\n'))
local DAY, t0 = 86400000, 1.8e12

local function close(want, got, what)
  for k, v in pairs(want) do
    if math.abs(v - got[k]) > 1e-6 * math.max(1, math.abs(v)) then
      error(('%s.%s: want %s, got %s'):format(what, k, v, got[k]), 2)
    end
  end
end

t.it('the same schedule as the site (fsrs-ref.json holds the site’s numbers)', function()
  local a = fsrs.new_card(3, t0)
  local b = fsrs.review(a, 3, t0 + 5 * DAY)
  local c = fsrs.review(b, 1, t0 + 20 * DAY)
  local d = fsrs.review(c, 4, t0 + 21 * DAY)
  close(ref.a, a, 'a')
  close(ref.b, b, 'b')
  close(ref.c, c, 'c')
  close(ref.d, d, 'd')
end)

t.it('"add to my review": forgotten, and due now', function()
  local now = t0 + 30 * DAY
  local c = fsrs.again_now(fsrs.new_card(3, t0), now)
  t.eq(now, c.due)
  t.eq(now, c.last)
  t.eq(1, c.lapses)
  local fresh = fsrs.again_now(nil, now)
  t.eq(now, fresh.due)
  t.eq(1, fresh.reps)
end)
