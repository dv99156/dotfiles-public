-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua

-- Allow Windows Terminal's Ctrl+Shift+V bracketed paste in Normal and Visual modes
vim.keymap.set("n", "<C-S-v>", "i<C-S-v><Esc>", { remap = true, desc = "Paste from Windows clipboard" })
vim.keymap.set("v", "<C-S-v>", "c<C-S-v><Esc>", { remap = true, desc = "Replace selection with Windows clipboard" })

-- <Esc><Esc> exits terminal mode into standard Normal mode
vim.keymap.set("t", "<Esc><Esc>", "<C-\\><C-n>", { silent = true, desc = "Exit Terminal Mode" })

vim.keymap.set("n", "<C-w>J", function()
  if vim.fn.tabpagenr("$") == 1 then
    return
  end
  local buf = vim.api.nvim_get_current_buf()
  vim.cmd("tabclose | vsplit | buffer " .. buf)
end, { desc = "Move current tab into split on previous tab" })

local zoom_restore = nil
vim.keymap.set({ "n", "t" }, "<C-w>z", function()
  if vim.bo.buftype == "terminal" then
    vim.cmd("stopinsert")
  end
  if zoom_restore then
    vim.cmd(zoom_restore)
    zoom_restore = nil
  else
    zoom_restore = vim.fn.winrestcmd()
    vim.cmd("wincmd _ | wincmd |")
  end
end, { desc = "Toggle pane zoom" })
