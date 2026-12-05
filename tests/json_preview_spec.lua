-- Run from the repository with the plugin installed and jq on PATH:
-- NVIM_MODE=daily nvim --headless -i NONE --cmd 'set rtp^=.' -u init.lua -l tests/json_preview_spec.lua
-- Cross-session persistence: use the same XDG_STATE_HOME, JSON_PREVIEW_FILE,
-- and run once with JSON_PREVIEW_PHASE=save, then once with phase=restore.
assert(vim.fn.exists(':JsonPreview') == 2, 'JsonPreview must be available on demand')
assert(vim.fn.maparg("<leader>jv", "n", false, true).desc == require("config.ui_language").t("JSON: Preview in split"))
local function keys(sequence)
  vim.api.nvim_feedkeys(vim.keycode(sequence), 'xt', false)
end

if vim.env.JSON_PREVIEW_PHASE then
  local phase = vim.env.JSON_PREVIEW_PHASE
  vim.cmd.edit(vim.env.JSON_PREVIEW_FILE)
  local source_buf = vim.api.nvim_get_current_buf()
  vim.cmd.JsonPreview()
  if phase == 'save' then
    keys('zM')
    assert(vim.fn.foldclosed(2) == 2, 'fixture root object should be folded before closing')
    vim.cmd.close()
  elseif phase == 'restore' then
    assert(vim.fn.foldclosed(2) == 2, 'fold state should survive closing Neovim and reopening the preview')
    vim.cmd.close()
    vim.api.nvim_buf_set_lines(source_buf, 0, -1, false, { '{"outer":{"changed":true}}' })
    vim.cmd.JsonPreview()
    assert(vim.fn.foldclosed(2) == -1, 'changed JSON should start with its own expanded fold state')
    keys('q')
  else
    error('unknown JSON preview test phase: ' .. phase)
  end
  vim.cmd('qa!')
  return
end
local source = vim.api.nvim_get_current_buf()
local text = { '{"items":[{"name":"demo"}],"enabled":true}' }
local function set_lines(lines)
  vim.api.nvim_buf_set_lines(source, 0, -1, false, lines)
end
local function check_source(lines)
  assert(vim.deep_equal(vim.api.nvim_buf_get_lines(source, 0, -1, false), lines), 'source was changed')
end

set_lines(text)
keys('<leader>jv')
local preview = vim.api.nvim_get_current_buf()
assert(preview ~= source and vim.bo.buftype == 'nofile' and vim.bo.filetype == 'json')
assert(vim.bo.readonly and not vim.bo.modifiable and not vim.bo.modified)
assert(vim.deep_equal(vim.json.decode(table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n')),
  vim.json.decode(text[1])))
assert(vim.fn.foldlevel(4) > 0, 'nested objects should be foldable')
keys('zM')
assert(vim.fn.foldclosed(4) > 0, 'nested objects should close')
keys('zR')
assert(vim.fn.foldclosed(4) == -1, 'nested objects should reopen')
check_source(text)
keys('q')
assert(vim.api.nvim_get_current_buf() == source and not vim.api.nvim_buf_is_valid(preview))

-- A normal-mode preview must include the entire document, even when the
-- cursor is on a line that happens to be a valid standalone JSON value.
local multiline = { '[', '  1', ']' }
set_lines(multiline)
vim.api.nvim_win_set_cursor(0, { 2, 0 })
vim.cmd.JsonPreview()
assert(vim.api.nvim_get_current_line() == '[', 'preview should include the root array')
vim.cmd.close()
check_source(multiline)

local log = { 'before', 'INFO response={"items":[1,2]}', 'after' }
set_lines(log)
vim.api.nvim_win_set_cursor(0, { 2, 0 })
keys('V<leader>jv')
assert(vim.api.nvim_get_current_buf() ~= source and vim.api.nvim_get_current_line() == '{')
vim.cmd.close()
check_source(log)

local invalid = { '{"items":' }
set_lines(invalid)
local wins = #vim.api.nvim_list_wins()
vim.cmd.JsonPreview()
assert(vim.api.nvim_get_current_buf() == source and #vim.api.nvim_list_wins() == wins)
check_source(invalid)
print('json_preview_spec: OK')
