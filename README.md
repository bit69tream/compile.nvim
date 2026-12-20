# compile.nvim

A compile window for Neovim. Inspired by the Focus editor.

![Screenshot](./screenshot.png)

## Requirements

- Neovim 0.10 or newer.

## Installation

```lua
vim.pack.add({ { src = "https://github.com/bit69tream/compile.nvim" } })
```

Or use your favorite package manager.

## Setup

```lua
require("compile").setup({})
```

## Usage

Run `:Compile` from any buffer. The prompt is pre-filled with:

1. the last command used for this project, or
2. the detected command, if there is no history yet.

History is stored in `stdpath("state")/compile.nvim/history.json`.

`:Recompile` runs the last command.

### Commands

| Command | Description |
| --- | --- |
| `:Compile` | Detect a command, prompt for it, and run it |
| `:Recompile` | Run the last command for this project without prompting |
| `:CompileCancel` | Stop the running job |
| `:CompileClose` | Close the output window (and stop the job) |

### Output window

| Key | Action |
| --- | --- |
| `q` | Close the window |
| `r` | Rerun the last command |
| `<C-c>` | Cancel the running job |
| `<CR>` | Jump to the `file:line` under the cursor |

### Quickfix

Errors are parsed into the quickfix list after every run, so `:cnext`,
`:cprev`, `:copen`, or your picker can navigate them. Supported formats
include:

- gcc/clang: `file:line:col: message`
- Jai: `file:line,col: message`
- Odin: `file(line:col) message`
- `file(line) message` and `file:line: message`

## Command detection

The project root is the nearest ancestor containing `.git`, `.compile.json`, or
any of the configured marker files. The command is taken from, in order:

1. `.compile.json` in the project root
2. `vim.b.compile_cmd` for the buffer
3. The first matching entry in `project_commands`
4. `filetype_commands` for the buffer's filetype

Built-in project markers: `build.jai`, `first.jai`, `ols.json`, `Makefile`,
`CMakeLists.txt`, `Cargo.toml`, `go.mod`, `build.zig`, `meson.build`,
`package.json`, `SConstruct`, `Justfile`, `justfile`.

Built-in filetype fallbacks: `c`, `cpp`, `jai`, `odin`.

### Project override

Create `.compile.json` in the project root:

```json
{
  "cmd": "make -j8",
  "cwd": "."
}
```

`cwd` is relative to the project root. A single buffer can also override the
command:

```lua
vim.b.compile_cmd = "make test"
```

## Configuration

All options with their defaults:

```lua
require("compile").setup({
  win = {
    anchor = "SE", -- SW, SE, NW or NE
    width = 0.5, -- fraction of columns when <= 1, otherwise absolute
    height = 12,
    border = "single",
    title = " Run ",
    title_pos = "right",
    focus = false, -- do not steal focus when the window opens
    zindex = 60,
  },
  auto_scroll = true,
  close_on_success = false,
  notify = false,
  qflist = true,
  inputCallback = nil, -- function with the same interface as vim.ui.input
  keymaps = {
    compile = nil,
    recompile = nil,
    close = nil,
    cancel = nil,
  },
  project_commands = { ... }, -- see lua/compile/config.lua
  filetype_commands = { ... },
})
```

`win` and `keymaps` are merged with the defaults; every other option replaces
the default value entirely.

### Keymaps

No global keymaps are created by default. You can set them by doing:

```lua
require("compile").setup({
  keymaps = { compile = "<leader>r", recompile = "<leader>R", cancel = nil },
})
```

### Custom commands

`project_commands` is checked in order. Each entry has a `marker` (a file or
directory name) and a `cmd` (a string or `function(root, bufnr) -> string|nil`):

```lua
require("compile").setup({
  project_commands = {
    { marker = "build.zig.zon", cmd = "zig build" },
    { marker = "Makefile", cmd = "make -j8" },
  },
})
```

Providing your own list replaces the built-in one.

`filetype_commands` values are strings or `function(ctx)` where
`ctx = { buf, file, stem, dir, ft }`:

```lua
require("compile").setup({
  filetype_commands = {
    odin = "odin run .",
    c = function(ctx)
      return ("cc -g -o %s %s"):format(vim.fn.shellescape(ctx.stem), vim.fn.shellescape(ctx.file))
    end,
  },
})
```

## Highlights

| Group | Purpose |
| --- | --- |
| `CompileCmd` | The `CMD:` line |
| `CompileInfo` | Informational lines |
| `CompileWarn` | Warnings |
| `CompileError` | Errors |
| `CompileSuccess` | Success summary |
| `CompileBorder` | Border while running |
| `CompileBorderOk` | Border after success |
| `CompileBorderErr` | Border after failure |
| `CompileTitle` | Window title |

All groups are defined with `default = true`, so a colorscheme can override
them.

## API

```lua
local compile = require("compile")

compile.setup(opts) -- configure the plugin and create the user commands
compile.compile()   -- same as :Compile
compile.recompile() -- same as :Recompile
compile.rerun()     -- rerun the last command in this session
compile.cancel()    -- stop the running job
compile.close()     -- close the output window
```
