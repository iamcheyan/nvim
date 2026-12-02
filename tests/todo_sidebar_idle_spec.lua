-- Run with the installed config: nvim --headless -i NONE '+luafile tests/todo_sidebar_idle_spec.lua'
-- Use +luafile, not -l: TextChanged must fire naturally in the main loop.
local api = vim.api
local root = vim.fn.tempname()
vim.fn.mkdir(root, "p")
vim.fn.mkdir(root .. "/.git")
local original_cwd = vim.uv.cwd()
local file = root .. "/example.lua"
vim.fn.writefile({ "-- TODO: first task", "-- TODO: second task" }, file)

local done = false
local function finish(err)
  if done then return end
  done = true
  api.nvim_set_current_dir(original_cwd)
  vim.fn.delete(root, "rf")
  if err then
    io.stderr:write(err .. "\n")
    vim.cmd.cquit()
  else
    print("todo_sidebar_idle_spec: OK")
    vim.cmd("qa!")
  end
end

local function later(ms, callback)
  vim.defer_fn(function()
    local ok, err = xpcall(callback, debug.traceback)
    if not ok then finish(err) end
  end, ms)
end

local function contains(buf, text)
  return table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n"):find(text, 1, true) ~= nil
end

local function until_ready(condition, callback)
  local function poll()
    if condition() then callback() else later(25, poll) end
  end
  later(0, poll)
end

later(6000, function() finish("timed out waiting for the Todo sidebar") end)
later(0, function()
  api.nvim_set_current_dir(root)
  vim.cmd.edit(vim.fn.fnameescape(file))
  local editor = api.nvim_get_current_win()
  vim.cmd.TodoPanel()
  local sidebar = api.nvim_get_current_win()
  local buf = api.nvim_get_current_buf()
  assert(sidebar ~= editor and vim.b[buf].neo_tree_source == "todos", "Todo must open with focus")
  until_ready(function() return contains(buf, "second task") end, function()
    -- Let any refresh already queued by opening the real file complete.
    later(450, function()
      assert(contains(buf, "second task"), "the focused sidebar should show the tasks")
      api.nvim_win_set_cursor(sidebar, { api.nvim_buf_line_count(buf), 0 })
      local cursor = api.nvim_win_get_cursor(sidebar)
      local tick = api.nvim_buf_get_changedtick(buf)
      later(950, function()
        assert(api.nvim_buf_get_changedtick(buf) == tick, "focused Todo sidebar redrew while idle")
        assert(api.nvim_get_current_win() == sidebar, "Todo sidebar lost focus while idle")
        assert(vim.deep_equal(api.nvim_win_get_cursor(sidebar), cursor), "Todo cursor moved while idle")

        api.nvim_set_current_win(editor)
        api.nvim_buf_set_lines(0, -1, -1, false, { "-- TODO: newly saved task" })
        vim.cmd.write()
        until_ready(function() return contains(buf, "newly saved task") end, function() finish() end)
      end)
    end)
  end)
end)
