#!/usr/bin/env bash
#
# users 子命令：列出 mysql.user 账号（不读取任何口令哈希字段）。

cmd_users() {
  local __inst="" __json=0 __out="" __rc=0
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?

  __rc=0
  __out=$(mysql_query_try table "SELECT User, Host, plugin, account_locked FROM mysql.user ORDER BY User, Host") || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    __rc=0
    __out=$(mysql_query_try table "SELECT User, Host, plugin FROM mysql.user ORDER BY User, Host") || __rc=$?
  fi
  if [ "$__rc" -ne 0 ]; then
    __rc=0
    __out=$(mysql_query_try table "SELECT User, Host FROM mysql.user ORDER BY User, Host") || __rc=$?
  fi
  if [ "$__rc" -ne 0 ]; then
    log_warn "SKIP: 无法读取 mysql.user（权限不足或视图不存在）"
    if [ "$__json" = "1" ]; then printf '{"available":false,"rows":[]}\n'; fi
    return "$SK_PRECOND"
  fi
  if [ "$__json" = "1" ]; then
    printf '%s\n' "$__out" | mysql_tsv_to_json
  else
    printf '%s\n' "$__out"
  fi
  return 0
}

mytb_cmd users "列出数据库账号（不读取口令哈希）" "users [-i INSTANCE] [--json]" \
  --group "安全审计" --risk low
