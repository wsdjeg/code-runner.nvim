-- test/minimal_init.lua
-- Minimal Neovim configuration for testing

print('Initializing test environment...')

vim.opt.swapfile = false
vim.opt.backup = false
vim.opt.undofile = false
vim.opt.verbose = 1

-- package.path:
-- 1. lua/?.lua       - Main plugin source code
-- 2. test/?.lua       - Test modules
-- 3. test/.deps/?.lua - Test dependencies (luaunit, job mock, logger mock, luacov)
package.path = 'lua/?.lua;test/?.lua;test/.deps/?.lua;' .. package.path
vim.opt.runtimepath:prepend('.')

-- Enable luacov line coverage when COVERAGE=1 is set (see `make coverage`)
-- Must happen before any plugin source is loaded so that top-level lines count.
if vim.env.COVERAGE == '1' then
    local ok, runner = pcall(require, 'luacov.runner')
    if ok then
        runner.init({
            statsfile = vim.fn.getcwd() .. '/luacov.stats.out',
            -- luacov strips the '.lua' extension before matching include
            -- patterns, so they must not mention it
            include = { 'lua/code%-runner/' },
        })
        _G.__luacov_runner = runner
        print('luacov enabled')
    else
        print('[WARN] luacov not available, running without coverage: ' .. tostring(runner))
    end
end

-- Load plugin with test configuration
local ok, err = pcall(function()
    require('code-runner').setup({
        runners = {
            lua = { exe = 'lua', opt = { '-' }, usestdin = true },
            python = 'python3 %s',
        },
        enter_win = false,
    })
end)

if not ok then
    print('Error initializing test environment: ' .. err)
else
    print('Test environment initialized successfully')
end

