local ui = require("config.ui_language")

local function group_spec()
  return {
    {
      mode = { "n", "x" },
      { "<leader>", group = ui.t("Leader") },
      { "<leader><tab>", group = ui.t("tabs") },
      { "<leader>a", group = ui.t("AWS") },
      { "<leader>r", group = ui.t("AWS resource") },
      { "<leader>c", group = ui.t("code") },
      { "<leader>d", group = ui.t("profiler") },
      { "<leader>y", group = ui.t("copy paths") },
      { "<leader>h", group = ui.t("help") },
      { "<leader>f", group = ui.t("files and search") },
      { "<leader>g", group = ui.t("git") },
      { "<leader>gh", group = ui.t("hunks") },
      { "<leader>q", group = ui.t("quit and sessions") },
      { "<leader>m", group = ui.t("multicursor") },
      { "<leader>s", group = ui.t("search and replace") },
      { "<leader>t", group = ui.t("todo") },
      { "<leader>u", group = ui.t("UI and options") },
      { "<leader>x", group = ui.t("diagnostics and quickfix") },
      { "g", group = ui.t("goto") },
      { "gs", group = ui.t("surround") },
      { "z", group = ui.t("fold") },
      {
        "<leader>b",
        group = ui.t("buffer"),
        expand = function() return require("which-key.extras").expand.buf() end,
      },
      {
        "<leader>w",
        group = ui.t("windows"),
        proxy = "<c-w>",
        expand = function() return require("which-key.extras").expand.win() end,
      },
      { "<c-w>", group = ui.t("windows") },
      { "gx", desc = ui.t("Open with system app") },
    },
  }
end
local function plugin_key_spec()
  return {
    { "<leader>fe", desc = ui.t("Explorer NeoTree (Root Dir)") },
    { "<leader>fE", desc = ui.t("Explorer NeoTree (cwd)") },
    { "<leader>e", desc = ui.t("Explorer NeoTree (cwd)") },
    { "<leader>ge", desc = ui.t("Git Explorer") },
    { "<leader>be", desc = ui.t("Todo Explorer") },
    { "<leader>bl", desc = ui.t("Files (Telescope)") },
    { "<leader>cm", desc = ui.t("Mason") },
  }
end
return {
  {
    "folke/which-key.nvim",
    event = "VeryLazy",
    opts_extend = { "spec" },
    opts = {
      preset = "helix",
      show_keys = false,
      win = {
        border = "rounded",
        title = true,
        title_pos = "center",
      },
      icons = {
        breadcrumb = "»",
        group = "",
        keys = {
          Space = "SPC ",
        },
      },
      defaults = {},
      spec = group_spec(),
    },
    keys = {
      {
        "<leader>hk",
        function()
          require("which-key").show({ global = false })
        end,
        desc = ui.t("Buffer Keymaps (which-key)"),
      },
      {
        "<c-w><space>",
        function()
          require("which-key").show({ keys = "<c-w>", loop = true })
        end,
        desc = ui.t("Window Hydra Mode (which-key)"),
      },
    },
    config = function(_, opts)
      local function apply_which_key_highlights()
        require("config.ui_highlights").apply_menu_highlights()
      end
      apply_which_key_highlights()
      vim.api.nvim_create_autocmd("ColorScheme", {
        group = vim.api.nvim_create_augroup("WhichKeyThemeHighlights", { clear = true }),
        callback = function() vim.schedule(apply_which_key_highlights) end,
      })
      local wk = require("which-key")
      wk.setup(opts)
      wk.add(plugin_key_spec())
      ui.on_change("which_key_language", function()
        wk.add(group_spec())
        wk.add(plugin_key_spec())
        wk.add({
          { "<leader>hk", desc = ui.t("Buffer Keymaps (which-key)") },
          { "<c-w><space>", desc = ui.t("Window Hydra Mode (which-key)") },
        })
      end)
      if not vim.tbl_isempty(opts.defaults) then
        wk.register(opts.defaults)
      end
    end,
  },
}
