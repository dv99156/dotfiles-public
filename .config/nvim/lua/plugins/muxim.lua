-- Invoke muxim's registered <C-b> keymaps from Normal or Terminal mode
local function muxim_key(key)
  return function()
    local prefix = vim.fn.mode() == "t" and "<C-\\><C-n><C-b>" or "<C-b>"
    local keys = vim.api.nvim_replace_termcodes(prefix .. key, true, false, true)
    vim.api.nvim_feedkeys(keys, "m", false)
  end
end

-- Git repos directly in ~ and ~/projects: <leader>ms offers them even with no session running
local function projects()
  local dirs = {}
  for _, pattern in ipairs({ "~/*/.git", "~/projects/*/.git" }) do
    for _, git in ipairs(vim.fn.glob(pattern, true, true)) do
      dirs[#dirs + 1] = vim.fn.fnamemodify(git, ":h")
    end
  end
  return dirs
end

-- Start (or attach to) the session of any folder
local function new_session()
  vim.ui.input({
    prompt = "New session in: ",
    default = vim.fn.getcwd() .. "/",
    completion = "dir",
  }, function(dir)
    if not dir or dir == "" then
      return
    end
    dir = vim.fn.fnamemodify(dir, ":p")
    if vim.fn.isdirectory(dir) == 0 then
      vim.notify("Not a folder: " .. dir, vim.log.levels.ERROR)
      return
    end
    require("muxim.server").open(dir)
  end)
end

return {
  {
    "Jonathan-Rowles/muxim",
    lazy = false,
    opts = { projects = projects },
    keys = {
      { "<leader>m", group = "muxim" },
      { "<leader>ms", muxim_key("s"), desc = "Sessions" },
      { "<leader>mN", new_session, desc = "New Session" },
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
