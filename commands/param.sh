#!/usr/bin/env bash
#
# param 子命令：修改全局变量（默认演练；--apply + 二次确认才执行；--persist 持久化）。

_param_name_ok() {
  case "${1:-}" in '' | *[!A-Za-z0-9_.]*) return 1 ;; esac
  return 0
}

_param_value_sql() {
  # stdout: 可直接放进 SET 语句的右侧字面量
  local __v=${1:-} __upper=""
  case "$__v" in
    '' | *"'"* | *'\'* | *";"* | *[[:cntrl:]]*) return 1 ;;
  esac
  __upper=$(printf '%s' "$__v" | tr '[:lower:]' '[:upper:]')
  case "$__upper" in
    ON | OFF | TRUE | FALSE) printf '%s' "$__upper" ;;
    *)
      case "$__v" in
        *[!0-9]*) printf "'%s'" "$__v" ;;
        *) printf '%s' "$__v" ;;
      esac
      ;;
  esac
  return 0
}

cmd_param() {
  local __inst="" __json=0 __persist=0 __apply=0 __act="" __name="" __value=""
  local __current="" __lit="" __scope="GLOBAL" __stmt="" __rc=0
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opt __persist --persist
  cli_opt __apply --apply
  cli_opts "$@" || return $?
  app_conf_load || return $?
  __act=${SK_OPTS_LEFT[0]:-}
  case "$__act" in
    set) ;;
    *)
      if [ -z "$__act" ]; then log_error "用法: mysqltoolbox param set NAME VALUE [-i INSTANCE] [--persist] [--apply]"; else mysql_suggest_action "$__act" set; fi
      return "$SK_USAGE"
      ;;
  esac
  __name=${SK_OPTS_LEFT[1]:-}
  __value=${SK_OPTS_LEFT[2]:-}
  if [ -z "$__name" ] || [ -z "$__value" ]; then
    log_error "用法: mysqltoolbox param set NAME VALUE [-i INSTANCE] [--persist] [--apply]"
    return "$SK_USAGE"
  fi
  _param_name_ok "$__name" || { log_error "变量名非法（仅允许字母数字 _ .）: $__name"; return "$SK_USAGE"; }
  __lit=$(_param_value_sql "$__value") || { log_error "变量值包含不允许的字符（引号、反斜杠、分号或控制字符）"; return "$SK_USAGE"; }

  mysql_instance_load "$__inst" || return $?
  mysql_probe_server || return $?
  local __out=""
  __out=$(mysql_query_try rows "SHOW GLOBAL VARIABLES WHERE Variable_name = '$__name'") || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    log_error "无法读取变量当前值: $__name"
    return "$SK_ERR"
  fi
  __current=$(printf '%s\n' "$__out" | awk -F '\t' 'NR==1 {print $2; exit}')
  if [ -z "$__out" ]; then
    log_error "未知全局变量: $__name"
    return "$SK_PRECOND"
  fi

  if [ "$__persist" = "1" ]; then
    if [ "${MYTB_SRV_FLAVOR:-}" = "mariadb" ]; then
      __scope="PERSISTENT"
      __stmt="SET PERSISTENT $__name = $__lit"
    else
      if ! mysql_version_ge 8 0 0; then
        log_error "SET PERSIST 需要 MySQL 8.0+（当前 ${MYTB_SRV_VERSION}）"
        return "$SK_PRECOND"
      fi
      __scope="PERSIST"
      __stmt="SET PERSIST $__name = $__lit"
    fi
  else
    __scope="GLOBAL"
    __stmt="SET GLOBAL $__name = $__lit"
  fi

  if [ "$__apply" != "1" ]; then
    if [ "$__json" = "1" ]; then
      printf '{"applied":false,"instance":"%s","variable":"%s","current":"%s","target":"%s","scope":"%s","statement":"%s"}\n' \
        "$(mysql_json_escape "$MYTB_I_NAME")" "$(mysql_json_escape "$__name")" \
        "$(mysql_json_escape "$__current")" "$(mysql_json_escape "$__value")" \
        "$__scope" "$(mysql_json_escape "$__stmt")"
    else
      printf 'mode: dry-run\n'
      printf 'instance: %s\n' "$MYTB_I_NAME"
      printf 'variable: %s\n' "$__name"
      printf 'current: %s\n' "$__current"
      printf 'target: %s\n' "$__value"
      printf 'statement: %s（加 --apply 执行）\n' "$__stmt"
    fi
    return 0
  fi

  mysql_confirm_danger "set $__name" || return 1
  mysql_query_rows "$__stmt" >/dev/null || return $?
  local __after="" __aout=""
  __aout=$(mysql_query_try rows "SHOW GLOBAL VARIABLES WHERE Variable_name = '$__name'" 2>/dev/null) || __aout=""
  __after=$(printf '%s\n' "$__aout" | awk -F '\t' 'NR==1 {print $2; exit}')
  log_ok "已执行: $__stmt"
  if [ "$__json" = "1" ]; then
    printf '{"applied":true,"instance":"%s","variable":"%s","current":"%s","previous":"%s","new_value":"%s","scope":"%s","statement":"%s"}\n' \
      "$(mysql_json_escape "$MYTB_I_NAME")" "$(mysql_json_escape "$__name")" \
      "$(mysql_json_escape "$__after")" "$(mysql_json_escape "$__current")" \
      "$(mysql_json_escape "$__after")" "$__scope" "$(mysql_json_escape "$__stmt")"
  else
    printf 'applied: %s\n' "$__stmt"
    [ -n "$__after" ] && printf 'new_value: %s\n' "$__after"
  fi
  return 0
}

mytb_cmd param "修改全局变量（默认演练；--apply 执行，--persist 持久化）" "param set NAME VALUE [-i INSTANCE] [--persist] [--apply] [--json]" \
  --group "实例管理" --risk high
