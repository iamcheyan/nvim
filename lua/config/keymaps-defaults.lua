-- Baseline <leader> keymaps, ported from LazyVim's defaults (main branch) and
-- adapted to this configuration. LazyVim itself is not installed; this file is
-- our own implementation. It loads before config/keymaps.lua so the personal
-- mappings there can intentionally override the same lhs.
-- Only calls APIs that exist in our setup: snacks.nvim, gitsigns.nvim, vim
-- builtins. API substitutions for the removed LazyVim runtime:
--   * LazyVim.safe_keymap_set      -> vim.keymap.set
--   * LazyVim.root.git() / root()  -> Snacks.git.get_root()
--   * LazyVim.format.snacks_toggle      -> removed with conform.nvim
--   * Snacks.toggle.relative_number (absent) -> Snacks.toggle.option(...)
--   * Snacks.toggle.formatexpr (absent)      -> Snacks.toggle({...})
--   * gitsigns <leader>g* hunk ops stay in plugins/gitsigns.lua (NOT here, to
--     avoid clobbering the user's working blame bindings on <leader>gb/<leader>gB)
-- Your own custom keymaps live in config/keymaps.lua and are untouched.

local reload = require("config.reload")
local map = reload.mapper("defaults")
local ui = require("config.ui_language")
reload.setup()

local git_root = function()
  return Snacks.git.get_root() or vim.uv.cwd()
end

local function picker_git_root()
  return vim.fs.root(0, ".git") or vim.uv.cwd()
end

------------------- Find / Search -------------------------------------------
-- Provided by snacks picker (our replacement for LazyVim's snacks defaults).
map("n", "<leader><space>", function() Snacks.picker.pick("files") end, { desc = "Find Files (Root Dir)" })
map("n", "<leader>ff", function() Snacks.picker.pick("files") end, { desc = "Find Files" })
map("n", "<leader>fF", function()
  local root = vim.fs.root(0, ".git")
  Snacks.picker.pick("files", { dirs = { root or vim.uv.cwd() } })
end, { desc = "Find Files (Git Root)" })
map("n", "<leader>fb", function() Snacks.picker.pick("buffers") end, { desc = "Buffers" })
map("n", "<leader>fr", function() Snacks.picker.pick("recent") end, { desc = "Recent" })
map("n", "<leader>fR", function() Snacks.picker.resume() end, { desc = "Resume" })
map("n", "<leader>fg", function() Snacks.picker.pick("grep", { dirs = { vim.uv.cwd() } }) end, { desc = "Grep (cwd)" })
map("n", "<leader>fG", function() Snacks.picker.pick("grep", { dirs = { picker_git_root() } }) end, { desc = "Grep (Git Root)" })
map("n", "<leader>fw", function() Snacks.picker.pick("grep", { search = vim.fn.expand("<cword>"), dirs = { vim.uv.cwd() } }) end, { desc = "Grep Word (cwd)" })
map("n", "<leader>fW", function() Snacks.picker.pick("grep", { search = vim.fn.expand("<cword>"), dirs = { picker_git_root() } }) end, { desc = "Grep Word (Git Root)" })
map("n", "<leader>fc", function() Snacks.picker.pick("grep", { search = vim.fn.expand("<cword>"), dirs = { vim.uv.cwd() } }) end, { desc = "Grep Word (cwd)" })
map("n", "<leader>sg", function() Snacks.picker.pick("grep", { dirs = { picker_git_root() } }) end, { desc = "Grep (Git Root)" })
map("n", "<leader>sw", function() Snacks.picker.pick("grep", { search = vim.fn.expand("<cword>"), dirs = { picker_git_root() } }) end, { desc = "Grep Word (Git Root)" })
map("n", "<leader>fh", function() Snacks.picker.pick("help") end, { desc = "Help Pages" })
map("n", "<leader>fS", function() Snacks.picker.pick("treesitter") end, { desc = "Treesitter Symbols" })
map("n", "<leader>/", function() Snacks.picker.pick("grep") end, { desc = "Grep" })
map("x", "<leader>/", function() require("config.visual_grep").grep() end, { desc = "Grep selection" })
map("n", "<leader>,", function() Snacks.picker.pick("buffers") end, { desc = "Switch Buffer" })
map("n", "<leader>?", function() Snacks.picker.pick("help") end, { desc = "Help" })

------------------- Move to window using <ctrl> hjkl -------------------------
map({ "n", "x" }, "<C-h>", "<C-w>h", { desc = "Go to Left Window", remap = true })
map({ "n", "x" }, "<C-j>", "<C-w>j", { desc = "Go to Lower Window", remap = true })
map({ "n", "x" }, "<C-k>", "<C-w>k", { desc = "Go to Upper Window", remap = true })
map({ "n", "x" }, "<C-l>", "<C-w>l", { desc = "Go to Right Window", remap = true })

------------------- Resize window using <ctrl> arrow keys --------------------
map("n", "<C-Up>", "<cmd>resize +2<cr>", { desc = "Increase Window Height" })
map("n", "<C-Down>", "<cmd>resize -2<cr>", { desc = "Decrease Window Height" })
map("n", "<C-Left>", "<cmd>vertical resize -2<cr>", { desc = "Decrease Window Width" })
map("n", "<C-Right>", "<cmd>vertical resize +2<cr>", { desc = "Increase Window Width" })

------------------- Move Lines -------------------------------------------------
map("n", "<A-j>", "<cmd>execute 'move .+' . v:count1<cr>==", { desc = "Move Down" })
map("n", "<A-k>", "<cmd>execute 'move .-' . (v:count1 + 1)<cr>==", { desc = "Move Up" })
map("i", "<A-j>", "<esc><cmd>m .+1<cr>==gi", { desc = "Move Down" })
map("i", "<A-k>", "<esc><cmd>m .-2<cr>==gi", { desc = "Move Up" })
map("v", "<A-j>", ":<C-u>execute \"'<,'>move '>+\" . v:count1<cr>gv=gv", { desc = "Move Down" })
map("v", "<A-k>", ":<C-u>execute \"'<,'>move '<-\" . (v:count1 + 1)<cr>gv=gv", { desc = "Move Up" })

------------------- Buffers ---------------------------------------------------
map("n", "<S-h>", "<cmd>bprevious<cr>", { desc = "Prev Buffer" })
map("n", "<S-l>", "<cmd>bnext<cr>", { desc = "Next Buffer" })
map("n", "<leader>`", "<cmd>e #<cr>", { desc = "Switch to Other Buffer" })
map("n", "<leader>bd", function() Snacks.bufdelete() end, { desc = "Delete Buffer" })
map("n", "<leader>bo", function() Snacks.bufdelete.other() end, { desc = "Delete Other Buffers" })
map("n", "<leader>bi", function() Snacks.bufdelete.invisible() end, { desc = "Delete Invisible Buffers" })
map("n", "<leader>bD", "<cmd>:bd<cr>", { desc = "Delete Buffer and Window" })
map("n", "<leader>bn", "<cmd>bnext<cr>", { desc = "Next Buffer" })
map("n", "<leader>bp", "<cmd>bprevious<cr>", { desc = "Prev Buffer" })

------------------- Clear search on escape -----------------------------------
map({ "i", "n", "s" }, "<esc>", function()
  local mode = vim.api.nvim_get_mode().mode
  vim.cmd("noh")
  pcall(function()
    local win = vim.api.nvim_get_current_win()
    require("config.win_search").clear(win)
    if mode == "n" and package.loaded["viewsplit"] and package.loaded["viewsplit"].clear_selection then
      package.loaded["viewsplit"].clear_selection(win)
    end
  end)
  -- Noice's bottom popup is independent of the native command line. Hide
  -- messages after this expression mapping finishes (outside textlock).
  if package.loaded.noice then
    vim.schedule(function()
      require("noice").cmd("dismiss")
    end)
  end
  return "<esc>"
end, { expr = true, desc = "Escape and Clear messages/hlsearch" })

------------------- Redraw / Clear hlsearch / Diff Update --------------------
map("n", "<leader>ur", function()
  vim.cmd("nohlsearch")
  pcall(function()
    local win = vim.api.nvim_get_current_win()
    require("config.win_search").clear(win)
    if package.loaded["viewsplit"] and package.loaded["viewsplit"].clear_selection then
      package.loaded["viewsplit"].clear_selection(win)
    end
  end)
  vim.cmd("diffupdate")
  vim.cmd("normal! \x0c")
end, { desc = "Redraw / Clear hlsearch / Diff Update" })

------------------- saner n/N ------------------------------------------------
local function search_key(forward)
  local ahead = vim.v.searchforward ~= 0
  if forward then
    return ahead and "n" or "N"
  end
  return ahead and "N" or "n"
end

local function search_result(forward, open_fold)
  return function()
    local win = vim.api.nvim_get_current_win()
    pcall(function()
      require("config.win_search").restore_reg(win)
    end)
    local key = search_key(forward)
    local ok, err = pcall(vim.cmd.normal, { args = { open_fold and (key .. "zv") or key }, bang = true })
    if not ok and not tostring(err):match("E486:") then error(err) end
    if ok and open_fold then
      pcall(function()
        require("hlslens").start()
      end)
      pcall(function()
        require("config.win_search").update_prompt(win)
      end)
    end
  end
end

map("n", "n", search_result(true, true), { desc = "Next Search Result" })
map("x", "n", search_result(true, false), { desc = "Next Search Result" })
map("o", "n", function() return search_key(true) end, { expr = true, desc = "Next Search Result" })
map("n", "N", search_result(false, true), { desc = "Prev Search Result" })
map("x", "N", search_result(false, false), { desc = "Prev Search Result" })
map("o", "N", function() return search_key(false) end, { expr = true, desc = "Prev Search Result" })

------------------- Add undo break-points -----------------------------------
map("i", ",", ",<c-g>u")
map("i", ".", ".<c-g>u")
map("i", ";", ";<c-g>u")

------------------- save file -------------------------------------------------
map({ "i", "x", "n", "s" }, "<C-s>", "<cmd>w<cr><esc>", { desc = "Save File" })

------------------- keywordprg ------------------------------------------------
map("n", "<leader>K", "<cmd>norm! K<cr>", { desc = "Keywordprg" })

------------------- better indenting ------------------------------------------
map("x", "<", "<gv")
map("x", ">", ">gv")

map("n", "<leader>uM", function() require("config.mode").toggle() end, { desc = ui.t("Toggle Editor Mode (restart)") })
map("n", "<leader>uL", function() vim.cmd("NvimLanguage") end, { desc = ui.t("Choose UI language") })

------------------- lazy ------------------------------------------------------
map("n", "<leader>l", "<cmd>Lazy<cr>", { desc = "Lazy" })

map("n", "<leader>uR", function()
  require("config.reload").menu()
end, { desc = "Reload Configuration" })

------------------- new file --------------------------------------------------
map("n", "<leader>fn", function()
  require("config.file_actions").new_file()
end, { desc = "New File (Choose Name)" })
map("n", "<leader>N", function()
  require("config.file_actions").new_file(true)
end, { desc = "New File (Default Name)" })


------------------- location / quickfix list ---------------------------------
map("n", "<leader>xl", function()
  local success, err = pcall(vim.fn.getloclist(0, { winid = 0 }).winid ~= 0 and vim.cmd.lclose or vim.cmd.lopen)
  if not success and err then
    vim.notify(err, vim.log.levels.ERROR)
  end
end, { desc = "Location List" })
map("n", "<leader>xq", function()
  local success, err = pcall(vim.fn.getqflist({ winid = 0 }).winid ~= 0 and vim.cmd.cclose or vim.cmd.copen)
  if not success and err then
    vim.notify(err, vim.log.levels.ERROR)
  end
end, { desc = "Quickfix List" })
map("n", "[q", vim.cmd.cprev, { desc = "Previous Quickfix" })
map("n", "]q", vim.cmd.cnext, { desc = "Next Quickfix" })

------------------- formatting -------------------------------------------------
-- Format via the LSP mapping in config/keymaps.lua; no formatter plugin is installed.

------------------- diagnostic -------------------------------------------------
local diagnostic_goto = function(next, severity)
  return function()
    vim.diagnostic.jump({
      count = (next and 1 or -1) * vim.v.count1,
      severity = severity and vim.diagnostic.severity[severity] or nil,
      float = true,
    })
  end
end
map("n", "<leader>cd", vim.diagnostic.open_float, { desc = "Line Diagnostics" })
map("n", "]d", diagnostic_goto(true), { desc = "Next Diagnostic" })
map("n", "[d", diagnostic_goto(false), { desc = "Prev Diagnostic" })
map("n", "]e", diagnostic_goto(true, "ERROR"), { desc = "Next Error" })
map("n", "[e", diagnostic_goto(false, "ERROR"), { desc = "Prev Error" })
map("n", "]w", diagnostic_goto(true, "WARN"), { desc = "Next Warning" })
map("n", "[w", diagnostic_goto(false, "WARN"), { desc = "Prev Warning" })

------------------- toggle options (<leader>u) -------------------------------
local function map_toggle(toggle, lhs, opts)
  toggle:map(lhs, opts)
  reload.track("defaults", "n", lhs)
  return toggle
end
local function setup_snacks_keymaps()
if not Snacks then
  return
end
map_toggle(Snacks.toggle.option("spell", { name = "Spelling" }), "<leader>us", { desc = "Toggle Spelling" })
map_toggle(Snacks.toggle.option("wrap", { name = "Wrap" }), "<leader>uw", { desc = "Toggle Line Wrap" })
map_toggle(Snacks.toggle.option("relativenumber", { name = "Relative Number" }), "<leader>uL", { desc = "Toggle Relative Line Numbers" })
map_toggle(Snacks.toggle.diagnostics(), "<leader>ud", { desc = "Toggle Diagnostics" })
map_toggle(Snacks.toggle.line_number(), "<leader>ul", { desc = "Toggle Line Numbers" })
map_toggle(Snacks.toggle.option("conceallevel", { off = 0, on = vim.o.conceallevel > 0 and vim.o.conceallevel or 2, name = "Conceal Level" }), "<leader>uc", { desc = "Toggle Conceal Level" })
map_toggle(Snacks.toggle.option("showtabline", { off = 0, on = vim.o.showtabline > 0 and vim.o.showtabline or 2, name = "Tabline" }), "<leader>uA", { desc = "Toggle Tabline" })
map_toggle(Snacks.toggle.treesitter(), "<leader>uT", { desc = "Toggle Treesitter Highlighting" })
map_toggle(Snacks.toggle.option("background", { off = "light", on = "dark", name = "Dark Background" }), "<leader>ub", { desc = "Toggle Dark Background" })
map_toggle(Snacks.toggle.dim(), "<leader>uD", { desc = "Toggle Dim Mode" })
map_toggle(Snacks.toggle.animate(), "<leader>ua", { desc = "Toggle Animations" })
map_toggle(Snacks.toggle.scroll(), "<leader>uS", { desc = "Toggle Smooth Scrolling" })
-- <leader>d is only this prefix. The old black-hole <leader>d map made
-- these wait out timeoutlen on every delete.
map_toggle(Snacks.toggle.profiler(), "<leader>dpp", { desc = "Toggle Profiler" })
map_toggle(Snacks.toggle.profiler_highlights(), "<leader>dph", { desc = "Toggle Profiler Highlights" })
if vim.lsp.inlay_hint then
  map_toggle(Snacks.toggle.inlay_hints(), "<leader>uh", { desc = "Toggle Inlay Hints" })
end
map_toggle(map_toggle(Snacks.toggle.zoom(), "<leader>wm", { desc = "Toggle Window Zoom" }), "<leader>uZ", { desc = "Toggle Window Zoom" })
end

local snacks_group = vim.api.nvim_create_augroup("ConfigKeymapsSnacks", { clear = true })
if Snacks then
  setup_snacks_keymaps()
else
  vim.api.nvim_create_autocmd("User", {
    group = snacks_group,
    pattern = "VeryLazy",
    once = true,
    callback = setup_snacks_keymaps,
  })
end

------------------- lazygit ---------------------------------------------------
if vim.fn.executable("lazygit") == 1 then
  map("n", "<leader>gg", function() Snacks.lazygit({ cwd = git_root() }) end, { desc = "Lazygit (Root Dir)" })
  map("n", "<leader>gG", function() Snacks.lazygit() end, { desc = "Lazygit (cwd)" })
end
map("n", "<leader>gl", function() Snacks.picker.git_log({ cwd = git_root() }) end, { desc = "Git Log" })
map("n", "<leader>gL", function() Snacks.picker.git_log() end, { desc = "Git Log (cwd)" })
map("n", "<leader>gf", function() Snacks.picker.git_log_file() end, { desc = "Git Current File History" })
map({ "n", "x" }, "<leader>gY", function()
  Snacks.gitbrowse({ open = function(url) vim.fn.setreg("+", url) end, notify = false })
end, { desc = "Git Browse (copy)" })

------------------- quit ------------------------------------------------------
map("n", "<leader>qq", "<cmd>qa<cr>", { desc = "Quit All" })

------------------- highlights & colorschemes ---------------------------------
map("n", "<leader>ui", vim.show_pos, { desc = "Inspect Pos" })
map("n", "<leader>uI", function() vim.treesitter.inspect_tree() vim.api.nvim_input("I") end, { desc = "Inspect Tree" })
map("n", "<leader>uC", function() Snacks.picker.colorschemes() end, { desc = "Colorscheme with Preview" })
map("n", "<leader>ut", function() Snacks.picker.colorschemes() end, { desc = "Theme / Colorscheme" })

------------------- floating terminal ----------------------------------------
map("n", "<leader>fT", function() Snacks.terminal() end, { desc = "Terminal (cwd)" })
map("n", "<leader>ft", function() Snacks.terminal(nil, { cwd = git_root() }) end, { desc = "Terminal (Root Dir)" })
map({ "n", "t" }, "<c-/>", function() Snacks.terminal.focus(nil, { cwd = git_root() }) end, { desc = "Terminal (Root Dir)" })
map({ "n", "t" }, "<c-_>", function() Snacks.terminal.focus(nil, { cwd = git_root() }) end, { desc = "which_key_ignore" })

------------------- windows ---------------------------------------------------
map("n", "<leader>-", "<C-W>s", { desc = "Split Window Below", remap = true })
map("n", "<leader>|", "<C-W>v", { desc = "Split Window Right", remap = true })
map("n", "<leader>wd", "<C-W>c", { desc = "Delete Window", remap = true })
map("n", "<leader>ww", "<c-w><c-w>", { desc = "Other Window" })
map("n", "<leader>wh", "<c-w>h", { desc = "Window Left" })
map("n", "<leader>wj", "<c-w>j", { desc = "Window Down" })
map("n", "<leader>wk", "<c-w>k", { desc = "Window Up" })
map("n", "<leader>wl", "<c-w>l", { desc = "Window Right" })
map("n", "<leader>wH", "<c-w>H", { desc = "Move Window Left" })
map("n", "<leader>wJ", "<c-w>J", { desc = "Move Window Down" })
map("n", "<leader>wK", "<c-w>K", { desc = "Move Window Up" })
map("n", "<leader>wL", "<c-w>L", { desc = "Move Window Right" })
map("n", "<leader>s|", "<cmd>vsplit<cr>", { desc = "Split Right" })
map("n", "<leader>s-", "<cmd>split<cr>", { desc = "Split Below" })
map("n", "<leader>uz", function() pcall(Snacks.zen.zoom) end, { desc = "Zen Mode" })

------------------- tabs ------------------------------------------------------
map("n", "<leader><tab>l", "<cmd>tablast<cr>", { desc = "Last Tab" })
map("n", "<leader><tab>o", "<cmd>tabonly<cr>", { desc = "Close Other Tabs" })
map("n", "<leader><tab>f", "<cmd>tabfirst<cr>", { desc = "First Tab" })
map("n", "<leader><tab>]", "<cmd>tabnext<cr>", { desc = "Next Tab" })
map("n", "<leader><tab>d", "<cmd>tabclose<cr>", { desc = "Close Tab" })
map("n", "<leader><tab>[", "<cmd>tabprevious<cr>", { desc = "Previous Tab" })
