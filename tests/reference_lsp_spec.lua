-- Run from the checkout: nvim --headless -u NONE -i NONE -l tests/reference_lsp_spec.lua
vim.opt.runtimepath:prepend(vim.uv.cwd())
local api = vim.api
local method = "textDocument/definition"
local root = vim.fn.tempname()
local source = root .. "/call.py"
local target = root .. "/a definition.py"
local calls = {}
local lookup, origin

local function server(encoding)
  local requests = {}
  return {
    offset_encoding = encoding,
    requests = requests,
    request = function(_, requested_method, params, reply, bufnr)
      assert(requested_method == method and bufnr == origin)
      requests[#requests + 1] = { params = params, reply = reply }
      return true, #requests
    end,
  }
end

local function use_clients(...)
  local clients = { ... }
  calls = {}
  vim.lsp.get_clients = function(filter)
    assert(filter.method == method and filter.bufnr == origin)
    return clients
  end
end

local function record(result)
  calls[#calls + 1] = result or false
end

local function location(path, line, col)
  local pos = { line = line, character = col }
  return { uri = vim.uri_from_fname(path), range = { start = pos, ["end"] = pos } }
end

local function result()
  assert(
    vim.wait(300, function()
      return #calls > 0
    end),
    "lookup did not complete"
  )
  assert(#calls == 1, "lookup must complete only once")
  return calls[1]
end

local real_get_clients = vim.lsp.get_clients
local ok, err = xpcall(function()
  local loaded, module = pcall(require, "config.reference_lsp")
  assert(loaded and type(module.lookup) == "function", "missing REF definition lookup")
  lookup = module.lookup
  vim.fn.mkdir(root, "p")
  vim.fn.writefile({ "# call site", "😀callee()" }, source)
  vim.fn.writefile({ "# definition", "def callee(): pass" }, target)
  vim.cmd.edit(vim.fn.fnameescape(source))
  origin = api.nvim_get_current_buf()
  api.nvim_win_set_cursor(0, { 2, 4 })

  local utf16 = server("utf-16")
  use_clients(utf16)
  assert(lookup(record) == true and #calls == 0, "lookup must start asynchronously")
  local request = assert(utf16.requests[1])
  assert(request.params.textDocument.uri == vim.uri_from_fname(source))
  assert(vim.deep_equal(request.params.position, { line = 1, character = 2 }))
  request.reply(nil, location(target, 1, 4))
  assert(vim.deep_equal(result(), { path = target, row = 2, col = 4, encoding = "utf-16" }))
  assert(vim.fn.bufexists(target) == 0, "lookup must not create a buffer for the target")
  assert(api.nvim_get_current_buf() == origin and vim.deep_equal(api.nvim_win_get_cursor(0), { 2, 4 }))

  -- LocationLink points at the symbol selection, not the enclosing declaration range.
  local loaded_target = vim.fn.bufadd(target)
  vim.fn.bufload(loaded_target)
  use_clients(utf16)
  assert(lookup(record) == true)
  local link = {
    targetUri = vim.uri_from_fname(target),
    targetRange = { start = { line = 0, character = 0 } },
    targetSelectionRange = { start = { line = 1, character = 4 } },
  }
  utf16.requests[2].reply(nil, { link })
  assert(vim.deep_equal(result(), { buf = loaded_target, path = target, row = 2, col = 4, encoding = "utf-16" }))

  use_clients(utf16)
  assert(lookup(record))
  utf16.requests[3].reply(nil, { location(target, 0, 0), location(target, 1, 4) })
  assert(result() == false, "distinct positions in a response must fall back")

  local utf8, other = server("utf-8"), server("utf-16")
  use_clients(utf8, other)
  assert(lookup(record))
  assert(other.requests[1], "all definition providers must be queried")
  assert(utf8.requests[1].params.position.character == 4)
  utf8.requests[1].reply(nil, location(target, 0, 0))
  vim.wait(20, function()
    return #calls > 0
  end)
  assert(#calls == 0, "the first client must not win before the others reply")
  other.requests[1].reply(nil, location(target, 1, 4))
  assert(result() == false, "conflicting clients must fall back")

  local unicode_target = root .. "/unicode.py"
  vim.fn.writefile({ "😀callee" }, unicode_target)
  local function compare(first_col, second_col)
    local first, second = server("utf-8"), server("utf-16")
    use_clients(first, second)
    assert(lookup(record))
    first.requests[1].reply(nil, location(unicode_target, 0, first_col))
    second.requests[1].reply(nil, location(unicode_target, 0, second_col))
    return result()
  end
  local duplicate = assert(compare(4, 2), "equivalent positions in different encodings must deduplicate")
  assert(duplicate.path == unicode_target and duplicate.row == 1)
  assert(
    (duplicate.encoding == "utf-8" and duplicate.col == 4) or (duplicate.encoding == "utf-16" and duplicate.col == 2)
  )
  assert(compare(4, 4) == false, "equal offsets in different encodings can denote different positions")
  assert(vim.fn.bufexists(unicode_target) == 0, "comparing columns must not create a target buffer")

  local function discard_after(change, label)
    local client = server("utf-16")
    use_clients(client)
    assert(lookup(record))
    client.requests[1].reply(nil, location(target, 1, 4))
    change()
    assert(not vim.wait(30, function()
      return #calls > 0
    end), "stale lookup ran after " .. label)
  end
  discard_after(function()
    api.nvim_win_set_cursor(0, { 2, 5 })
  end, "cursor movement")
  api.nvim_win_set_cursor(0, { 2, 4 })
  discard_after(function()
    api.nvim_win_set_buf(0, loaded_target)
  end, "a buffer switch")
  api.nvim_win_set_buf(0, origin)
  api.nvim_win_set_cursor(0, { 2, 4 })
  local origin_win = api.nvim_get_current_win()
  discard_after(function()
    vim.cmd.split()
  end, "a window switch to the same buffer")
  api.nvim_win_close(0, false)
  assert(api.nvim_get_current_win() == origin_win)
  discard_after(function()
    api.nvim_buf_set_lines(origin, 0, 1, false, { "# edited call site" })
  end, "an edit")

  local client = server("utf-16")
  use_clients(client)
  assert(lookup(record))
  assert(lookup(record))
  client.requests[2].reply(nil, location(target, 1, 4))
  assert(result().row == 2)
  client.requests[1].reply(nil, location(target, 0, 0))
  assert(not vim.wait(30, function()
    return #calls > 1
  end), "an older lookup must not override a newer one")

  use_clients()
  assert(lookup(record) == false, "without a provider the caller must fall back immediately")
  local stopped = server("utf-16")
  stopped.request = function()
    return false
  end
  use_clients(stopped)
  assert(lookup(record) == false and #calls == 0, "a rejected request must not own fallback")

  local function miss(reply_error, reply_result)
    local provider = server("utf-16")
    use_clients(stopped, provider)
    assert(lookup(record))
    provider.requests[1].reply(reply_error, reply_result)
    assert(result() == false, "an unusable reply must fall back even when another client rejected the request")
  end
  miss({ code = -32603, message = "synthetic error" }, location(target, 1, 4))
  miss(nil, nil)
  miss(nil, {})
  miss(nil, { uri = "untitled:///virtual.py", range = { start = { line = 0, character = 0 } } })
  miss(nil, location(root .. "/missing.py", 0, 0))
  miss(nil, location(root, 0, 0))
  miss(nil, location(root .. "/a definition", 0, 0)) -- must not match the loaded target by prefix
  miss(nil, { {}, location(target, -1, 0), location(target, 0, -1) })

  local in_process = server("utf-16")
  in_process.request = function(_, _, _, reply)
    reply(nil, location(target, 1, 4))
    return true, 1
  end
  use_clients(in_process)
  assert(lookup(record) and #calls == 0, "an in-process reply must still complete asynchronously")
  assert(result().row == 2)

  local fast, silent = server("utf-16"), server("utf-16")
  use_clients(fast, silent)
  assert(lookup(record))
  fast.requests[1].reply(nil, location(target, 1, 4))
  assert(
    vim.wait(1500, function()
      return #calls > 0
    end),
    "an unresponsive client must not prevent fallback"
  )
  assert(result() == false, "a partial reply cannot establish uniqueness")
  silent.requests[1].reply(nil, location(target, 1, 4))
  assert(not vim.wait(30, function()
    return #calls > 1
  end), "a late reply must not repeat completion")
end, debug.traceback)
vim.lsp.get_clients = real_get_clients
vim.fn.delete(root, "rf")
assert(ok, err)
print("reference_lsp_spec: OK")
