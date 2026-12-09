<div align="center">

# VimNinja for Neovim

**A Vim coach that lives in your config.**<br>
It notices the slow way you do something, and once you pause, shows you the faster one.

[![Tests](https://github.com/jaipandya/vimninja.nvim/actions/workflows/test.yml/badge.svg)](https://github.com/jaipandya/vimninja.nvim/actions/workflows/test.yml)
![Neovim 0.10+](https://img.shields.io/badge/Neovim-0.10%2B-57A143?logo=neovim&logoColor=white)
![Plain Lua, no dependencies](https://img.shields.io/badge/Lua-no%20dependencies-2C2D72?logo=lua&logoColor=white)
[![LuaRocks](https://img.shields.io/luarocks/v/jaipandya/vimninja.nvim?logo=lua&color=2C2D72)](https://luarocks.org/modules/jaipandya/vimninja.nvim)

[Install](#install) · [What it does](#what-it-does) · [Commands](#commands) · [Options](#options) · [Privacy](#privacy) · [vimninja.com](https://www.vimninja.com/neovim)

<img src="https://raw.githubusercontent.com/jaipandya/vimninja.nvim/main/.github/assets/demo.gif" alt="VimNinja in LazyVim, in three steps. The coach: after j is pressed six times and a pause, a small window says j × 6 → 6j or }, a count jumps straight there. Daily review: :VimNinja today opens five goals on real code in a tab, the keys counted against par, the target beside you in a diff split, then a card with three stars for each goal. Your week: :VimNinja shows the habits it spotted, what is fading and the next lesson." width="820">

</div>

You press `j` six times to reach a line. VimNinja sees it, and the next time you stop typing, a small window says
`6j` or `}` would have got you there, and why. Then it gets out of your way: at most one tip every ten minutes, no key
mapped, nothing blocked.

## Install

Neovim 0.10 or newer. With [lazy.nvim](https://github.com/folke/lazy.nvim) (LazyVim included), add one line to your
plugins:

```lua
{ "jaipandya/vimninja.nvim", event = "VeryLazy", opts = {} }
```

Restart Neovim and run `:checkhealth vimninja`. That's all the setup there is: edit as you always do, and tips come
on their own.

<details>
<summary><b>Other plugin managers</b></summary>

<br>

VimNinja starts by itself once Neovim has started, so a plugin manager only needs to fetch it.

**vim.pack** (Neovim 0.12+)

```lua
vim.pack.add({ "https://github.com/jaipandya/vimninja.nvim" })
```

**rocks.nvim** ([LuaRocks](https://luarocks.org/modules/jaipandya/vimninja.nvim))

```vim
:Rocks install vimninja.nvim
```

**mini.deps**

```lua
MiniDeps.add("jaipandya/vimninja.nvim")
```

**vim-plug**

```vim
Plug 'jaipandya/vimninja.nvim'
```

**No plugin manager**

```sh
git clone https://github.com/jaipandya/vimninja.nvim \
  ~/.local/share/nvim/site/pack/vimninja/start/vimninja.nvim
nvim --headless -c 'helptags ALL' -c q    # so :help vimninja finds the help
```

To pass options without lazy.nvim's `opts`, set `vim.g.vimninja_autostart = false` and call
`require("vimninja").setup({ ... })` yourself.

</details>

## What it does

### Spots slow habits while you edit

Twenty-six habits, each with the faster way and a free page that teaches it. A tip waits until you pause, shows for
eight seconds without taking focus, and goes through your notification plugin (snacks, noice, nvim-notify) if you
have one.

| You did | Try |
|---|---|
| `j` or `k` five times or more | `8j`, or `}` `{` |
| `h` or `l` four times or more | `w` `e` `b`, `f{char}` |
| `w` or `b` five times or more | `5w`, or `f{char}` |
| `x` three times or more | `dw` `de` `dt{char}` |
| `dd` three times or more | `3dd`, or `dd..` |
| Backspace four times | `Ctrl-w`, or `ciw` |
| `$` then `a` · `^` then `i` | `A` · `I` |
| `c$` · `d$` | `C` · `D` |
| `y$` | `Y` |
| `k` then `o` · `j` then `O` · `dd` then `o` | `O` · `o` · `cc` |
| `A` then Enter | `o` |
| `f(` then `h` · `t(` then `l` | `t(` · `f(` |
| `cl` · one character swapped with `s` or `x` then `i` | `s` · `r` |
| `d`, a motion, then `i`: `dt(i` `di"i` `Da` | `ct(` `ci"` `C` |
| `b` inside a word, then `cw` or `de` | `ciw` · `diw` |
| Select a word, then `d` `c` `y` | `diw` `ciw` `yiw` |
| `vt(d` · `vi(y` · `Vjjd` · `VGd` | `dt(` · `yi(` · `d2j` · `dG` |
| The same change, again | `.` |
| Arrow keys, three in a row · `Esc`, step right, `i` | `h` `j` `k` `l` · `a` |

A habit counts only where the faster way makes exactly the same edit: `b` then `cw` is `ciw` only from inside a
word, and `x` then `i` is `r` only away from the end of a line, so VimNinja notes where the cursor was as you pressed
those keys. It never suggests a key your config uses for something else: with flash.nvim, `s` jumps, so `cl → s` is
never shown.

`:VimNinja habits` lists what it saw this week, most often first. After two weeks, each habit also shows how it
compares with the week before (`↓ 40%`, or `gone ✓` for a habit you've dropped), counted per day you edited,
so a week away doesn't look like progress.

### Lets you practise in your own Neovim

<img src=".github/assets/lesson.webp" alt="A VimNinja round in its own tab: the goal on the left with the winbar 1/8 · Match the target, keys 0 · par 7, and the read-only target on the right, Neovim's diff marking what's left to change." width="820">

`:VimNinja today` is a two-minute review of the commands you're starting to forget. `:VimNinja learn` plays the free
lessons' exercises, `:VimNinja practice` drills on real code, and `:VimNinja golf` is the day's hole from vimninja.com.

Each round opens in a tab of its own, with your config and your keys. The target sits beside you in a diff split, so
Neovim shows what's left to change, and the winbar counts your keys against par. Every goal has been played in real
Neovim, so par is always reachable.

### Knows what your config changed

<img src=".github/assets/keys.webp" alt="VimNinja's Your keys window in LazyVim: s changes a character in Vim, here it's Flash; S, H, Ctrl-h, Ctrl-j, Ctrl-l and Ctrl-s each listed with Vim's meaning and what the config does instead." width="820">

`:VimNinja keys` lists the Vim keys your config gave another job (in LazyVim: `s` and `S` are Flash, `H` and `L`
switch buffers, `Ctrl-h` `j` `k` `l` move between windows), read from your config as it is. Press `p` for a short
round on the new keys worth learning: flash's jump, surround and `gcc`.

## Commands

| Command | What it opens |
|---|---|
| `:VimNinja` | Today's review, the last tip, your week, your next lesson |
| `:VimNinja tip` | The last tip again: why, and its lesson (`o` opens it, `g` got it, `x` stop watching for it) |
| `:VimNinja habits` | What it spotted in the last 7 days, most often first |
| `:VimNinja today` | Today's review: five goals on what's fading |
| `:VimNinja learn` | The free lessons, eight goals at a time, from where you left off |
| `:VimNinja practice` | A drill: counts, words, line ends, find, dot and more |
| `:VimNinja golf` | Today's hole, in the fewest keys |
| `:VimNinja keys` | The Vim keys your config gave another job, and a round on the new ones |
| `:VimNinja skip` · `stop` | Skip a goal, or end the round |
| `:VimNinja pause` · `resume` | Stop and start watching |
| `:VimNinja connect` · `disconnect` | Your vimninja.com account (optional) |

<p align="center">
<img src=".github/assets/home.webp" alt="VimNinja's home window: Daily 5 with 3 commands fading, the last tip, 83 slow moves spotted this week, and the next lesson." width="49%">
<img src=".github/assets/habits.webp" alt="VimNinja's habits window: j or k again and again 52 times, try 6j or }; x x x 15 times; h or l 10 times." width="49%">
</p>

## Options

The defaults, so you only write what you change:

```lua
{
  "jaipandya/vimninja.nvim",
  event = "VeryLazy",
  opts = {
    coach = true,     -- watch and suggest
    interval = 600,   -- seconds between two tips, at the least
    ui = "auto",      -- "auto" (your notifier, else a small window), "float" or "notify"
    hint_ms = 8000,   -- how long the small window stays
    pause_ms = 600,   -- how long a pause before VimNinja looks
    rules = {},       -- { ["mash-jk"] = false } turns a habit off
    remind = false,   -- a notice when Neovim starts if today's review is waiting
  },
}
```

Habit ids are in `:help vimninja-habits`. For your statusline, `require("vimninja").status()` is the tip showing right
now and `require("vimninja").today()` says when today's review is waiting:

```lua
-- lualine
lualine_x = {
  function() return require("vimninja").status() end,
  function() return require("vimninja").today() end,
},
```

## Works with your setup

- **hardtime.nvim:** where hardtime already hints, VimNinja leaves the tip to it and only counts the habit.
- **which-key:** its triggers and the keys it plays back count once.
- **flash.nvim:** `s` and `S` belong to flash, so they're never suggested; `f` `t` `F` `T` still count as Vim's.
- **LazyVim:** `j` and `k` through LazyVim's wrapped-line mapping still count.
- **snacks, noice, nvim-notify:** tips go through your notifier, wrapped to fit it.
- **VSCode Neovim:** inside VS Code, tips go to a VS Code notification.

Macros, `.`, mappings, pasted text, file trees, pickers, terminals and the command line are left alone.

## Privacy

- **No network request** until you connect an account. A lesson link opens in your browser only when you press `o`.
- **What you type is never stored.** It stays in memory for a few seconds. On disk is only how often each habit was
  seen per day, which days you edited, your choices per tip, and your practice, in
  `stdpath("state")/vimninja/state.json`. To know whether `b` started inside a word or `x` was on a line's last
  character, it looks at the characters beside the cursor as you press those keys, and keeps only the answer.
- **Connected, it sends only your practice:** the commands you add to your review and how each round went. Never a
  file, never what you type.

## Your vimninja.com account (optional)

[vimninja.com](https://www.vimninja.com) is the full course: 80-odd interactive lessons with a Vim editor in the
browser. Run `:VimNinja connect`, approve the code in your browser, and the two share one review: press `r` on a tip
and its command is due in today's review, and the Daily 5 and drills you finish in Neovim count there too.
`:VimNinja disconnect` ends it.

## FAQ

<details>
<summary><b>Will it slow down my typing?</b></summary>
<br>
No. It reads keys through <code>vim.on_key</code> and looks at them only when you pause. It maps no key, so nothing
you press is delayed or changed.
</details>

<details>
<summary><b>It's too chatty, or not chatty enough.</b></summary>
<br>
Raise or lower <code>interval</code>. Each tip shows at most once a day, and <code>g</code> in
<code>:VimNinja tip</code> means "got it": that tip never comes back. <code>x</code> stops watching for a habit
altogether.
</details>

<details>
<summary><b>Is it free?</b></summary>
<br>
Yes: the coach, the free lessons, the daily review, the drills and golf, all inside Neovim. Pro on vimninja.com
unlocks every lesson.
</details>

<details>
<summary><b>Something looks wrong.</b></summary>
<br>
Run <code>:checkhealth vimninja</code> first, then <a href="https://github.com/jaipandya/vimninja.nvim/issues">open an
issue</a> with what it says and your Neovim version.
</details>

## Develop

Plain Lua with no dependencies. The tests run in a headless Neovim:

```sh
nvim --headless --clean -u NONE -l test/run.lua          # all of them
nvim --headless --clean -u NONE -l test/run.lua coach    # one file
stylua --check lua plugin test                           # formatting
lua-language-server --check . --checklevel=Warning       # types (set VIMRUNTIME first)
```

Bug reports, ideas and pull requests: [CONTRIBUTING.md](CONTRIBUTING.md). What changed in each version:
[CHANGELOG.md](CHANGELOG.md).

## License

The code is [MIT](LICENSE). The course content in `data/` (the lessons' exercises, drills and golf holes) is
VimNinja's, all rights reserved: it comes with the plugin to be used with it, not to be reused elsewhere
([data/LICENSE](data/LICENSE)).
