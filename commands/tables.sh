#!/usr/bin/env bash
#
# tables 子命令：列出库中的表（近似行数、数据/索引大小）。

cmd_tables() {
  local __inst="" __json=0 __limit=50 __pattern="" __db="" __sql="" __out=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opt __limit --limit 1
  cli_opt __pattern --pattern -p 1
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?
  __db=${SK_OPTS_LEFT[0]:-${MYTB_I_DATABASE:-}}
  if [ -z "$__db" ]; then
    log_error "用法: mysqltoolbox tables DB [-i INSTANCE] [--pattern P] [--limit N] [--json]"
    return "$SK_USAGE"
  fi
  mysql_ident_ok "$__db" || { log_error "库名非法: $__db"; return "$SK_USAGE"; }
  if ! mysql_is_number "$__limit" || [ "$__limit" -le 0 ]; then
    log_error "limit 必须是正整数: $__limit"
    return "$SK_USAGE"
  fi
  __sql="SELECT TABLE_SCHEMA, TABLE_NAME, IFNULL(ENGINE,'') AS ENGINE, TABLE_ROWS AS APPROX_ROWS, ROUND((DATA_LENGTH+INDEX_LENGTH)/1048576,2) AS TOTAL_MB, REPLACE(REPLACE(IFNULL(TABLE_COMMENT,''),'\t',' '),'\n',' ') AS TABLE_COMMENT FROM information_schema.TABLES WHERE TABLE_SCHEMA='$__db'"
  if [ -n "$__pattern" ]; then
    mysql_like_ok "$__pattern" || { log_error "LIKE 模式非法: $__pattern"; return "$SK_USAGE"; }
    __sql="$__sql AND TABLE_NAME LIKE '$__pattern'"
  fi
  __sql="$__sql ORDER BY (DATA_LENGTH+INDEX_LENGTH) DESC LIMIT $__limit"
  __out=$(mysql_query_table "$__sql") || return $?
  log_info "TABLE_ROWS 与大小来自 information_schema 统计，为近似值"
  if [ "$__json" = "1" ]; then
    printf '%s\n' "$__out" | mysql_tsv_to_json
  else
    printf '%s\n' "$__out"
  fi
  return 0
}

mytb_cmd tables "列出库中的表（近似行数与大小）" "tables DB [-i INSTANCE] [--pattern P] [--limit N] [--json]" \
  --group "巡检与诊断" --risk low
