-- test/helpers.lua
-- Cross-platform helpers shared by the spec files.
--
-- `sleep` and `;` are POSIX shell syntax, they do not work with cmd.exe: a
-- string runner such as `echo marker; sleep 5` exits at once on Windows. Use
-- the helpers below whenever a test needs a job which stays alive.

local M = {}

local is_win = vim.fn.has('win32') == 1

--- Shell command which prints {marker} and then stays alive for about five
--- seconds. Works with sh as well as with cmd.exe.
---@param marker? string
---@return string
function M.alive_shell(marker)
    local stay = is_win and 'ping -n 6 127.0.0.1 > nul' or 'sleep 5'
    if type(marker) ~= 'string' or marker == '' then
        return stay
    end
    if is_win then
        return ('echo %s & %s'):format(marker, stay)
    end
    return ('echo %s; %s'):format(marker, stay)
end

--- Runner spec which stays alive for about five seconds.
---@return table
function M.alive_spec()
    if is_win then
        return { exe = 'ping', opt = { '-n', '6', '127.0.0.1' } }
    end
    return { exe = 'sleep', opt = { '5' } }
end

--- The command line code-runner displays for M.alive_spec().
---@return string
function M.alive_cmdline()
    local spec = M.alive_spec()
    return spec.exe .. ' ' .. table.concat(spec.opt, ' ')
end

return M

