#!/usr/bin/env bash
#
# bufferpool 子命令：InnoDB buffer pool 统计（优先视图，回退状态变量）。

cmd_bufferpool() {
  local __inst="" __json=0 __out="" __rc=0
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?
  __out=$(mysql_query_try table "SELECT POOL_ID, POOL_SIZE, FREE_BUFFERS, DATABASE_PAGES, MODIFIED_DATABASE_PAGES, HIT_RATE, NUMBER_PAGES_READ, NUMBER_PAGES_WRITTEN, NUMBER_PAGES_GET FROM information_schema.INNODB_BUFFER_POOL_STATS") || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    __rc=0
    __out=$(mysql_query_try table "SHOW GLOBAL STATUS LIKE 'Innodb_buffer_pool%'") || __rc=$?
  fi
  if [ "$__rc" -ne 0 ]; then
    log_warn "SKIP: 无法读取 buffer pool 统计"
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

mytb_cmd bufferpool "InnoDB buffer pool 统计" "bufferpool [-i INSTANCE] [--json]" \
  --group "性能与空间" --risk low
