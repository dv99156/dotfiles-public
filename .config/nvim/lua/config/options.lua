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
  "folds",
  "globals",
  "help",
  "localoptions",
  "options",
  "tabpages",
  "terminal",
  "winpos",
  "winsize",
} -- Sync unnamed register with system '+' clipboard
vim.opt.clipboard = "unnamedplus"

if vim.fn.has("wsl") == 1 then
  -- Local WSL Ubuntu: use clip.exe / powershell.exe (or win32yank.exe if installed)
  if vim.fn.executable("win32yank.exe") == 1 then
    vim.g.clipboard = {
      name = "win32yank-wsl",
      copy = {
        ["+"] = "win32yank.exe -i --crlf",
        ["*"] = "win32yank.exe -i --crlf",
      },
      paste = {
        ["+"] = "win32yank.exe -o --lf",
        ["*"] = "win32yank.exe -o --lf",
      },
      cache_enabled = 0,
    }
  else
    vim.g.clipboard = {
      name = "WslClipboard",
      copy = {
        ["+"] = "clip.exe",
        ["*"] = "clip.exe",
      },
      paste = {
        ["+"] = 'powershell.exe -NoLogo -NoProfile -c [Console]::Out.Write($(Get-Clipboard -Raw).tostring().replace("`r", ""))',
        ["*"] = 'powershell.exe -NoLogo -NoProfile -c [Console]::Out.Write($(Get-Clipboard -Raw).tostring().replace("`r", ""))',
      },
      cache_enabled = 0,
    }
  end
else
  -- Linux / RHEL / SSH (works even in headless --remote-ui where SSH_TTY is unset on server)
  local osc52 = require("vim.ui.clipboard.osc52")
  vim.g.clipboard = {
    name = "OSC52-Copy-Only",
    copy = {
      ["+"] = osc52.copy("+"),
      ["*"] = osc52.copy("*"),
    },
    paste = {
      ["+"] = function()
        return { vim.fn.split(vim.fn.getreg(""), "\n"), vim.fn.getregtype("") }
      end,
      ["*"] = function()
        return { vim.fn.split(vim.fn.getreg(""), "\n"), vim.fn.getregtype("") }
      end,
    },
  }
end
