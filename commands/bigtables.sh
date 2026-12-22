#!/usr/bin/env bash
#
# bigtables 子命令：按总大小排序列出大表（系统库除外）。

cmd_bigtables() {
  local __inst="" __json=0 __limit=20 __db="" __sql=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opt __limit --limit 1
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
  __sql="SELECT TABLE_SCHEMA, TABLE_NAME, IFNULL(ENGINE,'') AS ENGINE, TABLE_ROWS AS APPROX_ROWS, ROUND(DATA_LENGTH/1048576,2) AS DATA_MB, ROUND(INDEX_LENGTH/1048576,2) AS INDEX_MB, ROUND((DATA_LENGTH+INDEX_LENGTH)/1048576,2) AS TOTAL_MB FROM information_schema.TABLES WHERE TABLE_TYPE='BASE TABLE'"
  if [ -n "$__db" ]; then
    __sql="$__sql AND TABLE_SCHEMA='$__db'"
  else
    __sql="$__sql AND TABLE_SCHEMA NOT IN ('mysql','information_schema','performance_schema','sys')"
  fi
  __sql="$__sql ORDER BY (DATA_LENGTH+INDEX_LENGTH) DESC LIMIT $__limit"
  __out=$(mysql_query_table "$__sql") || return $?
  log_info "大小与行数来自 information_schema 统计，为近似值"
  if [ "$__json" = "1" ]; then printf '%s\n' "$__out" | mysql_tsv_to_json; else printf '%s\n' "$__out"; fi
  return 0
}

mytb_cmd bigtables "按大小列出大表（近似值）" "bigtables [DB] [-i INSTANCE] [--limit N] [--json]" \
  --group "性能与空间" --risk low
