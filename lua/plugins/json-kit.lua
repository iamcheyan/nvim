return {
  "hamidi-dev/json-kit.nvim",
  commit = "4738b728d4aef9bf184315d245b9f4a2540cee0f",
  main = "json-kit",
  cmd = { "JsonPreview", "JsonCopyPath", "JsonValidate", "JsonPrettyInPlace" },
  keys = {
    { "<leader>jv", "<cmd>JsonPreview<cr>", desc = "JSON: Preview in split" },
    { "<leader>jv", ":JsonPreview<cr>", mode = "x", desc = "JSON: Preview selected lines" },
    { "<leader>jy", "<cmd>JsonCopyPath<cr>", desc = "JSON: Copy path at cursor" },
  },
  opts = { keys = false },
  config = function(_, opts)
    local kit = require("json-kit")
    kit.setup(opts)
    local core = require("json-kit.core")
    local function warn(message)
      vim.notify(message, vim.log.levels.WARN, { title = "JSON preview" })
    end

    vim.api.nvim_create_user_command("JsonPreview", function(args)
      local first, last = args.line1 - 1, args.line2
      if vim.api.nvim_buf_get_offset(0, last) - vim.api.nvim_buf_get_offset(0, first) > kit.config.max_bytes then
        return warn("JSON preview is limited to 2 MiB; try selecting the relevant lines")
      end
      local text = table.concat(vim.api.nvim_buf_get_lines(0, first, last, false), "\n")
      if args.range > 0 then
        local err
        text, err = core.extract(text)
        if not text then return warn(err) end
      end
      -- Unlike the upstream pretty split, a document preview never tries the
      -- current line first; it may be just one element of a larger array.
      local output, err = core.format(text, "pretty", kit.config)
      if not output then return warn(err) end

      local buf = require("json-kit.ui").output(output, "split")
      vim.bo[buf].buflisted = false
      vim.bo[buf].readonly = true
      vim.bo[buf].modifiable = false
      vim.wo.foldmethod = "indent"
      vim.wo.foldenable = true
      vim.wo.foldcolumn = "1"
      vim.wo.foldlevel = 99
      vim.wo.wrap = false
      vim.keymap.set("n", "q", "<cmd>close<cr>", { buffer = buf, desc = "Close JSON preview" })
      -- UFO's global maps are for file buffers; the scratch split uses native folds.
      for _, key in ipairs({ "zM", "zR", "zm", "zr" }) do
        vim.keymap.set("n", key, "<cmd>normal! " .. key .. "<cr>", { buffer = buf })
      end
    end, { range = "%", desc = "Preview JSON in a read-only split" })
  end,
}
