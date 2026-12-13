-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here
--
vim.keymap.set("n", "<leader>qr", function()
  require("persistence").save()
  vim.cmd("wall | cq 42")
end, { desc = "Restart Neovim and Restore Session" })
