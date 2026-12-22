#!/usr/bin/env bash
#
# fragmentation 子命令：表碎片/空洞空间（DATA_FREE）。

cmd_fragmentation() {
  local __inst="" __json=0 __limit=20 __min_mb=1 __db="" __sql="" __min_bytes=0
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opt __limit --limit 1
  cli_opt __min_mb --min-free-mb 1
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?
  __db=${SK_OPTS_LEFT[0]:-}
  if [ -n "$__db" ]; then
    mysql_ident_ok "$__db" || { log_error "库名非法: $__db"; return "$SK_USAGE"; }
  fi
  if ! mysql_is_number "$__limit" || [ "$__limit" -le 0 ]; then
    log_error "limit 必须是正整数: $__limit"
    return "$SK_USAGE"
  fi
  if ! mysql_is_number "$__min_mb"; then
    log_error "min-free-mb 必须是非负整数: $__min_mb"
    return "$SK_USAGE"
  fi
  __min_bytes=$((__min_mb * 1048576))
  __sql="SELECT TABLE_SCHEMA, TABLE_NAME, ROUND(DATA_LENGTH/1048576,2) AS DATA_MB, ROUND(DATA_FREE/1048576,2) AS FREE_MB, ROUND(100*DATA_FREE/NULLIF(DATA_LENGTH,0),1) AS FREE_PCT FROM information_schema.TABLES WHERE TABLE_TYPE='BASE TABLE' AND DATA_FREE >= $__min_bytes"
  if [ -n "$__db" ]; then
    __sql="$__sql AND TABLE_SCHEMA='$__db'"
  else
    __sql="$__sql AND TABLE_SCHEMA NOT IN ('mysql','information_schema','performance_schema','sys')"
  fi
  __sql="$__sql ORDER BY DATA_FREE DESC LIMIT $__limit"
  __out=$(mysql_query_table "$__sql") || return $?
  log_info "DATA_FREE 为统计近似值，建议在低峰期评估 OPTIMIZE/重建表"
  if [ "$__json" = "1" ]; then printf '%s\n' "$__out" | mysql_tsv_to_json; else printf '%s\n' "$__out"; fi
  return 0
}

mytb_cmd fragmentation "查看表碎片/空洞空间（近似值）" "fragmentation [DB] [-i INSTANCE] [--min-free-mb N] [--limit N] [--json]" \
  --group "性能与空间" --risk low
