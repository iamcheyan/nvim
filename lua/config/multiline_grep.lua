local M = {}
local ui = require("config.ui_language")

local active = nil
local installed = false
local original_paste
local paste_wrapper
local pending_stream = nil

---Normalize line endings and trim trailing empty newlines from copied blocks.
---@param text string
---@return string
function M.normalize(text)
  return (text or ""):gsub("\r\n", "\n"):gsub("\r", "\n"):gsub("\n+$", "")
end

---Check whether text still spans multiple lines after normalization.
---@param text string
---@return boolean
function M.is_multiline(text)
  return M.normalize(text):find("\n", 1, true) ~= nil
end

---Collapse multiline text into a clean single-line display string for the prompt.
---@param text string
---@return string
function M.display(text)
  return vim.trim(M.normalize(text):gsub("%s*\n%s*", " "))
end

local function append_stream(pending, lines)
  lines = lines or {}
  if #lines == 0 then return pending end
  if #pending == 0 then
    return vim.deepcopy(lines)
  end
  pending[#pending] = pending[#pending] .. lines[1]
  for i = 2, #lines do
    pending[#pending + 1] = lines[i]
  end
  return pending
end

local function escape_rg_multiline(text)
  local lines = vim.split(text, "\n", { plain = true })
  for i, line in ipairs(lines) do
    lines[i] = line:gsub("([\\.%^%$|%?%*%+%(%)%[%]%{%}])", "\\%1")
  end
  return table.concat(lines, "\\r?\\n")
end

local function read_register_text(reg)
  local text = vim.fn.getreg(reg)
  if (not text or text == "") and reg == "+" then
    text = vim.fn.getreg('"')
  end
  return text or ""
end

local function insert_single_line(picker, text, before)
  if text == "" then return end
  if not (picker.input and picker.input.win and picker.input.win:valid()) then return end
  local win = picker.input.win.win
  local buf = picker.input.win.buf
  local line = vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ""
  local col = vim.api.nvim_win_get_cursor(win)[2]
  local mode = vim.api.nvim_get_mode().mode
  if mode == "n" and not before and #line > 0 then
    col = math.min(col + 1, #line)
  end
  local updated = line:sub(1, col) .. text .. line:sub(col + 1)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { updated })
  vim.api.nvim_win_set_cursor(win, { 1, col + #text })
  vim.api.nvim_exec_autocmds(mode:sub(1, 1) == "i" and "TextChangedI" or "TextChanged", { buffer = buf })
end

---Start a multiline search from pasted text, keeping the prompt on one line.
---@param picker snacks.Picker
---@param text string
---@return boolean
function M.set(picker, text)
  local normalized = M.normalize(text)
  if normalized == "" or not normalized:find("\n", 1, true) then
    return false
  end
  local line = M.display(normalized)
  if line == "" then return false end
  picker.opts.multiline_query = normalized
  picker.opts.search = line
  if picker.input and picker.input.win and picker.input.win:valid() then
    if picker.opts.live ~= false then
      picker.input:set(nil, line)
    else
      picker.input:set("", line)
    end
  end
  picker:find({ refresh = true })
  return true
end

local function handle_text(picker, text, before)
  local normalized = M.normalize(text)
  if normalized == "" then return true end
  if normalized:find("\n", 1, true) then
    return M.set(picker, normalized)
  end
  insert_single_line(picker, normalized, before)
  return true
end

local function install()
  if installed then return end
  installed = true
  original_paste = vim.paste
  -- Snacks collapses prompt newlines into spaces, so capture multi-line
  -- bracketed paste (both single-chunk phase=-1 and streamed phases 1..3)
  -- before it reaches smart-paste or the single-line input buffer.
  paste_wrapper = function(lines, phase)
    local ctx = active
    local in_picker = ctx and not ctx.picker.closed and vim.api.nvim_get_current_buf() == ctx.buf
    if not in_picker then
      pending_stream = nil
      return original_paste(lines, phase)
    end

    if phase == 1 then
      pending_stream = append_stream({}, lines)
      return true
    elseif phase == 2 then
      if pending_stream then
        pending_stream = append_stream(pending_stream, lines)
        return true
      end
      return original_paste(lines, phase)
    elseif phase == 3 then
      if pending_stream then
        local collected = append_stream(pending_stream, lines)
        pending_stream = nil
        local text = M.normalize(table.concat(collected, "\n"))
        if text:find("\n", 1, true) then
          if M.set(ctx.picker, text) then return true end
        end
        if text == "" then return true end
        return original_paste({ text }, -1)
      end
      return original_paste(lines, phase)
    elseif phase == -1 then
      pending_stream = nil
      local raw = table.concat(lines or {}, "\n")
      local text = M.normalize(raw)
      if text:find("\n", 1, true) then
        if M.set(ctx.picker, text) then return true end
      end
      if raw:find("\n", 1, true) then
        -- Single line with trailing newline (e.g. from yy): avoid inserting a newline into prompt.
        if text == "" then return true end
        return original_paste({ text }, -1)
      end
    end

    return original_paste(lines, phase)
  end
  vim.paste = paste_wrapper
end

function M.attach(picker)
  if not (picker.input and picker.input.win and picker.input.win:valid()) then return end
  install()
  local buf = picker.input.win.buf
  active = { picker = picker, buf = buf }
  if vim.b[buf].multiline_grep_keys then return end
  vim.b[buf].multiline_grep_keys = true

  -- Intercept clipboard paste keymaps directly so smart-paste never re-indents
  -- or writes raw multiline blocks straight into the single-line prompt buffer.
  vim.keymap.set({ "i", "n" }, "<C-v>", function()
    if picker.closed then return end
    handle_text(picker, read_register_text("+"))
  end, { buffer = buf, nowait = true, desc = ui.t("Paste into grep (supports multiline)") })

  for _, key in ipairs({ "p", "P" }) do
    vim.keymap.set("n", key, function()
      if picker.closed then return end
      local reg = vim.v.register
      if not reg or reg == "" then reg = '"' end
      handle_text(picker, read_register_text(reg), key == "P")
    end, { buffer = buf, nowait = true, desc = ui.t("Paste register into grep (supports multiline)") })
  end
end

function M.detach(picker)
  if not active or active.picker ~= picker then return end
  active = nil
  pending_stream = nil
  if installed and original_paste then
    if vim.paste == paste_wrapper then
      vim.paste = original_paste
    end
    original_paste = nil
    paste_wrapper = nil
    installed = false
  end
end

local function args_for(opts, ctx)
  local literal = opts.literal or (ctx and ctx.picker and ctx.picker._search_mode == "literal")
  local args = {
    "--json",
    "--multiline",
    literal and "--case-sensitive" or "--smart-case",
    "--glob=!.bare",
    "--glob=!.git",
  }
  for _, exclude in ipairs(opts.exclude or {}) do
    args[#args + 1] = "-g"
    args[#args + 1] = "!" .. exclude
  end
  if opts.hidden then
    args[#args + 1] = "--hidden"
  else
    args[#args + 1] = "--no-hidden"
  end
  if opts.ignored then args[#args + 1] = "--no-ignore" end
  if opts.follow then args[#args + 1] = "-L" end
  local types = type(opts.ft) == "table" and opts.ft or { opts.ft }
  for _, ft in ipairs(types) do
    args[#args + 1] = "-t"
    args[#args + 1] = ft
  end
  for _, glob in ipairs(type(opts.glob) == "table" and opts.glob or { opts.glob }) do
    args[#args + 1] = "-g"
    args[#args + 1] = glob
  end
  vim.list_extend(args, opts.args or {})
  args[#args + 1] = "--"
  args[#args + 1] = escape_rg_multiline(M.normalize(opts.multiline_query))

  local paths = {}
  if opts.buffers then
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      local name = vim.api.nvim_buf_get_name(buf)
      if name ~= "" and vim.bo[buf].buflisted and vim.uv.fs_stat(name) then
        paths[#paths + 1] = name
      end
    end
  end
  vim.list_extend(paths, opts.dirs or {})
  if opts.rtp then
    vim.list_extend(paths, Snacks.picker.util.rtp())
  end
  for _, path in ipairs(paths) do
    args[#args + 1] = vim.fs.normalize(path)
  end
  return args
end

local function offset_to_pos(lines_text, base_line, offset)
  if not offset or offset <= 0 then
    return { base_line, 0 }
  end
  local prefix = lines_text:sub(1, offset)
  local _, nl_count = prefix:gsub("\n", "")
  local last_nl = prefix:match(".*()\n")
  local col = last_nl and (offset - last_nl) or offset
  return { base_line + nl_count, col }
end

function M.finder(opts, ctx)
  local absolute = (opts.dirs and #opts.dirs > 0) or opts.buffers or opts.rtp
  local cwd = not absolute and vim.fs.normalize(opts.cwd or vim.uv.cwd()) or nil
  return require("snacks.picker.source.proc").proc(
    ctx:opts({
      cmd = "rg",
      args = args_for(opts, ctx),
      cwd = cwd,
      notify = false,
      transform = function(item)
        local ok, event = pcall(vim.json.decode, item.text)
        if not ok or event.type ~= "match" then return false end
        local data = event.data
        local path = data.path and data.path.text
        local lines = data.lines and data.lines.text
        local line = data.line_number
        if not (path and lines and line) then return false end
        local first_line = (lines:match("^([^\r\n]*)") or lines)
        local sub = data.submatches and data.submatches[1]
        local start_off = (sub and sub.start) or 0
        local end_off = sub and sub["end"]
        item.file = path
        item.cwd = cwd
        item.pos = offset_to_pos(lines, line, start_off)
        if end_off and end_off > start_off then
          item.end_pos = offset_to_pos(lines, line, end_off)
        end
        item.text = path .. ":" .. line .. ":" .. first_line
        item.line = lines:gsub("\r?\n$", ""):gsub("\r?\n", " ")
      end,
    }),
    ctx
  )
end

return M
