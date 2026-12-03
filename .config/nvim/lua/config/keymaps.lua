-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here
vim.keymap.set("n", "<leader>ft", function()
  vim.cmd("terminal " .. vim.fn.expand("/usr/bin/zsh"))
end, { desc = "Terminal (Static Zsh)" })
vim.keymap.set("t", "<esc><esc>", "<C-\\><C-n>")
