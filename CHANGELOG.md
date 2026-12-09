# Changelog

All notable changes to VimNinja for Neovim. Versions follow [SemVer](https://semver.org).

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
