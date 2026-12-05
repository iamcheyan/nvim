local M = {}

function M.selection()
  local mode = vim.fn.mode()
  if not mode:match("^[vV\022]") then return "" end
  local ok, lines = pcall(vim.fn.getregion, vim.fn.getpos("v"), vim.fn.getpos("."), { type = mode })
  if not ok or type(lines) ~= "table" or #lines == 0 then return "" end
  return table.concat(lines, "\n")
end

function M.grep()
  local raw = M.selection()
  if raw == "" then return end
  local multiline = require("config.multiline_grep")
  local search = multiline.normalize(raw)
  if search == "" then return end
  vim.cmd("normal! \27")
  local is_multi = multiline.is_multiline(search)
  require("snacks").picker.pick("grep", {
    search = is_multi and multiline.display(search) or search,
    multiline_query = is_multi and search or nil,
    dirs = { vim.uv.cwd() },
  })
end

return M
