-- The task state alphabet. Every table keyed by state in the other modules derives from
-- this one, so a new state is an edit here plus docs.
local M = {}

-- Cycle order. The first entry must stay unchecked: `toggled` sends a done task there.
M.order = { "unchecked", "in_progress", "checked", "cancelled" }

-- Per state: `interior` is the character written between the brackets, `reads` any
-- others read as the same state; `highlight` is the group its glyph is drawn with and
-- `link` the group that defaults to; `icon` the default glyph; `role` is how the state
-- figures in counts: "open", "underway", "done" or "excluded"; `successor` is filled in
-- from `order` below.
M.states = {
  unchecked = { interior = " ", highlight = "TickboxUnchecked", link = "Comment", icon = "󰄱", role = "open" },
  in_progress = { interior = "/", highlight = "TickboxInProgress", link = "DiagnosticWarn", icon = "󰡖", role = "underway" },
  checked = { interior = "x", reads = { "X" }, highlight = "TickboxChecked", link = "DiagnosticOk", icon = "󰱒", role = "done" },
  cancelled = { interior = "-", highlight = "TickboxCancelled", link = "Comment", icon = "󰅗", role = "excluded" },
}

-- State by interior character, `reads` included.
M.of_interior = {}

for i, name in ipairs(M.order) do
  local entry = M.states[name]
  entry.successor = M.order[i % #M.order + 1]
  M.of_interior[entry.interior] = name
  if entry.role == "done" then
    -- Exactly one state has the "done" role, so this assignment happens once.
    M.done = name
  elseif entry.role == "underway" then
    -- Likewise one state has the "underway" role: the one a parent takes once work
    -- under it has started and until all of it is done.
    M.underway = name
  end
  for _, char in ipairs(entry.reads or {}) do
    M.of_interior[char] = name
  end
end

function M.is_done(name)
  return M.states[name].role == "done"
end

-- Whether work on a task in the state has begun: under way or finished.
function M.is_started(name)
  local role = M.states[name].role
  return role == "underway" or role == "done"
end

-- Whether a task in the state appears in done/total counts.
function M.counts(name)
  return M.states[name].role ~= "excluded"
end

-- Toggle is a done/not-done switch: the done state returns to unchecked, and every
-- other state becomes done.
function M.toggled(name)
  return M.is_done(name) and M.order[1] or M.done
end

return M
