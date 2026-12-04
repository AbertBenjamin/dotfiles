-- Read by SQLcl when started from nvim (SQLPATH is set in plugins/dadbod.lua).
-- ansiconsole sizes each column to its data, one row per line. It bolds the
-- headers with ANSI codes, which plugins/dadbod.lua strips from result buffers.
set termout off
set sqlformat ansiconsole
set pagesize 50000
set termout on
