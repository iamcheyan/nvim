-- Mount an independent, live results list in the right pane while browsing history.
local M = {}
local api = vim.api
local history = require("config.picker_history")
local files_ft = "snacks_picker_history_files"

local function set_query(picker, query)
  if picker.opts.live then
    picker.input:set(nil, query)
  else
    picker.input:set(query, nil)
  end
end

local function search(picker, find, query, emit)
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
  local transform = Snacks.picker.config.transform(opts)
  local seen = {}
  local yield = Async.yielder(2)
  local function add(item)
    yield()
    local updated = transform and transform(item, ctx)
    if updated == false then return end
    if type(updated) == "table" then item = updated end
    local path = item.file and Snacks.picker.util.path(item)
    if not path or seen[path] or not ctx.filter:match(item) then return end
    if matcher:match(item) == 0 then return end
    seen[path] = true
    if not item.pos and matcher.file then item.pos = matcher.file.pos end
    emit(item)
  end
  ctx.async = Async.running()
  local results = find(opts, ctx)
  if type(results) == "function" then
    results(add)
  else
    for _, result in ipairs(results) do add(result) end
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
  local state, files_buf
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

  local function focus_files(picker)
    picker:norm(function()
      if not picker.closed and active(picker, picker:current()) then
        local win = picker.preview.win
        if win:valid() then
          -- Entering from the prompt can move the cursor to the end of the files buffer.
          local cursor = api.nvim_win_get_cursor(win.win)
          picker:focus("preview")
          api.nvim_win_set_cursor(win.win, cursor)
        else
          picker:focus("preview", { show = true })
        end
      end
    end)
  end

  local function render(picker, current)
    if picker.closed or state ~= current or picker:current() ~= current.item then return end
    if not active(picker, current.item) then return end
    local panel = picker.preview
    if not panel.win:valid() or panel.win.buf ~= files_buf then return end
    local first = current.rendered or 0
    local lines = {}
    for i = first + 1, #current.results do
      local item = current.results[i]
      local suffix = item.pos and (":" .. item.pos[1]) or ""
      lines[#lines + 1] = "  " .. vim.fn.strtrans(item.file) .. suffix
    end
    if #current.results == 0 then
      lines[1] = current.message or (current.done and "  No matching files" or "  Searching…")
    end
    if #lines > 0 then
      vim.bo[files_buf].modifiable = true
      api.nvim_buf_set_lines(files_buf, first, -1, false, lines)
      vim.bo[files_buf].modifiable = false
      current.rendered = #current.results
      if first == 0 then api.nvim_win_set_cursor(panel.win.win, { 1, 0 }) end
    end
  end

  local function confirm(picker, item, action)
    if picker.closed then return end
    local in_right = api.nvim_get_current_win() == picker.preview.win.win
    if item and item.history then
      if not active(picker, item) then return end
      if not in_right then
        return focus_files(picker)
      end
      local row = api.nvim_win_get_cursor(picker.preview.win.win)[1]
      if picker.preview.win.buf ~= files_buf or not state or state.item ~= item then return end
      if row > (state.rendered or 0) then return end
      local target = state.results[row]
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
      for _, query in ipairs(history.list(opts.source, ctx:cwd())) do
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
    vim.schedule(function()
      if files_buf and api.nvim_buf_is_valid(files_buf) then
        api.nvim_buf_delete(files_buf, { force = true })
      end
    end)
    if original_close then original_close(picker) end
  end

  local function mount_files(picker)
    local panel = picker.preview
    if not files_buf then
      files_buf = api.nvim_create_buf(false, true)
      vim.bo[files_buf].bufhidden = "hide"
      vim.bo[files_buf].filetype = files_ft
      local function bind(keys, fn)
        vim.keymap.set("n", keys, fn, { buffer = files_buf, nowait = true })
      end
      local function back()
        if not picker.closed then picker:focus("input", { show = true }) end
      end
      local function open()
        if not picker.closed then confirm(picker, picker:current()) end
      end
      bind("<Left>", back)
      bind("<C-h>", back)
      bind("<CR>", open)
      bind("<2-LeftMouse>", function()
        local pos = vim.fn.getmousepos()
        if not picker.closed and pos.winid == picker.preview.win.win and pos.line > 0 then
          api.nvim_set_current_win(pos.winid)
          api.nvim_win_set_cursor(pos.winid, { pos.line, 0 })
          open()
        end
      end)
      local function close()
        if not picker.closed then picker:close() end
      end
      bind("<Esc>", close)
      bind("q", close)
      bind("i", back)
      api.nvim_create_autocmd("BufEnter", {
        buffer = files_buf,
        callback = function() vim.cmd.stopinsert() end,
      })
    end
    if panel.win.buf ~= files_buf then panel.win:set_buf(files_buf) end
    panel:minimal()
    panel:wo({ cursorline = true })
    panel:set_title("Matching files")
  end

  opts.preview = function(ctx)
    local picker, item = ctx.picker, ctx.item
    if not item.history then return preview(ctx) end
    if not active(picker, item) then return end
    mount_files(picker)
    if state and state.item == item then return render(picker, state) end
    stop()
    local current = { item = item, results = {} }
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
    -- Let fast movement settle. Append results in batches so a cursor or click
    -- keeps referring to the same file while more matches come in.
    vim.defer_fn(function()
      if picker.closed or state ~= current or picker:current() ~= item or not active(picker, item) then return end
      local pending = false
      current.task = Async.new(function()
        search(picker, find, item.history, function(result)
          current.results[#current.results + 1] = result
          if pending then return end
          pending = true
          vim.defer_fn(function()
            pending = false
            render(picker, current)
          end, 30)
        end)
      end):on("error", function()
        current.message = "  Search unavailable"
      end):on("done", vim.schedule_wrap(function()
        current.done = true
        render(picker, current)
      end))
    end, 45)
  end

  opts.actions.toggle_preview = function(picker)
    picker:toggle("preview")
    if picker:filter():is_empty() and #history.list(opts.source, picker:cwd()) > 0 then
      picker:find()
    end
  end
  opts.actions.history_files_right = function(picker, item)
    if active(picker, item) then focus_files(picker) end
  end
  opts.actions.history_files_arrow = function(picker, item)
    if not active(picker, item) then return "<Right>" end
    vim.schedule(function() focus_files(picker) end)
    return ""
  end
  for _, name in ipairs({ "input", "list" }) do
    local mode = name == "input" and { "i", "n" } or "n"
    local keys = opts.win[name].keys
    keys["<Right>"] = { "history_files_arrow", mode = mode, expr = true, desc = "Focus history results" }
    keys["<C-L>"] = { "history_files_right", mode = mode, desc = "Focus history results" }
  end
end

return M
