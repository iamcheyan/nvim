-- Run from the checkout: nvim --headless -i NONE -l tests/reference_function_spec.lua
local api = vim.api
local original_cwd = vim.uv.cwd()
local root = vim.fn.tempname()
local source = root .. "/billing.py"
local note = root .. "/docs/reference/billing.py.md"
vim.fn.mkdir(root .. "/.git", "p")
vim.fn.writefile({
  "import math",
  "",
  "",
  "def helper(x):",
  "    return x",
  "",
  "",
  "class Invoice:",
  "    def total(self, items, tax):",
  "        subtotal = 0",
  "        for item in items:",
  "            subtotal += item",
  "        return subtotal * (1 + tax)",
  "",
  "    def other(self):",
  "        return 1",
  "",
  "",
  "def free_function(value):",
  "    return value + 1",
}, source)

local function lines(buf)
  return api.nvim_buf_get_lines(buf or 0, 0, -1, false)
end
local function keys(sequence)
  api.nvim_feedkeys(vim.keycode(sequence), "xt", false)
end
local function find_row(buf, pattern, start)
  for row, text in ipairs(lines(buf)) do
    if (not start or row >= start) and text:match(pattern) then return row end
  end
end
local function preview_text()
  local win = api.nvim_get_current_buf()
  local preview = assert(vim.b[win].lsp_floating_preview, "expected a K preview")
  local text = table.concat(lines(api.nvim_win_get_buf(preview)), "\n")
  return preview, text
end

local ok, err = xpcall(function()
  api.nvim_set_current_dir(root)
  vim.o.undofile = false
  vim.cmd.edit(vim.fn.fnameescape(source))
  local buf = api.nvim_get_current_buf()
  local editor = api.nvim_get_current_win()
  assert(vim.bo.filetype == "python")

  -- A REF created inside a function body belongs to the whole function.
  local total = find_row(buf, "^%s*def total")
  api.nvim_win_set_cursor(editor, { total + 2, 8 })
  keys("<leader>tR")
  assert(api.nvim_buf_get_name(0) == note, "creation should open the note")
  local marker_row = find_row(buf, "REF: docs/reference/billing.py.md#ref-")
  assert(marker_row == total, "marker must be placed directly above the function")
  assert(lines(buf)[marker_row]:match("^    # REF:"), "marker must keep the function's indentation")
  local signature = lines(buf)[marker_row + 1]
  assert(signature:match("^    def total%("), "function declaration must follow the marker")
  local marker = lines(buf)[marker_row]:match("#ref%-(%x+)")
  assert(marker and #marker == 16)

  local note_lines = lines(0)
  local metadata = table.concat(note_lines, "\n")
  assert(metadata:find("<!-- ref-symbol: ", 1, true), "the note must remember the function symbol")
  assert(metadata:find("def total(self, items, tax)", 1, true), "the note must remember the live signature")
  api.nvim_buf_set_lines(0, -1, -1, false, { "Total cost including tax." })
  vim.cmd("silent write")
  assert(vim.wait(1500, function() return api.nvim_get_current_buf() == buf end))

  -- The function body is now four lines further down.
  local body = find_row(buf, "^%s*def total") + 1
  local body_end = find_row(buf, "^%s*def other") - 2
  for _, row in ipairs({ body, math.floor((body + body_end) / 2), body_end }) do
    api.nvim_win_set_cursor(editor, { row, 8 })
    keys("K")
    local preview, text = preview_text()
    assert(text:find("def total(self, items, tax)", 1, true), "preview must show the live signature")
    assert(text:find("Total cost including tax.", 1, true), "preview must show the note")
    api.nvim_win_close(preview, false)
  end

  -- Moving the function in the file does not detach the note.
  api.nvim_buf_set_lines(buf, 0, 0, false, { "", "", "", "" })
  local moved = find_row(buf, "^%s*def total") + 2
  api.nvim_win_set_cursor(editor, { moved, 8 })
  keys("K")
  local preview, text = preview_text()
  assert(text:find("Total cost including tax.", 1, true))
  api.nvim_win_close(preview, false)

  -- Creating again from inside the function reuses its note and marker.
  keys("<leader>tR")
  assert(api.nvim_buf_get_name(0) == note)
  local markers = 0
  for _, text in ipairs(lines(buf)) do
    if text:find("#ref-" .. marker, 1, true) then markers = markers + 1 end
  end
  assert(markers == 1, "creating again must not duplicate the marker")
  api.nvim_set_current_win(editor)
  vim.cmd.buffer(buf)

  -- A function without a note keeps the original K behaviour.
  local other = find_row(buf, "^%s*def other") + 1
  local keyword_hits = 0
  api.nvim_create_user_command("TestKeyword", function() keyword_hits = keyword_hits + 1 end, { nargs = "*" })
  vim.bo.keywordprg = ":TestKeyword"
  api.nvim_win_set_cursor(editor, { other, 8 })
  keys("K")
  assert(keyword_hits == 1, "functions without a REF must keep the normal K")
  vim.bo.keywordprg = ""

  -- Line-level references still work for code that is not inside a function.
  api.nvim_win_set_cursor(editor, { assert(find_row(buf, "^import math$")), 0 })
  keys("<leader>tR")
  local line_marker = find_row(buf, "REF: docs/reference/billing.py.md#ref-", 1)
  assert(lines(buf)[line_marker]:match("^# REF:") and lines(buf)[line_marker + 1] == "import math")
  api.nvim_buf_set_lines(0, -1, -1, false, { "Line-level note." })
  vim.cmd("silent write")
  assert(vim.wait(1500, function() return api.nvim_get_current_buf() == buf end))
  api.nvim_win_set_cursor(editor, { line_marker + 1, 0 })
  keys("K")
  local _, line_text = preview_text()
  assert(line_text:find("Line-level note.", 1, true))
end, debug.traceback)
api.nvim_set_current_dir(original_cwd)
vim.fn.delete(root, "rf")
assert(ok, err)
print("reference_function_spec: OK")
