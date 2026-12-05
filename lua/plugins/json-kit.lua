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
    local ui = require("config.ui_language")
    local kit = require("json-kit")
    kit.setup(opts)
    local core = require("json-kit.core")
    local function warn(message)
      vim.notify(ui.t(message), vim.log.levels.WARN, { title = ui.t("JSON preview") })
    end

    local function preview_state_path(source_buf, text)
      local source = vim.api.nvim_buf_get_name(source_buf)
      if source == "" then return nil end
      local identity = vim.fn.resolve(source) .. "\0" .. text
      local dir = vim.fn.stdpath("state") .. "/json-kit/views"
      vim.fn.mkdir(dir, "p")
      return dir .. "/" .. vim.fn.sha256(identity) .. ".json"
    end

    local function read_foldlevel(state_path)
      if not state_path or vim.fn.filereadable(state_path) ~= 1 then return nil end
      local ok, saved = pcall(vim.json.decode, table.concat(vim.fn.readfile(state_path), "\n"))
      if ok and type(saved) == "table" and type(saved.foldlevel) == "number" then
        return math.max(0, math.min(99, saved.foldlevel))
      end
    end

    local function save_preview_view(win, state_path)
      if not state_path or not vim.api.nvim_win_is_valid(win) then return end
      local level = vim.wo[win].foldlevel
      local tmp = state_path .. ".tmp"
      local ok, err = pcall(function()
        assert(vim.fn.writefile({ vim.json.encode({ foldlevel = level }) }, tmp) == 0)
        assert(vim.fn.rename(tmp, state_path) == 0)
      end)
      if not ok then
        pcall(vim.fn.delete, tmp)
        warn("Could not save fold state: " .. tostring(err))
      end
    end

    vim.api.nvim_create_user_command("JsonPreview", function(args)
      local source_buf = vim.api.nvim_get_current_buf()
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
      local win = vim.api.nvim_get_current_win()
      local state_path = preview_state_path(source_buf, output)
      local saved_foldlevel = read_foldlevel(state_path)
      vim.wo.foldmethod = "indent"
      vim.wo.foldenable = true
      vim.wo.foldcolumn = "1"
      vim.wo.foldlevel = saved_foldlevel or 99
      vim.wo.wrap = false
      vim.bo[buf].buflisted = false
      vim.bo[buf].readonly = true
      vim.bo[buf].modifiable = false
      vim.wo.foldcolumn = "1"
      vim.wo.wrap = false
      if state_path then
        vim.api.nvim_create_autocmd("WinLeave", {
          once = true,
          callback = function()
            if vim.api.nvim_get_current_win() == win then save_preview_view(win, state_path) end
          end,
        })
      end
      vim.keymap.set("n", "q", function()
        save_preview_view(win, state_path)
        vim.cmd("close")
      end, { buffer = buf, desc = "Close JSON preview" })
      -- UFO's global maps are for file buffers; the scratch split uses native folds.
      for _, key in ipairs({ "zM", "zR", "zm", "zr" }) do
        vim.keymap.set("n", key, "<cmd>normal! " .. key .. "<cr>", { buffer = buf })
      end
    end, { range = "%", desc = "Preview JSON in a read-only split" })
  end,
}
