-- The course's memory schedule (as on vimninja.com), for the one thing Neovim does with it: put a command back in the
-- learner's review. Kept in step with the site by test/fsrs_spec.lua (same numbers on the same inputs).

local M = {}

local DAY = 86400000
local RETENTION = 0.9
local S0 = { [1] = 0.4, [2] = 1.2, [3] = 3, [4] = 8 }

local function clamp(x, lo, hi) return math.min(hi, math.max(lo, x)) end
local function d0(g) return clamp(5.5 - (g - 3) * 1.5, 1, 10) end
local function interval(s) return 9 * s * (1 / RETENTION - 1) end

function M.retrievability(stability, days) return (1 + days / (9 * stability)) ^ -1 end

---@class vimninja.Card
---@field stability number
---@field difficulty number
---@field due number   ms
---@field last number  ms
---@field lapses integer
---@field reps integer

---@param g 1|2|3|4
---@param now number ms
---@return vimninja.Card
function M.new_card(g, now)
  local s = S0[g]
  return {
    stability = s,
    difficulty = d0(g),
    due = now + interval(s) * DAY,
    last = now,
    lapses = g == 1 and 1 or 0,
    reps = 1,
  }
end

---@param card vimninja.Card|nil
---@param g 1|2|3|4
---@param now number ms
---@return vimninja.Card
function M.review(card, g, now)
  if not card then return M.new_card(g, now) end
  local days = math.max(0, (now - card.last) / DAY)
  local r = M.retrievability(card.stability, days)
  local d = card.difficulty
  local s
  if g == 1 then
    s = math.min(card.stability, 2 * d ^ -0.2 * ((card.stability + 1) ^ 0.3 - 1) * math.exp(1.5 * (1 - r)))
  else
    local growth = math.exp(1.5)
      * (11 - d)
      * card.stability ^ -0.12
      * (math.exp(1 - r) - 1)
      * (g == 2 and 0.6 or 1)
      * (g == 4 and 1.3 or 1)
    s = card.stability * (1 + growth)
  end
  s = clamp(s, 0.1, 3650)
  local difficulty = clamp(0.9 * (d - 0.8 * (g - 3)) + 0.1 * d0(4), 1, 10)
  return {
    stability = s,
    difficulty = difficulty,
    due = now + interval(s) * DAY,
    last = now,
    lapses = card.lapses + (g == 1 and 1 or 0),
    reps = card.reps + 1,
  }
end

--- "Put it back in my review": reviewed as forgotten, and due now (not in a few hours), since the learner asked.
function M.again_now(card, now)
  local c = M.review(card, 1, now)
  c.due = now
  return c
end

return M
