# code-runner.nvim

Async Code Runner for Neovim

[![Run Tests](https://github.com/wsdjeg/code-runner.nvim/actions/workflows/test.yml/badge.svg)](https://github.com/wsdjeg/code-runner.nvim/actions/workflows/test.yml)
[![GitHub License](https://img.shields.io/github/license/wsdjeg/code-runner.nvim)](LICENSE)
[![GitHub Issues or Pull Requests](https://img.shields.io/github/issues/wsdjeg/code-runner.nvim)](https://github.com/wsdjeg/code-runner.nvim/issues)
[![GitHub commit activity](https://img.shields.io/github/commit-activity/m/wsdjeg/code-runner.nvim)](https://github.com/wsdjeg/code-runner.nvim/commits/master/)
[![GitHub Release](https://img.shields.io/github/v/release/wsdjeg/code-runner.nvim)](https://github.com/wsdjeg/code-runner.nvim/releases)
[![luarocks](https://img.shields.io/luarocks/v/wsdjeg/code-runner.nvim)](https://luarocks.org/modules/wsdjeg/code-runner.nvim)

![Image](https://github.com/user-attachments/assets/e8a3d6e8-59ee-41b1-bb19-be0a1d3d997f)

<!-- vim-markdown-toc GFM -->

- [Installation](#installation)
- [Setup](#setup)
- [Usage](#usage)
- [Runner Options](#runner-options)
    - [exe](#exe)
    - [opt](#opt)
    - [args](#args)
    - [usestdin](#usestdin)
    - [range](#range)
    - [file](#file)
    - [cwd](#cwd)
    - [env](#env)
    - [transform](#transform)
    - [encoding](#encoding)
    - [callbacks](#callbacks)
- [Two-step Runners](#two-step-runners)
- [open() Options](#open-options)
- [APIs](#apis)
- [Self-Promotion](#self-promotion)
- [License](#license)

<!-- vim-markdown-toc -->

## Installation

Using [nvim-plug](https://github.com/wsdjeg/nvim-plug)

```lua
require("plug").add({
	{
		"wsdjeg/code-runner.nvim",
		depends = {
			{ "wsdjeg/job.nvim" },
		},
	},
})
```

Using [luarocks](https://luarocks.org/)

```
luarocks install code-runner.nvim
```

## Setup

```lua
require("code-runner").setup({
	runners = {
		lua = { exe = "lua", opt = { "-" }, usestdin = true },
		python = "python3 %s",
	},
	enter_win = false,
})
```

## Usage

1. start default runner for current filetype:

```
lua require('code-runner').open()
```

2. run specific command with code-runner:

```
lua require('code-runner').open('make test')
```

3. run a runner spec with per-call options:

```lua
require('code-runner').open({ exe = 'lua', opt = { '-' }, usestdin = true }, {
	range = { 10, 20 },
	cwd = vim.fn.getcwd(),
})
```

> code-runner.nvim only runs runner specs. Tasks (background jobs, problem
> matchers) are handled by [tasks.nvim](https://github.com/wsdjeg/tasks.nvim),
> which converts a task into a runner spec and calls `open()`.

## Runner Options

### exe

The `exe` option accepts a string, table, or function.
When it is a `string` or `table`, it is passed directly to `job.start` as the job command.
When it is a function, the function is executed first,
and its return value is then used as the command to start the job.

example:

```lua
require('code-runner').setup({
    runners = {
        lua = {
            exe = function()
                if vim.fn.executable('luajit') == 1 then
                    return 'luajit'
                elseif vim.fn.executable('lua') == 1 then
                    return 'lua'
                else
                    return { 'nvim', '-l' }
                end
            end,
            opt = { '-' },
            usestdin = true,
        },
    },
})
```

### opt

job command arguments which will be appended to job commands.

### args

job command arguments which will be appended after the file path.
Use it to pass script arguments: `{ exe = 'python3', args = { '-u' } }`.

### usestdin

if usestdin is true, then runner use context in current buffer as stdin instead of using file name.

### range

if usestdin is true, then code-runner.nvim use `vim.fn.getline(runner.range[1], runner.range[2])` as default stdin, the default range is `{1, '$'})`.
This option is useful when run code block in markdown.

`ftplugin/markdown.lua`

```lua
vim.keymap.set('n', '<leader>lr', function()
    -- require https://github.com/Shougo/context_filetype.vim
    local cf = vim.fn['context_filetype#get']()

    if cf.filetype ~= 'markdown' then
        local runner = require('code-runner').get(cf.filetype)
        runner['usestdin'] = true
        runner['range'] = { cf['range'][1][1], cf['range'][2][1] }
        require('code-runner').open(runner)
    end
end, { silent = true, buffer = true })
```

### file

`file` overrides the file path passed to the command. When it is not set, the
current buffer name is used. Set it to `false` to pass no file path at all
(useful for runners that read stdin only).

```lua
require('code-runner').open({ lua = { exe = 'lua', opt = { '-' }, usestdin = true } }, {
	file = '/path/to/script.lua',
})
```

### cwd

working directory of the job. Default is the current directory of Neovim.

### env

extra environment variables of the job, merged with the environment of Neovim.

### transform

To replace text in output, use transform option, this should be a function which accept one string argument and return a string.

for example:

```lua
require('code-runner').setup({
    runners = {
        lua = {
            exe = 'lua',
            opt = { '-' },
            usestdin = true,
            transform = function(line)
                return '[Lua output]' .. line
            end,
        },
    },
})
```

### encoding

encoding of the job output, e.g. `'utf-8'`. It is passed to `job.start` as
`encoding` and converted to utf-8 before printing.

### callbacks

`on_stdout`, `on_stderr` and `on_exit` are called after the output has been
printed to the runner window. They receive the output lines (`on_stdout`,
`on_stderr`) or `code` and `signal` (`on_exit`).

```lua
require('code-runner').open({
	exe = 'cargo',
	opt = { 'test' },
	on_exit = function(code, signal)
		if code ~= 0 then
			vim.notify('tests failed')
		end
	end,
})
```

## Two-step Runners

A runner can be a list of two runner specs: the first one compiles, the second
one runs the compiled target.

```lua
require('code-runner').setup({
    runners = {
        c = {
            { exe = 'gcc', opt = { '-Wall' } },
            { exe = '', usestdin = false },
        },
    },
})
```

- The compile step writes to a temporary target path. Use `targetopt` to change
  the option placed before the target (default `'-o'`, `false` to omit it).
- The compile command is shaped as:
  `exe opt targetopt <target> <file> args`.
- If compilation succeeds, the target is executed. The second spec, when
  provided, is merged with the per-call `opts` and its own `exe`/`opt`/`args`
  are used; when omitted, the target itself is executed.
- If compilation fails, the run step is skipped and `[Done]` shows the failure.

## open() Options

`open(spec, opts)` - the second argument holds per-call overrides, merged on top
of `spec` without mutating the registered runner.

| Key | Description |
|-----|-------------|
| `file` | file path passed to the command (`false` = no file argument) |
| `cwd` | working directory of the job |
| `env` | extra environment variables |
| `args` | extra arguments appended after the file path |
| `usestdin` | read stdin from buffer instead of passing the file path |
| `range` | `{ start, end }` line range for stdin |
| `transform` | function to transform output lines |
| `encoding` | output encoding |
| `on_stdout` / `on_stderr` / `on_exit` | extra callbacks |

## APIs

- `setup(opt)`: setup runners and options
- `open(spec?, opts?)`: open runner window and execute a runner spec (uses the filetype runner by default)
- `close()`: close code runner window
- `get(ft)`: get default runner for specific filetype
- `select_file()`: pick a file via dialog and run its filetype runner
- `status()`: return `' N running, M done'`

## Self-Promotion

Like this plugin? Star the repository on
GitHub.

Love this plugin? Follow [me](https://wsdjeg.net/) on
[GitHub](https://github.com/wsdjeg).

## License

This project is licensed under the GPL-3.0 License.

