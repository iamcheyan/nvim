local M = {}

function M.selection()
  local mode = vim.fn.mode()
  if not mode:match("^[vV\022]") then return "" end
  local start = vim.fn.getpos("v")
  local finish = vim.fn.getpos(".")
  local start_row, end_row = start[2], finish[2]
  local start_col, end_col = start[3], finish[3]
  if start_row > end_row or (start_row == end_row and start_col > end_col) then
    start_row, end_row, start_col, end_col = end_row, start_row, end_col, start_col
  end
  local lines = vim.api.nvim_buf_get_lines(0, start_row - 1, end_row, false)
  if mode == "V" then
    return table.concat(lines, " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
  end
  if #lines == 0 then return "" end
  lines[1] = lines[1]:sub(start_col)
  lines[#lines] = lines[#lines]:sub(1, end_col)
  return table.concat(lines, " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
end

function M.grep()
  local search = M.selection()
  if search == "" then return end
  vim.cmd("normal! \27")
  require("snacks").picker.pick("grep", {
    search = search,
    dirs = { vim.uv.cwd() },
  })
end

return M
