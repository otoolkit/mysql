#!/usr/bin/env bash
#
# deadlocks 子命令：解析 SHOW ENGINE INNODB STATUS 的 LATEST DETECTED DEADLOCK。

cmd_deadlocks() {
  local __inst="" __json=0 __raw="" __excerpt="" __rc=0
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?
  __raw=$(mysql_query_try raw "SHOW ENGINE INNODB STATUS") || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    log_warn "SKIP: 无法读取 InnoDB 状态（需要 PROCESS 权限）"
    if [ "$__json" = "1" ]; then printf '{"available":false,"found":false,"excerpt":""}\n'; fi
    return "$SK_PRECOND"
  fi
  __excerpt=$(printf '%s\n' "$__raw" | awk '
    /LATEST DETECTED DEADLOCK/ { on = 1 }
    on {
      if ($0 == "TRANSACTIONS" || $0 == "FILE I/O") { exit }
      lines++
      if (lines <= 80) print
    }
  ')
  if [ -n "$__excerpt" ]; then
    if [ "$__json" = "1" ]; then
      printf '{"available":true,"found":true,"excerpt":"%s"}\n' "$(printf '%s' "$__excerpt" | mysql_json_escape)"
    else
      printf '%s\n' "$__excerpt"
    fi
  else
    if [ "$__json" = "1" ]; then printf '{"available":true,"found":false,"excerpt":""}\n'; else printf 'no deadlock detected\n'; fi
  fi
  return 0
}

mytb_cmd deadlocks "查看最近一次死锁信息" "deadlocks [-i INSTANCE] [--json]" \
  --group "巡检与诊断" --risk low
