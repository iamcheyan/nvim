-- Reference notes extend the existing Todo comment workflow.
local M = {}
local api = vim.api
local ns = api.nvim_create_namespace("ReferenceNotes")
local pending = {}

local function warn(message)
  vim.notify(message, vim.log.levels.WARN, { title = "Reference notes" })
end

local function location(buf)
  local name = api.nvim_buf_get_name(buf)
  if name == "" or vim.bo[buf].buftype ~= "" then return end
  local root = vim.fs.root(name, ".git") or vim.uv.cwd()
  local rel = root and vim.fs.relpath(root, name)
  if not rel or rel:find("%c") or rel:match("^docs/reference/") then return end
  return root, "docs/reference/" .. rel .. ".md", rel
end

-- Notes must stay under the project, even if an existing directory is a link.
local function safe_path(root, relative)
  if not relative:match("^docs/reference/.+%.md$") or relative:find("[%c\\]") then return end
  local path = root
  for part in relative:gmatch("[^/]+") do
    if part == "." or part == ".." then return end
    path = vim.fs.joinpath(path, part)
    local stat = vim.uv.fs_lstat(path)
    if stat and stat.type == "link" then return end
  end
  return path
end

local function marker_at(buf, row)
  local prefix, suffix = vim.bo[buf].commentstring:match("^(.-)%%s(.*)$")
  if not prefix or vim.trim(prefix) == "" then return end
  prefix = vim.trim(prefix) .. " REF: "
  suffix = vim.trim(suffix)
  -- A marker is either under the cursor or immediately above the code line.
  local lines = api.nvim_buf_get_lines(buf, math.max(0, row - 2), row, false)
  for i = #lines, 1, -1 do
    local line = vim.trim(lines[i])
    if vim.startswith(line, prefix) then
      local path, id, tail = line:sub(#prefix + 1):match("^(docs/reference/.+%.md)#ref%-(%x+)(.*)$")
      if id and #id == 16 and vim.trim(tail) == suffix then
        return id, path
      end
    end
  end
end

local function anchor_id(line)
  local id = line:match('^<a id="ref%-(%x+)"></a>$')
  if id and #id == 16 then return id end
end

local function item_reference(message)
  local target, id = (message or ""):match("^(docs/reference/.+%.md)#ref%-(%x+)")
  if id and #id == 16 then return target, id end
end

local function section(lines, id)
  local anchor = '<a id="ref-' .. id .. '"></a>'
  for row, line in ipairs(lines) do
    if line == anchor then return row end
  end
end

local function show(buf, row)
  vim.cmd("normal! m'") -- native jump history, including the original column
  vim.cmd.buffer({ count = buf, mods = { hide = true } })
  vim.bo[buf].buflisted = true
  if row then api.nvim_win_set_cursor(0, { math.min(row, api.nvim_buf_line_count(buf)), 0 }) end
  vim.cmd("normal! zv")
end

local function current_reference()
  local buf = api.nvim_get_current_buf()
  if vim.bo[buf].buftype ~= "" then return end
  local id, target = marker_at(buf, api.nvim_win_get_cursor(0)[1])
  if not id then return end
  local root = location(buf)
  if root then return root, target, id end
end

local function resolve_note(root, target, quiet)
  local path = safe_path(root, target)
  local stat = path and vim.uv.fs_stat(path)
  local buf = path and vim.fn.bufnr(path) or -1
  local loaded = buf > 0 and api.nvim_buf_is_loaded(buf)
  if not path or (stat and stat.type ~= "file") or (not loaded and vim.fn.filereadable(path) ~= 1) then
    if not quiet then warn("Reference note is missing or its path is a symlink") end
    return
  end
  return path, loaded and buf or nil
end

local function note_lines(path, buf)
  if buf then return api.nvim_buf_get_lines(buf, 0, -1, false) end
  local ok, lines = pcall(vim.fn.readfile, path)
  if ok then return lines end
end

local function note_titles(lines)
  local titles = {}
  local id, fence
  for _, line in ipairs(lines) do
    local indent, text = line:match("^( *)(.*)$")
    if #indent < 4 then
      local ticks, tail = text:match("^(`+)(.*)$")
      if not ticks then ticks, tail = text:match("^(~+)(.*)$") end
      if fence then
        if ticks and ticks:sub(1, 1) == fence:sub(1, 1) and #ticks >= #fence and not tail:find("%S") then
          fence = nil
        end
      elseif ticks and #ticks >= 3 and (ticks:sub(1, 1) == "~" or not tail:find("`", 1, true)) then
        fence = ticks
      else
        local anchor = anchor_id(line)
        if anchor then
          id = anchor
        elseif id and not titles[id] then
          local title = text:match("^#[ \t]+(.*)$")
          title = title and vim.trim(title:gsub("[ \t]+#+[ \t]*$", ""))
          if title and title ~= "" and not title:match("^#+$") then titles[id] = title end
        end
      end
    end
  end
  return titles
end

-- The sidebar supplies a fresh cache per render, so notes shared by several
-- REF entries are read once and edits are visible on the next refresh.
function M.item_title(root, message, cache)
  local target, id = item_reference(message)
  if not target then return end
  local key = root .. "\0" .. target
  if not cache[key] then
    local path, buf = resolve_note(root, target, true)
    local lines = path and note_lines(path, buf)
    cache[key] = lines and note_titles(lines) or {}
  end
  return cache[key][id]
end

local function find_section(lines, id)
  local row = section(lines, id)
  if not row then warn("Reference section not found in the note") end
  return row
end

function M.open_current()
  local root, target, id = current_reference()
  if not root then return false end
  local path, note = resolve_note(root, target)
  if not path then return true end
  note = note or vim.fn.bufadd(path)
  vim.fn.bufload(note)
  local row = find_section(api.nvim_buf_get_lines(note, 0, -1, false), id)
  if row then show(note, row + 1) end
  return true
end

local function preview(root, target, id)
  local path, note = resolve_note(root, target)
  if not path then return true end
  local lines = note_lines(path, note)
  if not lines then
    warn("Could not read the reference note")
    return true
  end
  local row = find_section(lines, id)
  if not row then return true end
  local contents = {}
  for i = row + 1, #lines do
    if anchor_id(lines[i]) then break end
    contents[#contents + 1] = lines[i]
  end
  if not table.concat(contents):find("%S") then contents = { "(Empty reference section)" } end
  local ok_parser, parser = pcall(vim.treesitter.language.add, "markdown")
  local buf = vim.lsp.util.open_floating_preview(contents, ok_parser and parser and "markdown" or nil, {
    focus_id = "reference_note_preview",
    title = " Reference note ",
    border = "rounded",
    max_width = 76,
    max_height = math.max(1, math.min(18, math.floor(vim.o.lines / 2))),
  })
  vim.keymap.set("n", "<Esc>", "<cmd>close<cr>", { buffer = buf, silent = true })
  return true
end

function M.preview_current()
  if vim.b.neo_tree_source == "todos" then
    return require("config.neotree_todos").preview_current()
  end
  local root, target, id = current_reference()
  return root ~= nil and preview(root, target, id)
end

-- Todo scan entries contain the marker payload (and possibly a comment suffix).
function M.preview_item(root, message)
  local target, id = item_reference(message)
  if target then return preview(root, target, id) end
  warn("No reference marker here")
end

local function clear_return(note)
  local saved = pending[note]
  pending[note] = nil
  if saved and api.nvim_buf_is_valid(saved.source) then
    api.nvim_buf_del_extmark(saved.source, ns, saved.mark)
  end
end

function M.create()
  local source = api.nvim_get_current_buf()
  local root, relative, source_rel = location(source)
  local cs = vim.bo[source].commentstring
  if not root or not vim.bo[source].modifiable or vim.bo[source].readonly or not cs:match("^%s*%S.-%%s") then
    warn("Open a named, writable source buffer with a comment format first")
    return false
  end
  local row, col = unpack(api.nvim_win_get_cursor(0))
  local line = api.nvim_get_current_line()
  if row == 1 and vim.startswith(line, "#!") then
    warn("Choose a code line below the shebang")
    return false
  end
  local marker, target = marker_at(source, row)
  relative = target or relative
  local prefix, suffix = cs:match("^(.-)%%s(.*)$")
  local closing = vim.trim(suffix)
  if not marker and closing ~= "" and relative:find(closing, 1, true) then
    warn("The note path contains the closing comment delimiter")
    return false
  end
  local path = safe_path(root, relative)
  local stat = path and vim.uv.fs_stat(path)
  if not path or (stat and stat.type ~= "file") then
    warn("Reference note path is not a regular project file")
    return false
  end
  local id = marker or vim.fn.sha256(path .. ":" .. vim.uv.hrtime()):sub(1, 16)
  local note = vim.fn.bufadd(path)
  vim.fn.bufload(note) -- keep any existing, possibly unsaved note text
  if not vim.bo[note].modifiable or vim.bo[note].readonly then
    warn("Reference note is not writable")
    return false
  end
  local dir = vim.fs.dirname(path)
  local ok = pcall(vim.fn.mkdir, dir, "p")
  if not ok or vim.fn.isdirectory(dir) ~= 1 then
    warn("Could not create the reference note directory")
    return false
  end
  local heading = section(api.nvim_buf_get_lines(note, 0, -1, false), id)
  if not heading then
    local empty = api.nvim_buf_line_count(note) == 1 and api.nvim_buf_get_lines(note, 0, 1, false)[1] == ""
    local first = empty and 0 or api.nvim_buf_line_count(note)
    local lines = empty and { "# " .. source_rel, "" } or { "" }
    heading = first + #lines + 1
    vim.list_extend(lines, { '<a id="ref-' .. id .. '"></a>', "## Reference", "", "" })
    api.nvim_buf_set_lines(note, first, -1, false, lines)
  end
  if not marker then
    local ft = vim.bo[source].filetype
    -- Preserve the comment indicator column in fixed-format COBOL.
    local indent = (ft == "cobol" or ft == "cbl" or ft == "cob") and prefix:match("^%s*") or line:match("^%s*")
    local comment = vim.trim(prefix) .. " REF: " .. relative .. "#ref-" .. id .. suffix
    api.nvim_buf_set_lines(source, row - 1, row - 1, false, { indent .. comment })
    row = row + 1
    api.nvim_win_set_cursor(0, { row, col })
  end
  clear_return(note)
  pending[note] = {
    source = source,
    win = api.nvim_get_current_win(),
    mark = api.nvim_buf_set_extmark(source, ns, row - 1, col, {}),
  }
  show(note, heading + 3)
  require("config.todo").refresh()
  return true
end

function M.setup()
  api.nvim_create_user_command("ReferenceCreate", M.create, { desc = "Create or edit a code reference note" })
  api.nvim_create_user_command("ReferenceOpen", function()
    if not M.open_current() then warn("No reference marker here") end
  end, { desc = "Open a code reference note" })
  local group = api.nvim_create_augroup("ReferenceDocuments", { clear = true })
  api.nvim_create_autocmd("BufWritePost", {
    group = group,
    callback = function(ev)
      local saved = pending[ev.buf]
      if not saved then return end
      local pos = api.nvim_buf_is_loaded(saved.source)
        and api.nvim_buf_get_extmark_by_id(saved.source, ns, saved.mark, {}) or {}
      clear_return(ev.buf)
      if api.nvim_get_current_win() ~= saved.win or api.nvim_get_current_buf() ~= ev.buf then return end
      vim.schedule(function()
        if pending[ev.buf] or api.nvim_get_current_win() ~= saved.win or api.nvim_get_current_buf() ~= ev.buf
          or vim.bo[ev.buf].modified or not api.nvim_buf_is_loaded(saved.source) then return end
        if #pos > 0 then
          vim.cmd.buffer({ count = saved.source, mods = { hide = true } })
          pos[1] = math.min(pos[1] + 1, api.nvim_buf_line_count(saved.source))
          api.nvim_win_set_cursor(0, pos)
          vim.cmd("normal! zv")
        end
      end)
    end,
  })
  api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(ev) clear_return(ev.buf) end,
  })
end

return M
