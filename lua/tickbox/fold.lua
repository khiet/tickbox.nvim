-- Folds headings that have tasks, through window options on attached buffers. The levels
-- come from the tree; this module only owns the options and keeping Neovim's folds fresh.
local buffers = require("tickbox.buffers")
local tree = require("tickbox.tree")

local M = {}

local group = vim.api.nvim_create_augroup("tickbox_fold", { clear = true })

-- Also how a window is recognised as ours, so a window the user set up differently, or
-- never asked to fold, is left alone.
local EXPR = "v:lua.require'tickbox.fold'.expr()"

-- Buffers whose folds went stale during insert mode. Keyed by buffer number, each a set
-- of the headings that became done or stopped being done while typing, by their current
-- line number.
local awaiting_insert_end = {}

-- Windows that got the folds while typing, when Neovim builds none. Their done headings
-- close once typing ends. Kept by window, since a first close belongs to the window that
-- is new to the folds; an edit is followed by every window showing the buffer.
local awaiting_first_close = {}

function M.expr()
  return tree.get(0).folds[vim.v.lnum] or "0"
end

local function is_ours(win)
  return vim.wo[win].foldexpr == EXPR
end

local function is_typing()
  local mode = vim.api.nvim_get_mode().mode:sub(1, 1)
  return mode == "i" or mode == "R"
end

-- Runs `fn` with the closed folds around the heading on `lnum` opened, so that it can
-- change that heading's own fold, and closes them again. On a line inside a closed fold,
-- :foldopen and :foldclose act on the fold around it instead.
local function inside_closed_parents(lnum, fn)
  local outer = vim.fn.foldclosed(lnum)
  if outer == -1 or outer == lnum then
    return fn()
  end
  vim.cmd(outer .. "foldopen")
  -- Each pass must open a fold nearer `lnum`, or this would not end.
  if vim.fn.foldclosed(lnum) ~= outer then
    inside_closed_parents(lnum, fn)
  end
  vim.cmd(outer .. "foldclose")
end

-- Opens or closes the fold of each heading in `lnums`, in the current window. A heading
-- inside a closed parent changes too, which shows once the parent is opened. The last
-- heading goes first, so a parent closing does not have to be undone for its sub-heading.
--
-- With 'nofoldenable' no fold reads as closed, so there is nothing to tell apart and the
-- window is left alone. A heading without a fold is skipped, since :foldclose raises an
-- error there: Neovim builds no folds while typing.
local function set_closed(lnums, closed)
  if not vim.wo.foldenable then
    return
  end
  table.sort(lnums, function(a, b)
    return a > b
  end)
  for _, lnum in ipairs(lnums) do
    if vim.fn.foldlevel(lnum) > 0 then
      inside_closed_parents(lnum, function()
        if (vim.fn.foldclosed(lnum) == lnum) ~= closed then
          vim.cmd(lnum .. (closed and "foldclose" or "foldopen"))
        end
      end)
    end
  end
end

-- Has `catch_up` run once typing is over, for what was just left waiting. ModeChanged
-- covers the usual end of typing. The scheduled check covers `r`, which edits in replace
-- mode without firing ModeChanged; while typing goes on, it finds the mode unchanged and
-- does nothing.
local catch_up
local function await_typing_end()
  vim.schedule(function()
    if not is_typing() then
      catch_up()
    end
  end)
end

-- Skips a window that is already ours: reapplying on every BufWinEnter or :e would undo a
-- zM by resetting 'foldlevel', and close a done heading the user opened.
local function apply(win)
  if is_ours(win) then
    return
  end
  vim.api.nvim_win_call(win, function()
    vim.opt_local.foldmethod = "expr"
    vim.opt_local.foldexpr = EXPR
    -- Empty draws the line itself, with its highlighting, in place of a fold summary.
    vim.opt_local.foldtext = ""
    vim.opt_local.foldlevel = 99
    if buffers.options().fold_done then
      if is_typing() then
        -- A picker opens a file from its prompt, in insert mode. The folds come when the
        -- mode ends, and the done headings close then.
        awaiting_first_close[win] = true
        await_typing_end()
      else
        set_closed(vim.tbl_keys(tree.get(0).done), true)
      end
    end
  end)
end

local function remove(win)
  vim.api.nvim_win_call(win, function()
    vim.cmd("setlocal foldmethod< foldexpr< foldtext< foldlevel<")
    -- Moving from expr to manual keeps the existing folds as manual ones. zE would also
    -- delete the markers of a global foldmethod=marker, so it runs for manual only.
    if vim.wo.foldmethod == "manual" then
      vim.cmd("silent! normal! zE")
    end
  end)
end

local function sync(buf)
  local wanted = buffers.options().fold and buffers.is_attached(buf)
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    if wanted then
      apply(win)
    elseif is_ours(win) then
      remove(win)
    end
  end
end

-- Brings the folds of the buffer's windows up to date, opening the headings in `opens`
-- and then closing those in `closes`.
--
-- Neovim re-evaluates 'foldexpr' only near an edit, but a task can change whether a
-- heading far above it folds. So with `relevel`, 'foldmethod' is set again, which
-- invalidates the whole window and, unlike zx, keeps closed folds closed.
--
-- `starts` are headings that just became foldable. A new fold copies the closed state of
-- the fold above it, which would hide the task that made it foldable, so each is opened.
-- One inside a closed parent is skipped: :foldopen there would open the parent.
local function refresh(buf, relevel, starts, opens, closes)
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    if is_ours(win) and vim.wo[win].foldmethod == "expr" then
      vim.api.nvim_win_call(win, function()
        if relevel then
          vim.opt_local.foldmethod = "expr"
        end
        for _, lnum in ipairs(starts) do
          if vim.fn.foldclosed(lnum) == lnum then
            vim.cmd(lnum .. "foldopen")
          end
        end
        set_closed(opens, false)
        set_closed(closes, true)
      end)
    end
  end
end

local function starts_fold(level)
  return level ~= nil and level:sub(1, 1) == ">"
end

-- The line numbers `lnum` in the new text may have had before the edit: up to two, either
-- of which may be nil. The edit replaced 0-indexed rows `first` up to `last` with rows up
-- to `new_last`, which traces lines outside it exactly. A replacement does not say which
-- of its lines moved, so a line inside it is traced from both ends, which is right unless
-- lines were added both above and below it. A pure insertion traces nothing, so its lines
-- are new.
local function origins(lnum, first, last, new_last)
  local from_end = lnum - new_last + last
  if lnum <= first then
    return lnum
  elseif lnum > new_last then
    return from_end
  end
  return lnum <= last and lnum or nil, from_end > first and from_end or nil
end

-- What an edit changed about the headings, from the tree tables `old` to `new`:
-- `starts`: the lines starting a fold that did not before.
-- `became_done` and `stopped_done`: the foldable headings that crossed into and out of
--   being done. A heading that was done already is in neither, which is what leaves one
--   the user opened alone.
local function changes(old, new, first, last, new_last)
  local starts, became_done, stopped_done = {}, {}, {}
  for lnum, level in ipairs(new.folds) do
    if starts_fold(level) then
      local a, b = origins(lnum, first, last, new_last)
      if not (starts_fold(old.folds[a]) or starts_fold(old.folds[b])) then
        table.insert(starts, lnum)
      end
      local was_done = old.done[a] or old.done[b]
      if new.done[lnum] and not was_done then
        table.insert(became_done, lnum)
      elseif was_done and not new.done[lnum] then
        table.insert(stopped_done, lnum)
      end
    end
  end
  return starts, became_done, stopped_done
end

-- Catches the buffer's windows up on the edits that waited for typing to end.
local function flush(buf)
  local pending = awaiting_insert_end[buf]
  if not pending or not vim.api.nvim_buf_is_valid(buf) then
    awaiting_insert_end[buf] = nil
    return
  end
  awaiting_insert_end[buf] = nil
  refresh(buf, true, {}, {}, {})
  -- Lines moved while typing, so new starts cannot be traced to the old levels. But
  -- typing happens at the cursor, so the fold it just made is the one here.
  local win = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_get_buf(win) == buf and is_ours(win) then
    vim.cmd("silent! normal! zv")
  end
  if not buffers.options().fold_done then
    return
  end
  -- After zv, which would open a heading the typing just made done. Each heading goes by
  -- what it is now, whatever it passed through while typing.
  local done = tree.get(buf).done
  local opens, closes = {}, {}
  for lnum in pairs(pending) do
    table.insert(done[lnum] and closes or opens, lnum)
  end
  refresh(buf, false, {}, opens, closes)
end

-- Every waiting buffer and window, not only the current ones: typing may have ended
-- somewhere else than where it left them waiting. The buffers go first, so a window new
-- to the folds ends with all its done headings closed.
catch_up = function()
  for _, buf in ipairs(vim.tbl_keys(awaiting_insert_end)) do
    flush(buf)
  end
  local wins = vim.tbl_keys(awaiting_first_close)
  awaiting_first_close = {}
  for _, win in ipairs(wins) do
    if vim.api.nvim_win_is_valid(win) and is_ours(win) and vim.wo[win].foldmethod == "expr" then
      vim.api.nvim_win_call(win, function()
        -- Builds the folds that typing held back.
        vim.opt_local.foldmethod = "expr"
        if buffers.options().fold_done then
          set_closed(vim.tbl_keys(tree.get(0).done), true)
        end
      end)
    end
  end
end

-- Brings the buffer's windows up to date after an edit, given the tree tables before and
-- after it and the edit's on_lines rows. Neovim skips fold updates in insert mode and does
-- not catch up afterwards for foldmethod=expr, so typing waits for the mode to end.
function M.update(buf, old, new, first, last, new_last)
  local relevel = not vim.deep_equal(old.folds, new.folds)
  local fold_done = buffers.options().fold_done
  -- Most edits end here. Unchanged levels mean an unchanged line count, so the done
  -- headings compare by line number and nothing waiting for typing to end needs moving.
  if not relevel and (not fold_done or vim.deep_equal(old.done, new.done)) then
    return
  end
  local starts, became_done, stopped_done = changes(old, new, first, last, new_last)
  if not fold_done then
    became_done, stopped_done = {}, {}
  end

  -- Whatever the mode, since <C-o> edits in normal mode with typing still under way.
  local pending = awaiting_insert_end[buf]
  if pending then
    local moved = {}
    for lnum in pairs(pending) do
      moved[lnum > last and lnum + new_last - last or lnum] = true
    end
    pending = moved
    awaiting_insert_end[buf] = pending
  end

  if is_typing() then
    if relevel or #became_done > 0 or #stopped_done > 0 then
      pending = pending or {}
      for _, lnum in ipairs(vim.list_extend(became_done, stopped_done)) do
        pending[lnum] = true
      end
      awaiting_insert_end[buf] = pending
      await_typing_end()
    end
  else
    refresh(buf, relevel, starts, stopped_done, became_done)
  end
end

-- The window column for a count on the closed fold starting at `lnum`, or nil when the
-- count should not draw there: an end-of-line count does not show on a closed fold, so
-- the caller places this one itself. The column is the end of the line, for the caller's
-- leading space to cover the fold's fill character. Nil once scrolling has taken it
-- off-screen, because a window column cannot be negative. Checking the fold is a window
-- switch, so only a line that starts a fold of ours pays for it.
function M.closed_count_col(win, buf, lnum)
  if not (starts_fold(tree.get(buf).folds[lnum]) and is_ours(win)) then
    return nil
  end
  return vim.api.nvim_win_call(win, function()
    if vim.fn.foldclosed(lnum) ~= lnum then
      return nil
    end
    local col = vim.fn.strdisplaywidth(vim.fn.getline(lnum)) - vim.fn.winsaveview().leftcol
    return col >= 0 and col or nil
  end)
end

-- Safe to call repeatedly. Expects `buffers.setup` to have run first, so the options
-- exist and its FileType autocmd fires before the one defined here.
function M.start()
  vim.api.nvim_clear_autocmds({ group = group })
  if buffers.options().fold then
    -- FileType covers a first open and a filetype change. BufWinEnter covers a buffer
    -- shown in a window where it never had these options.
    vim.api.nvim_create_autocmd({ "FileType", "BufWinEnter" }, {
      group = group,
      callback = function(args)
        sync(args.buf)
      end,
    })
    -- Not InsertLeave, which <C-c> skips. The pattern leaves out moves within insert mode,
    -- such as into completion, where a refresh would still do nothing.
    vim.api.nvim_create_autocmd("ModeChanged", {
      group = group,
      pattern = "[iR]*:[^iR]*",
      callback = function()
        catch_up()
      end,
    })
  end
  if buffers.options().fold and buffers.options().fold_done then
    -- A reload drops every closed fold, in windows that are ours already and so are not
    -- applied to again. Done headings start closed there as in a new window.
    vim.api.nvim_create_autocmd("BufReadPost", {
      group = group,
      callback = function(args)
        refresh(args.buf, false, {}, {}, vim.tbl_keys(tree.get(args.buf).done))
      end,
    })
  end
  -- Buffers opened before the plugin loaded missed their FileType event, and a previous
  -- setup may have folded windows this one should not.
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    sync(buf)
  end
end

return M
