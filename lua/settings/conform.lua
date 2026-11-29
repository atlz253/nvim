require("conform").setup({
  formatters_by_ft = {
    lua = { "stylua" },
    toml = { "taplo" },
    json = { "prettier" },
    jsonc = { "prettier" },
    html = { "superhtml" },
  },
})
