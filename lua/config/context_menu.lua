-- Context actions for editor windows, Bufferline tabs and Neo-tree nodes.

local M = {}
local ui = require("config.ui_language")

-- Native :popup actions use the last installed context. Float actions retain
-- their own context until the selected command runs.
local _ctx = {}
local _active_entries

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

local function notify(msg, level)
  vim.notify(ui.t(msg), level or vim.log.levels.INFO)
end

local function target_buffer(ctx)
  ctx = ctx or _ctx
  return ctx.buffer_id or ctx.target_buf or vim.api.nvim_get_current_buf()
end

local function target_path(ctx)
  ctx = ctx or _ctx
  if ctx.target_path and ctx.target_path ~= "" then
    return ctx.target_path
  end
  if ctx.neo_state then
    local node = ctx.neo_state.tree:get_node()
    return node and node.path or ""
  end
  return vim.api.nvim_buf_get_name(target_buffer(ctx))
end

local function copy(value, message)
  if value == "" then
    notify(ui.t("No path is available for this item"), vim.log.levels.INFO)
    return
  end
  vim.fn.setreg("+", value)
  notify(message)
end

local function buffer_elements()
  local ok, bufferline = pcall(require, "bufferline")
  if not ok then return {} end
  return bufferline.get_elements().elements or {}
end

local function delete_buffers(ids)
  require("config.file_actions").close_many(ids)
end

-- ---------------------------------------------------------------------------
-- Action dispatch
-- ---------------------------------------------------------------------------

local function run_buffer(action, ctx)
  local id       = target_buffer(ctx)
  local elements = buffer_elements()
  local index
  for i, e in ipairs(elements) do
    if e.id == id then index = i; break end
  end

  if action == "new_file" then
    require("config.file_actions").new_file()
  elseif action == "close" then
    delete_buffers({ id })
  elseif action == "close_left" and index then
    delete_buffers(vim.tbl_map(function(e) return e.id end, vim.list_slice(elements, 1, index - 1)))
  elseif action == "close_right" and index then
    delete_buffers(vim.tbl_map(function(e) return e.id end, vim.list_slice(elements, index + 1)))
  elseif action == "close_others" and index then
    local ids = {}
    for i, e in ipairs(elements) do if i ~= index then ids[#ids + 1] = e.id end end
    delete_buffers(ids)
  elseif action == "close_all" then
    delete_buffers(vim.tbl_map(function(e) return e.id end, elements))
  elseif action == "copy_relative" then
    copy(vim.fn.fnamemodify(target_path(ctx), ":."), "Copied relative path")
  elseif action == "copy_absolute" then
    copy(target_path(ctx), "Copied absolute path")
  elseif action == "copy_filename" then
    copy(vim.fn.fnamemodify(target_path(ctx), ":t"), "Copied filename")
  elseif action == "split_vertical" or action == "split_horizontal" then
    if vim.api.nvim_buf_is_valid(id) then
      vim.api.nvim_set_current_buf(id)
      vim.cmd(action == "split_vertical" and "vsplit" or "split")
    end
  elseif action == "new_tab" and vim.api.nvim_buf_is_valid(id) then
    vim.cmd("tab sbuffer " .. id)
  elseif action == "toggle_pin" and vim.api.nvim_buf_is_valid(id) then
    vim.api.nvim_set_current_buf(id)
    require("bufferline.groups").toggle_pin()
  elseif action == "checktime" and vim.api.nvim_buf_is_valid(id) then
    vim.api.nvim_set_current_buf(id)
    vim.cmd("checktime")
  elseif action == "reveal" then
    local path = target_path(ctx)
    if path == "" then
      notify(ui.t("This buffer has no file path"), vim.log.levels.INFO)
    elseif vim.fn.has("mac") == 1 then
      vim.fn.jobstart({ "open", "-R", path }, { detach = true })
    elseif vim.fn.executable("xdg-open") == 1 then
      vim.fn.jobstart({ "xdg-open", vim.fn.fnamemodify(path, ":h") }, { detach = true })
    end
  elseif action == "history" then
    local path = target_path(ctx)
    if path == "" then notify(ui.t("This buffer has no file path"), vim.log.levels.INFO); return end
    vim.api.nvim_set_current_buf(id)
    local ok, snacks = pcall(require, "snacks.picker")
    if ok and snacks.git_log_file then
      snacks.git_log_file()
    else
      notify(ui.t("Snacks git history is unavailable"), vim.log.levels.WARN)
    end
  end
end

local function run_neo(action, ctx)
  local state = ctx.neo_state
  local win = ctx.target_win
  local tree = state and state.tree
  if not tree or state.winid ~= win or not vim.api.nvim_win_is_valid(win)
      or vim.api.nvim_win_get_buf(win) ~= ctx.target_buf then return end

  -- Refreshes can move the node or reuse its old row for a different file.
  local node, line = tree:get_node(ctx.node_id)
  if not line or not node or node.path ~= ctx.target_path then return end
  local path = node.path
  vim.api.nvim_set_current_win(win)
  vim.api.nvim_win_set_cursor(win, { line, 0 })
  local focused = state.tree and state.tree:get_node()
  if not focused or focused:get_id() ~= ctx.node_id or focused.path ~= path then return end
  local fs = require("neo-tree.sources.filesystem.commands")
  local commands = {
    open             = fs.open,
    split_vertical   = fs.open_vsplit,
    split_horizontal = fs.open_split,
    new_tab          = fs.open_tabnew,
    new_file         = fs.add,
    new_folder       = fs.add_directory,
    rename           = fs.rename,
    copy             = fs.copy_to_clipboard,
    cut              = fs.cut_to_clipboard,
    paste            = fs.paste_from_clipboard,
    delete           = fs.delete,
  }
  if commands[action] then
    local ok, err = pcall(commands[action], state)
    if not ok then notify(tostring(err), vim.log.levels.ERROR) end
  elseif action == "copy_relative" then
    copy(vim.fn.fnamemodify(path, ":."), "Copied relative path")
  elseif action == "copy_absolute" then
    copy(path, "Copied absolute path")
  elseif action == "copy_filename" then
    copy(vim.fn.fnamemodify(path, ":t"), "Copied filename")
  elseif action == "open_terminal" then
    local dir = vim.fn.isdirectory(path) == 1 and path or vim.fn.fnamemodify(path, ":h")
    vim.cmd("botright split")
    vim.cmd("enew")
    vim.fn.jobstart(vim.o.shell, { term = true, cwd = dir })
    vim.cmd("startinsert")
  elseif action == "reveal" then
    local dir = vim.fn.isdirectory(path) == 1 and path or vim.fn.fnamemodify(path, ":h")
    if vim.fn.has("mac") == 1 then
      vim.fn.jobstart({ "open", dir }, { detach = true })
    elseif vim.fn.executable("xdg-open") == 1 then
      vim.fn.jobstart({ "xdg-open", dir }, { detach = true })
    end
  elseif action == "history" then
    pcall(vim.cmd, "DiffviewFileHistory " .. vim.fn.fnameescape(path))
  end
end

local function run_editor(action, ctx)
  if ctx.target_win and vim.api.nvim_win_is_valid(ctx.target_win) then
    pcall(vim.api.nvim_set_current_win, ctx.target_win)
  end
  local buf  = target_buffer(ctx)
  local path = target_path(ctx)

  if action == "new_file" then
    require("config.file_actions").new_file()
  elseif action == "definition" then
    local ok, snacks = pcall(require, "snacks.picker")
    if ok and snacks.lsp_definitions then
      snacks.lsp_definitions()
    else
      vim.lsp.buf.definition()
    end
  elseif action == "references" then
    local ok, snacks = pcall(require, "snacks.picker")
    if ok and snacks.lsp_references then
      snacks.lsp_references()
    else
      vim.lsp.buf.references()
    end
  elseif action == "implementation" then
    local ok, snacks = pcall(require, "snacks.picker")
    if ok and snacks.lsp_implementations then
      snacks.lsp_implementations()
    else
      vim.lsp.buf.implementation()
    end
  elseif action == "code_action" then
    vim.lsp.buf.code_action()
  elseif action == "rename" then
    vim.lsp.buf.rename()
  elseif action == "format" then
    local ok, lsp = pcall(vim.lsp.buf.format, { async = true })
    if not ok then
      vim.notify(tostring(lsp), vim.log.levels.ERROR)
    end
  elseif action == "diagnostic" then
    vim.diagnostic.open_float()
  elseif action == "open_browser" then
    pcall(vim.cmd, "normal! gx")
  elseif action == "copy_relative" then
    copy(vim.fn.fnamemodify(path, ":."), "Copied relative path")
  elseif action == "copy_absolute" then
    copy(path, "Copied absolute path")
  elseif action == "select_all" then
    vim.cmd("normal! ggVG")
  elseif action == "copy_all" then
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local text = table.concat(lines, "\n") .. "\n"
    vim.fn.setreg("+", text)
    notify(ui.fmt("Copied entire document (%d lines)", #lines))
  elseif action == "cut_all" then
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local text = table.concat(lines, "\n") .. "\n"
    vim.fn.setreg("+", text)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "" })
    notify(ui.fmt("Cut entire document (%d lines)", #lines))
  elseif action == "paste_all" then
    local content = vim.fn.getreg("+")
    if content == "" then
      notify(ui.t("Clipboard is empty"), vim.log.levels.WARN)
      return
    end
    local lines = vim.split(content, "\n", { plain = true })
    if #lines > 0 and lines[#lines] == "" then
      table.remove(lines, #lines)
    end
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    notify(ui.fmt("Replaced document with clipboard (%d lines)", #lines))
  elseif action == "reveal" then
    if path ~= "" then
      local ok, neotree = pcall(require, "neo-tree.command")
      if ok then
        neotree.execute({ action = "focus", reveal_file = path })
      end
    end
  elseif action == "history" then
    if path == "" then
      notify("This buffer has no file path", vim.log.levels.INFO)
      return
    end
    local ok, snacks = pcall(require, "snacks.picker")
    if ok and snacks.git_log_file then
      snacks.git_log_file()
    else
      pcall(vim.cmd, "DiffviewFileHistory " .. vim.fn.fnameescape(path))
    end
  end
end

-- Public dispatch – called by every menu item command.
function M.run(action, ctx)
  ctx = ctx or _ctx
  _ctx = {}
  if ctx.kind == "neo" then
    run_neo(action, ctx)
  elseif ctx.kind == "buffer" then
    run_buffer(action, ctx)
  elseif ctx.kind == "editor" then
    run_editor(action, ctx)
  end
end

-- ---------------------------------------------------------------------------
-- Menu entry tables
-- ---------------------------------------------------------------------------

local buffer_entries = {
  { "󰝰  New File in New Tab",         "new_file" },
  { separator = true },
  { "󰅖  Close",                      "close" },
  { "󰁍  Close Left",                 "close_left" },
  { "󰁔  Close Right",                "close_right" },
  { "󰘓  Close Others",               "close_others" },
  { "󰅖  Close All",                  "close_all" },
  { separator = true },
  { "󰆏  Copy Relative Path",         "copy_relative" },
  { "󰅎  Copy Absolute Path",         "copy_absolute" },
  { "󰈤  Copy Filename",              "copy_filename" },
  { separator = true },
  { "󰤼  Open Vertical Split",        "split_vertical" },
  { "󰤻  Open Horizontal Split",      "split_horizontal" },
  { "󰐕  Open in New Tab",            "new_tab" },
  { separator = true },
  { "󰐃  Toggle Pin",                 "toggle_pin" },
  { "󰑐  Check for External Changes", "checktime" },
  { "󰀼  Reveal in File Manager",     "reveal" },
  { "󰋚  Git: View File History",     "history" },
}

local neo_entries = {
  { "󰉖  Open",                       "open" },
  { "󰤼  Open Vertical Split",        "split_vertical" },
  { "󰤻  Open Horizontal Split",      "split_horizontal" },
  { "󰐕  Open in New Tab",            "new_tab" },
  { separator = true },
  { "󰆏  Copy Relative Path",         "copy_relative" },
  { "󰅎  Copy Absolute Path",         "copy_absolute" },
  { "󰈤  Copy Filename",              "copy_filename" },
  { separator = true },
  { "󰝰  New File",                   "new_file" },
  { "󰉖  New Folder",                 "new_folder" },
  { "󰑕  Rename",                     "rename" },
  { "󰆴  Copy",                       "copy" },
  { "󰆐  Cut",                        "cut" },
  { "󰆒  Paste",                      "paste" },
  { "󰩹  Delete",                     "delete" },
  { separator = true },
  { "󰆍  Open Terminal Here",         "open_terminal" },
  { "󰀼  Reveal in File Manager",     "reveal" },
  { "󰋚  Git: View File History",     "history" },
}

local editor_entries = {
  { "󰝰  New File in New Tab",         "new_file" },
  { separator = true },
  { "󰆒  Select All & Paste",         "paste_all" },
  { "󰅍  Select All & Copy",          "copy_all" },
  { "󰆐  Select All & Cut",           "cut_all" },
  { "󰒅  Select All",                 "select_all" },
  { separator = true },
  { "󰊕  Go to Definition",           "definition" },
  { "󰌹  Go to References",           "references" },
  { "󰈔  Go to Implementation",       "implementation" },
  { "󰌵  Code Action",                "code_action" },
  { "󰏫  Rename Symbol",              "rename" },
  { separator = true },
  { "󰉦  Format Document",            "format" },
  { "󰒡  Line Diagnostics",           "diagnostic" },
  { "󰆍  Open URL in Browser",        "open_browser" },
  { separator = true },
  { "󰆴  Copy",                       '"+yy', mode = "n", raw = true },
  { "󰆴  Copy",                       '"+y',  mode = "v", raw = true },
  { "󰆐  Cut",                        '"+dd', mode = "n", raw = true },
  { "󰆐  Cut",                        '"+d',  mode = "v", raw = true },
  { "󰆒  Paste",                      '"+p',  mode = "a", raw = true },
  { separator = true },
  { "󰆏  Copy Relative Path",         "copy_relative" },
  { "󰅎  Copy Absolute Path",         "copy_absolute" },
  { "󰀼  Reveal in File Tree",        "reveal" },
  { "󰋚  Git: View File History",     "history" },
}

-- ---------------------------------------------------------------------------
-- PopUp menu builder
-- ---------------------------------------------------------------------------

-- Escape spaces and backslashes so Vim's :menu parser accepts the label.
local function menu_name(label)
  return vim.fn.escape(label, " \\")
end

-- Replace every entry in the PopUp menu with the given list.
local function install_popup(entries)
  _active_entries = entries
  vim.cmd("silent! aunmenu PopUp")
  local sep_idx = 0
  for _, entry in ipairs(entries) do
    if entry.separator then
      sep_idx = sep_idx + 1
      vim.cmd(("anoremenu PopUp.-sep%d- <Nop>"):format(sep_idx))
    elseif entry.raw then
      local label = menu_name(ui.t(entry[1]))
      local mode  = entry.mode or "a"
      vim.cmd(("%snoremenu PopUp.%s %s"):format(mode, label, entry[2]))
    else
      local label   = menu_name(ui.t(entry[1]))
      local rhs     = entry[2]
      -- Raw key sequences start with "<" (e.g. "<Cmd>...").
      -- Action strings are dispatched through M.run().
      local command = rhs:sub(1, 1) == "<"
          and rhs
          or ("<Cmd>lua require('config.context_menu').run(" .. string.format("%q", rhs) .. ")<CR>")
      vim.cmd(("anoremenu PopUp.%s %s"):format(label, command))
    end
  end
end

-- ---------------------------------------------------------------------------
-- Public entry points (called by plugins before :popup fires)
-- ---------------------------------------------------------------------------

local function show_popup(entries, ctx, mouse)
  local translated = vim.tbl_map(function(entry)
    if entry.separator then return entry end
    return vim.tbl_extend("force", entry, { [1] = ui.t(entry[1]) })
  end, entries)
  require("config.popup_menu").open(translated, function(entry)
    if entry.raw or entry[2]:sub(1, 1) == "<" then
      local keys = entry[2]
      if entry.raw and entry.mode == "a" and vim.fn.mode():sub(1, 1) == "i" then
        keys = "<C-\\><C-O>" .. keys
      end
      vim.api.nvim_feedkeys(vim.keycode(keys), "n", false)
    else
      M.run(entry[2], ctx)
    end
  end, mouse)
end

local function open_at(entries, ctx, mouse)
  _ctx = ctx
  install_popup(entries)
  show_popup(entries, ctx, mouse)
end

-- Bufferline resolves the rendered click region, including sidebar offsets,
-- scroll indicators and the separate close-button region.
function M.open_buffer(id)
  local ctx = { kind = "buffer", buffer_id = id }
  local mouse = vim.fn.getmousepos()
  _ctx = ctx
  vim.schedule(function()
    if vim.api.nvim_buf_is_valid(id) then open_at(buffer_entries, ctx, mouse) end
  end)
end

local function neo_context(state, line)
  local node = state and state.tree and state.tree:get_node(line)
  if not node or node.type == "message" or not node.path or node.path == "" then return end
  return {
    kind = "neo",
    neo_state = state,
    node_id = node:get_id(),
    target_win = state.winid,
    target_buf = vim.api.nvim_win_get_buf(state.winid),
    target_path = node.path,
  }
end

function M.open_neo(state, line)
  line = line or (state and state.winid and vim.api.nvim_win_is_valid(state.winid)
    and vim.api.nvim_win_get_cursor(state.winid)[1]) or 1
  local ctx = neo_context(state, line)
  if ctx then open_at(neo_entries, ctx, vim.fn.getmousepos()) end
end

local function inside_window_text(mouse)
  local info = vim.fn.getwininfo(mouse.winid)[1]
  return mouse.wincol >= 1 and mouse.wincol <= info.width
    and mouse.winrow > info.winbar and mouse.winrow <= info.winbar + info.height
end

local function window_context(mouse, native)
  local win = mouse.winid
  if win <= 0 or not vim.api.nvim_win_is_valid(win) then return end
  if not native and not inside_window_text(mouse) then return end
  local buf = vim.api.nvim_win_get_buf(win)
  if vim.bo[buf].filetype == "neo-tree" then
    if mouse.line < 1 or mouse.line > vim.api.nvim_buf_line_count(buf) then return end
    local sources = require("neo-tree.sources.manager")
    local ctx = neo_context(sources.get_state_for_window(win), mouse.line)
    if ctx then return neo_entries, ctx end
  elseif vim.api.nvim_win_get_config(win).relative == "" then
    return editor_entries, { kind = "editor", target_win = win, target_buf = buf }
  end
end

local function click_window(mouse, ctx)
  if vim.fn.mode():match("^[vV\22]") and ctx.target_win == vim.api.nvim_get_current_win() then return end
  local line = mouse.line
  if line < 1 or line > vim.api.nvim_buf_line_count(vim.api.nvim_win_get_buf(ctx.target_win)) then return end
  vim.api.nvim_set_current_win(ctx.target_win)
  vim.api.nvim_win_set_cursor(ctx.target_win, { line, math.max(0, mouse.column - 1) })
end

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

function M.setup()
  -- mousemodel=popup_setpos makes Neovim open PopUp on right-click in the
  -- editor area and moves the cursor to the click position first.
  vim.opt.mousemodel = "popup_setpos"

  -- Neovim ≥ 0.9 ships with "nvim.popupmenu" that pre-fills PopUp with
  -- generic items on every right-click.  We replace it with our own handler
  -- that shows context-sensitive items.
  pcall(vim.api.nvim_del_augroup_by_name, "nvim.popupmenu")

  -- Match native context menus to the other rounded popups.
  if vim.fn.exists("+pumborder") == 1 then
    vim.opt.pumborder = "rounded"
  end

  local group = vim.api.nvim_create_augroup("context_menu_popup", { clear = true })

  vim.api.nvim_create_autocmd("MenuPopup", {
    group = group,
    callback = function()
      local mouse = vim.fn.getmousepos()
      local native = mouse.winid == 0
      if native then mouse.winid = vim.api.nvim_get_current_win() end
      local entries, ctx = window_context(mouse, native)
      if entries then
        _ctx = ctx
        install_popup(entries)
      else
        vim.cmd("silent! aunmenu PopUp")
        _ctx, _active_entries = {}, nil
      end
    end,
  })

  local function right_click()
    local mouse = vim.fn.getmousepos()
    local show = vim.o.showtabline
    if mouse.screenrow == 1 and (show == 2 or (show == 1 and #vim.api.nvim_list_tabpages() > 1)) then
      -- Let Neovim dispatch its actual tabline click region to Bufferline.
      vim.api.nvim_feedkeys(vim.keycode("<RightMouse>"), "ni", false)
      return
    end
    local entries, ctx = window_context(mouse)
    if not entries then return end
    local popup = require("config.popup_menu")
    if popup.close then popup.close() end
    click_window(mouse, ctx)
    open_at(entries, ctx, mouse)
  end
  for _, key in ipairs({ "<RightMouse>", "<2-RightMouse>", "<3-RightMouse>", "<4-RightMouse>" }) do
    vim.keymap.set({ "n", "x", "i" }, key, right_click, { silent = true, nowait = true, desc = "Open context menu" })
  end

  -- Seed PopUp with editor entries so there is always something visible
  -- even if MenuPopup fires before any install_popup() call.
  ui.on_change("context_menu", function()
    install_popup(_active_entries or editor_entries)
  end)
  install_popup(editor_entries)
end

return M
