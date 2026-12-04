local M = {}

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
