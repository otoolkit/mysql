#!/usr/bin/env bash
#
# grants 子命令：查看账号权限（SHOW GRANTS FOR 'user'@'host'）。

_account_part_ok() {
  case "${1:-}" in
    '' | *"'"* | *'\'* | *[[:cntrl:]]*) return 1 ;;
  esac
  return 0
}

cmd_grants() {
  local __inst="" __json=0 __user="" __host="" __arg="" __out="" __rc=0 __sql=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?

  if [ "${#SK_OPTS_LEFT[@]}" -ge 1 ]; then
    __arg=${SK_OPTS_LEFT[0]}
    case "$__arg" in
      *@*)
        __user=${__arg%@*}
        __host=${__arg##*@}
        ;;
      *)
        __user="$__arg"
        __host=${SK_OPTS_LEFT[1]:-%}
        ;;
    esac
  fi

  if [ -z "$__user" ]; then
    __sql="SHOW GRANTS"
  else
    _account_part_ok "$__user" || { log_error "用户名非法: $__user"; return "$SK_USAGE"; }
    _account_part_ok "$__host" || { log_error "主机名非法: $__host"; return "$SK_USAGE"; }
    __sql="SHOW GRANTS FOR '$__user'@'$__host'"
  fi
  __out=$(mysql_query_try rows "$__sql") || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    log_warn "SKIP: 无法读取权限（账号不存在或权限不足）"
    if [ "$__json" = "1" ]; then printf '{"available":false,"grants":[]}\n'; fi
    return "$SK_PRECOND"
  fi

  if [ "$__json" = "1" ]; then
    local __line="" __grants="" __first=1
    while IFS= read -r __line; do
      [ -n "$__line" ] || continue
      if [ "$__first" = "1" ]; then __first=0; else __grants="$__grants,"; fi
      __grants="$__grants\"$(mysql_json_escape "$__line")\""
    done <<EOF
$__out
EOF
    printf '{"available":true,"user":"%s","host":"%s","grants":[%s]}\n' \
      "$(mysql_json_escape "$__user")" "$(mysql_json_escape "$__host")" "$__grants"
  else
    if [ -n "$__user" ]; then printf 'grants for %s@%s:\n' "$__user" "$__host"; fi
    printf '%s\n' "$__out"
  fi
  return 0
}

mytb_cmd grants "查看账号权限（SHOW GRANTS）" "grants [USER [HOST]] [-i INSTANCE] [--json]" \
  --group "安全审计" --risk low
