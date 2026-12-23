#!/usr/bin/env bash
#
# instance 子命令：实例配置管理（KEY=VALUE；不 source）。

cmd_instance() {
  local __act=""
  cli_opt_init
  cli_opt __inst_env --env 1
  cli_opt __inst_host --host 1
  cli_opt __inst_port --port 1
  cli_opt __inst_user --user 1
  cli_opt __inst_database --database 1
  cli_opt __inst_credential_file --credential-file 1
  cli_opt __inst_tls_mode --tls-mode 1
  cli_opt __inst_expected_role --role 1
  cli_opt __inst_deployment --deployment 1
  cli_opt __inst_tags --tags 1
  cli_opt __inst_yes --yes -y
  cli_opt __inst_force --force -f
  cli_opts "$@" || return $?
  __act=${SK_OPTS_LEFT[0]:-list}
  case "$__act" in
    list) _mytb_inst_list ;;
    path) mysql_instance_dir ;;
    show) _mytb_inst_show "${SK_OPTS_LEFT[1]:-}" ;;
    add) _mytb_inst_add "${SK_OPTS_LEFT[1]:-}" ;;
    use) _mytb_inst_use "${SK_OPTS_LEFT[1]:-}" ;;
    current) _mytb_inst_current ;;
    remove) _mytb_inst_remove "${SK_OPTS_LEFT[1]:-}" ;;
    validate) _mytb_inst_validate "${SK_OPTS_LEFT[1]:-}" ;;
    *)
      mysql_suggest_action "$__act" list path show add use current remove validate
      return "$SK_USAGE"
      ;;
  esac
  return $?
}

_mytb_inst_list() {
  local __d="" __c="" __f="" __n=""
  __d=$(mysql_instance_dir) || return $?
  __c=$(mysql_instance_current 2>/dev/null || true)
  printf '%-20s %s\n' NAME STATUS
  if [ -d "$__d" ]; then
    for __f in "$__d"/*.conf; do
      [ -e "$__f" ] || continue
      __n=$(basename "$__f" .conf)
      if [ "$__n" = "$__c" ]; then printf '%-20s %s\n' "$__n" "current"; else printf '%-20s %s\n' "$__n" ""; fi
    done
  fi
  return 0
}

_mytb_inst_show() {
  local __n=${1:-} __f=""
  [ -n "$__n" ] || { log_error "用法: mysqltoolbox instance show NAME"; return "$SK_USAGE"; }
  __f=$(mysql_instance_file "$__n") || { log_error "实例名非法: $__n"; return "$SK_USAGE"; }
  [ -r "$__f" ] || { log_error "实例不存在: $__n"; return "$SK_PRECOND"; }
  cat "$__f"
  return 0
}

_mytb_inst_add() {
  local __name=${1:-} __dir="" __file="" __content=""
  [ -n "$__name" ] || { log_error "用法: mysqltoolbox instance add NAME [选项]"; return "$SK_USAGE"; }
  mysql_instance_valid_name "$__name" || { log_error "实例名非法: $__name"; return "$SK_USAGE"; }
  __dir=$(mysql_instance_dir) || return $?
  __file=$(mysql_instance_file "$__name") || { log_error "实例名非法: $__name"; return "$SK_USAGE"; }
  if [ -e "$__file" ] && [ "${__inst_force:-}" != "1" ]; then log_error "实例已存在: ${__name}（加 --force 覆盖）"; return "$SK_PRECOND"; fi
  local __v_engine="mysql"
  local __v_env="${__inst_env:-}"
  local __v_host="${__inst_host:-127.0.0.1}"
  local __v_port="${__inst_port:-3306}"
  local __v_user="${__inst_user:-}"
  local __v_database="${__inst_database:-}"
  local __v_credential_file="${__inst_credential_file:-}"
  local __v_tls_mode="${__inst_tls_mode:-}"
  local __v_expected_role="${__inst_expected_role:-}"
  local __v_deployment="${__inst_deployment:-systemd}"
  local __v_tags="${__inst_tags:-}"
  if [ -n "$__v_engine" ]; then mysql_validated validate_single_line "$__v_engine" || return $?; fi
  if [ -n "$__v_env" ]; then mysql_validated validate_single_line "$__v_env" || return $?; fi
  if [ -n "$__v_host" ]; then mysql_validated validate_single_line "$__v_host" || return $?; fi
  if [ -n "$__v_port" ]; then mysql_validated validate_single_line "$__v_port" || return $?; fi
  if [ -n "$__v_user" ]; then mysql_validated validate_single_line "$__v_user" || return $?; fi
  if [ -n "$__v_database" ]; then mysql_validated validate_single_line "$__v_database" || return $?; fi
  if [ -n "$__v_credential_file" ]; then mysql_validated validate_single_line "$__v_credential_file" || return $?; fi
  if [ -n "$__v_tls_mode" ]; then mysql_validated validate_single_line "$__v_tls_mode" || return $?; fi
  if [ -n "$__v_expected_role" ]; then mysql_validated validate_single_line "$__v_expected_role" || return $?; fi
  if [ -n "$__v_deployment" ]; then mysql_validated validate_single_line "$__v_deployment" || return $?; fi
  if [ -n "$__v_tags" ]; then mysql_validated validate_single_line "$__v_tags" || return $?; fi
  mysql_validated validate_port "$__v_port" || return $?
  fs_ensure_dir "$__dir" 700 || return "$SK_ERR"
  __content=$(printf 'MYTB_ENGINE=%s\nMYTB_ENV=%s\nMYTB_HOST=%s\nMYTB_PORT=%s\nMYTB_USER=%s\nMYTB_DATABASE=%s\nMYTB_CREDENTIAL_FILE=%s\nMYTB_TLS_MODE=%s\nMYTB_EXPECTED_ROLE=%s\nMYTB_DEPLOYMENT=%s\nMYTB_TAGS=%s\n' "$__v_engine" "$__v_env" "$__v_host" "$__v_port" "$__v_user" "$__v_database" "$__v_credential_file" "$__v_tls_mode" "$__v_expected_role" "$__v_deployment" "$__v_tags")
  fs_atomic_write "$__file" "$__content" 600 || return "$SK_ERR"
  log_ok "已保存实例配置: $__name"
  printf '%s\n' "$__file"
  return 0
}

_mytb_inst_use() {
  local __n=${1:-} __f="" __d=""
  [ -n "$__n" ] || { log_error "用法: mysqltoolbox instance use NAME"; return "$SK_USAGE"; }
  __f=$(mysql_instance_file "$__n") || { log_error "实例名非法: $__n"; return "$SK_USAGE"; }
  [ -r "$__f" ] || { log_error "实例不存在: $__n"; return "$SK_PRECOND"; }
  __d=$(mysql_instance_dir) || return $?
  fs_atomic_write "$__d/.current" "$__n" 644 || return "$SK_ERR"
  log_ok "已切换当前实例: $__n"
  return 0
}

_mytb_inst_current() {
  local __n=""
  __n=$(mysql_instance_current) || { log_error "未设置当前实例（mysqltoolbox instance use NAME）"; return "$SK_PRECOND"; }
  printf '%s\n' "$__n"
  return 0
}

_mytb_inst_remove() {
  local __n=${1:-} __f="" __d="" __c=""
  [ -n "$__n" ] || { log_error "用法: mysqltoolbox instance remove NAME --yes"; return "$SK_USAGE"; }
  [ "${__inst_yes:-}" = "1" ] || { log_error "危险操作需显式 --yes: instance remove $__n"; return "$SK_PRECOND"; }
  __f=$(mysql_instance_file "$__n") || { log_error "实例名非法: $__n"; return "$SK_USAGE"; }
  [ -r "$__f" ] || { log_error "实例不存在: $__n"; return "$SK_PRECOND"; }
  __d=$(mysql_instance_dir) || return $?
  rm -f "$__f"
  __c=$(mysql_instance_current 2>/dev/null || true)
  if [ "$__c" = "$__n" ]; then rm -f "$__d/.current"; fi
  log_ok "已删除实例配置: $__n"
  return 0
}

_mytb_inst_validate() {
  local __name=${1:-} __file="" __fail=0 __val=""
  [ -n "$__name" ] || __name=$(mysql_instance_current 2>/dev/null || true)
  [ -n "$__name" ] || { log_error "未指定实例（instance validate NAME 或先 instance use NAME）"; return "$SK_PRECOND"; }
  __file=$(mysql_instance_file "$__name") || { log_error "实例名非法: $__name"; return "$SK_USAGE"; }
  [ -r "$__file" ] || { log_error "实例不存在: $__name"; return "$SK_PRECOND"; }
  __val=$(mysql_profile_get "$__file" MYTB_HOST "")
  if [ -n "$__val" ]; then printf '[ OK ] HOST 已配置\n'; else printf '[FAIL] 缺少必填项 HOST\n'; __fail=$((__fail + 1)); fi
  __val=$(mysql_profile_get "$__file" MYTB_PORT "")
  if [ -n "$__val" ]; then printf '[ OK ] PORT 已配置\n'; else printf '[FAIL] 缺少必填项 PORT\n'; __fail=$((__fail + 1)); fi
  __val=$(mysql_profile_get "$__file" MYTB_PORT "")
  if [ -n "$__val" ]; then mysql_validated validate_port "$__val" || __fail=$((__fail + 1)); fi
  if [ "$__fail" -gt 0 ]; then return "$SK_ERR"; fi
  log_ok "实例配置有效: $__name"
  return 0
}

mytb_cmd instance "实例配置管理（list/show/add/use/current/remove/validate）" \
  "instance [list|path|show NAME|add NAME|use NAME|current|remove NAME --yes|validate [NAME]]" \
  --group "实例管理" --risk low
