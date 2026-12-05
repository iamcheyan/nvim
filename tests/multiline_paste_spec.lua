-- Run from the checkout:
-- nvim --headless -u init.lua -c "lua dofile('tests/multiline_paste_spec.lua')"
local api = vim.api
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h:h")
vim.opt.runtimepath:prepend(root)
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path

local dir = vim.fn.tempname() .. "/multiline_paste"
vim.fn.mkdir(dir .. "/.git", "p")
vim.fn.writefile({
  "alpha one",
  "beta two",
  "unrelated",
  "  local x = fn(a[1] + $b) -- #中文",
  "    return { [k] = v^2 }",
}, dir .. "/sample.txt")
local crlf_path = dir .. "/crlf.txt"
do
  local f = assert(io.open(crlf_path, "wb"))
  f:write("alpha one\r\nbeta two\r\n")
  f:close()
end
vim.cmd("cd " .. vim.fn.fnameescape(dir))

local ok, err = xpcall(function()
  local original_paste = vim.paste
  local picker = Snacks.picker.grep({ cwd = dir })
  assert(vim.wait(2000, function() return picker.input.win:valid() end), "grep input must open")

  -- Picker on_show must remain hooked so Hidden/Ignored flags stay visible.
  assert(picker._flags_title_hooked == true, "picker_history_pane must preserve snacks on_show")

  -- 1. Non-streaming vim.paste (phase = -1)
  assert(vim.paste({ "alpha one", "beta two" }, -1), "multi-line paste must be consumed by the picker")
  assert(vim.wait(2000, function() return picker.opts.multiline_query == "alpha one\nbeta two" end),
    "multi-line paste must switch to multiline search")
  assert(vim.wait(1000, function() return picker.input:get() == "alpha one beta two" end),
    "the prompt must show a single-line display query")
  assert(vim.wait(2500, function()
    local files = {}
    for i = 1, picker.list:count() do
      local item = picker.list:get(i)
      if item and item.file then files[item.file] = item end
    end
    local lf_item = files["sample.txt"]
    local crlf_item = files["crlf.txt"]
    return lf_item ~= nil and crlf_item ~= nil
      and lf_item.pos ~= nil and lf_item.pos[1] == 1
      and lf_item.end_pos ~= nil and lf_item.end_pos[1] == 2
  end), "multiline paste must match both LF and CRLF files with multiline end_pos")

  -- 2. Streamed terminal bracketed paste (phase = 1, 2, 3) with indentation, regex chars, and UTF-8.
  assert(vim.paste({ "  local x = fn(a[1]" }, 1), "phase 1 must be buffered")
  assert(vim.paste({ " + $b) -- #中文", "    return " }, 2), "phase 2 must continue stream")
  assert(vim.paste({ "{ [k] = v^2 }" }, 3), "phase 3 must commit multiline search")
  assert(vim.wait(2000, function()
    return picker.opts.multiline_query == "  local x = fn(a[1] + $b) -- #中文\n    return { [k] = v^2 }"
  end), "streamed terminal paste must preserve exact indentation and special chars")
  assert(vim.wait(2500, function()
    local item = picker.list:get(1)
    return item ~= nil and item.file == "sample.txt" and item.pos[1] == 4 and item.end_pos and item.end_pos[1] == 5
  end), "streamed terminal paste must match indented code with regex metacharacters and UTF-8")

  -- 3. Editing the prompt returns to ordinary single-line search.
  api.nvim_buf_set_lines(picker.input.win.buf, 0, -1, false, { "alpha" })
  api.nvim_exec_autocmds("TextChangedI", { buffer = picker.input.win.buf })
  assert(vim.wait(1500, function() return picker.opts.multiline_query == nil end),
    "typing must leave multiline paste mode")

  -- 4. Insert <C-v> with multiline clipboard text must trigger multiline search without re-indenting.
  vim.fn.setreg('"', "  local x = fn(a[1] + $b) -- #中文\n    return { [k] = v^2 }\n")
  vim.fn.setreg("+", "  local x = fn(a[1] + $b) -- #中文\n    return { [k] = v^2 }\n")
  local cv_map = vim.fn.maparg("<C-v>", "i", false, true)
  assert(cv_map and cv_map.buffer == 1 and cv_map.callback,
    "grep input buffer must bind buffer-local <C-v>")
  cv_map.callback()
  assert(vim.wait(2000, function()
    return picker.opts.multiline_query == "  local x = fn(a[1] + $b) -- #中文\n    return { [k] = v^2 }"
  end), "Insert <C-v> must trigger multiline grep with exact indentation")

  -- 5. Fallback: multi-line insertion directly into the input buffer (e.g. <C-r>+) triggers multiline grep.
  api.nvim_buf_set_lines(picker.input.win.buf, 0, -1, false, { "alpha one", "beta two" })
  api.nvim_exec_autocmds("TextChangedI", { buffer = picker.input.win.buf })
  assert(vim.wait(2000, function() return picker.opts.multiline_query == "alpha one\nbeta two" end),
    "multi-line buffer insertion must trigger multiline grep before Snacks flattens it")

  picker:close()
  assert(vim.wait(500, function() return vim.paste == original_paste end),
    "closing the picker must restore the original vim.paste")

  -- 6. A single-line paste (even with trailing newline from yy) keeps normal single-line grep.
  local single = Snacks.picker.grep({ cwd = dir })
  assert(vim.wait(2000, function() return single.input.win:valid() end))
  vim.paste({ "unrelated", "" }, -1)
  assert(vim.wait(1000, function() return single.opts.multiline_query == nil end),
    "single-line paste with trailing newline must not enable multiline search")
  assert(vim.wait(1000, function() return single.input:get() == "unrelated" end),
    "single-line paste with trailing newline must keep the text on one line")
  single:close()
end, debug.traceback)
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd("cquit")
end
print("multiline_paste_spec: OK")
vim.cmd("qa!")
