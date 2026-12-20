return {
  {
    "nvim-lualine/lualine.nvim",
    opts = function(_, opts)
      -- Throttle statusline redraws so fast terminal output doesn't spike CPU
      opts.options = opts.options or {}
      opts.options.refresh = {
        statusline = 500,
        tabline = 1000,
        winbar = 1000,
      }

      -- Show the terminal's live OSC 7 directory, or the file path for normal buffers
      opts.sections = opts.sections or {}
      opts.sections.lualine_c = {
        {
          function()
            if vim.bo.buftype == "terminal" then
              local cwd = vim.b.osc7_dir or vim.fn.getcwd(0)
              return " " .. vim.fn.fnamemodify(cwd, ":~")
            end
            local path = vim.fn.expand("%:.")
            return path == "" and "[No Name]" or path
          end,
        },
      }
    end,
  },
}
