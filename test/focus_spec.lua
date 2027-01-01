-- test/focus_spec.lua
local lu = require('luaunit')
local code_runner = require('code-runner')
local helpers = require('helpers')

TestFocus = {}

function TestFocus:setUp()
    code_runner.setup({
        runners = {
            lua = { exe = 'lua', opt = { '-' }, usestdin = true },
            python = 'python3 %s',
        },
        enter_win = false,
    })
end

function TestFocus:tearDown()
    code_runner.stop()
    code_runner.close()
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

---@return string
local function runner_text()
    local buf = runner_bufnr()
    if not buf then
        return ''
    end
    return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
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

---@param id integer
---@return boolean
local function is_current(id)
    for _, j in ipairs(code_runner.jobs()) do
        if j.id == id then
            return j.current
        end
    end
    return false
end

--- Wait until the runner buffer contains {marker}.
---@param marker string
local function wait_for_text(marker)
    vim.wait(3000, function()
        return runner_text():find(marker, 1, true) ~= nil
    end)
end

function TestFocus:testJobOutputIsRecordedWhileHidden()
    -- the foreground job stays alive, so it keeps owning the window
    local fg = code_runner.open(helpers.alive_shell('fg-marker'), { file = false })
    wait_for_text('fg-marker')
    local kept = code_runner.open(helpers.alive_shell('bg-marker'), {
        file = false,
        keep = true,
        show = true,
    })
    lu.assertTrue(kept > 0)
    lu.assertTrue(is_live(fg))
    -- the kept job does not own the window, so its output is only recorded
    lu.assertFalse(is_current(kept))
    vim.wait(500, function()
        return false
    end)
    lu.assertNotStrContains(runner_text(), 'bg-marker')
    -- ...but focusing it brings the recorded output back
    lu.assertTrue(code_runner.focus(kept))
    lu.assertStrContains(runner_text(), 'bg-marker')
    lu.assertNotStrContains(runner_text(), 'fg-marker')
    lu.assertTrue(is_current(kept))
end

function TestFocus:testFocusKeepsJobRunning()
    local kept = code_runner.open(helpers.alive_shell(), { file = false, keep = true })
    lu.assertTrue(kept > 0)
    code_runner.open(helpers.alive_shell('other'), { file = false })
    lu.assertTrue(code_runner.focus(kept))
    lu.assertTrue(is_live(kept))
    lu.assertStrContains(runner_text(), '[Running] ' .. helpers.alive_shell())
end

--- Focusing a kept job takes the window over, the kept job which owned it
--- keeps running.
function TestFocus:testFocusBetweenTwoKeptJobs()
    local first = code_runner.open(helpers.alive_shell('first-marker'), {
        file = false,
        keep = true,
    })
    wait_for_text('first-marker')
    local second = code_runner.open(helpers.alive_shell('second-marker'), {
        file = false,
        keep = true,
    })
    vim.wait(500, function()
        return false
    end)
    lu.assertTrue(is_live(second))
    lu.assertTrue(code_runner.focus(second))
    lu.assertStrContains(runner_text(), 'second-marker')
    lu.assertTrue(is_current(second))
    lu.assertTrue(is_live(first))
    -- back to the first one
    lu.assertTrue(code_runner.focus(first))
    lu.assertStrContains(runner_text(), 'first-marker')
    lu.assertTrue(is_live(second))
end

function TestFocus:testFocusStopsNonKeptForegroundJob()
    local fg = code_runner.open(helpers.alive_shell(), { file = false })
    lu.assertTrue(fg > 0)
    lu.assertTrue(is_current(fg))
    local kept = code_runner.open(helpers.alive_shell(), {
        file = false,
        keep = true,
        show = true,
    })
    lu.assertTrue(kept > 0)
    lu.assertTrue(code_runner.focus(kept))
    -- the foreground job is not kept, so focusing replaces and stops it
    lu.assertTrue(vim.wait(3000, function()
        return not is_live(fg)
    end))
    lu.assertTrue(is_live(kept))
end

function TestFocus:testFocusOnCurrentJobIsNoop()
    local id = code_runner.open(helpers.alive_shell(), { file = false })
    lu.assertTrue(is_current(id))
    lu.assertTrue(code_runner.focus(id))
    lu.assertTrue(is_live(id))
    lu.assertTrue(is_current(id))
    lu.assertStrContains(runner_text(), '[Running] ' .. helpers.alive_shell())
end

function TestFocus:testFocusUnknownJobReturnsFalse()
    lu.assertFalse(code_runner.focus(987654))
end

function TestFocus:testFocusJobWithoutShowReturnsFalse()
    local id = code_runner.open(helpers.alive_shell(), {
        file = false,
        keep = true,
        show = false,
    })
    lu.assertTrue(id > 0)
    lu.assertFalse(code_runner.focus(id))
    lu.assertTrue(is_live(id))
end

--- A focused kept job is still kept: the next open() does not stop it.
function TestFocus:testFocusedKeptJobSurvivesNextOpen()
    local fg = code_runner.open(helpers.alive_shell(), { file = false })
    local kept = code_runner.open(helpers.alive_shell(), { file = false, keep = true })
    lu.assertTrue(code_runner.focus(kept))
    lu.assertTrue(vim.wait(3000, function()
        return not is_live(fg)
    end))
    code_runner.open(helpers.alive_shell('next'), { file = false })
    lu.assertTrue(is_live(kept))
end

function TestFocus:testFocusOpensWindowAfterClose()
    local id = code_runner.open(helpers.alive_shell('after-close'), {
        file = false,
        keep = true,
    })
    wait_for_text('after-close')
    code_runner.close()
    lu.assertNil(runner_bufnr())
    lu.assertTrue(is_live(id))
    lu.assertTrue(code_runner.focus(id))
    lu.assertStrContains(runner_text(), 'after-close')
end

function TestFocus:testJobsReportsCurrentField()
    local fg = code_runner.open(helpers.alive_shell(), { file = false })
    local list = code_runner.jobs()
    lu.assertEquals(#list, 1)
    lu.assertEquals(list[1].id, fg)
    lu.assertEquals(list[1].current, true)
    local kept = code_runner.open(helpers.alive_shell(), { file = false, keep = true })
    local found = false
    for _, j in ipairs(code_runner.jobs()) do
        if j.id == kept then
            found = true
            lu.assertEquals(j.current, false)
            lu.assertEquals(j.show, true)
        end
    end
    lu.assertTrue(found)
end

return TestFocus

