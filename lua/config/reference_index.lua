-- Project views of the links collected by the Todo scan.
local M = {}
local ui = require("config.ui_language")
local api = vim.api
local todo = require("config.todo")
local notes_dir = "docs/reference"

local function notify(message, level)
  vim.notify(ui.t(message), level or vim.log.levels.WARN, { title = ui.t("Reference notes") })
end

local function anchor_id(line)
  local id = line:match('^<a id="ref%-(%x+)"></a>$')
  return id and #id == 16 and id or nil
end

local function note_path(relative)
  return relative and relative:match("^docs/reference/.+%.md$") ~= nil
end

-- Don't resolve links out of the project, including via a symlinked directory.
local function project_path(root, relative)
  if not relative or relative:find("[%c\\]") then return end
  local path = root
  for part in relative:gmatch("[^/]+") do
    if part == "." or part == ".." then return end
    path = vim.fs.joinpath(path, part)
    local stat = vim.uv.fs_lstat(path)
    if stat and stat.type == "link" then return end
  end
  return path
end

local function loaded_buffer(path)
  local buf = vim.fn.bufnr(path)
  if buf > 0 and api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" then return buf end
end

local function read_lines(path)
  local stat = vim.uv.fs_lstat(path)
  if not stat or stat.type ~= "file" then return end
  local ok, lines = pcall(vim.fn.readfile, path)
  if ok then return lines end
end

local function source_file(path)
  local buf = loaded_buffer(path)
  local lines = (buf and api.nvim_buf_get_lines(buf, 0, -1, false)) or read_lines(path) or {}
  local ft = buf and vim.bo[buf].filetype or vim.filetype.match({ filename = path, contents = lines })
  local cs = buf and vim.bo[buf].commentstring or (ft and vim.filetype.get_option(ft, "commentstring"))
  local prefix, suffix = (cs or ""):match("^(.-)%%s(.*)$")
  local leader = prefix and vim.trim(prefix)
  return {
    buf = buf,
    ft = ft,
    lines = lines,
    leader = leader and leader ~= "" and leader .. " REF: ",
    suffix = suffix and vim.trim(suffix),
  }
end

local function scan(root, callback)
  todo.scan(root, function(items)
    local markers, sources, seen = {}, {}, {}
    for _, item in ipairs(items) do
      if item.tag == "REF" then
        local path = item.filename -- Todo scans absolute paths.
        local relative = vim.fs.relpath(root, path)
        if not note_path(relative) then
          path = project_path(root, relative)
          if path then
            local source = sources[path] or source_file(path)
            sources[path] = source
            -- Todo search can also find REF inside strings and examples. Accept
            -- only a complete marker with the file's comment delimiters.
            local row = item.lnum
            local line = source.lines[row]
            local leader = source.leader
            local text = vim.trim(line or "")
            local key = path .. "\0" .. row
            if leader and vim.startswith(text, leader) and not seen[key] then
              local target, id, tail = text:sub(#leader + 1):match("^(docs/reference/.+%.md)#ref%-(%x+)(.*)$")
              if id and #id == 16 and vim.trim(tail) == source.suffix then
                seen[key] = true
                markers[#markers + 1] = {
                  path = path,
                  relative = relative,
                  row = row,
                  col = #(line:match("^%s*")),
                  target = target,
                  id = id,
                  message = target .. "#ref-" .. id,
                  source = source,
                }
              end
            end
          end
        end
      end
    end
    table.sort(markers, function(a, b) return a.path == b.path and a.row < b.row or a.path < b.path end)
    callback(markers)
  end, { ttl = 0 })
end

local function jump(path, row, col)
  local buf = vim.fn.bufadd(path)
  vim.fn.bufload(buf)
  vim.cmd("normal! m'")
  vim.cmd.buffer({ count = buf, mods = { hide = true } })
  vim.bo[buf].buflisted = true
  api.nvim_win_set_cursor(0, { math.min(row, api.nvim_buf_line_count(buf)), col or 0 })
  vim.cmd("normal! zv")
end

function M.back()
  local root = todo.root()
  local win = api.nvim_get_current_win()
  local buf = api.nvim_get_current_buf()
  local pos = api.nvim_win_get_cursor(win)
  local target = vim.fs.relpath(root, api.nvim_buf_get_name(buf))
  local id
  if note_path(target) and project_path(root, target) then
    local reference = require("config.reference")
    local cache = {}
    local lines = api.nvim_buf_get_lines(buf, 0, pos[1], false)
    for row = #lines, 1, -1 do
      local candidate = anchor_id(lines[row])
      local note = candidate and reference.describe(root, target .. "#ref-" .. candidate, cache)
      if note and note.row == row then
        id = candidate
        break
      end
    end
  end
  if not id then
    notify(ui.t("Place the cursor in a reference note section first"))
    return
  end

  local tick = api.nvim_buf_get_changedtick(buf)
  scan(root, function(markers)
    if api.nvim_get_current_win() ~= win or api.nvim_get_current_buf() ~= buf
      or api.nvim_buf_get_changedtick(buf) ~= tick or not vim.deep_equal(api.nvim_win_get_cursor(win), pos) then return end
    local match
    for _, marker in ipairs(markers) do
      if marker.target == target and marker.id == id then
        if match then
          notify(ui.t("Multiple source markers point at this reference section"))
          return
        end
        match = marker
      end
    end
    if not match then
      notify(ui.t("No source marker points at this reference section"))
      return
    end
    jump(match.path, match.row, match.col)
  end)
end

-- Inspect unloaded code in a disposable buffer rather than opening it or
-- running the project's BufRead/FileType hooks just to look up a symbol.
local function live_symbol(reference, marker)
  local source = marker.source
  if not source.ft or source.ft == "" then return end
  if source.buf then return reference.symbol_for_marker(source.buf, marker.row, marker.col) end
  return vim._with({ noautocmd = true }, function()
    local buf = api.nvim_create_buf(false, true)
    local ok, symbol = pcall(function()
      api.nvim_buf_set_lines(buf, 0, -1, false, source.lines)
      vim.bo[buf].filetype = source.ft
      return reference.symbol_for_marker(buf, marker.row, marker.col)
    end)
    api.nvim_buf_delete(buf, { force = true })
    if ok then return symbol end
  end)
end

local function fallback(items)
  vim.ui.input({ prompt = ui.t("Search references (leave empty to list all): ") }, function(query)
    if query == nil then return end
    local terms = vim.split(vim.fn.tolower(query), "%s+", { trimempty = true })
    local matches = vim.tbl_filter(function(item)
      local text = vim.fn.tolower(item.text)
      for _, term in ipairs(terms) do
        if not text:find(term, 1, true) then return false end
      end
      return true
    end, items)
    if #matches == 0 then
      notify(ui.t("No matching references"))
      return
    end
    vim.ui.select(matches, { prompt = ui.t("References"), format_item = function(item) return item.label end }, function(item)
      if item then jump(item.file, item.pos[1]) end
    end)
  end)
end

function M.search()
  local root = todo.root()
  local reference = require("config.reference")
  scan(root, function(markers)
    local items, cache = {}, {}
    for _, marker in ipairs(markers) do
      local note = reference.describe(root, marker.message, cache)
      if note then
        local live = live_symbol(reference, marker)
        local name = live and live.name or note.symbol
        local source = marker.relative .. ":" .. marker.row
        local title = note.title or ("ref-" .. marker.id)
        local label = title .. (name and ("  ·  " .. name) or "") .. "  ·  " .. source
        local text = table.concat({ label, note.symbol or "", live and live.signature or "", note.signature or "",
          table.concat(note.text, " ") }, " ")
        items[#items + 1] = {
          file = note.path,
          pos = { note.row, 0 },
          label = label,
          text = text,
          preview = { text = table.concat(note.text, "\n"), ft = "markdown", loc = false },
        }
      end
    end
    if #items == 0 then
      notify(ui.t("No linked references found in this project"))
      return
    end
    local snacks = package.loaded["snacks"]
    if snacks and snacks.picker and snacks.picker.pick then
      snacks.picker.pick({
        title = ui.t("Project References"),
        cwd = root,
        items = items,
        format = function(item) return { { item.label } } end,
        preview = "preview",
      })
    else
      fallback(items)
    end
  end)
end

-- Search only the reference-note tree, including hidden/untracked notes.
local function note_files(root)
  local dir = project_path(root, notes_dir)
  if not dir then return {} end
  local files, visited, limited = {}, 0, false
  for name, kind in vim.fs.dir(dir, { depth = 64, follow = false }) do
    visited = visited + 1
    if visited > 20000 then
      limited = true
      break
    end
    if kind == "file" and name:match("%.md$") and not name:find("[%c\\]") then
      files[notes_dir .. "/" .. name] = vim.fs.joinpath(dir, name)
    elseif kind == "directory" and select(2, name:gsub("/", "")) == 63 then
      limited = true
    end
  end
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" then
      local target = vim.fs.relpath(root, api.nvim_buf_get_name(buf))
      if note_path(target) and vim.bo[buf].modified then files[target] = project_path(root, target) end
    end
  end
  return files, limited
end

function M.check()
  local root = todo.root()
  local reference = require("config.reference")
  scan(root, function(markers)
    local issues, cache, linked = {}, {}, {}
    local function add(path, row, col, msg)
      issues[#issues + 1] = { filename = path, lnum = row, col = col + 1, text = msg, type = "W" }
    end
    for _, marker in ipairs(markers) do
      local note = reference.describe(root, marker.message, cache)
      if not note then
        add(marker.path, marker.row, marker.col, "Missing anchor: " .. marker.message)
      else
        linked[marker.message] = true
        if note.signature then
          local symbol = live_symbol(reference, marker)
          if symbol and symbol.signature and symbol.signature ~= note.signature then
            add(marker.path, marker.row, marker.col, "Changed signature: " .. marker.message
              .. " (saved: " .. note.signature .. "; current: " .. symbol.signature .. ")")
          end
        end
      end
    end
    local files, limited = note_files(root)
    for _, target in ipairs(vim.fn.sort(vim.tbl_keys(files))) do
      local path = files[target]
      local buf = loaded_buffer(path)
      local lines = (buf and api.nvim_buf_get_lines(buf, 0, -1, false)) or read_lines(path) or {}
      for row, line in ipairs(lines) do
        local id = anchor_id(line)
        local message = id and target .. "#ref-" .. id
        if message and not linked[message] then
          local note = reference.describe(root, message, cache)
          if note and note.row == row then add(path, row, 0, ui.fmt("Missing source marker: %s", message)) end
        end
      end
    end

    vim.fn.setqflist({}, " ", { title = ui.t("Reference Check"), items = issues })
    if #issues > 0 then vim.cmd.copen() end
    if limited then
      notify(ui.t("Reference check incomplete: note traversal limit reached"))
    elseif #issues == 0 then
      notify(ui.t("No reference link issues found"), vim.log.levels.INFO)
    end
  end)
end

return M
