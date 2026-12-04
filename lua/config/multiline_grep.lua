local M = {}

local active = nil
local installed = false
local original_paste

local function display(text)
  return vim.trim(text:gsub("%s*\r?\n%s*", " "))
end

---Start a multiline search from pasted text, keeping the prompt on one line.
---@param picker snacks.Picker
---@param text string
function M.set(picker, text)
  text = text:gsub("\r\n", "\n"):gsub("\n+$", "")
  if text == "" then return end
  local line = display(text)
  picker.opts.multiline_query = text
  picker.opts.search = line
  if picker.input and picker.input.win and picker.input.win:valid() then
    if picker.opts.live then
      picker.input:set(nil, line)
    else
      picker.input:set("", line)
    end
  end
  picker:find({ refresh = true })
end

local function install()
  if installed then return end
  installed = true
  original_paste = vim.paste
  -- Snacks collapses prompt newlines into spaces, so capture multi-line
  -- bracketed paste before it reaches the single-line input buffer.
  vim.paste = function(lines, phase)
    local ctx = active
    if ctx and not ctx.picker.closed and vim.api.nvim_get_current_buf() == ctx.buf and phase == -1 then
      local text = table.concat(lines or {}, "\n")
      if text:find("\n", 1, true) then
        M.set(ctx.picker, text)
        return true
      end
    end
    return original_paste(lines, phase)
  end
end

function M.attach(picker)
  if not (picker.input and picker.input.win and picker.input.win:valid()) then return end
  install()
  active = { picker = picker, buf = picker.input.win.buf }
end

function M.detach(picker)
  if not active or active.picker ~= picker then return end
  active = nil
  if installed and original_paste then
    vim.paste = original_paste
    original_paste = nil
    installed = false
  end
end

local function args_for(opts)
  local args = {
    "--json",
    "--multiline",
    "--fixed-strings",
    "--case-sensitive",
    "--glob=!.bare",
    "--glob=!.git",
  }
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
  args[#args + 1] = opts.multiline_query
  vim.list_extend(args, opts.dirs or {})
  return args
end

function M.finder(opts, ctx)
  local cwd = not (opts.dirs and #opts.dirs > 0) and vim.fs.normalize(opts.cwd or vim.uv.cwd()) or nil
  return require("snacks.picker.source.proc").proc(
    ctx:opts({
      cmd = "rg",
      args = args_for(opts),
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
        local first_line = lines:match("^([^\n]*)") or lines
        item.file = path
        item.cwd = cwd
        item.pos = { line, (data.submatches and data.submatches[1] and data.submatches[1].start) or 0 }
        item.text = path .. ":" .. line .. ":" .. first_line
        item.line = lines:gsub("\n$", ""):gsub("\n", " ")
      end,
    }),
    ctx
  )
end

return M
