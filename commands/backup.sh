#!/usr/bin/env bash
#
# backup 子命令：逻辑备份（mysqldump + manifest + sha256）、列表与校验。

_backup_now() { date '+%Y-%m-%dT%H:%M:%S%z'; }

_backup_push() {
  local __a=""
  for __a in "$@"; do MYTB_BACKUP_ARGS[${#MYTB_BACKUP_ARGS[@]}]="$__a"; done
  return 0
}

_backup_manifest_json() {
  local __f=${1:-} __inst="" __created="" __file="" __bytes="" __sha="" __dbs="" __ver="" __flavor=""
  __inst=$(mysql_manifest_get "$__f" instance)
  __created=$(mysql_manifest_get "$__f" created_at)
  __file=$(mysql_manifest_get "$__f" file)
  __bytes=$(mysql_manifest_get "$__f" bytes)
  __sha=$(mysql_manifest_get "$__f" sha256)
  __dbs=$(mysql_manifest_get "$__f" databases)
  __ver=$(mysql_manifest_get "$__f" server_version)
  __flavor=$(mysql_manifest_get "$__f" flavor)
  printf '{"instance":"%s","created_at":"%s","file":"%s","bytes":%s,"sha256":"%s","databases":"%s","server_version":"%s","flavor":"%s"}' \
    "$(mysql_json_escape "$__inst")" "$(mysql_json_escape "$__created")" "$(mysql_json_escape "$__file")" \
    "${__bytes:-0}" "$(mysql_json_escape "$__sha")" "$(mysql_json_escape "$__dbs")" \
    "$(mysql_json_escape "$__ver")" "$(mysql_json_escape "$__flavor")"
}

_backup_create() {
  local __inst="" __out_dir="" __dbs="" __all=0 __no_routines=0 __no_triggers=0 __no_events=0 __json=0
  __inst=$1; __out_dir=$2; __dbs=$3; __all=$4; __no_routines=$5; __no_triggers=$6; __no_events=$7; __json=$8

  mysql_instance_load "$__inst" || return $?
  mysql_probe_server || return $?
  local __dump="" __target="" __root="" __sqlfile="" __errf="" __rc=0
  __dump=$(mysql_dump_bin)
  os_has_cmd "$__dump" || { log_error "缺少备份工具: $__dump"; return "$SK_PRECOND"; }

  if [ -n "$__out_dir" ]; then
    [ -e "$__out_dir" ] && [ ! -d "$__out_dir" ] && { log_error "输出路径不是目录: $__out_dir"; return "$SK_USAGE"; }
    fs_ensure_dir "$__out_dir" 700 || return "$SK_ERR"
    __target="$__out_dir"
    if [ -e "$__target/manifest.json" ]; then
      log_error "目标目录已存在备份清单: ${__target}（请换目录）"
      return "$SK_PRECOND"
    fi
  else
    mysql_backup_root __root
    __target="$__root/mysql-$(mysql_safe_name "$MYTB_I_NAME")-$(mysql_ts)"
    fs_ensure_dir "$__target" 700 || return "$SK_ERR"
  fi

  local __db_list="" __db_one="" __rest=""
  MYTB_BACKUP_ARGS=()
  if [ -n "${MYTB_I_CRED:-}" ]; then
    [ -r "$MYTB_I_CRED" ] || { log_error "凭证文件不可读: $MYTB_I_CRED"; return "$SK_PRECOND"; }
    _backup_push "--defaults-extra-file=$MYTB_I_CRED"
  fi
  _backup_push "-h" "${MYTB_I_HOST:-127.0.0.1}" "-P" "${MYTB_I_PORT:-3306}"
  if [ -n "${MYTB_I_USER:-}" ]; then _backup_push "-u" "$MYTB_I_USER"; fi
  _backup_push "--single-transaction" "--quick" "--hex-blob" "--default-character-set=utf8mb4"
  [ "$__no_routines" = "1" ] || _backup_push "--routines"
  [ "$__no_triggers" = "1" ] || _backup_push "--triggers"
  [ "$__no_events" = "1" ] || _backup_push "--events"

  if mysql_dump_opt_supported --set-gtid-purged "$__dump"; then
    _backup_push "--set-gtid-purged=OFF"
  fi
  if mysql_dump_opt_supported --no-tablespaces "$__dump"; then
    _backup_push "--no-tablespaces"
  fi
  if mysql_dump_opt_supported --column-statistics "$__dump"; then
    _backup_push "--column-statistics=0"
  fi

  if [ "$__all" = "1" ]; then
    _backup_push "--all-databases"
    __db_list="*"
  elif [ -n "$__dbs" ]; then
    __rest="$__dbs,"
    while [ -n "$__rest" ]; do
      __db_one=${__rest%%,*}
      __rest=${__rest#*,}
      [ -n "$__db_one" ] || continue
      mysql_ident_ok "$__db_one" || { log_error "库名非法: $__db_one"; return "$SK_USAGE"; }
      if [ -z "$__db_list" ]; then __db_list="$__db_one"; else __db_list="$__db_list,$__db_one"; fi
    done
    [ -n "$__db_list" ] || { log_error "--databases 为空"; return "$SK_USAGE"; }
    _backup_push "--databases"
    local __pushdbs=""
    __rest="$__db_list,"
    while [ -n "$__rest" ]; do
      __db_one=${__rest%%,*}; __rest=${__rest#*,}
      [ -n "$__db_one" ] && _backup_push "$__db_one"
    done
  elif [ -n "${MYTB_I_DATABASE:-}" ]; then
    mysql_ident_ok "$MYTB_I_DATABASE" || { log_error "实例配置库名非法: $MYTB_I_DATABASE"; return "$SK_USAGE"; }
    __db_list="$MYTB_I_DATABASE"
    _backup_push "--databases" "$MYTB_I_DATABASE"
  else
    log_error "未指定备份库（用 --databases db1,db2 / --all-databases 或配置实例 MYTB_DATABASE）"
    return "$SK_USAGE"
  fi

  __sqlfile="$__target/$(mysql_safe_name "$MYTB_I_NAME").sql"
  __errf="$__target/.mysqldump.err"
  __rc=0
  ( umask 077; "$__dump" "${MYTB_BACKUP_ARGS[@]}" >"$__sqlfile" 2>"$__errf" ) || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    local __line="" __errtxt=""
    __errtxt=$(cat "$__errf" 2>/dev/null || true)
    if [ -s "$__errf" ]; then
      while IFS= read -r __line; do [ -n "$__line" ] && log_error "mysqldump: $__line"; done <"$__errf"
    fi
    log_error "备份失败（实例 ${MYTB_I_NAME}，rc=${__rc}）"
    rm -f "$__errf" "$__sqlfile"
    case "$(mysql_classify_error "$__errtxt")" in
      network | timeout) return "$SK_NET" ;;
    esac
    return "$SK_ERR"
  fi
  rm -f "$__errf"
  chmod 600 "$__sqlfile" 2>/dev/null || true

  local __bytes="" __sha="" __created="" __ver="" __fname=""
  __fname=$(basename "$__sqlfile")
  __bytes=$(mysql_file_size "$__sqlfile" 2>/dev/null || printf '0')
  __sha=$(mysql_sha256_file "$__sqlfile" 2>/dev/null || true)
  __created=$(_backup_now)
  __ver="${MYTB_SRV_VERSION:-}"
  local __opts="single-transaction,quick"
  [ "$__no_routines" = "1" ] || __opts="$__opts,routines"
  [ "$__no_triggers" = "1" ] || __opts="$__opts,triggers"
  [ "$__no_events" = "1" ] || __opts="$__opts,events"
  local __manifest=""
  __manifest=$(printf '{\n  "toolbox": "mysqltoolbox",\n  "toolbox_version": "%s",\n  "format": 1,\n  "created_at": "%s",\n  "instance": "%s",\n  "engine": "%s",\n  "flavor": "%s",\n  "server_version": "%s",\n  "host": "%s",\n  "port": "%s",\n  "databases": "%s",\n  "file": "%s",\n  "bytes": %s,\n  "sha256": "%s",\n  "options": "%s"\n}\n' \
    "$(tr -d '[:space:]' <"${MYTB_ROOT:-$APP_ROOT}/VERSION" 2>/dev/null || printf 'dev')" \
    "$__created" "$(mysql_json_escape "$MYTB_I_NAME")" "$(mysql_json_escape "$MYTB_I_ENGINE")" \
    "$(mysql_json_escape "$MYTB_SRV_FLAVOR")" "$(mysql_json_escape "$__ver")" \
    "$(mysql_json_escape "$MYTB_I_HOST")" "$(mysql_json_escape "$MYTB_I_PORT")" \
    "$(mysql_json_escape "$__db_list")" "$(mysql_json_escape "$__fname")" "$__bytes" \
    "$(mysql_json_escape "$__sha")" "$(mysql_json_escape "$__opts")")
  fs_atomic_write "$__target/manifest.json" "$__manifest" 600 || return "$SK_ERR"
  log_ok "备份完成: $__target"
  if [ "$__json" = "1" ]; then
    printf '%s\n' "$(_backup_manifest_json "$__target/manifest.json")"
  else
    printf '%s\n' "$__target"
  fi
  return 0
}

_backup_list() {
  local __json=${1:-0} __root="" __f="" __dir="" __first=1
  mysql_backup_root __root
  if [ "$__json" != "1" ]; then printf 'BACKUP_DIR\tCREATED_AT\tINSTANCE\tFILE\tBYTES\n'; else printf '['; fi
  if [ -d "$__root" ]; then
    for __f in "$__root"/*/manifest.json; do
      [ -r "$__f" ] || continue
      __dir=$(dirname "$__f")
      if [ "$__json" = "1" ]; then
        if [ "$__first" = "1" ]; then __first=0; else printf ','; fi
        printf '{"dir":"%s",%s}' "$(mysql_json_escape "$__dir")" "$(printf '%s' "$(_backup_manifest_json "$__f")" | sed 's/^{//; s/}$//')"
      else
        printf '%s\t%s\t%s\t%s\t%s\n' "$__dir" \
          "$(mysql_manifest_get "$__f" created_at)" "$(mysql_manifest_get "$__f" instance)" \
          "$(mysql_manifest_get "$__f" file)" "$(mysql_manifest_get "$__f" bytes)"
      fi
    done
  fi
  if [ "$__json" = "1" ]; then printf ']\n'; fi
  return 0
}

_backup_verify() {
  local __dir=${1:-} __json=${2:-0} __manifest="" __file="" __exp_bytes="" __exp_sha="" __got_bytes="" __got_sha="" __ok=1 __reason=""
  if [ -z "$__dir" ]; then log_error "用法: mysqltoolbox backup verify DIR"; return "$SK_USAGE"; fi
  __manifest="$__dir/manifest.json"
  if [ ! -r "$__manifest" ]; then
    log_error "缺少备份清单: $__manifest"
    if [ "$__json" = "1" ]; then printf '{"ok":false,"dir":"%s","reason":"missing manifest"}\n' "$(mysql_json_escape "$__dir")"; fi
    return "$SK_VERIFY"
  fi
  __file=$(mysql_manifest_get "$__manifest" file)
  __exp_bytes=$(mysql_manifest_get "$__manifest" bytes)
  __exp_sha=$(mysql_manifest_get "$__manifest" sha256)
  if [ -z "$__file" ] || [ ! -r "$__dir/$__file" ]; then
    __ok=0; __reason="备份文件不存在"
  else
    __got_bytes=$(mysql_file_size "$__dir/$__file" 2>/dev/null || printf '')
    if [ -z "$__exp_bytes" ] || [ "$__got_bytes" != "$__exp_bytes" ]; then
      __ok=0; __reason="文件大小不匹配（期望 ${__exp_bytes:-?}，实际 ${__got_bytes:-?}）"
    fi
    if [ "$__ok" = "1" ]; then
      if [ -z "$__exp_sha" ]; then
        __ok=0; __reason="清单缺少 sha256"
      else
        __got_sha=$(mysql_sha256_file "$__dir/$__file" 2>/dev/null || true)
        if [ -z "$__got_sha" ] || [ "$__got_sha" != "$__exp_sha" ]; then
          __ok=0; __reason="sha256 不匹配"
        fi
      fi
    fi
  fi
  if [ "$__json" = "1" ]; then
    if [ "$__ok" = "1" ]; then
      printf '{"ok":true,"dir":"%s","file":"%s","bytes":%s,"sha256":"%s"}\n' "$(mysql_json_escape "$__dir")" "$(mysql_json_escape "$__file")" "${__exp_bytes:-0}" "$(mysql_json_escape "$__exp_sha")"
    else
      printf '{"ok":false,"dir":"%s","reason":"%s"}\n' "$(mysql_json_escape "$__dir")" "$(mysql_json_escape "$__reason")"
    fi
  else
    if [ "$__ok" = "1" ]; then
      printf '[ OK ] 备份校验通过: %s（%s 字节, sha256=%s）\n' "$__dir" "$__exp_bytes" "$__exp_sha"
    else
      printf '[FAIL] 备份校验失败: %s（%s）\n' "$__dir" "$__reason"
    fi
  fi
  [ "$__ok" = "1" ] && return 0
  return "$SK_VERIFY"
}

_physical_bin() {
  local __b=""
  __b=$(mysql_conf MYTB_PHYSICAL_BIN "")
  if [ -n "$__b" ]; then
    if os_has_cmd "$__b"; then printf '%s\n' "$__b"; return 0; fi
    return 1
  fi
  if os_has_cmd xtrabackup; then command -v xtrabackup; return 0; fi
  if os_has_cmd mariabackup; then command -v mariabackup; return 0; fi
  return 1
}

_backup_physical() {
  local __inst=${1:-} __out_dir=${2:-} __json=${3:-0} __datadir_arg=${4:-}
  mysql_instance_load "$__inst" || return $?
  mysql_probe_server || return $?
  local __bin="" __tool="" __ver="" __dd="" __target="" __root="" __log="" __rc=0
  if ! __bin=$(_physical_bin); then
    log_warn "SKIP: 未找到 xtrabackup/mariabackup（可用 MYTB_PHYSICAL_BIN 指定）"
    if [ "$__json" = "1" ]; then printf '{"available":false,"reason":"no xtrabackup or mariabackup"}\n'; fi
    return "$SK_PRECOND"
  fi
  __tool=$(basename "$__bin")
  __ver=$("$__bin" --version 2>&1 | awk 'NR==1 {print; exit}') || __ver=""

  if [ -n "$__datadir_arg" ]; then
    __dd="$__datadir_arg"
  else
    __dd=$(mysql_query_try rows "SELECT @@datadir" 2>/dev/null) || __dd=""
  fi
  if [ -z "$__dd" ]; then
    log_error "无法获取 datadir（可加 --datadir 指定本地数据目录）"
    if [ "$__json" = "1" ]; then printf '{"available":true,"tool":"%s","supported":false,"reason":"unknown datadir"}\n' "$(mysql_json_escape "$__tool")"; fi
    return "$SK_PRECOND"
  fi
  if [ ! -d "$__dd" ] || [ ! -r "$__dd" ]; then
    log_error "物理热备需在数据库主机本机执行，且当前用户可读 datadir: $__dd"
    if [ "$__json" = "1" ]; then printf '{"available":true,"tool":"%s","supported":false,"reason":"datadir not accessible locally"}\n' "$(mysql_json_escape "$__tool")"; fi
    return "$SK_PRECOND"
  fi

  if [ -n "$__out_dir" ]; then
    [ -e "$__out_dir" ] && [ ! -d "$__out_dir" ] && { log_error "输出路径不是目录: $__out_dir"; return "$SK_USAGE"; }
    fs_ensure_dir "$__out_dir" 700 || return "$SK_ERR"
    __target="$__out_dir"
  else
    mysql_backup_root __root
    __target="$__root/physical-$(mysql_safe_name "$MYTB_I_NAME")-$(mysql_ts)"
    fs_ensure_dir "$__target" 700 || return "$SK_ERR"
  fi
  if [ -n "$(ls -A "$__target" 2>/dev/null)" ]; then
    log_error "物理备份目标目录必须为空: $__target"
    return "$SK_PRECOND"
  fi

  MYTB_BACKUP_ARGS=()
  if [ -n "${MYTB_I_CRED:-}" ]; then
    [ -r "$MYTB_I_CRED" ] || { log_error "凭证文件不可读: $MYTB_I_CRED"; return "$SK_PRECOND"; }
    _backup_push "--defaults-extra-file=$MYTB_I_CRED"
  fi
  _backup_push "--backup" "--target-dir=$__target" "--datadir=$__dd" "--no-timestamp"
  [ -n "${MYTB_I_HOST:-}" ] && _backup_push "--host=$MYTB_I_HOST"
  [ -n "${MYTB_I_PORT:-}" ] && _backup_push "--port=$MYTB_I_PORT"
  [ -n "${MYTB_I_USER:-}" ] && _backup_push "--user=$MYTB_I_USER"

  __log="$__target/physical-backup.log"
  __rc=0
  ( umask 077; "$__bin" "${MYTB_BACKUP_ARGS[@]}" >"$__log" 2>&1 ) || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    local __tail="" __line="" __logtxt=""
    __logtxt=$(cat "$__log" 2>/dev/null || true)
    __tail=$(printf '%s\n' "$__logtxt" | tail -n 20)
    while IFS= read -r __line; do [ -n "$__line" ] && log_error "$__tool: $__line"; done <<EOF
$__tail
EOF
    log_error "物理备份失败（实例 ${MYTB_I_NAME}，rc=${__rc}，日志: ${__log}）"
    case "$__logtxt" in *"Can't connect"* | *"Connection refused"* | *"timed out"* | *"Lost connection"*) return "$SK_NET" ;; esac
    return "$SK_ERR"
  fi
  chmod 600 "$__log" 2>/dev/null || true

  local __created="" __manifest=""
  __created=$(date '+%Y-%m-%dT%H:%M:%S%z')
  __manifest=$(printf '{\n  "toolbox": "mysqltoolbox",\n  "format": 1,\n  "type": "physical",\n  "created_at": "%s",\n  "instance": "%s",\n  "engine": "%s",\n  "flavor": "%s",\n  "server_version": "%s",\n  "tool": "%s",\n  "tool_version": "%s",\n  "host": "%s",\n  "port": "%s",\n  "datadir": "%s",\n  "target_dir": "%s",\n  "log": "physical-backup.log",\n  "status": "complete"\n}\n' \
    "$__created" "$(mysql_json_escape "$MYTB_I_NAME")" "$(mysql_json_escape "$MYTB_I_ENGINE")" \
    "$(mysql_json_escape "$MYTB_SRV_FLAVOR")" "$(mysql_json_escape "${MYTB_SRV_VERSION:-}")" \
    "$(mysql_json_escape "$__tool")" "$(mysql_json_escape "$__ver")" \
    "$(mysql_json_escape "$MYTB_I_HOST")" "$(mysql_json_escape "$MYTB_I_PORT")" \
    "$(mysql_json_escape "$__dd")" "$(mysql_json_escape "$__target")")
  fs_atomic_write "$__target/physical.json" "$__manifest" 600 || return "$SK_ERR"
  log_ok "物理备份完成: ${__target}（工具 ${__tool}）"
  if [ "$__json" = "1" ]; then
    printf '{"available":true,"type":"physical","applied":true,"instance":"%s","tool":"%s","tool_version":"%s","target":"%s","datadir":"%s","manifest":"%s/physical.json"}\n' \
      "$(mysql_json_escape "$MYTB_I_NAME")" "$(mysql_json_escape "$__tool")" "$(mysql_json_escape "$__ver")" \
      "$(mysql_json_escape "$__target")" "$(mysql_json_escape "$__dd")" "$(mysql_json_escape "$__target")"
  else
    printf '%s\n' "$__target"
  fi
  return 0
}

cmd_backup() {
  local __inst="" __out_dir="" __dbs="" __all=0 __no_routines=0 __no_triggers=0 __no_events=0 __json=0 __act="" __dir="" __datadir=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __out_dir --output -o 1
  cli_opt __dbs --databases 1
  cli_opt __all --all-databases
  cli_opt __no_routines --no-routines
  cli_opt __no_triggers --no-triggers
  cli_opt __no_events --no-events
  cli_opt __datadir --datadir 1
  cli_opt __json --json
  cli_opts "$@" || return $?
  app_conf_load || return $?
  __act=${SK_OPTS_LEFT[0]:-list}
  case "$__act" in
    create) _backup_create "$__inst" "$__out_dir" "$__dbs" "$__all" "$__no_routines" "$__no_triggers" "$__no_events" "$__json" ;;
    physical) _backup_physical "$__inst" "$__out_dir" "$__json" "$__datadir" ;;
    list) _backup_list "$__json" ;;
    verify)
      __dir=${SK_OPTS_LEFT[1]:-}
      _backup_verify "$__dir" "$__json"
      ;;
    *)
      mysql_suggest_action "$__act" create physical list verify
      return "$SK_USAGE"
      ;;
  esac
}

mytb_cmd backup "逻辑备份/物理热备（mysqldump / xtrabackup·mariabackup）" "backup [create|physical|list|verify DIR] [-i INSTANCE] [-o DIR] [--databases DBS] [--all-databases] [--datadir DIR] [--json]" \
  --group "备份与恢复" --risk medium
