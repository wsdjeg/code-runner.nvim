-- test/background_spec.lua
local lu = require('luaunit')
local code_runner = require('code-runner')
local helpers = require('helpers')

TestBackground = {}

function TestBackground:setUp()
    code_runner.setup({
        runners = {
            lua = { exe = 'lua', opt = { '-' }, usestdin = true },
            python = 'python3 %s',
        },
        enter_win = false,
    })
end

function TestBackground:tearDown()
    code_runner.stop()
    code_runner.close()
    -- let the killed jobs exit
    vim.wait(500, function()
        return #code_runner.jobs() == 0
    end)
end

---@return integer|nil
local function runner_bufnr()
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_valid(b) and vim.bo[b].filetype == 'nvim-code-runner' then
            return b
        end
    end
end

---@param id integer
---@return boolean
local function is_live(id)
    for _, j in ipairs(code_runner.jobs()) do
        if j.id == id then
            return true
        end
    end
    return false
end

function TestBackground:testOpenReturnsJobId()
    local id = code_runner.open(helpers.alive_shell(), { file = false })
    lu.assertEquals(type(id), 'number')
    lu.assertTrue(id > 0)
end

function TestBackground:testOpenReturnsZeroOnInvalidRunner()
    lu.assertEquals(code_runner.open(12345), 0)
end

function TestBackground:testKeepJobSurvivesNextOpen()
    local id = code_runner.open(helpers.alive_shell(), { file = false, keep = true, show = false })
    lu.assertTrue(id > 0)
    code_runner.open('echo hello', { file = false })
    lu.assertTrue(is_live(id))
end

function TestBackground:testNonKeepJobIsReplacedByNextOpen()
    local id = code_runner.open(helpers.alive_shell(), { file = false })
    lu.assertTrue(id > 0)
    code_runner.open('echo hello', { file = false })
    lu.assertFalse(is_live(id))
end

function TestBackground:testKeepJobOutputNotWrittenIntoWindow()
    code_runner.open('echo foreground-marker', { file = false })
    local buf = runner_bufnr()
    lu.assertNotNil(buf)
    code_runner.open('echo bg-marker', { file = false, keep = true })
    vim.wait(500, function()
        return false
    end)
    local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
    lu.assertStrContains(text, 'foreground-marker')
    lu.assertNotStrContains(text, 'bg-marker')
end

--- A kept job becomes the current job when no other job owns the window.
function TestBackground:testKeptJobDisplaysWhenWindowIsFree()
    code_runner.close()
    local id = code_runner.open('echo kept-marker', { file = false, keep = true })
    lu.assertTrue(id > 0)
    local buf = runner_bufnr()
    lu.assertNotNil(buf)
    vim.wait(500, function()
        return false
    end)
    local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
    lu.assertStrContains(text, 'kept-marker')
end

function TestBackground:testKeepShowFalseDoesNotOpenWindow()
    code_runner.close()
    local id = code_runner.open(
        helpers.alive_shell(),
        { file = false, keep = true, show = false }
    )
    lu.assertTrue(id > 0)
    lu.assertEquals(runner_bufnr(), nil)
    lu.assertTrue(is_live(id))
end

function TestBackground:testShowFalseDoesNotOpenWindow()
    code_runner.close()
    local wins = #vim.api.nvim_list_wins()
    local id = code_runner.open(helpers.alive_shell(), { file = false, show = false })
    lu.assertTrue(id > 0)
    lu.assertEquals(#vim.api.nvim_list_wins(), wins)
    lu.assertNil(runner_bufnr())
end

function TestBackground:testShowFalseStillCallsCallbacks()
    local out = {}
    local exit = nil
    local id = code_runner.open({ exe = 'echo', opt = { 'bg-output' } }, {
        file = false,
        show = false,
        keep = true,
        on_stdout = function(lines)
            for _, line in ipairs(lines) do
                table.insert(out, line)
            end
        end,
        on_exit = function(code, signal)
            exit = { code = code, signal = signal }
        end,
    })
    lu.assertTrue(id > 0)
    vim.wait(3000, function()
        return exit ~= nil
    end)
    lu.assertNotNil(exit)
    lu.assertEquals(exit.code, 0)
    lu.assertEquals(exit.signal, 0)
    lu.assertStrContains(table.concat(out, '\n'), 'bg-output')
end

function TestBackground:testCallbacksReceiveLinesTable()
    local is_table = false
    local exit = nil
    code_runner.open({ exe = 'echo', opt = { 'line-check' } }, {
        file = false,
        keep = true,
        on_stdout = function(lines)
            is_table = type(lines) == 'table'
        end,
        on_exit = function(code, signal)
            exit = { code, signal }
        end,
    })
    vim.wait(3000, function()
        return exit ~= nil
    end)
    lu.assertTrue(is_table)
end

function TestBackground:testStatusCountsConcurrentJobs()
    local id1 = code_runner.open(helpers.alive_shell(), { file = false, keep = true })
    local id2 = code_runner.open(helpers.alive_shell(), { file = false, keep = true })
    lu.assertTrue(id1 > 0)
    lu.assertTrue(id2 > 0)
    lu.assertStrContains(code_runner.status(), '2 running')
end

function TestBackground:testStopSingleJob()
    local id1 = code_runner.open(helpers.alive_shell(), { file = false, keep = true })
    local id2 = code_runner.open(helpers.alive_shell(), { file = false, keep = true })
    code_runner.stop(id1)
    lu.assertTrue(vim.wait(3000, function()
        return not is_live(id1)
    end))
    lu.assertTrue(is_live(id2))
end

function TestBackground:testStopAllJobs()
    code_runner.open(helpers.alive_shell(), { file = false, keep = true })
    code_runner.open(helpers.alive_shell(), { file = false, keep = true })
    code_runner.stop()
    lu.assertTrue(vim.wait(3000, function()
        return #code_runner.jobs() == 0
    end))
    lu.assertStrContains(code_runner.status(), '0 running')
end

function TestBackground:testJobsListsJobInfo()
    -- the kept job is the current job, so it owns the runner window
    local id = code_runner.open(helpers.alive_spec(), {
        file = false,
        keep = true,
    })
    local list = code_runner.jobs()
    lu.assertEquals(#list, 1)
    lu.assertEquals(list[1].id, id)
    lu.assertEquals(list[1].keep, true)
    lu.assertEquals(list[1].show, true)
    lu.assertEquals(list[1].is_running, true)
    lu.assertStrContains(list[1].cmd, helpers.alive_cmdline())
end

function TestBackground:testKeptJobNotStoppedByClose()
    local id = code_runner.open(helpers.alive_shell(), { file = false, keep = true })
    code_runner.close()
    lu.assertTrue(is_live(id))
end

function TestBackground:testOptionsDoNotPolluteRegistry()
    local runner = code_runner.get('lua')
    code_runner.open(runner, { keep = true, show = false, file = false })
    lu.assertNil(code_runner.get('lua').keep)
    lu.assertNil(code_runner.get('lua').show)
end

function TestBackground:testRunnerSpecKeepOption()
    local spec = helpers.alive_spec()
    spec.keep = true
    spec.show = false
    local id = code_runner.open(spec, { file = false })
    lu.assertTrue(id > 0)
    code_runner.open('echo next', { file = false })
    lu.assertTrue(is_live(id))
end

function TestBackground:testOptsOverrideRunnerSpec()
    local spec = helpers.alive_spec()
    spec.keep = false
    local id = code_runner.open(spec, { file = false, keep = true, show = false })
    lu.assertTrue(id > 0)
    code_runner.open('echo next', { file = false })
    lu.assertTrue(is_live(id))
end

return TestBackground

