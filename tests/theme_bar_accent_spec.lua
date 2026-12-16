-- Run: nvim --headless -u NONE -l tests/theme_bar_accent_spec.lua
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':h:h')
vim.opt.rtp:prepend(root)
vim.cmd.colorscheme('blue')
local ui = require('config.ui_highlights')
local function hl(group)
  return vim.api.nvim_get_hl(0, { name = group, link = false })
end

local function check_document_chrome(theme)
  vim.cmd.colorscheme(theme)
  ui.apply()
  ui.apply()
  local normal = hl('Normal')
  local document_bg = normal.bg
  if theme == 'oceanblack256' then
    assert(normal.bg == 0, 'oceanblack256 document background should be pure black')
    if normal.ctermbg == 0 then document_bg = 0 end
  end

  for _, group in ipairs({
    'BufferLineBufferSelected', 'StatusLine', 'StatusLineNC',
    'TabLineSel', 'WinBar', 'WinBarNC', 'TitleBar',
  }) do
    local style = hl(group)
    assert(style.bg == document_bg, theme .. ' ' .. group .. ' should blend into the document background')
    assert(style.fg == normal.fg, theme .. ' ' .. group .. ' should use document text color')
  end

  local inactive_bg
  for _, group in ipairs({ 'BufferLineBuffer', 'BufferLineBufferVisible', 'TabLine', 'TabLineFill', 'TitleBarNC' }) do
    local style = hl(group)
    assert(style.bg ~= document_bg, theme .. ' ' .. group .. ' should distinguish inactive tabs')
    assert(style.fg ~= normal.fg, theme .. ' ' .. group .. ' should soften inactive text')
    inactive_bg = inactive_bg or style.bg
    assert(style.bg == inactive_bg, theme .. ' inactive tabs should share one background')
  end

  local track = theme == 'default' and 0x25252a or inactive_bg
  assert(hl('SatelliteBackground').bg == track, theme .. ' scrollbar track should use its own theme surface')
  assert(hl('WinSeparator').fg == document_bg, theme .. ' split divider should disappear into the document')
end

local function check_tab_strip(theme)
  vim.cmd.colorscheme(theme)
  vim.o.termguicolors = false
  ui.apply()
  local normal, strip = hl('Normal'), hl('TabLineFill')
  local base_bg = normal.bg
  if theme == 'oceanblack256' and normal.ctermbg == 0 then base_bg = 0 end
  assert(strip.bg and strip.bg ~= base_bg, theme .. ' strip must be distinct from the document')
  for _, group in ipairs({ 'BufferLineBufferSelected', 'BufferLineTabSelected', 'TabLineSel' }) do
    local active = hl(group)
    assert(active.bg == base_bg and active.fg == normal.fg, theme .. ' ' .. group .. ' must match Normal')
    assert(active.ctermbg == normal.ctermbg and active.ctermfg == normal.ctermfg,
      theme .. ' ' .. group .. ' must match Normal in an indexed terminal')
  end
  for _, group in ipairs({ 'BufferLineBuffer', 'BufferLineBufferVisible', 'BufferLineFill',
    'BufferLineBackground', 'BufferLineTab', 'TabLine' }) do
    local inactive = hl(group)
    assert(inactive.bg == strip.bg, theme .. ' ' .. group .. ' must match the strip')
    assert(inactive.ctermbg and inactive.ctermbg == strip.ctermbg and inactive.ctermbg ~= normal.ctermbg,
      theme .. ' ' .. group .. ' must use a distinct, shared background in an indexed terminal')
  end
end

for _, theme in ipairs(vim.fn.getcompletion('', 'color')) do check_tab_strip(theme) end

for _, theme in ipairs({ 'default', 'oceanblack', 'oceanblack256' }) do
  check_document_chrome(theme)
end

vim.cmd.colorscheme('default')
ui.apply()
assert(vim.g.colors_name == 'default' and hl('Normal').bg == 0x000000 and hl('Normal').fg == 0xffffff)
assert(hl('TabLineFill').bg == 0x303030 and hl('TabLineFill').fg == 0xaaaaaa)
assert(hl('SnacksPickerTitle').bg == 0x000000 and hl('SnacksPickerTitle').fg == 0xffffff)
assert(hl('SnacksPickerMatch').fg == 0xffff00)
for _, group in ipairs({ 'NonText', 'Whitespace', 'SpecialKey' }) do
  assert(hl(group).fg == 0xaaaaaa, group .. ' should use the shared readable gray')
end

vim.cmd.colorscheme('blue')
ui.apply()
local blue_normal = hl('Normal')
assert(hl('BufferLineBufferSelected').bg == blue_normal.bg, 'Blue active tab should blend into the document')
assert(hl('StatusLine').bg == blue_normal.bg and hl('StatusLineNC').bg == blue_normal.bg, 'Blue status bars should blend into the document')
assert(hl('WinSeparator').fg == blue_normal.bg, 'Blue split divider should disappear into the document')
print('theme_bar_accent_spec: OK')
