-- test/picker_spec.lua
local lu = require('luaunit')
local code_runner = require('code-runner')
local helpers = require('helpers')
local source = require('picker.sources.code-runner')

TestPickerSource = {}

function TestPickerSource:setUp()
    code_runner.setup({
        runners = {
            lua = { exe = 'lua', opt = { '-' }, usestdin = true },
        },
        enter_win = false,
    })
end

function TestPickerSource:tearDown()
    code_runner.stop()
    code_runner.close()
    vim.wait(500, function()
        return #code_runner.jobs() == 0
    end)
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

---@param id integer
---@return PickerItem|nil
local function entry_of(id)
    for _, item in ipairs(source.get()) do
        if item.value.id == id then
            return item
        end
    end
end

function TestPickerSource:testGetListsEveryLiveJob()
    local id1 = code_runner.open(helpers.alive_shell(), { file = false })
    local id2 = code_runner.open(helpers.alive_shell(), { file = false, keep = true })
    local items = source.get()
    lu.assertEquals(#items, 2)
    lu.assertNotNil(entry_of(id1))
    lu.assertNotNil(entry_of(id2))
end

function TestPickerSource:testItemFormatAndValue()
    local id = code_runner.open(helpers.alive_shell(), { file = false })
    local item = entry_of(id)
    lu.assertNotNil(item)
    lu.assertStrContains(item.str, 'running')
    lu.assertStrContains(item.str, helpers.alive_shell())
    lu.assertEquals(item.value.id, id)
    lu.assertEquals(item.value.keep, false)
end

function TestPickerSource:testCurrentJobIsMarked()
    local fg = code_runner.open(helpers.alive_shell(), { file = false })
    local kept = code_runner.open(helpers.alive_shell(), { file = false, keep = true })
    local fg_item = entry_of(fg)
    local kept_item = entry_of(kept)
    lu.assertTrue(fg_item.str:match('^%*') ~= nil)
    lu.assertTrue(kept_item.str:match('^%*') == nil)
    lu.assertTrue(fg_item.value.current)
    lu.assertFalse(kept_item.value.current)
end

--- Enter on a kept job with recorded output brings it to the runner window.
function TestPickerSource:testDefaultActionFocusesKeptJob()
    local fg = code_runner.open(helpers.alive_shell(), { file = false })
    local kept = code_runner.open(helpers.alive_shell('picked-marker'), {
        file = false,
        keep = true,
    })
    source.default_action(entry_of(kept))
    lu.assertTrue(is_current(kept))
    lu.assertTrue(vim.wait(3000, function()
        return not is_live(fg)
    end))
    local buf
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_valid(b) and vim.bo[b].filetype == 'nvim-code-runner' then
            buf = b
        end
    end
    lu.assertNotNil(buf)
    local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
    lu.assertStrContains(text, 'picked-marker')
end

--- A job without show = true has no recorded output, Enter must not show it.
function TestPickerSource:testDefaultActionRejectsJobWithoutShow()
    local id = code_runner.open(helpers.alive_shell(), {
        file = false,
        keep = true,
        show = false,
    })
    local item = entry_of(id)
    lu.assertNotNil(item)
    source.default_action(item)
    lu.assertFalse(is_current(id))
    lu.assertTrue(is_live(id))
end

function TestPickerSource:testCtrlDStopsJob()
    local id = code_runner.open(helpers.alive_shell(), { file = false, keep = true })
    local item = entry_of(id)
    source.actions()['<C-d>'](item)
    lu.assertTrue(vim.wait(3000, function()
        return not is_live(id)
    end))
end

function TestPickerSource:testGetEmptyWhenNoJobs()
    lu.assertEquals(#source.get(), 0)
end

function TestPickerSource:testEnabledIsNotDisabled()
    lu.assertNil(source.enabled)
end

return TestPickerSource

