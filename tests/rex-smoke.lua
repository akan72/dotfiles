-- Exercise the configuration's Lua callbacks without the Rex GUI.
local bindings, actions, requests = {}, {}, {}
local tab, session = "tab-b", "session-a"
local chosen
local zoom
local function record(name, value)
  requests[#requests + 1] = { name, value }
end
rex = {
  bind = function(key, action, options)
    assert(not bindings[key], "duplicate shortcut: " .. key)
    bindings[key] = { action, options }
  end,
  action = function(spec) actions[spec.name] = spec.run end,
  block = {
    call = function(_, action)
      if action == "process" then return { foreground = { cwd = "/project" } } end
      return { columns = zoom and 160 or 80, rows = 39 }
    end,
  },
  layout = {
    block = function(opts) return opts end,
    horizontal = function(share, left, right) return { share, left, right } end,
    vertical = function(share, top, bottom) return { share, top, bottom } end,
  },
  session = {
    view = function()
      return { windows = {
        { window_id = "tab-a", focused_block_id = "elsewhere" },
        {
          window_id = tab, focused_block_id = "active", tiled_zoomed_block_id = zoom,
          layers = { { kind = "tiled", layout = { split = {
            before = { block_id = "neighbor", rect = { 0, 0, 0.5, 1 } },
            after = { block_id = "active", rect = { 0.5, 0, 0.5, 1 } },
          } } } },
        },
      } }
    end,
    new_window = function(opts)
      record("layout", opts.layout)
      return { block_ids = { "new-main" }, window_id = "new-tab" }
    end,
    focus_block = function(opts) record("focus", opts) end,
    swap_blocks = function(opts) record("swap", opts) end,
  },
  call = record,
  exec = function(opts) record("exec", opts) end,
  client = { queue = record },
  ui = { pick = function() return chosen end },
}
dofile("rex/init.lua")

local function count(entries)
  local length = 0
  for _ in pairs(entries) do length = length + 1 end
  return length
end
assert(count(bindings) == 58 and count(actions) == 8)
for i = 0, 9 do
  local binding = bindings["ctrl+a>" .. i]
  assert(binding[1] == "client.tab.goto" and binding[2].index == i + 1)
end

local ctx = { session_id = session, block_id = "active", client_id = "app" }
for _, active in ipairs({false, "active"}) do
  zoom = active
  -- Ignore the unrelated window for sizing, as real tiled windows carry layers.
  local view = rex.session.view
  rex.session.view = function()
    local data = view()
    data.windows[1].layers = {}
    return data
  end
  requests = {}
  actions.dev_tab(ctx)
  local layout = requests[1][2]
  assert(math.abs(layout[1] - (1 - 85 / 160)) < 1e-10)
  assert(math.abs(layout[3][1] - (1 - 25 / 39)) < 1e-10)
  assert(layout[2].options.cwd == "/project" and layout[3][3].options.cwd == "/project")
  assert(requests[2][2].block_id == "new-main")
  assert(requests[4][1] == "session.select" and requests[4][2].window_id == "new-tab")
  rex.session.view = view
end

requests = {}
assert(bindings["ctrl+a>;"][1] == "last_pane")
actions.last_pane(ctx)
assert(#requests == 1 and requests[1][1] == "focus_history.reverse")
assert(requests[1][2].session_id == session and requests[1][2].window_id == tab)
local view = rex.session.view
rex.session.view = function()
  local data = view()
  data.windows[1].layers = {}
  return data
end
actions.swap_next(ctx)
assert(requests[2][1] == "swap" and requests[2][2].other_block_id == "neighbor")
actions.confirm_close_pane()
assert(#requests == 2)
chosen = "Close pane"
actions.confirm_close_pane()
assert(requests[3][1] == "pane.close")
print("Rex fixture passed: 58 bindings, 8 actions, indexed tabs, zoomed and unzoomed sizing, tab-scoped history, swap and close confirmation")
