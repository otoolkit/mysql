#!/usr/bin/env bash
#
# restore 子命令：恢复预检/演练；--apply 才执行导入（生产实例需 --confirm-production NAME）。

cmd_restore() {
  local __inst="" __apply=0 __json=0 __confirm_prod="" __dir="" __manifest="" __rc=0
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __apply --apply
  cli_opt __json --json
  cli_opt __confirm_prod --confirm-production 1
  cli_opts "$@" || return $?
  app_conf_load || return $?
  if [ "${#SK_OPTS_LEFT[@]}" -gt 0 ]; then __dir=${SK_OPTS_LEFT[0]}; else __dir=${SK_OPTS_LEFT[1]:-}; fi
  if [ -z "$__dir" ]; then
    log_error "用法: mysqltoolbox restore DIR [-i INSTANCE] [--apply]"
    return "$SK_USAGE"
  fi
  __manifest="$__dir/manifest.json"
  if [ ! -r "$__manifest" ]; then
    log_error "缺少备份清单: $__manifest"
    return "$SK_VERIFY"
  fi

  # 校验备份完整性（复用 backup verify 的检查，不打印到 stdout）
  local __verify_out=""
  __verify_out=$(_backup_verify "$__dir" 1 2>/dev/null) || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    log_error "备份校验失败，拒绝恢复: $__dir"
    if [ "$__json" = "1" ]; then printf '%s\n' "$__verify_out"; fi
    return "$SK_VERIFY"
  fi

  mysql_instance_load "$__inst" || return $?
  mysql_probe_server || return $?

  local __file="" __bytes="" __dbs="" __src_inst="" __env="" __sqlfile=""
  __file=$(mysql_manifest_get "$__manifest" file)
  __bytes=$(mysql_manifest_get "$__manifest" bytes)
  __dbs=$(mysql_manifest_get "$__manifest" databases)
  __src_inst=$(mysql_manifest_get "$__manifest" instance)
  __sqlfile="$__dir/$__file"
  __env="${MYTB_I_ENV:-}"
  local __prod=0
  case "$(printf '%s' "$__env" | tr '[:upper:]' '[:lower:]')" in
    production | prod | online) __prod=1 ;;
  esac

  if [ "$__apply" != "1" ]; then
    if [ "$__json" = "1" ]; then
      printf '{"applied":false,"verified":true,"backup":"%s","file":"%s","bytes":%s,"source_instance":"%s","target_instance":"%s","target_env":"%s","databases":"%s"}\n' \
        "$(mysql_json_escape "$__dir")" "$(mysql_json_escape "$__file")" "${__bytes:-0}" \
        "$(mysql_json_escape "$__src_inst")" "$(mysql_json_escape "$MYTB_I_NAME")" \
        "$(mysql_json_escape "$__env")" "$(mysql_json_escape "$__dbs")"
    else
      printf 'restore plan (dry-run):\n'
      printf '  backup: %s\n' "$__dir"
      printf '  file: %s (%s bytes)\n' "$__file" "${__bytes:-?}"
      printf '  checksum: OK\n'
      printf '  source_instance: %s\n' "${__src_inst:-?}"
      printf '  target_instance: %s (%s:%s, env=%s)\n' "$MYTB_I_NAME" "$MYTB_I_HOST" "$MYTB_I_PORT" "${__env:-unknown}"
      printf '  databases: %s\n' "${__dbs:-?}"
      printf '  mode: dry-run（未执行导入；加 --apply 执行）\n'
    fi
    return 0
  fi

  if [ "$__prod" = "1" ] && [ "$__confirm_prod" != "$MYTB_I_NAME" ]; then
    log_error "目标为生产实例 ${MYTB_I_NAME}，需显式 --confirm-production $MYTB_I_NAME 才能执行恢复"
    return "$SK_PRECOND"
  fi
  mysql_confirm_danger "restore $MYTB_I_NAME" || return 1

  local __bin=""
  __bin=$(mysql_client_bin)
  os_has_cmd "$__bin" || { log_error "缺少客户端: $__bin"; return "$SK_PRECOND"; }
  mysql_client_args_build || return $?
  _mysql_args_push "--default-character-set=utf8mb4"
  local __errf="" __timeout=0 __line=""
  __errf=$(mktemp "${TMPDIR:-/tmp}/mytb-restore.XXXXXX" 2>/dev/null) || __errf="/dev/null"
  __timeout=$(mysql_conf MYTB_RESTORE_TIMEOUT "0")
  mysql_is_number "$__timeout" || __timeout=0
  __rc=0
  if [ "$__timeout" -gt 0 ]; then
    run_timeout "$__timeout" "$__bin" "${MYTB_CLIENT_ARGS[@]}" <"$__sqlfile" 2>"$__errf" || __rc=$?
  else
    "$__bin" "${MYTB_CLIENT_ARGS[@]}" <"$__sqlfile" 2>"$__errf" || __rc=$?
  fi
  if [ "$__rc" -ne 0 ]; then
    if [ -s "$__errf" ]; then
      while IFS= read -r __line; do [ -n "$__line" ] && log_error "mysql: $__line"; done <"$__errf"
    fi
    log_error "恢复失败（目标实例 ${MYTB_I_NAME}，rc=${__rc}）"
    [ "$__errf" != "/dev/null" ] && rm -f "$__errf"
    if [ "$__rc" -eq 124 ]; then return "$SK_NET"; fi
    return "$SK_ERR"
  fi
  [ "$__errf" != "/dev/null" ] && rm -f "$__errf"
  log_ok "恢复完成: $__dir -> $MYTB_I_NAME"
  if [ "$__json" = "1" ]; then
    printf '{"applied":true,"verified":true,"backup":"%s","target_instance":"%s","databases":"%s"}\n' \
      "$(mysql_json_escape "$__dir")" "$(mysql_json_escape "$MYTB_I_NAME")" "$(mysql_json_escape "$__dbs")"
  else
    printf 'restore applied: %s -> %s\n' "$__dir" "$MYTB_I_NAME"
  fi
  return 0
}

mytb_cmd restore "恢复备份（默认演练；--apply 才导入）" "restore DIR [-i INSTANCE] [--apply] [--confirm-production NAME] [--json]" \
  --group "备份与恢复" --risk high
