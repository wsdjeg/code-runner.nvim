--- Picker source listing the live code-runner jobs.
---
--- `<Enter>` brings a job to the runner window (`keep = true` and `show = true`
--- only), `<C-d>` stops the job.
local M = {}

local code_runner = require('code-runner')

M.name = 'code-runner'

---@param job CodeRunnerJobInfo
---@return string
local function state_text(job)
    if not job.is_running then
        return 'done'
    end
    return job.has_errors and 'errors' or 'running'
end

---@return PickerItem[]
function M.get()
    local items = {} ---@type PickerItem[]
    for _, job in ipairs(code_runner.jobs()) do
        local marker = job.current and '*' or ' '
        local state = state_text(job)
        local str = string.format('%s [%s] %s', marker, state, job.cmd)
        table.insert(items, {
            str = str,
            value = job,
            highlight = {
                -- marker of the job which owns the runner window right now
                { 0, 1, job.current and 'String' or 'Comment' },
                -- job state
                { 3, 3 + #state, job.has_errors and 'WarningMsg' or 'Comment' },
                -- command line
                { 5 + #state, #str, 'Title' },
            },
        })
    end
    return items
end

---@return table<string, fun(entry: PickerItem)>
function M.actions()
    return {
        ['<C-d>'] = function(entry)
            code_runner.stop(entry.value.id)
        end,
    }
end

---@param entry PickerItem
function M.default_action(entry)
    local job = entry.value
    if not job.keep or not job.show then
        vim.notify(
            string.format(
                'code-runner: job %d can not be shown, it needs keep = true and show = true',
                job.id
            ),
            vim.log.levels.WARN
        )
        return
    end
    code_runner.focus(job.id)
end

M.preview_win = false

return M

