"""Exercise the two-pane search UI with real Neovim key and mouse events."""
import os
from pathlib import Path
import tempfile

import pynvim


checkout = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix="nvim-picker-history-ui-") as temp:
    project = Path(temp)
    (project / ".git").mkdir()
    (project / "alpha.lua").write_text("-- document\nalpha = 1\n")
    (project / "beta.lua").write_text("-- document\nbeta = 2\n")
    (project / "beta2.lua").write_text("beta = 3\n")
    os.environ["XDG_STATE_HOME"] = str(project / "state")
    with pynvim.attach("child", argv=["nvim", "--embed", "-i", "NONE", "-u", str(checkout / "init.lua")]) as nvim:
        nvim.ui_attach(150, 45, rgb=True)
        nvim.command("set mouse=a")
        nvim.command("cd " + nvim.funcs.fnameescape(temp))
        nvim.exec_lua('''
          local h, cwd = require("config.picker_history"), vim.uv.cwd()
          h.record("grep", cwd, "alpha")
          h.record("grep", cwd, "beta")
          h.record("files", cwd, "beta")
        ''')
        leader = nvim.vars["mapleader"]

        def right_contains(source, text):
            return nvim.exec_lua(r'''
              local source, text = ...
              local p
              assert(vim.wait(3000, function()
                p = Snacks.picker.get({ source = source })[1]
                if not p or not p.preview.win:valid() then return false end
                return table.concat(p.preview.win:lines(), "\n"):find(text, 1, true)
              end), "right pane did not show " .. text .. ": " .. vim.inspect(p and p.preview.win:lines()))
              return p.preview.win.win
            ''', source, text)

        nvim.input(leader + " ")
        preview = right_contains("files", "beta2.lua")
        nvim.input("alpha")
        assert right_contains("files", "alpha = 1") == preview
        nvim.input("<BS>" * len("alpha"))
        right_contains("files", "beta2.lua")
        nvim.input("<Esc><Esc>")
        nvim.exec_lua("assert(vim.wait(1500, function() return #Snacks.picker.get() == 0 end))")

        nvim.input(leader + "/")
        right_contains("grep", "beta.lua:2")
        nvim.input("<Down><Up><Down>")
        right_contains("grep", "alpha.lua:2")
        nvim.input("<Up>")
        right_contains("grep", "beta2.lua:1")
        nvim.input("<CR>")
        nvim.exec_lua('assert(vim.wait(1000, function() return Snacks.picker.get()[1]:current_win() == "preview" end))')
        nvim.input("<C-h>")
        nvim.exec_lua('assert(vim.wait(1000, function() return Snacks.picker.get()[1]:current_win() == "input" end))')
        nvim.input("alpha")
        right_contains("grep", "alpha = 1")
        nvim.input("<BS>" * len("alpha"))
        right_contains("grep", "beta2.lua:1")
        point = nvim.exec_lua('''
          local win = Snacks.picker.get({ source = "grep" })[1].preview.win
          vim.cmd.redraw()
          for row, line in ipairs(win:lines()) do
            if line:find("beta.lua:2", 1, true) then
              local pos = vim.fn.screenpos(win.win, row, 5)
              return { pos.row - 1, pos.col - 1 }
            end
          end
        ''')
        for _ in range(2):
            nvim.api.input_mouse("left", "press", "", 0, *point)
            nvim.api.input_mouse("left", "release", "", 0, *point)
        nvim.exec_lua('''
          assert(vim.wait(1500, function() return vim.fn.expand("%:t") == "beta.lua" end),
            "double-click should open a file from the right pane")
        ''')
        assert nvim.current.window.cursor[0] == 2
        print("picker_history_ui_spec: OK")
        try:
            nvim.command("qa!")
        except (EOFError, OSError):
            pass
