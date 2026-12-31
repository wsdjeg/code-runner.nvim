local M = {}

---@type table<string, string|table>
local runners = {}

local logger = require('code-runner.logger')
local job = require('job')
local util = require('code-runner.utils')

---@type boolean
local enter_win = false

---@type integer
local bufnr = -1
---@type integer
local winid = -1
---@type integer
local jobid = 0
---@type integer
local done_count = 0
---@type any
local start_time = nil

local run_status = {
    is_running = false,
    has_errors = false,
    exit_code = 0,
    exit_signal = 0,
}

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

local function update_statusline()
    if win_valid() then
        vim.cmd.redrawstatus({ bang = true })
    end
end

local function stop_runner()
    if run_status.is_running then
        run_status.is_running = false
        if jobid > 0 then
            logger.debug('stop runner:' .. jobid)
            job.stop(jobid)
        end
    end
end

local function close_win()
    stop_runner()
    if buf_valid() then
        vim.cmd.bdelete(bufnr)
    end
    bufnr = -1
    winid = -1
end

local function insert()
    vim.fn.inputsave()
    local input = vim.fn.input('input >')
    if vim.fn.empty(input) == 0 and run_status.is_running and jobid > 0 then
        job.send(jobid, input)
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
    vim.keymap.set('n', 'q', close_win, { buffer = bufnr })
    vim.keymap.set('n', 'i', insert, { buffer = bufnr })
    vim.keymap.set('n', '<C-c>', stop_runner, { buffer = bufnr })
    local augroup = vim.api.nvim_create_augroup('spacevim_runner', { clear = true })
    vim.api.nvim_create_autocmd('BufWipeout', {
        group = augroup,
        buffer = bufnr,
        callback = function()
            stop_runner()
            bufnr = -1
            winid = -1
        end,
    })
end

--- Remove all output of the previous run.
local function reset_output()
    jobid = 0
    run_status = {
        is_running = false,
        has_errors = false,
        exit_code = 0,
        exit_signal = 0,
    }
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

---@param code integer
---@param signal integer
local function finish(code, signal)
    run_status.is_running = false
    run_status.exit_code = code
    run_status.exit_signal = signal
    done_count = done_count + 1
    local elapsed = '0'
    if start_time then
        elapsed = util.trim(vim.fn.reltimestr(vim.fn.reltime(start_time)))
    end
    write_lines({
        '',
        '[Done] exited with code=' .. code .. ', signal=' .. signal .. ' in ' .. elapsed .. ' seconds',
    })
    update_statusline()
end

--- Build the job callbacks for one job of {spec}.
---@param spec table merged runner spec of the job
---@param after_exit? fun(code: integer, signal: integer): boolean return true when a next step started
---@return table
local function job_callbacks(spec, after_exit)
    return {
        on_stdout = function(id, data)
            if id ~= jobid then
                return
            end
            data = transform(spec, data)
            write_lines(data)
            if vim.is_callable(spec.on_stdout) then
                spec.on_stdout(data)
            end
            update_statusline()
        end,
        on_stderr = function(id, data)
            if id ~= jobid then
                return
            end
            run_status.has_errors = true
            data = transform(spec, data)
            write_lines(data)
            if vim.is_callable(spec.on_stderr) then
                spec.on_stderr(data)
            end
            update_statusline()
        end,
        on_exit = function(id, code, signal)
            if id ~= jobid then
                return
            end
            if after_exit and after_exit(code, signal) then
                return
            end
            finish(code, signal)
            if vim.is_callable(spec.on_exit) then
                spec.on_exit(code, signal)
            end
        end,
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

---@param spec table
local function send_stdin(spec)
    local range = spec.range or { 1, '$' }
    local text
    if type(spec.file) == 'string' and spec.file ~= '' then
        text = vim.fn.readfile(spec.file, '')
    else
        text = vim.fn.getline(range[1], range[2])
    end
    job.send(jobid, text)
    job.chanclose(jobid, 'stdin')
end

---@param cmd string|string[]
---@param spec table
---@param callbacks table
---@return integer
local function start_job(cmd, spec, callbacks)
    local opts = {
        on_stdout = callbacks.on_stdout,
        on_stderr = callbacks.on_stderr,
        on_exit = callbacks.on_exit,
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
    jobid = job.start(cmd, opts)
    if jobid > 0 then
        run_status = {
            is_running = true,
            has_errors = false,
            exit_code = 0,
            exit_signal = 0,
        }
        if spec.usestdin then
            send_stdin(spec)
        end
    end
    return jobid
end

---@param cmd string|string[]
---@param id integer job id returned by job.start
local function report_job_error(cmd, id)
    if id == 0 then
        write_lines({ '', '[Error] invalid runner command' })
        return
    end
    if id == -2 then
        write_lines({ '', '[Error] cwd is not a directory' })
        return
    end
    local exe = type(cmd) == 'table' and (cmd[1] or '') or tostring(cmd)
    write_lines({
        '',
        '[Error] ' .. exe .. ' is not executable, make sure ' .. exe .. ' is in your PATH',
    })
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
local function run_spec(runner, opts)
    local file = resolve_file(runner, opts)
    local spec = extend(extend(runner, opts), { file = file })
    local cmd = build_cmd(spec, file)
    local display = display_cmd(cmd, spec)
    logger.info('   cmd:' .. display)
    write_lines({ '[Running] ' .. display, '', string.rep('-', 20) })
    local id = start_job(cmd, spec, job_callbacks(spec))
    if id <= 0 then
        report_job_error(cmd, id)
    end
end

--- Run a two-step runner spec: `{ compile_spec, run_spec }`.
---@param runner table
---@param opts table
local function run_two_step(runner, opts)
    local compile_spec = runner[1]
    local run_spec_raw = runner[2]
    if type(compile_spec) ~= 'table' then
        vim.notify('code-runner: invalid compile spec', vim.log.levels.WARN)
        return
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
    write_lines({
        '[Compile] ' .. display,
        '[Running] ' .. target,
        '',
        string.rep('-', 20),
    })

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
        local id = start_job(run_cmd, run_spec_tbl, job_callbacks(run_spec_tbl))
        if id <= 0 then
            report_job_error(run_cmd, id)
            return false
        end
        return true
    end

    local id = start_job(cmd, spec, job_callbacks(spec, after_compile))
    if id <= 0 then
        report_job_error(cmd, id)
    end
end

---@param runner string|table runner spec
---@param opts table per-call overrides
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
        write_lines({ '[Running] ' .. cmd, '', string.rep('-', 20) })
        local spec = extend(opts, { file = file })
        local id = start_job(cmd, spec, job_callbacks(spec))
        if id <= 0 then
            report_job_error(cmd, id)
        end
        return
    end
    if vim.islist(runner) and #runner >= 1 then
        run_two_step(runner, opts)
        return
    end
    run_spec(runner, opts)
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
--- `range`, `transform`, `encoding`, `on_stdout`, `on_stderr`, `on_exit`.
---@param spec? string|table
---@param opts? table
function M.open(spec, opts)
    stop_runner()
    reset_output()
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
        return
    end
    if type(runner) ~= 'string' and type(runner) ~= 'table' then
        vim.notify(
            'code-runner: invalid runner for filetype=' .. vim.bo.filetype,
            vim.log.levels.WARN
        )
        return
    end
    logger.debug('runner is:\n' .. vim.inspect(runner))
    logger.debug('opt is:\n' .. vim.inspect(opts))
    start_time = vim.fn.reltime()
    open_win()
    dispatch(runner, opts)
    update_statusline()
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
        vim.notify(
            'code-runner: failed to detect filetype of ' .. file,
            vim.log.levels.WARN
        )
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

---@return string
function M.status()
    return string.format(' %d running, %d done', run_status.is_running and 1 or 0, done_count)
end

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

