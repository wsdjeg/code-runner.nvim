-- test/open_spec.lua
local lu = require('luaunit')
local code_runner = require('code-runner')

TestOpen = {}

function TestOpen:setUp()
    code_runner.setup({
        runners = {
            lua = { exe = 'lua', opt = { '-' }, usestdin = true },
            python = 'python3 %s',
        },
        enter_win = false,
    })
end

function TestOpen:tearDown()
    code_runner.close()
end

---@return integer|nil
local function runner_bufnr()
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_valid(b) and vim.bo[b].filetype == 'nvim-code-runner' then
            return b
        end
    end
end

function TestOpen:testOpenStringRunner()
    local ok = pcall(code_runner.open, 'echo %s')
    lu.assertTrue(ok)
end

function TestOpen:testOpenTableRunner()
    local ok = pcall(code_runner.open, { exe = 'echo', opt = { 'hello' } })
    lu.assertTrue(ok)
end

function TestOpen:testOpenExeFunction()
    local ok = pcall(code_runner.open, {
        exe = function()
            return { 'echo', 'from-func' }
        end,
    })
    lu.assertTrue(ok)
end

function TestOpen:testOpenWithOptsOverride()
    local ok = pcall(code_runner.open, { exe = 'echo', opt = { 'a' } }, { file = false })
    lu.assertTrue(ok)
end

function TestOpen:testOpenStringRunnerWithFileOpt()
    local ok = pcall(code_runner.open, 'echo %s', { file = '/tmp/foo.lua' })
    lu.assertTrue(ok)
end

function TestOpen:testOpenDoesNotMutateRegisteredRunner()
    local runner = code_runner.get('lua')
    runner.usestdin = true
    pcall(code_runner.open, runner, { usestdin = false, file = false })
    lu.assertEquals(code_runner.get('lua').usestdin, true)
end

function TestOpen:testOpenTwoStepRunner()
    local ok = pcall(code_runner.open, {
        { exe = 'echo', opt = { 'compile' }, targetopt = false },
        { exe = 'echo', opt = { 'run' } },
    })
    lu.assertTrue(ok)
end

function TestOpen:testOpenNonExecutableCommandShowsError()
    local ok = pcall(code_runner.open, { exe = 'definitely-not-a-real-binary-xyz' })
    lu.assertTrue(ok)
    local buf = runner_bufnr()
    lu.assertNotNil(buf)
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    lu.assertStrContains(table.concat(lines, '\n'), 'is not executable')
end

function TestOpen:testOpenInvalidRunnerDoesNotCrash()
    local ok = pcall(code_runner.open, 12345)
    lu.assertTrue(ok)
end

function TestOpen:testOpenEmptyRunnerDoesNotCrash()
    vim.bo.filetype = 'unknown_ft_for_open'
    local ok = pcall(code_runner.open)
    lu.assertTrue(ok)
end

function TestOpen:testOpenStringRunnerPrintsCommand()
    code_runner.open('echo hello-world')
    local buf = runner_bufnr()
    lu.assertNotNil(buf)
    local line = vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
    lu.assertStrContains(line, '[Running] echo hello-world')
end

function TestOpen:testOpenClearsPreviousOutput()
    code_runner.open('echo first-run')
    code_runner.open('echo second-run')
    local buf = runner_bufnr()
    lu.assertNotNil(buf)
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    lu.assertStrContains(table.concat(lines, '\n'), 'second-run')
    lu.assertNotStrContains(table.concat(lines, '\n'), 'first-run')
end

return TestOpen

