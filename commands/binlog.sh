#!/usr/bin/env bash
#
# binlog 子命令：list | status | events FILE。

cmd_binlog() {
  local __inst="" __json=0 __limit=100 __from="" __act="" __out="" __rc=0 __enabled=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opt __limit --limit 1
  cli_opt __from --from 1
  cli_opts "$@" || return $?
  app_conf_load || return $?
  __act=${SK_OPTS_LEFT[0]:-list}
  mysql_instance_load "$__inst" || return $?
  if [ -n "$__limit" ] && ! mysql_is_number "$__limit"; then
    log_error "limit 必须是数字: $__limit"
    return "$SK_USAGE"
  fi
  if [ -n "$__from" ] && ! mysql_is_number "$__from"; then
    log_error "from 必须是数字: $__from"
    return "$SK_USAGE"
  fi

  __enabled=$(mysql_query_try rows "SELECT @@log_bin" 2>/dev/null) || __enabled=""
  case "$__act" in
    list | status) ;;
    events)
      local __file="${SK_OPTS_LEFT[1]:-}"
      if [ -z "$__file" ]; then log_error "用法: mysqltoolbox binlog events FILE [--from N] [--limit N]"; return "$SK_USAGE"; fi
      case "$__file" in *[!A-Za-z0-9._-]*) log_error "binlog 文件名非法: $__file"; return "$SK_USAGE" ;; esac
      ;;
    *) mysql_suggest_action "$__act" list status events; return "$SK_USAGE" ;;
  esac

  if [ "$__enabled" = "0" ]; then
    if [ "$__json" = "1" ]; then printf '{"enabled":false,"rows":[]}\n'; else printf 'binlog: disabled\n'; fi
    return 0
  fi

  case "$__act" in
    list)
      __out=$(mysql_query_try table "SHOW BINARY LOGS") || __rc=$?
      if [ "$__rc" -ne 0 ]; then __out=$(mysql_query_try table "SHOW MASTER LOGS") || __rc=$?; fi
      ;;
    status)
      __rc=0
      __out=$(mysql_query_try table "SHOW BINARY LOG STATUS") || __rc=$?
      if [ "$__rc" -ne 0 ]; then __rc=0; __out=$(mysql_query_try table "SHOW MASTER STATUS") || __rc=$?; fi
      ;;
    events)
      local __sql="SHOW BINLOG EVENTS IN '${SK_OPTS_LEFT[1]}'"
      [ -n "$__from" ] && __sql="$__sql FROM $__from"
      if [ -n "$__limit" ] && [ "$__limit" -gt 0 ]; then __sql="$__sql LIMIT $__limit"; fi
      __out=$(mysql_query_try table "$__sql") || __rc=$?
      ;;
  esac
  if [ "$__rc" -ne 0 ]; then
    log_warn "SKIP: 无法读取 binlog 信息（权限不足或版本不支持）"
    if [ "$__json" = "1" ]; then printf '{"enabled":true,"available":false,"rows":[]}\n'; fi
    return "$SK_PRECOND"
  fi
  if [ "$__json" = "1" ]; then
    printf '%s\n' "$__out" | mysql_tsv_to_json
  else
    if [ -z "$__out" ] && [ "$__act" = "status" ]; then printf 'binlog: enabled (no status rows)\n'; else printf '%s\n' "$__out"; fi
  fi
  return 0
}

mytb_cmd binlog "binlog 查询（list/status/events）" "binlog [list|status|events FILE] [-i INSTANCE] [--from N] [--limit N] [--json]" \
  --group "巡检与诊断" --risk low
