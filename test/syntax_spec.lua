-- test/syntax_spec.lua
local lu = require('luaunit')
local code_runner = require('code-runner')

TestSyntax = {}

function TestSyntax:setUp()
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
        if vim.api.nvim_buf_is_valid(b) and vim.bo[b].filetype == 'nvim-code-runner' then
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

function TestSyntax:testRunnerBufferIsHighlightedFromLua()
    code_runner.open('echo hello')
    local buf = runner_bufnr()
    lu.assertNotNil(buf)
    -- no runtime syntax file is needed any more, lua marks the buffer itself
    lu.assertEquals(vim.b[buf].current_syntax, 'nvim-code-runner')
end

function TestSyntax:testOutputMarkersGetSyntaxGroups()
    code_runner.open('echo hello')
    local buf = runner_bufnr()
    lu.assertNotNil(buf)
    local id = vim.api.nvim_buf_call(buf, function()
        return vim.fn.synID(1, 1, 0)
    end)
    lu.assertNotEquals(id, 0, 'the [Running] marker is not highlighted')
end

function TestSyntax:testHighlightLinksAreDefined()
    code_runner.open('echo hello')
    local expected = {
        RunnerCmd = 'Comment',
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

function TestSyntax:testSetupIsIdempotent()
    local syntax = require('code-runner.syntax')
    code_runner.open('echo hello')
    local buf = runner_bufnr()
    lu.assertNotNil(buf)
    -- calling setup again must not raise, nor drop the highlighting
    local ok = pcall(syntax.setup, buf)
    lu.assertTrue(ok)
    lu.assertEquals(vim.b[buf].current_syntax, 'nvim-code-runner')
    local id = vim.api.nvim_buf_call(buf, function()
        return vim.fn.synID(1, 1, 0)
    end)
    lu.assertNotEquals(id, 0)
end

return TestSyntax

