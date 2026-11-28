# Contributing to VimNinja for Neovim

Thanks for helping make VimNinja better.

## Report a bug or ask for something

- **Bugs:** [open an issue](https://github.com/jaipandya/vimninja.nvim/issues/new/choose) with what
  `:checkhealth vimninja` says, your Neovim version, what you did, what you expected and what happened.
- **Ideas and questions:** an issue here, or [vimninja.com/feedback](https://www.vimninja.com/feedback?from=neovim).
  We read everything.
- **Something about your account or Pro:** [support@vimninja.com](mailto:support@vimninja.com), so your details stay
  out of a public issue.

## Pull requests

Welcome, for the code (MIT). The plugin is developed alongside vimninja.com and copied here for each release, so a
pull request is applied there by hand and comes back with the next release, with your name in the changelog. For
anything bigger than a fix, open an issue first so we can agree on it.

The course content in `data/` is built from vimninja.com's lessons and isn't edited here
([data/LICENSE](data/LICENSE)).

Before you send one:

```sh
nvim --headless --clean -u NONE -l test/run.lua     # the tests, in a headless Neovim 0.10 or newer
stylua --check lua plugin test                      # formatting (.stylua.toml)
lua-language-server --check . --checklevel=Warning  # types (.luarc.json; set VIMRUNTIME first)
```

CI runs all three, the tests on Neovim 0.10.4, stable and nightly.

## Releases

Versions follow [SemVer](https://semver.org). Each is tagged `vX.Y.Z`, has a GitHub release and an entry in
[CHANGELOG.md](CHANGELOG.md), and goes to [LuaRocks](https://luarocks.org/modules/jaipandya/vimninja.nvim) for
rocks.nvim.
