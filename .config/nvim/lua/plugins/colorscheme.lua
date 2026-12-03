return {
  {
    "folke/tokyonight.nvim",
    lazy = false,
    priority = 1000,
    opts = {
      style = "night", -- "storm", "moon", "night", or "day"
      transparent = false,
      terminal_colors = true,
      on_colors = function(colors)
        colors.bg = "#0a0b10"
        colors.bg_dark = "#06070a"
        colors.bg_float = "#0a0b10"
        colors.bg_sidebar = "#0a0b10"
        colors.comment = "#7a85b8"
      end,
    },
  },
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = "tokyonight-night",
    },
  },
}
