#!/usr/bin/env bash
#
# kill 子命令：终止连接/查询（默认演练；--apply + 二次确认才执行）。

cmd_kill() {
  local __inst="" __apply=0 __query=0 __json=0 __id="" __out="" __sql=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __apply --apply
  cli_opt __query --query
  cli_opt __json --json
  cli_opts "$@" || return $?
  app_conf_load || return $?
  __id=${SK_OPTS_LEFT[0]:-}
  if [ -z "$__id" ] || ! mysql_is_number "$__id" || [ "$__id" -le 0 ]; then
    log_error "用法: mysqltoolbox kill ID [-i INSTANCE] [--query] [--apply]"
    return "$SK_USAGE"
  fi
  mysql_instance_load "$__inst" || return $?
  __sql="SELECT ID, IFNULL(USER,'') AS USER, IFNULL(HOST,'') AS HOST, IFNULL(DB,'') AS DB, IFNULL(COMMAND,'') AS COMMAND, TIME, IFNULL(STATE,'') AS STATE, IFNULL(INFO,'') AS INFO FROM information_schema.PROCESSLIST WHERE ID = $__id"
  __out=$(mysql_query_rows "$__sql") || return $?
  if [ -z "$__out" ]; then
    log_error "连接不存在: $__id"
    return "$SK_PRECOND"
  fi
  local __pid="" __user="" __host="" __db="" __cmd="" __time="" __state="" __info="" __masked=""
  IFS=$'\037' read -r __pid __user __host __db __cmd __time __state __info < <(printf '%s\n' "$__out" | tr $'\t' $'\037')
  __masked=$(printf '%s' "$__info" | mysql_mask_sql 120)
  local __mode="KILL" __mode_l="kill"
  [ "$__query" = "1" ] && { __mode="KILL QUERY"; __mode_l="kill_query"; }

  if [ "$__apply" != "1" ]; then
    if [ "$__json" = "1" ]; then
      printf '{"applied":false,"id":%s,"mode":"%s","target":{"user":"%s","host":"%s","db":"%s","command":"%s","time":"%s","state":"%s","info":"%s"}}\n' \
        "$__pid" "$__mode_l" "$(mysql_json_escape "$__user")" "$(mysql_json_escape "$__host")" \
        "$(mysql_json_escape "$__db")" "$(mysql_json_escape "$__cmd")" "$(mysql_json_escape "$__time")" \
        "$(mysql_json_escape "$__state")" "$(mysql_json_escape "$__masked")"
    else
      printf 'mode: dry-run\n'
      printf 'target: id=%s user=%s host=%s db=%s command=%s time=%s state=%s\n' "$__pid" "$__user" "$__host" "$__db" "$__cmd" "$__time" "$__state"
      printf 'query: %s\n' "$__masked"
      printf 'would: %s %s（加 --apply 执行）\n' "$__mode" "$__pid"
    fi
    return 0
  fi

  mysql_confirm_danger "kill $__pid" || return 1
  mysql_query_rows "$__mode $__pid" >/dev/null || return $?
  log_ok "已执行: $__mode $__pid"
  if [ "$__json" = "1" ]; then
    printf '{"applied":true,"id":%s,"mode":"%s"}\n' "$__pid" "$__mode_l"
  else
    printf 'applied: %s %s\n' "$__mode" "$__pid"
  fi
  return 0
}

mytb_cmd kill "终止连接/查询（默认演练；--apply 执行）" "kill ID [-i INSTANCE] [--query] [--apply] [--json]" \
  --group "巡检与诊断" --risk high
