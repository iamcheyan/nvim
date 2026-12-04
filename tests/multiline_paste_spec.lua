-- Run from the checkout:
-- nvim --headless -u init.lua -c "lua dofile('tests/multiline_paste_spec.lua')"
local api = vim.api
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h:h")
vim.opt.runtimepath:prepend(root)
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path

local dir = vim.fn.tempname() .. "/multiline_paste"
vim.fn.mkdir(dir .. "/.git", "p")
vim.fn.writefile({ "alpha one", "beta two", "unrelated" }, dir .. "/sample.txt")
vim.cmd("cd " .. vim.fn.fnameescape(dir))

local ok, err = xpcall(function()
  local original_paste = vim.paste
  local picker = Snacks.picker.grep({ cwd = dir })
  assert(vim.wait(2000, function() return picker.input.win:valid() end), "grep input must open")

  -- Pressing Enter/pasting a multi-line block must search across lines instead
  -- of being flattened into a single-line query by the prompt buffer.
  assert(vim.paste({ "alpha one", "beta two" }, -1), "multi-line paste must be consumed by the picker")
  assert(vim.wait(2000, function() return picker.opts.multiline_query == "alpha one\nbeta two" end),
    "multi-line paste must switch to multiline search")
  assert(vim.wait(1000, function() return picker.input:get() == "alpha one beta two" end),
    "the prompt must show a single-line display query")
  assert(vim.wait(2500, function()
    local item = picker.list:get(1)
    return item ~= nil and item.file ~= nil and item.file:find("sample.txt", 1, true) ~= nil
  end), "multiline paste must find the cross-line match")

  -- Editing the prompt returns to ordinary single-line search.
  api.nvim_buf_set_lines(picker.input.win.buf, 0, -1, false, { "alpha" })
  api.nvim_exec_autocmds("TextChangedI", { buffer = picker.input.win.buf })
  assert(vim.wait(1500, function() return picker.opts.multiline_query == nil end),
    "typing must leave multiline paste mode")
  picker:close()
  assert(vim.wait(500, function() return vim.paste == original_paste end),
    "closing the picker must restore the original vim.paste")

  -- A single-line paste keeps the normal Snacks behaviour.
  local single = Snacks.picker.grep({ cwd = dir })
  assert(vim.wait(2000, function() return single.input.win:valid() end))
  vim.paste({ "unrelated" }, -1)
  assert(vim.wait(1000, function() return single.opts.multiline_query == nil end),
    "single-line paste must not enable multiline search")
  single:close()
end, debug.traceback)
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd("cquit")
end
print("multiline_paste_spec: OK")
vim.cmd("qa!")
