#!/usr/bin/env bash
#
# digest 子命令：performance_schema 语句摘要 Top N。

cmd_digest() {
  local __inst="" __json=0 __limit=20 __ps="" __out="" __rc=0 __sql=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opt __limit --limit 1
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?
  if ! mysql_is_number "$__limit" || [ "$__limit" -le 0 ]; then
    log_error "limit 必须是正整数: $__limit"
    return "$SK_USAGE"
  fi
  __ps=$(mysql_query_try rows "SELECT @@performance_schema" 2>/dev/null) || __ps=""
  if [ "$__ps" != "1" ]; then
    log_warn "SKIP: performance_schema 未启用"
    if [ "$__json" = "1" ]; then printf '{"enabled":false,"rows":[]}\n'; fi
    return "$SK_PRECOND"
  fi
  __sql="SELECT REPLACE(REPLACE(LEFT(IFNULL(DIGEST_TEXT,''),500),'\t',' '),'\n',' ') AS DIGEST_TEXT, IFNULL(SCHEMA_NAME,'') AS SCHEMA_NAME, COUNT_STAR, ROUND(AVG_TIMER_WAIT/1000000000,2) AS AVG_MS, ROUND(SUM_TIMER_WAIT/1000000000,2) AS TOTAL_MS, SUM_ROWS_EXAMINED, SUM_ROWS_SENT, SUM_CREATED_TMP_TABLES, SUM_NO_INDEX_USED, SUM_ERRORS FROM performance_schema.events_statements_summary_by_digest WHERE DIGEST_TEXT IS NOT NULL ORDER BY SUM_TIMER_WAIT DESC LIMIT $__limit"
  __out=$(mysql_query_try table "$__sql") || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    log_warn "SKIP: 无法读取 performance_schema 摘要表（权限不足或版本不支持）"
    if [ "$__json" = "1" ]; then printf '{"enabled":true,"available":false,"rows":[]}\n'; fi
    return "$SK_PRECOND"
  fi
  if [ "$__json" = "1" ]; then
    printf '%s\n' "$__out" | mysql_tsv_to_json
  else
    printf '%s\n' "$__out"
  fi
  return 0
}

mytb_cmd digest "慢 SQL 摘要（performance_schema digest Top N）" "digest [-i INSTANCE] [--limit N] [--json]" \
  --group "性能与空间" --risk low
