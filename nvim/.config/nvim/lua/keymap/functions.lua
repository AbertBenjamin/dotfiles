
local M = {}

function M.jump_diag(direction)
  local go = direction == "next" and vim.diagnostic.goto_next or vim.diagnostic.goto_prev
  local ok = go({ severity = vim.diagnostic.severity.ERROR })
  if not ok then
    go({ severity = vim.diagnostic.severity.WARN })
  end
  vim.cmd("normal! zz")
end

function M.smart_move(key)
  return function()
    if vim.v.count > 0 then
      vim.cmd("mark '")
    end
    vim.cmd("normal! " .. vim.v.count1 .. key)
  end
end

local function jump(item)
  vim.cmd("normal! m'")
  local buf = item.bufnr or vim.fn.bufadd(item.filename)
  vim.bo[buf].buflisted = true
  vim.api.nvim_win_set_buf(0, buf)
  vim.api.nvim_win_set_cursor(0, { item.lnum, math.max(item.col - 1, 0) })
  vim.cmd("normal! zz")
end

vim.api.nvim_set_hl(0, "LspPickMatch", { default = true, bold = true, underline = true })

-- Syntax highlighting for one line of code, from the file's treesitter parser
local function highlight_code(buf, ns, row, col, text, filename)
  local ft = vim.filetype.match({ filename = filename })
  local lang = ft and vim.treesitter.language.get_lang(ft)
  local query = lang and vim.treesitter.query.get(lang, "highlights")
  if not query then return end
  local ok, parser = pcall(vim.treesitter.get_string_parser, text, lang)
  if not ok then return end
  for id, node in query:iter_captures(parser:parse()[1]:root(), text) do
    local name = query.captures[id]
    if not name:match("^_") and name ~= "spell" and name ~= "nospell" then
      local _, start_col, _, end_col = node:range()
      vim.api.nvim_buf_set_extmark(buf, ns, row, col + start_col, {
        end_col = col + end_col,
        hl_group = "@" .. name .. "." .. lang,
      })
    end
  end
end

-- Floating list at the cursor: syntax-highlighted code with the symbol
-- underlined on the left, the file (dimmed folder) and line on the right
local function menu(items, on_choice, title)
  local icons = package.loaded["mini.icons"]
  local rows, width = {}, 1
  for _, item in ipairs(items) do
    local raw = item.text or ""
    local indent = #raw:match("^%s*")
    local code = vim.trim(raw)
    local name = vim.fn.fnamemodify(item.filename, ":t")
    local dir = vim.fn.fnamemodify(item.filename, ":h:t") .. "/"
    local line = ":" .. item.lnum
    local icon, icon_hl = " ", nil
    if icons then icon, icon_hl = icons.get("file", name) end
    local loc_w = vim.fn.strdisplaywidth(dir .. name .. line)
    table.insert(rows, {
      item = item, code = code, indent = indent, name = name, dir = dir, line = line,
      icon = icon, icon_hl = icon_hl, loc_w = loc_w,
    })
    width = math.max(width, vim.fn.strdisplaywidth(icon .. code) + loc_w + 6)
  end
  width = math.min(width, math.floor(vim.o.columns * 0.8))

  local lines = {}
  for i, row in ipairs(rows) do
    local code = vim.fn.strcharpart(row.code, 0, math.max(width - row.loc_w - 7, 1))
    local pad = width - 3 - vim.fn.strdisplaywidth(row.icon .. code) - row.loc_w
    local prefix = " " .. row.icon .. " "
    lines[i] = prefix .. code .. string.rep(" ", math.max(pad, 2)) .. row.dir .. row.name .. row.line .. " "
    row.code_col = #prefix
    row.shown = code
    row.dir_col = #lines[i] - #row.dir - #row.name - #row.line - 1
  end

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  local ns = vim.api.nvim_create_namespace("lsp_pick")
  local function mark(row, col, len, hl, priority)
    vim.api.nvim_buf_set_extmark(buf, ns, row, col, { end_col = col + len, hl_group = hl, priority = priority })
  end
  for i, row in ipairs(rows) do
    local r = i - 1
    if row.icon_hl then mark(r, 1, #row.icon, row.icon_hl) end
    if i <= 200 then highlight_code(buf, ns, r, row.code_col, row.shown, row.item.filename) end
    local item = row.item
    if item.end_lnum == nil or item.end_lnum == item.lnum then
      local s = item.col - 1 - row.indent
      local e = math.min((item.end_col or item.col) - 1 - row.indent, #row.shown)
      if s >= 0 and e > s then mark(r, row.code_col + s, e - s, "LspPickMatch", 200) end
    end
    mark(r, row.dir_col, #row.dir, "PmenuExtra")
    mark(r, row.dir_col + #row.dir, #row.name, "Directory")
    mark(r, row.dir_col + #row.dir + #row.name, #row.line, "PmenuExtra")
  end
  vim.bo[buf].modifiable = false

  local height = math.min(#items, 15)
  local below = vim.o.lines - vim.fn.screenrow() - 2
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "cursor",
    row = below >= height + 2 and 1 or -(height + 2),
    col = 0,
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = title and string.format(" %s (%d) ", title, #items) or nil,
    title_pos = "left",
  })
  vim.wo[win].cursorline = true
  vim.wo[win].winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder,CursorLine:PmenuSel"

  local function close()
    if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
  end
  local function choose()
    local item = items[vim.api.nvim_win_get_cursor(win)[1]]
    close()
    on_choice(item)
  end
  local o = { buffer = buf, nowait = true, silent = true }
  for _, key in ipairs({ "<CR>", "<Tab>", "o" }) do vim.keymap.set("n", key, choose, o) end
  for _, key in ipairs({ "<Esc>", "q", "<C-c>" }) do vim.keymap.set("n", key, close, o) end
  vim.keymap.set("n", "<C-n>", "j", o)
  vim.keymap.set("n", "<C-p>", "k", o)
  vim.keymap.set("n", "<S-Tab>", "k", o)
  vim.api.nvim_create_autocmd("WinLeave", { buffer = buf, once = true, callback = close })
end

-- True if every item is the symbol under the cursor itself
local function at_cursor(items)
  local file = vim.api.nvim_buf_get_name(0)
  local pos = vim.api.nvim_win_get_cursor(0)
  local lnum, col = pos[1], pos[2] + 1
  for _, item in ipairs(items) do
    local end_lnum, end_col = item.end_lnum or item.lnum, item.end_col or item.col
    local inside = vim.fs.normalize(item.filename) == vim.fs.normalize(file)
      and (lnum > item.lnum or (lnum == item.lnum and col >= item.col))
      and (lnum < end_lnum or (lnum == end_lnum and col <= end_col))
    if not inside then return false end
  end
  return true
end

-- Locations from every attached server for an LSP method. Unlike vim.lsp.buf.*,
-- this always calls back, also when there are no results.
local function locations(method, callback)
  local win = vim.api.nvim_get_current_win()
  vim.lsp.buf_request_all(0, method, function(client)
    local params = vim.lsp.util.make_position_params(win, client.offset_encoding)
    if method == "textDocument/references" then params.context = { includeDeclaration = false } end
    return params
  end, function(results)
    local items = {}
    for client_id, res in pairs(results) do
      local client = vim.lsp.get_client_by_id(client_id)
      local result = res.result
      if client and result then
        if result.uri or result.targetUri then result = { result } end
        vim.list_extend(items, vim.lsp.util.locations_to_items(result, client.offset_encoding))
      end
    end
    callback(items)
  end)
end

-- LSP locations (definition, references, ...) in a completion-style menu instead
-- of the quickfix list. A single result jumps straight there. Going to the
-- definition while already on it shows its usages, as in IntelliJ.
function M.lsp_pick(method, usages_on_self, title)
  local pick
  pick = function(m, self_check)
    local word = vim.fn.expand("<cword>")
    local label = m == "textDocument/references" and ("Bruk av " .. word) or title or word
    -- Large searches (usages of a widely used type) can take a while
    local done = false
    vim.defer_fn(function()
      if not done then vim.api.nvim_echo({ { label .. " …", "Comment" } }, false, {}) end
    end, 300)
    locations(m, function(items)
      done = true
      vim.api.nvim_echo({ { "" } }, false, {})
      if self_check and #items > 0 and at_cursor(items) then
        return pick("textDocument/references", false)
      end
      if #items == 0 then
        vim.notify("Ingen treff: " .. label, vim.log.levels.INFO)
      elseif #items == 1 then
        jump(items[1])
      else
        menu(items, jump, label)
      end
    end)
  end
  return function() pick(method, usages_on_self) end
end

return M
