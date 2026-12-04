-- Read by SQL*Plus when started from nvim (ORACLE_PATH/SQLPATH are set in
-- plugins/dadbod.lua). Plain columns, one row per line and no repeated
-- headers; plugins/dadbod.lua narrows each column to its data in the result
-- buffer. dadbod-ui reads this format for its table lists, so no CSV here.
set termout off
alter session set nls_date_format = 'YYYY-MM-DD HH24:MI:SS';
alter session set nls_timestamp_format = 'YYYY-MM-DD HH24:MI:SS.FF3';
set termout on
set linesize 32767
set pagesize 50000
set trimout on
set tab off
set long 100000
