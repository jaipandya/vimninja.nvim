# Changelog

All notable changes to VimNinja for Neovim. Versions follow [SemVer](https://semver.org).

## 1.3.0 (2026-12-23)

- `:VimNinja golf` has 15 new holes, 75 in all. Each new one can be played several ways: a macro, a block, `:s`.
- Par is tighter on 27 of the old holes: it's now the shortest solution we know in plain Vim, checked in Neovim. A
  score that was under par may be at par, or over it.
- From 26 December (UTC), the day's hole is always one with a par of five keys or more, so there's room to golf. It's
  still the same hole as on vimninja.com. An older version of the plugin shows a different one from that day.

## 1.2.0 (2026-12-09)

- Eleven new habits, each with a free page that teaches the faster way: `y$` (`Y`), `j` then `O` (`o`), `A` then
  Enter (`o`), `f(` then a step back (`t(`), one character swapped with `s` or `x` then `i` (`r`), `dd` three times
  (`dd..`, or `3dd`), `w` or `b` five times (`5w`, `f`), a delete followed by Insert mode (`dt(i` is `ct(`, `Da` is
  `C`), `b` then `cw` from inside a word (`ciw`), and selecting before an operator (`vt(d` is `dt(`, `Vjjd` is `d2j`).
- A habit counts only where the faster way makes exactly the same edit. VimNinja notes where the cursor was as you
  pressed a key, so `x` then `i` on a line's last character isn't one, and `dd dd dd` on the last two lines gets
  `dd..` (`3dd` would delete nothing there).
- `:VimNinja habits` compares each habit with the week before, once it has watched you edit for two weeks: `↓ 40%`,
  `steady`, or `gone ✓` for a habit you've dropped. Counts are per day you edited, so a week away doesn't look like
  progress. `:VimNinja` shows the same for all of them on a new Trend line.
- One stretch of keys is one habit: `Vjjjjjd` is a selection of lines, not also `j` pressed again and again.
- Fixed: after Neovim's own `Y` (and `&`), the coach stopped reading the next keys for three seconds.
- Fixed: in `di"`, `vi'` and other text objects after `i` or `a`, the quote was read as a register name and the key
  after it was lost.
- Fixed: `k` then `o` counted where `k` stayed on its line (the first line, or LazyVim's `gk` on a line that wraps),
  where `O` isn't the same.

## 1.1.0 (2026-12-09)

- Reminders follow your practice. On a plan day you get one only while you're practising: nothing done yet that
  day, and the plan day before wasn't missed.
- If you stop, they don't nag. They come back on the second plan day you miss, then 5, 12 and 30 days after you last
  practised, then stay quiet until you practise again.
- With an account connected and its comeback emails on, the emails take those days instead, so you're never
  reminded twice.

## 1.0.2 (2026-11-28)

- The result card says "1 key", not "1 keys".
- A tip wrapped to fit your notifier keeps `{ }` together: a line no longer ends on a lone `{`.
- The README opens with a demo: the coach, today's review and your week, recorded in LazyVim.

## 1.0.1 (2026-11-28)

- **Neovim 0.12:** tips show in their small window again. VimNinja took 0.12's own `vim.notify` for a notification
  plugin's and sent every tip to the message line.
- The plugin's home is now [github.com/jaipandya/vimninja.nvim](https://github.com/jaipandya/vimninja.nvim).
- Installed as a rock (rocks.nvim, Lux, LuaRocks), the lessons, drills and golf holes are found: the Lua files and
  `data/` land in different folders there.
- **Narrow terminals:** a panel line too wide for the screen wraps (a label's text continues under itself, short
  phrases stay whole) instead of being cut off at the border. At 80 columns, `:VimNinja tip` and `:VimNinja habits`
  lost their last keys, `q close` among them.
- `:checkhealth vimninja` names the plugin's version, for bug reports.
- Formatted with StyLua and type-checked with lua-language-server, both in CI beside the tests; issue forms.

## 1.0.0 (2026-11-21)

The first release.

- **The coach:** fifteen slow habits spotted while you edit (`vim.on_key` only, never a mapping), each with the faster
  way and the free lesson that teaches it; one tip every ten minutes at most, each once a day, "got it" for good. Knows
  LazyVim, hardtime.nvim, which-key, flash.nvim and your notifier.
- **Practice in your own Neovim:** `:VimNinja today` (the Daily 5), `learn` (the free lessons), `practice` (drills on
  real code), `golf` (the hole of the day), `keys` (the keys your config gave another job).
- **Your vimninja.com account (optional):** `:VimNinja connect` shares one review with the site.
- `:checkhealth vimninja`, `:help vimninja`, `status()` and `today()` for statuslines.
