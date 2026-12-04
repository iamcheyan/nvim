# snacks.nvim

> 公开插件 · [回到插件目录](../PLUGINS.md)

## 它解决什么问题

这份配置里最重的基础设施插件，同时提供几项互不相干的能力：

- **picker**：文件、内容、缓冲区、帮助、最近文件、符号
- **通知**：替代 `:messages` 的浮窗
- **状态列与滚动条**的辅助
- **终端**、**LazyGit** 入口
- **图片渲染**（本地 Kitty/WezTerm 等）
- 若干小工具，包括书签和练习插件的列表后端

配置把它的 Dashboard 和 Explorer 都关掉了——启动页交给 dashboard-nvim，
文件树交给 Neo-tree。所以**它是搜索层，不是界面框架**。

## 在当前配置里怎么用

### 搜索入口

| 按键 | 作用 |
|---|---|
| `<leader>ff` | 找文件（项目根目录） |
| `<leader>fF` | 找文件（从 Git 根目录） |
| `<leader>fb` | 缓冲区列表 |
| `<leader>fr` | 最近文件 |
| `<leader>fg` | 在当前工作目录搜内容 |
| `<leader>fG` | 在 Git 根目录搜内容 |
| `<leader>fw` / `<leader>fc` | 在当前工作目录搜光标下单词 |
| `<leader>fW` | 在 Git 根目录搜光标下单词 |
| `<leader>sg` / `<leader>sw` | 在 Git 根目录搜内容 / 光标词 |
| `<leader>/` | 搜内容（picker 默认目录） |
| `<leader>fh` | 帮助文档 |
| `<leader>fS` | Treesitter 符号 |
| `<leader><space>` | 快速找文件 |
| `<leader>fH` | 搜索历史：文件搜索与内容搜索 |

### 搜索历史

文件搜索（`<leader><space>`、`<leader>ff` 等）和内容搜索（`<leader>/`、`<leader>fg` 等）会在 picker 关闭时自动记住当前查询，按项目分别保存。

输入框为空且有历史时，左侧会按时间倒序显示当前项目、当前搜索类型的全部已保存查询。用 `↑` / `↓` 切换历史，右侧会重新搜索，并陆续列出匹配的文件。

- 按 `→` 或 `Enter` 进入右侧文件列表（样式与正常搜索列表一致），用 `↑` / `↓` 或 `j` / `k` 选文件，按 `Enter` 打开；也可以单击文件再按 `Enter`，或直接双击。全文搜索每个文件只列一次，打开时跳到第一处匹配。
- 按 `←`、`h`、`i` 或 `/` 回到输入框，可继续切换历史或直接输入新查询。输入后，同一个窗口会切回**左侧搜索结果，右侧内容预览**；清空输入会回到历史。项目没有历史时，直接使用普通搜索界面。
- 带额外命令行参数的历史项不会在光标经过时自动执行，按 `Enter` 或 `Ctrl+r` 可手动重跑。
- **`<C-r>`**：打开当前 picker 的完整历史列表，选中后把查询填回输入框，运行完整搜索。
- **`<leader>fH`**：同时列出文件搜索和内容搜索的历史；选中会重新打开对应的 picker，并带上原来的查询。
- Snacks 自带的 **`<C-Up>` / `<C-Down>`** 仍可逐条前后翻历史。

历史只保存查询文本，每个项目的每类搜索最多 50 条，存放在 Neovim 的 `stdpath("state")/picker_history.json`；删除该文件即可清空。

### picker 内部按键

| 按键 | 作用 |
|---|---|
| 输入字符 | 实时过滤 |
| `Enter` | 打开选中项 |
| `Esc` | 关闭 |
| `Alt-h` / `Ctrl-h` | 切换显示隐藏文件 |
| `Alt-i` | 切换是否显示被 `.gitignore` 忽略的文件 |
| `<C-r>` | 打开当前 picker 的搜索历史 |

`Alt-h` 有两个绑定（`<a-h>` 和 `<c-h>`），因为部分终端把 Alt 和 Ctrl 混在一起送。

### Git 入口

`<leader>gg` 在 **Git 根目录**启动 LazyGit，`<leader>gG` 在**当前目录**启动。
两者的差别在子目录里很明显：改动在仓库根，就应该用前者。

`<leader>gl` / `<leader>gL` 看 Git log，`<leader>gf` 看当前文件历史。

### 状态列（Statuscolumn）与诊断徽章

`snacks.statuscolumn` 负责紧凑高效地渲染缓冲区左侧区域（标记、行号、折叠和 Git 改动）：

- **左侧标记区**：`left = { "mark", "sign" }`，展示用户 Mark 与 LSP 诊断标记（`E` / `W` / `I` / `H`）。
- **正圆矢量指示符**：配合全局高亮组 `DiagnosticSignError` / `DiagnosticSignWarn`，采用统一几何正圆 Nerd Font 图标（`` / `` / `` / ``），告别粗糙方形底色块，在多主题下均保证居中、精致与极高辨识度。
- **右侧折叠与 Git 区**：`right = { "fold", "git" }`，展示代码折叠三角（``）及 Git 变更条。

### 文件查找器置顶与已打开缓冲区指示

在通过 `<leader><space>` 或 `<leader>ff` 启动文件查找（Files picker）时，系统会自动聚合当前会话中的所有已打开文件并置顶显示：

- **当前活跃文件 (`[current]`)**：排在第 1 行最顶端，带有天蓝色实心徽章 ` [current] `（高亮组 `SnacksPickerCurrentBadge`），文件名呈醒目的金色高亮（`SnacksPickerCurrentFile`）。
- **其他已打开缓冲区 (`[open]`)**：排在当前活跃文件下方，带有深青绿实心徽章 ` [open] `（高亮组 `SnacksPickerOpenBadge`），按最近使用时间先后排列。
- **未打开项目文件**：紧随其后按正常规则排列。
- **搜索过滤体验**：输入关键字时，匹配的已打开文件依然优先排在前列；若关键字不匹配则自动过滤，完全不干扰搜索其他文件。

## 动手练习

1. 在项目里按 `<leader>ff`，输入文件名片段，回车打开。
2. 按 `<leader>fg`，搜一个你确定出现在多个文件里的词，观察列表带行号和预览。
3. 在 picker 里按 `Alt-h`，确认出现了 `.git` 等隐藏项；再按一次取消。
4. 按 `<leader>fw` 在光标下单词上搜索，验证它自动带入了当前词。
5. 按 `<leader>gg` 打开 LazyGit（需已安装），按 `q` 退出。

**验收**：五个入口都能打开对应 picker，且 `<leader>gg` 打开的是仓库根目录。

## 注意事项

- **`<leader>ff` 与 Neo-tree 的 `<leader>fe` 不是一类**：前者是浮动搜索器，
  后者是持久侧栏。找文件用搜索器，浏览目录结构用侧栏。
- **WSL 下图片渲染被禁用**。WSL 的终端图形协议通常不可用，会输出乱码转义序列，
  所以配置在 WSL 下关闭 image 模块。
- **SSH / tmux 里图片可能不显示**。配置会在检测到真实 SSH 会话时设置
  `SNACKS_SSH=1`；在 tmux 里会探测 `client_termname` 是否含 kitty。
  如果仍然空白，先确认终端本身支持图片协议。
- **LazyGit 是外部依赖**。没装 `lazygit` 时 `<leader>gg` 会报错而不是静默失败。
- **隐藏文件过滤依赖 ripgrep**。搜索器的源用 `--no-messages` 参数，
  项目很大时首次搜索会慢一点，属正常。

## 查快捷键和帮助

```vim
:help snacks
:help snacks-picker
```

`<leader>fh` 打开帮助搜索器后输入 `snacks` 可以直接跳到相关 help 标签。
