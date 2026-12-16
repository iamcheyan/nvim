local this_file = debug.getinfo(1, "S").source:sub(2)
local nvim_root = vim.fn.fnamemodify(this_file, ":h:h")
vim.opt.runtimepath:prepend(nvim_root)
package.path = nvim_root .. "/lua/?.lua;" .. nvim_root .. "/lua/?/init.lua;" .. package.path

vim.cmd.colorscheme("blue")
local ui = require("config.ui_highlights")
ui.apply()
local options = ui.bufferline_highlights()

local strip = vim.api.nvim_get_hl(0, { name = "TabLineFill", link = false }).bg
assert(options.trunc_marker.bg == strip and options.fill.bg == strip,
  "BufferLine truncation markers and unused fill should use the strip background")

for _, name in ipairs({ "BufferLineFill", "BufferLineNewBuffer", "BufferLineTruncMarker" }) do
  local hl = vim.api.nvim_get_hl(0, { name = name, link = false })
  assert(hl.bg == strip, name .. " should use the strip background")
end

print("bufferline_trunc_background_spec: OK")
