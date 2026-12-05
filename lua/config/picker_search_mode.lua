-- Persist the content-search interpretation used by Snacks grep pickers.
local M = {}
local ui = require("config.ui_language")

local modes = { "normal", "regex", "literal" }
local names = {
  normal = "Normal match",
  regex = "Regex match",
  literal = "Literal search",
}
local path = vim.fn.stdpath("state") .. "/picker_search_mode.json"
local current

M.names = names
M.order = modes

local function read()
  local ok, lines = pcall(vim.fn.readfile, path)
  if not ok then return "normal" end
  local decoded_ok, value = pcall(vim.json.decode, table.concat(lines, "\n"))
  if decoded_ok and names[value] then return value end
  return "normal"
end

local function ensure()
  if not current then current = read() end
  return current
end

local function write()
  local dir = vim.fs.dirname(path)
  vim.fn.mkdir(dir, "p")
  pcall(vim.fn.writefile, { vim.json.encode(current) }, path .. ".tmp")
  pcall(vim.fn.rename, path .. ".tmp", path)
end

function M.get()
  return ensure()
end

function M.set(value)
  if not names[value] then value = "normal" end
  current = value
  write()
  return current
end

function M.next(value)
  value = value or M.get()
  for i, mode in ipairs(modes) do
    if mode == value then return modes[i % #modes + 1] end
  end
  return "normal"
end

function M.label(value)
  return ui.t(names[value or M.get()] or names.normal)
end

return M
