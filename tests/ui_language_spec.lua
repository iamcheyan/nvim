-- Run from the checkout: nvim --headless -u NONE -l tests/ui_language_spec.lua
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h:h")
vim.opt.runtimepath:prepend(root)
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path

local state_dir = vim.fn.tempname()
vim.fn.mkdir(state_dir, "p")
local stdpath = vim.fn.stdpath
vim.fn.stdpath = function(kind)
  if kind == "state" then return state_dir end
  return stdpath(kind)
end
vim.g.nvim_ui_language = nil
local notifications = {}
local notify = vim.notify
vim.notify = function(message) notifications[#notifications + 1] = message end

local ui = require("config.ui_language")
assert(ui.current == "en", "English should be the default without a saved choice")
assert(ui.t("󰝰  New File in New Tab") == "󰝰  New File in New Tab")

ui.setup()
local context_menu = require("config.context_menu")
context_menu.setup()
vim.g.mapleader = " "
vim.keymap.set("n", "<leader>uL", function() end, { desc = "Toggle Relative Line Numbers" })
require("config.keymaps-defaults")
local language_lhs = vim.api.nvim_replace_termcodes("<leader>uE", true, true, true)
local relative_number_lhs = vim.api.nvim_replace_termcodes("<leader>uL", true, true, true)
assert(vim.fn.maparg(relative_number_lhs, "n", false, true).desc == "Toggle Relative Line Numbers",
  "the existing relative-number mapping must remain untouched")
assert(vim.fn.maparg(language_lhs, "n", false, true).desc == "Choose UI language",
  "the language selector should appear in the leader UI group")
local function popup_contains(text)
  return vim.fn.execute("silent menu PopUp"):find(text, 1, true) ~= nil
end

assert(ui.set("zh-CN"))
assert(popup_contains("在新标签页中新建文件"), "right-click menu should refresh in Chinese")
assert(ui.t("Select Tab Page:") == "选择标签页：")
assert(ui.t("<leader>gd") == "<leader>gd", "untranslated technical text should remain intact")
assert(vim.fn.maparg(language_lhs, "n", false, true).desc == "设置界面语言",
  "the leader language entry should update with the selected locale")
assert(vim.fn.maparg(relative_number_lhs, "n", false, true).desc == "Toggle Relative Line Numbers",
  "language changes must preserve the relative-number mapping")
local select_prompt, select_label
vim.ui.select = function(items, opts)
  select_prompt = opts.prompt
  select_label = opts.format_item(items[1])
end
ui.install_vim_ui_adapters()
vim.ui.select({ "File" }, { prompt = "Select Tab Page:" }, function() end)
assert(select_prompt == "选择标签页：" and select_label == "文件",
  "plugin-provided vim.ui.select prompts and labels should be localized")
local input_prompt
vim.ui.input = function(opts) input_prompt = opts.prompt end
ui.install_vim_ui_adapters()
vim.ui.input({ prompt = "Open folder: " }, function() end)
assert(input_prompt == "打开文件夹：", "plugin-provided vim.ui.input prompts should be localized")
local confirm_text, confirm_buttons
vim.fn.confirm = function(message, buttons) confirm_text, confirm_buttons = message, buttons return 1 end
ui.install_vim_ui_adapters()
vim.fn.confirm("Session restore encountered a missing path. Continue and refresh the session on exit?",
  "&Continue\n&Disable autosave", 1)
assert(confirm_text == "恢复会话时发现路径缺失。要继续并在退出时更新会话吗？"
  and confirm_buttons == "继续(&C)\n禁用自动保存(&D)", "plugin confirmation prompts should be localized")
local statusline_menu = require("config.statusline.menu")
statusline_menu.open("language", {
  { label = "Open Directory in Ranger", action = function() end },
})
local menu_buf = assert(_G._statusline_menu_buf)
local rendered = table.concat(vim.api.nvim_buf_get_lines(menu_buf, 0, -1, false), "\n")
assert(rendered:find("在 Ranger 中打开目录", 1, true), "statusline menus should use the selected language")
_G._statusline_menu_close()

assert(ui.set("ja"))
assert(vim.fn.maparg(language_lhs, "n", false, true).desc == "UI 言語を選択",
  "the leader language entry should follow Japanese")
assert(popup_contains("新しいタブでファイルを作成"), "right-click menu should refresh in Japanese")
assert(ui.t("Select Tab Page:") == "タブページを選択：")

vim.cmd("NvimLanguage en")
assert(ui.current == "en", ":NvimLanguage should switch immediately")
assert(popup_contains("New File in New Tab"), "right-click menu should refresh in English")
assert(vim.fn.readfile(state_dir .. "/ui-language")[1] == "en", "selection should persist in the state directory")
assert(#notifications == 6, "each language change and keymap refresh should report once")

local ok, err = ui.set("fr")
assert(not ok and err == "Use en, zh-CN, or ja", "unsupported languages should be rejected")
assert(vim.fn.readfile(state_dir .. "/ui-language")[1] == "en", "an invalid choice must not replace the saved language")

vim.notify = notify
vim.fn.stdpath = stdpath
vim.fn.delete(state_dir, "rf")
print("ui_language_spec: OK")
