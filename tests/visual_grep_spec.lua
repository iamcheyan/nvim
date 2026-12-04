-- Run from the checkout:
-- nvim --headless -u init.lua -c "lua dofile('tests/visual_grep_spec.lua')"
local api = vim.api
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h:h")
vim.opt.runtimepath:prepend(root)
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path

local dir = vim.fn.tempname() .. "/visual_grep"
vim.fn.mkdir(dir .. "/.git", "p")
vim.fn.writefile({ "alpha", "beta", "gamma", "alpha one", "beta two" }, dir .. "/sample.txt")
vim.cmd("cd " .. vim.fn.fnameescape(dir))
vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/sample.txt"))

local ok, err = xpcall(function()
  vim.cmd("normal! ggVj")
  assert(vim.fn.mode():find("^[vV]"), "test must leave a Visual selection active")
  local mapping = vim.fn.maparg("<leader>/", "x", false, true)
  assert(mapping.callback, "Visual <leader>/ must have a callback")
  mapping.callback()
  local picker
  assert(vim.wait(2000, function()
    picker = Snacks.picker.get({ source = "grep" })[1]
    return picker ~= nil and picker.input.filter.search == "alpha beta"
  end), "Visual <leader>/ must start grep with the selected text")
  assert(picker.opts.dirs == nil or picker.opts.dirs[1] == dir,
    "Visual grep should search the current working directory")
  picker:close()

  vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/sample.txt"))
  vim.cmd("normal! 4Gv$")
  vim.cmd("normal! jVj")
  require("config.visual_grep").grep()
  local multiline
  assert(vim.wait(2000, function()
    multiline = Snacks.picker.get({ source = "grep" })[1]
    return multiline ~= nil and multiline.opts.multiline_query == "alpha one\nbeta two"
  end), "multiline selection must enable multiline grep")
  assert(multiline.input.filter.search == "alpha one beta two", "picker input keeps a one-line display query")
  assert(vim.wait(2500, function()
    return multiline.list:count() > 0 and multiline.list:get(1).file:find("sample.txt", 1, true) ~= nil
  end), "multiline grep must return the matching file")
  vim.api.nvim_buf_set_lines(multiline.input.win.buf, 0, -1, false, { "alpha one" })
  vim.api.nvim_exec_autocmds("TextChangedI", { buffer = multiline.input.win.buf })
  assert(vim.wait(1500, function() return multiline.opts.multiline_query == nil end),
    "typing a new query must leave multiline selection mode")
  multiline:close()
end, debug.traceback)
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd("cquit")
end
print("visual_grep_spec: OK")
vim.cmd("qa!")
