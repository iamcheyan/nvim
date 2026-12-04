-- Run from the checkout:
-- nvim --headless -u init.lua -c "lua dofile('tests/visual_grep_spec.lua')"
local api = vim.api
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h:h")
vim.opt.runtimepath:prepend(root)
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path

local dir = vim.fn.tempname() .. "/visual_grep"
vim.fn.mkdir(dir .. "/.git", "p")
vim.fn.writefile({ "alpha", "beta", "gamma" }, dir .. "/sample.txt")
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
end, debug.traceback)
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd("cquit")
end
print("visual_grep_spec: OK")
vim.cmd("qa!")
