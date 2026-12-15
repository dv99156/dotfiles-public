-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here
--
vim.keymap.set("n", "<leader>qr", function()
  require("persistence").save()
  vim.cmd("wall | cq 42")
end, { desc = "Restart Neovim and Restore Session" })
---- Allow Windows Terminal's Ctrl+Shift+V bracketed paste in Normal and Visual modes
vim.keymap.set("n", "<C-S-v>", "i<C-S-v><Esc>", { remap = true, desc = "Paste from Windows clipboard" })
vim.keymap.set("v", "<C-S-v>", "c<C-S-v><Esc>", { remap = true, desc = "Replace selection with Windows clipboard" })
