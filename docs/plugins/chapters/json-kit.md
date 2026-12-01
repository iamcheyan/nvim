# json-kit.nvim

> 公开插件 · [回到插件目录](../PLUGINS.md) · [上游项目](https://github.com/hamidi-dev/json-kit.nvim)

## 它解决什么问题

API 响应、压缩后的 JSON 或日志里的 JSON 挤在一行时，不用先改写文件。用 `json-kit.nvim` 格式化到独立的只读分屏，在那里折叠对象、搜索字段，关掉就回到原文件。日常和增强模式都可用，按键或命令触发时才加载，不依赖 LSP 或 Telescope。

## 在当前配置里怎么用

`<leader>` 默认为空格。

| 入口 | 作用 |
|---|---|
| `<leader>jv` / `:JsonPreview` | 预览当前缓冲区的完整 JSON，包含尚未保存的改动，不改写原文 |
| 选中行后按 `<leader>jv` | 只预览选中的行，也可从带前缀的日志行里提取 JSON |
| `<leader>jy` / `:JsonCopyPath` | 复制光标所在字段的 JSONPath 到系统剪贴板，例如 `$.items[0].name` |
| `:JsonValidate` | 检查 JSON 并显示键数、数组元素数、最大深度和字节数 |
| `:JsonPrettyInPlace` | **确实要改格式时才用**：原地格式化缓冲区，不自动保存，可用 `u` 撤销 |

预览分屏里按 `za` 开合当前折叠，`zM` 全部折叠，`zR` 全部展开，`/` 搜索，`q` 关闭预览。具名 JSON 文件会按文件和格式化后的内容记住上次的折叠层级（包括 `zM` / `zR` / `zm` / `zr` 的状态），关闭并重启 Neovim 后也会恢复；内容改变会使用新的状态。单个折叠的 `za` / `zc` / `zo` 覆盖状态不单独持久化。未命名缓冲没有跨会话的稳定身份，因此不持久化折叠状态。

## 动手练习

把下面一行放进 `example.json`，按空格、`j`、`v`：

```json
{"items":[{"name":"demo","enabled":true}]}
```

在预览里搜索 `name`，按空格、`j`、`y` 可复制路径；按 `q` 回到仍是单行的原文件。要看日志里的某段 JSON，先用 `V` 选中对应行，再按空格、`j`、`v`。

## 注意事项

- 格式化在本机调用 `jq`，不上传内容。缺少 `jq` 时先装到 `PATH`，也可用 `:checkhealth json-kit` 检查。
- 整文件预览要求一个标准 JSON 文档，不直接支持带注释的 JSONC 或多条 JSON Lines。日志里可以选中一段完整 JSON 再预览。
- 单次预览输入上限为 2 MiB。大文件优先选中要看的完整对象或数组。
