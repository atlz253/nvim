local executable = vim.fn.has("win32") == 1 and "tsc.cmd" or "tsc"
local project_markers = {
  "tsconfig.json",
  "jsconfig.json",
  "package.json",
  "pnpm-lock.yaml",
  "package-lock.json",
  "yarn.lock",
  "bun.lock",
  "bun.lockb",
}

return {
  cmd = {
    vim.fs.joinpath(vim.fn.stdpath("data"), "mason", "bin", executable),
    "--lsp",
    "--stdio",
  },
  filetypes = { "javascript", "javascriptreact", "typescript", "typescriptreact" },
  root_dir = function(bufnr, on_dir)
    local filename = vim.api.nvim_buf_get_name(bufnr)
    if filename == "" then
      return
    end

    on_dir(
      vim.fs.root(filename, "pnpm-workspace.yaml")
        or vim.fs.root(filename, project_markers)
        or vim.fs.root(filename, ".git")
        or vim.fs.dirname(filename)
    )
  end,
}
