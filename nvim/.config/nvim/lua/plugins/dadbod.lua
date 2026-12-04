vim.pack.add({
  "https://github.com/tpope/vim-dadbod",
  "https://github.com/kristijanhusak/vim-dadbod-ui",
  "https://github.com/kristijanhusak/vim-dadbod-completion",
})

-- SQL*Plus (Oracle Instant Client, native: ~0.1 s per query) when installed,
-- else SQLcl (Java: ~1.5 s per query). Each reads login.sql from its own dir.
local sqlplus = vim.fn.exepath("sqlplus")
if sqlplus == "" then
  local local_install = vim.fn.expand("~/.local/opt/instantclient_23_3/sqlplus")
  if vim.fn.executable(local_install) == 1 then sqlplus = local_install end
end

local ora_bin
if sqlplus ~= "" then
  ora_bin = "sqlplus"
  vim.g.dbext_default_ORA_bin = sqlplus
  vim.env.NLS_LANG = vim.env.NLS_LANG or "AMERICAN_AMERICA.AL32UTF8"
  local dir = vim.fn.stdpath("config") .. "/sqlplus"
  vim.env.ORACLE_PATH = dir
  vim.env.SQLPATH = dir
elseif vim.fn.executable("sqlcl") == 1 then
  ora_bin = "sqlcl"
  vim.g.dbext_default_ORA_bin = "sqlcl"
  local sqlpath = vim.fn.stdpath("config") .. "/sqlcl"
  vim.env.SQLPATH = vim.env.SQLPATH and (sqlpath .. ":" .. vim.env.SQLPATH) or sqlpath
end

vim.g.db_ui_use_nerd_fonts = 1
vim.g.db_ui_show_database_icon = 1

-- SQL*Plus pads every column to its declared width (VARCHAR2(255) is 255
-- wide). The dashes under the headers mark each column, so cut the rows
-- there and pad each column only to its widest value. Numbers stay
-- right-aligned.
local function narrow_sqlplus_columns(lines)
  local out, i = {}, 1
  while i <= #lines do
    local dashes = lines[i + 1]
    if dashes and dashes:match("^%-+[%- ]*$") and dashes:find("^%-+") and lines[i]:match("%S") then
      local spans, pos = {}, 1
      while true do
        local s, e = dashes:find("%-+", pos)
        if not s then break end
        table.insert(spans, { s, e })
        pos = e + 1
      end
      local rows, j = { lines[i] }, i + 2
      while j <= #lines and lines[j]:match("%S") do
        table.insert(rows, lines[j])
        j = j + 1
      end
      local cells, widths, numeric = {}, {}, {}
      for r, line in ipairs(rows) do
        cells[r] = {}
        local ascii = not line:find("[\128-\255]")
        for c, span in ipairs(spans) do
          local last = c == #spans and #line or span[2]
          local value = ascii and line:sub(span[1], last)
            or vim.fn.strcharpart(line, span[1] - 1, (c == #spans and vim.fn.strchars(line) or span[2]) - span[1] + 1)
          value = vim.trim(value)
          cells[r][c] = value
          widths[c] = math.max(widths[c] or 0, vim.fn.strdisplaywidth(value))
          if r > 1 and value ~= "" and not value:match("^%-?[%d%.,]+$") then numeric[c] = false end
          if r > 1 and value ~= "" and numeric[c] == nil then numeric[c] = true end
        end
      end
      for r, row in ipairs(cells) do
        local parts = {}
        for c, value in ipairs(row) do
          local pad = string.rep(" ", widths[c] - vim.fn.strdisplaywidth(value))
          parts[c] = numeric[c] and (pad .. value) or (value .. pad)
        end
        table.insert(out, (table.concat(parts, " "):gsub("%s+$", "")))
        if r == 1 then
          local dash = {}
          for c = 1, #spans do dash[c] = string.rep("-", widths[c]) end
          table.insert(out, table.concat(dash, " "))
        end
      end
      i = j
    else
      table.insert(out, lines[i])
      i = i + 1
    end
  end
  return out
end

vim.api.nvim_create_autocmd("BufReadPost", {
  pattern = "*.dbout",
  callback = function(ev)
    local modifiable = vim.bo[ev.buf].modifiable
    vim.bo[ev.buf].modifiable = true
    if ora_bin == "sqlplus" then
      local lines = vim.api.nvim_buf_get_lines(ev.buf, 0, -1, false)
      vim.api.nvim_buf_set_lines(ev.buf, 0, -1, false, narrow_sqlplus_columns(lines))
    else
      -- SQLcl's ansiconsole format bolds the column headers with ANSI codes
      vim.api.nvim_buf_call(ev.buf, function()
        vim.cmd([[silent! keeppatterns keepjumps %s/\e\[[0-9;]*m//ge]])
      end)
    end
    vim.bo[ev.buf].modified = false
    vim.bo[ev.buf].modifiable = modifiable
  end,
})

-- Passwords in the macOS keychain instead of connections.json. Save a
-- connection without password (:DBUIAddConnection), then store the password
-- with :DBPassword; dadbod adds it whenever it connects. Without a stored
-- password dadbod asks after a failed login, as before.
local keychain_service = "dadbod"
local keychain_cache = {}

-- "user@host:port/service" for a URL with a user but no password
local function keychain_account(url)
  local user, rest = url:match("^oracle://([^:/@]+)@(.+)$")
  return user and (user .. "@" .. rest)
end

local function keychain_get(account)
  if keychain_cache[account] == nil then
    local res = vim.system({ "security", "find-generic-password", "-s", keychain_service, "-a", account, "-w" }, { text = true }):wait()
    keychain_cache[account] = res.code == 0 and vim.trim(res.stdout) or false
  end
  return keychain_cache[account] or nil
end

function _G.DadbodKeychainUrl(url)
  local account = keychain_account(url)
  local password = account and keychain_get(account)
  if not password then return url end
  local encoded = password:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end)
  return (url:gsub("^(oracle://[^:/@]+)@", "%1:" .. encoded:gsub("%%", "%%%%") .. "@", 1))
end

if vim.fn.executable("security") == 1 then
  -- Our own oracle adapter: every function of vim-dadbod's, with the keychain
  -- password added in canonicalize, which dadbod runs on every URL before it
  -- connects. g:db_adapter_oracle is dadbod's hook for replacing an adapter.
  vim.cmd("runtime autoload/db/adapter/oracle.vim")
  local defined = vim.api.nvim_exec2("function /^db#adapter#oracle#", { output = true }).output
  for name in defined:gmatch("db#adapter#oracle#([%w_]+)%(") do
    if name == "canonicalize" then
      vim.cmd([[
        function! DadbodOracle_canonicalize(url) abort
          return v:lua.DadbodKeychainUrl(db#adapter#oracle#canonicalize(a:url))
        endfunction
      ]])
    else
      vim.cmd(string.format([[
        function! DadbodOracle_%s(...) abort
          return call('db#adapter#oracle#%s', a:000)
        endfunction
      ]], name, name))
    end
  end
  vim.g.db_adapter_oracle = "DadbodOracle_"

  local function connections()
    local dir = vim.g.db_ui_save_location or "~/.local/share/db_ui"
    local path = vim.fs.joinpath(vim.fn.expand(dir), "connections.json")
    local ok, list = pcall(vim.json.decode, table.concat(vim.fn.readfile(path), ""))
    return ok and list or {}
  end

  local function save_password(url)
    local account = keychain_account(url)
    if not account then
      return vim.notify("Trenger en oracle://bruker@… URL uten passord: " .. url, vim.log.levels.WARN)
    end
    local password = vim.fn.inputsecret("Passord for " .. account .. ": ")
    if password == "" then return end
    local res = vim.system({ "security", "add-generic-password", "-U", "-s", keychain_service, "-a", account, "-w", password }):wait()
    if res.code ~= 0 then return vim.notify("Kunne ikke lagre i nøkkelringen", vim.log.levels.ERROR) end
    keychain_cache[account] = nil
    vim.notify("Passord lagret for " .. account)
  end

  vim.api.nvim_create_user_command("DBPassword", function()
    local candidates = vim.tbl_filter(function(c) return keychain_account(c.url) end, connections())
    if #candidates == 0 then return vim.notify("Ingen tilkoblinger uten passord i connections.json") end
    vim.ui.select(candidates, {
      prompt = "Lagre passord for",
      format_item = function(c) return c.name .. "  (" .. keychain_account(c.url) .. ")" end,
    }, function(c) if c then save_password(c.url) end end)
  end, { desc = "Store a dadbod connection's password in the macOS keychain" })
end

-- Keep query buffers between sessions, and don't run the whole buffer on :w
vim.g.db_ui_tmp_query_location = vim.fn.stdpath("data") .. "/db_ui/queries"
vim.g.db_ui_execute_on_save = 0

-- vim-dadbod-completion's Oracle queries are shell commands (echo "…" | ),
-- but it sends them to sqlplus/sqlcl as SQL on stdin, so Oracle never got
-- table, schema or column suggestions. Send the SQL alone, and parse only
-- the rows after the dashes under the headers (sqlplus prints a banner
-- first when it reads from stdin).
vim.cmd([=[
  function! DadbodStripEcho(query) abort
    return substitute(substitute(a:query, '^echo "', '', ''), '"\s*|\s*$', '', '')
  endfunction

  function! DadbodAfterDashes(lines) abort
    let i = match(a:lines, '^-\+\( \+-\+\)*$')
    return i < 0 ? a:lines : a:lines[i + 1 :]
  endfunction

  " Oracle stores names in upper case, and the completion looks schemas and
  " tables up by exact name, so frikorttjenester_q2. and t_borger. found
  " nothing and fell back to every table. Add each row again in lower case;
  " lua/dadbod_blink.lua removes the doubled suggestions.
  function! DadbodWithLower(rows) abort
    let lower = filter(map(deepcopy(a:rows), {_, r -> [tolower(r[0]), r[1]]}), {i, r -> r[0] !=# a:rows[i][0]})
    return a:rows + lower
  endfunction

  function! DadbodFixOracleCompletion() abort
    let scheme = vim_dadbod_completion#schemas#get('oracle')
    if empty(scheme) || get(scheme, 'fixed', 0) | return | endif
    for key in ['schemas_query', 'column_query', 'count_column_query']
      let scheme[key] = DadbodStripEcho(scheme[key])
    endfor
    let g:DadbodOracleTableColumnQuery = scheme.table_column_query
    let scheme.table_column_query = {table -> DadbodStripEcho(g:DadbodOracleTableColumnQuery(table))}
    let g:DadbodOracleSchemasParser = scheme.schemas_parser
    let scheme.schemas_parser = {lines -> DadbodWithLower(g:DadbodOracleSchemasParser(DadbodAfterDashes(lines)))}
    let g:DadbodOracleColumnParser = scheme.column_parser
    let scheme.column_parser = {lines -> DadbodWithLower(g:DadbodOracleColumnParser(DadbodAfterDashes(lines)))}
    let scheme.count_parser = {lines -> str2nr(trim(get(DadbodAfterDashes(lines), 0, '0')))}
    let scheme.fixed = 1
  endfunction
]=])
pcall(vim.fn.DadbodFixOracleCompletion)

-- Opening DBUI in a fresh nvim (nvim +DBUI, ctrl+space>d in Rex) reopens
-- the query buffer used last, through the drawer so it gets its connection
vim.cmd([[
  function! DbuiOpenLastQuery() abort
    let files = glob(g:db_ui_tmp_query_location . '/*', 1, 1)
    if empty(files) | return | endif
    let last = sort(files, {a, b -> getftime(b) - getftime(a)})[0]
    let drawer = db_ui#drawer#get()
    for db in values(drawer.dbui.dbs)
      if index(db.buffers.list, last) > -1
        let db.expanded = 1
        let db.buffers.expanded = 1
        call drawer.toggle_db(db)
        call drawer.render()
        call drawer.get_query().open({'type': 'buffer', 'dbui_db_key_name': db.key_name, 'file_path': last}, 'edit')
        return
      endif
    endfor
  endfunction
]])

local reopened = false
vim.api.nvim_create_autocmd("User", {
  pattern = "DBUIOpened",
  callback = function()
    if reopened then return end
    reopened = true
    -- Only when nothing else is open besides the drawer
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local buf = vim.api.nvim_win_get_buf(win)
      if vim.bo[buf].filetype ~= "dbui" and (vim.api.nvim_buf_get_name(buf) ~= "" or vim.bo[buf].modified) then return end
    end
    vim.schedule(function() pcall(vim.fn.DbuiOpenLastQuery) end)
  end,
})

-- DBUI in its own tab: go to it if it is open, else open it there
vim.keymap.set("n", "<leader>D", function()
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
      if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "dbui" then
        return vim.api.nvim_set_current_tabpage(tab)
      end
    end
  end
  vim.cmd("tab DBUI")
end, { desc = "Database UI" })

-- Run the statement under the cursor: the block of lines around it,
-- delimited by blank lines. Goes through dadbod-ui so bind params still work.
local function run_statement()
  local is_blank = function(l) return vim.fn.getline(l):match("^%s*$") ~= nil end
  local cur = vim.fn.line(".")
  if is_blank(cur) then return end
  local first, last = cur, cur
  while first > 1 and not is_blank(first - 1) do first = first - 1 end
  while last < vim.fn.line("$") and not is_blank(last + 1) do last = last + 1 end

  local view = vim.fn.winsaveview()
  vim.cmd("normal! " .. first .. "GV" .. last .. "G\27")
  vim.fn.winrestview(view)
  vim.api.nvim_feedkeys(vim.keycode("gv<Plug>(DBUI_ExecuteQuery)"), "m", false)
end

local function map_run(buf)
  vim.keymap.set("n", "<leader>e", run_statement, { buffer = buf, desc = "Run statement under cursor" })
  vim.keymap.set("v", "<leader>e", "<Plug>(DBUI_ExecuteQuery)", { buffer = buf, desc = "Run selection" })
  -- Ctrl+Enter / Cmd+Enter as in IntelliJ (Ghostty and Rex config pass them through)
  for _, key in ipairs({ "<C-CR>", "<D-CR>" }) do
    vim.keymap.set("n", key, run_statement, { buffer = buf, desc = "Run statement under cursor" })
    vim.keymap.set("i", key, function()
      vim.cmd.stopinsert()
      vim.schedule(run_statement)
    end, { buffer = buf, desc = "Run statement under cursor" })
    vim.keymap.set("v", key, "<Plug>(DBUI_ExecuteQuery)", { buffer = buf, desc = "Run selection" })
  end
end

-- Only in dadbod-ui query buffers. dadbod-ui may set dbui_db_key_name after
-- the filetype, so check again on the next tick.
vim.api.nvim_create_autocmd("FileType", {
  pattern = { "sql", "mysql", "plsql" },
  callback = function(ev)
    vim.schedule(function()
      if vim.api.nvim_buf_is_valid(ev.buf) and vim.b[ev.buf].dbui_db_key_name then
        map_run(ev.buf)
      end
    end)
  end,
})
