#!/usr/bin/env bash
#
# status 子命令：实例基础状态（版本、角色、只读、连接/查询计数）。

cmd_status() {
  local __inst="" __json=0 __ro="" __sro="" __host="" __role="" __name="" __val=""
  local __uptime="" __conn="" __run="" __quest="" __slow="" __abort=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?
  mysql_probe_server || return $?
  __ro=$(mysql_scalar "SELECT @@read_only") || return $?
  __sro=$(mysql_query_try rows "SELECT @@super_read_only" 2>/dev/null | awk 'NR==1{print; exit}') || __sro=""
  __host=$(mysql_query_try rows "SELECT @@hostname" 2>/dev/null | awk 'NR==1{print; exit}') || __host=""
  case "$__ro" in 1) __role="replica" ;; *) __role="primary" ;; esac

  local __st=""
  __st=$(mysql_query_try rows "SHOW GLOBAL STATUS WHERE Variable_name IN ('Uptime','Threads_connected','Threads_running','Questions','Slow_queries','Aborted_connects')" 2>/dev/null) || __st=""
  if [ -n "$__st" ]; then
    while IFS=$'\037' read -r __name __val; do
      case "$__name" in
        Uptime) __uptime="$__val" ;;
        Threads_connected) __conn="$__val" ;;
        Threads_running) __run="$__val" ;;
        Questions) __quest="$__val" ;;
        Slow_queries) __slow="$__val" ;;
        Aborted_connects) __abort="$__val" ;;
      esac
    done < <(printf '%s\n' "$__st" | tr $'\t' $'\037')
  fi

  if [ "$__json" = "1" ]; then
    local __ro_b=false __sro_b=false
    [ "$__ro" = "1" ] && __ro_b=true
    [ "$__sro" = "1" ] && __sro_b=true
    printf '{"instance":"%s","engine":"%s","flavor":"%s","version":"%s","role":"%s","read_only":%s,"super_read_only":%s,"hostname":"%s","uptime":%s,"threads_connected":%s,"threads_running":%s,"questions":%s,"slow_queries":%s,"aborted_connects":%s}\n' \
      "$(mysql_json_escape "$MYTB_I_NAME")" "$(mysql_json_escape "$MYTB_I_ENGINE")" \
      "$(mysql_json_escape "$MYTB_SRV_FLAVOR")" "$(mysql_json_escape "$MYTB_SRV_VERSION")" \
      "$__role" "$__ro_b" "$__sro_b" "$(mysql_json_escape "$__host")" \
      "${__uptime:-0}" "${__conn:-0}" "${__run:-0}" "${__quest:-0}" "${__slow:-0}" "${__abort:-0}"
  else
    printf 'instance: %s\n' "$MYTB_I_NAME"
    printf 'engine: %s (%s)\n' "$MYTB_SRV_FLAVOR" "$MYTB_SRV_VERSION"
    printf 'role: %s (read_only=%s, super_read_only=%s)\n' "$__role" "${__ro:-?}" "${__sro:-?}"
    printf 'hostname: %s\n' "${__host:-?}"
    printf 'uptime: %s\n' "${__uptime:-?}"
    printf 'threads_connected: %s\n' "${__conn:-?}"
    printf 'threads_running: %s\n' "${__run:-?}"
    printf 'questions: %s\n' "${__quest:-?}"
    printf 'slow_queries: %s\n' "${__slow:-?}"
    printf 'aborted_connects: %s\n' "${__abort:-?}"
  fi
  return 0
}

mytb_cmd status "实例基础状态（只读）" "status [-i INSTANCE] [--json]" \
  --group "巡检与诊断" --risk low
