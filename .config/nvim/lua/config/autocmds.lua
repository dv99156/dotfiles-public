-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)
-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")

local function open_term_file_in_editor()
  local cfile = vim.fn.expand("<cfile>")
  if cfile == "" then
    return
  end

  -- Extract optional :line or :line:col suffix (e.g., lua/config/autocmds.lua:42)
  local raw_path, line_num = cfile:match("^(.-):(%d+):?%d*$")
  raw_path = raw_path or cfile

  -- Resolve relative paths against the terminal's live OSC 7 directory
  local term_dir = vim.b.osc7_dir or vim.fn.getcwd(0)
  local full_path = raw_path:sub(1, 1) == "/" and raw_path or (term_dir .. "/" .. raw_path)
  full_path = vim.fn.fnamemodify(full_path, ":p")

  if vim.fn.filereadable(full_path) == 0 then
    vim.notify("File not found: " .. full_path, vim.log.levels.WARN)
    return
  end

  -- Find an existing non-terminal, non-floating window on the current tabpage
  local target_win = nil
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local cfg = vim.api.nvim_win_get_config(win)
    local buf = vim.api.nvim_win_get_buf(win)
    if cfg.relative == "" and vim.bo[buf].buftype == "" then
      target_win = win
      break
    end
  end

  -- If the terminal is the only normal window, open a new split
  if not target_win then
    vim.cmd("topleft vsplit")
    target_win = vim.api.nvim_get_current_win()
  else
    vim.api.nvim_set_current_win(target_win)
  end

  vim.cmd.edit(vim.fn.fnameescape(full_path))
  if line_num then
    pcall(vim.api.nvim_win_set_cursor, target_win, { tonumber(line_num), 0 })
    vim.cmd("normal! zz")
  end
end

local term_group = vim.api.nvim_create_augroup("term_osc7_cwd", { clear = true })

vim.api.nvim_create_autocmd("TermOpen", {
  group = term_group,
  callback = function(ev)
    -- Performance mods: strip editor overhead on terminal buffers
    vim.opt_local.scrollback = 2000
    vim.opt_local.undofile = false
    vim.opt_local.swapfile = false
    vim.opt_local.spell = false
    vim.opt_local.foldmethod = "manual"
    vim.bo[ev.buf].syntax = ""
    pcall(vim.treesitter.stop, ev.buf)

    vim.b[ev.buf].osc7_dir = vim.fn.getcwd(0)

    -- Open filename (and optional :line) under cursor in an adjacent editor window
    vim.keymap.set("n", "gf", open_term_file_in_editor, {
      buffer = ev.buf,
      silent = true,
      desc = "Open file under cursor in adjacent editor window",
    })

    vim.keymap.set("n", "gF", open_term_file_in_editor, {
      buffer = ev.buf,
      silent = true,
      desc = "Open file:line under cursor in adjacent editor window",
    })
  end,
})
vim.api.nvim_create_autocmd("TermOpen", {
  group = vim.api.nvim_create_augroup("OptimizeTerminalPerf", { clear = true }),
  callback = function(ev)
    -- Cap scrollback (default is 10,000; lower to 2,000–5,000 for heavy build logs)
    vim.opt_local.scrollback = 3000
    vim.opt_local.number = false
    vim.opt_local.relativenumber = false
    vim.opt_local.signcolumn = "no"
    vim.opt_local.cursorline = false
    vim.opt_local.spell = false
    vim.opt_local.undofile = false
    vim.opt_local.swapfile = false
    vim.opt_local.bufhidden = "hide"

    -- Disable syntax and Tree-sitter highlighting on the terminal buffer
    vim.bo[ev.buf].syntax = "off"
    pcall(vim.treesitter.stop, ev.buf)

    -- Disable snacks.nvim indent/scope animations on terminal buffers
    vim.b[ev.buf].snacks_indent = false
    vim.b[ev.buf].snacks_scope = false
  end,
})
vim.api.nvim_create_autocmd("TermRequest", {
  group = term_group,
  callback = function(ev)
    local req = ev.data.sequence or ""
    local path = req:match("^\027?%]7;file://[^/]*(/.*)$")
    if not path then
      return
    end

    -- Decode %XX hex sequences back to literal characters
    path = path:gsub("%%(%x%x)", function(hex)
      return string.char(tonumber(hex, 16))
    end)

    if vim.fn.isdirectory(path) == 1 then
      vim.b[ev.buf].osc7_dir = path
      if vim.api.nvim_get_current_buf() == ev.buf then
        vim.cmd.lcd(vim.fn.fnameescape(path))
      end
      vim.cmd("redrawstatus")
      pcall(function()
        require("lualine").refresh({ place = { "statusline" } })
      end)
    end
  end,
})
-- Continuously persist session layout as buffers, splits, tabs, or cwd change
local session_save_timer = vim.uv.new_timer()

vim.api.nvim_create_autocmd({ "BufAdd", "BufDelete", "WinNew", "WinClosed", "TabNew", "TabClosed", "DirChanged" }, {
  group = vim.api.nvim_create_augroup("AutoSavePersistenceSession", { clear = true }),
  callback = function()
    -- Skip saving when on the Snacks/Alpha dashboard or when no real file buffers are open
    if vim.bo.filetype == "snacks_dashboard" or vim.bo.filetype == "alpha" then
      return
    end
    local listed = vim.fn.getbufinfo({ buflisted = 1 })
    if #listed == 0 or (#listed == 1 and listed[1].name == "") then
      return
    end

    session_save_timer:stop()
    session_save_timer:start(
      500,
      0,
      vim.schedule_wrap(function()
        local ok, persistence = pcall(require, "persistence")
        if ok then
          persistence.save()
        end
      end)
    )
  end,
})
vim.api.nvim_create_autocmd({ "BufWritePost", "WinClosed" }, {
  group = vim.api.nvim_create_augroup("AutoSavePersistenceSession", { clear = true }),
  callback = function()
    if vim.g.switching_project or vim.fn.argc() > 0 then
      return
    end
    local cwd = vim.fn.getcwd()
    local has_project_buf = false
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted and vim.bo[buf].buftype == "" then
        local name = vim.api.nvim_buf_get_name(buf)
        if name ~= "" and name:find(cwd, 1, true) == 1 then
          has_project_buf = true
          break
        end
      end
    end
    if has_project_buf then
      require("persistence").save()
    end
  end,
})

-- Terminal output is hard-wrapped into separate buffer rows at the terminal width.
-- When yanking from a terminal, rejoin rows that fill the full width (soft-wrapped)
-- so pasted text keeps its original long lines instead of gaining line breaks.
vim.api.nvim_create_autocmd("TextYankPost", {
  group = vim.api.nvim_create_augroup("term_unwrap_yank", { clear = true }),
  callback = function(ev)
    local buf = ev.buf
    local e = vim.v.event
    if vim.bo[buf].buftype ~= "terminal" or e.operator ~= "y" or e.regtype:sub(1, 1) == "\22" then
      return
    end
    local win = vim.api.nvim_get_current_win()
    local info = vim.fn.getwininfo(win)[1]
    local cols = info.width - info.textoff
    local srow = vim.api.nvim_buf_get_mark(buf, "[")[1]
    local erow = vim.api.nvim_buf_get_mark(buf, "]")[1]
    local rows = vim.api.nvim_buf_get_lines(buf, srow - 1, erow, false)
    if #rows == 0 then
      return
    end
    -- The pty width can lag the window width, so infer it from the widest nearby row
    local widest = 0
    for _, l in ipairs(vim.api.nvim_buf_get_lines(buf, math.max(srow - 200, 0), erow + 200, false)) do
      widest = math.max(widest, vim.fn.strdisplaywidth(l))
    end
    cols = math.min(cols, widest)
    if cols == 0 then
      return
    end
    local out, changed = { e.regcontents[1] }, false
    for i = 2, #e.regcontents do
      if rows[i - 1] and vim.fn.strdisplaywidth(rows[i - 1]) >= cols then
        out[#out] = out[#out] .. e.regcontents[i]
        changed = true
      else
        out[#out + 1] = e.regcontents[i]
      end
    end
    if not changed then
      return
    end
    local regtype = e.regtype == "V" and "V" or "v"
    vim.fn.setreg(e.regname ~= "" and e.regname or '"', out, regtype)
    if e.regname == "" and vim.o.clipboard:find("unnamedplus") then
      vim.fn.setreg("+", out, regtype)
    end
  end,
})
