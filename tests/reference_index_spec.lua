-- Run from the checkout: nvim --headless --clean -i NONE -l tests/reference_index_spec.lua
local api = vim.api
local root = vim.fn.tempname()
local original_cwd = vim.uv.cwd()
local target = "docs/reference/old file.py.md"
local source = root .. "/src/renamed file.py"
local note = root .. "/" .. target
local id = "0123456789abcdef"
local payload = target .. "#ref-" .. id
local marker = "# REF: " .. payload
local anchor = '<a id="ref-' .. id .. '"></a>'

local function write(relative, lines)
  local path = root .. "/" .. relative
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  assert(vim.fn.writefile(lines, path) == 0)
end

local function edit(path)
  vim.cmd.edit({ args = { path }, mods = { hide = true } })
end

local ok, err = xpcall(function()
  vim.opt.rtp:prepend(original_cwd)
  for _, plugin in ipairs({ "todo-comments.nvim", "plenary.nvim" }) do
    vim.opt.rtp:append(vim.fn.stdpath("data") .. "/lazy/" .. plugin)
  end
  require("todo-comments").setup({ keywords = { REF = { icon = "R", color = "info" } } })
  vim.fn.mkdir(root .. "/.git", "p")
  api.nvim_set_current_dir(root)
  write("src/renamed file.py", { "# moved", marker, "def current_total(value):", "    return value" })
  edit(source)
  api.nvim_buf_set_lines(0, 0, 0, false, { "# Unsaved line before the marker" })
  write("quoted.py", { 'example = "' .. marker .. '"' })
  write(target, { "# File heading", "", anchor, "# Billing policy", "Charge only the net balance." })
  edit(note)
  local index = require("config.reference_index")

  api.nvim_win_set_cursor(0, { 5, 4 })
  vim.cmd.clearjumps()
  index.back()
  assert(vim.wait(3000, function() return api.nvim_buf_get_name(0) == source end),
    "back must find the actual marker in a renamed file, not a lookalike or an old jump")
  assert(api.nvim_win_get_cursor(0)[1] == 3, "back must follow unsaved source edits to the marker row")
  api.nvim_feedkeys(vim.keycode("<C-o>"), "xt", false)
  assert(api.nvim_buf_get_name(0) == note and vim.deep_equal(api.nvim_win_get_cursor(0), { 5, 4 }),
    "back must record the original Markdown position as a native jump")

  write("duplicate.py", { marker })
  local notices = {}
  local notify = vim.notify
  vim.notify = function(message) notices[#notices + 1] = message end
  local jumps = vim.fn.getjumplist()
  index.back()
  assert(vim.wait(3000, function() return #notices > 0 end), "back must report ambiguity")
  assert(notices[1]:find(require("config.ui_language").t("Multiple source markers point at this reference section"), 1, true)
    and api.nvim_buf_get_name(0) == note)
  assert(vim.deep_equal(vim.fn.getjumplist(), jumps), "an ambiguous link must not add a jump")
  vim.notify = notify
  vim.fn.delete(root .. "/duplicate.py")

  local metadata = '<!-- ref-symbol: {"name":"recorded_total","signature":"def recorded_total(value):"} -->'
  api.nvim_buf_set_lines(0, 4, -1, false, {
    metadata,
    "```html",
    '<a id="ref-2222222222222222"></a>',
    "```",
    "Unsaved balance rule.",
  })
  api.nvim_win_set_cursor(0, { 9, 4 })
  index.back()
  assert(vim.wait(3000, function() return api.nvim_buf_get_name(0) == source end),
    "back must ignore an anchor shown inside a code fence")
  api.nvim_feedkeys(vim.keycode("<C-o>"), "xt", false)
  local picker
  package.loaded.snacks = { picker = { pick = function(opts) picker = opts end } }
  index.search()
  assert(vim.wait(3000, function() return picker ~= nil end), "search must open the picker")
  assert(#picker.items == 1, "only the real source marker should contribute a note")
  local item = picker.items[1]
  for _, value in ipairs({ "Billing policy", "src/renamed file.py", "recorded_total", "Unsaved balance rule." }) do
    assert(item.text:find(value, 1, true), "search must index " .. value)
  end
  assert(item.file == note and item.pos[1] == 3, "picker entries must open the Markdown anchor")

  package.loaded.snacks = nil
  local input, select = vim.ui.input, vim.ui.select
  local selected
  vim.ui.input = function(_, callback) callback("unsaved BALANCE") end
  vim.ui.select = function(items, _, callback)
    selected = #items
    callback(items[1])
  end
  edit(source)
  index.search()
  assert(vim.wait(3000, function() return selected ~= nil end), "search must work without Snacks")
  assert(selected == 1 and api.nvim_buf_get_name(0) == note and api.nvim_win_get_cursor(0)[1] == 3,
    "fallback should filter body text and open the selected anchor")
  vim.ui.input, vim.ui.select = input, select

  local other = "fedcba9876543210"
  local missing = "0000000000000000"
  local orphan = "1111111111111111"
  write("renamed.lua", {
    "-- REF: docs/reference/functions.lua.md#ref-" .. other,
    "local function total(net, tax) return net + tax end",
    "-- REF: docs/reference/functions.lua.md#ref-" .. missing,
  })
  write("docs/reference/functions.lua.md", {
    '<a id="ref-' .. other .. '"></a>',
    '<!-- ref-symbol: {"name":"total","signature":"local function total(net)"} -->',
  })
  write(".gitignore", { "docs/reference/.drafts/" })
  write("docs/reference/.drafts/orphan.md", { '<a id="ref-' .. orphan .. '"></a>' })
  assert(vim.uv.fs_symlink(root .. "/docs/reference/.drafts", root .. "/docs/reference/linked"))
  local note_before = api.nvim_buf_get_lines(0, 0, -1, false)
  local source_before = vim.fn.readfile(root .. "/renamed.lua")
  local disk_before = vim.fn.readfile(note)
  local qf_id = vim.fn.getqflist({ id = 0 }).id
  index.check()
  assert(vim.wait(3000, function() return vim.fn.getqflist({ id = 0 }).id ~= qf_id end),
    "check should publish diagnostics to quickfix")
  local issues = vim.fn.getqflist()
  assert(#issues == 3, "expected exactly the missing anchor, orphan, and changed signature: " .. vim.inspect(issues))
  local function has_issue(path, row, text)
    for _, issue in ipairs(issues) do
      if api.nvim_buf_get_name(issue.bufnr) == root .. "/" .. path and issue.lnum == row
        and issue.text:lower():find(text, 1, true) then return true end
    end
  end
  assert(has_issue("renamed.lua", 3, "missing anchor"))
  assert(has_issue("renamed.lua", 1, "changed signature"))
  assert(has_issue("docs/reference/.drafts/orphan.md", 1,
    require("config.ui_language").fmt("Missing source marker: %s", "")))
  assert(vim.deep_equal(api.nvim_buf_get_lines(vim.fn.bufnr(note), 0, -1, false), note_before))
  assert(vim.deep_equal(vim.fn.readfile(note), disk_before))
  assert(vim.deep_equal(vim.fn.readfile(root .. "/renamed.lua"), source_before))
end, debug.traceback)
api.nvim_set_current_dir(original_cwd)
vim.fn.delete(root, "rf")
assert(ok, err)
print("reference_index_spec: OK")
