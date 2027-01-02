--- Syntax highlighting of the code-runner output buffer.
---
--- A syntax file in the runtime sense: `syntax/<filetype>.lua` is sourced by
--- `:set syntax=<ft>` (and by filetype detection), exactly like a
--- `syntax/<ft>.vim` file would be. Nothing is installed from lua, so
--- `:syntax off` really drops the highlighting again.

local ft = 'nvim-code-runner'
if vim.b.current_syntax == ft then
    return
end
vim.b.current_syntax = ft

vim.cmd('syntax case ignore')

--- Output markers of the runner buffer, as {group, vim pattern} pairs.
---@type [string, string][]
local MARKERS = {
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

--- Highlight links of the marker groups above.
---@type table<string, string>
local MARKER_LINKS = {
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

--- Escape sequences of the output which are never meant to be seen, as
--- {group, vim pattern} pairs. They are only `contained`, so they conceal
--- inside the colored regions below and leave plain text untouched.
---@type [string, string][]
local CONCEAL = {
    { 'CodeRunnerConceal', [=[\e\[[0-9;]*m]=] },
    { 'CodeRunnerConceal', [=[\e\[?1h]=] },
    { 'CodeRunnerIgnore', [=[\e\[?\d[hl]\|\e=\r\|\r\|\e>]=] },
}

--- The 16 ANSI colors, `ANSI_COLORS[0]` is the black of `ctermfg=0`.
---@type table<integer, string>
local ANSI_COLORS = {
    [0] = '#6c6c6c',
    [1] = '#ff6666',
    [2] = '#66ff66',
    [3] = '#ffd30a',
    [4] = '#1e95fd',
    [5] = '#ff13ff',
    [6] = '#1bc8c8',
    [7] = '#c0c0c0',
    [8] = '#383838',
    [9] = '#ff4444',
    [10] = '#44ff44',
    [11] = '#ffb30a',
    [12] = '#6699ff',
    [13] = '#f820ff',
    [14] = '#4ae2e2',
    [15] = '#ffffff',
}

--- SGR parameters of `ESC [ <key> m` -> highlight attributes. The keys are
--- strings because they end up in the `syntax region` pattern.
---@type table<string, string>
local ANSI = {
    ['0'] = 'cterm=NONE ctermfg=NONE ctermbg=NONE gui=NONE guifg=NONE guibg=NONE',
    ['1'] = 'cterm=BOLD gui=BOLD',
    ['3'] = 'cterm=ITALIC gui=ITALIC',
    ['4'] = 'cterm=UNDERLINE gui=UNDERLINE',
    ['7'] = 'cterm=REVERSE gui=REVERSE',
    ['8'] = 'ctermfg=0 ctermbg=0 guifg=#000000 guibg=#000000',
    ['9'] = 'gui=UNDERCURL',
    ['21'] = 'cterm=UNDERLINE gui=UNDERLINE',
    ['22'] = 'gui=NONE',
    ['23'] = 'gui=NONE',
    ['24'] = 'gui=NONE',
    ['25'] = 'gui=NONE',
    ['27'] = 'gui=NONE',
    ['28'] = 'ctermfg=NONE ctermbg=NONE guifg=NONE guibg=NONE',
    ['29'] = 'gui=NONE',
    ['39'] = 'ctermfg=NONE guifg=NONE',
    ['49'] = 'ctermbg=NONE guibg=NONE',
    ['90'] = 'ctermfg=245 guifg=#928374',
    ['95'] = 'ctermfg=175 guifg=#d3869b',
}

--- Attributes which combine with a color, `1;31` is bold red.
local ANSI_TYPES = { '1', '3', '4', '7' }

for color = 30, 37 do
    -- foreground color pattern
    local fg = ('ctermfg=%d guifg=%s'):format(color - 30, ANSI_COLORS[color - 30])
    ANSI[tostring(color)] = fg
    for _, kind in ipairs(ANSI_TYPES) do
        -- type;foreground color pattern
        ANSI[kind .. ';' .. color] = ANSI[kind] .. ' ' .. fg
    end
end

for color = 40, 47 do
    -- background color pattern
    local bg = ('ctermbg=%d guibg=%s'):format(color - 40, ANSI_COLORS[color - 40])
    ANSI[tostring(color)] = bg
    for fg_color = 30, 37 do
        -- foreground;background color pattern
        ANSI[fg_color .. ';' .. color] = ANSI[tostring(fg_color)] .. ' ' .. bg
    end
end

for _, spec in ipairs(MARKERS) do
    vim.cmd(('syntax match %s /%s/'):format(spec[1], spec[2]))
end
for _, spec in ipairs(CONCEAL) do
    vim.cmd(('syntax match %s contained conceal +%s+'):format(spec[1], spec[2]))
end
for group, link in pairs(MARKER_LINKS) do
    vim.cmd(('highlight default link %s %s'):format(group, link))
end

--- One region per SGR code: the text following `ESC [ <key> m` is highlighted
--- until the next escape sequence. The escape sequences stay part of the
--- region and are concealed by the groups above.
local START = [=[\e\[0\?%sm]=]
local STOP = [=[\ze\e[\[0*m]\|$]=]

for key, highlight in pairs(ANSI) do
    local group = 'CodeRunnerAnsi' .. key:gsub(';', '_')
    vim.cmd(
        (
            'syntax region %s start=+%s+ end=+%s+ '
                .. 'contains=CodeRunnerConceal,CodeRunnerIgnore oneline'
        ):format(group, START:format(key), STOP)
    )
    vim.cmd(('highlight default %s %s'):format(group, highlight))
end

