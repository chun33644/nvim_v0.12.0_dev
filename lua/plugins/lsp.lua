return {
  {
    "neovim/nvim-lspconfig",
    event = "User FilePost",
  },
  {
    "mason-org/mason.nvim",
    cmd = { "Mason", "MasonInstall", "MasonInstallAll", "MasonUpdate" },
  },
  {
    "mason-org/mason-lspconfig.nvim",
    event = "VimEnter",
    dependencies = {
      "neovim/nvim-lspconfig",
      { "mason-org/mason.nvim", opts = {} },
    },
    config = function()
      local lsp = require("configs.lsp")

      -- 啟動通用與預載語言
      lsp.ensure_lang_installed("*")
      for _, lang in ipairs(lsp.eagerly_installed_langs) do
        lsp.ensure_lang_installed(lang)
      end

      -- 自動觸發
      vim.api.nvim_create_autocmd({ "BufReadPost", "FileType" }, {
        pattern = "*",
        callback = function()
          lsp.ensure_lang_installed(vim.bo.filetype)
        end,
      })
    end,
  },
}
