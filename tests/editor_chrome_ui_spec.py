"""Exercise the document and tab menus, picker, and EOF in a real Neovim UI.

Run from the configured checkout with python3 tests/editor_chrome_ui_spec.py.
"""
import os
from pathlib import Path
import tempfile
import time

import pynvim


def wait_for(check, message):
    deadline = time.monotonic() + 3
    while time.monotonic() < deadline:
        result = check()
        if result:
            return result
        time.sleep(0.02)
    raise AssertionError(message)


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    (root / 'nested').mkdir()
    first = root / 'alpha.txt'
    first.write_text('alpha line\nsecond line\n')
    second = root / 'nested' / 'target.txt'
    second.write_text('target line\nlast line\n')
    os.environ['XDG_STATE_HOME'] = str(root / 'state')
    nvim = pynvim.attach('child', argv=['nvim', '--embed', '--headless', '-i', 'NONE', str(first)])
    try:
        nvim.ui_attach(126, 36, rgb=True, ext_linegrid=True)
        nvim.exec_lua("require('auto-session.config').enabled = false")
        nvim.exec_lua("require('config.ui_language').set('en')")
        nvim.command('cd ' + nvim.funcs.fnameescape(str(root)))
        nvim.command('colorscheme default')
        first_buf = nvim.current.buffer.number
        nvim.command('edit ' + nvim.funcs.fnameescape(str(second)))
        second_buf = nvim.current.buffer.number
        wait_for(lambda: nvim.eval('g:colors_name') == 'default', 'default colorscheme failed to load')

        def screen_row(text):
            nvim.command('redraw!')
            return nvim.exec_lua('''
              for row = 1, vim.o.lines do
                local cells = {}
                for col = 1, vim.o.columns do cells[col] = vim.fn.screenstring(row, col) end
                if table.concat(cells):find(..., 1, true) then return row end
              end
            ''', text)

        def menu():
            return nvim.exec_lua('return require("config.popup_menu").win')

        def send_right_click(row, col):
            nvim.api.input_mouse('right', 'press', '', 0, row, col)
            nvim.api.input_mouse('right', 'release', '', 0, row, col)

        def right_click(row, col):
            send_right_click(row, col)
            return wait_for(menu, 'right-click did not open the context menu')

        def assert_no_menu(row, col):
            send_right_click(row, col)
            wait_for(lambda: nvim.funcs.getmousepos()['screenrow'] == row + 1
                     and nvim.funcs.getmousepos()['screencol'] == col + 1, 'mouse input was not processed')
            assert not menu(), f'right-click opened a document menu at chrome cell {row}, {col}'

        def close_menu():
            nvim.input('<Esc>')
            wait_for(lambda: not menu(), 'context menu did not close')

        def tab_col(name):
            nvim.command('redraw!')
            label = nvim.api.eval_statusline(nvim.options['tabline'], {'use_tabline': True})['str']
            return nvim.funcs.strdisplaywidth(label[:label.index(name)])

        assert screen_row('[EOF]') == screen_row('last line') + 1
        assert nvim.current.buffer[:] == ['target line', 'last line']
        assert not nvim.current.buffer.options['modified']
        nvim.input('Goappended line<Esc>')
        wait_for(lambda: len(nvim.current.buffer) == 3, 'append did not finish')
        assert screen_row('[EOF]') == screen_row('appended line') + 1
        nvim.input('dd')
        wait_for(lambda: len(nvim.current.buffer) == 2, 'delete did not finish')
        assert screen_row('[EOF]') == screen_row('last line') + 1
        assert nvim.exec_lua('return vim.api.nvim_get_hl(0, {name="DocumentEndOfFile"}).reverse')
        nvim.command('setlocal nomodified')

        last_line = screen_row('last line')
        nvim.options['mousetime'] = 1000
        for _ in range(3):
            win = right_click(last_line - 1, 5)
            assert 'Format Document' in '\n'.join(nvim.api.win_get_buf(win)[:])
            assert nvim.current.window.cursor[0] == 2, 'editor click missed the document line'
            close_menu()

        win = right_click(0, tab_col(''))
        assert 'Close Others' in '\n'.join(nvim.api.win_get_buf(win)[:])
        assert nvim.api.buf_is_valid(second_buf) and nvim.current.buffer.number == second_buf
        close_menu()

        win = right_click(0, tab_col('alpha.txt'))
        assert nvim.current.buffer.number == second_buf, 'right-click changed the active tab'
        assert 'Close Others' in '\n'.join(nvim.api.win_get_buf(win)[:])
        nvim.input('<Down><CR>')  # Skip the separator to Close.
        wait_for(lambda: not nvim.api.buf_is_valid(first_buf) or not nvim.api.buf_get_option(first_buf, 'buflisted'),
                 'Close did not act on the clicked inactive tab')
        assert nvim.current.buffer.number == second_buf

        nvim.input('  ')
        picker_ready = '''
          local p = require('snacks.picker.core.picker').get({})[1]
          return p and p.input.win:valid() and p.list:count() >= 2
        '''
        wait_for(lambda: nvim.exec_lua(picker_ready), 'two Spaces did not open the populated file picker')
        nvim.exec_lua('''
          local p = require('snacks.picker.core.picker').get({})[1]
          local title = vim.api.nvim_win_get_config(p.input.win.win).title
          local function hl(name) return vim.api.nvim_get_hl(0, {name=name, link=false}) end
          assert(title[1][1]:find('Files') and hl(title[1][2]).bg == 0x000000)
          assert(hl('SnacksPickerDir').fg == 0xaaaaaa and hl('SnacksPickerTotals').fg == 0xaaaaaa)
          assert(hl('SnacksPickerMatch').fg == 0xffff00)
        ''')
        nvim.input('<Esc><Esc>')
        wait_for(lambda: nvim.exec_lua('return #Snacks.picker.get() == 0'), 'file picker did not close')

        markdown = root / 'paper.md'
        markdown.write_text('Markdown document\n')
        nvim.command('edit ' + nvim.funcs.fnameescape(str(markdown)))
        wait_for(lambda: nvim.exec_lua('''
          local win = vim.api.nvim_get_current_win()
          local ns = vim.api.nvim_get_hl_ns({winid=win})
          if ns <= 0 then return false end
          local doc = vim.api.nvim_get_hl(ns, {name='Normal', link=false})
          local tab = vim.api.nvim_get_hl(0, {name='BufferLineBufferSelected', link=false})
          return doc.bg == 0xffffff and doc.bg == tab.bg and doc.fg == tab.fg
        '''), 'selected Markdown tab did not pick up the window-local document colors')
        assert screen_row('[EOF]') == screen_row('Markdown document') + 1

        nvim.command('edit ' + nvim.funcs.fnameescape(str(second)))
        nvim.command('vsplit')
        nvim.command('redraw!')
        windows = nvim.exec_lua('''
          return vim.tbl_filter(function(w)
            return vim.api.nvim_win_get_config(w.winid).relative == ''
          end, vim.fn.getwininfo())
        ''')
        left = min(windows, key=lambda w: w['wincol'])
        assert left['winbar'] == 1
        assert_no_menu(left['winrow'] - 1, 8)
        assert_no_menu(left['winrow'] + 3, left['wincol'] - 1 + left['width'])
        assert_no_menu(left['winrow'] - 1 + left['winbar'] + left['height'], 8)
        nvim.command('only')
        nvim.command('split')
        nvim.command('redraw!')
        upper = min(nvim.funcs.getwininfo(), key=lambda w: w['winrow'])
        assert_no_menu(upper['winrow'] - 1 + upper['winbar'] + upper['height'], 8)
        nvim.command('only')

        full = root / 'full.txt'
        nvim.command('edit ' + nvim.funcs.fnameescape(str(full)))
        height = nvim.funcs.winheight(0)
        full.write_text('\n'.join(f'doc row {i}' for i in range(1, height)) + '\nfull document last row\n')
        nvim.command('edit!')
        nvim.command('setlocal scrolloff=0')
        nvim.input('ggG')
        wait_for(lambda: nvim.current.window.cursor[0] == height, 'G did not reach the document end')
        assert screen_row('[EOF]') == screen_row('full document last row') + 1

        nvim.command('colorscheme blue')
        nvim.input(' ut')
        picker = "require('snacks.picker.core.picker').get({source='colorschemes'})[1]"
        wait_for(lambda: nvim.exec_lua(f'local p = {picker}; return p and #p.finder.items > 1'),
                 'theme picker did not load its entries')
        nvim.exec_lua(f'''
          local p = {picker}
          local defaults = vim.tbl_filter(function(item) return item.text == 'default' end, p.finder.items)
          assert(#defaults == 1, 'expected exactly one default theme')
          assert(vim.fn.resolve(defaults[1].file) == vim.fn.resolve(vim.fn.stdpath('config') .. '/colors/default.lua'))
        ''')
        nvim.input('default')
        wait_for(lambda: nvim.exec_lua(f'local p = {picker}; return p:current() and p:current().text == "default"'),
                 'default did not match in the palette')
        nvim.input('<CR>')
        wait_for(lambda: nvim.eval('g:colors_name') == 'default' and nvim.exec_lua('return #Snacks.picker.get() == 0'),
                 'choosing default did not load the local theme')

        def tree_row(file):
            nvim.command('redraw!')
            return nvim.exec_lua('''
              local state = require('neo-tree.sources.manager').get_state('filesystem')
              if not state.tree or not state.winid then return end
              local _, line = state.tree:get_node(...)
              local row = line and vim.fn.screenpos(state.winid, line, 1).row
              if row and row > 0 then return row end
            ''', str(file))

        target = root / 'm-tree-target.txt'
        target.write_text('the selected node\n')
        nvim.command('Neotree filesystem show dir=' + nvim.funcs.fnameescape(str(root)))
        row = wait_for(lambda: tree_row(target), 'Neo-tree target was not rendered')
        win = right_click(row - 1, 6)
        assert 'Open' in nvim.api.win_get_buf(win)[0]
        earlier = root / 'a-before-target.txt'
        earlier.write_text('a different node\n')
        refresh = 'require("neo-tree.sources.manager").refresh("filesystem")'
        nvim.exec_lua(refresh)
        wait_for(lambda: tree_row(earlier) and tree_row(target) and tree_row(target) != row,
                 'tree refresh did not move the selected node')
        assert menu() == win
        nvim.input('<CR>')
        wait_for(lambda: nvim.current.buffer.name == str(target), 'Open acted on the old row after Neo-tree refresh')

        nvim.command('Neotree focus')
        row = wait_for(lambda: tree_row(target), 'Neo-tree target could not be selected again')
        right_click(row - 1, 6)
        target.unlink()
        nvim.exec_lua(refresh)
        wait_for(lambda: nvim.exec_lua('''
          local state = require('neo-tree.sources.manager').get_state('filesystem')
          return state.tree and not state.tree:get_node(...)
        ''', str(target)), 'Neo-tree still contains removed target')
        nvim.input('<CR>')
        wait_for(lambda: not menu(), 'menu did not close after choosing the removed target')
        assert nvim.current.buffer.options['filetype'] == 'neo-tree', 'a different tree node was opened'
        print('editor_chrome_ui_spec: OK')
    finally:
        try:
            nvim.command('qa!')
        except (EOFError, OSError):
            pass
