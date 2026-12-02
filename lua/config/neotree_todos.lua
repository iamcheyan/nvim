-- Neo-tree source listing todo-comments keywords, grouped by type and file.
-- Loaded as `neo-tree.sources.todos` through lua/neo-tree/sources/todos.lua.
local api = vim.api
local manager = require("neo-tree.sources.manager")
local renderer = require("neo-tree.ui.renderer")

local M = {
  name = "todos",
  display_name = " Todo ",
  components = require("neo-tree.sources.common.components"),
  commands = require("neo-tree.sources.common.commands"),
}

local function todo()
  return require("config.todo")
end

---@param items table[]
---@param root string
---@return table[]
local function build_nodes(items, root)
  local by_tag = {}
  for _, item in ipairs(items) do
    by_tag[item.tag] = by_tag[item.tag] or {}
    table.insert(by_tag[item.tag], item)
  end

  local nodes = {}
  local title_cache = {}
  local order = vim.deepcopy(todo().keywords)
  for tag in pairs(by_tag) do
    if not vim.tbl_contains(order, tag) then
      table.insert(order, tag)
    end
  end

  for _, tag in ipairs(order) do
    local entries = by_tag[tag]
    if entries then
      table.sort(entries, function(a, b)
        if a.filename == b.filename then
          return a.lnum < b.lnum
        end
        return a.filename < b.filename
      end)

      local tag_node = {
        id = "tag:" .. tag,
        name = string.format("%s %s (%d)", todo().icon(tag), tag, #entries),
        type = "todo_tag",
        loaded = true,
        children = {},
      }

      local by_file = {}
      local files = {}
      for _, item in ipairs(entries) do
        if not by_file[item.filename] then
          by_file[item.filename] = {}
          table.insert(files, item.filename)
        end
        table.insert(by_file[item.filename], item)
      end
      table.sort(files)

      for _, file in ipairs(files) do
        local file_node = {
          id = "file:" .. tag .. ":" .. file,
          name = M.relative(file, root),
          type = "todo_file",
          path = file,
          loaded = true,
          extra = { file = file, lnum = by_file[file][1].lnum },
          children = {},
        }
        local note_root = tag == "REF" and (vim.fs.root(file, ".git") or root)
        for _, item in ipairs(by_file[file]) do
          local label = note_root and require("config.reference").item_label(note_root, item.message, title_cache)
          file_node.children[#file_node.children + 1] = {
            id = string.format("todo:%s:%s:%d", tag, file, item.lnum),
            name = string.format("%s  L%d", label or (item.message ~= "" and item.message or item.text), item.lnum),
            type = "todo_entry",
            path = file,
            loaded = true,
            extra = { file = file, lnum = item.lnum, tag = tag, message = item.message },
          }
        end
        tag_node.children[#tag_node.children + 1] = file_node
      end

      nodes[#nodes + 1] = tag_node
    end
  end

  return {
    {
      id = root,
      name = vim.fn.fnamemodify(root, ":t"),
      type = "root",
      path = root,
      loaded = true,
      children = nodes,
    },
  }
end

---@param file string
---@param root string
---@return string
function M.relative(file, root)
  local abs = vim.fn.fnamemodify(file, ":p")
  if abs:sub(1, #root) == root then
    return abs:sub(#root + 2)
  end
  return vim.fn.fnamemodify(file, ":~:.")
end

---@param state table
---@param node table|nil
function M.jump(state, node)
  node = node or (state.tree and state.tree:get_node())
  local extra = node and node.extra or {}
  if not extra.file or not extra.lnum then
    return
  end
  local function is_editor(win)
    return api.nvim_win_is_valid(win) and api.nvim_win_get_config(win).relative == ""
      and vim.bo[api.nvim_win_get_buf(win)].buftype == ""
  end
  local target = vim.fn.win_getid(vim.fn.winnr("#"))
  if not is_editor(target) then
    for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
      if is_editor(win) then target = win; break end
    end
  end
  if not is_editor(target) then return end
  api.nvim_set_current_win(target)
  local buf = vim.fn.bufadd(extra.file)
  if api.nvim_get_current_buf() ~= buf then
    vim.cmd.buffer({ count = buf, mods = { hide = true, silent = true } })
  end
  api.nvim_win_set_cursor(0, { math.min(extra.lnum, api.nvim_buf_line_count(buf)), 0 })
  vim.cmd("normal! zv")
end

function M.preview_current()
  local state = manager.get_state(M.name)
  local node = state.bufnr == api.nvim_get_current_buf() and state.tree and state.tree:get_node()
  local extra = node and node.extra
  if not extra or extra.tag ~= "REF" then return false end
  local root = vim.fs.root(extra.file, ".git") or state.path
  require("config.reference").preview_item(root, extra.message)
  return true
end

---@param state table
local function attach_keys(state)
  if not state.bufnr or not api.nvim_buf_is_valid(state.bufnr) then
    return
  end
  local function handler()
    M.jump(state)
  end
  for _, lhs in ipairs({ "<cr>", "o", "l", "<2-LeftMouse>" }) do
    vim.keymap.set("n", lhs, handler, { buffer = state.bufnr, nowait = true, silent = true })
  end
  vim.keymap.set("n", "R", function()
    manager.refresh(M.name)
  end, { buffer = state.bufnr, nowait = true, silent = true, desc = "Refresh todos" })
end

---@param state table
---@param path string|nil
---@param path_to_reveal string|nil
---@param callback function|nil
M.navigate = function(state, path, path_to_reveal, callback)
  state.path = path or todo().root()
  -- draw the tree immediately so the window exists while the scan runs
  renderer.show_nodes({
    {
      id = state.path,
      name = vim.fn.fnamemodify(state.path, ":t"),
      type = "root",
      path = state.path,
      loaded = true,
      children = {
        { id = "loading", name = "Scanning…", type = "message", loaded = true },
      },
    },
  }, state)
  todo().scan(state.path, function(items)
    local nodes = build_nodes(items, state.path)
    local expanded = {}
    for _, tag_node in ipairs(nodes[1].children or {}) do
      expanded[#expanded + 1] = tag_node.id
      if #items <= 200 then
        for _, file_node in ipairs(tag_node.children or {}) do
          expanded[#expanded + 1] = file_node.id
        end
      end
    end
    vim.schedule(function()
      state.default_expanded_nodes = expanded
      renderer.show_nodes(nodes, state)
      attach_keys(state)
      if type(callback) == "function" then
        callback()
      end
    end)
  end, { ttl = 400 })
end

---@param config table
M.setup = function(config, global_config)
  local events = require("neo-tree.events")
  local group = api.nvim_create_augroup("TodoTreeRefresh", { clear = true })
  local mouse_ns = api.nvim_create_namespace("TodoReferenceClick")
  local left_mouse = vim.keycode("<LeftMouse>")
  -- A click can come from the editor, before the sidebar has focus and its
  -- buffer-local mappings are active. Intercept only clicks on REF entries.
  vim.on_key(function(key, typed)
    if (typed ~= left_mouse and key ~= left_mouse) or vim.fn.mode() ~= "n" then return end
    local pos = vim.fn.getmousepos()
    if pos.winid == 0 or pos.line < 1 or not api.nvim_win_is_valid(pos.winid) then return end
    local buf = api.nvim_win_get_buf(pos.winid)
    if vim.b[buf].neo_tree_source ~= M.name or pos.wincol > api.nvim_win_get_width(pos.winid) then return end
    local state = manager.get_state(M.name)
    if state.bufnr ~= buf or state.winid ~= pos.winid or not state.tree then return end
    local node = state.tree:get_node(pos.line)
    if not node or node.type ~= "todo_entry" or not node.extra or node.extra.tag ~= "REF" then return end
    vim.schedule(function()
      if api.nvim_win_is_valid(pos.winid) and api.nvim_win_get_buf(pos.winid) == buf then
        api.nvim_set_current_win(pos.winid)
        M.jump(state, node)
      end
    end)
    return ""
  end, mouse_ns)
  api.nvim_create_autocmd("User", {
    group = group,
    pattern = "TodoSidebarRefresh",
    callback = function()
      local state = manager.get_state(M.name)
      if state and state.path and renderer.window_exists(state) then
        manager.refresh(M.name)
      end
    end,
  })
  if config.before_render then
    manager.subscribe(M.name, {
      event = events.BEFORE_RENDER,
      handler = function(state)
        config.before_render(state)
      end,
    })
  end
end

return M
