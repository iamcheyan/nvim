-- Run from the checkout:
-- nvim --headless -u init.lua -c "lua dofile('tests/picker_history_spec.lua')"
local api = vim.api
local this = debug.getinfo(1, "S").source:sub(2)
local root = vim.fn.fnamemodify(this, ":h:h")
vim.opt.runtimepath:prepend(root)
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path

local history = require("config.picker_history")
local project = vim.fn.tempname() .. "/project"
vim.fn.mkdir(project .. "/.git", "p")
vim.fn.writefile({ "needle = 1", "other = 2" }, project .. "/search.lua")
vim.api.nvim_set_current_dir(project)

local ok, err = xpcall(function()
  history.record("grep", project, "needle")
  history.record("grep", project, "other")
  history.record("grep", project, "needle")
  assert(vim.deep_equal(history.list("grep", project), { "needle", "other" }),
    "history must be newest first and deduplicate: " .. vim.inspect(history.list("grep", project)))
  history.record("files", project, "config")
  assert(vim.deep_equal(history.list("files", project), { "config" }))
  assert(vim.deep_equal(history.list("grep", project), { "needle", "other" }), "sources must not mix")
  history.record("grep", project, "  ")
  assert(vim.deep_equal(history.list("grep", project), { "needle", "other" }), "empty queries are not recorded")

  -- Persistence: a fresh module instance reads the same file.
  package.loaded["config.picker_history"] = nil
  local reloaded = require("config.picker_history")
  assert(vim.deep_equal(reloaded.list("grep", project), { "needle", "other" }), "history must survive reload")
  history = reloaded

  require("snacks").picker.pick("grep", { cwd = project })
  assert(vim.wait(2000, function() return #require("snacks").picker.get({ source = "grep" }) > 0 end),
    "grep picker should open")
  local picker = require("snacks").picker.get({ source = "grep" })[1]
  assert(type(picker.opts.actions.picker_history) == "function", "input action must be registered")
  assert(picker.opts.win.input.keys["<C-R>"], "Ctrl+r must invoke the history picker")
  picker.input:set(nil, "needle")
  picker:find({ refresh = true })
  vim.wait(2000, function() return not picker:is_active() end)
  picker:close()
  assert(history.list("grep", project)[1] == "needle", "closing a picker must record its query")

  -- Reopen and exercise the history selection against a live picker.
  require("snacks").picker.pick("grep", { cwd = project })
  assert(vim.wait(2000, function() return #require("snacks").picker.get({ source = "grep" }) > 0 end))
  local again = require("snacks").picker.get({ source = "grep" })[1]
  again.opts.actions.picker_history(again)
  local history_picker
  assert(vim.wait(1000, function()
    history_picker = require("snacks").picker.get({ source = "picker_history" })[1]
    return history_picker ~= nil
  end), "history picker should open")
  assert(#history_picker.finder.items >= 1, "history picker should list previous queries")
  history_picker.opts.actions.confirm(history_picker, { text = "needle" })
  assert(vim.wait(1000, function() return again.input:get() == "needle" end),
    "selecting history must fill the search input")
  vim.wait(2000, function() return not again:is_active() end)
  again:close()

  -- The editor-side history entry lists both sources and reopens the picker
  -- with the chosen query already filled in.
  require("config.picker_history").show_all()
  local all_picker
  assert(vim.wait(1000, function()
    all_picker = require("snacks").picker.get({ source = "picker_history_all" })[1]
    return all_picker ~= nil
  end), "global history picker should open")
  local grep_item
  for _, item in ipairs(all_picker.finder.items) do
    if item.source == "grep" and item.text == "needle" then grep_item = item end
  end
  assert(grep_item, "global history should include the grep query")
  all_picker.opts.actions.confirm(all_picker, grep_item)
  local reopened
  assert(vim.wait(1000, function()
    reopened = require("snacks").picker.get({ source = "grep" })[1]
    return reopened ~= nil and reopened.input.filter.search == "needle"
  end), "selecting history must reopen grep with the query")
  vim.wait(2000, function() return not reopened:is_active() end)
  reopened:close()
end, debug.traceback)
if not ok then
  vim.api.nvim_err_writeln(err)
  vim.cmd("cquit")
end
print("picker_history_spec: OK")
vim.cmd("qa!")
