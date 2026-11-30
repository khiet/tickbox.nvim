local h = require("tests.helpers")
local tickbox = require("tickbox")

local OPTIONS = { "foldmethod", "foldexpr", "foldtext", "foldlevel" }

local function fold_options()
  local values = {}
  for _, name in ipairs(OPTIONS) do
    values[name] = vim.wo[name]
  end
  return values
end

local function levels(first, last)
  local found = {}
  for lnum = first, last do
    found[#found + 1] = vim.fn.foldlevel(lnum)
  end
  return found
end

local function close_at(lnum)
  vim.api.nvim_win_set_cursor(0, { lnum, 0 })
  vim.cmd("normal! zc")
end

local function append_task(lnum)
  vim.api.nvim_buf_set_lines(0, lnum, lnum, false, { "- [ ] new" })
end

describe("fold", function()
  after_each(function()
    tickbox.setup()
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! only!")
  end)

  describe("off", function()
    it("is the default and changes no fold option", function()
      tickbox.setup()
      vim.cmd("enew!")
      local before = fold_options()
      h.open({ "# H", "- [ ] a" })
      assert.are.same(before, fold_options())
      assert.are.equal(0, vim.fn.foldlevel(1))
    end)

    it("leaves fold options the user set alone", function()
      tickbox.setup()
      h.open({ "# H", "- [ ] a" })
      vim.opt_local.foldmethod = "indent"
      tickbox.setup()
      assert.are.equal("indent", vim.wo.foldmethod)
    end)
  end)

  describe("on", function()
    before_each(function()
      tickbox.setup({ fold = true })
    end)

    it("folds attached buffers and starts them open", function()
      h.open({ "# H", "- [ ] a", "text" })
      assert.are.same({ 1, 1, 1 }, levels(1, 3))
      assert.are.equal("expr", vim.wo.foldmethod)
      assert.are.equal(99, vim.wo.foldlevel)
      assert.are.equal(-1, vim.fn.foldclosed(1))
    end)

    it("folds a buffer opened before the plugin was set up", function()
      tickbox.setup()
      h.open({ "# H", "- [ ] a" })
      tickbox.setup({ fold = true })
      assert.are.same({ 1, 1 }, levels(1, 2))
      assert.are.equal(-1, vim.fn.foldclosed(1))
    end)

    it("folds every window showing the buffer, in any tabpage", function()
      tickbox.setup()
      h.open({ "# H", "- [ ] a" })
      vim.cmd("tab split")
      vim.cmd("split")
      tickbox.setup({ fold = true })
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        assert.are.equal("expr", vim.wo[win].foldmethod)
      end
      vim.cmd("tabprevious")
      assert.are.equal("expr", vim.wo.foldmethod)
    end)

    it("leaves other filetypes alone", function()
      h.open({ "# H", "- [ ] a" }, "text")
      assert.are.equal("manual", vim.wo.foldmethod)
      assert.are.equal(0, vim.fn.foldlevel(1))
    end)

    it("does not follow the window to an unattached buffer", function()
      h.open({ "# H", "- [ ] a" })
      h.open({ "# H", "- [ ] a" }, "text")
      assert.are.equal("manual", vim.wo.foldmethod)
      assert.are.equal(0, vim.fn.foldlevel(1))
    end)

    it("folds an attached buffer shown again in a new window", function()
      local buf = h.open({ "# H", "- [ ] a" })
      vim.bo[buf].bufhidden = "hide"
      vim.cmd("enew!")
      vim.api.nvim_win_set_buf(0, buf)
      assert.are.equal("expr", vim.wo.foldmethod)
      assert.are.equal(1, vim.fn.foldlevel(1))
      vim.bo[buf].bufhidden = "wipe"
    end)

    it("removes folds when the filetype stops being attached", function()
      h.open({ "# H", "- [ ] a" })
      close_at(1)
      vim.bo.filetype = "text"
      assert.are.equal("manual", vim.wo.foldmethod)
      assert.are.equal(0, vim.fn.foldlevel(1))
    end)

    it("removes folds when setup turns the option off", function()
      h.open({ "# H", "- [ ] a" })
      close_at(1)
      tickbox.setup()
      assert.are.equal("manual", vim.wo.foldmethod)
      assert.are.equal(0, vim.fn.foldlevel(1))
    end)

    it("keeps a closed fold across setup", function()
      h.open({ "# H", "- [ ] a" })
      close_at(1)
      tickbox.setup({ fold = true })
      assert.are.equal(1, vim.fn.foldclosed(2))
    end)

    it("keeps the fold level the user chose across a :e style FileType", function()
      h.open({ "# H", "- [ ] a" })
      vim.cmd("normal! zM")
      vim.bo.filetype = "markdown"
      assert.are.equal(0, vim.wo.foldlevel)
    end)

    it("works with za, zM and zR", function()
      h.open({ "# H", "- [ ] a", "# I", "- [ ] b" })
      vim.cmd("normal! zM")
      assert.are.equal(1, vim.fn.foldclosed(2))
      assert.are.equal(3, vim.fn.foldclosed(4))
      vim.cmd("normal! zR")
      assert.are.equal(-1, vim.fn.foldclosed(2))
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      vim.cmd("normal! za")
      assert.are.equal(1, vim.fn.foldclosed(2))
    end)

    it("keeps folds through disable", function()
      h.open({ "# H", "- [ ] a" })
      tickbox.disable()
      assert.are.equal(1, vim.fn.foldlevel(1))
      assert.are.equal("expr", vim.wo.foldmethod)
    end)
  end)

  describe("refresh", function()
    before_each(function()
      tickbox.setup({ fold = true })
    end)

    it("makes a distant heading foldable when its first task arrives", function()
      h.open({ "# H", "text", "text" })
      assert.are.same({ 0, 0, 0 }, levels(1, 3))
      append_task(3)
      assert.are.same({ 1, 1, 1, 1 }, levels(1, 4))
    end)

    it("removes a heading's fold when its last task goes", function()
      h.open({ "# H", "text", "- [ ] a" })
      assert.are.same({ 1, 1, 1 }, levels(1, 3))
      vim.api.nvim_buf_set_lines(0, 2, 3, false, {})
      assert.are.same({ 0, 0 }, levels(1, 2))
    end)

    it("refreshes after typing the first task in insert mode", function()
      h.open({ "# H", "text", "" })
      assert.are.equal(0, vim.fn.foldlevel(1))
      h.type("3Gi- [ ] typed<Esc>")
      assert.are.same({ 1, 1, 1 }, levels(1, 3))
      assert.are.equal(1, vim.fn.foldlevel(1))
    end)

    it("refreshes after undo", function()
      h.open({ "# H", "text" })
      h.pause()
      append_task(2)
      assert.are.equal(1, vim.fn.foldlevel(1))
      vim.cmd("undo")
      assert.are.equal(0, vim.fn.foldlevel(1))
    end)

    it("keeps folding and refreshing after :e! reloads the file", function()
      local path = vim.fn.tempname() .. ".md"
      vim.fn.writefile({ "# H", "text", "# I", "- [ ] b" }, path)
      vim.cmd("edit! " .. vim.fn.fnameescape(path))
      close_at(3)
      vim.cmd("edit!")
      assert.are.equal("expr", vim.wo.foldmethod)
      assert.are.equal(1, vim.fn.foldlevel(3))
      assert.are.equal(0, vim.fn.foldlevel(1))
      append_task(2)
      assert.are.equal(1, vim.fn.foldlevel(1))
      vim.cmd("bwipeout!")
      vim.fn.delete(path)
    end)

    it("refreshes every window showing the buffer", function()
      h.open({ "# H", "text" })
      vim.cmd("split")
      local windows = vim.api.nvim_tabpage_list_wins(0)
      append_task(2)
      for _, win in ipairs(windows) do
        vim.api.nvim_win_call(win, function()
          assert.are.equal(1, vim.fn.foldlevel(1))
        end)
      end
    end)

    it("leaves a fold the user closed still closed", function()
      h.open({ "# A", "- [ ] a", "# B", "text", "# C", "- [ ] c" })
      close_at(1)
      close_at(5)
      append_task(4)
      assert.are.equal(1, vim.fn.foldclosed(2))
      assert.are.equal(6, vim.fn.foldclosed(7))
    end)

    it("opens a heading that became foldable below a closed fold", function()
      h.open({ "# A", "- [ ] a", "# B", "text" })
      close_at(1)
      append_task(4)
      assert.are.equal(1, vim.fn.foldlevel(3))
      assert.are.equal(-1, vim.fn.foldclosed(3))
    end)

    it("opens a heading that became foldable by typing below a closed fold", function()
      h.open({ "# A", "- [ ] a", "# B", "" })
      close_at(1)
      h.type("Gi- [ ] typed<Esc>")
      assert.are.equal(1, vim.fn.foldlevel(3))
      assert.are.equal(-1, vim.fn.foldclosed(4))
      assert.are.equal(1, vim.fn.foldclosed(2))
    end)

    it("opens a fold that undo brings back below a closed fold", function()
      h.open({ "# A", "- [ ] a", "# B", "- [ ] b" })
      h.pause()
      vim.api.nvim_buf_set_lines(0, 3, 4, false, {})
      assert.are.equal(0, vim.fn.foldlevel(3))
      close_at(1)
      vim.cmd("undo")
      assert.are.equal(1, vim.fn.foldlevel(3))
      assert.are.equal(-1, vim.fn.foldclosed(4))
      assert.are.equal(1, vim.fn.foldclosed(2))
    end)

    it("keeps a closed fold closed through a whole-buffer replacement", function()
      h.open({ "# A", "- [ ] a", "# B", "text" })
      close_at(1)
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "# A", "- [ ] a", "# B", "text", "- [ ] new" })
      assert.are.equal(1, vim.fn.foldclosed(2))
      assert.are.equal(1, vim.fn.foldlevel(3))
      assert.are.equal(-1, vim.fn.foldclosed(3))
    end)

    it("keeps a closed fold closed when a replacement moves it down", function()
      h.open({ "# A", "- [ ] a", "# B", "- [ ] b" })
      close_at(3)
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "# A", "- [ ] a", "- [ ] new", "# B", "- [ ] b" })
      assert.are.equal(4, vim.fn.foldclosed(5))
    end)

    it("refreshes after leaving insert mode with <C-c>", function()
      h.open({ "# H", "text", "" })
      h.type("3Gi- [ ] typed<C-c>")
      assert.are.equal(1, vim.fn.foldlevel(1))
    end)

    it("keeps a fold closed when the option was turned on after earlier edits", function()
      tickbox.setup({ progress = true })
      h.open({ "# A", "text" })
      append_task(2)
      tickbox.setup({ fold = true, progress = true })
      close_at(1)
      vim.api.nvim_buf_set_lines(0, -1, -1, false, { "# B", "- [ ] b" })
      assert.are.equal(1, vim.fn.foldclosed(2))
    end)

    it("does not open a closed parent when a child becomes foldable", function()
      h.open({ "# A", "- [ ] a", "## B", "text" })
      close_at(1)
      append_task(4)
      assert.are.equal(1, vim.fn.foldclosed(5))
    end)

    it("leaves a closed fold closed when another heading loses its fold", function()
      h.open({ "# A", "- [ ] a", "# B", "- [ ] b" })
      close_at(1)
      vim.api.nvim_buf_set_lines(0, 3, 4, false, {})
      assert.are.equal(1, vim.fn.foldclosed(2))
      assert.are.equal(0, vim.fn.foldlevel(3))
    end)

    it("does not touch a window the user moved to another foldmethod", function()
      h.open({ "# H", "text" })
      vim.opt_local.foldmethod = "manual"
      append_task(2)
      assert.are.equal("manual", vim.wo.foldmethod)
    end)
  end)

  describe("closed heading", function()
    local fillchars

    before_each(function()
      tickbox.setup({ fold = true, progress = true })
      -- Blank fill, so a screen line is only the text and count.
      fillchars = vim.o.fillchars
      vim.o.fillchars = "fold: "
    end)

    after_each(function()
      vim.o.fillchars = fillchars
    end)

    it("leaves the fold fill to 'fillchars'", function()
      vim.o.fillchars = "fold:."
      h.open({ "# H", "- [x] a" })
      close_at(1)
      assert.is_truthy(vim.startswith(h.screen_line(1), "# H 1/1.."))
    end)

    it("shows its text and count, not the fold summary", function()
      h.open({ "### CRM", "", "- [x] a", "- [/] b", "- [ ] c" })
      close_at(1)
      assert.are.equal("### CRM 1/3", h.screen_line(1))
    end)

    it("shows its count once, whether open or closed", function()
      h.open({ "# H", "- [x] a" })
      assert.are.equal("# H 1/1", h.screen_line(1))
      close_at(1)
      assert.are.equal("# H 1/1", h.screen_line(1))
      vim.cmd("normal! zo")
      assert.are.equal("# H 1/1", h.screen_line(1))
    end)

    it("places the count after wide characters", function()
      h.open({ "# 日本語", "- [x] a" })
      close_at(1)
      assert.are.equal("# 日本語 1/1", (h.screen_line(1):gsub("%z", "")))
    end)

    it("draws each window by its own fold state", function()
      h.open({ "# H", "- [x] a" })
      vim.cmd("split")
      local closed_win = vim.api.nvim_get_current_win()
      close_at(1)
      vim.cmd("wincmd j")
      local open_win = vim.api.nvim_get_current_win()
      local function first_row(win)
        return h.screen_line(vim.api.nvim_win_get_position(win)[1] + 1)
      end
      assert.are.equal("# H 1/1", first_row(closed_win))
      assert.are.equal("# H 1/1", first_row(open_win))
      assert.are.equal(1, vim.api.nvim_win_call(closed_win, function()
        return vim.fn.foldclosed(2)
      end))
      assert.are.equal(-1, vim.fn.foldclosed(2))
    end)

    it("drops the count once scrolled past it", function()
      -- The cursor on a long line below is what scrolls past a short closed heading.
      h.open({ "# H", "- [x] a", "# I", string.rep("x", vim.o.columns * 2) })
      vim.opt_local.wrap = false
      close_at(1)
      vim.cmd("normal! G$")
      assert.are.equal("", h.screen_line(1))
    end)

    it("shows no count when only cancelled tasks are under it", function()
      h.open({ "# H", "- [-] a" })
      close_at(1)
      assert.are.equal("# H", h.screen_line(1))
    end)

    it("shows no count without progress", function()
      tickbox.setup({ fold = true })
      h.open({ "# H", "- [x] a" })
      close_at(1)
      assert.are.equal("# H", h.screen_line(1))
    end)

    it("drops the count on disable and keeps the fold closed", function()
      h.open({ "# H", "- [x] a" })
      close_at(1)
      assert.are.equal("# H 1/1", h.screen_line(1))
      tickbox.disable()
      assert.are.equal("# H", h.screen_line(1))
      assert.are.equal(1, vim.fn.foldclosed(2))
    end)

    it("keeps the count beside the text when scrolled horizontally", function()
      h.open({ "# Heading", "- [x] a" })
      vim.opt_local.wrap = false
      close_at(1)
      vim.cmd("normal! 2zl")
      assert.are.equal("Heading 1/1", h.screen_line(1))
    end)

    it("keeps its text highlighting", function()
      h.open({ "# H", "- [x] a" })
      vim.cmd([[syntax match TickboxTestHeading /^# H/]])
      vim.api.nvim_set_hl(0, "TickboxTestHeading", { fg = "#ff0000", bold = true })
      -- An empty Folded leaves only the text's own attributes to compare.
      local folded = vim.api.nvim_get_hl(0, { name = "Folded" })
      vim.api.nvim_set_hl(0, "Folded", {})

      vim.cmd("redraw!")
      local open_attr = vim.fn.screenattr(1, 1)
      close_at(1)
      vim.cmd("redraw!")
      local closed_attr = vim.fn.screenattr(1, 1)

      vim.api.nvim_set_hl(0, "Folded", folded)
      assert.are.equal(open_attr, closed_attr)
    end)

    it("does nothing on toggle, cycle or set", function()
      local buf = h.open({ "# H", "- [ ] a" })
      close_at(1)
      assert.is_false(tickbox.toggle())
      assert.is_false(tickbox.cycle())
      assert.is_false(tickbox.set("checked"))
      assert.are.same({ "# H", "- [ ] a" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    end)

    it("does nothing when the cursor line is a task inside the closed fold", function()
      local buf = h.open({ "# H", "- [ ] a" })
      close_at(2)
      assert.is_false(tickbox.toggle())
      assert.are.same({ "# H", "- [ ] a" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    end)

    it("does nothing on :Tickbox toggle", function()
      local buf = h.open({ "# H", "- [ ] a" })
      close_at(2)
      vim.cmd("Tickbox toggle")
      assert.are.same({ "# H", "- [ ] a" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    end)

    it("does nothing on :Tickbox cycle and :Tickbox set", function()
      local buf = h.open({ "# H", "- [ ] a" })
      close_at(2)
      vim.cmd("Tickbox cycle")
      vim.cmd("Tickbox set checked")
      assert.are.same({ "# H", "- [ ] a" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    end)

    it("acts on a line :Tickbox names inside a closed fold", function()
      local buf = h.open({ "# H", "- [ ] a", "- [ ] b" })
      close_at(1)
      vim.cmd("3Tickbox toggle")
      assert.are.same({ "# H", "- [ ] a", "- [x] b" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    end)

    it("acts on the tasks in a closed fold under a visual :Tickbox", function()
      local buf = h.open({ "# H", "- [ ] a", "- [ ] b" })
      close_at(1)
      h.type("V:Tickbox toggle<CR>")
      assert.are.same({ "# H", "- [x] a", "- [x] b" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    end)

    it("acts on the tasks in a closed fold under a visual selection", function()
      local buf = h.open({ "# H", "- [ ] a", "- [ ] b", "# I", "- [ ] c" })
      close_at(1)
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      h.type("V<Plug>(tickbox-toggle)")
      assert.are.same(
        { "# H", "- [x] a", "- [x] b", "# I", "- [ ] c" },
        vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      )
    end)

    it("acts on a closed fold at the far end of a visual selection", function()
      local buf = h.open({ "- [ ] top", "# H", "- [ ] a", "- [ ] b" })
      close_at(2)
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      h.type("Vj<Plug>(tickbox-toggle)")
      assert.are.same(
        { "- [x] top", "# H", "- [x] a", "- [x] b" },
        vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      )
    end)
  end)

  describe("done heading", function()
    local function closed(lnums)
      local found = {}
      for _, lnum in ipairs(lnums) do
        found[#found + 1] = vim.fn.foldclosed(lnum) == lnum
      end
      return found
    end

    local function set_line(lnum, text)
      vim.api.nvim_buf_set_lines(0, lnum - 1, lnum, false, { text })
    end

    describe("with fold_done", function()
      before_each(function()
        tickbox.setup({ fold = true, fold_done = true })
      end)

      it("starts closed, with every other heading open", function()
        h.open({ "# Launch", "- [x] a", "- [x] b", "# Prep", "- [x] c", "- [ ] d", "# Ideas", "- [-] e" })
        assert.are.same({ true, false, false }, closed({ 1, 4, 7 }))
      end)

      it("starts closed in a window that shows the buffer later", function()
        local buf = h.open({ "# H", "- [x] a" })
        vim.bo[buf].bufhidden = "hide"
        vim.cmd("new")
        vim.cmd("only!")
        vim.cmd("buffer! " .. buf)
        assert.are.same({ true }, closed({ 1 }))
        vim.bo[buf].bufhidden = "wipe"
      end)

      it("closes when its last unchecked task is checked", function()
        h.open({ "# H", "- [x] a", "- [ ] b", "# I", "- [ ] c" })
        vim.api.nvim_win_set_cursor(0, { 3, 0 })
        assert.is_true(tickbox.toggle())
        assert.are.same({ true, false }, closed({ 1, 4 }))
      end)

      it("opens when a task under it is unchecked", function()
        h.open({ "# H", "- [x] a", "- [x] b" })
        assert.are.same({ true }, closed({ 1 }))
        vim.cmd("3Tickbox toggle")
        assert.are.same({ false }, closed({ 1 }))
      end)

      it("opens when the check that made it done is undone", function()
        h.open({ "# H", "- [ ] a" })
        h.pause()
        vim.api.nvim_win_set_cursor(0, { 2, 0 })
        tickbox.toggle()
        assert.are.same({ true }, closed({ 1 }))
        vim.cmd("undo")
        assert.are.same({ false }, closed({ 1 }))
      end)

      it("closes when propagation checks the last parent", function()
        tickbox.setup({ fold = true, fold_done = true, auto_check_parent = true })
        h.open({ "# H", "- [ ] p", "  - [ ] c" })
        vim.api.nvim_win_set_cursor(0, { 3, 0 })
        tickbox.toggle()
        assert.are.same({ "# H", "- [x] p", "  - [x] c" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
        assert.are.same({ true }, closed({ 1 }))
      end)

      it("closes when a cancelled task leaves only checked ones counted", function()
        h.open({ "# H", "- [x] a", "- [ ] b" })
        vim.api.nvim_win_set_cursor(0, { 3, 0 })
        tickbox.set("cancelled")
        assert.are.same({ true }, closed({ 1 }))
      end)

      it("stays open with only cancelled tasks", function()
        h.open({ "# H", "- [ ] a" })
        vim.api.nvim_win_set_cursor(0, { 2, 0 })
        tickbox.set("cancelled")
        assert.are.same({ false }, closed({ 1 }))
      end)

      it("stays open after zo through an edit elsewhere", function()
        h.open({ "# H", "- [x] a", "# I", "- [ ] b", "- [ ] c" })
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        vim.cmd("normal! zo")
        vim.cmd("4Tickbox toggle")
        append_task(5)
        assert.are.same({ false, false }, closed({ 1, 3 }))
      end)

      it("stays closed when lines are added above it", function()
        h.open({ "text", "# H", "- [x] a" })
        vim.api.nvim_buf_set_lines(0, 0, 0, false, { "more", "text" })
        assert.are.same({ true }, closed({ 4 }))
      end)

      it("stays open after zo when lines are added above it", function()
        h.open({ "text", "# H", "- [x] a" })
        vim.api.nvim_win_set_cursor(0, { 2, 0 })
        vim.cmd("normal! zo")
        vim.api.nvim_buf_set_lines(0, 0, 0, false, { "more", "text" })
        assert.are.same({ false }, closed({ 4 }))
      end)

      it("closes a done sub-heading under a parent that is not done", function()
        h.open({ "# A", "## B", "- [x] b", "## C", "- [ ] c" })
        assert.are.same({ false, true, false }, closed({ 1, 2, 4 }))
      end)

      it("closes a parent when its last sub-heading becomes done", function()
        h.open({ "# A", "## B", "- [x] b", "## C", "- [ ] c" })
        vim.cmd("5Tickbox toggle")
        assert.are.same({ true }, closed({ 1 }))
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        vim.cmd("normal! zo")
        assert.are.same({ false, true, true }, closed({ 1, 2, 4 }))
      end)

      it("opens a sub-heading that stops being done inside a closed parent", function()
        h.open({ "# A", "- [ ] a", "## B", "- [x] b" })
        close_at(1)
        vim.cmd("4Tickbox toggle")
        assert.are.same({ true }, closed({ 1 }))
        vim.cmd("1foldopen")
        assert.are.same({ false, false }, closed({ 1, 3 }))
      end)

      it("closes a sub-heading that becomes done inside a closed parent", function()
        h.open({ "# A", "- [ ] a", "## B", "- [ ] b" })
        close_at(1)
        vim.cmd("4Tickbox toggle")
        assert.are.same({ true }, closed({ 1 }))
        vim.cmd("1foldopen")
        assert.are.same({ false, true }, closed({ 1, 3 }))
      end)

      it("closes done headings again after :e reloads the file", function()
        local path = vim.fn.tempname() .. ".md"
        vim.fn.writefile({ "# A", "- [x] a", "# B", "- [ ] b" }, path)
        vim.cmd("edit! " .. vim.fn.fnameescape(path))
        assert.are.same({ true, false }, closed({ 1, 3 }))
        vim.cmd("edit")
        assert.are.same({ true, false }, closed({ 1, 3 }))
        vim.cmd("bwipeout!")
        vim.fn.delete(path)
      end)

      it("opens in every window when r unchecks a task", function()
        h.open({ "# H", "- [x] a" })
        vim.cmd("split")
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        vim.cmd("normal! zo")
        h.type("2G0f[lr ")
        local other = vim.fn.win_getid(2)
        local function closed_there()
          return vim.api.nvim_win_call(other, function()
            return vim.fn.foldclosed(1)
          end)
        end
        vim.wait(50, function()
          return closed_there() == -1
        end)
        assert.are.equal(-1, closed_there())
      end)

      it("closes a heading that becomes foldable and done at once", function()
        h.open({ "# H", "text" })
        vim.api.nvim_buf_set_lines(0, 2, 2, false, { "- [x] a" })
        assert.are.same({ true }, closed({ 1 }))
      end)

      it("closes once insert mode ends after typing the last x", function()
        h.open({ "# H", "- [x] a", "- [ ] b" })
        local during
        h.type("3G0f[a<Del>x<PROBE><Esc>", function()
          during = closed({ 1 })
        end)
        assert.are.same({ false }, during)
        assert.are.same({ true }, closed({ 1 }))
      end)

      -- `r` reports replace mode during its edit and fires no ModeChanged.
      it("closes after r writes the last x", function()
        h.open({ "# H", "- [x] a", "- [ ] b" })
        h.type("3G0f[lrx")
        vim.wait(50, function()
          return vim.fn.foldclosed(1) == 1
        end)
        assert.are.same({ true }, closed({ 1 }))
        set_line(3, "- [ ] b")
        assert.are.same({ false }, closed({ 1 }))
      end)

      it("closes the right heading when typing moved it down", function()
        h.open({ "", "# H", "- [x] a", "- [ ] b" })
        h.type("4G0f[a<Del>x<C-o>ggnew<CR>line<Esc>")
        assert.are.same({ true }, closed({ 3 }))
        assert.are.same({ "new", "line", "# H", "- [x] a", "- [x] b" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
        h.open({ "", "# H", "- [x] a", "- [ ] b" })
        h.type("4G0f[a<Del>x<C-o>:1d<CR><Esc>")
        assert.are.same({ true }, closed({ 1 }))
      end)

      it("stays open when typing checks and unchecks in one insert", function()
        h.open({ "# H", "- [ ] a" })
        h.type("2G0f[a<Del>x<BS> <Esc>")
        assert.are.same({ "# H", "- [ ] a" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
        assert.are.same({ false }, closed({ 1 }))
      end)

      it("closes and opens in every window showing the buffer", function()
        h.open({ "# H", "- [x] a", "- [ ] b" })
        vim.cmd("split")
        local wins = vim.api.nvim_tabpage_list_wins(0)
        local function closed_in_each()
          local found = {}
          for _, win in ipairs(wins) do
            found[#found + 1] = vim.api.nvim_win_call(win, function()
              return vim.fn.foldclosed(1)
            end)
          end
          return found
        end
        vim.cmd("3Tickbox toggle")
        assert.are.same({ 1, 1 }, closed_in_each())
        vim.cmd("3Tickbox toggle")
        assert.are.same({ -1, -1 }, closed_in_each())
      end)

      it("does not touch a window the user moved to another foldmethod", function()
        h.open({ "# H", "- [x] a", "- [ ] b" })
        vim.opt_local.foldmethod = "manual"
        vim.cmd("normal! zE")
        vim.cmd("3Tickbox toggle")
        assert.are.equal(-1, vim.fn.foldclosed(1))
        assert.are.equal(0, vim.fn.foldlevel(1))
      end)

      it("keeps a fold the user opened across setup", function()
        h.open({ "# H", "- [x] a" })
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        vim.cmd("normal! zo")
        tickbox.setup({ fold = true, fold_done = true })
        assert.are.same({ false }, closed({ 1 }))
      end)

      it("keeps a fold the user opened across a :e style FileType", function()
        h.open({ "# H", "- [x] a" })
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        vim.cmd("normal! zo")
        vim.bo.filetype = "markdown"
        assert.are.same({ false }, closed({ 1 }))
      end)

      it("keeps each fold as it was through a whole-buffer replacement", function()
        local lines = { "# A", "- [x] a", "# B", "- [x] b" }
        h.open(lines)
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        vim.cmd("normal! zo")
        vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
        assert.are.same({ false, true }, closed({ 1, 3 }))
      end)

      it("leaves a window with 'nofoldenable' alone, where Neovim builds no folds", function()
        vim.cmd("enew!")
        vim.wo.foldenable = false
        h.open({ "# H", "- [x] a", "- [ ] b" })
        assert.are.equal(0, vim.fn.foldlevel(1))
        vim.cmd("3Tickbox toggle")
        vim.cmd("3Tickbox toggle")
        vim.wo.foldenable = true
        assert.are.same({ false }, closed({ 1 }))
      end)

      -- A picker opens the file from its prompt, still in insert mode, where Neovim
      -- builds no folds.
      it("starts closed in a buffer opened from insert mode, once the mode ends", function()
        h.open({ "text" })
        vim.v.errmsg = ""
        local during
        h.type("i<PROBE><Esc>", function()
          h.open({ "# H", "- [x] a", "# I", "- [ ] b" })
          during = { vim.wo.foldmethod, vim.wo.foldexpr:find("tickbox", 1, true) ~= nil, vim.fn.foldlevel(1) }
        end)
        assert.are.equal("", vim.v.errmsg)
        assert.are.same({ "expr", true, 0 }, during)
        assert.are.same({ true, false }, closed({ 1, 3 }))
      end)

      it("closes it there when insert mode ends in another window", function()
        h.open({ "text" })
        local first = vim.api.nvim_get_current_win()
        h.type("i<PROBE><Esc>", function()
          h.open({ "# H", "- [x] a" })
          vim.cmd("new")
        end)
        assert.are_not.equal(first, vim.api.nvim_get_current_win())
        assert.are.equal(1, vim.api.nvim_win_call(first, function()
          return vim.fn.foldclosed(1)
        end))
      end)

      it("leaves the heading as it is in a window that had the folds already", function()
        h.open({ "# H", "- [x] a" })
        local had_folds = vim.api.nvim_get_current_win()
        vim.cmd("1foldopen")
        vim.cmd("split")
        vim.cmd("setlocal foldexpr=")
        h.type("i<PROBE><Esc>", function()
          vim.bo.filetype = "markdown"
        end)
        assert.are.same({ true }, closed({ 1 }))
        assert.are.equal(-1, vim.api.nvim_win_call(had_folds, function()
          return vim.fn.foldclosed(1)
        end))
      end)

      it("stays open when setup turns fold_done off before insert mode ends", function()
        h.open({ "text" })
        h.type("i<PROBE><Esc>", function()
          h.open({ "# H", "- [x] a" })
          tickbox.setup({ fold = true })
        end)
        assert.are.equal(1, vim.fn.foldlevel(1))
        assert.are.same({ false }, closed({ 1 }))
      end)

      it("keeps closed folds closed when setup turns fold_done off", function()
        h.open({ "# H", "- [x] a" })
        tickbox.setup({ fold = true })
        assert.are.same({ true }, closed({ 1 }))
      end)

      it("shows the count on the heading it closed", function()
        tickbox.setup({ fold = true, fold_done = true, progress = true })
        h.open({ "# H", "- [x] a", "- [ ] b" })
        vim.cmd("3Tickbox toggle")
        assert.are.equal("# H 2/2", h.screen_line(1, { soft = true }):match("^# H %d/%d"))
      end)
    end)

    describe("without fold_done", function()
      it("is the default: nothing closes or opens by itself", function()
        tickbox.setup({ fold = true })
        h.open({ "# H", "- [x] a", "- [ ] b", "# I", "- [x] c" })
        assert.are.same({ false, false }, closed({ 1, 4 }))
        vim.cmd("3Tickbox toggle")
        assert.are.same({ false }, closed({ 1 }))
        close_at(4)
        vim.cmd("5Tickbox toggle")
        assert.are.same({ true }, closed({ 4 }))
      end)

      it("does nothing with fold off", function()
        tickbox.setup({ fold_done = true })
        vim.cmd("enew!")
        local before = fold_options()
        h.open({ "# H", "- [x] a" })
        assert.are.same(before, fold_options())
        assert.are.equal(0, vim.fn.foldlevel(1))
      end)
    end)
  end)
end)
