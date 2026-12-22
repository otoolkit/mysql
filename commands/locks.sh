#!/usr/bin/env bash
#
# locks 子命令：当前锁等待关系（优先 performance_schema，回退 5.7/MariaDB 视图）。

cmd_locks() {
  local __inst="" __json=0 __out="" __rc=0 __sql=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?

  __sql="SELECT w.REQUESTING_ENGINE_TRANSACTION_ID AS waiting_trx, w.BLOCKING_ENGINE_TRANSACTION_ID AS blocking_trx, IFNULL(rt.PROCESSLIST_ID,0) AS waiting_id, IFNULL(bt.PROCESSLIST_ID,0) AS blocking_id, IFNULL(tl.OBJECT_SCHEMA,'') AS db_name, IFNULL(tl.OBJECT_NAME,'') AS table_name, IFNULL(tl.INDEX_NAME,'') AS index_name, IFNULL(tl.LOCK_MODE,'') AS waiting_lock_mode, IFNULL(bl.LOCK_MODE,'') AS blocking_lock_mode, IFNULL(tl.LOCK_TYPE,'') AS lock_type, IFNULL(tl.LOCK_STATUS,'') AS lock_status FROM performance_schema.data_lock_waits w JOIN performance_schema.data_locks tl ON tl.ENGINE_LOCK_ID = w.REQUESTING_ENGINE_LOCK_ID JOIN performance_schema.data_locks bl ON bl.ENGINE_LOCK_ID = w.BLOCKING_ENGINE_LOCK_ID LEFT JOIN performance_schema.threads rt ON rt.THREAD_ID = w.REQUESTING_THREAD_ID LEFT JOIN performance_schema.threads bt ON bt.THREAD_ID = w.BLOCKING_THREAD_ID LIMIT 200"
  __out=$(mysql_query_try table "$__sql") || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    __rc=0
    __sql="SELECT w.requesting_trx_id AS waiting_trx, w.blocking_trx_id AS blocking_trx, IFNULL(r.trx_mysql_thread_id,0) AS waiting_id, IFNULL(b.trx_mysql_thread_id,0) AS blocking_id, '' AS db_name, '' AS table_name, '' AS index_name, '' AS waiting_lock_mode, '' AS blocking_lock_mode, '' AS lock_type, '' AS lock_status FROM information_schema.INNODB_LOCK_WAITS w JOIN information_schema.INNODB_TRX r ON r.trx_id = w.requesting_trx_id JOIN information_schema.INNODB_TRX b ON b.trx_id = w.blocking_trx_id LIMIT 200"
    __out=$(mysql_query_try table "$__sql") || __rc=$?
  fi
  if [ "$__rc" -ne 0 ]; then
    log_warn "SKIP: 无法读取锁等待信息（performance_schema 未启用、权限不足或版本不支持）"
    if [ "$__json" = "1" ]; then printf '{"available":false,"rows":[]}\n'; fi
    return "$SK_PRECOND"
  fi
  if [ "$__json" = "1" ]; then
    printf '%s\n' "$__out" | mysql_tsv_to_json
  else
    printf '%s\n' "$__out"
  fi
  return 0
}

mytb_cmd locks "查看锁等待（阻塞/被阻塞事务）" "locks [-i INSTANCE] [--json]" \
  --group "巡检与诊断" --risk low
