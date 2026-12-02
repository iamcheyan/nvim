local M = {}
local api = vim.api
local method = "textDocument/definition"
local timeout_ms = 750
local generation = 0

local function position(location, encoding)
  if type(location) ~= "table" then
    return
  end
  local uri = location.targetUri or location.uri
  local range = location.targetSelectionRange or location.range
  if type(uri) ~= "string" or not vim.startswith(uri, "file:///") or type(range) ~= "table" then
    return
  end
  local start = range.start
  if type(start) ~= "table" then
    return
  end
  local line, col = start.line, start.character
  if type(line) ~= "number" or line < 0 or line % 1 ~= 0 then
    return
  end
  if type(col) ~= "number" or col < 0 or col % 1 ~= 0 then
    return
  end
  local path = vim.uri_to_fname(uri)
  if path:find("\0", 1, true) then
    return
  end
  local buf = vim.fn.bufnr(path)
  -- bufnr() may return a partial name match; only reuse the exact file buffer.
  if buf < 0 or not api.nvim_buf_is_loaded(buf) or api.nvim_buf_get_name(buf) ~= path or vim.bo[buf].buftype ~= "" then
    buf = nil
  end
  local stat = vim.uv.fs_stat(path)
  if (stat and stat.type ~= "file") or (not buf and (not stat or vim.fn.filereadable(path) ~= 1)) then
    return
  end
  return { buf = buf, path = path, row = line + 1, col = col, encoding = encoding }
end

local function same_position(a, b)
  if a.path ~= b.path or a.row ~= b.row then
    return false
  end
  if a.encoding == b.encoding then
    return a.col == b.col
  end

  -- Compare byte offsets, but leave the result in its original LSP encoding.
  local lines
  if a.buf then
    lines = api.nvim_buf_get_lines(a.buf, a.row - 1, a.row, false)
  else
    local ok, contents = pcall(vim.fn.readfile, a.path, "", a.row)
    if ok then
      lines = { contents[a.row] }
    end
  end
  local line = lines and lines[1]
  if not line then
    return false
  end
  local ok_a, byte_a = pcall(vim.str_byteindex, line, a.encoding, a.col, true)
  local ok_b, byte_b = pcall(vim.str_byteindex, line, b.encoding, b.col, true)
  return ok_a and ok_b and byte_a == byte_b
end

local function collect(replies)
  local unique
  for _, reply in ipairs(replies) do
    local locations = vim.islist(reply.result) and reply.result or { reply.result }
    for _, location in ipairs(locations) do
      local def = position(location, reply.encoding)
      if def then
        if unique and not same_position(unique, def) then
          return
        end
        unique = unique or def
      end
    end
  end
  return unique
end

---Return false for immediate fallback when no request starts. Otherwise deliver
---one result (or nil for fallback) unless the lookup has gone stale.
---Rows are 1-based; columns are 0-based in the returned LSP encoding.
function M.lookup(callback)
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local cursor, tick = api.nvim_win_get_cursor(win), api.nvim_buf_get_changedtick(buf)
  generation = generation + 1
  local lookup_id = generation
  local function still_here()
    return lookup_id == generation
      and api.nvim_get_current_win() == win
      and api.nvim_get_current_buf() == buf
      and api.nvim_buf_get_changedtick(buf) == tick
      and vim.deep_equal(api.nvim_win_get_cursor(win), cursor)
  end

  local pending, replies = 0, {}
  local timer, finished
  local function finish()
    if finished then
      return
    end
    finished = true
    if timer and not timer:is_closing() then
      timer:close()
    end
    if still_here() then
      callback(pending == 0 and collect(replies) or nil)
    end
  end

  for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf, method = method })) do
    local encoding = client.offset_encoding or "utf-16"
    local params = vim.lsp.util.make_position_params(win, encoding)
    local started
    started = client:request(method, params, function(err, result)
      vim.schedule(function()
        if not started or finished then
          return
        end
        started = false
        if not err and type(result) == "table" then
          replies[#replies + 1] = { result = result, encoding = encoding }
        end
        pending = pending - 1
        if pending == 0 then
          finish()
        end
      end)
    end, buf)
    if started then
      pending = pending + 1
    end
  end
  if pending == 0 then
    return false
  end
  -- Missing replies cannot establish uniqueness; don't leave fallback hanging.
  timer = vim.defer_fn(finish, timeout_ms)
  return true
end

return M
