"""Exercise the two-pane search UI with real Neovim key and mouse events."""
import os
from pathlib import Path
import tempfile

import pynvim


checkout = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix="nvim-picker-history-ui-") as temp:
    project = Path(temp) / "project"
    (project / ".git").mkdir(parents=True)
    (project / "alpha.lua").write_text("-- document\nalpha = 1\n")
    (project / "beta.lua").write_text("-- document\nbeta = 2\n")
    (project / "beta2.lua").write_text("beta = 3\n")
    os.environ["XDG_STATE_HOME"] = str(Path(temp) / "state")
    with pynvim.attach("child", argv=["nvim", "--embed", "-i", "NONE", "-u", str(checkout / "init.lua")]) as nvim:
        nvim.ui_attach(150, 45, rgb=True)
        nvim.command("set mouse=a")
        nvim.command("cd " + nvim.funcs.fnameescape(str(project)))
        nvim.exec_lua('''
          local h, cwd = require("config.picker_history"), vim.uv.cwd()
          for i = 1, 6 do h.record("grep", cwd, "past_query_" .. i) end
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
        # Must stay in insert mode on open so queries not starting with a/i/o/s/c type intact.
        assert nvim.exec_lua('return vim.api.nvim_get_mode().mode') == "i"
        nvim.input("beta")
        nvim.exec_lua('assert(vim.wait(1500, function() return Snacks.picker.get({ source = "files" })[1].input:get() == "beta" end))')
        assert right_contains("files", "beta = 2") == preview
        nvim.input("<BS>" * len("beta"))
        right_contains("files", "beta2.lua")
        # Clearing back to history must not kick the prompt out of insert mode.
        assert nvim.exec_lua('return vim.api.nvim_get_mode().mode') == "i"
        nvim.input("<Esc><Esc>")
        nvim.exec_lua("assert(vim.wait(1500, function() return #Snacks.picker.get() == 0 end))")

        nvim.input(leader + "/")
        right_contains("grep", "beta.lua:2")
        nvim.input("<C-r>")
        nvim.exec_lua('''
          local p = Snacks.picker.get({ source = "grep" })[1]
          assert(vim.wait(1000, function() return p._search_mode == "regex" end),
            "Ctrl+r must cycle content search mode")
          assert(p.title:find("正则匹配", 1, true), "picker title must show the active search mode")
        ''')
        assert nvim.exec_lua('return vim.api.nvim_get_mode().mode') == "i"
        nvim.input("<Down><Up><Down>")
        right_contains("grep", "alpha.lua:2")
        (project / "new_file.lua").write_text("beta = 4\n")
        nvim.input("<Up>")
        right_contains("grep", "beta2.lua:1")
        right_contains("grep", "new_file.lua:1")
        nvim.input("<Right>")
        nvim.exec_lua('''
          local p = Snacks.picker.get()[1]
          assert(vim.wait(1000, function() return p:current_win() == "preview" end), "Right must focus files")
          assert(vim.bo.filetype == "snacks_picker_history_files", "the files pane needs its own buffer")
          assert(vim.wo[p.preview.win.win].cursorline == true, "focused right pane must highlight current row")
          assert(vim.o.guicursor:find("SnacksPickerHistoryCursor", 1, true) ~= nil, "right pane must hide block cursor")
          local cur = vim.api.nvim_get_hl(0, { name = "SnacksPickerHistoryCursor", link = false })
          local sel = vim.api.nvim_get_hl(0, { name = "SnacksPickerListCursorLine", link = false })
          assert(cur.blend == 100 and cur.bg == sel.bg, "cursor highlight must match selection surface")
        ''')
        assert nvim.exec_lua('return vim.api.nvim_get_mode().mode') == "n"
        nvim.input("<Down>")
        nvim.exec_lua('assert(vim.fn.line(".") == 2, "Down must move inside the right list")')
        nvim.input("<Up>")
        nvim.exec_lua('assert(vim.fn.line(".") == 1, "Up must move inside the right list")')
        nvim.input("<Left>")
        nvim.exec_lua('''
          local p = Snacks.picker.get()[1]
          assert(vim.wait(1000, function() return p:current_win() == "input" end), "Left must return to the search")
          assert(vim.wo[p.preview.win.win].cursorline == false, "unfocused right pane must hide cursorline")
          assert(vim.o.guicursor:find("SnacksPickerHistoryCursor", 1, true) == nil, "leaving right pane must restore guicursor")
          assert(p:current().history == "beta", "moving in the right pane must preserve the left selection")
          assert(p.list:count() == 8 and p.list:get(8).history == "past_query_1", "show all saved queries in order")
        ''')
        assert nvim.exec_lua('return vim.api.nvim_get_mode().mode') == "i"
        nvim.input("<Down>")
        right_contains("grep", "alpha.lua:2")
        # Type a query not starting with an insert-mode Vim command ("document").
        nvim.input("document")
        nvim.exec_lua('assert(vim.wait(1500, function() return Snacks.picker.get({ source = "grep" })[1].input:get() == "document" end))')
        right_contains("grep", "-- document")
        nvim.exec_lua('assert(vim.bo[Snacks.picker.get()[1].preview.win.buf].filetype ~= "snacks_picker_history_files")')
        nvim.input("<Home><Right>")
        nvim.exec_lua('''
          assert(Snacks.picker.get()[1]:current_win() == "input", "arrows still edit new queries")
          assert(vim.api.nvim_win_get_cursor(0)[2] == 1, "Right moves within a nonempty query")
        ''')
        nvim.input("<End>" + "<BS>" * len("document"))
        right_contains("grep", "beta2.lua:1")
        assert nvim.exec_lua('return vim.api.nvim_get_mode().mode') == "i"
        # Entering right pane and pressing '/' jumps back to input in insert mode to type a new query.
        nvim.input("<Right>")
        nvim.exec_lua('assert(vim.wait(1000, function() return Snacks.picker.get()[1]:current_win() == "preview" end))')
        nvim.input("/beta")
        nvim.exec_lua('assert(vim.wait(1500, function() return Snacks.picker.get({ source = "grep" })[1].input:get() == "beta" end))')
        nvim.input("<BS>" * len("beta"))
        right_contains("grep", "beta2.lua:1")
        point = nvim.exec_lua('''
          local win = Snacks.picker.get({ source = "grep" })[1].preview.win
          vim.cmd.redraw()
          for row, line in ipairs(win:lines()) do
            if line:find("beta.lua:2", 1, true) then
              vim.api.nvim_win_set_cursor(win.win, { row == 1 and 2 or 1, 0 })
              local pos = vim.fn.screenpos(win.win, row, 5)
              return { pos.row - 1, pos.col - 1 }
            end
          end
        ''')
        nvim.api.input_mouse("left", "press", "", 0, *point)
        nvim.api.input_mouse("left", "release", "", 0, *point)
        nvim.exec_lua('assert(vim.wait(1000, function() return Snacks.picker.get()[1]:current_win() == "preview" end))')
        assert nvim.exec_lua('return vim.api.nvim_get_mode().mode') == "n"
        nvim.input("<CR>")
        nvim.exec_lua('''
          assert(vim.wait(1500, function() return vim.fn.expand("%:t") == "beta.lua" end),
            "a single click followed by Enter should open the clicked file")
          assert(vim.o.guicursor:find("SnacksPickerHistoryCursor", 1, true) == nil,
            "opening a file from the right pane must restore guicursor")
        ''')
        assert nvim.current.window.cursor[0] == 2
        print("picker_history_ui_spec: OK")
        try:
            nvim.command("qa!")
        except (EOFError, OSError):
            pass
