-- Keep `:q` / `:wq` / `:x` from leaving a stretched empty sidebar behind.
-- When closing the only normal editor window alongside a sidebar, delete the
-- current file buffer and switch to the next open file; when no other files
-- remain, close the tab or quit cleanly without leaving a lone sidebar.
local M = {}
local ui = require("config.ui_language")
local api = vim.api

local sidebar_fts = {
  ["neo-tree"] = true,
  aerial = true,
  Trouble = true,
  trouble = true,
  qf = true,
  Outline = true,
}

local function is_floating(win)
  local cfg = api.nvim_win_get_config(win)
  return cfg.relative ~= nil and cfg.relative ~= ""
end

local function is_sidebar_win(win)
  if not api.nvim_win_is_valid(win) or is_floating(win) then
    return false
  end
  local buf = api.nvim_win_get_buf(win)
  if not api.nvim_buf_is_valid(buf) then
    return false
  end
  return sidebar_fts[vim.bo[buf].filetype] == true or vim.bo[buf].buftype == "quickfix"
end

local function tab_windows(tab)
  local normal, sidebars = {}, {}
  for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
    if api.nvim_win_is_valid(win) and not is_floating(win) then
      if is_sidebar_win(win) then
        sidebars[#sidebars + 1] = win
      else
        normal[#normal + 1] = win
      end
    end
  end
  return normal, sidebars
end

local function is_file_buffer(buf)
  if not api.nvim_buf_is_valid(buf) or not vim.bo[buf].buflisted then
    return false
  end
  local bt = vim.bo[buf].buftype
  local ft = vim.bo[buf].filetype
  if bt ~= "" or ft == "dashboard" or sidebar_fts[ft] then
    return false
  end
  return api.nvim_buf_get_name(buf) ~= "" or vim.bo[buf].modified
end

local function ordered_file_buffers()
  local rank = {}
  local ok_state, bl_state = pcall(require, "bufferline.state")
  if ok_state and bl_state and type(bl_state.components) == "table" then
    for i, comp in ipairs(bl_state.components) do
      if comp.id and not rank[comp.id] then
        rank[comp.id] = i
      end
    end
  end
  local bufs = {}
  for _, info in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
    if is_file_buffer(info.bufnr) then
      bufs[#bufs + 1] = info.bufnr
    end
  end
  table.sort(bufs, function(a, b)
    local ra, rb = rank[a], rank[b]
    if ra and rb then
      return ra < rb
    end
    if ra or rb then
      return ra ~= nil
    end
    return a < b
  end)
  return bufs
end

local function win_in_other_tab(buf, current_tab)
  for _, tab in ipairs(api.nvim_list_tabpages()) do
    if tab ~= current_tab then
      for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
        if api.nvim_win_is_valid(win) and not is_floating(win) and api.nvim_win_get_buf(win) == buf then
          return tab, win
        end
      end
    end
  end
end

local function pick_next_buffer(cur_buf, current_tab)
  local all = ordered_file_buffers()
  local cur_idx
  for i, b in ipairs(all) do
    if b == cur_buf then
      cur_idx = i
      break
    end
  end
  local candidates = {}
  if cur_idx then
    for i = cur_idx + 1, #all do
      candidates[#candidates + 1] = all[i]
    end
    for i = cur_idx - 1, 1, -1 do
      candidates[#candidates + 1] = all[i]
    end
  else
    for _, b in ipairs(all) do
      if b ~= cur_buf then
        candidates[#candidates + 1] = b
      end
    end
  end
  -- Prefer a buffer not already shown in another tabpage so switching stays in this tab.
  for _, b in ipairs(candidates) do
    if not win_in_other_tab(b, current_tab) then
      return b, nil, nil
    end
  end
  local first = candidates[1]
  if first then
    local tab, win = win_in_other_tab(first, current_tab)
    return first, tab, win
  end
  return nil, nil, nil
end

local function delete_buffer(buf)
  if not api.nvim_buf_is_valid(buf) then
    return
  end
  local ok_snacks, snacks = pcall(require, "snacks")
  if ok_snacks and snacks and snacks.bufdelete then
    snacks.bufdelete({ buf = buf, force = true })
  else
    pcall(api.nvim_buf_delete, buf, { force = true })
  end
end

local function close_sidebars(wins)
  local ok_ss, sidebars = pcall(require, "config.sidebar_session")
  local prev_closing = ok_ss and sidebars.closing_for_save or false
  if ok_ss then
    sidebars.closing_for_save = true
  end
  for _, w in ipairs(wins) do
    if api.nvim_win_is_valid(w) then
      pcall(api.nvim_win_close, w, true)
    end
  end
  if ok_ss then
    sidebars.closing_for_save = prev_closing
  end
end

local function confirm_modified(buf, on_proceed)
  if not vim.bo[buf].modified then
    return on_proceed()
  end
  local label = api.nvim_buf_get_name(buf)
  if label == "" then
    label = "[New file]"
  end
  local choice = vim.fn.confirm(ui.fmt("Save changes to %s?", label), ui.t("&Save\n&Discard\n&Cancel"), 3)
  if choice == 1 then
    require("config.file_actions").save(buf, function(saved)
      if saved then
        on_proceed()
      end
    end)
  elseif choice == 2 then
    on_proceed()
  end
end

local in_smart_quit = false

local function run_native(cmd, bang)
  in_smart_quit = true
  local ok, err = pcall(vim.cmd, cmd .. (bang and "!" or ""))
  in_smart_quit = false
  if not ok and err then
    vim.notify(tostring(err), vim.log.levels.ERROR)
  end
end

function M.quit(opts)
  opts = opts or {}
  local bang = opts.bang == true
  local write_first = opts.write == true

  local cur_win = api.nvim_get_current_win()
  local cur_buf = api.nvim_win_get_buf(cur_win)
  local cur_tab = api.nvim_get_current_tabpage()

  -- Floating windows or sidebars themselves keep standard :q / :wq behavior.
  if is_floating(cur_win) or is_sidebar_win(cur_win) then
    return run_native(write_first and "wq" or "q", bang)
  end

  local normal_wins, sidebar_wins = tab_windows(cur_tab)
  -- Multiple editor splits or no sidebar present: keep standard :q / :wq behavior.
  if #normal_wins > 1 or #sidebar_wins == 0 then
    return run_native(write_first and "wq" or "q", bang)
  end

  if write_first and vim.bo[cur_buf].buftype == "" then
    local ok, err = pcall(vim.cmd, bang and "write!" or "write")
    if not ok then
      vim.notify(tostring(err), vim.log.levels.ERROR)
      return
    end
  end

  local next_buf, other_tab, other_win = pick_next_buffer(cur_buf, cur_tab)
  if next_buf then
    local function switch_and_delete()
      if other_tab and other_win and api.nvim_tabpage_is_valid(other_tab) and api.nvim_win_is_valid(other_win) then
        -- Next file already lives in another tabpage: close this tab cleanly and jump there.
        close_sidebars(sidebar_wins)
        in_smart_quit = true
        pcall(api.nvim_set_current_tabpage, other_tab)
        pcall(api.nvim_set_current_win, other_win)
        if api.nvim_tabpage_is_valid(cur_tab) then
          local tabnr = api.nvim_tabpage_get_number(cur_tab)
          pcall(vim.cmd, tabnr .. "tabclose!")
        end
        in_smart_quit = false
        delete_buffer(cur_buf)
        return
      end
      if api.nvim_win_is_valid(cur_win) and api.nvim_buf_is_valid(next_buf) then
        api.nvim_win_set_buf(cur_win, next_buf)
      end
      if cur_buf ~= next_buf then
        delete_buffer(cur_buf)
      end
    end

    if bang or write_first then
      return switch_and_delete()
    end
    return confirm_modified(cur_buf, switch_and_delete)
  end

  -- No other file buffers remain: close this tabpage or exit Neovim cleanly
  -- instead of leaving a stretched empty sidebar behind.
  if #api.nvim_list_tabpages() > 1 then
    local function close_tab()
      close_sidebars(sidebar_wins)
      run_native("q", true)
    end
    if bang or write_first then
      return close_tab()
    end
    return confirm_modified(cur_buf, close_tab)
  end

  -- Last tabpage and last file: use :qa so auto-session / sidebar_state preserve
  -- the open sidebar for the next launch while quitting cleanly.
  local ok_state, sidebar_state = pcall(require, "config.sidebar_state")
  if ok_state and (bang or write_first or not vim.bo[cur_buf].modified) then
    sidebar_state.quitting = true
  end
  return run_native("qa", bang)
end

function M.setup()
  if M._installed then
    return
  end
  M._installed = true

  api.nvim_create_user_command("SmartQuit", function(cmd_opts)
    M.quit({ bang = cmd_opts.bang, write = false })
  end, { bang = true, desc = "Close current file/window without leaving a lone sidebar" })

  api.nvim_create_user_command("SmartWriteQuit", function(cmd_opts)
    M.quit({ bang = cmd_opts.bang, write = true })
  end, { bang = true, desc = "Write and close current file/window without leaving a lone sidebar" })

  local rewrites = {
    q = "SmartQuit",
    ["q!"] = "SmartQuit!",
    quit = "SmartQuit",
    ["quit!"] = "SmartQuit!",
    wq = "SmartWriteQuit",
    ["wq!"] = "SmartWriteQuit!",
    x = "SmartWriteQuit",
    ["x!"] = "SmartWriteQuit!",
  }

  local group = api.nvim_create_augroup("SmartQuitSidebarGuard", { clear = true })

  -- Rewrite exact :q/:quit/:wq/:x commands on CmdlineLeave rather than via
  -- cnoreabbrev, so blink.cmp's cmdline <CR> handling never bypasses them and
  -- the user never sees the internal command name while typing.
  api.nvim_create_autocmd("CmdlineLeave", {
    group = group,
    pattern = ":",
    callback = function()
      if vim.v.event and vim.v.event.abort then
        return
      end
      local replacement = rewrites[vim.trim(vim.fn.getcmdline())]
      if replacement then
        vim.fn.setcmdline(replacement)
      end
    end,
  })

  -- Safety net for ZZ / ZQ / <C-w>q when quitting the last normal window
  -- while a sidebar is open and no other files remain.
  api.nvim_create_autocmd("QuitPre", {
    group = group,
    callback = function()
      if in_smart_quit then
        return
      end
      local cur_win = api.nvim_get_current_win()
      if is_floating(cur_win) or is_sidebar_win(cur_win) then
        return
      end
      local cur_buf = api.nvim_win_get_buf(cur_win)
      if vim.bo[cur_buf].modified then
        return
      end
      local cur_tab = api.nvim_get_current_tabpage()
      local normal_wins, sidebar_wins = tab_windows(cur_tab)
      if #normal_wins == 1 and #sidebar_wins > 0 then
        if #api.nvim_list_tabpages() == 1 then
          local ok_state, sidebar_state = pcall(require, "config.sidebar_state")
          if ok_state then
            sidebar_state.quitting = true
          end
        end
        close_sidebars(sidebar_wins)
      end
    end,
  })
end

return M
