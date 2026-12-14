-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua
-- Add any additional options here
--vim.opA-- ~/.config/nvim/lua/config/options.lua

-- vim.o.shell = vim.fn.exepath("zsh") -- or you
-- if vim.env.SSH_TTY or vim.env.SSH_CONNECTION then
--   local osc52 = require("vim.ui.clipboard.osc52")
--   vim.g.clipboard = {
--     name = "OSC 52",
--     copy = {
--       ["+"] = osc52.copy("+"),
--       ["*"] = osc52.copy("*"),
--     },
--     paste = {
--       ["+"] = function()
--         return { vim.fn.split(vim.fn.getreg(""), "\n"), vim.fn.getregtype("") }
--       end,
--       ["*"] = function()
--         return { vim.fn.split(vim.fn.getreg(""), "\n"), vim.fn.getregtype("") }
--       end,
--     },
--   }
-- end
--
-- vim.opt.clipboard = "unnamedplus"
vim.opt.sessionoptions = {
  "buffers",
  "curdir",
  "folds",
  "globals",
  "help",
  "localoptions",
  "options",
  "tabpages",
  "terminal",
  "winpos",
  "winsize",
}
