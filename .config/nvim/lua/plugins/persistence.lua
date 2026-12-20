-- LazyVim already sets up persistence.nvim and its <leader>q{s,S,l,d} keys; sessionoptions live in config/options.lua
return {
  "folke/persistence.nvim",
  config = function(_, opts)
    require("persistence").setup(opts)

    -- Drop unnamed scratch buffers so they don't end up in the saved session
    vim.api.nvim_create_autocmd("User", {
      group = vim.api.nvim_create_augroup("UserPersistenceCleanup", { clear = true }),
      pattern = "PersistenceSavePre",
      callback = function()
        for _, buf in ipairs(vim.api.nvim_list_bufs()) do
          if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "" and vim.api.nvim_buf_get_name(buf) == "" then
            pcall(vim.api.nvim_buf_delete, buf, { force = true })
          end
        end
      end,
    })
  end,
  keys = {
    {
      "<leader>qr",
      function()
        require("persistence").save()
        vim.cmd("wall | cq 42")
      end,
      desc = "Restart Neovim and Restore Session",
    },
  },
}
