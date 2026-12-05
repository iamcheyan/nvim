-- Run from the checkout:
-- nvim --headless -u init.lua -c "lua dofile('tests/multiline_search_spec.lua')"
local api = vim.api
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h:h")
vim.opt.runtimepath:prepend(root)
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path

local search = require("config.multiline_search")

local function run_cmdline_test(cmdtype, suffix, action)
  local fired = false
  local test_err = nil
  api.nvim_create_autocmd("CmdlineEnter", {
    once = true,
    callback = function()
      fired = true
      local ok, err = xpcall(action, debug.traceback)
      if not ok then test_err = err end
    end,
  })
  api.nvim_feedkeys(cmdtype .. suffix, "nx", false)
  assert(fired, "CmdlineEnter did not fire for " .. cmdtype)
  if test_err then error(test_err) end
end

local ok, err = xpcall(function()
  -- 1. Pattern escaping for / and ? (including backslashes, delimiters, regex chars, CRLF, UTF-8)
  assert(search.to_vim_pattern("a/b\\c\r\n中文 [x]?\n", "/") == "\\Va\\/b\\\\c\\n中文 [x]?",
    "forward search must escape / and \\ and join lines with \\n")
  assert(search.to_vim_pattern("a?b\\c\n/foo/", "?") == "\\Va\\?b\\\\c\\n/foo/",
    "backward search must escape ? and \\ and leave / literal")

  local buf = api.nvim_get_current_buf()
  api.nvim_buf_set_lines(buf, 0, -1, false, {
    "header",
    "local path = '<a/b\\c>'",
    "  return '中文 [1]'",
    "middle",
    "local path = '<a/b\\c>'",
    "  return '中文 [1]'",
    "footer",
  })
  api.nvim_win_set_cursor(0, { 1, 0 })

  -- 2. Streamed terminal bracketed paste (phases 1, 2, 3) into `/` search cmdline
  run_cmdline_test("/", "\r", function()
    assert(vim.fn.getcmdtype() == "/")
    assert(vim.paste({ "local path = '<a/b" }, 1), "phase 1 in / must be buffered")
    assert(vim.paste({ "\\c>'", "  return " }, 2), "phase 2 in / must continue stream")
    assert(vim.paste({ "'中文 [1]'" }, 3), "phase 3 in / must fill multiline pattern")
    assert(vim.fn.getcmdline() == "\\Vlocal path = '<a\\/b\\\\c>'\\n  return '中文 [1]'",
      "unexpected cmdline: " .. vim.fn.getcmdline())
  end)
  assert(api.nvim_win_get_cursor(0)[1] == 2,
    "submitting multiline / search must jump to first match at line 2")
  assert(vim.fn.getreg("/") == "\\Vlocal path = '<a\\/b\\\\c>'\\n  return '中文 [1]'")
  vim.cmd("normal! n")
  assert(api.nvim_win_get_cursor(0)[1] == 5, "n must jump to second multiline match at line 5")

  -- 3. Non-streaming paste (phase = -1) in `?` backward search cmdline
  api.nvim_win_set_cursor(0, { 7, 0 })
  run_cmdline_test("?", "\r", function()
    assert(vim.fn.getcmdtype() == "?")
    assert(vim.paste({ "local path = '<a/b\\c>'", "  return '中文 [1]'" }, -1))
    assert(vim.fn.getcmdline() == "\\Vlocal path = '<a/b\\\\c>'\\n  return '中文 [1]'",
      "unexpected ? cmdline: " .. vim.fn.getcmdline())
  end)
  assert(api.nvim_win_get_cursor(0)[1] == 5,
    "submitting multiline ? search from bottom must jump to line 5")

  -- 4. <C-v> in `/` search cmdline pastes multiline clipboard synchronously as \V...\n...
  --    in a single atomic setcmdline() update (not character-by-character).
  api.nvim_win_set_cursor(0, { 1, 0 })
  vim.fn.setreg('"', "local path = '<a/b\\c>'\n  return '中文 [1]'\n")
  pcall(vim.fn.setreg, "+", "local path = '<a/b\\c>'\n  return '中文 [1]'\n")
  local cmdline_changes = 0
  local change_au = api.nvim_create_autocmd("CmdlineChanged", {
    callback = function()
      cmdline_changes = cmdline_changes + 1
    end,
  })
  api.nvim_feedkeys("/\22\r", "mx", false)
  api.nvim_del_autocmd(change_au)
  assert(cmdline_changes == 1,
    "<C-v> paste must update cmdline atomically (expected 1 CmdlineChanged, got " .. cmdline_changes .. ")")
  assert(api.nvim_win_get_cursor(0)[1] == 2,
    "<C-v> multiline / search must match line 2, got line " .. api.nvim_win_get_cursor(0)[1])
  assert(vim.fn.getreg("/") == "\\Vlocal path = '<a\\/b\\\\c>'\\n  return '中文 [1]'",
    "<C-v> must preserve <tag>, /, \\, and UTF-8 literally")

  -- 5. Single-line paste with trailing newline into `/` stays single-line without \V
  run_cmdline_test("/", "\27", function()
    vim.paste({ "middle", "" }, -1)
    assert(vim.fn.getcmdline() == "middle", "single-line paste must stay plain: " .. vim.fn.getcmdline())
  end)

  -- 6. <C-v> in `:` command line keeps native literal-char behavior
  local ex_cmdline = nil
  api.nvim_create_autocmd("CmdlineLeave", {
    once = true,
    callback = function()
      ex_cmdline = vim.fn.getcmdline()
    end,
  })
  api.nvim_feedkeys(":echo \22\t\27", "mx", false)
  assert(ex_cmdline == "echo \t", "<C-v> in : cmdline must keep literal insertion, got: " .. vim.inspect(ex_cmdline))
end, debug.traceback)
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd("cquit")
end
print("multiline_search_spec: OK")
vim.cmd("qa!")
