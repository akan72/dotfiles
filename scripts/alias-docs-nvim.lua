local api = vim.api
local root, output = unpack(arg)
local modes = { "n", "i", "v", "x", "s", "o", "c", "t", "l" }
local rows = {}

local function action(map)
    if map.desc and map.desc ~= "" then
        return map.desc
    end
    if map.rhs and map.rhs ~= "" then
        local rhs = map.rhs:gsub("<SNR>%d+_", "<SID>")
        return rhs
    end
    if type(map.callback) == "function" then
        local source = debug.getinfo(map.callback, "S").source
        local name = source:match("/lazy/([^/]+)/") or source:match("/([^/]+)%.lua$")
        return name and (name .. " callback") or "Lua callback"
    end
    return "<Nop>"
end

local function capture(scope, bufnr, baseline)
    local seen = {}
    for _, mode in ipairs(modes) do
        local maps = bufnr and api.nvim_buf_get_keymap(bufnr, mode) or api.nvim_get_keymap(mode)
        for _, map in ipairs(maps) do
            local mode = map.mode == " " and "n/v/o" or map.mode == "!" and "i/c" or map.mode
            local rhs = action(map)
            local key = table.concat({ mode, map.lhs, rhs }, "\0")
            -- <SNR> numbers count sourced scripts, so they change without any binding changing.
            local internal = map.lhs:lower():match("^<plug>") or map.lhs:match("^<SNR>")
            if not seen[key] and not baseline[key] and not internal then
                rows[#rows + 1] = { scope, mode, map.lhs, rhs }
            end
            seen[key] = true
        end
    end
    return seen
end

local function completion_action(callback, factories)
    local info = debug.getinfo(callback, "S")
    for prefix, entries in pairs(factories) do
        for name, factory in pairs(entries) do
            if type(factory) == "function" then
                local outer = debug.getinfo(factory, "S")
                if info.source == outer.source and info.linedefined >= outer.linedefined
                    and info.lastlinedefined <= outer.lastlinedefined then
                    return prefix .. ": " .. name:gsub("_", " ")
                end
            end
        end
    end
    return action({ callback = callback })
end

local function main()
    local empty = {}
    local builtin = capture("Built in", nil, empty)
    rows = {}
    vim.opt.loadplugins = true
    vim.opt.runtimepath:prepend(root .. "/nvim")
    vim.opt.runtimepath:prepend(vim.fn.stdpath("data") .. "/lazy/lazy.nvim")
    local lazy = require("lazy")
    local setup = lazy.setup
    lazy.setup = function(spec, opts)
        -- Use already fetched plugins, and keep the user's lockfile read-only.
        opts = vim.tbl_deep_extend("force", opts or {}, {
            install = { missing = false },
            checker = { enabled = false },
            change_detection = { enabled = false, notify = false },
            lockfile = root .. "/nvim/lazy-lock.json",
        })
        for _, plugin in ipairs(spec) do
            if plugin[1] == "nvim-treesitter/nvim-treesitter" then
                local config = plugin.config
                plugin.config = function(...)
                    local treesitter = require("nvim-treesitter")
                    local ts_setup = treesitter.setup
                    treesitter.setup = function(options)
                        options.ensure_installed = {}
                        options.auto_install = false
                        ts_setup(options)
                    end
                    config(...)
                    treesitter.setup = ts_setup
                end
            end
        end
        return setup(spec, opts)
    end
    local lsp_enable = vim.lsp.enable
    vim.lsp.enable = function() end
    dofile(root .. "/nvim/init.lua")
    vim.lsp.enable = lsp_enable

    local plugins = require("lazy.core.config").plugins
    local Plugin = require("lazy.core.plugin")
    local Keys = require("lazy.core.handler.keys")
    for name, plugin in pairs(plugins) do
        for _, key in pairs(Keys.resolve(Plugin.values(plugin, "keys", true))) do
            rows[#rows + 1] = {
                "Lazy-load triggers", key.mode, key.lhs,
                name .. (key.desc and (" — " .. key.desc) or ""),
            }
        end
    end

    local names = vim.tbl_keys(plugins)
    table.sort(names)
    lazy.load({ plugins = names })
    api.nvim_exec_autocmds("VimEnter", {})
    vim.cmd("NvimTreeOpen")
    local tree = api.nvim_get_current_buf()
    assert(vim.bo[tree].filetype == "NvimTree", "NvimTree did not open")
    capture("NvimTree", tree, empty)
    vim.cmd("NvimTreeClose")

    local base = api.nvim_get_current_buf()
    local initial = capture("Regular buffer", base, empty)
    api.nvim_exec_autocmds("LspAttach", { group = "lsp_zero_attach", buffer = base })
    capture("LSP attach", base, initial)

    local cmp = require("cmp")
    local factories = { ["nvim-cmp"] = cmp.mapping, LuaSnip = require("lsp-zero").cmp_action() }
    for key, callbacks in pairs(cmp.get_config().mapping) do
        for mode, callback in pairs(callbacks) do
            rows[#rows + 1] = { "nvim-cmp", mode, key, completion_action(callback, factories) }
        end
    end

    require("telescope.builtin").find_files({ find_command = { "git", "ls-files" } })
    local picker = api.nvim_get_current_buf()
    assert(vim.bo[picker].filetype == "TelescopePrompt", "Telescope picker did not open")
    capture("Telescope picker", picker, empty)
    require("telescope.actions").close(picker)

    vim.cmd.Git()
    local fugitive = api.nvim_get_current_buf()
    assert(vim.bo[fugitive].filetype == "fugitive", "Fugitive status did not open")
    capture("Fugitive status", fugitive, empty)

    capture("Global mappings", nil, builtin)
    for _, mode in ipairs({ "i", "c" }) do
        for _, map in ipairs(vim.fn.maplist(true)) do
            if map.mode == mode or map.mode == "!" then
                rows[#rows + 1] = { "Abbreviations", mode, map.lhs, action(map) }
            end
        end
    end
    vim.fn.writefile({ vim.json.encode(rows) }, output)
end

local ok, err = xpcall(main, debug.traceback)
if not ok then
    io.stderr:write(err .. "\n")
    vim.cmd.cquit()
end
