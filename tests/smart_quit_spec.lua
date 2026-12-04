-- Run from the checkout:
-- nvim --headless -u init.lua -c "lua dofile('tests/smart_quit_spec.lua')"
local api = vim.api
local this = debug.getinfo(1, "S").source:sub(2)
local root = vim.fn.fnamemodify(this, ":h:h")
vim.opt.runtimepath:prepend(root)
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path

local dir = vim.fn.tempname() .. "/smart_quit"
vim.fn.mkdir(dir, "p")
local f_a = dir .. "/a.lua"
local f_b = dir .. "/b.lua"
local f_c = dir .. "/c.lua"
vim.fn.writefile({ "a = 1" }, f_a)
vim.fn.writefile({ "b = 2" }, f_b)
vim.fn.writefile({ "c = 3" }, f_c)

local function feed_cmd(cmdline)
  api.nvim_feedkeys(api.nvim_replace_termcodes(":" .. cmdline .. "<CR>", true, false, true), "xt", false)
end

local function open_fake_sidebar(ft)
  vim.cmd("topleft 30vnew")
  local win = api.nvim_get_current_win()
  local buf = api.nvim_get_current_buf()
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].buflisted = false
  vim.bo[buf].filetype = ft or "neo-tree"
  vim.wo[win].winfixwidth = true
  vim.cmd("wincmd l")
  return win, buf
end

local ok, err = xpcall(function()
  vim.cmd("only")
  vim.cmd("edit " .. vim.fn.fnameescape(f_a))
  local buf_a = api.nvim_get_current_buf()
  vim.cmd("edit " .. vim.fn.fnameescape(f_b))
  local buf_b = api.nvim_get_current_buf()
  vim.cmd("edit " .. vim.fn.fnameescape(f_c))
  local buf_c = api.nvim_get_current_buf()

  -- Focus b.lua with a neo-tree sidebar on the left.
  api.nvim_set_current_buf(buf_b)
  local sidebar_win = open_fake_sidebar("neo-tree")
  local editor_win = api.nvim_get_current_win()
  assert(api.nvim_win_get_buf(editor_win) == buf_b)

  -- 1. :q closes b.lua and switches the same editor window to the next file (c.lua),
  -- keeping the sidebar open instead of leaving a lone stretched sidebar.
  feed_cmd("q")
  assert(api.nvim_win_is_valid(sidebar_win), "sidebar must stay open")
  assert(api.nvim_win_is_valid(editor_win), "editor window must stay open")
  assert(api.nvim_get_current_win() == editor_win, "focus must remain in the editor window")
  assert(api.nvim_win_get_buf(editor_win) == buf_c, "must switch to next file c.lua, got " .. vim.fn.expand("%:t"))
  assert(not api.nvim_buf_is_valid(buf_b) or not vim.bo[buf_b].buflisted, "closed file b.lua must be deleted")

  -- 2. :wq on modified c.lua saves it, closes it, and switches to a.lua.
  api.nvim_buf_set_lines(buf_c, 0, -1, false, { "c = 30" })
  feed_cmd("wq")
  assert(vim.fn.readfile(f_c)[1] == "c = 30", ":wq must write changes before closing")
  assert(api.nvim_win_is_valid(sidebar_win), "sidebar must stay open after :wq")
  assert(api.nvim_win_get_buf(editor_win) == buf_a, "must switch to remaining file a.lua")
  assert(not api.nvim_buf_is_valid(buf_c) or not vim.bo[buf_c].buflisted, "c.lua must be deleted")

  -- 3. :q! on modified buffer discards changes and switches to next file.
  vim.cmd("edit " .. vim.fn.fnameescape(f_b))
  local buf_b2 = api.nvim_get_current_buf()
  api.nvim_buf_set_lines(buf_b2, 0, -1, false, { "b = dirty" })
  feed_cmd("q!")
  assert(vim.fn.readfile(f_b)[1] == "b = 2", ":q! must discard changes")
  assert(api.nvim_win_is_valid(sidebar_win), "sidebar must stay open after :q!")
  assert(api.nvim_win_get_buf(editor_win) == buf_a, "must return to a.lua")

  -- 4. With 2 normal editor splits + sidebar, :q closes only the current split.
  vim.cmd("vsplit " .. vim.fn.fnameescape(f_c))
  local split_win = api.nvim_get_current_win()
  assert(#api.nvim_tabpage_list_wins(0) == 3)
  feed_cmd("q")
  assert(not api.nvim_win_is_valid(split_win), ":q in a split must close that split")
  assert(api.nvim_win_is_valid(sidebar_win) and api.nvim_win_is_valid(editor_win),
    "other editor split and sidebar must remain")

  -- 5. Running :q while focused inside the sidebar closes only the sidebar.
  api.nvim_set_current_win(sidebar_win)
  feed_cmd("q")
  assert(not api.nvim_win_is_valid(sidebar_win), ":q inside sidebar must close the sidebar")
  assert(api.nvim_win_is_valid(editor_win), "editor window must stay open")

  -- 6. Multi-tabpage: Tab 1 (sidebar + a.lua), Tab 2 (b.lua) -> :q on Tab 1
  -- closes Tab 1 and a.lua cleanly and lands on Tab 2 (b.lua) with no lone sidebar.
  pcall(vim.cmd, "bwipeout! " .. vim.fn.fnameescape(f_c))
  api.nvim_set_current_win(editor_win)
  api.nvim_set_current_buf(buf_a)
  local tab1 = api.nvim_get_current_tabpage()
  local tab1_sidebar = open_fake_sidebar("aerial")
  vim.cmd("tabnew " .. vim.fn.fnameescape(f_b))
  local tab2 = api.nvim_get_current_tabpage()
  api.nvim_set_current_tabpage(tab1)
  api.nvim_set_current_win(editor_win)
  feed_cmd("q")
  assert(not api.nvim_tabpage_is_valid(tab1), "tab1 must close cleanly")
  assert(not api.nvim_win_is_valid(tab1_sidebar), "tab1 sidebar must not linger")
  assert(api.nvim_get_current_tabpage() == tab2, "must jump to tab2")
  assert(vim.fn.expand("%:t") == "b.lua", "must land on b.lua in tab2")
end, debug.traceback)

if not ok then
  api.nvim_err_writeln(err)
  vim.cmd("cquit")
end
print("smart_quit_spec: OK")
vim.cmd("qa!")
