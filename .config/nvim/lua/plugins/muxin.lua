-- Helper to invoke muxim's registered <C-b> keymaps
local function muxim_key(key)
  return function()
    local prefix = vim.fn.mode() == "t" and "<C-\\><C-n><C-b>" or "<C-b>"
    local keys = vim.api.nvim_replace_termcodes(prefix .. key, true, false, true)
    vim.api.nvim_feedkeys(keys, "m", false)
  end
end

-- Search for the current visual selection in terminal scrollback (neovim-killed-tmux style)
local function visual_search(direction)
  return function()
    local saved_reg = vim.fn.getreg('"')
    local saved_type = vim.fn.getregtype('"')
    vim.cmd('noau normal! "vy"')
    local selection = vim.fn.getreg("v")
    vim.fn.setreg('"', saved_reg, saved_type)

    if selection == "" then
      return
    end

    local escaped = vim.fn.escape(selection, "\\/.*$^~[]"):gsub("\n", "\\n")
    vim.fn.setreg("/", escaped)
    vim.opt.hlsearch = true
    vim.cmd("normal! " .. (direction == "?" and "N" or "n"))
  end
end

-- Open file:line:col under cursor from a terminal buffer (neovim-killed-tmux style gf)
local function terminal_gf()
  local cfile = vim.fn.expand("<cfile>")
  if cfile == "" then
    return
  end

  local line_text = vim.api.nvim_get_current_line()
  local _, end_col = line_text:find(vim.pesc(cfile), 1, true)
  local lnum, col = nil, nil
  if end_col then
    local suffix = line_text:sub(end_col + 1)
    local l, c = suffix:match("^:(%d+):(%d+)")
    if l then
      lnum, col = tonumber(l), tonumber(c)
    else
      l = suffix:match("^:(%d+)")
      if l then
        lnum = tonumber(l)
      end
    end
  end

  local target = vim.fn.fnamemodify(cfile, ":p")
  if vim.fn.filereadable(target) == 0 then
    pcall(vim.cmd, "normal! gF")
    return
  end

  -- Open in a regular editor window so the terminal buffer stays intact
  vim.cmd("wincmd p")
  if vim.bo.buftype == "terminal" then
    vim.cmd("tabnew")
  end
  vim.cmd("edit " .. vim.fn.fnameescape(target))
  if lnum then
    pcall(vim.api.nvim_win_set_cursor, 0, { lnum, math.max((col or 1) - 1, 0) })
  end
end

-- Configure terminal buffer options, gf, and search (s + visual / and ?)
local function setup_term_buf(buf)
  if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "terminal" then
    return
  end
  vim.bo[buf].scrollback = 100000
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    vim.wo[win].number = false
    vim.wo[win].relativenumber = false
    vim.wo[win].signcolumn = "no"
  end

  -- Buffer-local mappings so code buffers keep LazyVim's default flash.nvim `s`
  vim.keymap.set("n", "s", "/", { buffer = buf, nowait = true, desc = "Search terminal scrollback" })
  vim.keymap.set("n", "gf", terminal_gf, { buffer = buf, silent = true, desc = "Open file:line under cursor" })
  vim.keymap.set("n", "gF", terminal_gf, { buffer = buf, silent = true, desc = "Open file:line under cursor" })
  vim.keymap.set("x", "/", visual_search("/"), { buffer = buf, silent = true, desc = "Search forward for selection" })
  vim.keymap.set("x", "?", visual_search("?"), { buffer = buf, silent = true, desc = "Search backward for selection" })
end

return {
  {
    "Jonathan-Rowles/muxim",
    lazy = false,
    opts = {},
    config = function(_, opts)
      require("muxim").setup(opts)

      -- <Esc><Esc> exits terminal mode into standard Normal mode
      vim.keymap.set("t", "<Esc><Esc>", "<C-\\><C-n>", { silent = true, desc = "Exit Terminal Mode" })

      vim.api.nvim_create_autocmd("TermOpen", {
        group = vim.api.nvim_create_augroup("MuximNktDefaults", { clear = true }),
        callback = function(ev)
          setup_term_buf(ev.buf)
        end,
      })
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        setup_term_buf(buf)
      end
    end,
    keys = {
      { "<leader>m", group = "muxim" },

      -- Standard <leader>m bindings (consistent across code and terminal Normal mode)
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
