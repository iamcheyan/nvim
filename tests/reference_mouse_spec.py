"""Exercise a real click on a REF entry from outside the Todo sidebar."""
import os
from pathlib import Path
import tempfile

import pynvim

with tempfile.TemporaryDirectory(prefix="nvim-reference-mouse-") as temp:
    root = Path(temp)
    (root / ".git").mkdir()
    source = root / "example.py"
    source.write_text("def example():\n    return 1\n")
    os.environ["XDG_STATE_HOME"] = str(root / "state")
    with pynvim.attach("child", argv=["nvim", "--embed", "-i", "NONE"]) as nvim:
        nvim.ui_attach(120, 36, rgb=True)
        nvim.command("cd " + nvim.funcs.fnameescape(str(root)))
        nvim.command("edit " + nvim.funcs.fnameescape(str(source)))
        editor = nvim.current.window
        editor.cursor = (2, 6)
        nvim.input(" tR")
        nvim.exec_lua('assert(vim.bo.filetype == "markdown")')
        nvim.command("write")
        nvim.exec_lua('assert(vim.wait(1500, function() return vim.bo.filetype == "python" end))')
        nvim.command("Neotree show todos left")
        hit = nvim.exec_lua('''
          local editor = ...
          local api = vim.api
          local win, row
          assert(vim.wait(3000, function()
            for _, candidate in ipairs(api.nvim_tabpage_list_wins(0)) do
              local buf = api.nvim_win_get_buf(candidate)
              if vim.b[buf].neo_tree_source == 'todos' then
                for i, line in ipairs(api.nvim_buf_get_lines(buf, 0, -1, false)) do
                  if line:find('#ref-', 1, true) then win, row = candidate, i; return true end
                end
              end
            end
          end), 'Todo sidebar did not display the REF entry')
          api.nvim_set_current_win(editor)
          vim.cmd.redraw()
          local pos = vim.fn.screenpos(win, row, 3)
          assert(pos.row > 0 and pos.col > 0, 'REF entry is not visible')
          return { pos.row - 1, pos.col - 1 }
        ''', editor.handle)
        assert nvim.current.window.handle == editor.handle
        assert editor.cursor == (3, 6)
        nvim.api.input_mouse("left", "press", "", 0, *hit)
        nvim.api.input_mouse("left", "release", "", 0, *hit)
        nvim.exec_lua('''
          local editor = ...
          assert(vim.wait(1200, function()
            return vim.api.nvim_get_current_win() == editor and vim.fn.line('.') == 2
          end), 'mouse click did not jump to REF in the editor')
        ''', editor.handle)
        assert nvim.current.buffer.name == str(source)
        nvim.input("gd")
        assert nvim.current.buffer.name == str(root / "docs/reference/example.py.md")
        nvim.input("<C-o>")
        assert nvim.current.buffer.name == str(source)
        assert editor.cursor == (2, 0)
        assert source.read_text() == "def example():\n    return 1\n"
        print("reference_mouse_spec: OK")
        try:
            nvim.command("qa!")
        except (EOFError, OSError):
            pass
