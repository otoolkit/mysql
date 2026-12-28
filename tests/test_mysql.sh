#!/usr/bin/env bash
# 新增 MySQL 领域命令：用假 mysql/mysqldump 客户端做离线测试。
set -u
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/test_helper.sh"

ENTRY="$TEST_ROOT/bin/mysqltoolbox"
WORK=$(tmpdir)
export HOME="$WORK/home"
mkdir -p "$HOME" "$WORK/bin"
export MYTB_LOG_DIR="$WORK/logs"
export MYTB_BACKUP_DIR="$WORK/backups"
export MYTB_QUERY_TIMEOUT=10
export FAKE_LOG="$WORK/fake.log"
: >"$FAKE_LOG"

cat >"$WORK/bin/fake-mysql" <<'FAKE_MYSQL'
#!/usr/bin/env bash
set -u
log="${FAKE_LOG:-/dev/null}"
printf 'CALL\n' >>"$log"
printf 'FIRST:%s\n' "${1:-}" >>"$log"
for a in "$@"; do printf 'ARG:%s\n' "$a" >>"$log"; done
sql=""
prev=""
skip=0
for a in "$@"; do
  case "$prev" in -e) sql="$a" ;; esac
  [ "$a" = "--skip-column-names" ] && skip=1
  prev="$a"
done

emit_table() {
  if [ "$skip" != "1" ]; then printf '%b\n' "$1"; fi
  shift
  local l
  for l in "$@"; do printf '%b\n' "$l"; done
}
emit_rows() {
  local l
  for l in "$@"; do printf '%b\n' "$l"; done
}

if [ -z "$sql" ]; then
  n=$(wc -c | tr -d ' ')
  printf 'STDIN:%s\n' "$n" >>"$log"
  exit 0
fi
printf 'SQL:%s\n' "$sql" >>"$log"

case "$sql" in
  "SELECT 1")
    printf '1\n'
    ;;
  "SELECT VERSION(), @@version_comment")
    if [ "${FAKE_OLD:-0}" = "1" ]; then
      printf '5.7.44\tMySQL Community Server (GPL)\n'
    else
      printf '8.0.36\tMySQL Community Server - GPL\n'
    fi
    ;;
  "SELECT @@read_only")
    if [ "${FAKE_READONLY:-0}" = "1" ]; then printf '1\n'; else printf '0\n'; fi
    ;;
  "SELECT @@super_read_only") printf '0\n' ;;
  "SELECT @@hostname") printf 'db1\n' ;;
  "SELECT @@performance_schema") printf '%s\n' "${FAKE_PS:-1}" ;;
  "SELECT @@log_bin") printf '%s\n' "${FAKE_LOGBIN:-1}" ;;
  "SELECT @@log_output") printf 'TABLE\n' ;;
  "SELECT @@read_only"*) printf '0\n' ;;
  *"SHOW GLOBAL STATUS WHERE Variable_name IN"*)
    emit_rows 'Uptime\t12345' 'Threads_connected\t5' 'Threads_running\t1' 'Questions\t999' 'Slow_queries\t3' 'Aborted_connects\t0'
    ;;
  "SHOW GLOBAL VARIABLES LIKE"*)
    emit_table 'Variable_name\tValue' 'innodb_buffer_pool_size\t134217728' 'innodb_flush_log_at_trx_commit\t1' 'innodb_log_file_size\t50331648'
    ;;
  *"information_schema.SCHEMATA"*)
    emit_table 'SCHEMA_NAME\tDEFAULT_CHARACTER_SET_NAME\tDEFAULT_COLLATION_NAME' 'business\tutf8mb4\tutf8mb4_0900_ai_ci' 'mysql\tutf8mb4\tutf8mb4_0900_ai_ci'
    ;;
  *"information_schema.TABLES"*)
    case "$sql" in
      *"DATA_FREE"*)
        emit_table 'TABLE_SCHEMA\tTABLE_NAME\tDATA_MB\tFREE_MB\tFREE_PCT' 'business\torders\t120.50\t30.25\t25.1'
        ;;
      *"AS DATA_MB"*)
        emit_table 'TABLE_SCHEMA\tTABLE_NAME\tENGINE\tAPPROX_ROWS\tDATA_MB\tINDEX_MB\tTOTAL_MB' 'business\torders\tInnoDB\t100000\t120.50\t20.00\t140.50'
        ;;
      *"TABLE_COMMENT"*)
        emit_table 'TABLE_SCHEMA\tTABLE_NAME\tENGINE\tAPPROX_ROWS\tTOTAL_MB\tTABLE_COMMENT' 'business\torders\tInnoDB\t100000\t140.50\torder table'
        ;;
      *)
        emit_table 'TABLE_NAME\tENGINE\tAPPROX_ROWS\tTABLE_COMMENT' 'orders\tInnoDB\t100000\torder table' 'users\tInnoDB\t5000\tuser table'
        ;;
    esac
    ;;
  *"information_schema.COLUMNS"*)
    emit_table 'COLUMN_NAME\tCOLUMN_TYPE\tIS_NULLABLE\tCOLUMN_KEY\tCOLUMN_DEFAULT\tEXTRA\tCOLUMN_COMMENT' 'id\tbigint\tNO\tPRI\t\tauto_increment\t' 'status\tvarchar(16)\tNO\t\t\t\tstatus'
    ;;
  "SHOW CREATE TABLE"*)
    printf 'users\tCREATE TABLE `users` (\\n  `id` bigint NOT NULL\\n)\n'
    ;;
  *"information_schema.STATISTICS"*)
    emit_table 'TABLE_NAME\tINDEX_NAME\tUNIQUENESS\tCOLUMNS\tINDEX_TYPE' 'orders\tPRIMARY\tUNIQUE\tid\tBTREE' 'orders\tidx_status\tNON_UNIQUE\tstatus\tBTREE'
    ;;
  *"table_io_waits_summary_by_index_usage"*)
    emit_table 'OBJECT_SCHEMA\tOBJECT_NAME\tINDEX_NAME' 'business\torders\tidx_old'
    ;;
  *"SHOW REPLICA STATUS"*)
    if [ "${FAKE_OLD:-0}" = "1" ] || [ "${FAKE_REPLICA_FAIL:-0}" = "1" ]; then
      printf 'ERROR 1064: unsupported\n' >&2
      exit 1
    fi
    hdr='Channel_Name\tSource_Host\tSource_Port\tReplica_IO_Running\tReplica_SQL_Running\tSeconds_Behind_Source\tLast_IO_Error\tLast_SQL_Error\tReplica_SQL_Running_State\tSource_Log_File\tRead_Source_Log_Pos\tExec_Source_Log_Pos\tRetrieved_Gtid_Set\tExecuted_Gtid_Set\tAuto_Position'
    if [ "${FAKE_MULTI:-0}" = "1" ]; then
      emit_table "$hdr" \
        'ch1\t10.0.0.1\t3306\tYes\tYes\t0\t\t\tWaiting for source\tbinlog.000001\t100\t100\tuuid:1-5\tuuid:1-5\t1' \
        'ch2\t10.0.0.2\t3306\tYes\tYes\tNULL\t\t\tWaiting for source\tbinlog.000002\t50\t50\tuuid:1-6\tuuid:1-6\t1'
    else
      emit_table "$hdr" 'default\t10.0.0.1\t3306\tYes\tYes\t0\t\t\tWaiting for source\tbinlog.000001\t100\t100\tuuid:1-5\tuuid:1-5\t1'
    fi
    ;;
  *"SHOW SLAVE STATUS"*)
    hdr='Channel_Name\tMaster_Host\tMaster_Port\tSlave_IO_Running\tSlave_SQL_Running\tSeconds_Behind_Master\tLast_IO_Error\tLast_SQL_Error\tSlave_SQL_Running_State\tMaster_Log_File\tRead_Master_Log_Pos\tExec_Master_Log_Pos\tRetrieved_Gtid_Set\tExecuted_Gtid_Set\tAuto_Position'
    emit_table "$hdr" 'default\t10.0.0.1\t3306\tYes\tYes\t0\t\t\tWaiting for master\tbinlog.000001\t100\t100\tuuid:1-5\tuuid:1-5\t1'
    ;;
  "SELECT @@gtid_mode") printf 'ON\n' ;;
  "SELECT @@enforce_gtid_consistency") printf 'ON\n' ;;
  "SELECT @@gtid_executed") printf 'uuid:1-10\n' ;;
  "SELECT @@gtid_purged") printf '\n' ;;
  "SELECT @@server_uuid") printf 'uuid-1234\n' ;;
  "SELECT @@binlog_format") printf 'ROW\n' ;;
  "SELECT @@gtid_current_pos") exit 1 ;;
  "SHOW BINARY LOGS")
    emit_table 'Log_name\tFile_size\tEncrypted' 'binlog.000001\t1048576\tNo' 'binlog.000002\t2048\tNo'
    ;;
  "SHOW BINARY LOG STATUS") printf 'ERROR 1064: unknown\n' >&2; exit 1 ;;
  "SHOW MASTER STATUS")
    emit_table 'File\tPosition\tBinlog_Do_DB\tBinlog_Ignore_DB\tExecuted_Gtid_Set' 'binlog.000002\t2048\t\t\tuuid:1-10'
    ;;
  "SHOW BINLOG EVENTS"*)
    emit_table 'Log_name\tPos\tEvent_type\tServer_id\tEnd_log_pos\tInfo' 'binlog.000002\t4\tFormat_desc\t1\t123\tServer ver: 8.0.36'
    ;;
  *"events_statements_summary_by_digest"*)
    emit_table 'DIGEST_TEXT\tSCHEMA_NAME\tCOUNT_STAR\tAVG_MS\tTOTAL_MS\tSUM_ROWS_EXAMINED\tSUM_ROWS_SENT\tSUM_CREATED_TMP_TABLES\tSUM_NO_INDEX_USED\tSUM_ERRORS' 'SELECT * FROM orders WHERE id = ?\tbusiness\t42\t12.30\t516.60\t4200\t42\t0\t0\t0'
    ;;
  *"mysql.slow_log"*)
    emit_rows '2026-12-22 10:00:00\troot@localhost\t1.23\t0.01\t10\t1000\tbusiness\tSELECT * FROM users WHERE id=1'
    ;;
  "SELECT w.REQUESTING_ENGINE_TRANSACTION_ID"*)
    if [ "${FAKE_LOCKS_PS_FAIL:-0}" = "1" ]; then printf 'ERROR 1146: no table\n' >&2; exit 1; fi
    emit_table 'waiting_trx\tblocking_trx\twaiting_id\tblocking_id\tdb_name\ttable_name\tindex_name\twaiting_lock_mode\tblocking_lock_mode\tlock_type\tlock_status' '100\t90\t12\t11\tbusiness\torders\tPRIMARY\tX\tX,REC_NOT_GAP\tRECORD\tWAITING'
    ;;
  *"INNODB_LOCK_WAITS"*)
    emit_table 'waiting_trx\tblocking_trx\twaiting_id\tblocking_id\tdb_name\ttable_name\tindex_name\twaiting_lock_mode\tblocking_lock_mode\tlock_type\tlock_status' '100\t90\t12\t11\t\t\t\t\t\t\t'
    ;;
  "SELECT COUNT(*) FROM performance_schema.data_lock_waits") printf '0\n' ;;
  "SELECT COUNT(*) FROM information_schema.INNODB_TRX"*) printf '0\n' ;;
  "SELECT trx_id, trx_state"*)
    emit_rows "4210\tRUNNING\t2026-12-22 10:00:00\t120\t12\t3\t1\tSELECT * FROM orders WHERE note='secret'"
    ;;
  "SHOW ENGINE INNODB STATUS")
    printf 'InnoDB\t\t'
    cat <<'STATUS'
==============================2026-12-22 10:00:00 0x123 INNODB MONITOR OUTPUT
History list length 42
Buffer pool hit rate 999 / 1000, young-making rate 0 / 1000
Pending normal aio reads: 0 [0, 0] , aio writes: 0 [0, 0]
Pending flushes (fsync) log: 0; buffer pool: 0
Log sequence number 12345678
Last checkpoint at 12340000
------------------------
LATEST DETECTED DEADLOCK
------------------------
*** (1) TRANSACTION:
TRANSACTION 420, ACTIVE 5 sec
*** WE ROLL BACK TRANSACTION (1)
------------------------
TRANSACTIONS
------------
Trx id counter 500
STATUS
    ;;
  *"INNODB_BUFFER_POOL_STATS"*)
    if [ "${FAKE_NO_BP_STATS:-0}" = "1" ]; then printf 'ERROR 1146: no table\n' >&2; exit 1; fi
    emit_table 'POOL_ID\tPOOL_SIZE\tFREE_BUFFERS\tDATABASE_PAGES\tMODIFIED_DATABASE_PAGES\tHIT_RATE\tNUMBER_PAGES_READ\tNUMBER_PAGES_WRITTEN\tNUMBER_PAGES_GET' '0\t8192\t100\t8000\t120\t999\t10\t5\t100000'
    ;;
  "SHOW GLOBAL STATUS LIKE 'Innodb_buffer_pool%'")
    emit_table 'Variable_name\tValue' 'Innodb_buffer_pool_pages_total\t8192' 'Innodb_buffer_pool_read_requests\t100000'
    ;;
  *"information_schema.PROCESSLIST ORDER BY TIME"*)
    emit_rows "9\tapp\t10.0.0.2:5555\tbusiness\tQuery\t12\tSending data\tSELECT * FROM users WHERE password='supersecret'" "10\tapp\t10.0.0.3:5555\t\tQuery\t5\t\tSELECT 1"
    ;;
  "SELECT ID, IFNULL(USER"*)
    if [ "${FAKE_NO_PROC_ID:-}" != "" ] && [ "$sql" = "SELECT ID, IFNULL(USER,'') AS USER, IFNULL(HOST,'') AS HOST, IFNULL(DB,'') AS DB, IFNULL(COMMAND,'') AS COMMAND, TIME, IFNULL(STATE,'') AS STATE, IFNULL(INFO,'') AS INFO FROM information_schema.PROCESSLIST WHERE ID = ${FAKE_NO_PROC_ID:-0}" ]; then
      exit 0
    fi
    if [ "${FAKE_EMPTY_DB:-0}" = "1" ]; then
      emit_rows '9\tapp\t10.0.0.2:5555\t\tSleep\t12\t\t'
    else
      emit_rows '9\tapp\t10.0.0.2:5555\tbusiness\tSleep\t12\t\t'
    fi
    ;;
  "SELECT User, Host, plugin, account_locked FROM mysql.user"*)
    emit_table 'User\tHost\tplugin\taccount_locked' 'root\tlocalhost\tcaching_sha2_password\tN' 'app\t%\tmysql_native_password\tN' 'anon\t%\t\tN'
    ;;
  "SHOW GRANTS FOR 'app'@'%'")
    emit_rows 'GRANT USAGE ON *.* TO `app`@`%`' 'GRANT SELECT ON `business`.* TO `app`@`%`'
    ;;
  "SHOW GRANTS FOR 'missing'@'%'")
    printf 'ERROR 1141: There is no such grant defined\n' >&2
    exit 1
    ;;
  "SHOW GRANTS")
    emit_rows 'GRANT ALL PRIVILEGES ON *.* TO `root`@`localhost` WITH GRANT OPTION'
    ;;
  "SELECT IF(User='',1,0) AS ANON, Host, IFNULL(User,'') AS USER_NAME, IFNULL(plugin,'') AS PLUGIN FROM mysql.user ORDER BY User, Host")
    if [ "${FAKE_AUDIT_NOUSER:-0}" = "1" ]; then
      printf 'ERROR 1142: SELECT command denied\n' >&2
      exit 1
    fi
    if [ "${FAKE_AUDIT_CLEAN:-0}" = "1" ]; then
      emit_rows '0\tlocalhost\troot\tcaching_sha2_password'
    else
      emit_rows '1\t%\t\t' '0\t%\tapp\tmysql_native_password' '0\tlocalhost\troot\tcaching_sha2_password'
    fi
    ;;
  "SHOW GLOBAL VARIABLES WHERE Variable_name IN ("*)
    emit_rows 'local_infile\tOFF' 'secure_file_priv\t/var/lib/mysql-files/' 'have_ssl\tYES' 'tls_version\tTLSv1.2,TLSv1.3' 'require_secure_transport\tON' 'skip_name_resolve\tON' 'bind_address\t127.0.0.1' 'default_authentication_plugin\tcaching_sha2_password' 'general_log\tOFF'
    ;;
  "SHOW GLOBAL VARIABLES WHERE Variable_name"*)
    emit_rows 'max_connections\t151'
    ;;
  "SELECT @@datadir")
    printf '%s\n' "${FAKE_DATADIR:-/tmp}"
    ;;
  "KILL "*) exit 0 ;;
  *) exit 0 ;;
esac
FAKE_MYSQL
chmod +x "$WORK/bin/fake-mysql"

cat >"$WORK/bin/fake-mysqldump" <<'FAKE_DUMP'
#!/usr/bin/env bash
set -u
log="${FAKE_LOG:-/dev/null}"
printf 'DFIRST:%s\n' "${1:-}" >>"$log"
for a in "$@"; do printf 'DARG:%s\n' "$a" >>"$log"; done
case " $* " in
  *" --help "*)
    printf '%s\n' '--set-gtid-purged --no-tablespaces --column-statistics'
    exit 0
    ;;
esac
if [ "${FAKE_DUMP_FAIL:-0}" = "1" ]; then
  printf 'mysqldump: Got error: 1045: Access denied\n' >&2
  exit 2
fi
printf -- '-- MySQL dump\nCREATE TABLE users (id int);\n'
FAKE_DUMP
chmod +x "$WORK/bin/fake-mysqldump"

cat >"$WORK/bin/fake-xtrabackup" <<'FAKE_XB'
#!/usr/bin/env bash
set -u
log="${FAKE_LOG:-/dev/null}"
printf 'XFIRST:%s\n' "${1:-}" >>"$log"
for a in "$@"; do printf 'XARG:%s\n' "$a" >>"$log"; done
case " $* " in
  *" --version "*)
    printf 'xtrabackup version 8.0.35 based on MySQL server 8.0.35\n'
    exit 0
    ;;
esac
if [ "${FAKE_XB_FAIL:-0}" = "1" ]; then
  printf 'xtrabackup: error: cannot connect to server\n' >&2
  exit 1
fi
td=""
for a in "$@"; do
  case "$a" in --target-dir=*) td="${a#--target-dir=}" ;; esac
done
if [ -z "$td" ]; then printf 'missing target dir\n' >&2; exit 2; fi
mkdir -p "$td/data"
printf 'backup ok\n' >"$td/xtrabackup_checkpoints"
printf 'xtrabackup: completed OK!\n'
FAKE_XB
chmod +x "$WORK/bin/fake-xtrabackup"

export MYTB_CLIENT="$WORK/bin/fake-mysql"
export MYTB_DUMP_BIN="$WORK/bin/fake-mysqldump"

CRED="$WORK/credentials.cnf"
printf '[client]\nuser=tester\npassword=fake-secret\n' >"$CRED"
chmod 600 "$CRED"

assert_exit_code 0 "$ENTRY" instance add demo --host 10.0.0.1 --port 3306 --user monitor --database business --credential-file "$CRED"
assert_exit_code 0 "$ENTRY" instance use demo
assert_exit_code 0 "$ENTRY" instance add prod1 --host 10.0.0.2 --port 3306 --user monitor --database business --credential-file "$CRED" --env production --role replica

# CASE: status / variables / databases / tables / schema / indexes
out=$("$ENTRY" status 2>/dev/null)
assert_contains "$out" "role: primary"
out=$("$ENTRY" status --json 2>/dev/null)
assert_contains "$out" '"read_only":false'
assert_contains "$out" '"uptime":12345'
assert_contains "$out" '"version":"8.0.36"'

out=$("$ENTRY" variables 'innodb%' --limit 1 2>/dev/null)
assert_contains "$out" "innodb_buffer_pool_size"
assert_not_contains "$out" "innodb_log_file_size"
out=$("$ENTRY" variables 'innodb%' --json 2>/dev/null)
assert_contains "$out" '"Variable_name":"innodb_buffer_pool_size"'

out=$("$ENTRY" databases --json 2>/dev/null)
assert_contains "$out" '"SCHEMA_NAME":"business"'

out=$("$ENTRY" tables business --limit 10 --json 2>/dev/null)
assert_contains "$out" '"TABLE_NAME":"orders"'
assert_exit_code 2 "$ENTRY" tables "business' OR 1=1"

out=$("$ENTRY" schema business orders --json 2>/dev/null)
assert_contains "$out" '"COLUMN_NAME":"id"'
out=$("$ENTRY" schema business orders --create 2>/dev/null)
assert_contains "$out" "CREATE TABLE"
assert_exit_code 2 "$ENTRY" schema business 'bad`name'

out=$("$ENTRY" indexes business orders --json 2>/dev/null)
assert_contains "$out" '"INDEX_NAME":"idx_status"'
out=$("$ENTRY" indexes business --unused --json 2>/dev/null)
assert_contains "$out" '"INDEX_NAME":"idx_old"'

# CASE: processlist 脱敏与 JSON
out=$("$ENTRY" processlist 2>/dev/null)
assert_contains "$out" "SELECT * FROM users WHERE password='?'"
assert_not_contains "$out" "supersecret"
out=$("$ENTRY" processlist --json 2>/dev/null)
assert_contains "$out" '"command":"Query"'
assert_not_contains "$out" "supersecret"
# 空 DB 的中间列不能错位
assert_contains "$out" '"id":"10","user":"app","host":"10.0.0.3:5555","db":"","command":"Query","time":"5","state":"","info":"SELECT 1"' "processlist preserves empty DB field"

# CASE: replication 主从解析 / 多通道 / 老版本回退
out=$("$ENTRY" replication --json 2>/dev/null)
assert_contains "$out" '"source":"REPLICA"'
assert_contains "$out" '"io_running":"Yes"'
assert_contains "$out" '"lag_seconds":0'
out=$(FAKE_MULTI=1 "$ENTRY" replication --json 2>/dev/null)
assert_contains "$out" '"channel":"ch2"'
assert_contains "$out" '"lag_seconds":null'
out=$(FAKE_OLD=1 "$ENTRY" replication --json 2>/dev/null)
assert_contains "$out" '"source":"SLAVE"'
assert_contains "$out" '"source_host":"10.0.0.1"'
assert_contains "$out" '"last_io_error":""' "replication empty middle error field preserved"
assert_contains "$out" '"sql_running_state":"Waiting for master"' "replication state after empty fields preserved"

# CASE: gtid / binlog
out=$("$ENTRY" gtid --json 2>/dev/null)
assert_contains "$out" '"gtid_mode":"ON"'
out=$("$ENTRY" binlog list --json 2>/dev/null)
assert_contains "$out" '"Log_name":"binlog.000001"'
out=$("$ENTRY" binlog status --json 2>/dev/null)
assert_contains "$out" '"File":"binlog.000002"'
out=$("$ENTRY" binlog events binlog.000002 --limit 5 --json 2>/dev/null)
assert_contains "$out" '"Event_type":"Format_desc"'
assert_exit_code 2 "$ENTRY" binlog events ../evil
out=$(FAKE_LOGBIN=0 "$ENTRY" binlog list --json 2>/dev/null)
assert_contains "$out" '"enabled":false'

# CASE: digest / slowlog / locks / transactions / deadlocks / innodb / bufferpool / 空间
out=$("$ENTRY" digest --json 2>/dev/null)
assert_contains "$out" '"COUNT_STAR":"42"'
rc=0
FAKE_PS=0 "$ENTRY" digest --json >/dev/null 2>&1 || rc=$?
assert_eq 3 "$rc" "digest skips when performance_schema disabled"

out=$("$ENTRY" slowlog table --json 2>/dev/null)
assert_contains "$out" '"start_time":"2026-12-22 10:00:00"'
SLOW="$WORK/slow.log"
cat >"$SLOW" <<'SLOWLOG'
# Time: 2026-12-22T10:00:00.000000Z
# User@Host: root[root] @ localhost []  Id: 1
# Query_time: 2.500000  Lock_time: 0.001000 Rows_sent: 10  Rows_examined: 5000
SET timestamp=1700000000;
SELECT * FROM users WHERE token='abc123';
# Time: 2026-12-22T10:01:00.000000Z
# User@Host: root[root] @ localhost []  Id: 1
# Query_time: 0.100000  Lock_time: 0.000000 Rows_sent: 1  Rows_examined: 10
SET timestamp=1700000060;
SELECT 1;
SLOWLOG
out=$("$ENTRY" slowlog file "$SLOW" --limit 1 --json 2>/dev/null)
assert_contains "$out" '"query_time":"2.500"'
assert_not_contains "$out" "abc123"
assert_not_contains "$out" '"query_time":"0.100"'

out=$("$ENTRY" locks --json 2>/dev/null)
assert_contains "$out" '"waiting_trx":"100"'
out=$(FAKE_LOCKS_PS_FAIL=1 "$ENTRY" locks --json 2>/dev/null)
assert_contains "$out" '"waiting_trx":"100"'

out=$("$ENTRY" transactions --json 2>/dev/null)
assert_contains "$out" '"elapsed_sec":"120"'
assert_not_contains "$out" "secret"

out=$("$ENTRY" deadlocks 2>/dev/null)
assert_contains "$out" "LATEST DETECTED DEADLOCK"
assert_contains "$out" "TRANSACTION 420"
out=$("$ENTRY" deadlocks --json 2>/dev/null)
assert_contains "$out" '"found":true'

out=$("$ENTRY" innodb 2>/dev/null)
assert_contains "$out" "history_list_length: 42"
out=$("$ENTRY" innodb --json 2>/dev/null)
assert_contains "$out" '"buffer_pool_hit_rate"'
out=$("$ENTRY" bufferpool --json 2>/dev/null)
assert_contains "$out" '"HIT_RATE":"999"'
out=$(FAKE_NO_BP_STATS=1 "$ENTRY" bufferpool --json 2>/dev/null)
assert_contains "$out" '"Variable_name":"Innodb_buffer_pool_pages_total"'
out=$("$ENTRY" bigtables --json 2>/dev/null)
assert_contains "$out" '"TOTAL_MB":"140.50"'
out=$("$ENTRY" fragmentation --json 2>/dev/null)
assert_contains "$out" '"FREE_MB":"30.25"'

# CASE: 凭证只通过 --defaults-extra-file 传递，不出现在参数里
LOG_TEXT=$(cat "$FAKE_LOG")
assert_contains "$LOG_TEXT" "FIRST:--defaults-extra-file=$CRED"
assert_not_contains "$LOG_TEXT" "fake-secret"
assert_not_contains "$LOG_TEXT" "ARG:--password"
assert_not_contains "$LOG_TEXT" "ARG:-p"

# CASE: backup create/list/verify 与错误清理
BACK1="$WORK/backup1"
out=$("$ENTRY" backup create -o "$BACK1" 2>/dev/null)
assert_eq "$BACK1" "$out" "backup create prints target dir"
assert_true test -f "$BACK1/manifest.json"
assert_true test -f "$BACK1/demo.sql"
assert_file_mode "$BACK1/demo.sql" "600"
assert_file_mode "$BACK1/manifest.json" "600"
manifest=$(cat "$BACK1/manifest.json")
assert_contains "$manifest" '"instance": "demo"'
assert_contains "$manifest" '"databases": "business"'
assert_not_contains "$manifest" "fake-secret"
out=$("$ENTRY" backup verify "$BACK1" 2>/dev/null)
assert_contains "$out" "备份校验通过"
"$ENTRY" backup create >/dev/null 2>&1
out=$("$ENTRY" backup list --json 2>/dev/null)
assert_contains "$out" "mysql-demo-" "backup list shows backups under root"
DL=$(cat "$FAKE_LOG")
assert_contains "$DL" "DFIRST:--defaults-extra-file=$CRED"
assert_contains "$DL" "DARG:--single-transaction"
assert_contains "$DL" "DARG:--set-gtid-purged=OFF"
assert_not_contains "$DL" "fake-secret"

printf '\n-- tamper\n' >>"$BACK1/demo.sql"
rc=0
"$ENTRY" backup verify "$BACK1" >"$WORK/verify.out" 2>/dev/null || rc=$?
assert_eq 5 "$rc" "tampered backup verify returns 5"
assert_contains "$(cat "$WORK/verify.out")" "FAIL"

BAD="$WORK/backup-bad"
rc=0
FAKE_DUMP_FAIL=1 "$ENTRY" backup create -o "$BAD" >/dev/null 2>&1 || rc=$?
assert_ne 0 "$rc" "backup create fails when mysqldump fails"
assert_false test -e "$BAD/demo.sql"

# CASE: restore 预检 / 执行 / 生产确认
BACK2="$WORK/backup2"
"$ENTRY" backup create -o "$BACK2" >/dev/null 2>&1
out=$("$ENTRY" restore "$BACK2" 2>/dev/null)
assert_contains "$out" "dry-run"
assert_contains "$out" "target_instance: demo"
out=$("$ENTRY" restore "$BACK2" --json 2>/dev/null)
assert_contains "$out" '"applied":false'

rc=0
"$ENTRY" restore "$BACK2" -i prod1 --apply >/dev/null 2>&1 || rc=$?
assert_eq 3 "$rc" "production restore needs --confirm-production"
assert_not_contains "$(cat "$FAKE_LOG")" "STDIN:"

out=$("$ENTRY" restore "$BACK2" --apply 2>/dev/null)
assert_contains "$out" "restore applied"
assert_contains "$(cat "$FAKE_LOG")" "STDIN:"

out=$("$ENTRY" restore "$BACK2" -i prod1 --apply --confirm-production prod1 2>/dev/null)
assert_contains "$out" "restore applied"

rc=0
"$ENTRY" restore "$BACK1" --apply >/dev/null 2>&1 || rc=$?
assert_eq 5 "$rc" "restore refuses tampered backup"

# CASE: kill 演练 / 执行 / 不存在
out=$("$ENTRY" kill 9 2>/dev/null)
assert_contains "$out" "dry-run"
assert_contains "$out" "KILL 9"
# 空 DB 字段时 kill 目标信息不能错位
out=$(FAKE_EMPTY_DB=1 "$ENTRY" kill 9 --json 2>/dev/null)
assert_contains "$out" '"db":"","command":"Sleep","time":"12"' "kill preserves empty DB field"
assert_not_contains "$(cat "$FAKE_LOG")" "SQL:KILL 9"
out=$("$ENTRY" kill 9 --query --apply 2>/dev/null)
assert_contains "$out" "KILL QUERY 9"
assert_contains "$(cat "$FAKE_LOG")" "SQL:KILL QUERY 9"
rc=0
FAKE_NO_PROC_ID=999 "$ENTRY" kill 999 >/dev/null 2>&1 || rc=$?
assert_eq 3 "$rc" "kill missing id returns 3"

# CASE: health 在线巡检与角色期望不一致
out=$("$ENTRY" health all --json 2>/dev/null)
assert_contains "$out" '"fail":0'
assert_contains "$out" '"ok"'
rc=0
"$ENTRY" health online -i prod1 --json >"$WORK/health-prod.json" 2>/dev/null || rc=$?
assert_eq 1 "$rc" "health fails on role mismatch"
assert_contains "$(cat "$WORK/health-prod.json")" '"fail":1'

# CASE: users / grants
out=$("$ENTRY" users --json 2>/dev/null)
assert_contains "$out" '"User":"root"'
assert_contains "$out" '"Host":"%"'
assert_not_contains "$out" '"authentication_string"'
out=$("$ENTRY" grants app --json 2>/dev/null)
assert_contains "$out" '"host":"%"'
assert_contains "$out" "GRANT SELECT ON"
out=$("$ENTRY" grants 2>/dev/null)
assert_contains "$out" "GRANT ALL PRIVILEGES"
assert_exit_code 2 "$ENTRY" grants "bad'user"
rc=0
"$ENTRY" grants missing --json >"$WORK/grants-missing.json" 2>/dev/null || rc=$?
assert_eq 3 "$rc" "grants missing user returns SKIP code"
assert_contains "$(cat "$WORK/grants-missing.json")" '"available":false'

# CASE: param set 演练 / 执行 / 持久化 / 注入拒绝
out=$("$ENTRY" param set max_connections 200 --json 2>/dev/null)
assert_contains "$out" '"applied":false'
assert_contains "$out" '"current":"151"'
assert_not_contains "$(cat "$FAKE_LOG")" "SQL:SET GLOBAL max_connections = 200"
out=$("$ENTRY" param set max_connections 200 --apply --json 2>/dev/null)
assert_contains "$out" '"applied":true'
assert_contains "$(cat "$FAKE_LOG")" "SQL:SET GLOBAL max_connections = 200"
out=$("$ENTRY" param set max_connections 300 --persist --apply --json 2>/dev/null)
assert_contains "$out" '"scope":"PERSIST"'
assert_contains "$(cat "$FAKE_LOG")" "SQL:SET PERSIST max_connections = 300"
out=$("$ENTRY" param set sql_mode "STRICT_TRANS_TABLES,NO_ENGINE_SUBSTITUTION" --json 2>/dev/null)
assert_contains "$out" "SET GLOBAL sql_mode"
assert_contains "$out" "STRICT_TRANS_TABLES,NO_ENGINE_SUBSTITUTION"
assert_exit_code 2 "$ENTRY" param set 'max_connections; DROP' 1
assert_exit_code 2 "$ENTRY" param set sql_mode "x' OR '1'='1"

# CASE: backup physical（xtrabackup/mariabackup 探测与封装）
mkdir -p "$WORK/datadir"
export FAKE_DATADIR="$WORK/datadir"
rc=0
MYTB_PHYSICAL_BIN="$WORK/bin/no-such-xb" "$ENTRY" backup physical -o "$WORK/phys-missing" --json >"$WORK/phys-missing.out" 2>/dev/null || rc=$?
assert_eq 3 "$rc" "backup physical without binary returns 3"
assert_contains "$(cat "$WORK/phys-missing.out")" '"available":false'

PHYS1="$WORK/phys1"
out=$(MYTB_PHYSICAL_BIN="$WORK/bin/fake-xtrabackup" "$ENTRY" backup physical -o "$PHYS1" --json 2>/dev/null)
assert_contains "$out" '"type":"physical"'
assert_contains "$out" '"tool":"fake-xtrabackup"'
assert_true test -f "$PHYS1/physical.json"
assert_true test -f "$PHYS1/xtrabackup_checkpoints"
assert_true test -f "$PHYS1/physical-backup.log"
assert_file_mode "$PHYS1/physical.json" "600"
XL=$(cat "$FAKE_LOG")
assert_contains "$XL" "XFIRST:--defaults-extra-file=$CRED"
assert_contains "$XL" "XARG:--backup"
assert_contains "$XL" "XARG:--no-timestamp"
assert_not_contains "$XL" "fake-secret"

mkdir -p "$WORK/phys-nonempty"
printf 'x\n' >"$WORK/phys-nonempty/junk"
rc=0
MYTB_PHYSICAL_BIN="$WORK/bin/fake-xtrabackup" "$ENTRY" backup physical -o "$WORK/phys-nonempty" >/dev/null 2>&1 || rc=$?
assert_eq 3 "$rc" "non-empty physical target dir returns 3"

rc=0
FAKE_DATADIR="$WORK/no-such-datadir" MYTB_PHYSICAL_BIN="$WORK/bin/fake-xtrabackup" "$ENTRY" backup physical -o "$WORK/phys-baddd" >/dev/null 2>&1 || rc=$?
assert_eq 3 "$rc" "inaccessible datadir returns 3"

# CASE: 通用能力 mysql_classify_error / mysql_dsn_parse（错误归类与 DSN 解析）
mytb_helper() {
  bash -c '. "$1/lib/bootstrap.sh" >/dev/null 2>&1 || exit 99; shift; "$@"' _ "$TEST_ROOT" "$@"
}
assert_eq "auth" "$(mytb_helper mysql_classify_error "ERROR 1045 (28000): Access denied for user 'a'@'b' (using password: YES)")" "Access denied maps to auth"
assert_eq "database" "$(mytb_helper mysql_classify_error "ERROR 1049 (42000): Unknown database 'foo'")" "Unknown database maps to database"
assert_eq "network" "$(mytb_helper mysql_classify_error "ERROR 2002 (HY000): Can't connect to local MySQL server through socket")" "Can't connect maps to network"
assert_eq "network" "$(mytb_helper mysql_classify_error "ERROR 2005 (HY000): Unknown MySQL server host 'db'")" "Unknown server host maps to network"
assert_eq "timeout" "$(mytb_helper mysql_classify_error "ERROR 2013 (HY000): Lost connection to MySQL server during query (timed out)")" "timed out wins over network text"
assert_eq "other" "$(mytb_helper mysql_classify_error "ERROR 1064 (42000): You have an error in your SQL syntax")" "unknown error maps to other"

assert_eq "$(printf 'iam\tsecret\tmysql\t3306\tiam')" "$(mytb_helper mysql_dsn_parse 'iam:secret@tcp(mysql:3306)/iam?parseTime=true')" "plain DSN"
assert_eq "$(printf 'jianmu\t\t2001:db8::1\t3306\tjianmu')" "$(mytb_helper mysql_dsn_parse 'jianmu:@tcp([2001:db8::1]:3306)/jianmu')" "IPv6 DSN with empty password"
assert_eq "$(printf 'u\tp@ss:w\t127.0.0.1\t3306\tdb')" "$(mytb_helper mysql_dsn_parse 'u:p@ss:w@tcp(127.0.0.1:3306)/db')" "password may contain : and @"
assert_exit_code 1 mytb_helper mysql_dsn_parse 'postgres://u:p@db/x'
assert_exit_code 1 mytb_helper mysql_dsn_parse 'u@tcp(host:3306)/db'
assert_exit_code 1 mytb_helper mysql_dsn_parse 'u:p@tcp(host)/db'
assert_exit_code 1 mytb_helper mysql_dsn_parse 'u:p@tcp(host:70000)/db'
assert_exit_code 1 mytb_helper mysql_dsn_parse 'u:p@tcp(host:0)/db'
assert_exit_code 1 mytb_helper mysql_dsn_parse 'u:p@tcp(host:3306)/bad-name'
assert_exit_code 1 mytb_helper mysql_dsn_parse 'u:p@unix(/tmp/mysql.sock)/db'

# CASE: MariaDB 客户端与 dump 自动探测（构造只含 mariadb/mariadb-dump 的 PATH）
AUTO="$WORK/bin/mariadb-only"
mkdir -p "$AUTO"
for b in bash sh env sed awk grep tr cut head tail cat wc sort id uname date \
  mktemp rm mkdir chmod cp mv readlink dirname basename find perl; do
  p=$(command -v "$b" 2>/dev/null) || continue
  [ -n "$p" ] && ln -sf "$p" "$AUTO/$b"
done
cp "$WORK/bin/fake-mysql" "$AUTO/mariadb"
cp "$WORK/bin/fake-mysqldump" "$AUTO/mariadb-dump"
chmod +x "$AUTO/mariadb" "$AUTO/mariadb-dump"
: >"$FAKE_LOG"
assert_exit_code 0 env -u MYTB_CLIENT -u MYTB_DUMP_BIN PATH="$AUTO" "$ENTRY" ping
assert_contains "$(cat "$FAKE_LOG")" "SQL:SELECT 1" "ping auto-detects mariadb client"
ABACK="$WORK/backup-mariadb"
out=$(env -u MYTB_CLIENT -u MYTB_DUMP_BIN PATH="$AUTO" "$ENTRY" backup create -o "$ABACK" 2>/dev/null)
assert_eq "$ABACK" "$out" "mariadb backup create prints target dir"
assert_true test -f "$ABACK/demo.sql"
assert_contains "$(cat "$FAKE_LOG")" "DFIRST:--defaults-extra-file=$CRED" "backup auto-detects mariadb-dump"

# CASE: 备份选项探测 mysql_dump_opt_supported（MariaDB dump 不认识的 MySQL 8 选项要跳过）
cat >"$WORK/bin/fake-mariadb-dump" <<'FAKE_MDUMP'
#!/usr/bin/env bash
set -u
log="${FAKE_LOG:-/dev/null}"
printf 'DFIRST:%s\n' "${1:-}" >>"$log"
for a in "$@"; do printf 'DARG:%s\n' "$a" >>"$log"; done
case " $* " in
  *" --help "*)
    printf '%s\n' '--no-tablespaces'
    exit 0
    ;;
esac
printf -- '-- MariaDB dump\n'
FAKE_MDUMP
chmod +x "$WORK/bin/fake-mariadb-dump"
: >"$FAKE_LOG"
BACK_MDB="$WORK/backup-mariadb-opts"
MYTB_DUMP_BIN="$WORK/bin/fake-mariadb-dump" "$ENTRY" backup create -o "$BACK_MDB" >/dev/null 2>&1
MDB_LOG=$(cat "$FAKE_LOG")
assert_contains "$MDB_LOG" "DARG:--no-tablespaces" "支持的选项照常追加"
assert_not_contains "$MDB_LOG" "DARG:--set-gtid-purged=OFF" "不支持的 set-gtid-purged 不能盲加"
assert_not_contains "$MDB_LOG" "DARG:--column-statistics=0" "不支持的 column-statistics 不能盲加"
assert_true test -f "$BACK_MDB/demo.sql"

# CASE: audit 安全审计
rc=0
"$ENTRY" audit --json >"$WORK/audit.json" 2>/dev/null || rc=$?
assert_eq 1 "$rc" "audit returns 1 when anonymous account exists"
out=$(cat "$WORK/audit.json")
assert_contains "$out" '"fail":1'
assert_contains "$out" '"warn":2'
assert_contains "$out" "MySQL 安全审计"

rc=0
FAKE_AUDIT_CLEAN=1 "$ENTRY" audit --json >"$WORK/audit-clean.json" 2>/dev/null || rc=$?
assert_eq 0 "$rc" "clean audit returns 0"
out=$(cat "$WORK/audit-clean.json")
assert_contains "$out" '"fail":0'
assert_contains "$out" '"warn":0'

# CASE: collect 现场采集包
COL1="$WORK/collect1"
rc=0
out=$("$ENTRY" collect -o "$COL1" --json 2>/dev/null) || rc=$?
assert_eq 0 "$rc" "collect succeeds"
assert_contains "$out" "\"archive\":\"$COL1.tar.gz\""
assert_true test -f "$COL1/manifest.json"
assert_true test -f "$COL1/status.json"
assert_true test -f "$COL1/health.json"
assert_true test -f "$COL1/collect.log"
assert_true test -f "$COL1.tar.gz"
assert_file_mode "$COL1.tar.gz" "600"
sha=$(shasum -a 256 "$COL1.tar.gz" | awk '{print $1}')
assert_contains "$out" "\"sha256\":\"$sha\""
manifest=$(cat "$COL1/manifest.json")
assert_contains "$manifest" '"instance": "demo"'
assert_contains "$manifest" '"status": "complete"'
assert_not_contains "$manifest" "$CRED"
assert_not_contains "$manifest" "fake-secret"
tar_list=$(tar -tzf "$COL1.tar.gz" 2>/dev/null)
assert_contains "$tar_list" "collect1/status.json"
assert_contains "$tar_list" "collect1/manifest.json"
assert_exit_code 3 "$ENTRY" collect -i no-such-instance
mkdir -p "$WORK/collect-nonempty"
printf 'x\n' >"$WORK/collect-nonempty/junk"
rc=0
"$ENTRY" collect -o "$WORK/collect-nonempty" >/dev/null 2>&1 || rc=$?
assert_eq 3 "$rc" "collect refuses non-empty target directory"

