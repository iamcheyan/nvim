-- Standard LSP setup.
-- Replaces LazyVim's `opts.servers` convention (previously in plugins/python.lua)
-- with explicit lspconfig + mason + mason-lspconfig, and registers all LSP
-- keymaps via LspAttach. Keeps the exact same servers: lua_ls + basedpyright.
local ui = require("config.ui_language")
return {
  -- Mason: portable package manager for LSP servers and CLI tools. Installing
  -- through mason keeps the config machine-independent: tools land in
  -- stdpath("data")/mason and mason prepends that bin directory to PATH, so
  -- nothing depends on a distro package or an absolute tool path.
  {
    "mason-org/mason.nvim",
    cmd = "Mason",
    keys = { { "<leader>cm", "<cmd>Mason<cr>", desc = ui.t("Mason") } },
    build = ":MasonUpdate",
    config = function()
      require("mason").setup()

      -- Mason installs the language servers used below.
    end,
  },

  -- mason-lspconfig: bridge mason <-> lspconfig and install the servers below.
  -- Fully self-contained: keymaps, inlay hints, code lens and LSP folds are all
  -- wired in our on_attach (no LazyVim lsp spec needed).
  {
    "mason-org/mason-lspconfig.nvim",
    dependencies = { "mason.nvim", "neovim/nvim-lspconfig" },
    opts = {
      ensure_installed = { "basedpyright", "lua_ls" },
      automatic_enable = false,
    },
    config = function(_, opts)
      -- on_attach: register LSP keymaps (previously from LazyVim lsp/keymaps.lua).
      -- Signs and underlines come from the global vim.diagnostic.config in
      -- config/options.lua. This callback does not hide them.
      local on_attach = function(client, bufnr)
        -- LSP-powered 'gq' formatting (replaces LazyVim's formatexpr).
        if client.server_capabilities.documentFormattingProvider then
          vim.bo[bufnr].formatexpr = "v:lua.vim.lsp.formatexpr()"
        end

        local caps = client.server_capabilities or {}
        local set = function(lhs, rhs, desc, mode)
          vim.keymap.set(mode or "n", lhs, rhs, { buffer = bufnr, noremap = true, silent = true, desc = ui.t(desc) })
        end

        if caps.definitionProvider then
          set("gd", function()
            if not require("config.reference").open_current() then vim.lsp.buf.definition() end
          end, "Open code reference or go to LSP definition")
        end
        if caps.declarationProvider then
          set("gD", vim.lsp.buf.declaration, "Goto Declaration")
        end
        set("K", function()
          local function fallback()
            local ok, hover = pcall(require, "hover")
            if ok then
              hover.open()
            else
              vim.lsp.buf.hover()
            end
          end
          if require("config.reference").preview_current(fallback) then return end
          fallback()
        end, "Preview code reference or show hover")
        if caps.implementationProvider then
          set("gI", vim.lsp.buf.implementation, "Goto Implementation")
        end
        if caps.typeDefinitionProvider then
          set("gy", vim.lsp.buf.type_definition, "Goto Type Definition")
        end
        if caps.signatureHelpProvider then
          set("gK", vim.lsp.buf.signature_help, "Signature Help")
          -- <C-k> stays the digraph key. Signature help uses Ctrl-Shift-k.
          set("<C-S-k>", vim.lsp.buf.signature_help, "Signature Help", "i")
        end
        if caps.codeActionProvider then
          set("<leader>ca", vim.lsp.buf.code_action, "Code Action", { "n", "x" })
        end
        if caps.renameProvider then
          set("<leader>cr", vim.lsp.buf.rename, "Rename")
        end

        -- Snacks-backed keymaps (snacks is retained; guarded so they never error).
        local snacks_ok, Snacks = pcall(require, "snacks")
        if snacks_ok then
          set("<leader>cl", function()
            Snacks.picker.lsp_config()
          end, "Lsp Info")
          set("<leader>cR", function()
            Snacks.rename.rename_file()
          end, "Rename File")
          if Snacks.words and Snacks.words.is_enabled() then
            set("]]", function()
              Snacks.words.jump(vim.v.count1)
            end, "Next Reference")
            set("[[", function()
              Snacks.words.jump(-vim.v.count1)
            end, "Prev Reference")
            set("<a-n>", function()
              Snacks.words.jump(vim.v.count1, true)
            end, "Next Reference")
            set("<a-p>", function()
              Snacks.words.jump(-vim.v.count1, true)
            end, "Prev Reference")
          end
        end

        -- organize imports (source action)
        set("<leader>co", function()
          vim.lsp.buf.code_action({ context = { only = { "source.organizeImports" } }, apply = true })
        end, "Organize Imports")

        -- inlay hints (LazyVim parity)
        if client:supports_method("textDocument/inlayHint", { bufnr = bufnr }) then
          vim.lsp.inlay_hint.enable(true, { bufnr = bufnr })
        end

        -- Folds belong to nvim-ufo. Do not switch foldmethod to the LSP expr.

        -- code lens
        if client:supports_method("textDocument/codeLens", { bufnr = bufnr }) then
          vim.lsp.codelens.enable(true, { bufnr = bufnr })
        end

        -- Neovim's built-in grn/grr/gra/gri maps stay. <leader>cr / <leader>ca / gI
        -- are the leader-prefixed copies used by this config.
      end

      ui.on_change("lsp_keymap_language", function()
        for _, buf in ipairs(vim.api.nvim_list_bufs()) do
          if vim.api.nvim_buf_is_loaded(buf) then
            for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf })) do on_attach(client, buf) end
          end
        end
      end)
      -- Register + enable servers via the native LSP API (Nvim 0.11+).
      -- The legacy `lspconfig.<srv>.setup()` path is deprecated and now throws
      -- on Neovim >= 0.11, so we use vim.lsp.config() + vim.lsp.enable().
      require("mason-lspconfig").setup(opts)

      -- lua_ls (Neovim Lua)
      vim.lsp.config("lua_ls", {
        on_attach = on_attach,
        settings = {
          Lua = {
            diagnostics = { globals = { "vim" } },
            workspace = {
              checkThirdParty = false,
              library = vim.api.nvim_get_runtime_file("", true),
            },
            codeLens = { enable = true },
            completion = { callSnippet = "Replace" },
            doc = { privateName = { "^_" } },
            hint = {
              enable = true,
              setType = false,
              paramType = true,
              paramName = "Disable",
              semicolon = "Disable",
              arrayIndex = "Disable",
            },
          },
        },
      })
      vim.lsp.enable("lua_ls")

      -- basedpyright (Python)
      vim.lsp.config("basedpyright", {
        on_attach = on_attach,
        settings = {
          basedpyright = {
            analysis = {
              exclude = { "**/venv/**", "**/__pycache__/**", "**/.pytest_cache/**" },
              typeCheckingMode = "off",
              diagnosticMode = "openFilesOnly",
              autoSearchPaths = true,
              useLibraryCodeForTypes = true,
              reportMissingImports = false,
            },
          },
        },
      })
      vim.lsp.enable("basedpyright")
    end,
  },
}
