#!/usr/bin/env bash
#
# variables 子命令：查看全局变量（可按 LIKE 模式过滤）。

cmd_variables() {
  local __inst="" __json=0 __limit=0 __pat="" __sql="" __out="" __file="" __content=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opt __limit --limit 1
  cli_opts "$@" || return $?
  app_conf_load || return $?
  __pat=${SK_OPTS_LEFT[0]:-}
  if [ -n "$__pat" ] && ! mysql_like_ok "$__pat"; then
    log_error "LIKE 模式非法（仅允许字母数字 _ % . -）: $__pat"
    return "$SK_USAGE"
  fi
  if [ -n "$__limit" ]; then
    mysql_is_number "$__limit" || { log_error "limit 必须是数字: $__limit"; return "$SK_USAGE"; }
  fi
  mysql_instance_load "$__inst" || return $?
  if [ -n "$__pat" ]; then
    __sql="SHOW GLOBAL VARIABLES LIKE '$__pat'"
  else
    __sql="SHOW GLOBAL VARIABLES"
  fi
  __content=$(mysql_query_table "$__sql") || return $?
  if [ "$__limit" -gt 0 ]; then
    __out=$(printf '%s\n' "$__content" | awk -v n="$__limit" 'NR <= n + 1')
  else
    __out="$__content"
  fi
  if [ "$__json" = "1" ]; then
    printf '%s\n' "$__out" | mysql_tsv_to_json
  else
    printf '%s\n' "$__out"
  fi
  return 0
}

mytb_cmd variables "查看全局变量（可按 LIKE 过滤）" "variables [PATTERN] [-i INSTANCE] [--limit N] [--json]" \
  --group "巡检与诊断" --risk low
