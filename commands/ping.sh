#!/usr/bin/env bash
#
# ping 子命令：探测实例连通性/可用性。

cmd_ping() {
  local __inst=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opts "$@" || return $?
  app_conf_load || return $?
  [ -n "$__inst" ] || __inst=$(mysql_instance_current 2>/dev/null || true)
  if [ -z "$__inst" ]; then log_error "未指定实例（用 -i NAME 或先 mysqltoolbox instance use NAME）"; return "$SK_PRECOND"; fi
  mysql_ping_instance "$__inst"
}

mytb_cmd ping "探测实例连通性/可用性" "ping [-i INSTANCE]" \
  --group "巡检与诊断" --risk low
