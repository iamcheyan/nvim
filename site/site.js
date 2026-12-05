/* Mobile nav toggle and theme switch. Two small behaviours, no framework. */

(function () {
  'use strict';

  var root = document.documentElement;
  var translations = {
    'zh-CN': {
      'nav-install': '安装', 'nav-learn': '学习', 'nav-plugins': '插件',
      'nav-changes': '最近改动', 'nav-search': '⌕搜索', 'skip': '跳到内容',
      'language-label': '语言', 'theme-label': '切换明暗主题', 'menu': '菜单',
      'repository': '仓库', 'issues': '问题反馈', 'tagline': '一套完整、可直接运行的 Neovim 配置',
      'search-placeholder': '搜索插件、按键、指南…（按 / 聚焦）', 'search-label': '站内搜索',
      'search-hints-title': '可以搜什么', 'search-hint-plugin': '插件名，例如 gitsigns、treesitter',
      'search-hint-key': '按键，例如 <leader>gd、Ctrl-n', 'search-hint-concept': '概念，例如多光标、折叠、剪贴板',
      'search-hint-page': '页面标题，例如安装与更新', 'empty-result': '没有匹配项',
      'pages-searchable': ' 个页面可搜索', 'result-count': ' 个结果（最多显示 40）'
    },
    en: {
      'nav-install': 'Install', 'nav-learn': 'Learn', 'nav-plugins': 'Plugins',
      'nav-changes': 'Changes', 'nav-search': '⌕Search', 'skip': 'Skip to content',
      'language-label': 'Language', 'theme-label': 'Toggle light/dark theme', 'menu': 'Menu',
      'repository': 'Repository', 'issues': 'Issues', 'tagline': 'A complete, ready-to-use Neovim configuration',
      'search-placeholder': 'Search plugins, keymaps, guides… (press / to focus)', 'search-label': 'Site search',
      'search-hints-title': 'What you can search', 'search-hint-plugin': 'Plugin names, such as gitsigns or treesitter',
      'search-hint-key': 'Keymaps, such as <leader>gd or Ctrl-n', 'search-hint-concept': 'Concepts, such as multicursor, folding, clipboard',
      'search-hint-page': 'Page titles, such as Install and update', 'empty-result': 'No matches',
      'pages-searchable': ' pages searchable', 'result-count': ' results (up to 40)'
    },
    ja: {
      'nav-install': 'インストール', 'nav-learn': '学習', 'nav-plugins': 'プラグイン',
      'nav-changes': '更新履歴', 'nav-search': '⌕検索', 'skip': '本文へ移動',
      'language-label': '言語', 'theme-label': '明暗テーマを切り替え', 'menu': 'メニュー',
      'repository': 'リポジトリ', 'issues': '問題を報告', 'tagline': 'すぐに使える Neovim 設定一式',
      'search-placeholder': 'プラグイン、キー、ガイドを検索…（/ キーでフォーカス）', 'search-label': 'サイト内検索',
      'search-hints-title': '検索できる内容', 'search-hint-plugin': 'プラグイン名（gitsigns、treesitter など）',
      'search-hint-key': 'キー（<leader>gd、Ctrl-n など）', 'search-hint-concept': '概念（マルチカーソル、折りたたみ、クリップボードなど）',
      'search-hint-page': 'ページタイトル（インストールと更新 など）', 'empty-result': '一致する項目はありません',
      'pages-searchable': ' ページを検索できます', 'result-count': ' 件（最大40件）'
    }
  };
  var localeSelect = document.getElementById('locale-select');
  var locale = 'zh-CN';
  try {
    var savedLocale = localStorage.getItem('nvim-locale');
    if (translations[savedLocale]) locale = savedLocale;
  } catch (e) {}
  function applyLocale(value) {
    locale = translations[value] ? value : 'zh-CN';
    var messages = translations[locale];
    root.setAttribute('data-locale', locale);
    root.setAttribute('lang', locale);
    document.querySelectorAll('[data-i18n]').forEach(function (node) {
      var key = node.getAttribute('data-i18n');
      if (messages[key]) node.textContent = messages[key];
    });
    document.querySelectorAll('[data-i18n-aria]').forEach(function (node) {
      var key = node.getAttribute('data-i18n-aria');
      if (messages[key]) node.setAttribute('aria-label', messages[key]);
    });
    document.querySelectorAll('[data-i18n-placeholder]').forEach(function (node) {
      var key = node.getAttribute('data-i18n-placeholder');
      if (messages[key]) node.setAttribute('placeholder', messages[key]);
    });
    if (localeSelect) localeSelect.value = locale;
    try { localStorage.setItem('nvim-locale', locale); } catch (e) {}
    return messages;
  }
  var messages = applyLocale(locale);
  if (localeSelect) localeSelect.addEventListener('change', function () {
    messages = applyLocale(localeSelect.value);
  });

  // --- theme -------------------------------------------------------------
  // Dark is the default for a terminal tool; the choice is remembered.
  var stored = null;
  try { stored = localStorage.getItem('nvim-theme'); } catch (e) {}
  if (stored === 'light' || stored === 'dark') {
    root.setAttribute('data-theme', stored);
  }

  var themeBtn = document.getElementById('theme-btn');
  if (themeBtn) {
    themeBtn.addEventListener('click', function () {
      var next = root.getAttribute('data-theme') === 'light' ? 'dark' : 'light';
      root.setAttribute('data-theme', next);
      try { localStorage.setItem('nvim-theme', next); } catch (e) {}
    });
  }

  // --- mobile navigation -------------------------------------------------
  var navBtn = document.getElementById('nav-btn');
  var nav = document.getElementById('site-nav');
  if (navBtn && nav) {
    navBtn.addEventListener('click', function () {
      var open = nav.classList.toggle('open');
      navBtn.setAttribute('aria-expanded', open ? 'true' : 'false');
    });
    // Following a link should not leave the menu covering the page.
    nav.addEventListener('click', function (event) {
      if (event.target.closest('a') && nav.classList.contains('open')) {
        nav.classList.remove('open');
        navBtn.setAttribute('aria-expanded', 'false');
      }
    });
  }

  // --- sidebar filter ----------------------------------------------------
  // Filters the items in the sidebar, hiding groups that match nothing.
  var filterInputs = document.querySelectorAll('.side-filter');
  Array.prototype.forEach.call(filterInputs, function (input) {
    var side = input.closest('.side');
    if (!side) return;
    var clear = side.querySelector('.side-clear');
    var groups = side.querySelectorAll('.side-group');
    var items = side.querySelectorAll('[data-side-item]');

    function apply() {
      var query = input.value.trim().toLowerCase();
      var hits = 0;

      Array.prototype.forEach.call(items, function (item) {
        var hay = item.getAttribute('data-label') || item.textContent || '';
        var match = query === '' || hay.indexOf(query) !== -1;
        item.hidden = !match;
        if (match) hits += 1;
      });

      // Hide a group when nothing inside it matches.
      Array.prototype.forEach.call(groups, function (group) {
        var own = group.querySelectorAll('[data-side-item]');
        var shown = Array.prototype.filter.call(own, function (i) { return !i.hidden; });
        group.hidden = query !== '' && shown.length === 0;
        // While filtering, force groups open so matches are visible.
        if (query !== '') {
          group.classList.add('open');
        }
      });

      if (clear) clear.hidden = query === '';

      var empty = side.querySelector('.side-empty');
      if (query !== '' && hits === 0) {
        if (!empty) {
          empty = document.createElement('p');
          empty.className = 'side-empty';
          empty.textContent = messages['empty-result'];
          side.appendChild(empty);
        }
        empty.hidden = false;
      } else if (empty) {
        empty.hidden = true;
      }
    }

    input.addEventListener('input', apply);
    if (clear) {
      clear.addEventListener('click', function () {
        input.value = '';
        apply();
        input.focus();
      });
    }
    // "/" focuses the sidebar filter, the way it focuses search elsewhere.
    input.addEventListener('keydown', function (event) {
      if (event.key === 'Escape') {
        input.value = '';
        apply();
        input.blur();
      }
    });
  });

  // --- sidebar group collapse --------------------------------------------
  // Each group header is a button; clicking toggles its item list.
  var heads = document.querySelectorAll('.side-head');
  Array.prototype.forEach.call(heads, function (head) {
    if (!head.classList.contains('side-head')) return;
    var group = head.closest('.side-group');
    if (!group) return;
    head.addEventListener('click', function () {
      var open = group.classList.toggle('open');
      head.setAttribute('aria-expanded', open ? 'true' : 'false');
    });
  });

  // "/" focuses the sidebar filter when nothing else is being typed into.
  document.addEventListener('keydown', function (event) {
    var tag = (event.target.tagName || '').toLowerCase();
    if (tag === 'input' || tag === 'textarea') return;
    if (event.key === '/' && !event.metaKey && !event.ctrlKey) {
      var box = document.querySelector('.side-filter');
      if (box) {
        event.preventDefault();
        box.focus();
        box.select();
      }
    }
  });

  // --- site-wide search --------------------------------------------------
  var dataEl = document.getElementById('search-data');
  if (dataEl) {
    var docs = [];
    try { docs = JSON.parse(dataEl.textContent); } catch (e) { docs = []; }

    var input = document.getElementById('site-search');
    var results = document.getElementById('search-results');
    var meta = document.getElementById('search-meta');

    function score(doc, q) {
      var title = doc.t.toLowerCase();
      var body = (doc.s || '').toLowerCase();
      var i = title.indexOf(q);
      if (i === 0) return 100;
      if (i > 0) return 70;
      if (body.indexOf(q) !== -1) return 30;
      return 0;
    }

    function render(q) {
      q = q.trim().toLowerCase();
      var hints = document.getElementById('search-hints');
      if (q === '') {
        results.innerHTML = '';
        if (meta) meta.textContent = docs.length + messages['pages-searchable'];
        if (hints) hints.hidden = false;
        return;
      }
      if (hints) hints.hidden = true;
      var scored = [];
      docs.forEach(function (d) {
        var v = score(d, q);
        if (v > 0) scored.push({ d: d, v: v });
      });
      scored.sort(function (a, b) { return b.v - a.v; });
      var top = scored.slice(0, 40);

      if (meta) meta.textContent = top.length
        ? top.length + messages['result-count']
        : messages['empty-result'];

      results.innerHTML = top.map(function (hit) {
        var d = hit.d;
        return '<a class="hit" href="' + d.u + '">'
          + '<span class="hit-kind">' + (d.k || '') + '</span>'
          + '<strong>' + d.t + '</strong>'
          + '<em>' + (d.s || '') + '</em>'
          + '</a>';
      }).join('');
    }

    if (input) {
      var last = '';
      input.addEventListener('input', function () {
        var v = input.value;
        if (v === last) return;
        last = v;
        render(v);
      });
      render(input.value || '');
    }

    document.addEventListener('keydown', function (event) {
      if (event.key === '/' && !event.metaKey && !event.ctrlKey) {
        var tag = (event.target.tagName || '').toLowerCase();
        if (tag === 'input' || tag === 'textarea') return;
        if (input) { event.preventDefault(); input.focus(); input.select(); }
      }
    });
  }
})();
