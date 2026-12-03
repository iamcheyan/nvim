-- Reuse the Snacks preview window as a selectable results list while browsing history.
local M = {}
local api = vim.api
local history = require("config.picker_history")
local max_results = 100

local function set_query(picker, query)
  if picker.opts.live then
    picker.input:set(nil, query)
  else
    picker.input:set(query, nil)
  end
end

local function collect(picker, find, query)
  local Async = require("snacks.picker.util.async")
  local ctx = picker.finder:ctx(picker)
  local opts = picker.opts
  ctx.filter = picker:filter()
  if opts.live then
    ctx.filter.search = query
  else
    ctx.filter.pattern = query
  end
  local matcher = require("snacks.picker.core.matcher").new(vim.tbl_extend("force", opts.matcher or {}, {
    frecency = false, -- keep the background matcher independent of the interactive one
  }))
  matcher:init(ctx.filter.pattern)
  local matches = require("snacks.picker.util.minheap").new({ capacity = max_results, cmp = picker.sort })
  local transform = Snacks.picker.config.transform(opts)
  local seen, scanned, count = {}, 0, 0
  local yield = Async.yielder(2)
  local function add(item)
    scanned = scanned + 1
    yield()
    local updated = transform and transform(item, ctx)
    if updated == false then return end
    if type(updated) == "table" then item = updated end
    local path = item.file and Snacks.picker.util.path(item)
    if not path or seen[path] or not ctx.filter:match(item) then return end
    local score = matcher:match(item)
    if score == 0 then return end
    if opts.source == "grep" then seen[path] = true end
    item.score, item.idx = score, scanned
    if not item.pos and matcher.file then item.pos = matcher.file.pos end
    matches:add(item)
    count = count + 1
    -- Grep results are already ordered by the finder. Stop the process once
    -- we have enough distinct files. File search scans for the best fuzzy hits.
    if opts.source == "grep" and count > max_results and Async.running() == ctx.async then
      ctx.async:abort()
    end
  end
  return matches, function() return count > max_results end, function()
    ctx.async = Async.running()
    local results = find(opts, ctx)
    if type(results) == "function" then
      results(add)
    else
      for _, result in ipairs(results) do add(result) end
    end
  end
end

function M.configure(opts)
  -- Custom finders can return a different kind of item than the standard file sources.
  if opts.finder ~= opts.source or opts.multi or opts.auto_confirm then return end
  local config = Snacks.picker.config
  local find = config.finder(opts.finder)
  local sort = config.sort(opts)
  local format = config.format(opts)
  local preview = config.preview(opts)
  local original_change, original_close = opts.on_change, opts.on_close
  local original_confirm = opts.actions.confirm or "jump"
  local original_transform = config.transform(opts)
  local Async = require("snacks.picker.util.async")
  local ns = api.nvim_create_namespace("PickerHistoryFiles")
  local state
  local normal_title = opts.title or Snacks.picker.util.title(opts.source)
  local history_title = opts.source == "grep" and "Content Search History" or "File Search History"

  local function stop()
    local old = state
    state = nil
    if old and old.task then old.task:abort() end
  end

  local function active(picker, item)
    return item and item.history and picker:filter():is_empty() and vim.trim(picker.input:get()) == ""
  end

  local function render(picker, current)
    local panel = picker.preview
    if picker.closed or state ~= current or panel.item ~= current.item or not panel.win:valid() then return end
    local results = current.results
    local lines = {}
    if not results then
      lines[#lines + 1] = current.message or "  Searching…"
    elseif #results == 0 then
      lines[#lines + 1] = "  No matching files"
    else
      for _, item in ipairs(results) do
        local suffix = item.pos and (":" .. item.pos[1]) or ""
        lines[#lines + 1] = "  " .. vim.fn.strtrans(item.file) .. suffix
      end
      if current.more then
        lines[#lines + 1] = ("  · Showing %d files. Ctrl+r to run the full search."):format(max_results)
      end
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "  Enter open  ·  Ctrl+h back to search"
    panel:set_lines(lines)
    local buf = panel.win.buf
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    api.nvim_buf_set_extmark(buf, ns, #lines - 1, 0, { line_hl_group = "Comment" })
    api.nvim_win_set_cursor(panel.win.win, { 1, 0 })
  end

  local function confirm(picker, item, action)
    if picker.closed then return end
    local in_right = api.nvim_get_current_win() == picker.preview.win.win
    if item and item.history then
      if not active(picker, item) then return end
      if not in_right then
        picker:focus("preview", { show = true })
        return
      end
      local row = api.nvim_win_get_cursor(picker.preview.win.win)[1]
      local target = state and state.item == item and state.results and state.results[row]
      if not target then return end
      set_query(picker, item.history)
      picker.list:set_selected({ target })
      return require("snacks.picker.actions").jump(picker, target, action or {})
    end
    local normal = require("snacks.picker.core.actions").resolve(original_confirm, picker)
    return normal.action(picker, item, vim.tbl_extend("force", normal, action or {}))
  end

  opts.actions.confirm = confirm
  opts.sort = function(a, b)
    if a.history and b.history then return a.idx < b.idx end
    return sort(a, b)
  end
  opts.finder = function(picker_opts, ctx)
    local items = {}
    if ctx.filter:is_empty() and not ctx.picker.layout:is_hidden("preview") and not ctx.picker.preview.main then
      for _, query in ipairs(history.entries(opts.source, ctx:cwd(), 5)) do
        items[#items + 1] = { text = query, history = query }
      end
    end
    stop()
    local browsing = #items > 0
    ctx.picker.title = browsing and history_title or normal_title
    if browsing then return items end
    return find(picker_opts, ctx)
  end
  opts.transform = function(item, ctx)
    if not item.history and original_transform then return original_transform(item, ctx) end
  end
  opts.format = function(item, picker)
    if item.history then return { { "󰋚  ", "SnacksPickerFooterKey" }, { item.history } } end
    return format(item, picker)
  end
  opts.filter = vim.tbl_extend("force", {}, opts.filter or {})
  local filter_transform = opts.filter.transform
  opts.filter.transform = function(picker, filter)
    local refresh = filter_transform and filter_transform(picker, filter)
    -- The normal file picker only reruns its matcher when the pattern changes.
    -- Replace the finder items too when crossing between history and files.
    if picker.finder.filter and picker.finder.filter:is_empty() ~= filter:is_empty() then
      picker.list:set_selected()
      return true
    end
    return refresh
  end
  opts.on_change = function(picker, item)
    if not active(picker, item) or (state and state.item ~= item) then stop() end
    if original_change then original_change(picker, item) end
  end
  opts.on_close = function(picker)
    stop()
    if original_close then original_close(picker) end
  end
  opts.preview = function(ctx)
    local picker, item = ctx.picker, ctx.item
    if not item.history then return preview(ctx) end
    ctx.preview:reset()
    ctx.preview:minimal()
    ctx.preview:wo({ cursorline = true })
    ctx.preview:set_title("Matching files")
    if not active(picker, item) then return end
    if state and state.item == item then return render(picker, state) end
    stop()
    local current = { item = item }
    state = current
    -- Live searches can pass arbitrary extra flags to fd/rg. Replay those only
    -- when explicitly selected through Ctrl+r, never on cursor movement.
    if opts.live then
      local _, args = Snacks.picker.util.parse(item.history)
      if #args > 0 then
        current.message = "  Query has extra options. Select it with Ctrl+r to run it."
        return render(picker, current)
      end
    end
    render(picker, current)
    -- Debounce movement, cancel obsolete work, and only render for the current row.
    vim.defer_fn(function()
      if picker.closed or state ~= current or not active(picker, picker:current()) or picker:current() ~= item then return end
      local results, more, run = collect(picker, find, item.history)
      current.task = Async.new(run):on("error", function()
        current.message = "  Search unavailable"
      end):on("done", vim.schedule_wrap(function()
        if picker.closed or state ~= current or picker:current() ~= item or not active(picker, item) then return end
        if not current.message then
          current.results, current.more = results:get(), more()
        end
        render(picker, current)
      end))
    end, 65)
  end

  opts.actions.toggle_preview = function(picker)
    picker:toggle("preview")
    if picker:filter():is_empty() and #history.list(opts.source, picker:cwd()) > 0 then
      picker:find()
    end
  end
  opts.actions.history_files_right = function(picker, item)
    if active(picker, item) then picker:focus("preview", { show = true }) end
  end
  opts.actions.history_files_back = function(picker, item)
    if active(picker, item) then picker:focus("input", { show = true }) end
  end
  opts.actions.history_files_open = function(picker, item, action)
    if active(picker, item) then return confirm(picker, item, action) end
  end
  opts.actions.history_files_mouse = function(picker, item)
    if not active(picker, item) then return end
    local pos = vim.fn.getmousepos()
    if pos.winid == picker.preview.win.win and pos.line > 0 then
      api.nvim_set_current_win(pos.winid)
      api.nvim_win_set_cursor(pos.winid, { pos.line, 0 })
      return confirm(picker, item)
    end
  end
  opts.win.input.keys["<C-L>"] = { "history_files_right", mode = { "i", "n" }, desc = "Focus history results" }
  opts.win.list.keys["<C-L>"] = { "history_files_right", desc = "Focus history results" }
  opts.win.preview.keys["<C-H>"] = { "history_files_back", desc = "Back to search" }
  opts.win.preview.keys["<CR>"] = { "history_files_open", desc = "Open history result" }
  opts.win.preview.keys["<2-LeftMouse>"] = { "history_files_mouse", desc = "Open history result" }
end

return M
