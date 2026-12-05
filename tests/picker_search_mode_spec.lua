-- Run from the checkout:
-- nvim --headless -u init.lua -c "lua dofile('tests/picker_search_mode_spec.lua')"
local this = debug.getinfo(1, "S").source:sub(2)
local root = vim.fn.fnamemodify(this, ":h:h")
vim.opt.runtimepath:prepend(root)
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path

local mode = require("config.picker_search_mode")
local saved_mode = mode.get()
mode.set("normal")
local ok, err = xpcall(function()
  assert(mode.names.normal == "普通匹配")
  assert(mode.names.regex == "正则匹配")
  assert(mode.names.literal == "原样搜索")
  assert(mode.next("normal") == "regex")
  assert(mode.next("regex") == "literal")
  assert(mode.next("literal") == "normal")
  assert(mode.next("unknown") == "normal")

  mode.set("normal")
  assert(mode.get() == "normal")
  mode.set("literal")
  assert(mode.get() == "literal")

  package.loaded["config.picker_search_mode"] = nil
  local reloaded = require("config.picker_search_mode")
  assert(reloaded.get() == "literal", "search mode must persist across module reload")
  reloaded.set(saved_mode)
end, debug.traceback)
if not ok then
  pcall(mode.set, saved_mode)
  vim.api.nvim_err_writeln(err)
  vim.cmd("cquit")
end
print("picker_search_mode_spec: OK")
vim.cmd("qa!")
