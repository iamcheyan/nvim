# Neovim 界面语言

配置自带的右键菜单、状态栏菜单、文件操作提示、引用/搜索弹层和相关通知支持简体中文、英文与日语。默认使用英文。

## 切换语言

运行 `:NvimLanguage` 打开语言选择器；选择会立即生效，并保存在 Neovim state 目录的 `ui-language` 文件中。

也可直接运行：

```vim
:NvimLanguage en
:NvimLanguage zh-CN
:NvimLanguage ja
```

可在 `init.lua` 加载配置前设置 `vim.g.nvim_ui_language`，使用 `en`、`zh-CN` 或 `ja` 作为默认语言。通过命令选择的语言会同时更新该变量和本地保存值；若每次启动都在 `init.lua` 固定设置此变量，它会优先于保存值。

Neovim 内置命令和插件自行生成的界面仍使用它们各自提供的文案；本设置覆盖此配置实现的菜单、弹层和提示。
