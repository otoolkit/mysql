#!/usr/bin/env bash
#
# schema 子命令：库表结构（列定义或 SHOW CREATE TABLE）。

cmd_schema() {
  local __inst="" __json=0 __create=0 __db="" __table="" __sql="" __out=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opt __create --create
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?
  __db=${SK_OPTS_LEFT[0]:-${MYTB_I_DATABASE:-}}
  __table=${SK_OPTS_LEFT[1]:-}
  if [ -z "$__db" ]; then
    log_error "用法: mysqltoolbox schema DB [TABLE] [-i INSTANCE] [--create] [--json]"
    return "$SK_USAGE"
  fi
  mysql_ident_ok "$__db" || { log_error "库名非法: $__db"; return "$SK_USAGE"; }
  if [ -n "$__table" ]; then
    mysql_ident_ok "$__table" || { log_error "表名非法: $__table"; return "$SK_USAGE"; }
  fi

  if [ -n "$__table" ] && [ "$__create" = "1" ]; then
    local __q=""
    __q=$(mysql_bt "$__db")
    __q="$__q.$(mysql_bt "$__table")"
    __out=$(mysql_query_raw "SHOW CREATE TABLE $__q") || return $?
    # 输出含表名与 DDL 两列，取 DDL 列
    __out=$(printf '%s\n' "$__out" | awk -F '\t' '{print $2}')
    if [ "$__json" = "1" ]; then
      printf '{"database":"%s","table":"%s","create":"%s"}\n' \
        "$(mysql_json_escape "$__db")" "$(mysql_json_escape "$__table")" "$(mysql_json_escape "$__out")"
    else
      printf '%s\n' "$__out"
    fi
    return 0
  fi

  if [ -z "$__table" ]; then
    __sql="SELECT TABLE_NAME, IFNULL(ENGINE,'') AS ENGINE, TABLE_ROWS AS APPROX_ROWS, TABLE_COMMENT FROM information_schema.TABLES WHERE TABLE_SCHEMA='$__db' ORDER BY TABLE_NAME"
  else
    __sql="SELECT COLUMN_NAME, COLUMN_TYPE, IS_NULLABLE, COLUMN_KEY, IFNULL(COLUMN_DEFAULT,'') AS COLUMN_DEFAULT, EXTRA, REPLACE(REPLACE(IFNULL(COLUMN_COMMENT,''),'\t',' '),'\n',' ') AS COLUMN_COMMENT FROM information_schema.COLUMNS WHERE TABLE_SCHEMA='$__db' AND TABLE_NAME='$__table' ORDER BY ORDINAL_POSITION"
  fi
  __out=$(mysql_query_table "$__sql") || return $?
  if [ "$__json" = "1" ]; then
    printf '%s\n' "$__out" | mysql_tsv_to_json
  else
    printf '%s\n' "$__out"
  fi
  return 0
}

mytb_cmd schema "查看库表结构（列定义 / SHOW CREATE TABLE）" "schema DB [TABLE] [-i INSTANCE] [--create] [--json]" \
  --group "巡检与诊断" --risk low
