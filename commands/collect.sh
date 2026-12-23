#!/usr/bin/env bash
#
# collect 子命令：现场采集脱敏诊断包（目录 + manifest + tar.gz + sha256）。

_collect_capture() {
  local __fn=${1:-} __file=${2:-} __inst=${3:-} __log=${4:-} __rc=0
  shift 4
  "$__fn" -i "$__inst" "$@" >"$__file" 2>>"$__log" || __rc=$?
  if [ ! -s "$__file" ]; then
    printf '{"available":false,"rc":%s}\n' "$__rc" >"$__file"
  fi
  chmod 600 "$__file" 2>/dev/null || true
  return 0
}

cmd_collect() {
  local __inst="" __json=0 __out_dir="" __root="" __target="" __archive="" __parent="" __base=""
  local __log="" __files=0 __sha="" __created="" __ver="" __manifest=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opt __out_dir --output -o 1
  cli_opts "$@" || return $?
  app_conf_load || return $?
  if [ -z "$__inst" ]; then
    __inst=$(mysql_instance_current 2>/dev/null) || {
      log_error "未指定实例（用 -i NAME 或先 mysqltoolbox instance use NAME）"
      return "$SK_PRECOND"
    }
  fi
  mysql_instance_load "$__inst" || return $?
  mysql_probe_server || return $?

  if [ -n "$__out_dir" ]; then
    __target=${__out_dir%/}
    if [ -z "$__target" ]; then log_error "输出目录非法: $__out_dir"; return "$SK_USAGE"; fi
    if [ -e "$__target" ] && [ ! -d "$__target" ]; then log_error "输出路径不是目录: $__target"; return "$SK_USAGE"; fi
    if [ -d "$__target" ] && [ -n "$(ls -A "$__target" 2>/dev/null)" ]; then
      log_error "输出目录必须为空: $__target"
      return "$SK_PRECOND"
    fi
    __archive="$__target.tar.gz"
    if [ -e "$__archive" ]; then
      log_error "归档文件已存在: $__archive"
      return "$SK_PRECOND"
    fi
    fs_ensure_dir "$__target" 700 || return "$SK_ERR"
  else
    mysql_collect_root __root
    fs_ensure_dir "$__root" 700 || return "$SK_ERR"
    __target="$__root/mysql-$(mysql_safe_name "$__inst")-$(mysql_ts)"
    if [ -e "$__target" ]; then __target="$__target-$$"; fi
    fs_ensure_dir "$__target" 700 || return "$SK_ERR"
    __archive="$__target.tar.gz"
  fi

  __log="$__target/collect.log"
  : >"$__log"
  chmod 600 "$__log" 2>/dev/null || true

  _collect_capture cmd_status "$__target/status.json" "$__inst" "$__log" --json
  _collect_capture cmd_health "$__target/health.json" "$__inst" "$__log" all --json
  _collect_capture cmd_replication "$__target/replication.json" "$__inst" "$__log" --json
  _collect_capture cmd_gtid "$__target/gtid.json" "$__inst" "$__log" --json
  _collect_capture cmd_binlog "$__target/binlog.json" "$__inst" "$__log" list --json
  _collect_capture cmd_processlist "$__target/processlist.json" "$__inst" "$__log" --limit 200 --json
  _collect_capture cmd_digest "$__target/digest.json" "$__inst" "$__log" --limit 50 --json
  _collect_capture cmd_slowlog "$__target/slowlog.json" "$__inst" "$__log" table --limit 50 --json
  _collect_capture cmd_locks "$__target/locks.json" "$__inst" "$__log" --json
  _collect_capture cmd_transactions "$__target/transactions.json" "$__inst" "$__log" --limit 100 --json
  _collect_capture cmd_deadlocks "$__target/deadlocks.json" "$__inst" "$__log" --json
  _collect_capture cmd_innodb "$__target/innodb.json" "$__inst" "$__log" --json
  _collect_capture cmd_bufferpool "$__target/bufferpool.json" "$__inst" "$__log" --json
  _collect_capture cmd_bigtables "$__target/bigtables.json" "$__inst" "$__log" --limit 50 --json
  _collect_capture cmd_fragmentation "$__target/fragmentation.json" "$__inst" "$__log" --limit 50 --json
  _collect_capture cmd_users "$__target/users.json" "$__inst" "$__log" --json
  _collect_capture cmd_backup "$__target/backup.json" "$__inst" "$__log" list --json

  __files=$(find "$__target" -maxdepth 1 -type f -name '*.json' | mysql_count_lines)
  __created=$(date '+%Y-%m-%dT%H:%M:%S%z')
  __ver=$(tr -d '[:space:]' <"${MYTB_ROOT:-$APP_ROOT}/VERSION" 2>/dev/null || printf 'dev')
  __base=$(basename "$__target")
  __parent=$(dirname "$__target")
  __manifest=$(printf '{\n  "toolbox": "mysqltoolbox",\n  "toolbox_version": "%s",\n  "format": 1,\n  "created_at": "%s",\n  "instance": "%s",\n  "engine": "%s",\n  "env": "%s",\n  "flavor": "%s",\n  "server_version": "%s",\n  "host": "%s",\n  "port": "%s",\n  "database": "%s",\n  "expected_role": "%s",\n  "files": %s,\n  "archive": "%s",\n  "status": "complete"\n}\n' \
    "$(mysql_json_escape "$__ver")" "$__created" "$(mysql_json_escape "$MYTB_I_NAME")" \
    "$(mysql_json_escape "$MYTB_I_ENGINE")" "$(mysql_json_escape "$MYTB_I_ENV")" \
    "$(mysql_json_escape "${MYTB_SRV_FLAVOR:-}")" "$(mysql_json_escape "${MYTB_SRV_VERSION:-}")" \
    "$(mysql_json_escape "$MYTB_I_HOST")" "$(mysql_json_escape "$MYTB_I_PORT")" \
    "$(mysql_json_escape "$MYTB_I_DATABASE")" "$(mysql_json_escape "$MYTB_I_ROLE")" \
    "$__files" "$(mysql_json_escape "${__base}.tar.gz")")
  fs_atomic_write "$__target/manifest.json" "$__manifest" 600 || return "$SK_ERR"

  local __f=""
  for __f in "$__target"/*; do
    [ -f "$__f" ] && chmod 600 "$__f" 2>/dev/null || true
  done

  if ! tar -czf "$__archive" -C "$__parent" "$__base" 2>/dev/null; then
    log_error "打包失败: $__archive"
    return "$SK_ERR"
  fi
  chmod 600 "$__archive" 2>/dev/null || true
  __sha=$(mysql_sha256_file "$__archive" 2>/dev/null || true)
  __files=$(find "$__target" -maxdepth 1 -type f | mysql_count_lines)

  log_ok "现场采集完成: $__archive"
  if [ "$__json" = "1" ]; then
    printf '{"instance":"%s","dir":"%s","archive":"%s","sha256":"%s","files":%s}\n' \
      "$(mysql_json_escape "$MYTB_I_NAME")" "$(mysql_json_escape "$__target")" \
      "$(mysql_json_escape "$__archive")" "$(mysql_json_escape "$__sha")" "$__files"
  else
    printf 'bundle: %s\n' "$__target"
    printf 'archive: %s\n' "$__archive"
    printf 'files: %s\n' "$__files"
    [ -n "$__sha" ] && printf 'sha256: %s\n' "$__sha"
  fi
  return 0
}

mytb_cmd collect "现场采集脱敏诊断包（目录 + tar.gz + manifest + sha256）" "collect [-i INSTANCE] [-o DIR] [--json]" \
  --group "收集与工具" --risk low
