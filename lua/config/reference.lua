-- Reference notes extend the existing Todo comment workflow.
local M = {}
local ui = require("config.ui_language")
local api = vim.api
local ns = api.nvim_create_namespace("ReferenceNotes")
local pending = {}

local function warn(message)
  vim.notify(ui.t(message), vim.log.levels.WARN, { title = ui.t("Reference notes") })
end

local symbols = require("config.reference_symbols")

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

local function comment_pattern(buf, ft)
  local cs = ft and vim.filetype.get_option(ft, "commentstring") or vim.bo[buf].commentstring
  local prefix, suffix = cs:match("^(.-)%%s(.*)$")
  if not prefix or vim.trim(prefix) == "" then return end
  return vim.trim(prefix), vim.trim(suffix)
end

local function parse_marker(buf, line, ft)
  local prefix, suffix = comment_pattern(buf, ft)
  if not prefix then return end
  prefix = prefix .. " REF: "
  local text = vim.trim(line)
  if not vim.startswith(text, prefix) then return end
  local path, id, tail = text:sub(#prefix + 1):match("^(docs/reference/.+%.md)#ref%-(%x+)(.*)$")
  if id and #id == 16 and vim.trim(tail) == suffix then return id, path end
end

local function marker_above(buf, row, ft)
  if row <= 1 then return end
  local line = api.nvim_buf_get_lines(buf, row - 2, row - 1, false)[1] or ""
  return parse_marker(buf, line, ft)
end

local function marker_at(buf, row)
  for i = row, math.max(1, row - 1), -1 do
    local line = api.nvim_buf_get_lines(buf, i - 1, i, false)[1] or ""
    local id, target = parse_marker(buf, line)
    if id then return id, target end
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

local function parse_symbol_comment(line)
  local raw = line:match("^<!%-%- ref%-symbol: (.*) %-%->$")
  if not raw then return end
  local ok, data = pcall(vim.json.decode, raw)
  if ok and type(data) == "table" and type(data.signature) == "string" and type(data.name) == "string" then
    return data
  end
end

local function symbol_comment(symbol)
  local data = { name = symbol.name, signature = symbol.signature }
  local json = vim.json.encode(data):gsub("<", "\\u003c"):gsub(">", "\\u003e"):gsub("%-%-", "\\u002d\\u002d")
  return "<!-- ref-symbol: " .. json .. " -->"
end

local function note_lines(path, buf)
  if buf then return api.nvim_buf_get_lines(buf, 0, -1, false) end
  local ok, lines = pcall(vim.fn.readfile, path)
  if ok then return lines end
end

-- Read one anchor's heading, metadata and body. Fenced code is skipped, so a
-- `#` shell comment inside a note is never mistaken for its title.
local function note_sections(lines, path)
  local entries, info, fence = {}, nil, nil
  for row, line in ipairs(lines) do
    local metadata = false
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
        local id = anchor_id(line)
        local meta = info and parse_symbol_comment(text)
        if id then
          info = { row = row, text = {}, id = id, path = path }
          entries[id] = info
          metadata = true
        elseif meta then
          info.signature, info.symbol = meta.signature, meta.name
          metadata = true
        elseif info then
          local title = text:match("^#[ \t]+(.*)$")
          if title and not info.title then
            title = vim.trim(title:gsub("[ \t]+#+[ \t]*$", ""))
            if title ~= "" and not title:match("^#+$") then info.title = title end
          end
        end
      end
    end
    if info and not metadata then info.text[#info.text + 1] = line end
  end
  return entries
end

local function show(buf, row)
  vim.cmd("normal! m'") -- native jump history, including the original column
  vim.cmd.buffer({ count = buf, mods = { hide = true } })
  vim.bo[buf].buflisted = true
  if row then api.nvim_win_set_cursor(0, { math.min(row, api.nvim_buf_line_count(buf)), 0 }) end
  vim.cmd("normal! zv")
end

local function resolve_note(root, target, quiet)
  local path = safe_path(root, target)
  local stat = path and vim.uv.fs_stat(path)
  local buf = path and vim.fn.bufnr(path) or -1
  local loaded = buf > 0 and api.nvim_buf_is_loaded(buf) and api.nvim_buf_get_name(buf) == path
  if not path or (stat and stat.type ~= "file") or (not loaded and vim.fn.filereadable(path) ~= 1) then
    if not quiet then warn(ui.t("Reference note is missing or its path is a symlink")) end
    return
  end
  return path, loaded and buf or nil
end

-- Cache one parse per Markdown file for each sidebar render or project search.
local function describe_anchor(root, target, id, cache)
  cache = cache or {}
  local key = root .. "\0" .. target
  if not cache[key] then
    local path, note = resolve_note(root, target, true)
    local lines = path and note_lines(path, note)
    cache[key] = lines and note_sections(lines, path) or {}
  end
  return cache[key][id]
end

function M.describe(root, message, cache)
  local target, id = item_reference(message)
  if target then return describe_anchor(root, target, id, cache) end
end

function M.symbol_for_marker(buf, row)
  local next_row = row + 1
  local symbol = symbols.at(buf, next_row, 0)
  if symbol and symbol.start_row == next_row then return symbol end
end

-- Preserve the old two-line lookup. Only sections explicitly associated
-- with a function expand that association to the rest of its syntax range.
function M.reference_at(buf, row, col)
  buf = buf or api.nvim_get_current_buf()
  local root = location(buf)
  if not root then return end
  row = row or api.nvim_win_get_cursor(0)[1]
  col = col or api.nvim_win_get_cursor(0)[2]
  local id, target = marker_at(buf, row)
  local symbol = symbols.at(buf, row, col)
  if not symbol then
    local line = api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
    if parse_marker(buf, line) then symbol = M.symbol_for_marker(buf, row) end
  end
  if symbol then
    local attached, note = marker_above(buf, symbol.start_row)
    if attached and (not id or (id == attached and target == note)) then
      local info = describe_anchor(root, note, attached)
      if info and info.symbol then return root, note, attached, symbol end
    end
  end
  if id then return root, target, id end
end

---Display label for the Todo sidebar: "function — title" when a title exists.
---Without a title the original path and line label is kept.
function M.item_label(root, message, cache)
  local info = M.describe(root, message, cache)
  if not info or not info.title then return end
  if info.symbol then return info.symbol .. " — " .. info.title end
  return info.title
end

local function preview(root, target, id, symbol)
  local info = describe_anchor(root, target, id)
  if not info then return false end
  local signature = (symbol and symbol.signature) or info.signature
  local name = (symbol and symbol.name) or info.symbol
  local contents = {}
  if signature and vim.trim(signature) ~= "" then
    for _, line in ipairs(vim.split(vim.trim(signature), "\n", { plain = true })) do
      contents[#contents + 1] = "> " .. line
    end
    contents[#contents + 1] = ""
  end
  vim.list_extend(contents, info.text)
  if not table.concat(contents):find("%S") then contents = { ui.t("(Empty reference section)") } end
  local ok_parser, parser = pcall(vim.treesitter.language.add, "markdown")
  local buf = vim.lsp.util.open_floating_preview(contents, ok_parser and parser and "markdown" or nil, {
    focus_id = "reference_note_preview",
    title = name and (" " .. ui.fmt("Reference: %s", name) .. " ") or (" " .. ui.t("Reference note") .. " "),
    border = "rounded",
    max_width = 76,
    max_height = math.max(1, math.min(18, math.floor(vim.o.lines / 2))),
  })
  vim.keymap.set("n", "<Esc>", "<cmd>close<cr>", { buffer = buf, silent = true })
  return true
end

local function open_note(root, target, id)
  local path, note = resolve_note(root, target)
  if not path then return true end
  note = note or vim.fn.bufadd(path)
  vim.fn.bufload(note)
  local info = describe_anchor(root, target, id)
  if info then show(note, info.row + 1) else warn(ui.t("Reference section not found in the note")) end
  return true
end

function M.open_current()
  local root, target, id, symbol = M.reference_at()
  if not root then return false end
  local row, col = unpack(api.nvim_win_get_cursor(0))
  if symbol and symbols.call_at(api.nvim_get_current_buf(), row, col) then return false end
  return open_note(root, target, id)
end

local function definition_reference(def, origin_root)
  if not def or not origin_root then return end
  local root = vim.fs.root(def.path, ".git") or origin_root
  if root ~= origin_root or not vim.fs.relpath(root, def.path) then return end
  local real = vim.uv.fs_realpath(def.path)
  local real_root = vim.uv.fs_realpath(root) or root
  if real and not vim.fs.relpath(real_root, real) then return end
  local buf, scratch, ft = def.buf
  if not buf or not api.nvim_buf_is_loaded(buf) then
    local stat = vim.uv.fs_stat(def.path)
    if not stat or stat.type ~= "file" or stat.size > 2 * 1024 * 1024 then return end
    ft = vim.filetype.match({ filename = def.path })
    if not ft then return end
    local lines = note_lines(def.path)
    if not lines or not lines[def.row] then return end
    scratch = api.nvim_create_buf(false, true)
    buf = scratch
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  end
  local ok, target, id, symbol = pcall(function()
    local line = api.nvim_buf_get_lines(buf, def.row - 1, def.row, false)[1]
    if not line then return end
    local col = vim.str_byteindex(line, def.encoding, def.col, true)
    local fn = symbols.at(buf, def.row, col, ft)
    if not fn or def.row > fn.header_end_row then return end
    if fn.name_range then
      local sr, sc, er, ec = unpack(fn.name_range)
      local row = def.row - 1
      if row < sr or row > er or (row == sr and col < sc) or (row == er and col >= ec) then return end
    end
    local anchor, path = marker_above(buf, fn.start_row, ft)
    if not anchor or not describe_anchor(root, path, anchor) then return end
    return path, anchor, fn
  end)
  if scratch then api.nvim_buf_delete(scratch, { force = true }) end
  if ok and id then return root, target, id, symbol end
end

---Preview the note for a REF, the definition behind a call site, or nothing.
---`on_miss` runs only when the position is unchanged and no note was found.
function M.preview_current(on_miss)
  if vim.b.neo_tree_source == "todos" then
    return require("config.neotree_todos").preview_current()
  end
  local buf = api.nvim_get_current_buf()
  local win = api.nvim_get_current_win()
  local row, col = unpack(api.nvim_win_get_cursor(win))
  local root, target, id, symbol = M.reference_at(buf, row, col)
  local function local_preview()
    if not root then return false end
    if not preview(root, target, id, symbol) then warn(ui.t("Reference note or section not found")) end
    return true
  end
  -- An explicit line REF wins. When the user points at a callee and LSP is
  -- available, don't substitute the enclosing function's note for a miss.
  local project = location(buf)
  if project and (not root or symbol) and symbols.call_at(buf, row, col) == true then
    if require("config.reference_lsp").lookup(function(def)
      local dest, file, anchor, fn = definition_reference(def, project)
      if dest and preview(dest, file, anchor, fn) then return end
      if on_miss then on_miss() end
    end) then return true end
  end
  return local_preview()
end

-- Todo scan entries contain the marker payload (and possibly a comment suffix).
function M.preview_item(root, message)
  local target, id = item_reference(message)
  if not target then warn(ui.t("No reference marker here"))
  elseif not preview(root, target, id) then warn(ui.t("Reference note or section not found")) end
end

function M.open_explicit()
  local buf = api.nvim_get_current_buf()
  local row, col = unpack(api.nvim_win_get_cursor(0))
  local root, target, id, symbol = M.reference_at(buf, row, col)
  local function fallback()
    if root then open_note(root, target, id) else warn(ui.t("No reference marker here")) end
  end
  local project = location(buf)
  if project and (not root or symbol) and symbols.call_at(buf, row, col) == true then
    if require("config.reference_lsp").lookup(function(def)
      local dest, file, anchor = definition_reference(def, project)
      if dest then open_note(dest, file, anchor) else warn(ui.t("No unique reference note for this call")) end
    end) then return end
  end
  fallback()
end

local function clear_return(note)
  local saved = pending[note]
  pending[note] = nil
  if saved and api.nvim_buf_is_valid(saved.source) then
    api.nvim_buf_del_extmark(saved.source, ns, saved.mark)
  end
end

local function ensure_symbol_comment(note, id, symbol)
  if not symbol or not symbol.signature then return end
  local lines = api.nvim_buf_get_lines(note, 0, -1, false)
  local anchor = section(lines, id)
  if not anchor then return end
  for i = anchor + 1, #lines do
    if anchor_id(lines[i]) then break end
    local meta = parse_symbol_comment(lines[i])
    if meta then
      if meta.name ~= symbol.name or meta.signature ~= symbol.signature then
        api.nvim_buf_set_lines(note, i - 1, i, false, { symbol_comment(symbol) })
      end
      return
    end
  end
  api.nvim_buf_set_lines(note, anchor + 1, anchor + 1, false, { symbol_comment(symbol) })
end

function M.create(opts)
  local source = api.nvim_get_current_buf()
  local root, relative, source_rel = location(source)
  local cs = vim.bo[source].commentstring
  if not root or not vim.bo[source].modifiable or vim.bo[source].readonly or not cs:match("^%s*%S.-%%s") then
    warn(ui.t("Open a named, writable source buffer with a comment format first"))
    return false
  end
  local row, col = unpack(api.nvim_win_get_cursor(0))
  local line = api.nvim_get_current_line()
  if row == 1 and vim.startswith(line, "#!") then
    warn(ui.t("Choose a code line below the shebang"))
    return false
  end
  local symbol = not (opts and opts.bang) and symbols.at(source, row, col) or nil
  local id, target = marker_at(source, row)
  local declaration = symbol and api.nvim_buf_get_lines(source, symbol.start_row - 1, symbol.start_row, false)[1]
  if symbol and (not declaration or (symbol.anchor_col and symbol.anchor_col ~= #(declaration:match("^%s*")))) then
    symbol = nil -- cannot insert above an inline expression without changing its meaning
  end
  local attached, attached_target
  if symbol then attached, attached_target = marker_above(source, symbol.start_row) end
  if id and (id ~= attached or target ~= attached_target) then symbol = nil end
  if not id and attached then id, target = attached, attached_target end
  local existing = id ~= nil
  relative = target or relative
  local prefix, suffix = cs:match("^(.-)%%s(.*)$")
  local closing = vim.trim(suffix)
  if not id and closing ~= "" and relative:find(closing, 1, true) then
    warn(ui.t("The note path contains the closing comment delimiter"))
    return false
  end
  local path = safe_path(root, relative)
  local stat = path and vim.uv.fs_stat(path)
  if not path or (stat and stat.type ~= "file") then
    warn(ui.t("Reference note path is not a regular project file"))
    return false
  end
  id = id or vim.fn.sha256(path .. ":" .. vim.uv.hrtime()):sub(1, 16)
  local note = vim.fn.bufadd(path)
  vim.fn.bufload(note) -- keep any existing, possibly unsaved note text
  if not vim.bo[note].modifiable or vim.bo[note].readonly then
    warn(ui.t("Reference note is not writable"))
    return false
  end
  local dir = vim.fs.dirname(path)
  local ok = pcall(vim.fn.mkdir, dir, "p")
  if not ok or vim.fn.isdirectory(dir) ~= 1 then
    warn(ui.t("Could not create the reference note directory"))
    return false
  end
  local heading = section(api.nvim_buf_get_lines(note, 0, -1, false), id)
  if not heading then
    local empty = api.nvim_buf_line_count(note) == 1 and api.nvim_buf_get_lines(note, 0, 1, false)[1] == ""
    local first = empty and 0 or api.nvim_buf_line_count(note)
    local lines = empty and { "# " .. source_rel, "" } or { "" }
    heading = first + #lines + 1
    vim.list_extend(lines, { '<a id="ref-' .. id .. '"></a>', "## Reference" })
    if symbol and symbol.signature then table.insert(lines, symbol_comment(symbol)) end
    vim.list_extend(lines, { "", "" })
    api.nvim_buf_set_lines(note, first, -1, false, lines)
  elseif symbol then
    ensure_symbol_comment(note, id, symbol)
  end
  if not existing then
    local insert_row = symbol and symbol.start_row or row
    local anchor_line = symbol and (api.nvim_buf_get_lines(source, insert_row - 1, insert_row, false)[1] or line) or line
    local ft = vim.bo[source].filetype
    local indent = (ft == "cobol" or ft == "cbl" or ft == "cob") and prefix:match("^%s*") or anchor_line:match("^%s*")
    local comment = vim.trim(prefix) .. " REF: " .. relative .. "#ref-" .. id .. suffix
    api.nvim_buf_set_lines(source, insert_row - 1, insert_row - 1, false, { indent .. comment })
    if insert_row <= row then row = row + 1 end
    api.nvim_win_set_cursor(0, { row, col })
  end
  clear_return(note)
  pending[note] = {
    source = source,
    win = api.nvim_get_current_win(),
    mark = api.nvim_buf_set_extmark(source, ns, row - 1, col, {}),
  }
  show(note, heading + (symbol and 4 or 3))
  require("config.todo").refresh()
  return true
end

function M.setup()
  api.nvim_create_user_command("ReferenceCreate", M.create, { bang = true, desc = "Create or edit a code reference note" })
  api.nvim_create_user_command("ReferenceOpen", M.open_explicit, { desc = "Open a code reference note" })
  for command, action in pairs({ ReferenceBack = "back", ReferenceSearch = "search", ReferenceCheck = "check" }) do
    api.nvim_create_user_command(command, function() require("config.reference_index")[action]() end, {})
  end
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
