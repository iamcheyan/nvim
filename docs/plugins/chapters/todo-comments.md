# todo-comments.nvim（TODO 关键字与分类侧栏）

> [回到插件目录](../PLUGINS.md)

## 它解决什么问题

todo-comments.nvim 会给源码里的关键字着色、加标记，并提供检索。这套配置还提供分类侧栏、跳转和 `REF` 参考笔记。标记写在源码注释里，笔记是项目里的 Markdown 文件，不依赖会话或数据库。

## 支持的关键字

本配置使用以下六个常规关键字，另加一个 `REF`：

| 关键字 | 图标 | 用途 |
|---|---|---|
| `TODO` | 󰄱 | 待完成 |
| `HACK` | 󰈸 | 临时绕行 |
| `WARN` | 󰀪 | 需要注意（`WARNING` 同义） |
| `PERF` | 󰒡 | 性能问题（`OPTIMIZE` 等官方别名） |
| `NOTE` | 󰋼 | 说明（`INFO` 同义） |
| `TEST` | 󰙨 | 测试相关 |
| `REF` | 󰈙 | 链接到该处代码的 Markdown 参考笔记 |

没有 `BOOKMARK`、`MARK`、`FIXME`、`CUSTOM`：`FIX` 及 `FIXME` 别名已关闭，写出来不会被识别。

## 插入与删除

| 按键 | 作用 |
|---|---|
| `<leader>tt` | 插入 `TODO:` |
| `<leader>th` | 插入 `HACK:` |
| `<leader>tw` | 插入 `WARN:` |
| `<leader>tp` | 插入 `PERF:` |
| `<leader>tn` | 插入 `NOTE:` |
| `<leader>ts` | 插入 `TEST:` |
| `<leader>td` | 删除光标所在的关键字行（只在命中关键字时生效） |

插入会按当前 buffer 的 `commentstring` 生成注释前缀并保持缩进，然后直接进入插入模式停在冒号后面：

```python
# TODO: |
```

```lua
-- HACK: |
```

```sql
-- WARN: |
```

## 给一处代码加参考笔记

1. 把光标放在代码行上，按 `<leader>tR`（空格、`t`、`Shift+r`）或执行 `:ReferenceCreate`。它会在该行上方加入 `REF:` 注释，并打开 Markdown。比如 `src/a.py` 的笔记在 `docs/reference/src/a.py.md`，同一源码文件的多处笔记共用一个 Markdown 文件，但各有独立锚点。
2. 写完笔记按 `:w`，回到创建笔记时的代码行和列。源码中的注释不会被自动保存；回到代码后再保存源码，才能在重启后继续从侧栏找到这条链接。
3. 打开 Todo 侧栏（`<leader>to`），单击 `REF` 条目或按回车，跳到源码注释。光标在注释或函数体内时，按 `gd` 打开笔记，按 `Ctrl-o` 回到原位。若语言插件接管了 `gd`，用 `<leader>tO` 或 `:ReferenceOpen` 明确打开笔记。没有参考标记时，`gd` 保留原生或 LSP 跳转。

**可选标题：**在跳转到的笔记小节里写一行 `# 计算含税金额`，保存后 Todo 侧栏会显示 `计算含税金额` 和源码行号。同一 Markdown 文件有多条笔记时，每条只读取自己小节里的第一个一级标题；文件开头的标题、默认的 `## Reference` 和代码块里的 `#` 不算。不写标题或删掉标题后，侧栏仍显示原来的路径和行号。

**函数范围与调用处：**在支持的 Tree-sitter 语言中，从函数体任何位置创建 `REF` 都会把标记放在函数定义前，并记录实时签名。函数体内的 `K` 都会预览同一小节；在调用处的函数名上按 `K` 时，先让 LSP 找唯一的定义，再打开定义处的笔记。找不到唯一笔记时回退到普通悬停，不按函数名猜测。

**只看不跳转：**在 `REF` 注释、函数体、下一行代码，或 Todo 侧栏的 `REF` 条目上按 `K`。只读浮窗只显示对应小节；再按一次 `K` 进入浮窗滚动，按 `q` 或 `Esc` 关掉。没有 `REF` 时，`K` 仍照常查看悬停文档或查询光标下的词。需要打开整份笔记时仍用 `gd`。

日常和增强模式都可用；源码需要有文件名及可用的注释格式。初次加入的 `REF` 即使还没保存，也会在当前会话的 Todo 侧栏显示。

| 命令 | 作用 |
|---|---|
| `:ReferenceSearch` / `<leader>tS` | 搜索项目内的标题、函数名、签名、源码路径和笔记正文 |
| `:ReferenceBack` / `<leader>tB` | 从 Markdown 笔记的当前小节跳回对应源码实现 |
| `:ReferenceCheck` / `<leader>tC` | 检查缺失锚点、孤立小节和已变化的函数签名，不自动改文件 |

## 列表

| 按键 | 作用 |
|---|---|
| `<leader>ta` | 项目全部关键字：优先 Snacks picker，其次 Telescope，再次 fzf-lua |
| `<leader>tf` | 仅当前 buffer（Telescope 列表 + 预览） |
| `<leader>to` | 打开侧栏 Todo 标签 |

`<leader>ta` 会调用 `Snacks.picker.todo_comments()`（本机已安装 Snacks，走这一条）；没有 Snacks 时用 `:TodoTelescope`，再退化到 fzf-lua，最后兜底 quickfix。

## 跳转

| 按键 | 作用 |
|---|---|
| `]t` | 下一个关键字（官方 `jump_next`） |
| `[t` | 上一个关键字（官方 `jump_prev`） |

只在当前 buffer 内移动，配合侧栏或列表做跨文件跳转。

## 分类侧栏

侧栏顶部的 **Todo** 标签（原 Bufs 位置）展示项目里所有关键字，按类型分组：

```
󰄱 TODO (2)
  etl/load.py
    CSV列不足チェック  L3
󰋼 NOTE (1)
  dbt/models.yml
    YAMLの列マッピング確認  L1
```

- 扫描结果来自 todo-comments 的 rg 搜索，实时生成，不写 json/sqlite/缓存文件
- 回车 / `o` / `l` 跳到对应行；`R` 立即重扫
- 图标走 Nerd Font，可在 `require("config.todo").setup({ icons = { TODO = "" } })` 里覆盖

## 自动刷新

侧栏在下列时机自动重建，无需手动刷新：

- 新增、删除、修改关键字（TextChanged / InsertLeave，300ms 防抖）
- 保存文件（BufWritePost）
- 切换 buffer（BufEnter）
- Git checkout：监听 `.git/HEAD` 的 fs_event

## 侧栏状态记忆

侧栏的状态按项目（cwd）记住，重启 Neovim 后原样恢复：

- 上次是否打开：开着就自动打开，关着就保持关闭
- 最后使用的标签（File / Todo / Git / Syms）
- 侧栏宽度

状态存在 `stdpath("state")/sidebar/<cwd 的 sha256>.json`，只记录布局，不缓存内容。实现方式：每 1.5 秒扫描一次窗口布局（neo-tree/aerial 的窗口是 API 创建的，不触发 BufWinEnter/FileType 事件），关闭判定要连续缺失 2.5 秒才生效，避免启动过程中窗口重建造成误判。

`vidiff` 之类的 diff 会话永远不会恢复侧栏，进入 diff 时如果侧栏已经打开也会被关掉。

## 性能

- 项目扫描异步执行（todo-comments 的 rg job），不阻塞编辑
- 结果带 800ms 缓存，连续刷新不会重复全量扫描
- 扫描进行中产生新请求时用 generation 号丢弃过期结果
- 侧栏条目超过 200 条时只展开类型分组，文件保持折叠，避免一次性渲染上千行

## 命令

| 命令 | 作用 |
|---|---|
| `:TodoAdd [KEYWORD]` | 插入关键字注释 |
| `:TodoDelete` | 删除当前行的关键字注释 |
| `:TodoList` | 项目列表 |
| `:TodoBuffer` | 当前 buffer 列表 |
| `:TodoPanel` | 打开侧栏 |
| `:TodoNext` / `:TodoPrev` | 上下跳转 |
| `:TodoTelescope` / `:TodoQuickFix` / `:TodoTrouble` | 插件自带入口 |

## 配置位置

- `lua/plugins/todo-comments.lua`：关键字、图标、sign、快捷键
- `lua/config/todo.lua`：插入、删除、跳转、列表、扫描缓存、自动刷新
- `lua/config/neotree_todos.lua`：neo-tree 的 `todos` source
- `lua/plugins/neo-tree.lua`：侧栏标签与渲染器
