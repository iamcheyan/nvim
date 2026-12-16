local M = {}
local namespace = vim.api.nvim_create_namespace("DocumentEndOfFile")

local function update(buf)
  if not vim.api.nvim_buf_is_loaded(buf) then return end
  if vim.bo[buf].buftype ~= "" or not vim.bo[buf].buflisted then
    vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
    return
  end

  local last = vim.api.nvim_buf_line_count(buf) - 1
  local mark = vim.api.nvim_buf_get_extmark_by_id(buf, namespace, 1, {})
  if mark[1] == last and mark[2] == 0 then return end
  vim.api.nvim_buf_set_extmark(buf, namespace, last, 0, {
    id = 1,
    right_gravity = false,
    undo_restore = false,
    virt_lines = { { { "[EOF]", "DocumentEndOfFile" } } },
  })
end

local function show_at_end()
  local buf = vim.api.nvim_get_current_buf()
  if not vim.bo[buf].buflisted or vim.bo[buf].buftype ~= "" then return end
  local last, height = vim.api.nvim_buf_line_count(buf), vim.fn.winheight(0)
  if height > 1 and vim.fn.line(".") == last and vim.fn.winline() == height then
    -- Reaching an already visible final line can leave its virtual line just
    -- outside the window. Scroll one display row to give it room.
    vim.cmd.normal({ bang = true, args = { vim.keycode("<C-e>") } })
  end
end

function M.setup()
  local group = vim.api.nvim_create_augroup("DocumentEndOfFile", { clear = true })
  local function highlight()
    vim.api.nvim_set_hl(0, "DocumentEndOfFile", { reverse = true, cterm = { reverse = true } })
  end
  highlight()
  vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = highlight })
  vim.api.nvim_create_autocmd({ "BufWinEnter", "TextChanged", "TextChangedI", "TextChangedP" }, {
    group = group,
    callback = function(ev) update(ev.buf) end,
  })
  vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "WinResized" }, {
    group = group,
    callback = show_at_end,
  })
  update(vim.api.nvim_get_current_buf())
end

return M
