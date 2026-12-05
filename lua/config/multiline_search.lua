-- Multiline paste support for buffer-local `/` and `?` search command lines.
local M = {}
local ui = require("config.ui_language")

local installed = false
local pending_stream = nil

local function normalize(text)
  return (text or ""):gsub("\r\n", "\n"):gsub("\r", "\n"):gsub("\n+$", "")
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

local function escape_line(line, delim)
  line = line:gsub("\\", "\\\\")
  if delim == "/" then
    line = line:gsub("/", "\\/")
  elseif delim == "?" then
    line = line:gsub("%?", "\\?")
  end
  return line
end

---Convert literal (possibly multiline) text into a Vim very-nomagic search pattern.
---@param text string
---@param cmdtype? string "/" or "?"
---@param opts? { no_prefix?: boolean }
---@return string
function M.to_vim_pattern(text, cmdtype, opts)
  local delim = cmdtype == "?" and "?" or "/"
  local normalized = normalize(text)
  local lines = vim.split(normalized, "\n", { plain = true })
  for i, line in ipairs(lines) do
    lines[i] = escape_line(line, delim)
  end
  local body = table.concat(lines, "\\n")
  if opts and opts.no_prefix then
    return body
  end
  return "\\V" .. body
end

local function format_for_cmdline(text, cmdtype)
  local normalized = normalize(text)
  if normalized == "" then return "" end
  local cmdline = vim.fn.getcmdline()
  local pos = vim.fn.getcmdpos()
  local before = cmdline:sub(1, pos - 1)
  local after = cmdline:sub(pos)
  if not normalized:find("\n", 1, true) then
    return normalized, before, after
  end
  local already_very_nomagic = before:find("^\\V") ~= nil
  local body = M.to_vim_pattern(normalized, cmdtype, { no_prefix = true })
  local inserted
  if already_very_nomagic then
    inserted = body
  elseif before == "" and after == "" then
    inserted = "\\V" .. body
  else
    inserted = "\\V" .. body .. (after ~= "" and "\\m" or "")
  end
  return inserted, before, after
end

---Insert pasted text into the active `/` or `?` command line.
---Multiline text is converted into a `\V...\n...` literal multiline pattern.
---@param text string
---@param cmdtype? string
---@return boolean
function M.insert_into_cmdline(text, cmdtype)
  cmdtype = cmdtype or vim.fn.getcmdtype()
  if cmdtype ~= "/" and cmdtype ~= "?" then return false end
  local inserted, before, after = format_for_cmdline(text, cmdtype)
  if inserted == "" then return true end
  vim.fn.setcmdline(before .. inserted .. after, #before + #inserted + 1)
  return true
end

local function read_clipboard()
  local text = vim.fn.getreg("+")
  if not text or text == "" then
    text = vim.fn.getreg('"')
  end
  return text or ""
end

function M.setup()
  if installed then return end
  installed = true

  local original_paste = vim.paste
  vim.paste = function(lines, phase)
    local cmdtype = vim.fn.getcmdtype()
    local is_search = cmdtype == "/" or cmdtype == "?"
    if not is_search then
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
        local text = normalize(table.concat(collected, "\n"))
        if text == "" then return true end
        return M.insert_into_cmdline(text, cmdtype)
      end
      return original_paste(lines, phase)
    elseif phase == -1 then
      pending_stream = nil
      local text = normalize(table.concat(lines or {}, "\n"))
      if text == "" then return true end
      return M.insert_into_cmdline(text, cmdtype)
    end

    return original_paste(lines, phase)
  end

  vim.api.nvim_create_autocmd("CmdlineLeave", {
    group = vim.api.nvim_create_augroup("MultilineSearchPaste", { clear = true }),
    callback = function()
      pending_stream = nil
    end,
  })

  vim.keymap.set("c", "<C-v>", function()
    local cmdtype = vim.fn.getcmdtype()
    if cmdtype ~= "/" and cmdtype ~= "?" then
      return "\22"
    end
    -- Write the full pattern atomically via setcmdline() instead of returning
    -- it from the expr mapping, which would feed it character-by-character and
    -- trigger incsearch + cmdline UI redraws on every single byte.
    M.insert_into_cmdline(read_clipboard(), cmdtype)
    return ""
  end, { expr = true, replace_keycodes = false, desc = ui.t("Paste into search command line (supports multiline)") })
end

return M
