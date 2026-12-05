# Neovim 文档导航

Neovim 的说明文档按用途集中放在 `config/nvim/docs/`。配置源文件仍位于 `config/nvim/lua/`。

## 学习（三组）

站点上这三组合并为「学习」栏目，共用同一套示例配置。

### 基础教程 — 从零开始，按顺序读

- [`tutorials/`](tutorials/)：15 篇，从 ed/vi 的历史讲到按键语法。

### 概念百科 — 理解编辑器怎么工作

- [`wiki/`](wiki/)：8 篇，架构、剪贴板、LSP、Treesitter、编码等机制。

### 速查知识 — 写东西时随手查

- [`reference/`](reference/)：选项总表、命令、术语对照。
- [Treesitter 运行要求与故障排查](reference/TREESITTER.md)：改动 Treesitter 配置前先读。
- [Filetype 与大小写不敏感扩展名](reference/FILETYPE-DETECTION.md)。

## 插件

- [Neovim 插件使用书](plugins/PLUGINS.md)：覆盖当前 51 个插件规格，共 49 章；四个依赖库合并为一章，Snacks 缩进线另有功能说明章。
- [合并版插件手册](plugin-guide/README.md)也保留在仓库；逐插件学习以使用书章节为入口。

## 使用指南

- [日常模式与增强模式](guides/EDITOR-MODES.md)：切换方式、插件启用状态和加载条件对照。
- [Neovim 界面语言](guides/UI-LANGUAGE.md)：切换配置自带菜单、交互弹层和提示的语言。

- [分屏独立浏览与窗口级独立搜索](guides/WINDOW-LOCAL-SEARCH.md)：分屏多开同一文件时的行为隔离、窗口专属高亮与左右对照搜索。
- [新建文件、文件条与配置重载](guides/FILES-TABS-AND-RELOAD.md)：默认文件名、tab 布局入口和定向重载命令。
- [Markdown 阅读主题](guides/MARKDOWN-TYPOGRAPHY.md)：Markdown 窗口的排版和配色。
- [Markdown 图片预览与粘贴](guides/MARKDOWN-IMAGES.md)：Markview、Snacks image、剪贴板图片归档和 Markdown 引用的实现说明。
- [鼠标与剪贴板](guides/MOUSE-AND-CLIPBOARD.md)。
- [Caps Lock 状态指示器](guides/CAPS-LOCK.md)。
- [multicursor.nvim 多光标编辑](plugins/chapters/multicursor.nvim.md)。

## 开发说明

- [状态栏交互菜单](development/STATUSLINE-MENUS.md)：Heirline 菜单实现约定与 UI 回归检查。
- [浮窗 UI 设计与实现](development/FLOATING-WINDOW-UI.md)：布局、排版、配色，以及 NUI／Noice 和全局浮窗样式之间的配合规则。

## 清理记录

已移除配置的临时审计报告、审计提示词、旧插件清理日志和已删除的 `hunk-review.nvim` 使用说明；它们描述的状态过期或功能已不存在。插件历史以 Git 提交记录为准。
