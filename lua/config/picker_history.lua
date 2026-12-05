-- Per-project search history for Snacks pickers (files and grep).
local M = {}
local ui = require("config.ui_language")
local api = vim.api
local max_entries = 50
local path = vim.fn.stdpath("state") .. "/picker_history.json"
local data

local function normalize(root)
  root = vim.fn.fnamemodify(root or vim.uv.cwd(), ":p")
  root = vim.fs.normalize(root)
  return (root:gsub("/+$", ""))
end

local function read()
  local ok, lines = pcall(vim.fn.readfile, path)
  if not ok then return {} end
  local decoded_ok, decoded = pcall(vim.json.decode, table.concat(lines, "\n"))
  if decoded_ok and type(decoded) == "table" then return decoded end
  return {}
end

local function ensure()
  if not data then data = read() end
  return data
end

local function write()
  local dir = vim.fs.dirname(path)
  vim.fn.mkdir(dir, "p")
  local tmp = path .. ".tmp"
  local ok = pcall(vim.fn.writefile, { vim.json.encode(ensure()) }, tmp)
  if ok then pcall(vim.fn.rename, tmp, path) end
end

local function key(source, root)
  return source .. "\0" .. normalize(root)
end

---Newest first. Returns a copy, so callers cannot mutate the store.
function M.list(source, root)
  local entries = ensure()[key(source, root)] or {}
  local result = {}
  for i = #entries, 1, -1 do result[#result + 1] = entries[i] end
  return result
end

function M.record(source, root, query)
  query = vim.trim(query or "")
  if source ~= "files" and source ~= "grep" or query == "" then return end
  local k = key(source, root)
  local entries = ensure()[k] or {}
  for i = #entries, 1, -1 do
    if entries[i] == query then table.remove(entries, i) end
  end
  entries[#entries + 1] = query
  while #entries > max_entries do table.remove(entries, 1) end
  ensure()[k] = entries
  write()
end

function M.picker_root(picker)
  local dirs = picker.opts and picker.opts.dirs
  local root = (type(dirs) == "table" and #dirs == 1 and dirs[1])
    or (picker.cwd and picker:cwd())
    or (picker.opts and picker.opts.cwd)
  return normalize(root)
end

---Record the current query when a search picker closes.
function M.record_picker(picker)
  local source = picker.opts and picker.opts.source
  if source ~= "files" and source ~= "grep" then return end
  local query = picker.input and picker.input:get() or ""
  M.record(source, M.picker_root(picker), query)
end

local function focus_input(picker)
  local win = picker.input and picker.input.win and picker.input.win.win
  if win and api.nvim_win_is_valid(win) then
    api.nvim_set_current_win(win)
    vim.cmd.startinsert()
  end
end

---Show previous queries for the same picker and project. Selecting one fills
---the original picker's input and reruns the search in place.
function M.show(picker)
  local source = picker.opts and picker.opts.source
  local entries = (source == "files" or source == "grep") and M.list(source, M.picker_root(picker)) or {}
  if #entries == 0 then
    vim.notify(ui.t("No search history for this project yet"), vim.log.levels.INFO, { title = ui.t("Picker history") })
    return
  end
  local ok, snacks = pcall(require, "snacks")
  if not ok then return end
  local items = {}
  for _, query in ipairs(entries) do items[#items + 1] = { text = query } end
  snacks.picker.pick({
    source = "picker_history",
    title = ui.fmt(" Search history: %s ", ui.t(source)),
    layout = { preview = false },
    items = items,
    format = function(item) return { { item.text } } end,
    confirm = function(history_picker, item)
      history_picker:close()
      if not item or not (picker.input and picker.input.win and picker.input.win:valid()) then return end
      if picker.opts.live then
        picker.input:set(nil, item.text)
      else
        picker.input:set(item.text, nil)
      end
      picker:find({ refresh = true })
      focus_input(picker)
    end,
  })
end

local function pick_source(source, root, query)
  local opts = { cwd = root }
  if source == "grep" then
    opts.search = query
  else
    opts.pattern = query
  end
  require("snacks").picker.pick(source, opts)
end

---List the project's file and content searches (newest first per source).
---Selecting one reopens that picker with the stored query already filled in.
function M.show_all()
  local roots = { normalize(vim.uv.cwd()) }
  local git_root = vim.fs.root(0, ".git")
  if git_root and normalize(git_root) ~= roots[1] then roots[#roots + 1] = normalize(git_root) end
  local items = {}
  for _, root in ipairs(roots) do
    for _, source in ipairs({ "grep", "files" }) do
      for _, query in ipairs(M.list(source, root)) do
        items[#items + 1] = { text = query, source = source, root = root }
      end
    end
  end
  if #items == 0 then
    vim.notify(ui.t("No search history for this project yet"), vim.log.levels.INFO, { title = ui.t("Picker history") })
    return
  end
  require("snacks").picker.pick({
    source = "picker_history_all",
    title = ui.t(" Search history "),
    layout = { preview = false },
    items = items,
    format = function(item)
      return { { ui.t(item.source == "grep" and "grep" or "files"), "SnacksPickerFooterKey" }, { "  " }, { item.text } }
    end,
    confirm = function(picker, item)
      picker:close()
      if item then pick_source(item.source, item.root, item.text) end
    end,
  })
end

return M
