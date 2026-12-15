-- ~/.config/nvim/lua/plugins/persistence.lua

local function resolve_project_root(dir)
  if not dir or dir == "" then
    return nil
  end
  return vim.fs.root(dir, ".git")
    or vim.fs.root(dir, { "pyproject.toml", "package.json", "go.mod", "Cargo.toml", "Makefile" })
    or dir
end

local function close_all_terminals()
  -- 1. If muxim is loaded, close/reset its managed terminals first
  local ok_muxim, muxim = pcall(require, "muxim")
  if ok_muxim then
    if type(muxim.close_all) == "function" then
      pcall(muxim.close_all)
    elseif type(muxim.kill_all) == "function" then
      pcall(muxim.kill_all)
    end
  end

  -- 2. Swap any window currently displaying a terminal to a temporary scratch buffer
  --    so Neovim never blocks closing with "Cannot close last window"
  local scratch = vim.api.nvim_create_buf(false, true)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) then
      local buf = vim.api.nvim_win_get_buf(win)
      if vim.bo[buf].buftype == "terminal" then
        pcall(vim.api.nvim_win_set_buf, win, scratch)
      end
    end
  end

  -- 3. Stop all terminal job channels and force-delete every terminal buffer
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) and buf ~= scratch then
      if vim.bo[buf].buftype == "terminal" then
        local chan = vim.bo[buf].channel
        if chan and chan > 0 then
          pcall(vim.fn.jobstop, chan)
        end
        pcall(vim.api.nvim_buf_delete, buf, { force = true })
      end
    end
  end

  return scratch
end

local function switch_project(dir)
  local root = resolve_project_root(dir)
  if not root or vim.fn.getcwd() == root then
    return
  end

  vim.g.switching_project = true

  -- 1. Save outgoing session while cwd and buffers still belong to the old project
  local ok_persist, persistence = pcall(require, "persistence")
  if ok_persist then
    persistence.save()
  end

  -- 2. Kill all terminals (muxim + Snacks.terminal + raw :terminal)
  local scratch = close_all_terminals()

  -- 3. Wipe all remaining listed file buffers from the outgoing project
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) and buf ~= scratch and vim.bo[buf].buflisted then
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
  end

  -- 4. Collapse split windows down to one clean window before restoring layout
  local wins = vim.api.nvim_list_wins()
  for i = 2, #wins do
    if vim.api.nvim_win_is_valid(wins[i]) then
      pcall(vim.api.nvim_win_close, wins[i], true)
    end
  end

  -- 5. Change working directory to the resolved .git root
  vim.fn.chdir(root)

  -- 6. Load target project's session, or open file picker if no session exists yet
  if ok_persist then
    local session_file = persistence.current()
    if vim.fn.filereadable(session_file) == 1 then
      persistence.load()
    elseif package.loaded["snacks"] then
      Snacks.picker.files({ cwd = root })
    end
  end

  -- 7. Remove temporary scratch buffer once real buffers exist
  if vim.api.nvim_buf_is_valid(scratch) and #vim.api.nvim_list_bufs() > 1 then
    pcall(vim.api.nvim_buf_delete, scratch, { force = true })
  end

  -- 8. Re-enable autosave after the incoming buffers settle
  vim.defer_fn(function()
    vim.g.switching_project = false
  end, 150)
end

return {
  {
    "folke/persistence.nvim",
    event = "BufReadPre",
    opts = {
      dir = vim.fn.stdpath("state") .. "/sessions/",
      need = 1,
      branch = false,
    },
    config = function(_, opts)
      require("persistence").setup(opts)

      -- Enforce clean sessionoptions so options, localoptions, and terminals are never saved
      vim.opt.sessionoptions = {
        "buffers",
        "folds",
        "globals",
        "help",
        "tabpages",
        "winsize",
      }

      -- Debounced autosave guarded against project switches and CLI file arguments
      local save_timer = vim.uv.new_timer()
      vim.api.nvim_create_autocmd({ "BufWritePost", "WinClosed" }, {
        group = vim.api.nvim_create_augroup("AutoSavePersistenceSession", { clear = true }),
        callback = function()
          if vim.g.switching_project or vim.fn.argc() > 0 then
            return
          end
          save_timer:stop()
          save_timer:start(
            300,
            0,
            vim.schedule_wrap(function()
              if vim.g.switching_project then
                return
              end
              local cwd = vim.fn.getcwd()
              for _, buf in ipairs(vim.api.nvim_list_bufs()) do
                if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted and vim.bo[buf].buftype == "" then
                  local name = vim.api.nvim_buf_get_name(buf)
                  if name ~= "" and name:find(cwd, 1, true) == 1 then
                    require("persistence").save()
                    return
                  end
                end
              end
            end)
          )
        end,
      })
    end,
    keys = {
      {
        "<leader>fp",
        function()
          Snacks.picker.projects({
            confirm = function(picker, item)
              picker:close()
              if item then
                switch_project(item.file or item.cwd)
              end
            end,
          })
        end,
        desc = "Switch Project (Isolated Session)",
      },
      {
        "<leader>qs",
        function()
          require("persistence").load()
        end,
        desc = "Restore Session",
      },
      {
        "<leader>qS",
        function()
          require("persistence").select()
        end,
        desc = "Select Session",
      },
      {
        "<leader>ql",
        function()
          require("persistence").load({ last = true })
        end,
        desc = "Restore Last Session",
      },
      {
        "<leader>qd",
        function()
          require("persistence").stop()
        end,
        desc = "Don't Save Current Session",
      },
      {
        "<leader>qr",
        function()
          require("persistence").save()
          vim.cmd("silent! wall")
          vim.cmd("cq 42")
        end,
        desc = "Save & Restart Neovim (exit 42)",
      },
    },
  },
}
