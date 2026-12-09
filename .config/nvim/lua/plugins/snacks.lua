return {
  "folke/snacks.nvim",
  priority = 1000,
  lazy = false,
  opts = {},
  config = function(_, opts)
    local Snacks = require("snacks")
    Snacks.setup(opts)

    local orig_blend = Snacks.util.blend
    Snacks.util.blend = function(fg, bg, alpha)
      fg = fg or Snacks.util.color("Normal", "fg") or "#c0caf5"
      bg = bg or Snacks.util.color("Normal", "bg") or "#1a1b26"
      return orig_blend(fg, bg, alpha)
    end
  end,
}
