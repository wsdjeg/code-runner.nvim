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
    - [keep](#keep)
    - [show](#show)
- [Two-step Runners](#two-step-runners)
- [Background Jobs](#background-jobs)
- [open() Options](#open-options)
- [APIs](#apis)
- [Picker Source](#picker-source)
- [Output Window](#output-window)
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

| option | description |
|--------|-------------|
| `runners` | runner specs keyed by filetype, a runner is a string, a runner spec table or a two-step table |
| `enter_win` | move the cursor into the runner window when it opens, default is `false` (`enter` is accepted as an alias) |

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

4. run a background job which is not closed by the next `open()`:

```lua
require('code-runner').open('npm run watch', {
	file = false,
	cwd = vim.fn.getcwd(),
	keep = true,
	show = false,
	on_stdout = function(lines) end,
	on_stderr = function(lines) end,
	on_exit = function(code, signal) end,
})
```

> code-runner.nvim runs runner specs and owns every job it starts, including
> background jobs (`keep` / `show`). Tasks (problem matchers, quickfix
> filling) are handled by [tasks.nvim](https://github.com/wsdjeg/tasks.nvim),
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
require('code-runner').open({ exe = 'lua', opt = { '-' }, usestdin = true }, {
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

`on_stdout`, `on_stderr` and `on_exit` are called for every job. They receive
the output lines (`on_stdout`, `on_stderr`) or `code` and `signal` (`on_exit`).
When the job owns the runner window the callbacks run after the output has been
printed there, jobs which do not display call them without printing anything.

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

### keep

`keep = true` marks the job as persistent: it is **not** stopped by the next
`open()`, so several kept jobs can run at the same time as a normal runner,
each with its own output handling, exit handling and elapsed time.

`keep` only controls the lifetime of the job, it says nothing about output -
that is [show](#show). The runner window has a single owner, and a kept job owns
it only when it is the current job, which means no other live job owns the
window. When another job already owns the window, the kept job runs silently in
the background.

Default is `false`, a new `open()` replaces the previous job.

```lua
local id = require('code-runner').open('npm run watch', {
	file = false,
	keep = true,
})
-- stop it later
require('code-runner').stop(id)
```

Jobs started with `keep = true` are also left running by `close()`.

### show

`show = false` runs the job without writing to the runner window: no window is
created, no buffer is written, focus is not stolen. The job still runs normally
- `on_stdout`, `on_stderr` and `on_exit` are called and the job is counted by
`status()`.

Default is `true`: the runner window shows the command and its output. A job
started with `keep = false` always takes the window over, a job started with
`keep = true` only displays when the window is free (see [keep](#keep)).

A job started with `show = true` records its output, so `focus()` can bring it
back to the runner window later - that is how a kept job which ran in the
background is shown on demand.

When `show = false` and the command can not be started, the error is reported
with `vim.notify(..., vim.log.levels.ERROR)` instead of being written into the
runner window.

## Two-step Runners

A runner can be a list of two runner specs: the first one compiles, the second
one runs the compiled target. The run spec is optional, when it is omitted the
compiled target is executed directly:

```lua
require('code-runner').setup({
    runners = {
        c = {
            { exe = 'gcc', opt = { '-Wall' } },
        },
    },
})
```

- The compile step writes to a temporary target path. Use `targetopt` to change
  the option placed before the target (default `'-o'`, `false` to omit it).
- The compile command is shaped as:
  `exe opt targetopt <target> <file> args`.
- If compilation succeeds, the target is executed. When the run spec is
  omitted, the target itself is the command, that is what C/C++ runners need.
- Add a run spec only when the run step needs a wrapper, for example
  `{ exe = 'valgrind', opt = { '-q' } }` or `{ args = { '-v' } }`: it is merged
  with the per-call `opts`, its `exe`/`opt`/`args` are put in front of the
  target and `file` points at the target path.
- A run spec must have an executable `exe` (or only `args`), an empty `exe = ''`
  is not a way to say "run the target directly" - `job.start` rejects an empty
  command and reports `invalid runner command`.
- If compilation fails, the run step is skipped and `[Done]` shows the failure.
- The job id returned by `open()` is the same for both steps.

## Background Jobs

`keep` and `show` are independent, but a persistent background task usually
uses both:

```lua
-- foreground: replaced by the next task, output in the runner window
local id = code_runner.open('make build', { file = false, cwd = dir })

-- background: stays alive, no window, problem matcher driven by callbacks
local watch = code_runner.open('npm run watch', {
	file = false,
	cwd = dir,
	keep = true,
	show = false,
	on_stdout = function(lines) end,
	on_stderr = function(lines) end,
	on_exit = function(code, signal) end,
})
```

- `open()` returns the job id, or `0` when nothing was started.
- `stop(id)` stops one job, `stop()` stops all live jobs.
- `status()` counts all live jobs, so concurrent background jobs are reflected.
- `jobs()` lists the live jobs, `show` tells whether the job records output and
  `current` tells whether it owns the runner window right now.
- `focus(id)` brings a job back to the runner window, see [picker source](#picker-source).

Both options are per-call: they follow the same merged-spec rule as the other
options, `open(spec, { keep = true })` does not modify the registered runner
and does not leak into later calls.

## open() Options

`open(spec, opts)` - the second argument holds per-call overrides, merged on top
of `spec` without mutating the registered runner. Returns the job id.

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
| `keep` | keep the job when the next `open()` is called (default `false`) |
| `show` | write the output to the runner window (default `true`) |

## APIs

- `setup(opt)`: setup runners and options
- `open(spec?, opts?)`: open runner window and execute a runner spec (uses the filetype runner by default), returns the job id or `0`
- `close()`: close code runner window, `keep = true` jobs keep running
- `stop(id?)`: stop the job `id`, or all live jobs when `id` is omitted
- `jobs()`: list live jobs, each with `id`, `cmd`, `keep`, `show`, `current`, `is_running`, `has_errors`
- `get(ft)`: get default runner for specific filetype, returns `''` when no runner is configured
- `select_file()`: pick a file via dialog and run its filetype runner
- `status()`: return `' N running, M done'`, counting all live jobs
- `focus(id)`: bring a job with recorded output back to the runner window, returns `true` when it is shown there

## Picker Source

A picker source for [picker.nvim](https://github.com/wsdjeg/picker.nvim) lists the
live jobs:

```
:Picker code-runner
```

| key binding | description |
|-------------|-------------|
| `<Enter>` | show the job in the runner window, needs `keep = true` and `show = true` |
| `<C-d>` | stop the job |

`<Enter>` focuses the job: its recorded output is written back into the runner
window. The window has a single owner, so when the job which owns it right now is
not a kept job, that job is stopped - focusing replaces the foreground job the
same way `open()` does.

## Output Window

- the runner window is a split below the current window, 30% of the editor height
- buffer filetype is `nvim-code-runner`, syntax highlighting comes from
  `syntax/nvim-code-runner.lua` and is loaded by the filetype like any other
  syntax file, so `:syntax off` turns it off
- the window has a single owner: the job whose output is written there right now,
  `jobs()` reports it as `current = true`
- the buffer is `modifiable = false` and the cursor follows new output
- the output of a previous run is cleared when a new run starts
- the command line is shown as `[Running] cmd` or `[Compile] cmd`, the end of a
  job as `[Done] exited with code=0, signal=0 in 0.01 seconds`, a job which can
  not be started as `[Error] message`

| key binding | description |
|-------------|-------------|
| `q` | close the window, the replaceable job is stopped, `keep = true` jobs keep running |
| `i` | send one line of input to stdin of the job which owns the window |
| `<C-c>` | stop the job which owns the window |

## Self-Promotion

Like this plugin? Star the repository on
GitHub.

Love this plugin? Follow [me](https://wsdjeg.net/) on
[GitHub](https://github.com/wsdjeg).

## License

This project is licensed under the GPL-3.0 License.

