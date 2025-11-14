-- configs/lsp.lua
-- 完全相容 Neovim 0.12+，不觸發 lspconfig 棄用警告
local M = {}
-- 直接使用 vim.lsp.config，避開 require("lspconfig")
M.lspconfig = vim.lsp.config
local mr = require("mason-registry")

-- 新增：全局 diagnostics 顯示設定
vim.diagnostic.config({
  virtual_text = true,        -- 行內顯示錯誤
  signs = true,               -- 左側標記
  underline = true,           -- 底線
  update_in_insert = false,   -- insert 模式不更新
  severity_sort = true,
})

-- 新增：自訂錯誤標記圖示
local signs = { Error = "✘", Warn = "▲", Hint = "➤", Info = "ℹ" }
for type, icon in pairs(signs) do
  local hl = "DiagnosticSign" .. type
  vim.fn.sign_define(hl, { text = icon, texthl = hl, numhl = hl })
end

-- 預設 LSP 設定
M.nvlsp = rawget(_G, "nvlsp") or {
  on_attach = function(_) end,
  on_init = function(_) end,
  capabilities = vim.lsp.protocol.make_client_capabilities(),
}

-- 新增：擴充 on_attach，加入快捷鍵
local function enhanced_on_attach(client, bufnr)
  -- 先執行你原本的 on_attach
  M.nvlsp.on_attach(client, bufnr)

  local buf_set_keymap = function(...) vim.api.nvim_buf_set_keymap(bufnr, ...) end
  local opts = { noremap = true, silent = true }

  -- 常用 LSP 快捷鍵
  buf_set_keymap('n', 'gd', '<cmd>lua vim.lsp.buf.definition()<CR>', opts)
  buf_set_keymap('n', 'K',  '<cmd>lua vim.lsp.buf.hover()<CR>', opts)
  buf_set_keymap('n', 'gr', '<cmd>lua vim.lsp.buf.references()<CR>', opts)
  buf_set_keymap('n', '<leader>rn', '<cmd>lua vim.lsp.buf.rename()<CR>', opts)
  buf_set_keymap('n', '<leader>e', '<cmd>lua vim.diagnostic.open_float()<CR>', opts)
  buf_set_keymap('n', '[d', '<cmd>lua vim.diagnostic.goto_prev()<CR>', opts)
  buf_set_keymap('n', ']d', '<cmd>lua vim.diagnostic.goto_next()<CR>', opts)
end

-- 覆蓋 M.nvlsp.on_attach 為增強版
M.nvlsp.on_attach = enhanced_on_attach

-- 要安裝的語言
M.ensure_installed = {
  ["*"] = {},
  c = { "ts/c", "clangd" },
  cpp = { "ts/cpp", "clangd" },
  lua = { "lua-language-server" },  -- 正確
  python = { "pyright" },
  javascript = { "tsserver" },
  typescript = { "tsserver" },
}

M.eagerly_installed_langs = { "c", "cpp", "lua", "python" }


-- 主安裝函式
M.ensure_lang_installed = (function()
  local mason_registry_refreshing = true
  mr.refresh(function() mason_registry_refreshing = false end)
  local installing = false
  local installed_langs = {}
  local installing_lang = nil
  local queued_langs = {}
  local show = vim.schedule_wrap(function(fmt, ...)
    vim.notify(string.format(fmt, ...), vim.log.levels.INFO, { title = "LSP" })
  end)
  local show_error = vim.schedule_wrap(function(fmt, ...)
    vim.notify(string.format(fmt, ...), vim.log.levels.ERROR, { title = "LSP" })
  end)
  local function is_treesitter_installed(lang)
    local install_dir = require("nvim-treesitter.configs").get_parser_install_dir()
    if not install_dir then return false end
    local matched = vim.api.nvim_get_runtime_file("parser/" .. lang .. ".so", true) or {}
    for _, path in ipairs(matched) do
      if vim.startswith(vim.fn.fnamemodify(path, ":p"), vim.fn.fnamemodify(install_dir, ":p")) then
        return true
      end
    end
    return false
  end
  -- 檢查 server 是否存在（用 vim.lsp.config）
  local find_lspconfig = (function()
    local cache = {}
    return function(server)
      if cache[server] ~= nil then return cache[server] end
      cache[server] = M.lspconfig[server] and true or nil
      return cache[server]
    end
  end)()
  local function parse_name(name)
    local parts = vim.split(name, "/")
    if #parts == 1 then
      if find_lspconfig(name) then
        local map = require("mason-lspconfig").get_mappings()
        if map.lspconfig_to_package and map.lspconfig_to_package[name] then
          return "mason-lspconfig", map.lspconfig_to_package[name]
        end
        return "lspconfig", name
      end
      local map = require("mason-lspconfig").get_mappings()
      if map.package_to_lspconfig and map.package_to_lspconfig[name] then
        return "mason-lspconfig", name
      end
      if require("nvim-treesitter.parsers").get_parser_configs()[name] then
        return "treesitter", name
      end
      return "mason", name
    end
    local type_matches = { lspconfig = "lspconfig", mason = "mason", ts = "treesitter" }
    if #parts == 2 then
      local t = type_matches[parts[1]]
      if not t then error("Invalid type: " .. parts[1]) end
      if t == "lspconfig" and not find_lspconfig(parts[2]) then
        error("Invalid server: " .. parts[2])
      end
      if t == "treesitter" and not require("nvim-treesitter.parsers").get_parser_configs()[parts[2]] then
        error("Invalid parser: " .. parts[2])
      end
      local map = require("mason-lspconfig").get_mappings()
      if t == "lspconfig" and map.lspconfig_to_package and map.lspconfig_to_package[parts[2]] then
        return "mason-lspconfig", map.lspconfig_to_package[parts[2]]
      end
      if t == "mason" and map.package_to_lspconfig and map.package_to_lspconfig[parts[2]] then
        return "mason-lspconfig", parts[2]
      end
      return t, parts[2]
    end
    error("Invalid format: " .. name)
  end
  local function install_lang(lang, cb)
    local queued_pkgs = {}
    M.ensure_installed[lang] = M.ensure_installed[lang] or {}
    local ts_available = require("nvim-treesitter.parsers").get_parser_configs()[lang:lower()]
    if ts_available then
      local to_add = "ts/" .. lang:lower()
      if not vim.tbl_contains(M.ensure_installed[lang], to_add) then
        table.insert(M.ensure_installed[lang], 1, to_add)
      end
    end
    for _, unparsed in ipairs(M.ensure_installed[lang]) do
      local function describe()
        local t, name = parse_name(unparsed)
        if t == "treesitter" and not is_treesitter_installed(name) then
          return { type = "treesitter", name = name }
        end
        if t == "lspconfig" then
          local function setup()
            M.lspconfig[name].setup({
              on_attach = M.nvlsp.on_attach,
              on_init = M.nvlsp.on_init,
              capabilities = M.nvlsp.capabilities,
            })
          end
          if #queued_pkgs > 0 then
            return { type = "lspconfig", name = name, setup = setup }
          else
            setup()
            return
          end
        end
        local ok, pkg = pcall(mr.get_package, name)
        if ok and pkg and not pkg:is_installed() then
          return { type = "mason", pkg = pkg }
        end
      end
      local d = describe()
      if d then table.insert(queued_pkgs, d) end
    end
    if #queued_pkgs == 0 then if cb then cb() end; return end
    if lang ~= "*" then show("[LSP] Installing %d items for %s...", #queued_pkgs, lang) end
    local function install_pkg(i)
      if i > #queued_pkgs then
        vim.cmd("LspStart")
        if cb then cb() end; return
      end
      local desc = queued_pkgs[i]
      if desc.type == "treesitter" then
        show("[LSP] [%d/%d] Installing Treesitter: %s", i, #queued_pkgs, desc.name)
        vim.cmd("TSInstall " .. desc.name)
        local start = os.clock()
        local function poll()
          if is_treesitter_installed(desc.name) then
            show("[LSP] Treesitter OK: %s", desc.name)
            install_pkg(i + 1)
          elseif os.clock() - start > 8 then
            show_error("[LSP] Timeout: %s", desc.name)
            install_pkg(i + 1)
          else
            vim.defer_fn(poll, 100)
          end
        end
        vim.defer_fn(poll, 100)
        return
      end
      if desc.type == "lspconfig" then
        if desc.setup then desc.setup() end
        vim.schedule(function() install_pkg(i + 1) end)
        return
      end
      local pkg = desc.pkg
      show("[LSP] [%d/%d] Installing Mason: %s", i, #queued_pkgs, pkg.name)
      pkg:install({}, function(success)
        if success then
          installed_langs[lang] = true
          show("[LSP] Installed: %s", pkg.name)
        else
          show_error("[LSP] Failed: %s", pkg.name)
        end
        vim.schedule(function() install_pkg(i + 1) end)
      end)
    end
    install_pkg(1)
  end
  return function(lang)
    for key in pairs(M.ensure_installed) do
      if lang:lower() == key:lower() then lang = key; break end
    end
    if not M.ensure_installed[lang] and not require("nvim-treesitter.parsers").get_parser_configs()[lang:lower()] then
      return
    end
    if installed_langs[lang] or installing_lang == lang or vim.tbl_contains(queued_langs, lang) then return end
    table.insert(queued_langs, lang)
    if not installing then
      local function go()
        if #queued_langs == 0 then installing = false; return end
        if mason_registry_refreshing then return vim.defer_fn(go, 100) end
        installing_lang = table.remove(queued_langs, 1)
        vim.schedule(function()
          install_lang(installing_lang, function()
            installed_langs[installing_lang] = true
            installing_lang = nil
            vim.schedule(go)
          end)
        end)
      end
      installing = true
      vim.schedule(go)
    end
  end
end)()

return M
