-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua
-- Add any additional options here
--vim.opA-- ~/.config/nvim/lua/config/options.lua
vim.o.shell = vim.fn.executable("zsh") == 1 and "zsh" or "/bin/sh"
