-- Run from the checkout:
-- nvim --headless -u init.lua -c "lua dofile('tests/picker_history_spec.lua')"
local api = vim.api
vim.g.nvim_ui_language = "en"
local this = debug.getinfo(1, "S").source:sub(2)
local root = vim.fn.fnamemodify(this, ":h:h")
vim.opt.runtimepath:prepend(root)
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path

local history = require("config.picker_history")
local project = vim.fn.tempname() .. "/project"
vim.fn.mkdir(project .. "/.git", "p")
vim.fn.writefile({ "needle = 1", "needle = 2" }, project .. "/search.lua")
vim.fn.writefile({ "unrelated = 0", "other = 2" }, project .. "/other.lua")
vim.api.nvim_set_current_dir(project)
vim.o.columns, vim.o.lines = 150, 45

local function right_lines(picker)
  local win = picker.preview.win
  return win:valid() and api.nvim_buf_get_lines(win.buf, 0, -1, false) or {}
end

local function expect_right(picker, text)
  assert(vim.wait(2500, function()
    return table.concat(right_lines(picker), "\n"):find(text, 1, true) ~= nil
  end), "right pane should show " .. text .. ": " .. vim.inspect(right_lines(picker)))
end

local ok, err = xpcall(function()
  history.record("grep", project, "needle")
  history.record("grep", project, "other")
  history.record("grep", project, "needle")
  assert(vim.deep_equal(history.list("grep", project), { "needle", "other" }),
    "history must be newest first and deduplicate: " .. vim.inspect(history.list("grep", project)))
  history.record("files", project, "search")
  assert(vim.deep_equal(history.list("files", project), { "search" }))
  assert(vim.deep_equal(history.list("grep", project), { "needle", "other" }), "sources must not mix")
  history.record("grep", project, "  ")
  assert(vim.deep_equal(history.list("grep", project), { "needle", "other" }), "empty queries are not recorded")

  -- Persistence: a fresh module instance reads the same file.
  package.loaded["config.picker_history"] = nil
  local reloaded = require("config.picker_history")
  assert(vim.deep_equal(reloaded.list("grep", project), { "needle", "other" }), "history must survive reload")
  history = reloaded

  -- Recent queries are already in the list when the picker opens; no key required.
  vim.cmd("edit " .. vim.fn.fnameescape(project .. "/search.lua"))
  require("snacks").picker.pick("files", { cwd = project })
  local files_picker
  assert(vim.wait(2000, function()
    files_picker = require("snacks").picker.get({ source = "files" })[1]
    if not files_picker or files_picker:is_active() then return false end
    for _, item in ipairs(files_picker.finder.items) do
      if item.history then return true end
    end
  end), "files picker must show history immediately")
  assert(files_picker.list:count() == 1 and files_picker.list:get(1).history == "search",
    "only the recent query should be listed on the left")
  expect_right(files_picker, "search.lua")
  expect_right(files_picker, "[current]")
  local preview_win = files_picker.preview.win.win
  local files_ns = api.nvim_get_namespaces()["snacks_picker_history_files"]
  assert(files_ns, "right history pane must register its highlight namespace")
  assert(#api.nvim_buf_get_extmarks(files_picker.preview.win.buf, files_ns, 0, -1, { details = true }) > 0,
    "right pane must render Snacks list icons and highlights")
  assert(vim.wo[preview_win].fillchars:find("eob: ", 1, true) ~= nil,
    "right pane must hide end-of-buffer tildes like the left list")
  assert(vim.wo[preview_win].winhighlight:find("SnacksPickerList", 1, true) ~= nil,
    "right pane must use SnacksPickerList highlights")
  assert(vim.wo[preview_win].cursorline == false,
    "right pane cursorline stays off while input is focused")

  -- Trigger the same TextChanged path used when someone types into the prompt.
  api.nvim_buf_set_lines(files_picker.input.win.buf, 0, -1, false, { "other" })
  api.nvim_exec_autocmds("TextChangedI", { buffer = files_picker.input.win.buf })
  expect_right(files_picker, "other = 2")
  assert(files_picker.preview.win.win == preview_win, "typing keeps the same preview window")
  assert(vim.wo[preview_win].winhighlight:find("SnacksPickerPreview", 1, true) ~= nil,
    "leaving history mode must restore preview highlights")
  assert(vim.wo[preview_win].number == true, "leaving history mode must restore preview line numbers")
  assert(files_picker.list:get(1).file == "other.lua", "typing switches the left pane back to files")
  api.nvim_buf_set_lines(files_picker.input.win.buf, 0, -1, false, { "" })
  api.nvim_exec_autocmds("TextChangedI", { buffer = files_picker.input.win.buf })
  expect_right(files_picker, "search.lua")
  assert(files_picker.list:get(1).history == "search", "clearing the input returns to history")
  files_picker:close()

  require("snacks").picker.pick("grep", { cwd = project })
  assert(vim.wait(2000, function() return #require("snacks").picker.get({ source = "grep" }) > 0 end),
    "grep picker should open")
  local mode_picker = require("snacks").picker.get({ source = "grep" })[1]
  assert(mode_picker._search_mode == "normal", "grep starts in persisted normal mode")
  mode_picker.opts.actions.search_mode(mode_picker)
  assert(mode_picker._search_mode == "regex", "Ctrl+r cycles to regex mode")
  mode_picker.opts.actions.search_mode(mode_picker)
  assert(mode_picker._search_mode == "literal", "Ctrl+r cycles to literal mode")
  assert(mode_picker.opts.win.input.keys["<C-R>"], "grep Ctrl+r must be a mode toggle")
  mode_picker.opts.actions.search_mode(mode_picker)
  assert(mode_picker._search_mode == "normal", "mode cycle returns to normal")
  mode_picker.opts.actions.search_mode(mode_picker)
  mode_picker.opts.actions.search_mode(mode_picker)
  assert(mode_picker._search_mode == "literal", "literal mode can be selected")
  mode_picker.input:set(nil, "# A downloaded /dev/fd script -- literal")
  mode_picker:find({ refresh = true })
  assert(vim.wait(1500, function() return mode_picker.input:get() == "# A downloaded /dev/fd script -- literal" end),
    "literal mode accepts pasted text without parsing it")
  -- Literal mode is case-sensitive and keeps `--` inside the pattern.
  vim.fn.writefile({ "ExactCase -- literal" }, project .. "/literal.lua")
  mode_picker.input:set(nil, "ExactCase -- literal")
  mode_picker:find({ refresh = true })
  assert(vim.wait(3000, function()
    for i = 1, mode_picker.list:count() do
      local file = mode_picker.list:get(i).file
      if file and file:find("literal.lua", 1, true) then return true end
    end
  end), "literal mode must match exact case and keep -- in the pattern")
  mode_picker.input:set(nil, "exactcase -- literal")
  mode_picker:find({ refresh = true })
  assert(vim.wait(2000, function() return not mode_picker:is_active() end),
    "literal mode search should settle")
  for i = 1, mode_picker.list:count() do
    local file = mode_picker.list:get(i).file
    assert(not (file and file:find("literal.lua", 1, true)),
      "literal mode must stay case-sensitive")
  end
  mode_picker.opts.actions.search_mode(mode_picker)
  assert(mode_picker._search_mode == "normal", "mode can return to normal")
  mode_picker.input:set(nil, "")
  mode_picker:find({ refresh = true })
  local picker = mode_picker
  assert(vim.wait(2000, function() return not picker:is_active() end), "grep results should settle")
  assert(picker.list:get(1).history == "needle", "grep picker must show the newest query first")
  expect_right(picker, "search.lua:1")
  assert(#vim.tbl_filter(function(line) return line:find("search.lua", 1, true) end, right_lines(picker)) == 1,
    "grep history must show each matching file once")
  picker.list:move(2, true)
  expect_right(picker, "other.lua:2")
  assert(not table.concat(right_lines(picker), "\n"):find("search.lua", 1, true), "stale results must disappear")
  assert(type(picker.opts.actions.search_mode) == "function", "content search mode action must be registered")
  assert(picker.opts.win.input.keys["<C-R>"], "Ctrl+r must cycle the content search mode")
  api.nvim_set_current_win(picker.input.win.win)
  api.nvim_feedkeys(api.nvim_replace_termcodes("<C-l>", true, false, true), "xt", false)
  assert(api.nvim_get_current_win() == picker.preview.win.win, "Ctrl+l should focus matching files")
  api.nvim_feedkeys(api.nvim_replace_termcodes("<CR>", true, false, true), "xt", false)
  assert(vim.wait(1000, function() return picker.closed end), "Enter in the right pane must open the file")
  assert(api.nvim_buf_get_name(0) == project .. "/other.lua", "the right pane opens the selected file")
  assert(api.nvim_win_get_cursor(0)[1] == 2, "grep history should jump to the first matching line")
  assert(history.list("grep", project)[1] == "other", "opening a history result must promote the query")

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

  -- A broad query keeps streaming beyond 100 entries, and no hits clears the list.
  for i = 1, 105 do
    vim.fn.writefile({ "match_all" }, project .. ("/fixture-%03d.txt"):format(i))
  end
  history.record("grep", project, "never_matches")
  history.record("grep", project, "match_all")
  local streaming = Snacks.picker.grep({ cwd = project })
  assert(vim.wait(2500, function() return #right_lines(streaming) == 105 end),
    "all 105 matching files should be available")
  streaming.list:move(2, true)
  expect_right(streaming, "No matching files")
  -- Typing a 0-match query updates the title immediately and restores preview options.
  api.nvim_buf_set_lines(streaming.input.win.buf, 0, -1, false, { "zzzz_never_found" })
  api.nvim_exec_autocmds("TextChangedI", { buffer = streaming.input.win.buf })
  assert(vim.wait(2000, function()
    return not streaming:is_active() and streaming.title ~= "Content Search History"
  end), "0-match query must switch the title out of history mode")
  assert(vim.bo[streaming.preview.win.buf].filetype ~= "snacks_picker_history_files",
    "0-match query must clear the history files buffer from preview")
  assert(vim.wo[streaming.preview.win.win].number == true,
    "0-match query must restore preview line numbers")
  streaming:close()

  -- Single-dir pickers (<leader>fg / <leader>fG) match the same history root and keep paths relative.
  history.record("grep", project, "needle -- -t lua")
  local dirs_grep = Snacks.picker.pick("grep", { dirs = { project } })
  assert(vim.wait(2000, function() return not dirs_grep:is_active() and dirs_grep.list:count() > 0 end))
  assert(dirs_grep.list:get(1).history == "needle -- -t lua")
  expect_right(dirs_grep, "extra options")
  -- Pressing confirm on an extra-options history item loads it into the input and runs it.
  dirs_grep.opts.actions.confirm(dirs_grep, dirs_grep:current())
  assert(vim.wait(2000, function()
    return dirs_grep.input:get() == "needle -- -t lua" and dirs_grep.title ~= "Content Search History"
  end), "confirming an extra-options history entry should load and run it")
  dirs_grep:close()
end, debug.traceback)
if not ok then
  vim.api.nvim_err_writeln(err)
  vim.cmd("cquit")
end
print("picker_history_spec: OK")
vim.cmd("qa!")
