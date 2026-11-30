return {
  {
    "mbbill/undotree",
    cmd = "UndotreeToggle",
    keys = {
      { "<leader>U", "<cmd>UndotreeToggle<cr>", desc = "Local History (Undotree)" },
    },
    config = function()
      -- Focus the undotree window automatically when opened
      vim.g.undotree_SetFocusWhenToggle = 1
      -- Show relative timestamps (e.g., "5 mins ago") like JetBrains Local History
      vim.g.undotree_RelativeTimestamp = 1
    end,
  },
}
