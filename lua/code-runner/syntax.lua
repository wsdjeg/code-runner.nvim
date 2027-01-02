--- Syntax highlighting of the code-runner output buffer.
---
--- Replaces the former `syntax/nvim-code-runner.vim`: the runner buffer is a
--- scratch buffer created by code-runner itself, so the highlighting is
--- installed right away instead of depending on `:syntax on` and a runtime
--- syntax file.
local M = {}

local FT = 'nvim-code-runner'

--- Syntax matches of the runner buffer, as {group, vim pattern} pairs.
---@type [string, string][]
local MATCHES = {
    { 'KeyBindings', [=[\[Running\]]=] },
    { 'KeyBindings', [=[\[Compile\]]=] },
    { 'KeyBindings', [=[\[Error\]]=] },
    { 'RunnerCmd', [=[\(\[Running\]\ \)\@<=.*]=] },
    { 'RunnerCmd', [=[\(\[Compile\]\ \)\@<=.*]=] },
    { 'RunnerError', [=[\(\[Error\]\ \)\@<=.*]=] },
    { 'DoneSucceeded', [=[\[Done]\(\ exited\ with\ code=0, signal=0\)\@=]=] },
    { 'DoneSucceeded', [=[\[Done]\(\ exited\ with\ code=0 in\)\@=]=] },
    { 'DoneFailed', [=[\[Done]\(\ exited\ with\ code=[^0]\)\@=]=] },
    { 'DoneFailed', [=[\[Done]\(\ exited\ with\ code=0, signal=[^0]\)\@=]=] },
    { 'ExitCode', [=[\(\[Done\]\ exited\ with \)\@<=code=0]=] },
    { 'ExitCodeFailed', [=[\(\[Done\]\ exited\ with \)\@<=code=[1-9]\d*]=] },
    { 'SignalCode', [=[signal=0]=] },
    { 'SignalCodeFailed', [=[signal=[^0]\d*]=] },
}

--- Highlight links of the syntax groups above.
---@type table<string, string>
local LINKS = {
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

--- Install the syntax highlighting in {buf}. Does nothing when the buffer is
--- already highlighted, so it is safe to call it more than once.
---@param buf? integer buffer number, defaults to the current buffer
function M.setup(buf)
    buf = buf or vim.api.nvim_get_current_buf()
    if vim.b[buf].current_syntax == FT then
        return
    end
    vim.b[buf].current_syntax = FT
    vim.api.nvim_buf_call(buf, function()
        vim.cmd('syntax case ignore')
        for _, spec in ipairs(MATCHES) do
            vim.cmd(('syntax match %s /%s/'):format(spec[1], spec[2]))
        end
        for group, link in pairs(LINKS) do
            vim.cmd(('highlight default link %s %s'):format(group, link))
        end
    end)
end

return M

