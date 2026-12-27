-- Rex config: ~/.config/rex/init.lua -> dotfiles/rex/init.lua
-- Check with `rex config check`, apply with `rex config reload`.

---------------------------------------------------------------------------
-- tmux keys
---------------------------------------------------------------------------

local PREFIX = "ctrl+a"

-- Rex matches unshifted keys, so "shift+5" is % on a US keyboard only.
local tmux = {
  -- Press the prefix twice to send it to the program (start of line in zsh).
  { PREFIX,      "pane.send_key", { key = PREFIX } },

  -- Panes
  { "shift+5",   "pane.split", { direction = "right" } }, -- %
  { "shift+'",   "pane.split", { direction = "down" } },  -- "
  { "h",         "pane.focus", { direction = "left" } },
  { "j",         "pane.focus", { direction = "down" } },
  { "k",         "pane.focus", { direction = "up" } },
  { "l",         "pane.focus", { direction = "right" } },
  { "left",      "pane.focus", { direction = "left" } },
  { "down",      "pane.focus", { direction = "down" } },
  { "up",        "pane.focus", { direction = "up" } },
  { "right",     "pane.focus", { direction = "right" } },
  { "alt+left",  "pane.resize", { direction = "left" } },
  { "alt+down",  "pane.resize", { direction = "down" } },
  { "alt+up",    "pane.resize", { direction = "up" } },
  { "alt+right", "pane.resize", { direction = "right" } },
  { "o",         "pane.focus_next" },
  { ";",         "last_pane" },
  { "z",         "pane.zoom" },
  { "x",         "confirm_close_pane" },
  { "shift+1",   "pane.move_to_new_tab" }, -- !
  { "shift+e",   "pane.balance" },
  { "shift+[",   "swap_previous" }, -- {
  { "shift+]",   "swap_next" },     -- }
  { "[",         "pane.copy_mode.enter" },
  { "]",         "pane.paste" },

  -- Tabs (tmux windows)
  { "c",         "dev_tab" },
  { "n",         "client.tab.next" },
  { "p",         "client.tab.previous" },
  { ",",         "client.tab.rename" },
  { "shift+7",   "confirm_close_tab" }, -- &
  { "w",         "client.palette.toggle" }, -- it also searches tabs and sessions

  -- Sessions
  { "s",         "session.switch" },
  { "shift+4",   "session.rename" },   -- $
  { "shift+9",   "session.previous" }, -- (
  { "shift+0",   "session.next" },     -- )
  { "d",         "client.window.close" }, -- detach: the session keeps running
  { "shift+;",   "client.palette.toggle" }, -- :
  { "shift+/",   "client.key_hints.show" }, -- ?
}

for _, b in ipairs(tmux) do
  rex.bind(PREFIX .. ">" .. b[1], b[2], b[3])
end
-- tmux counts windows from 0 and Rex counts tabs from 1.
for i = 0, 9 do
  rex.bind(PREFIX .. ">" .. i, "client.tab.goto", { index = i + 1 })
end

---------------------------------------------------------------------------
-- Ghostty keys, where Rex's default differs
---------------------------------------------------------------------------

-- Send newline to Claude Code using shift + enter
rex.bind("shift+enter", "pane.send_key", { key = "ctrl+j" })
rex.bind("cmd+k", "com.superlogical.terminal.clear")
rex.bind("cmd+enter", "client.window.fullscreen.toggle")
rex.bind("cmd+n", "dev_session")
rex.bind("shift+cmd+,", "client.config.reload")
rex.bind("ctrl+cmd+=", "pane.balance")
for _, direction in ipairs{ "left", "down", "up", "right" } do
  rex.bind("ctrl+cmd+" .. direction, "pane.resize", { direction = direction })
end

---------------------------------------------------------------------------
-- Three-pane layout, replacing the tmux session-created and after-new-window
-- hooks: a main pane, and an 85-column pane on the right with 25 rows under it.
---------------------------------------------------------------------------

local TERMINAL = "com.superlogical.terminal"
local RIGHT_COLUMNS, BOTTOM_ROWS = 85, 25

-- The share left for the first pane when the second gets `cells` of `total`.
local function share(cells, total)
  if not total or total < cells * 1.25 then return 0.6 end
  return 1 - cells / total
end

-- The block's share of its window, as rect = { x, y, width, height }.
local function block_rect(node, block_id)
  if not node then return nil end
  if node.block_id == block_id then return node.rect end
  if node.split then
    return block_rect(node.split.before, block_id) or block_rect(node.split.after, block_id)
  end
end

-- The window's size in cells, worked out from the focused block's share of it.
local function window_cells(block_id)
  local size = rex.block.call(TERMINAL, "size", { block_id = block_id })
  local view = rex.session.view{}
  if not size or not view then return nil end
  for _, window in ipairs(view.windows) do
    for _, layer in ipairs(window.layers) do
      local rect = layer.kind == "tiled" and block_rect(layer.layout, block_id)
      if rect then
        if window.tiled_zoomed_block_id == block_id then return size.columns, size.rows end
        return size.columns / rect[3], size.rows / rect[4]
      end
    end
  end
end

local function dev_layout(block_id)
  local cwd, columns, rows
  if block_id then
    local proc = rex.block.call(TERMINAL, "process", { block_id = block_id })
    cwd = proc and proc.foreground and proc.foreground.cwd
    columns, rows = window_cells(block_id)
  end
  local function shell()
    return rex.layout.block{ flavor = TERMINAL .. ".shell", options = { cwd = cwd } }
  end
  return rex.layout.horizontal(share(RIGHT_COLUMNS, columns), shell(),
    rex.layout.vertical(share(BOTTOM_ROWS, rows), shell(), shell()))
end

rex.action{
  name  = "dev_tab",
  title = "New Dev Tab",
  run   = function(ctx)
    local tab, err = rex.session.new_window{ layout = dev_layout(ctx.block_id) }
    if err then error(err, 0) end
    rex.session.focus_block{ block_id = tab.block_ids[1] }
    -- Each app keeps its own selected tab, so ask it to show the new one. It
    -- ignores the request until it has heard about the tab, hence the wait.
    if ctx.client_id then
      rex.exec{ "/bin/sleep", "0.15" }
      rex.client.queue("session.select", { session_id = ctx.session_id, window_id = tab.window_id })
    end
  end,
}

rex.action{
  name  = "dev_session",
  title = "New Dev Session",
  run   = function(ctx)
    local session, err = rex.call("session.create", {
      initial_windows = { { layout = dev_layout(ctx.block_id) } },
    })
    if err then error(err, 0) end
    rex.session.focus_block{
      session_id = session.session_id,
      block_id   = session.initial_windows[1].block_ids[1],
    }
    rex.client.queue("session.select", { session_id = session.session_id })
  end,
}

---------------------------------------------------------------------------
-- tmux's { and }: swap this pane with the previous or next one in its tab.
---------------------------------------------------------------------------

local function append_blocks(node, ids)
  if not node then return ids end
  if node.block_id then ids[#ids + 1] = node.block_id end
  if node.split then
    append_blocks(node.split.before, ids)
    append_blocks(node.split.after, ids)
  end
  return ids
end

local function swap(ctx, step)
  local view, err = rex.session.view{}
  if err then error(err, 0) end
  for _, window in ipairs(view.windows) do
    for _, layer in ipairs(window.layers) do
      local ids = layer.kind == "tiled" and append_blocks(layer.layout, {}) or {}
      for i, id in ipairs(ids) do
        if id == ctx.block_id and #ids > 1 then
          local other = ids[(i - 1 + step) % #ids + 1]
          local _, swap_err = rex.session.swap_blocks{ block_id = id, other_block_id = other }
          if swap_err then error(swap_err, 0) end
          return
        end
      end
    end
  end
end

rex.action{ name = "swap_previous", title = "Swap With Previous Pane", run = function(ctx) swap(ctx, -1) end }
rex.action{ name = "swap_next", title = "Swap With Next Pane", run = function(ctx) swap(ctx, 1) end }

---------------------------------------------------------------------------
-- tmux's ;: go back to the last pane used in this tab. Rex's own Navigate Back
-- also crosses tabs and sessions.
---------------------------------------------------------------------------

rex.action{
  name  = "last_pane",
  title = "Last Pane",
  run   = function(ctx)
    local view, err = rex.session.view{}
    if err then error(err, 0) end
    for _, window in ipairs(view.windows) do
      if window.focused_block_id == ctx.block_id then
        local _, back_err = rex.call("focus_history.reverse", {
          session_id = ctx.session_id,
          window_id  = window.window_id,
        })
        if back_err then error(back_err, 0) end
        return
      end
    end
  end,
}

---------------------------------------------------------------------------
-- tmux asks before x and & close something. Rex 1.0.1 closes straight away,
-- even with a program running, so ask here: Return closes, Escape cancels.
---------------------------------------------------------------------------

local function confirm_close(what, action)
  rex.action{
    name  = "confirm_close_" .. what,
    title = "Close " .. what:gsub("^%l", string.upper) .. " (Ask First)",
    run   = function()
      if rex.ui.pick{ title = "Close this " .. what .. "?", items = { "Close " .. what } } then
        rex.client.queue(action)
      end
    end,
  }
end
confirm_close("pane", "pane.close")
confirm_close("tab", "client.tab.close")

---------------------------------------------------------------------------
-- Appearance. Rex keeps these in the app, not in this file, so run
-- "Apply Dotfiles Settings" from the command palette once per Mac and after edits.
---------------------------------------------------------------------------

-- Ghostty's "Gruvbox Material", which Rex doesn't ship.
local THEME_NAME = "Gruvbox Material"
local THEME = [[
palette = 0=#141617
palette = 1=#ea6926
palette = 2=#c1d041
palette = 3=#eecf75
palette = 4=#6da3ec
palette = 5=#fd9bc1
palette = 6=#fe9d6e
palette = 7=#ffffff
palette = 8=#4c4c4c
palette = 9=#d3573b
palette = 10=#c1d041
palette = 11=#eecf75
palette = 12=#2c86ff
palette = 13=#fd9bc1
palette = 14=#92a5df
palette = 15=#ffffff
background = #1d2021
foreground = #d4be98
cursor-color = #ffffff
cursor-text = #000000
selection-background = #2b2c3f
selection-foreground = #7cfb70
]]

local settings = {
  -- ghostty/config
  { "interface.appearance.scheme",         "dark" },
  { "terminal.typography.font",            "Hack Nerd Font Mono" },
  { "terminal.typography.style",           "Bold" },
  { "terminal.typography.size",            18 },
  { "terminal.advanced_fonts.ligatures",   false },
  { "terminal.cursor.style",               "bar" },
  { "terminal.cursor.blink",               "off" },
  { "terminal.selection.copy_on_select",   true },
  { "interface.pane_padding.horizontal",   2 },
  { "interface.pane_padding.vertical",     0 },
  { "interface.pane_padding.color",        "automatic" },
  { "notifications.macos.terminal_notifications", true },
  -- tmux: a horizontal window list named after what runs where, and bare panes
  { "interface.toolbar.layout",            "above" },
  { "interface.panes.density",             "compact" },
  { "interface.panes.headers",             "hidden" },
  { "interface.inactive_panes.content_opacity", 100 },
  { "interface.inactive_panes.surface_opacity", 100 },
  { "terminal.titles.prefer_generated",    true },
}

rex.action{
  name  = "apply_settings",
  title = "Apply Dotfiles Settings",
  run   = function()
    local path = (os.getenv("TMPDIR") or "/tmp"):gsub("/$", "") .. "/" .. THEME_NAME
    local file = assert(io.open(path, "w"))
    file:write(THEME)
    file:close()
    rex.client.queue("client.theme.import", { path = path })
    for _, s in ipairs(settings) do
      rex.client.queue("client.setting." .. s[1], { value = s[2] })
    end
    -- Ghostty's auto-update = off. Rex can still say that an update is available.
    rex.client.queue("client.update.set_automation", { level = "notify" })
  end,
}
