#!/usr/bin/env bash
#
# processlist 子命令：连接/线程列表（SQL 文本默认脱敏截断）。

cmd_processlist() {
  local __inst="" __json=0 __full=0 __limit=50 __out="" __sql=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opt __full --full
  cli_opt __limit --limit 1
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?
  if ! mysql_is_number "$__limit" || [ "$__limit" -le 0 ]; then
    log_error "limit 必须是正整数: $__limit"
    return "$SK_USAGE"
  fi
  __sql="SELECT ID, IFNULL(USER,'') AS USER, IFNULL(HOST,'') AS HOST, IFNULL(DB,'') AS DB, IFNULL(COMMAND,'') AS COMMAND, TIME, IFNULL(STATE,'') AS STATE, IFNULL(INFO,'') AS INFO FROM information_schema.PROCESSLIST ORDER BY TIME DESC LIMIT $__limit"
  __out=$(mysql_query_rows "$__sql") || return $?
  local __max=80 __json_rows="" __first=1
  [ "$__full" = "1" ] && __max=500
  if [ "$__json" != "1" ]; then
    printf 'ID\tUSER\tHOST\tDB\tCOMMAND\tTIME\tSTATE\tINFO\n'
  fi
  local __id="" __user="" __host="" __db="" __cmd="" __time="" __state="" __info="" __masked=""
  while IFS=$'\037' read -r __id __user __host __db __cmd __time __state __info; do
    [ -n "$__id" ] || continue
    __masked=$(printf '%s' "$__info" | mysql_mask_sql "$__max")
    if [ "$__json" = "1" ]; then
      if [ "$__first" = "1" ]; then __first=0; else __json_rows="$__json_rows,"; fi
      __json_rows="$__json_rows{\"id\":\"$(mysql_json_escape "$__id")\",\"user\":\"$(mysql_json_escape "$__user")\",\"host\":\"$(mysql_json_escape "$__host")\",\"db\":\"$(mysql_json_escape "$__db")\",\"command\":\"$(mysql_json_escape "$__cmd")\",\"time\":\"$(mysql_json_escape "$__time")\",\"state\":\"$(mysql_json_escape "$__state")\",\"info\":\"$(mysql_json_escape "$__masked")\"}"
    else
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$__id" "$__user" "$__host" "$__db" "$__cmd" "$__time" "$__state" "$__masked"
    fi
  done < <(printf '%s\n' "$__out" | tr $'\t' $'\037')
  if [ "$__json" = "1" ]; then
    printf '[%s]\n' "$__json_rows"
  fi
  return 0
}

mytb_cmd processlist "查看连接/线程列表（SQL 默认脱敏）" "processlist [-i INSTANCE] [--full] [--limit N] [--json]" \
  --group "巡检与诊断" --risk low
