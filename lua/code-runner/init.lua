local M = {}

---@type table<string, string|table>
local runners = {}

local logger = require('code-runner.logger')
local job = require('job')
local syntax = require('code-runner.syntax')
local util = require('code-runner.utils')

---@type boolean
local enter_win = false

---@type integer
local bufnr = -1
---@type integer
local winid = -1

--- Maximum number of output lines recorded per job.
local OUTPUT_LIMIT = 10000

---@class CodeRunnerJob
---@field id integer logical runner id, returned by open()
---@field real_id integer job.nvim job id
---@field cmd string command line of the job
---@field keep boolean not stopped by the next open()
---@field show boolean record output for the runner window
---@field output string[] recorded output lines, capped at OUTPUT_LIMIT
---@field start_time any
---@field is_running boolean
---@field has_errors boolean

---@type table<integer, CodeRunnerJob> logical id -> live job
local jobs = {}
---@type table<integer, CodeRunnerJob> job.nvim id -> live job
local real_jobs = {}
---@type integer logical id of the replaceable job (keep = false), 0 if none
local fg_jobid = 0
---@type integer logical id of the job which owns the runner window, 0 if none
local win_owner = 0
---@type integer number of finished jobs
local done_count = 0

---@param t1? table
---@param t2? table
---@return table
local function extend(t1, t2)
    local r = {}
    for k, v in pairs(t1 or {}) do
        r[k] = v
    end
    for k, v in pairs(t2 or {}) do
        r[k] = v
    end
    return r
end

---@return any[]
local function merge_list(...)
    local t = {}
    for _, list in ipairs({ ... }) do
        if type(list) == 'table' then
            for _, v in ipairs(list) do
                table.insert(t, v)
            end
        elseif list ~= nil and list ~= '' then
            table.insert(t, list)
        end
    end
    return t
end

---@return boolean
local function buf_valid()
    return bufnr ~= -1 and vim.api.nvim_buf_is_valid(bufnr)
end

---@return boolean
local function win_valid()
    return winid ~= -1 and vim.api.nvim_win_is_valid(winid)
end

---@param state CodeRunnerJob
---@return boolean true when the output of {state} goes to the runner window
local function displayed(state)
    return state.show and win_owner == state.id
end

local function update_statusline()
    if win_valid() then
        vim.cmd.redrawstatus({ bang = true })
    end
end

--- Stop a job without waiting for it: it is dropped from the job tables, so
--- its exit callback is ignored.
---@param state CodeRunnerJob
local function discard_job(state)
    if jobs[state.id] == state then
        jobs[state.id] = nil
    end
    if real_jobs[state.real_id] == state then
        real_jobs[state.real_id] = nil
    end
    if win_owner == state.id then
        win_owner = 0
    end
    if fg_jobid == state.id then
        fg_jobid = 0
    end
    if state.is_running then
        logger.debug('stop runner:' .. state.real_id)
        job.stop(state.real_id, 15)
    end
end

--- Stop the replaceable (keep = false) job. Its exit callback is ignored.
local function discard_foreground()
    if fg_jobid == 0 then
        return
    end
    local state = jobs[fg_jobid]
    fg_jobid = 0
    if state then
        discard_job(state)
    end
end

--- Send SIGTERM to the job which is shown in the runner window.
local function stop_displayed()
    local state = jobs[win_owner]
    if state and state.is_running then
        logger.debug('stop runner:' .. state.real_id)
        job.stop(state.real_id, 15)
    end
end

--- Close the runner window without touching running jobs.
local function delete_window()
    if win_valid() then
        pcall(vim.api.nvim_win_close, winid, true)
    end
    if buf_valid() then
        pcall(vim.cmd.bdelete, bufnr)
    end
    winid = -1
    bufnr = -1
    -- the window is gone, so no job owns it anymore
    win_owner = 0
end

local function close_win()
    discard_foreground()
    delete_window()
end

local function insert()
    local state = jobs[win_owner]
    vim.fn.inputsave()
    local input = vim.fn.input('input >')
    if vim.fn.empty(input) == 0 and state and state.is_running then
        job.send(state.real_id, input)
    end
    vim.cmd('normal! :')
    vim.fn.inputrestore()
end

local function open_win()
    if buf_valid() and win_valid() then
        return
    end
    logger.debug('open code runner window')
    if not buf_valid() then
        bufnr = vim.api.nvim_create_buf(false, true)
    end
    winid = vim.api.nvim_open_win(bufnr, enter_win, { split = 'below' })
    local height = math.floor(vim.o.lines * 30 / 100)
    vim.api.nvim_win_set_height(winid, height)
    for k, v in pairs({
        buftype = 'nofile',
        filetype = 'nvim-code-runner',
        bufhidden = 'wipe',
        swapfile = false,
        buflisted = false,
        modifiable = false,
    }) do
        vim.api.nvim_set_option_value(k, v, { buf = bufnr })
    end
    for k, v in pairs({
        list = false,
        wrap = false,
        cursorline = true,
        spell = false,
        number = false,
        relativenumber = false,
        winfixheight = true,
    }) do
        vim.api.nvim_set_option_value(k, v, { win = winid })
    end
    -- the highlighting is installed from lua, `syntax/nvim-code-runner.vim` is gone
    syntax.setup(bufnr)
    vim.keymap.set('n', 'q', close_win, { buffer = bufnr })
    vim.keymap.set('n', 'i', insert, { buffer = bufnr })
    vim.keymap.set('n', '<C-c>', stop_displayed, { buffer = bufnr })
    local augroup = vim.api.nvim_create_augroup('spacevim_runner', { clear = true })
    vim.api.nvim_create_autocmd('BufWipeout', {
        group = augroup,
        buffer = bufnr,
        callback = function()
            discard_foreground()
            win_owner = 0
            bufnr = -1
            winid = -1
        end,
    })
end

--- Remove all output of the previous run.
local function reset_output()
    if not buf_valid() then
        return
    end
    vim.api.nvim_set_option_value('modifiable', true, { buf = bufnr })
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {})
    vim.api.nvim_set_option_value('modifiable', false, { buf = bufnr })
end

---@param new_lines string[]
local function write_lines(new_lines)
    if not buf_valid() or #new_lines == 0 then
        return
    end
    vim.api.nvim_set_option_value('modifiable', true, { buf = bufnr })
    local first_line = vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1]
    if vim.api.nvim_buf_line_count(bufnr) == 1 and first_line == '' then
        vim.api.nvim_buf_set_lines(bufnr, 0, 1, false, new_lines)
    else
        vim.api.nvim_buf_set_lines(bufnr, -1, -1, false, new_lines)
    end
    vim.api.nvim_set_option_value('modifiable', false, { buf = bufnr })
    if win_valid() then
        vim.api.nvim_win_set_cursor(winid, { vim.api.nvim_buf_line_count(bufnr), 1 })
    end
end

--- Remember output lines of a job, so the job can be shown in the runner
--- window later, even when it does not own the window right now.
---@param state CodeRunnerJob
---@param lines string[]
local function record_output(state, lines)
    for _, line in ipairs(lines) do
        state.output[#state.output + 1] = line
    end
    local extra = #state.output - OUTPUT_LIMIT
    if extra > 0 then
        state.output = vim.list_slice(state.output, extra + 1)
    end
end

--- Record output of a job and print it when the job owns the runner window.
---@param state CodeRunnerJob
---@param lines string[]
local function append_output(state, lines)
    if not state.show or #lines == 0 then
        return
    end
    record_output(state, lines)
    if displayed(state) then
        write_lines(lines)
        update_statusline()
    end
end

---@param spec table
---@param data string[]
---@return string[]
local function transform(spec, data)
    if not vim.is_callable(spec.transform) then
        return data
    end
    local out = {}
    for i, line in ipairs(data) do
        local ok, res = pcall(spec.transform, line)
        out[i] = ok and res or line
    end
    return out
end

---@param state CodeRunnerJob
---@param code integer
---@param signal integer
---@return string[]
local function done_lines(state, code, signal)
    local elapsed = util.trim(vim.fn.reltimestr(vim.fn.reltime(state.start_time)))
    return {
        '',
        '[Done] exited with code='
            .. code
            .. ', signal='
            .. signal
            .. ' in '
            .. elapsed
            .. ' seconds',
    }
end

---@param exe? string|string[]|fun(): string|string[]
---@return string[]
local function resolve_exe(exe)
    if vim.is_callable(exe) then
        local ok, res = pcall(exe)
        if not ok then
            logger.warn('failed to resolve exe: ' .. tostring(res))
            return {}
        end
        exe = res
    end
    if type(exe) == 'string' then
        return { exe }
    end
    if type(exe) == 'table' then
        return merge_list(exe)
    end
    return {}
end

---@param spec table
---@param file string
---@return string[]
local function build_cmd(spec, file)
    local cmd = resolve_exe(spec.exe)
    cmd = merge_list(cmd, spec.opt)
    if not spec.usestdin and file ~= '' then
        cmd = merge_list(cmd, { file })
    end
    cmd = merge_list(cmd, spec.args)
    return cmd
end

---@param spec table
---@param target string
---@param file string
---@return string[]
local function build_compile_cmd(spec, target, file)
    local cmd = resolve_exe(spec.exe)
    cmd = merge_list(cmd, spec.opt)
    local targetopt = spec.targetopt
    if targetopt == nil then
        targetopt = '-o'
    end
    if targetopt ~= false and targetopt ~= '' then
        cmd = merge_list(cmd, { targetopt })
    end
    cmd = merge_list(cmd, { target })
    if not spec.usestdin and file ~= '' then
        cmd = merge_list(cmd, { file })
    end
    cmd = merge_list(cmd, spec.args)
    return cmd
end

---@param cmd string|string[]
---@param spec table
---@return string
local function display_cmd(cmd, spec)
    local str
    if type(cmd) == 'table' then
        str = table.concat(cmd, ' ')
    else
        str = tostring(cmd)
    end
    if spec.usestdin then
        str = str .. ' < stdin'
    end
    return str
end

---@param real_id integer job.nvim job id
---@param spec table
local function send_stdin(real_id, spec)
    local range = spec.range or { 1, '$' }
    local text
    if type(spec.file) == 'string' and spec.file ~= '' then
        text = vim.fn.readfile(spec.file, '')
    else
        text = vim.fn.getline(range[1], range[2])
    end
    job.send(real_id, text)
    job.chanclose(real_id, 'stdin')
end

--- Start one job and track its state.
---
--- {alias_id} makes the new job reuse the logical id of a previous job, so a
--- two-step runner keeps one stable id for its whole lifetime. The output of
--- the previous job is kept, so the window keeps the compile output.
---@param cmd string|string[]
---@param spec table
---@param after_exit? fun(code: integer, signal: integer): boolean return true when a next step started
---@param alias_id? integer
---@return integer logical runner id, or a negative/zero value on failure
local function start_job(cmd, spec, after_exit, alias_id)
    local state = {
        id = 0,
        real_id = 0,
        cmd = display_cmd(cmd, spec),
        keep = spec.keep == true,
        show = spec.show == true,
        output = {},
        start_time = vim.fn.reltime(),
        is_running = true,
        has_errors = false,
    }

    local function detach()
        if jobs[state.id] == state then
            jobs[state.id] = nil
        end
        if real_jobs[state.real_id] == state then
            real_jobs[state.real_id] = nil
        end
    end

    local function on_stdout(id, data)
        if real_jobs[id] ~= state then
            return
        end
        data = transform(spec, data)
        append_output(state, data)
        if vim.is_callable(spec.on_stdout) then
            pcall(spec.on_stdout, data)
        end
    end

    local function on_stderr(id, data)
        if real_jobs[id] ~= state then
            return
        end
        state.has_errors = true
        data = transform(spec, data)
        append_output(state, data)
        if vim.is_callable(spec.on_stderr) then
            pcall(spec.on_stderr, data)
        end
    end

    local function on_exit(id, code, signal)
        if real_jobs[id] ~= state then
            return
        end
        state.is_running = false
        real_jobs[id] = nil
        if after_exit and after_exit(code, signal) then
            -- the next step has registered itself, drop the finished one
            if jobs[state.id] == state then
                jobs[state.id] = nil
            end
            return
        end
        detach()
        done_count = done_count + 1
        append_output(state, done_lines(state, code, signal))
        if win_owner == state.id then
            win_owner = 0
        end
        if fg_jobid == state.id then
            fg_jobid = 0
        end
        if vim.is_callable(spec.on_exit) then
            pcall(spec.on_exit, code, signal)
        end
    end

    local opts = {
        on_stdout = on_stdout,
        on_stderr = on_stderr,
        on_exit = on_exit,
    }
    if spec.cwd then
        opts.cwd = spec.cwd
    end
    if spec.env then
        opts.env = spec.env
    end
    if spec.encoding then
        opts.encoding = spec.encoding
    end
    local real_id = job.start(cmd, opts)
    if real_id <= 0 then
        return real_id
    end
    state.real_id = real_id
    state.id = alias_id or real_id
    if alias_id then
        local prev = jobs[alias_id]
        if prev and prev.show and state.show then
            record_output(state, prev.output)
        end
    end
    jobs[state.id] = state
    real_jobs[real_id] = state
    if not state.keep then
        fg_jobid = state.id
    end
    if state.show and (not state.keep or win_owner == 0) then
        -- a kept job only takes the window when no other job owns it
        win_owner = state.id
    end
    append_output(state, spec.header or {})
    if spec.usestdin then
        send_stdin(real_id, spec)
    end
    return state.id
end

---@param cmd string|string[]
---@param id integer job id returned by job.start
---@param spec table
---@return integer id
local function report_job_error(cmd, id, spec)
    local msg
    if id == 0 then
        msg = 'invalid runner command'
    elseif id == -2 then
        msg = 'cwd is not a directory'
    else
        local exe = type(cmd) == 'table' and (cmd[1] or '') or tostring(cmd)
        msg = exe .. ' is not executable, make sure ' .. exe .. ' is in your PATH'
    end
    if spec.show and win_owner == 0 and buf_valid() then
        write_lines(spec.header or {})
        write_lines({ '', '[Error] ' .. msg })
        update_statusline()
    else
        vim.notify('code-runner: ' .. msg, vim.log.levels.ERROR)
    end
    return id
end

--- Resolve the file path passed to the command.
---@param runner string|table
---@param opts table
---@return string
local function resolve_file(runner, opts)
    local file = opts.file
    if file == nil and type(runner) == 'table' then
        file = runner.file
    end
    if file == false then
        return ''
    end
    if type(file) == 'string' and file ~= '' then
        return file
    end
    return vim.fn.bufname('%')
end

--- Run a single runner spec.
---@param runner table
---@param opts table
---@return integer
local function run_spec(runner, opts)
    local file = resolve_file(runner, opts)
    local spec = extend(extend(runner, opts), { file = file })
    local cmd = build_cmd(spec, file)
    local display = display_cmd(cmd, spec)
    logger.info('   cmd:' .. display)
    if spec.show then
        spec.header = { '[Running] ' .. display, '', string.rep('-', 20) }
    end
    local id = start_job(cmd, spec)
    if id <= 0 then
        return report_job_error(cmd, id, spec)
    end
    return id
end

--- Run a two-step runner spec: `{ compile_spec, run_spec }`.
---@param runner table
---@param opts table
---@return integer
local function run_two_step(runner, opts)
    local compile_spec = runner[1]
    local run_spec_raw = runner[2]
    if type(compile_spec) ~= 'table' then
        vim.notify('code-runner: invalid compile spec', vim.log.levels.WARN)
        return 0
    end

    local file = resolve_file(compile_spec, opts)
    local spec = extend(extend(compile_spec, opts), { file = file })

    local target = util.unify_path(vim.fn.tempname(), ':p')
    local dir = vim.fn.fnamemodify(target, ':h')
    if vim.fn.isdirectory(dir) == 0 then
        vim.fn.mkdir(dir, 'p')
    end

    local cmd = build_compile_cmd(spec, target, file)
    local display = display_cmd(cmd, spec)
    logger.debug('compile cmd:' .. display)
    if spec.show then
        spec.header = {
            '[Compile] ' .. display,
            '[Running] ' .. target,
            '',
            string.rep('-', 20),
        }
    end

    ---@type integer
    local compile_id = 0

    local function after_compile(code, signal)
        if code ~= 0 or signal ~= 0 then
            return false
        end
        local run_spec_tbl
        local run_cmd
        if type(run_spec_raw) == 'table' then
            run_spec_tbl = extend(extend(run_spec_raw, opts), { file = target })
            run_cmd = build_cmd(run_spec_tbl, target)
        else
            run_spec_tbl = extend(opts, { file = target, usestdin = false })
            run_cmd = { target }
        end
        local id = start_job(run_cmd, run_spec_tbl, nil, compile_id)
        if id <= 0 then
            report_job_error(run_cmd, id, run_spec_tbl)
            return false
        end
        return true
    end

    compile_id = start_job(cmd, spec, after_compile)
    if compile_id <= 0 then
        return report_job_error(cmd, compile_id, spec)
    end
    return compile_id
end

---@param runner string|table runner spec
---@param opts table per-call overrides
---@return integer
local function dispatch(runner, opts)
    if type(runner) == 'string' then
        local file = resolve_file(runner, opts)
        local cmd = runner
        if file ~= '' then
            -- string runner is a vim.fn.printf format, %s is replaced with the file path
            local ok, res = pcall(vim.fn.printf, runner, file)
            if ok and type(res) == 'string' then
                cmd = res
            end
        end
        logger.info('   cmd:' .. cmd)
        local spec = extend(opts, { file = file })
        if spec.show then
            spec.header = { '[Running] ' .. cmd, '', string.rep('-', 20) }
        end
        local id = start_job(cmd, spec)
        if id <= 0 then
            return report_job_error(cmd, id, spec)
        end
        return id
    end
    if vim.islist(runner) and #runner >= 1 then
        return run_two_step(runner, opts)
    end
    return run_spec(runner, opts)
end

--- Open the runner window and execute a runner spec.
---
--- {spec} can be:
--- - `string`: shell command, `%s` is replaced with the file path
--- - `table`: runner spec, see README
--- - `{ compile_spec, run_spec }`: two-step runner, the compiled target is
---   executed after compilation succeeds
--- - `nil`: use the runner registered for the filetype of current buffer
---
--- {opts} holds per-call overrides: `file`, `cwd`, `env`, `args`, `usestdin`,
--- `range`, `transform`, `encoding`, `on_stdout`, `on_stderr`, `on_exit`,
--- `keep`, `show`.
---
--- `keep = true` keeps the job alive when the next `open()` is called, `show =
--- false` runs the job without writing to the runner window. `keep` defaults to
--- `false` and `show` to `true`.
---
--- The runner window has a single owner: a job started with `keep = true` only
--- displays when the window is free, which means no other live job owns it. A
--- job started with `keep = false` always takes the window over. The output of
--- every `show` job is recorded, so `focus()` can bring it to the window later.
---
---@param spec? string|table
---@param opts? table
---@return integer job id, use it with stop()
function M.open(spec, opts)
    opts = opts or {}
    local runner = spec
    if runner == nil then
        runner = runners[vim.bo.filetype]
    end
    if vim.fn.empty(runner) == 1 then
        vim.notify(
            'code-runner: no runner configured for filetype=' .. vim.bo.filetype,
            vim.log.levels.WARN
        )
        return 0
    end
    if type(runner) ~= 'string' and type(runner) ~= 'table' then
        vim.notify(
            'code-runner: invalid runner for filetype=' .. vim.bo.filetype,
            vim.log.levels.WARN
        )
        return 0
    end
    local keep = opts.keep
    if keep == nil and type(runner) == 'table' then
        keep = runner.keep
    end
    keep = keep == true
    local show = opts.show
    if show == nil and type(runner) == 'table' then
        show = runner.show
    end
    if show == nil then
        show = true
    end
    show = show == true

    if not keep then
        -- only the replaceable job is stopped, kept jobs stay alive
        discard_foreground()
        if show then
            reset_output()
            open_win()
        else
            delete_window()
        end
    else
        -- a kept job records its output, but it only displays when the window
        -- is free, it never takes the window of another job over
        if show and win_owner == 0 then
            reset_output()
            open_win()
        end
    end

    logger.debug('runner is:\n' .. vim.inspect(runner))
    logger.debug('opt is:\n' .. vim.inspect(opts))
    local id = dispatch(runner, extend(opts, { keep = keep, show = show }))
    update_statusline()
    return id
end

--- Pick a file via OS dialog and run the runner of its filetype.
function M.select_file()
    local file = ''
    if vim.uv.os_uname().sysname == 'Windows_NT' then
        -- powershell command output has a trailing newline, so trim it
        file = util.trim(vim.fn.system({
            'powershell',
            "Add-Type -AssemblyName System.windows.forms|Out-Null;$f=New-Object System.Windows.Forms.OpenFileDialog;$f.Filter='Model Files All files (*.*)|*.*';$f.showHelp=$true;$f.ShowDialog()|Out-Null;$f.FileName",
        }))
    else
        file = util.trim(vim.fn.input({ prompt = 'File: ', completion = 'file' }))
    end
    if file == '' then
        logger.debug('failed to get selected filename')
        return
    end
    logger.debug('selected file is:' .. file)
    local ft = vim.filetype.match({ filename = file })
    if not ft then
        vim.notify('code-runner: failed to detect filetype of ' .. file, vim.log.levels.WARN)
        return
    end
    local runner = runners[ft]
    if vim.fn.empty(runner) == 1 then
        vim.notify('code-runner: no runner configured for filetype=' .. ft, vim.log.levels.WARN)
        return
    end
    M.open(runner, { file = file })
end

---@param ft string
---@return string|table
function M.get(ft)
    return runners[ft] or ''
end

--- Bring a job back to the runner window.
---
--- Only jobs started with `show = true` record their output, so only they can
--- be focused. Focusing replaces the foreground job exactly like `open()`
--- does: a job which owns the runner window without `keep = true` is stopped,
--- and so is the replaceable foreground job, unless it is the focused one.
---
---@param id integer job id returned by open()
---@return boolean true when the job is shown in the runner window
function M.focus(id)
    local state = jobs[id]
    if not state then
        return false
    end
    if not state.show then
        vim.notify(
            'code-runner: job ' .. id .. ' has no recorded output (show = false)',
            vim.log.levels.WARN
        )
        return false
    end
    if win_owner == id then
        open_win()
        return true
    end
    local owner = jobs[win_owner]
    if owner and owner.id ~= id and not owner.keep then
        -- the job in the runner window is replaced by the focused one
        discard_job(owner)
    end
    if fg_jobid ~= 0 and fg_jobid ~= id then
        discard_foreground()
    end
    win_owner = id
    -- a kept job is not replaceable, it does not become the foreground job
    fg_jobid = state.keep and 0 or id
    open_win()
    reset_output()
    write_lines(state.output)
    update_statusline()
    return true
end

---@class CodeRunnerJobInfo
---@field id integer
---@field cmd string
---@field keep boolean
---@field show boolean
---@field current boolean true when the job owns the runner window
---@field is_running boolean
---@field has_errors boolean

--- List the live jobs.
---@return CodeRunnerJobInfo[]
function M.jobs()
    local list = {}
    for _, state in pairs(jobs) do
        table.insert(list, {
            id = state.id,
            cmd = state.cmd,
            keep = state.keep,
            show = state.show,
            current = win_owner == state.id,
            is_running = state.is_running,
            has_errors = state.has_errors,
        })
    end
    table.sort(list, function(a, b)
        return a.id < b.id
    end)
    return list
end

--- Stop a job. When {id} is omitted, all live jobs are stopped.
---@param id? integer job id returned by open()
function M.stop(id)
    if id == nil then
        for _, state in pairs(jobs) do
            if state.is_running then
                logger.debug('stop runner:' .. state.real_id)
                job.stop(state.real_id, 15)
            end
        end
        return
    end
    local state = jobs[id]
    if state and state.is_running then
        logger.debug('stop runner:' .. state.real_id)
        job.stop(state.real_id, 15)
    end
end

---@return string
function M.status()
    local running = 0
    for _, state in pairs(jobs) do
        if state.is_running then
            running = running + 1
        end
    end
    return string.format(' %d running, %d done', running, done_count)
end

--- Close the runner window. Jobs started with `keep = true` keep running,
--- use `stop()` to stop them.
function M.close()
    close_win()
end

---@param opt? table
function M.setup(opt)
    opt = opt or {}
    if opt.runners then
        for ft, runner in pairs(opt.runners) do
            if type(runner) == 'string' or type(runner) == 'table' then
                runners[ft] = runner
            else
                logger.warn('invalid runner for filetype=' .. ft)
            end
        end
    end
    if opt.enter_win ~= nil then
        enter_win = opt.enter_win
    elseif opt.enter ~= nil then
        enter_win = opt.enter
    end
end

return M

