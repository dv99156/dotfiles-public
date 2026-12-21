-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua

-- Transparent background --------------------------------------------------------------------------------------------

local function set_transparent_bg()
  for _, group in ipairs({ "Normal", "NormalNC", "NormalFloat", "SignColumn", "EndOfBuffer" }) do
    -- nvim_set_hl replaces the whole group: start from its current attributes so the text color survives
    -- (bat's default text color comes from Normal)
    local hl = vim.api.nvim_get_hl(0, { name = group, link = false })
    hl.bg, hl.ctermbg = nil, nil
    vim.api.nvim_set_hl(0, group, hl)
  end
end

-- Keep bat's theme generated from the live colors (written only when they change)
local function sync_bat_theme()
  pcall(function()
    require("config.bat_theme").write()
  end)
end

set_transparent_bg()
sync_bat_theme()
vim.api.nvim_create_autocmd("ColorScheme", {
  group = vim.api.nvim_create_augroup("user_colors", { clear = true }),
  callback = function()
    set_transparent_bg()
    sync_bat_theme()
  end,
})

-- Terminal buffers --------------------------------------------------------------------------------------------------

-- Open file[:line[:col]] under the cursor in an adjacent editor window, resolving
-- relative paths against the terminal's live OSC 7 directory
local function open_term_file_in_editor()
  local cfile = vim.fn.expand("<cfile>")
  if cfile == "" then
    return
  end

  local raw_path, line_num = cfile:match("^(.-):(%d+):?%d*$")
  raw_path = raw_path or cfile

  local term_dir = vim.b.osc7_dir or vim.fn.getcwd(0)
  local full_path = raw_path:sub(1, 1) == "/" and raw_path or (term_dir .. "/" .. raw_path)
  full_path = vim.fn.fnamemodify(full_path, ":p")

  if vim.fn.filereadable(full_path) == 0 then
    vim.notify("File not found: " .. full_path, vim.log.levels.WARN)
    return
  end

  -- Reuse an existing non-terminal, non-floating window on this tabpage, else split
  local target_win = nil
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.api.nvim_win_get_config(win).relative == "" and vim.bo[buf].buftype == "" then
      target_win = win
      break
    end
  end
  if target_win then
    vim.api.nvim_set_current_win(target_win)
  else
    vim.cmd("topleft vsplit")
    target_win = vim.api.nvim_get_current_win()
  end

  vim.cmd.edit(vim.fn.fnameescape(full_path))
  if line_num then
    pcall(vim.api.nvim_win_set_cursor, target_win, { tonumber(line_num), 0 })
    vim.cmd("normal! zz")
  end
end

-- Search for the visual selection in terminal scrollback
local function visual_search(direction)
  return function()
    local saved_reg, saved_type = vim.fn.getreg('"'), vim.fn.getregtype('"')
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

local function setup_term_buf(buf)
  if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "terminal" then
    return
  end

  -- Strip editor overhead (scrollback default is 10,000; kept low for heavy build logs)
  local bo = vim.bo[buf]
  bo.scrollback = 3000
  bo.undofile = false
  bo.swapfile = false
  bo.bufhidden = "hide"
  bo.syntax = "off"
  pcall(vim.treesitter.stop, buf)
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    local wo = vim.wo[win][0]
    wo.number = false
    wo.relativenumber = false
    wo.signcolumn = "no"
    wo.cursorline = false
    wo.spell = false
    wo.foldmethod = "manual"
  end

  vim.b[buf].osc7_dir = vim.b[buf].osc7_dir or vim.fn.getcwd(0)

  local function map(mode, lhs, rhs, desc)
    vim.keymap.set(mode, lhs, rhs, { buffer = buf, silent = true, nowait = true, desc = desc })
  end
  -- Buffer-local so code buffers keep LazyVim's flash.nvim `s`
  map("n", "s", "/", "Search terminal scrollback")
  map("n", "gf", open_term_file_in_editor, "Open file under cursor in adjacent editor window")
  map("n", "gF", open_term_file_in_editor, "Open file:line under cursor in adjacent editor window")
  map("x", "/", visual_search("/"), "Search forward for selection")
  map("x", "?", visual_search("?"), "Search backward for selection")
end

local term_group = vim.api.nvim_create_augroup("user_terminal", { clear = true })

vim.api.nvim_create_autocmd("TermOpen", {
  group = term_group,
  callback = function(ev)
    setup_term_buf(ev.buf)
  end,
})
-- This file loads on VeryLazy, so also catch terminals opened during startup
for _, buf in ipairs(vim.api.nvim_list_bufs()) do
  setup_term_buf(buf)
end

-- Track the shell's cwd via OSC 7 so gf and the statusline follow `cd`
vim.api.nvim_create_autocmd("TermRequest", {
  group = term_group,
  callback = function(ev)
    local path = (ev.data.sequence or ""):match("^\027?%]7;file://[^/]*(/.*)$")
    if not path then
      return
    end
    path = path:gsub("%%(%x%x)", function(hex)
      return string.char(tonumber(hex, 16))
    end)
    if vim.fn.isdirectory(path) == 0 then
      return
    end

    vim.b[ev.buf].osc7_dir = path
    if vim.api.nvim_get_current_buf() == ev.buf then
      vim.cmd.lcd(vim.fn.fnameescape(path))
    end
    vim.cmd("redrawstatus")
    pcall(function()
      require("lualine").refresh({ place = { "statusline" } })
    end)
  end,
})

-- bat output: the zsh `bat` wrapper (zsh/.zshrc.d/bat.zsh) emits OSC 7777 markers around its output
-- inside Neovim terminals. Record the rows it covers so yanks can drop its line-number gutter.
local bat_ns = vim.api.nvim_create_namespace("user_bat_output")

vim.api.nvim_create_autocmd("TermRequest", {
  group = term_group,
  callback = function(ev)
    local what = (ev.data.sequence or ""):match("^\027?%]7777;bat%-(%a+)")
    local cursor = ev.data.cursor
    if not what or not cursor or cursor[1] < 1 then
      return
    end
    local buf = ev.buf
    if what == "start" then
      vim.b[buf].bat_start = vim.api.nvim_buf_set_extmark(buf, bat_ns, cursor[1] - 1, 0, {})
    elseif what == "end" and vim.b[buf].bat_start then
      local start = vim.api.nvim_buf_get_extmark_by_id(buf, bat_ns, vim.b[buf].bat_start, {})
      vim.api.nvim_buf_del_extmark(buf, bat_ns, vim.b[buf].bat_start)
      vim.b[buf].bat_start = nil
      -- The end marker arrives at the start of the row after bat's last line
      local last = cursor[2] == 0 and cursor[1] - 2 or cursor[1] - 1
      if start[1] and last >= start[1] then
        vim.api.nvim_buf_set_extmark(buf, bat_ns, start[1], 0, { end_row = last, end_col = 0 })
      end
    end
  end,
})

-- For buffer rows first..last (1-based), map row -> { drop = true } for bat's "File:" headers or
-- { strip = n } for the gutter width to cut from rows of bat output.
local function bat_gutters(buf, first, last)
  local gutters = {}
  local marks = vim.api.nvim_buf_get_extmarks(buf, bat_ns, 0, -1, { details = true })
  for _, m in ipairs(marks) do
    local s, e = m[2] + 1, (m[4].end_row or m[2]) + 1
    if m[4].end_row and s <= last and e >= first then
      -- Scan from the start of the bat output so each row knows which file header it is under
      local width, changes = nil, false
      for row, line in ipairs(vim.api.nvim_buf_get_lines(buf, s - 1, math.min(e, last), false)) do
        row = row + s - 1
        local indent = line:match("^( *)File: ")
        local info
        if indent then
          -- Header indent equals the gutter: 5 = line numbers, 7 = numbers + git change column
          width, changes = #indent, #indent >= 7
          info = { drop = true }
        elseif width then
          local num = line:match("^ *%d+ ")
          info = { strip = num and (#num + (changes and 2 or 0)) or width }
        end
        if info and row >= first then
          gutters[row] = info
        end
      end
    end
  end
  return gutters
end

-- Terminal output is hard-wrapped into separate buffer rows at the terminal width.
-- When yanking from a terminal, drop bat's gutter, then rejoin rows that fill the full width
-- (soft-wrapped) so pasted text keeps its original long lines instead of gaining line breaks.
vim.api.nvim_create_autocmd("TextYankPost", {
  group = term_group,
  callback = function(ev)
    local buf = ev.buf
    local e = vim.v.event
    if vim.bo[buf].buftype ~= "terminal" or e.operator ~= "y" or e.regtype:sub(1, 1) == "\22" then
      return
    end
    local info = vim.fn.getwininfo(vim.api.nvim_get_current_win())[1]
    local cols = info.width - info.textoff
    local smark = vim.api.nvim_buf_get_mark(buf, "[")
    local srow, scol = smark[1], e.regtype == "V" and 0 or smark[2]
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
    local gutters = bat_gutters(buf, srow, erow)

    local out, changed, prev_full = {}, false, false
    for i, text in ipairs(e.regcontents) do
      local g = gutters[srow + i - 1]
      if g and g.drop then
        changed = true
      else
        if g and g.strip then
          local cut = math.max(0, g.strip - (i == 1 and scol or 0))
          text = text:sub(cut + 1)
          changed = changed or cut > 0
        end
        if prev_full and #out > 0 then
          out[#out] = out[#out] .. text
          changed = true
        else
          out[#out + 1] = text
        end
      end
      prev_full = cols > 0 and rows[i] ~= nil and vim.fn.strdisplaywidth(rows[i]) >= cols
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

-- Sessions ----------------------------------------------------------------------------------------------------------

-- Save the session after writes and window closes, but only when a buffer belongs to the cwd project
vim.api.nvim_create_autocmd({ "BufWritePost", "WinClosed" }, {
  group = vim.api.nvim_create_augroup("user_session_autosave", { clear = true }),
  callback = function()
    if vim.fn.argc() > 0 then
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
  end,
})
