-- Invoke muxim's registered <C-b> keymaps from Normal or Terminal mode
local function muxim_key(key)
  return function()
    local prefix = vim.fn.mode() == "t" and "<C-\\><C-n><C-b>" or "<C-b>"
    local keys = vim.api.nvim_replace_termcodes(prefix .. key, true, false, true)
    vim.api.nvim_feedkeys(keys, "m", false)
  end
end

return {
  {
    "Jonathan-Rowles/muxim",
    lazy = false,
    opts = {},
    keys = {
      { "<leader>m", group = "muxim" },
      { "<leader>ms", muxim_key("s"), desc = "Sessions" },
      { "<leader>mw", muxim_key("w"), desc = "Windows" },
      { "<leader>mc", muxim_key("c"), desc = "New Terminal Window" },
      { "<leader>mt", muxim_key("t"), desc = "Toggle Terminal" },
      { "<leader>ma", muxim_key("a"), desc = "Agent Drawer" },
      { "<leader>mz", muxim_key("z"), desc = "Zoom Pane" },
      { "<leader>m?", muxim_key("?"), desc = "Cheatsheet" },
      { "<leader>md", "<cmd>detach<cr>", desc = "Detach Session" },
      {
        "<leader>mx",
        function()
          require("muxim").close_pane()
        end,
        desc = "Close Pane",
      },
      {
        "<leader>mX",
        function()
          require("muxim").close_tab()
        end,
        desc = "Close Tab",
      },
      { "<leader>mn", "<cmd>tabnext<cr>", desc = "Next Window" },
      { "<leader>mp", "<cmd>tabprevious<cr>", desc = "Previous Window" },
    },
  },
}
