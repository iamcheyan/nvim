-- Run from the checkout: nvim --headless -i NONE -l tests/reference_spec.lua
local api = vim.api
local original_cwd = vim.uv.cwd()
local root = vim.fn.tempname()
local source = root .. "/src/sample file.py"
local note = root .. "/docs/reference/src/sample file.py.md"
vim.fn.mkdir(root .. "/.git", "p")
vim.fn.mkdir(root .. "/src", "p")
vim.fn.writefile({ "def example():", "    return 1", "", "def extra():", "    return 2" }, source)

local function line(buf, row)
  return api.nvim_buf_get_lines(buf, row - 1, row, false)[1]
end
local function keys(sequence)
  api.nvim_feedkeys(vim.keycode(sequence), "xt", false)
end

local ok, err = xpcall(function()
  api.nvim_set_current_dir(root)
  vim.o.undofile = false
  vim.cmd.edit(vim.fn.fnameescape(source))
  local buf = api.nvim_get_current_buf()
  assert(vim.bo.filetype == "python")
  local editor = api.nvim_get_current_win()
  api.nvim_win_set_cursor(0, { 2, 6 })
  vim.cmd("ReferenceCreate!") -- exercise the legacy line-level workflow
  assert(api.nvim_buf_get_name(0) == note, "creation should open the note")
  local marker = assert(line(buf, 2):match("^    # REF: docs/reference/src/sample file%.py%.md#ref%-(%x+)$"))
  assert(#marker == 16 and line(buf, 3) == "    return 1")
  assert(vim.fn.readfile(source)[2] == "    return 1", "creation must not save the source silently")
  assert(line(0, 3) == '<a id="ref-' .. marker .. '"></a>')
  api.nvim_buf_set_lines(0, -1, -1, false, { "First reference notes." })
  vim.cmd("silent write")
  assert(vim.wait(1200, function() return api.nvim_get_current_buf() == buf end), "saving must return to the source")
  assert(api.nvim_get_current_win() == editor and vim.deep_equal(api.nvim_win_get_cursor(0), { 3, 6 }))
  assert(vim.fn.filereadable(note) == 1)

  -- Add a second section on disk without loading the note. Hover should show
  -- only the linked section and leave the normal buffer list/jumplist alone.
  vim.cmd.bwipeout(vim.fn.bufnr(note))
  vim.fn.writefile({ "", '<a id="ref-0000000000000000"></a>', "## Unrelated section" }, note, "a")
  local function check_preview(win, row)
    local origin = api.nvim_get_current_buf()
    local before = vim.fn.getjumplist()
    local cursor = api.nvim_win_get_cursor(win)
    keys("K")
    local preview = vim.b[origin].lsp_floating_preview
    assert(preview and api.nvim_win_is_valid(preview), "K must open a reference preview")
    local preview_buf = api.nvim_win_get_buf(preview)
    local text = table.concat(api.nvim_buf_get_lines(preview_buf, 0, -1, false), "\n")
    assert(text:find("First reference notes.", 1, true) and not text:find("Unrelated section", 1, true))
    assert(not vim.bo[preview_buf].modifiable)
    assert(api.nvim_get_current_win() == win and vim.deep_equal(api.nvim_win_get_cursor(win), cursor))
    assert(vim.deep_equal(vim.fn.getjumplist(), before), "preview must not add a jump")
    assert(vim.fn.bufexists(note) == 0, "preview must not load the note into the editor")
    keys("K")
    assert(api.nvim_get_current_win() == preview, "second K should focus the preview for scrolling")
    keys("q")
    assert(api.nvim_get_current_win() == win and not api.nvim_win_is_valid(preview))
    if row then assert(api.nvim_win_get_cursor(win)[1] == row) end
  end
  check_preview(editor, 3)
  api.nvim_win_set_cursor(0, { 2, 0 })
  check_preview(editor, 2)
  local keyword_hits = 0
  api.nvim_create_user_command("TestKeyword", function() keyword_hits = keyword_hits + 1 end, { nargs = "*" })
  vim.bo.keywordprg = ":TestKeyword"
  api.nvim_win_set_cursor(0, { 5, 4 })
  keys("K")
  assert(keyword_hits == 1, "K without a REF should still use the configured keywordprg")
  vim.bo.keywordprg = ""
  if require("config.mode").current == "full" then
    require("lazy").load({ plugins = { "VimQuest.nvim" } })
    api.nvim_win_set_cursor(0, { 3, 6 })
    check_preview(editor, 3)

    -- Exercise the buffer-local K installed by the real LSP attachment callback
    -- without requiring a language server or making an external hover request.
    local hover_hits = 0
    local saved_hover = package.loaded.hover
    package.loaded.hover = { open = function() hover_hits = hover_hits + 1 end }
    vim.lsp.config.basedpyright.on_attach({ server_capabilities = {}, supports_method = function() return false end }, buf)
    check_preview(editor, 3)
    assert(hover_hits == 0, "LSP hover must not take over a REF preview")
    api.nvim_win_set_cursor(0, { 5, 4 })
    keys("K")
    assert(hover_hits == 1, "LSP buffers must retain hover away from REF entries")
    package.loaded.hover = saved_hover
    vim.keymap.del("n", "K", { buffer = buf })
  end

  vim.cmd.TodoPanel()
  local sidebar_buf = api.nvim_get_current_buf()
  local function find_ref()
    for row, text in ipairs(api.nvim_buf_get_lines(sidebar_buf, 0, -1, false)) do
      if text:find("#ref-" .. marker, 1, true) then return row end
    end
  end
  assert(vim.wait(3000, function() return find_ref() ~= nil end), "Todo must show the unsaved REF immediately")
  local sidebar = api.nvim_get_current_win()
  api.nvim_win_set_cursor(0, { find_ref(), 0 })
  check_preview(sidebar, find_ref())
  keys("<CR>")
  assert(api.nvim_get_current_buf() == buf and api.nvim_win_get_cursor(0)[1] == 2, "Todo must jump to the REF comment")

  local function sidebar_contains(text)
    return table.concat(api.nvim_buf_get_lines(sidebar_buf, 0, -1, false), "\n"):find(text, 1, true) ~= nil
  end
  local function save_title(lines)
    api.nvim_set_current_win(editor)
    api.nvim_win_set_cursor(editor, { 3, 6 })
    keys("gd")
    assert(api.nvim_buf_get_name(0) == note)
    vim.list_extend(lines, { "", '<a id="ref-0000000000000000"></a>', "# Another reference" })
    api.nvim_buf_set_lines(0, 4, -1, false, lines)
    vim.cmd("silent write")
  end
  -- Each entry uses only its own section, not the file's heading, the template
  -- heading, a code example, or a different REF's heading in the same file.
  save_title({ "```sh", "# not a title", "```", "# 计算含税金额", "First reference notes." })
  assert(vim.wait(3000, function() return sidebar_contains("计算含税金额  L2") end), "saving a title must update Todo")
  assert(not find_ref() and not sidebar_contains("Another reference"))
  local titled_row
  for row, text in ipairs(api.nvim_buf_get_lines(sidebar_buf, 0, -1, false)) do
    if text:find("计算含税金额  L2", 1, true) then titled_row = row; break end
  end
  api.nvim_set_current_win(sidebar)
  api.nvim_win_set_cursor(sidebar, { assert(titled_row), 0 })
  keys("K")
  local titled_preview = assert(vim.b[sidebar_buf].lsp_floating_preview)
  assert(vim.deep_equal(api.nvim_win_get_cursor(sidebar), { titled_row, 0 }))
  api.nvim_win_close(titled_preview, false)
  keys("<CR>")
  assert(api.nvim_get_current_buf() == buf and api.nvim_win_get_cursor(0)[1] == 2,
    "a titled entry must still jump to its REF comment")
  save_title({ "# 金额计算规则 ##", "First reference notes." })
  assert(vim.wait(3000, function() return sidebar_contains("金额计算规则  L2") end), "renaming a title must update Todo")
  save_title({ "", "First reference notes." })
  assert(vim.wait(3000, function() return find_ref() ~= nil end), "removing the title must restore the original label")
  assert(not sidebar_contains("金额计算规则") and not sidebar_contains("Another reference"),
    "a missing title must not use an old title or the next section's title")
  api.nvim_set_current_win(editor)
  vim.cmd.buffer(buf)
  api.nvim_win_set_cursor(editor, { 3, 6 })
  keys("gd")
  assert(api.nvim_buf_get_name(0) == note and line(0, 3) == '<a id="ref-' .. marker .. '"></a>')
  keys("<C-o>")
  assert(api.nvim_get_current_buf() == buf and vim.deep_equal(api.nvim_win_get_cursor(0), { 3, 6 }))

  -- If the note is already open, use its current text, even if not saved.
  local note_buf = vim.fn.bufnr(note)
  api.nvim_buf_set_lines(note_buf, 4, 5, false, { "Unsaved reference text." })
  keys("K")
  local preview = assert(vim.b[buf].lsp_floating_preview)
  local text = table.concat(api.nvim_buf_get_lines(api.nvim_win_get_buf(preview), 0, -1, false), "\n")
  assert(text:find("Unsaved reference text.", 1, true), "preview must use edits in the loaded note")
  api.nvim_win_close(preview, false)

  -- A new reference shares the Markdown file, but gets its own stable anchor.
  api.nvim_win_set_cursor(0, { 5, 4 })
  vim.cmd("ReferenceCreate!")
  assert(api.nvim_buf_get_name(0) == note)
  local other = assert(line(buf, 5):match("#ref%-(%x+)$"))
  assert(other ~= marker and vim.fn.search("First reference notes", "nw") > 0)
  vim.cmd("silent write")
  assert(vim.wait(1200, function() return api.nvim_get_current_buf() == buf end))
  api.nvim_buf_set_lines(buf, 0, 0, false, { "# Shift the source lines" })
  api.nvim_win_set_cursor(0, { 4, 6 })
  keys("gd")
  assert(api.nvim_buf_get_name(0) == note and vim.fn.line(".") == 4, "old anchor must survive moved source lines")
  keys("<C-o>")
  assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 4, 6 }))
  vim.cmd.file(vim.fn.fnameescape(root .. "/src/renamed.py"))
  keys("gd")
  assert(api.nvim_buf_get_name(0) == note, "renaming the source must not break an existing marker")
  keys("<C-o>")
  assert(api.nvim_get_current_buf() == buf and vim.deep_equal(api.nvim_win_get_cursor(0), { 4, 6 }))

  local script = root .. "/script.py"
  vim.fn.writefile({ "#!/usr/bin/env python3", "print('hello')" }, script)
  vim.cmd("hide edit " .. vim.fn.fnameescape(script))
  assert(require("config.reference").create() == false)
  assert(line(0, 1) == "#!/usr/bin/env python3" and not vim.bo.modified, "shebang must stay first")

  local cobol = root .. "/example.cob"
  vim.fn.writefile({ "       IDENTIFICATION DIVISION." }, cobol)
  vim.cmd.edit(vim.fn.fnameescape(cobol))
  local cobol_buf = api.nvim_get_current_buf()
  assert(require("config.reference").create() == true)
  assert(line(cobol_buf, 1):sub(1, 12) == "      * REF:", "COBOL comment indicator must be in column 7")
  vim.cmd("silent write")
  assert(vim.wait(1200, function() return api.nvim_get_current_buf() == cobol_buf end),
    "saving the COBOL note must return to its source; current buffer: " .. vim.fn.expand("%:t"))
end, debug.traceback)
api.nvim_set_current_dir(original_cwd)
vim.fn.delete(root, "rf")
assert(ok, err)
print("reference_spec: OK")
