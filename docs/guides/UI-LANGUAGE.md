# Neovim 界面语言

配置自带的右键菜单、状态栏菜单、文件操作提示、引用/搜索弹层和相关通知支持简体中文、英文与日语。默认使用英文。

## 切换语言

运行 `:NvimLanguage` 打开语言选择器，也可通过 WhichKey 的 `<leader>uE` 进入；选择会立即生效，并保存在 Neovim state 目录的 `ui-language` 文件中。

也可直接运行：

```vim
:NvimLanguage en
:NvimLanguage zh-CN
:NvimLanguage ja
```

可在 `init.lua` 加载配置前设置 `vim.g.nvim_ui_language`，使用 `en`、`zh-CN` 或 `ja` 作为默认语言。通过命令选择的语言会同时更新该变量和本地保存值；若每次启动都在 `init.lua` 固定设置此变量，它会优先于保存值。

配置提供的 WhichKey 分组、Neo-tree 源标签、Dashboard 快捷项、Snacks/Telescope picker 标签和自定义弹层会使用所选语言。通过 `vim.ui.input`、`vim.ui.select`、`vim.notify`、`vim.fn.confirm` 显示的已知文案也会翻译。插件内部生成且没有配置覆盖项的文字仍由插件决定。

运行 `python3 tests/ui_language_coverage_spec.py` 可检查配置定义的菜单、快捷键说明、弹层标题和提示是否都有中日译文。
