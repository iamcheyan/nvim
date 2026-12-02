local M = {}
local api = vim.api
local ts = vim.treesitter

-- Supported parser languages: Python, Lua, JavaScript, TypeScript/TSX, Go,
-- Rust and Java. No highlight/textobject query or highlighting is required.
local ecma = {
  functions = {
    function_declaration = true,
    generator_function_declaration = true,
    function_expression = true,
    generator_function = true,
    arrow_function = true,
    method_definition = true,
  },
  calls = { call_expression = "function", new_expression = "constructor" },
}
local languages = {
  python = { functions = { function_definition = true, lambda = true }, calls = { call = "function" } },
  lua = {
    functions = { function_declaration = true, function_definition = true },
    calls = { function_call = "name" },
  },
  javascript = ecma,
  typescript = ecma,
  tsx = ecma,
  go = {
    functions = { function_declaration = true, method_declaration = true },
    calls = { call_expression = "function" },
  },
  rust = { functions = { function_item = true }, calls = { call_expression = "function" } },
  java = {
    functions = { method_declaration = true, constructor_declaration = true, compact_constructor_declaration = true },
    calls = { method_invocation = "name", object_creation_expression = "type" },
  },
}
local aliases = { javascriptreact = "javascript", typescriptreact = "tsx" }

local function field(node, name)
  return node:field(name)[1]
end

local function syntax_at(buf, row, col, scope, ft)
  if not api.nvim_buf_is_loaded(buf) then
    return
  end
  ft = ft or vim.bo[buf].filetype
  local lang = aliases[ft] or ts.language.get_lang(ft)
  local grammar = languages[lang]
  if not grammar then
    return
  end
  local ok, parser = pcall(ts.get_parser, buf, lang)
  if not ok or not parser then
    return
  end
  local parsed, trees = pcall(parser.parse, parser)
  if not parsed or not trees or not trees[1] then
    return
  end

  local line = row > 0 and api.nvim_buf_get_lines(buf, row - 1, row, false)[1]
  if not line or col < 0 or col > #line then
    return grammar, lang
  end
  local last = #line
  if scope then
    local first = line:find("%S")
    -- Whitespace at either edge of a code line belongs to that line's scope.
    -- Leave blank lines at column zero so the tree can resolve their scope.
    col = first and math.min(math.max(col, first - 1), line:find("%s*$") - 2) or 0
  elseif col == last then
    return grammar, lang
  end
  local root = trees[1]:root()
  return grammar, lang, root:descendant_for_range(row - 1, col, row - 1, math.min(col + 1, last))
end

local function header_end(fn)
  local body = field(fn, "body")
  if body then
    -- The signature ends at the last syntax token before the body, not at an
    -- intervening comment or the start of the first body statement.
    local last = body:prev_sibling()
    while last and last:extra() do
      last = last:prev_sibling()
    end
    if last then
      return last:end_()
    end
  end
  -- Lua's empty functions and bodyless Java methods have a closing token
  -- but no body node. Keep the header, including any Java throws clause.
  local last = fn:child(fn:child_count() - 1)
  if last and (last:type() == "end" or last:type() == ";") then
    last = last:prev_sibling()
  end
  while last and last:extra() do
    last = last:prev_sibling()
  end
  return (last or fn):end_()
end

local bindings = {
  assignment = { "left", "right" }, -- Python lambda
  assignment_expression = { "left", "right" }, -- JS/TS
  variable_declarator = { "name", "value" },
  public_field_definition = { "name", "value" },
  field_definition = { "property", "value" },
  pair = { "key", "value" },
  field = { "name", "value" }, -- Lua table
}
local expression_wrappers = { parenthesized_expression = true, as_expression = true, satisfies_expression = true }
local declaration_wrappers = { lexical_declaration = true, variable_declaration = true, expression_statement = true }
local sibling_prefixes = { decorator = true, attribute_item = true }
local annotations = { annotation = true, marker_annotation = true }

local function children(node)
  local result = {}
  for child in node:iter_children() do
    if child:named() and not child:extra() then
      result[#result + 1] = child
    end
  end
  return result
end

local function sibling(node, step)
  repeat
    node = step(node)
  until not node or not node:extra()
  return node
end

local function first_child(node)
  for child in node:iter_children() do
    if child:named() and not child:extra() then
      return child
    end
  end
end

local function binding(node, value)
  local entry = bindings[node:type()]
  if entry then
    if field(node, entry[2]) == value then
      return field(node, entry[1])
    end
  elseif node:type() == "expression_list" then
    local assignment = node:parent()
    if assignment and assignment:type() == "assignment_statement" then -- Lua
      local vars = assignment:named_child(0)
      for i, expression in ipairs(children(node)) do
        if expression == value then
          return vars:field("name")[i], assignment
        end
      end
    end
  end
end

-- A wrapper may own a declaration, but never search through arbitrary
-- expressions, blocks or argument lists for functions.
local function wrapped_function(node, grammar, from)
  if grammar.functions[node:type()] then
    return node
  end
  local kind = node:type()
  local entry = bindings[kind]
  local candidates
  if entry then
    candidates = { field(node, entry[2]) }
  elseif kind == "export_statement" then
    local value = field(node, "declaration") or field(node, "value")
    if value ~= from then
      candidates = { value }
    end
  elseif kind == "decorated_definition" then
    candidates = { field(node, "definition") }
  elseif sibling_prefixes[kind] then
    local target = sibling(node, node.next_named_sibling)
    while target and sibling_prefixes[target:type()] do
      target = sibling(target, target.next_named_sibling)
    end
    candidates = { target }
  elseif expression_wrappers[kind] then
    candidates = { first_child(node) }
  elseif kind == "assignment_statement" then
    local values = node:named_child(1)
    candidates = values and children(values)
  elseif declaration_wrappers[kind] and not (from and from:type() == "variable_declarator") then
    candidates = children(node)
  end
  for _, child in ipairs(candidates or {}) do
    local fn = wrapped_function(child, grammar)
    if fn then
      return fn
    end
  end
end

local function describe(buf, fn, lang, grammar)
  local name = field(fn, "name")
  local anchor, header = fn, fn
  local value = fn
  local parent = value:parent()
  while parent and expression_wrappers[parent:type()] and first_child(parent) == value do
    value, parent = parent, parent:parent()
  end
  if parent then
    local bound, owner = binding(parent, value)
    if bound then
      name, anchor = bound, owner or parent
      header = anchor
      parent = anchor:parent()
    end
  end
  while parent do
    local kind = parent:type()
    if kind == "decorated_definition" and field(parent, "definition") == anchor then
      anchor = parent
    elseif kind == "export_statement" then
      if header == anchor then
        header = parent
      end
      anchor = parent
      name = name or "default"
    elseif declaration_wrappers[kind] then
      if not sibling(anchor, anchor.prev_named_sibling) then
        header = parent
      end
      anchor = parent
    else
      break
    end
    parent = parent:parent()
  end
  -- TS method decorators and Rust attributes are siblings; JS decorators
  -- and TS field decorators can be children. They affect insertion only.
  local prev = sibling(anchor, anchor.prev_named_sibling)
  while prev and sibling_prefixes[prev:type()] do
    anchor, prev = prev, sibling(prev, prev.prev_named_sibling)
  end
  local first = header:child(0)
  while first and (first:type() == "decorator" or first:extra()) do
    first = first:next_sibling()
  end
  if lang == "java" and first and first:type() == "modifiers" then
    local modifier = first:child(0)
    while modifier and (annotations[modifier:type()] or modifier:extra()) do
      modifier = modifier:next_sibling()
    end
    first = modifier or sibling(first, first.next_sibling)
  end
  header = first or header
  if not name or (type(name) ~= "string" and name:missing()) then
    return
  end
  local sr, sc = header:start()
  local er, ec = header_end(fn)
  local text = table.concat(api.nvim_buf_get_text(buf, sr, sc, er, ec, {}), "\n")
  local ar, ac = anchor:start()
  local label = type(name) == "string" and name or ts.get_node_text(name, buf)
  local scope = fn:parent()
  while scope do
    local kind = scope:type()
    if kind == "class_definition" or kind == "class_declaration" then
      local class = field(scope, "name")
      if class then label = ts.get_node_text(class, buf) .. "." .. label end
      break
    end
    if grammar and grammar.functions[kind] then break end
    scope = scope:parent()
  end
  return {
    start_row = ar + 1,
    anchor_col = ac,
    header_end_row = ec == 0 and er > sr and er or er + 1,
    name = label,
    name_range = type(name) ~= "string" and { name:range() } or nil,
    signature = vim.trim((text:gsub("[ \t]*\n%s*", " "))),
    lang = lang,
  }
end

---Find the innermost named function at a 1-based row and 0-based byte column.
---A column in leading indentation is treated as the first token on that line.
---`ft` optionally overrides the buffer filetype without setting the option.
---`name` is the syntax name or binding, with a class prefix where available.
---`start_row` and `anchor_col` locate the insertion anchor (before any prefixes).
---`header_end_row` is the 1-based last row containing signature syntax.
function M.at(buf, row, col, ft)
  local grammar, lang, node = syntax_at(buf, row, col, true, ft)
  local from
  while node do
    local fn = wrapped_function(node, grammar, from)
    if fn then
      local symbol = describe(buf, fn, lang, grammar)
      if symbol then
        return symbol
      end
    end
    from, node = node, node:parent()
  end
end

local member_names = {
  attribute = "attribute", -- Python
  dot_index_expression = "field", -- Lua
  method_index_expression = "method",
  member_expression = "property", -- JS/TS
  selector_expression = "field", -- Go
  field_expression = "field", -- Rust
  scoped_identifier = "name",
  qualified_type = "name",
  generic_function = "function",
}
local names = {
  identifier = true,
  property_identifier = true,
  private_property_identifier = true,
  field_identifier = true,
  type_identifier = true,
}

local function callee_name(node)
  while node do
    local kind = node:type()
    if names[kind] then
      return node
    end
    if member_names[kind] then
      node = field(node, member_names[kind])
    elseif expression_wrappers[kind] or kind == "non_null_expression" or kind == "generic_type" then
      node = field(node, "type") or first_child(node)
    elseif kind == "scoped_type_identifier" then -- Java: app.Box
      node = node:named_child(node:named_child_count() - 1)
    else
      return nil
    end
  end
end

---True only on the named target of a syntactic call at the given byte position.
---Receivers, arguments, punctuation and dynamic targets have no named hit.
---Returns nil if the language/parser is unsupported or unavailable.
function M.call_at(buf, row, col)
  local grammar, _, node = syntax_at(buf, row, col, false)
  if not grammar then
    return nil
  end
  local hit = node
  while node do
    local target_field = grammar.calls[node:type()]
    if target_field and not hit:missing() and callee_name(field(node, target_field)) == hit then
      return true
    end
    node = node:parent()
  end
  return false
end

return M
