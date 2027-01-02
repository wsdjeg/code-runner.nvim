-- test/syntax_spec.lua
local lu = require('luaunit')
local code_runner = require('code-runner')

TestSyntax = {}

local FT = 'nvim-code-runner'

--- Lines of the probe buffer, one per kind of output the runner can write.
local PROBE_LINES = {
    '[Running] echo hello',
    '[Compile] gcc -o /tmp/x /tmp/x.c',
    '[Error] foo is not executable',
    '[Done] exited with code=0, signal=0 in 0.01 seconds',
    '[Done] exited with code=1, signal=0 in 0.01 seconds',
    '[Done] exited with code=0, signal=9 in 0.01 seconds',
    'plain output line',
    '\27[31mred\27[0m',
}

--- Expected highlighting of every probe line, as column run digests.
local EXPECTED_DIGESTS = {
    '1-9:KeyBindings 10-10:- 11-20:RunnerCmd',
    '1-9:KeyBindings 10-10:- 11-32:RunnerCmd',
    '1-7:KeyBindings 8-8:- 9-29:RunnerError',
    '1-6:DoneSucceeded 7-19:- 20-25:ExitCode 26-27:- 28-35:SignalCode 36-51:-',
    '1-6:DoneFailed 7-19:- 20-25:ExitCodeFailed 26-27:- 28-35:SignalCode 36-51:-',
    '1-6:DoneFailed 7-19:- 20-25:ExitCode 26-27:- 28-35:SignalCodeFailed 36-51:-',
    '1-17:-',
    '1-5:CodeRunnerConceal 6-8:CodeRunnerAnsi31 9-12:CodeRunnerConceal',
}

function TestSyntax:setUp()
    -- syntax highlighting is loaded by the filetype, which only happens when
    -- syntax is enabled - just like in an interactive nvim
    vim.cmd('syntax on')
    code_runner.setup({
        runners = {
            lua = { exe = 'lua', opt = { '-' }, usestdin = true },
        },
        enter_win = false,
    })
end

function TestSyntax:tearDown()
    code_runner.stop()
    code_runner.close()
end

---@return integer|nil
local function runner_bufnr()
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_valid(b) and vim.bo[b].filetype == FT then
            return b
        end
    end
end

---@param group string
---@return string? name of the group {group} links to
local function linked_to(group)
    local hl = vim.api.nvim_get_hl(0, { name = group, link = true })
    return hl and hl.link
end

---@param line integer 1-indexed line number in the current buffer
---@param col integer 1-indexed byte column
---@return string name of the syntax group at {line},{col}, '-' when none
local function group_at(line, col)
    local id = vim.fn.synID(line, col, 0)
    if id == 0 then
        return '-'
    end
    return vim.fn.synIDattr(id, 'name')
end

---@param buf integer
---@return integer syntax id at the first byte of the first line
local function first_synid(buf)
    return vim.api.nvim_buf_call(buf, function()
        return vim.fn.synID(1, 1, 0)
    end)
end

--- Run {fn} on a scratch buffer holding PROBE_LINES with its filetype set, so
--- the syntax file is loaded from the runtime like it is for the runner buffer.
---@param fn fun()
local function with_probe_buffer(fn)
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, PROBE_LINES)
    vim.api.nvim_set_option_value('filetype', FT, { buf = buf })
    -- synID() only looks at the current buffer, so go through buf_call()
    local ok, err = pcall(vim.api.nvim_buf_call, buf, fn)
    vim.api.nvim_buf_delete(buf, { force = true })
    if not ok then
        error(err)
    end
end

function TestSyntax:testRunnerBufferLoadsSyntaxFromFiletype()
    code_runner.open('echo hello')
    local buf = runner_bufnr()
    lu.assertNotNil(buf)
    -- `syntax/<filetype>.lua` is what highlights the buffer, the lua code
    -- does not install anything itself
    lu.assertEquals(vim.b[buf].current_syntax, FT)
end

function TestSyntax:testOutputMarkersGetSyntaxGroups()
    code_runner.open('echo hello')
    local buf = runner_bufnr()
    lu.assertNotNil(buf)
    lu.assertNotEquals(first_synid(buf), 0, 'the [Running] marker is not highlighted')
end

function TestSyntax:testHighlightLinksAreDefined()
    code_runner.open('echo hello')
    local expected = {
        RunnerCmd = 'Comment',
        RunnerError = 'ErrorMsg',
        KeyBindings = 'String',
        DoneSucceeded = 'String',
        DoneFailed = 'WarningMsg',
        ExitCode = 'MoreMsg',
        SignalCode = 'MoreMsg',
        ExitCodeFailed = 'WarningMsg',
        SignalCodeFailed = 'WarningMsg',
    }
    for group, link in pairs(expected) do
        lu.assertEquals(linked_to(group), link, 'highlight ' .. group .. ' is wrong')
    end
end

function TestSyntax:testSyntaxOffRemovesHighlighting()
    code_runner.open('echo hello')
    local buf = runner_bufnr()
    lu.assertNotNil(buf)
    lu.assertNotEquals(first_synid(buf), 0)

    vim.api.nvim_buf_call(buf, function()
        vim.cmd('syntax off')
    end)

    lu.assertIsNil(vim.b[buf].current_syntax)
    lu.assertEquals(first_synid(buf), 0, ':syntax off leaves highlighting behind')
end

function TestSyntax:testSyntaxOnAgainReloadsHighlighting()
    code_runner.open('echo hello')
    local buf = runner_bufnr()
    lu.assertNotNil(buf)

    vim.api.nvim_buf_call(buf, function()
        vim.cmd('syntax off')
        vim.cmd('syntax on')
    end)

    lu.assertEquals(vim.b[buf].current_syntax, FT)
    lu.assertNotEquals(first_synid(buf), 0)
end

function TestSyntax:testGroupsCoveredPerColumn()
    with_probe_buffer(function()
        for i, line in ipairs(PROBE_LINES) do
            local runs = {}
            local start, current = 1, group_at(i, 1)
            for col = 2, #line + 1 do
                local name = col <= #line and group_at(i, col) or nil
                if name ~= current then
                    runs[#runs + 1] = ('%d-%d:%s'):format(start, col - 1, current)
                    start, current = col, name
                end
            end
            lu.assertEquals(
                table.concat(runs, ' '),
                EXPECTED_DIGESTS[i],
                ('highlighting of line %d (%q) is wrong'):format(i, line)
            )
        end
    end)
end

return TestSyntax

