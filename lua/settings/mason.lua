require("mason").setup({})

-- установка отсутствующих пакетов при первичной инициализации редактора
local packages = {
  -- поддержка языка lua
  "lua-language-server",
  "stylua",
  -- поддержка языка toml
  "taplo",
  -- поддержка языка JavaScript
  "tsc",
  "prettier",
  -- поддержка HTML
  "superhtml",
}

local registry = require("mason-registry")

registry.refresh(function()
  for _, name in ipairs(packages) do
    if registry.has_package(name) then
      local package = registry.get_package(name)
      if not package:is_installed() and not package:is_installing() then
        package:install()
      end
    end
  end
end)
