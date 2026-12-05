-- Mount an independent, live results list in the right pane while browsing history.
local M = {}
local api = vim.api
local ui = require("config.ui_language")
local history = require("config.picker_history")
local search_mode = require("config.picker_search_mode")
local files_ft = "snacks_picker_history_files"
local files_ns = api.nvim_create_namespace("snacks_picker_history_files")
local render_batch = 80
local exit_insert_key = api.nvim_replace_termcodes("<C-\\><C-n>", true, false, true)

local function leave_insert()
  if vim.fn.mode():sub(1, 1) == "i" then
    vim.cmd.stopinsert()
    api.nvim_feedkeys(exit_insert_key, "n", false)
  end
end

local list_wo_keys = {
  "cursorcolumn",
  "cursorline",
  "cursorlineopt",
  "colorcolumn",
  "fillchars",
  "foldcolumn",
  "foldenable",
  "foldmethod",
  "linebreak",
  "breakindent",
  "list",
  "listchars",
  "number",
  "relativenumber",
  "signcolumn",
  "spell",
  "winbar",
  "statuscolumn",
  "wrap",
  "sidescrolloff",
  "conceallevel",
  "concealcursor",
  "winhighlight",
}

local function set_query(picker, query)
  if picker.opts.live then
    picker.input:set(nil, query)
  else
    picker.input:set(query, nil)
  end
end

local function apply_search_mode(picker, mode)
  if mode == "regex" then
    picker.opts.regex = true
    picker.opts.literal = false
  elseif mode == "literal" then
    picker.opts.regex = false
    picker.opts.literal = true
  else
    picker.opts.regex = false
    picker.opts.literal = false
  end
  picker._search_mode = mode
end

local function search(picker, find_source, query, emit)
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
    regex = picker._search_mode == "regex",
  }))
  matcher:init(ctx.filter.pattern)
  local transform = Snacks.picker.config.transform(opts)
  local seen = {}
  local count = 0
  local yield = Async.yielder(2)
  local function add(item)
    yield()
    local updated = transform and transform(item, ctx)
    if updated == false then return end
    if type(updated) == "table" then item = updated end
    local path = item.file and Snacks.picker.util.path(item)
    if not path or seen[path] or not ctx.filter:match(item) then return end
    local score = matcher:match(item)
    if score == 0 then return end
    seen[path] = true
    count = count + 1
    item.idx = count
    item.score = score
    if not item.pos and matcher.file then item.pos = matcher.file.pos end
    emit(item)
  end
  ctx.async = Async.running()
  local results = find_source(opts, ctx)
  if type(results) == "function" then
    results(add)
  else
    for _, result in ipairs(results) do add(result) end
  end
end

local function format_item(picker, format, item, width, query_matcher, regex_matcher)
  Snacks.picker.util.resolve(item)
  local text, extmarks = Snacks.picker.highlight.to_text({ { " " } })
  local line = format(item, picker)
  line = Snacks.picker.highlight.resolve(line, width)
  while #line > 0 and type(line[#line][1]) == "string" and line[#line][1]:find("^%s*$") do
    table.remove(line)
  end
  local line_text, line_extmarks = Snacks.picker.highlight.to_text(line, { offset = #text })
  vim.list_extend(extmarks, line_extmarks)
  text = text .. line_text

  if query_matcher then
    local fields = query_matcher:fields()
    for _, extmark in ipairs(extmarks) do
      if extmark.col and extmark.end_col and extmark.field and vim.tbl_contains(fields, extmark.field) then
        local field = extmark.field
        local it = { idx = 1, score = 0, file = item.file, text = "" }
        it[field] = text:sub(extmark.col + 1, extmark.end_col)
        local positions = query_matcher:positions(it)
        Snacks.picker.highlight.matches(extmarks, positions[field] or {}, extmark.col)
      end
    end
  end

  local it = { text = text:gsub("%s*$", ""), idx = 1, score = 0, file = item.file }
  local positions = query_matcher and (query_matcher:positions(it).text or {}) or {}
  if not item.positions and regex_matcher then
    vim.list_extend(positions, regex_matcher:positions(it).text or {})
  end
  if #positions > 0 then
    Snacks.picker.highlight.matches(extmarks, positions)
  end

  text = text:gsub("\n", " ")
  return text, extmarks
end

function M.configure(opts)
  -- Custom finders can return a different kind of item than the standard file sources.
  if opts.finder ~= opts.source or opts.multi or opts.auto_confirm then return end
  local config = Snacks.picker.config
  local find = config.finder(opts.finder)
  local base_args = vim.deepcopy(opts.args or {})
  local sort = config.sort(opts)
  local format = config.format(opts)
  local preview = config.preview(opts)
  local original_change, original_show, original_close = opts.on_change, opts.on_show, opts.on_close
  local original_confirm = opts.actions.confirm or "jump"
  local original_transform = config.transform(opts)
  local Async = require("snacks.picker.util.async")
  local Matcher = require("snacks.picker.core.matcher")
  local state, files_buf, saved_wo, saved_guicursor, resize_autocmd, input_autocmd
  local mounting, files_mounted = false, false
  local last_width
  local normal_title = opts.title or Snacks.picker.util.title(opts.source)
  local history_title = opts.source == "grep" and ui.t("Content Search History") or ui.t("File Search History")
  local function mode_title(picker)
    if opts.source ~= "grep" then return history_title end
    local base = opts.title or "Content Search"
    return ui.t(base) .. " · " .. search_mode.label(picker._search_mode)
  end

  local function find_source(picker_opts, ctx)
    if opts.source == "grep" and picker_opts.multiline_query then
      return require("config.multiline_grep").finder(picker_opts, ctx)
    end
    if ctx.picker._search_mode == "literal" then
      local util = Snacks.picker.util
      local original_parse = util.parse
      local original_args = picker_opts.args
      util.parse = function(value) return value, {} end
      picker_opts.args = vim.deepcopy(base_args)
      table.insert(picker_opts.args, "--case-sensitive")
      local ok, result = pcall(find, picker_opts, ctx)
      picker_opts.args = original_args
      util.parse = original_parse
      if not ok then error(result) end
      return result
    end
    return find(picker_opts, ctx)
  end

  local function hide_right_cursor()
    if saved_guicursor == nil then
      saved_guicursor = vim.o.guicursor
    end
    local selected = api.nvim_get_hl(0, { name = "SnacksPickerListCursorLine", link = false })
    if not selected.bg then
      selected = api.nvim_get_hl(0, { name = "Visual", link = false })
    end
    local bg = selected.bg
    local fg = selected.fg or bg
    api.nvim_set_hl(0, "SnacksPickerHistoryCursor", {
      fg = fg,
      bg = bg,
      ctermfg = selected.ctermfg,
      ctermbg = selected.ctermbg,
      blend = 100,
      nocombine = true,
    })
    vim.o.guicursor = "a:SnacksPickerHistoryCursor-blinkon0"
  end

  local function restore_cursor()
    if saved_guicursor ~= nil then
      vim.o.guicursor = saved_guicursor
      saved_guicursor = nil
    end
  end

  local function stop()
    local old = state
    state = nil
    if old and old.task then old.task:abort() end
  end

  local function active(picker, item)
    return item and item.history and picker:filter():is_empty() and vim.trim(picker.input:get()) == ""
  end

  local function update_right_cursorline(picker, focused)
    local panel = picker.preview
    if not panel or not panel.win:valid() or panel.win.buf ~= files_buf then return end
    if focused == nil then
      focused = api.nvim_get_current_win() == panel.win.win
    end
    local has_items = state and (state.rendered or 0) > 0
    panel:wo({ cursorline = focused and has_items or false })
  end

  local function restore_preview(picker)
    restore_cursor()
    if not files_mounted then return end
    files_mounted = false
    last_width = nil
    local panel = picker.preview
    if not panel or not panel.win:valid() then return end
    if panel.win.buf == files_buf then
      panel:reset()
    end
    if saved_wo then
      panel:wo(saved_wo)
    end
  end

  local function focus_files(picker)
    local function do_focus()
      if not picker.closed and active(picker, picker:current()) then
        local win = picker.preview.win
        if win:valid() then
          -- Entering from the prompt can move the cursor to the end of the files buffer.
          local cursor = api.nvim_win_get_cursor(win.win)
          picker:focus("preview")
          local max_row = math.max(1, api.nvim_buf_line_count(win.buf))
          api.nvim_win_set_cursor(win.win, { math.min(cursor[1], max_row), 0 })
          hide_right_cursor()
          update_right_cursorline(picker, true)
        else
          picker:focus("preview", { show = true })
        end
      end
    end
    if vim.fn.mode():sub(1, 1) == "i" then
      leave_insert()
      vim.schedule(do_focus)
    else
      do_focus()
    end
  end

  local function render(picker, current, ropts)
    if picker.closed or state ~= current or picker:current() ~= current.item then return end
    if not active(picker, current.item) then return end
    local panel = picker.preview
    if not panel.win:valid() or panel.win.buf ~= files_buf then return end
    local full = ropts and ropts.full
    local saved_cursor = full and api.nvim_win_get_cursor(panel.win.win) or nil
    if full then
      current.rendered = 0
      api.nvim_buf_clear_namespace(files_buf, files_ns, 0, -1)
    end
    local first = current.rendered or 0
    local total = #current.results
    local last = math.min(total, first + render_batch)
    local lines, row_extmarks = {}, {}
    local width = math.max(api.nvim_win_get_width(panel.win.win), 20)
    last_width = width

    if total == 0 then
      api.nvim_buf_clear_namespace(files_buf, files_ns, 0, -1)
      local msg = current.message or (current.done and (" " .. ui.t("No matching files")) or (" " .. ui.t("Searching…")))
      lines[1] = msg
      row_extmarks[1] = { { col = 0, end_col = #msg, hl_group = "SnacksPickerDimmed" } }
    elseif last > first then
      if first == 0 then
        api.nvim_buf_clear_namespace(files_buf, files_ns, 0, -1)
      end
      for i = first + 1, last do
        local text, extmarks = format_item(
          picker,
          format,
          current.results[i],
          width,
          current.query_matcher,
          current.regex_matcher
        )
        lines[#lines + 1] = text
        row_extmarks[#row_extmarks + 1] = extmarks
      end
    end

    if #lines > 0 then
      vim.bo[files_buf].modifiable = true
      api.nvim_buf_set_lines(files_buf, first, -1, false, lines)
      vim.bo[files_buf].modifiable = false
      for idx, extmarks in ipairs(row_extmarks) do
        local row = first + idx - 1
        for _, extmark in ipairs(extmarks) do
          local col = extmark.col
          extmark.col = nil
          extmark.row = nil
          extmark.field = nil
          pcall(api.nvim_buf_set_extmark, files_buf, files_ns, row, col, extmark)
        end
      end
      current.rendered = total == 0 and 0 or last
      if saved_cursor then
        local max_row = math.max(1, api.nvim_buf_line_count(files_buf))
        api.nvim_win_set_cursor(panel.win.win, { math.min(saved_cursor[1], max_row), 0 })
      elseif first == 0 then
        api.nvim_win_set_cursor(panel.win.win, { 1, 0 })
      end
    end

    update_right_cursorline(picker)
    if total > (current.rendered or 0) and not current.batch_scheduled then
      current.batch_scheduled = true
      vim.defer_fn(function()
        current.batch_scheduled = false
        render(picker, current)
      end, 15)
    end
  end

  local function run_query(picker, query)
    set_query(picker, query)
    picker:find({ refresh = true })
    picker:focus("input", { show = true })
  end

  local function confirm(picker, item, action)
    if picker.closed then return end
    local in_right = api.nvim_get_current_win() == picker.preview.win.win
    if item and item.history then
      if not active(picker, item) then return end
      if not in_right then
        if state and state.item == item and state.has_extra_args then
          return run_query(picker, item.history)
        end
        return focus_files(picker)
      end
      local row = api.nvim_win_get_cursor(picker.preview.win.win)[1]
      if picker.preview.win.buf ~= files_buf or not state or state.item ~= item then return end
      if state.has_extra_args then
        return run_query(picker, item.history)
      end
      if row > (state.rendered or 0) then return end
      local target = state.results[row]
      if not target then return end
      set_query(picker, item.history)
      picker.list:set_selected({ target })
      return require("snacks.picker.actions").jump(picker, target, action or {})
    end
    local normal = require("snacks.picker.core.actions").resolve(original_confirm, picker)
    return normal.action(picker, item, vim.tbl_extend("force", normal, action or {}))
  end

  opts.actions.confirm = confirm
  opts.actions.search_mode = function(picker)
    if opts.source ~= "grep" then return end
    local next_mode = search_mode.next(picker._search_mode)
    search_mode.set(next_mode)
    apply_search_mode(picker, next_mode)
    picker.title = mode_title(picker)
    picker:update_titles()
    picker:find({ refresh = true })
  end
  opts.sort = function(a, b)
    if a.history and b.history then return a.idx < b.idx end
    return sort(a, b)
  end
  opts.finder = function(picker_opts, ctx)
    if opts.source == "grep" then
      apply_search_mode(ctx.picker, ctx.picker._search_mode or search_mode.get())
    end
    local items = {}
    if ctx.filter:is_empty() and not ctx.picker.layout:is_hidden("preview") and not ctx.picker.preview.main then
      for _, query in ipairs(history.list(opts.source, history.picker_root(ctx.picker))) do
        items[#items + 1] = { text = query, history = query }
      end
    end
    stop()
    local browsing = #items > 0
    ctx.picker.title = opts.source == "grep" and mode_title(ctx.picker)
      or (browsing and history_title or normal_title)
    if ctx.picker.layout then
      ctx.picker:update_titles()
    end
    if browsing then return items end
    restore_preview(ctx.picker)
    return find_source(picker_opts, ctx)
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
    if not active(picker, item) then restore_preview(picker) end
    if original_change then original_change(picker, item) end
  end
  opts.on_show = function(picker)
    if original_show then original_show(picker) end
    if opts.source == "grep" then require("config.multiline_grep").attach(picker) end
    if input_autocmd then return end
    input_autocmd = api.nvim_create_autocmd({ "TextChangedI", "TextChanged" }, {
      buffer = picker.input.win.buf,
      callback = function()
        if picker.closed then return end
        local buf = picker.input.win.buf
        if opts.source == "grep" and api.nvim_buf_is_valid(buf) and api.nvim_buf_line_count(buf) > 1 then
          local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
          local multiline = require("config.multiline_grep")
          local raw = table.concat(lines, "\n")
          if multiline.is_multiline(raw) then
            multiline.set(picker, raw)
            restore_preview(picker)
            return
          end
        end
        if picker.opts.multiline_query and picker.opts.live ~= false and picker.input:get() ~= (picker.opts.search or "") then
          picker.opts.multiline_query = nil
        end
        if vim.trim(picker.input:get()) == "" then return end
        restore_preview(picker)
      end,
    })
  end
  opts.on_close = function(picker)
    stop()
    restore_cursor()
    if opts.source == "grep" then require("config.multiline_grep").detach(picker) end
    if input_autocmd then
      pcall(api.nvim_del_autocmd, input_autocmd)
      input_autocmd = nil
    end
    if resize_autocmd then
      pcall(api.nvim_del_autocmd, resize_autocmd)
      resize_autocmd = nil
    end
    vim.schedule(function()
      if files_buf and api.nvim_buf_is_valid(files_buf) then
        api.nvim_buf_delete(files_buf, { force = true })
      end
    end)
    if original_close then original_close(picker) end
  end

  local function mount_files(picker)
    local panel = picker.preview
    if not saved_wo and panel.win:valid() then
      saved_wo = {}
      local win = panel.win.win
      for _, key in ipairs(list_wo_keys) do
        saved_wo[key] = vim.wo[win][key]
      end
      if saved_wo.winhighlight and not saved_wo.winhighlight:find("Normal:", 1, true) then
        saved_wo.winhighlight = (saved_wo.winhighlight ~= "" and (saved_wo.winhighlight .. ",") or "")
          .. "Normal:SnacksPickerPreview"
      end
    end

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
      local function open(action)
        if not picker.closed then confirm(picker, picker:current(), action) end
      end
      local function close()
        if not picker.closed then picker:close() end
      end
      bind("<Left>", back)
      bind("h", back)
      bind("<C-h>", back)
      bind("<BS>", back)
      bind("i", back)
      bind("/", back)
      bind("<CR>", function() open() end)
      bind("<C-s>", function() open({ cmd = "split" }) end)
      bind("<C-v>", function() open({ cmd = "vsplit" }) end)
      bind("<C-t>", function() open({ cmd = "tab" }) end)
      bind("<2-LeftMouse>", function()
        local pos = vim.fn.getmousepos()
        if not picker.closed and pos.winid == picker.preview.win.win and pos.line > 0 then
          api.nvim_set_current_win(pos.winid)
          api.nvim_win_set_cursor(pos.winid, { pos.line, 0 })
          open()
        end
      end)
      bind("<Esc>", close)
      bind("q", close)
      bind("<C-r>", function()
        if picker.closed then return end
        if opts.source == "grep" then
          picker:action("search_mode")
        else
          picker:action("picker_history")
        end
      end)
      bind("<a-h>", function()
        if not picker.closed then picker:action("toggle_hidden") end
      end)
      bind("<a-i>", function()
        if not picker.closed then picker:action("toggle_ignored") end
      end)
      bind("<a-p>", function()
        if not picker.closed then picker:action("toggle_preview") end
      end)
      bind("<a-w>", function()
        if not picker.closed then picker:action("cycle_win") end
      end)

      -- Only leave insert mode when the user actually focuses the right pane.
      -- Using BufEnter would fire during nvim_win_set_buf and kick input out of insert mode.
      api.nvim_create_autocmd("WinEnter", {
        buffer = files_buf,
        callback = function()
          if mounting or picker.closed then return end
          if api.nvim_get_current_win() ~= picker.preview.win.win then return end
          leave_insert()
          hide_right_cursor()
          update_right_cursorline(picker, true)
        end,
      })
      api.nvim_create_autocmd({ "WinLeave", "BufWinLeave", "BufHidden" }, {
        buffer = files_buf,
        callback = function()
          restore_cursor()
          if picker.closed then return end
          update_right_cursorline(picker, false)
        end,
      })
      resize_autocmd = api.nvim_create_autocmd({ "WinResized", "VimResized" }, {
        callback = function()
          if picker.closed or not state or not panel.win:valid() or panel.win.buf ~= files_buf then return end
          local width = api.nvim_win_get_width(panel.win.win)
          if width ~= last_width then
            render(picker, state, { full = true })
          end
        end,
      })
    end

    if panel.win.buf ~= files_buf then
      mounting = true
      panel.win:set_buf(files_buf)
      mounting = false
    end
    files_mounted = true
    local list_winhl = Snacks.picker.highlight.winhl("SnacksPickerList", { CursorLine = "Visual" })
      .. ",Normal:SnacksPickerList"
    panel:wo({
      cursorcolumn = false,
      cursorlineopt = "both",
      colorcolumn = "",
      fillchars = "eob: ,lastline:…",
      foldcolumn = "0",
      foldenable = false,
      foldmethod = "manual",
      linebreak = true,
      breakindent = true,
      list = false,
      listchars = "extends:…,tab:  ",
      number = false,
      relativenumber = false,
      signcolumn = "no",
      spell = false,
      winbar = "",
      statuscolumn = "",
      wrap = false,
      sidescrolloff = 0,
      conceallevel = 2,
      concealcursor = "nvc",
      winhighlight = list_winhl,
    })
    update_right_cursorline(picker)
    panel:set_title(ui.t("Matching files"))
  end

  opts.preview = function(ctx)
    local picker, item = ctx.picker, ctx.item
    if opts.source == "grep" then
      apply_search_mode(picker, picker._search_mode or search_mode.get())
    end
    if not item.history then
      restore_preview(picker)
      return preview(ctx)
    end
    if not active(picker, item) then
      restore_preview(picker)
      return
    end
    mount_files(picker)
    if state and state.item == item then return render(picker, state) end
    stop()
    local query_matcher, regex_matcher
    if picker.opts.multiline_query then
      query_matcher = Matcher.new({ frecency = false, regex = false })
      query_matcher:init(vim.trim(item.history))
    elseif picker.opts.live and picker._search_mode == "regex" then
      regex_matcher = Matcher.new({ regex = true })
      regex_matcher:init(Snacks.picker.util.parse(vim.trim(item.history)))
    else
      query_matcher = Matcher.new(vim.tbl_extend("force", opts.matcher or {}, {
        frecency = false,
        regex = picker._search_mode == "regex",
      }))
      query_matcher:init(vim.trim(item.history))
    end
    local current = {
      item = item,
      results = {},
      query_matcher = query_matcher,
      regex_matcher = regex_matcher,
    }
    state = current
    -- Live searches can pass arbitrary extra flags to fd/rg. Replay those only
    -- when explicitly selected through Enter or Ctrl+r, never on cursor movement.
    if picker.opts.live then
      local _, args = Snacks.picker.util.parse(item.history)
      if #args > 0 then
        current.has_extra_args = true
        current.message = " " .. ui.t("Query has extra options. Press Enter or Ctrl+r to run it.")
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
        search(picker, find_source, item.history, function(result)
          current.results[#current.results + 1] = result
          if pending then return end
          pending = true
          vim.defer_fn(function()
            pending = false
            render(picker, current)
          end, 30)
        end)
      end):on("error", function()
        current.message = " " .. ui.t("Search unavailable")
      end):on("done", vim.schedule_wrap(function()
        current.done = true
        if not picker.opts.live and #current.results > 1
          and picker.preview and picker.preview.win:valid()
          and api.nvim_get_current_win() ~= picker.preview.win.win
        then
          table.sort(current.results, sort)
          render(picker, current, { full = true })
        else
          render(picker, current)
        end
      end))
    end, 45)
  end

  opts.actions.toggle_preview = function(picker)
    picker:toggle("preview")
    if picker:filter():is_empty() and #history.list(opts.source, history.picker_root(picker)) > 0 then
      picker:find()
    end
  end
  opts.actions.history_files_right = function(picker, item)
    if active(picker, item) then focus_files(picker) end
  end
  opts.actions.history_files_arrow = function(picker, item)
    if not active(picker, item) then return "<Right>" end
    vim.schedule(function() focus_files(picker) end)
    return vim.fn.mode():sub(1, 1) == "i" and "<C-\\><C-n>" or ""
  end
  opts.actions.history_files_click = function(picker, item)
    if active(picker, item) then
      local pos = vim.fn.getmousepos()
      if picker.preview and picker.preview.win:valid() and pos.winid == picker.preview.win.win and pos.line > 0 then
        local target_row = pos.line
        vim.schedule(function()
          if picker.closed or not picker.preview.win:valid() then return end
          local max_row = math.max(1, api.nvim_buf_line_count(picker.preview.win.buf))
          api.nvim_win_set_cursor(picker.preview.win.win, { math.min(target_row, max_row), 0 })
          focus_files(picker)
        end)
        return vim.fn.mode():sub(1, 1) == "i" and "<C-\\><C-n>" or ""
      end
      if picker.list and picker.list.win:valid() and pos.winid == picker.list.win.win and pos.line > 0 then
        local target_row = pos.line
        vim.schedule(function()
          if picker.closed or not picker.list.win:valid() then return end
          local idx = picker.list:row2idx(target_row)
          picker.list:move(idx, true, true)
        end)
        return ""
      end
    end
    return "<LeftMouse>"
  end
  for _, name in ipairs({ "input", "list" }) do
    local mode = name == "input" and { "i", "n" } or "n"
    local keys = opts.win[name].keys
    keys["<Right>"] = { "history_files_arrow", mode = mode, expr = true, desc = ui.t("Focus history results") }
    keys["<C-L>"] = { "history_files_right", mode = mode, desc = ui.t("Focus history results") }
    if opts.source == "grep" then
      keys["<C-r>"] = { "search_mode", mode = mode, desc = ui.t("Cycle search mode") }
      keys["<C-R>"] = { "search_mode", mode = mode, desc = ui.t("Cycle search mode") }
    end
  end
  opts.win.input.keys["<LeftMouse>"] = { "history_files_click", mode = "i", expr = true, desc = "Select history or result" }
  if opts.source == "grep" then
    opts.win.preview.keys["<C-r>"] = { "search_mode", desc = ui.t("Cycle search mode") }
    opts.win.preview.keys["<C-R>"] = { "search_mode", desc = ui.t("Cycle search mode") }
  end
end

return M
