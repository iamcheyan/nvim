local ui = require("config.ui_language")
return {
  {
    "nvim-telescope/telescope.nvim",
    cmd = "Telescope",
    keys = {
      { "<leader>bl", "<cmd>Telescope find_files<cr>", desc = ui.t("Files (Telescope)") },
    },
    dependencies = {
      "nvim-lua/plenary.nvim",
      {
        "folke/todo-comments.nvim",
        optional = true,
      },
    },
    opts = {
      defaults = {
        sorting_strategy = "ascending",
        layout_config = {
          prompt_position = "top",
          width = 0.9,
          height = 0.82,
          horizontal = { preview_width = 0.5, preview_cutoff = 60 },
        },
        mappings = {
          i = {
            ["<C-q>"] = function(prompt_bufnr)
              local actions = require("telescope.actions")
              actions.send_selected_to_qflist(prompt_bufnr)
              actions.open_qflist(prompt_bufnr)
            end,
          },
        },
      },
      pickers = {},
    },
    config = function(_, opts)
      local telescope = require("telescope")
      local titles = {
        find_files = "Find Files",
        live_grep = "Grep",
        grep_string = "Grep",
        buffers = "Buffers",
        help_tags = "Help Pages",
      }
      local function refresh_titles()
        for picker, title in pairs(titles) do
          opts.pickers[picker] = opts.pickers[picker] or {}
          opts.pickers[picker].prompt_title = ui.t(title)
        end
        telescope.setup(opts)
        pcall(telescope.load_extension, "todo-comments")
      end
      refresh_titles()
      ui.on_change("telescope_language", refresh_titles)
    end,
  },
}
