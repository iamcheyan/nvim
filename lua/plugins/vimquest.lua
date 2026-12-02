-- Standalone VimQuest plugin.
return {
  "iamcheyan/VimQuest",
  name = "VimQuest.nvim",
  cmd = {
    "VimQuestStart",
    "VimQuestStop",
    "VimQuestNext",
    "VimQuestPrev",
    "VimQuestNextRound",
    "VimQuestRestart",
    "VimQuestTasks",
    "VimQuestList",
    "VimQuestCheck",
    "VimQuestHint",
    "VimQuestStats",
    "VimQuestWords",
    "VimQuestSelectDictionary",
  },
  config = function()
    require("vimquest").setup()
    local previous = vim.tbl_filter(function(m) return m.lhs == "K" end, vim.api.nvim_get_keymap("n"))[1]
    if previous and previous.callback then
      vim.keymap.set("n", "K", function()
        if not require("config.reference").preview_current(previous.callback) then previous.callback() end
      end, { desc = "Preview code reference, show hover, or VimQuest hint" })
    end
  end,
}
