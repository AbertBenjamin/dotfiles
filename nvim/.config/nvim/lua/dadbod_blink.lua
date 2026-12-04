-- vim-dadbod-completion's blink source, with names that differ only in case
-- shown once. plugins/dadbod.lua adds lower-case copies of Oracle's schema
-- and table names so that frikorttjenester_q2. works like
-- FRIKORTTJENESTER_Q2.; the copy kept matches the case being typed.
local source = require("vim_dadbod_completion.blink")

local M = setmetatable({}, { __index = source })

function M.new()
  return setmetatable({}, { __index = M })
end

function M:get_completions(ctx, callback)
  local typed = ctx.line:sub(1, ctx.cursor[2]):match("[%w_]*$") or ""
  local wants_lower = typed:match("%l") ~= nil

  return source.get_completions(self, ctx, function(response)
    local index, items = {}, {}
    for _, item in ipairs(response.items or {}) do
      local key = item.label:lower() .. ":" .. tostring(item.kind)
      local i = index[key]
      if not i then
        table.insert(items, item)
        index[key] = #items
      elseif (item.label == item.label:lower()) == wants_lower then
        items[i] = item
      end
    end
    response.items = items
    callback(response)
  end)
end

return M
