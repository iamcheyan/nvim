-- From the checkout, add its Lua code and your installed parsers to 'runtimepath':
-- nvim --clean --headless -i NONE --cmd 'set rtp+=.,$HOME/.local/share/nvim/site' -l tests/reference_symbols_spec.lua
local api = vim.api
local symbols = require("config.reference_symbols")

local function buffer(ft, source, lang)
  assert(vim.treesitter.language.add(lang or ft))
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].filetype = ft
  api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(source, "\n", { plain = true }))
  return buf
end

local function eq(actual, expected, label)
  assert(
    vim.deep_equal(actual, expected),
    label .. ": expected " .. vim.inspect(expected) .. ", got " .. vim.inspect(actual)
  )
end

local function symbol(buf, row, col, lang, start_row, name, signature, header_end_row, anchor_col)
  local result = assert(symbols.at(buf, row, col), "expected a symbol")
  eq({
    start_row = result.start_row,
    name = result.name,
    signature = result.signature,
    lang = result.lang,
  }, {
    start_row = start_row,
    name = name,
    signature = signature,
    lang = lang,
  }, lang .. " symbol at row " .. row .. " col " .. col)
  if header_end_row then
    eq(result.header_end_row, header_end_row, name .. " header end row")
  end
  if anchor_col then
    eq(result.anchor_col, anchor_col, name .. " anchor column")
  end
end

local py = buffer(
  "python",
  [[
# def fake(): pass
class Example:
    @decorate
    @config(enabled=True)
    async def work(self,
                   value: int) -> int:
        def inner(n):
            return n + 1
        return inner(value)
]]
)
symbol(py, 8, 0, "python", 7, "inner", "def inner(n):")
symbol(py, 9, 4, "python", 3, "Example.work", "async def work(self, value: int) -> int:", 6, 4)
symbol(py, 3, 5, "python", 3, "Example.work", "async def work(self, value: int) -> int:")
eq(symbols.at(py, 1, 5), nil, "comment is not a declaration")
eq(symbols.at(py, 2, 0), nil, "class is not a function")
api.nvim_buf_set_text(py, 6, 12, 6, 17, { "updated" })
symbol(py, 8, 12, "python", 7, "updated", "def updated(n):")
api.nvim_buf_delete(py, { force = true })
local js = buffer(
  "javascript",
  [[
export const build = async (
  count,
  options = {},
) => {
  const helper = function (n) { return n; };
  return helper(count);
};
export default function (x) { return x; }
map(items, function transform(x) { return x; });
]]
)
symbol(js, 1, 0, "javascript", 1, "build", "export const build = async ( count, options = {}, ) =>", 4, 0)
symbol(js, 5, 8, "javascript", 5, "helper", "const helper = function (n)")
symbol(js, 6, 2, "javascript", 1, "build", "export const build = async ( count, options = {}, ) =>")
symbol(js, 8, 32, "javascript", 8, "default", "export default function (x)")
symbol(js, 9, 35, "javascript", 9, "transform", "function transform(x)", 9, 11)
api.nvim_buf_delete(js, { force = true })

local typescript = buffer(
  "typescript",
  [[
class Example {
  @decorate
  @log()
  public async work(
    value: number,
  ): Promise<number> { return value; }
  @decorate
  other = (x: number): number => x;
}
]]
)
local method = "public async work( value: number, ): Promise<number>"
symbol(typescript, 2, 3, "typescript", 2, "Example.work", method)
symbol(typescript, 6, 23, "typescript", 2, "Example.work", method)
symbol(typescript, 8, 32, "typescript", 7, "Example.other", "other = (x: number): number =>")
api.nvim_buf_delete(typescript, { force = true })

local tsx = buffer(
  "typescriptreact",
  [[
export const Component = (name: string) => <span>{name}</span>;
]],
  "tsx"
)
symbol(tsx, 1, 48, "tsx", 1, "Component", "export const Component = (name: string) =>")
api.nvim_buf_delete(tsx, { force = true })

local lua = buffer(
  "lua",
  [[
local function outer()
  local helper =
    function(x,
             y) return x + y end
  return helper(1, 2)
end
function M.sub:work(x)
  return x
end
]]
)
symbol(lua, 2, 2, "lua", 2, "helper", "local helper = function(x, y)")
symbol(lua, 4, 19, "lua", 2, "helper", "local helper = function(x, y)")
symbol(lua, 6, 0, "lua", 1, "outer", "local function outer()")
symbol(lua, 8, 2, "lua", 7, "M.sub:work", "function M.sub:work(x)")
api.nvim_buf_delete(lua, { force = true })

local lambda = buffer(
  "python",
  [[
identity = (lambda x: x)
]]
)
symbol(lambda, 1, 21, "python", 1, "identity", "identity = (lambda x:")
api.nvim_buf_delete(lambda, { force = true })

local function call(buf, row, snippet, expected, offset)
  local line = api.nvim_buf_get_lines(buf, row - 1, row, false)[1]
  local col = assert(line:find(snippet, 1, true), snippet) - 1 + (offset or 0)
  eq(symbols.call_at(buf, row, col), expected, "call at " .. snippet .. " (row " .. row .. ", byte " .. col .. ")")
end

local py_calls = buffer(
  "python",
  [[
def run(arg):
    return  obj.method(other(arg))
label = "é"; écho(label)
access = obj.method
]]
)
call(py_calls, 1, "run", false)
call(py_calls, 2, "obj", false)
call(py_calls, 2, ".", false)
call(py_calls, 2, "method", true)
call(py_calls, 2, "(", false)
call(py_calls, 2, "other", true)
call(py_calls, 2, "arg", false)
call(py_calls, 3, "écho", true, 2)
call(py_calls, 4, "method", false)
call(py_calls, 2, "  obj", false)
call(py_calls, 3, "label)", false, 6) -- EOL
api.nvim_buf_set_text(py_calls, 3, 19, 3, 19, { "()" })
call(py_calls, 4, "method", true)
api.nvim_buf_delete(py_calls, { force = true })

local scratch = api.nvim_create_buf(false, true)
api.nvim_buf_set_lines(scratch, 0, -1, false, {
  "class Example:",
  "    def run(self):",
  "",
  "        count = 1",
  "",
  "        return count",
  "",
})
for _, pos in ipairs({ { 3, 0 }, { 5, 0 }, { 6, 20 } }) do
  eq(symbols.at(scratch, pos[1], pos[2], "python"), {
    start_row = 2,
    anchor_col = 4,
    header_end_row = 2,
    name = "Example.run",
    name_range = { 1, 8, 1, 11 },
    signature = "def run(self):",
    lang = "python",
  }, "Python scratch override and scope on row " .. pos[1])
end
eq(symbols.at(scratch, 7, 0, "python"), nil, "trailing blank line is not in the Python body")
eq(vim.bo[scratch].filetype, "", "scratch lookup does not set filetype")
api.nvim_buf_set_lines(scratch, 6, -1, false, {})
eq(symbols.at(scratch, 6, 19, "python").name, "Example.run", "method scope on the final byte of the buffer")
api.nvim_buf_set_text(scratch, 5, 20, 5, 20, { "   " })
eq(symbols.at(scratch, 6, 23, "python").name, "Example.run", "scope at EOF after trailing spaces")
api.nvim_buf_delete(scratch, { force = true })

local lua_calls = buffer(
  "lua",
  [[
local a, b = 1, function(p) end
return obj:method(arg), (b)(a), lookup[key](arg)
]]
)
symbol(lua_calls, 1, 26, "lua", 1, "b", "local a, b = 1, function(p)")
call(lua_calls, 2, "method", true)
call(lua_calls, 2, "obj", false)
call(lua_calls, 2, "arg", false)
call(lua_calls, 2, "(b)", true, 1)
call(lua_calls, 2, "key", false)
api.nvim_buf_delete(lua_calls, { force = true })

local ts_calls = buffer(
  "typescript",
  [[
const value = 42, callback = (x: number) => x;
svc?.method<Count>(arg);
new library.Widget(arg);
factory(arg).run(arg);
]]
)
eq(symbols.at(ts_calls, 1, 14), nil, "unrelated declarator is not a function")
call(ts_calls, 2, "method", true)
call(ts_calls, 2, "Count", false)
call(ts_calls, 3, "Widget", true)
call(ts_calls, 3, "library", false)
call(ts_calls, 4, "factory", true)
call(ts_calls, 4, "run", true)
call(ts_calls, 4, "arg", false)
api.nvim_buf_delete(ts_calls, { force = true })

local unsupported = buffer("vim", "call example()")
eq(symbols.call_at(unsupported, 1, 5), nil, "installed but unsupported parser")
eq(symbols.at(unsupported, 1, 5), nil, "unsupported language has no declaration")
api.nvim_buf_delete(unsupported, { force = true })

local go = buffer(
  "go",
  [[
package example

func (s *Service) Run(
    count int,
) (int, error) {
    return s.Work(count)
}
]]
)
symbol(go, 6, 0, "go", 3, "Run", "func (s *Service) Run( count int, ) (int, error)")
call(go, 6, "Work", true)
call(go, 6, "s.Work", false)
call(go, 6, "count", false)
api.nvim_buf_delete(go, { force = true })

local java = buffer(
  "java",
  [[
class Example {
    @Visible
    public Example(int value) {}
    @Override
    public String toString() {
        return this.show(new app.Box<Integer>());
    }
    public abstract String name() throws Failure;
}
]]
)
symbol(java, 2, 4, "java", 2, "Example.Example", "public Example(int value)")
symbol(java, 6, 12, "java", 4, "Example.toString", "public String toString()")
symbol(java, 8, 28, "java", 8, "Example.name", "public abstract String name() throws Failure")
call(java, 6, "this", false)
call(java, 6, "show", true)
call(java, 6, "Box", true)
call(java, 6, "Integer", false)
api.nvim_buf_delete(java, { force = true })

-- Rust isn't in the config's automatic parser install list.
if vim.treesitter.language.add("rust") then
  local rust = buffer(
    "rust",
    [[
#[inline]
pub fn run<T>(value: T) {
    worker.do_it::<T>(value);
    crate::next(value);
}
]]
  )
  symbol(rust, 1, 0, "rust", 1, "run", "pub fn run<T>(value: T)")
  symbol(rust, 5, 0, "rust", 1, "run", "pub fn run<T>(value: T)")
  call(rust, 3, "do_it", true)
  call(rust, 3, "T", false)
  call(rust, 4, "crate", false)
  call(rust, 4, "next", true)
  api.nvim_buf_delete(rust, { force = true })
else
  print("reference_symbols_spec: Rust parser not installed; skipping Rust cases")
end

print("reference_symbols_spec: OK")
