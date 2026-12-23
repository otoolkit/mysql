#!/usr/bin/env bash
#
# doctor 子命令：工具链与工程自检。不依赖外网也能跑。

cmd_doctor() {
  local __ok=0 __warn=0 __fail=0
  cli_opt_init
  cli_opts "$@" || return $?

  log_section "环境自检"

  # Bash 版本
  if require_bash 3 2 >/dev/null 2>&1; then
    printf '[ OK ] bash %s\n' "${BASH_VERSION:-unknown}"
    __ok=$((__ok + 1))
  else
    printf '[FAIL] bash %s 太老，需要 3.2+\n' "${BASH_VERSION:-unknown}"
    __fail=$((__fail + 1))
  fi

  # 系统概况
  printf '[ OK ] %s / %s\n' "$(mysql_distro)" "$(uname -sr 2>/dev/null || printf '?')"
  printf '[ OK ] 服务管理器: %s\n' "$(mysql_svc_manager)"

  # 核心工具
  # tar/awk 等是硬依赖；journalctl/nc 等只在特定命令用到，缺了算可选
  local __t="" __hard="tar awk sed grep" __opt="mysql mysqldump mysqladmin mariadb mariadb-dump shellcheck"
  for __t in $__hard; do
    if os_has_cmd "$__t"; then
      printf '[ OK ] %s: %s\n' "$__t" "$(command -v "$__t")"
      __ok=$((__ok + 1))
    else
      printf '[FAIL] %s 缺失（核心功能受影响）\n' "$__t"
      __fail=$((__fail + 1))
    fi
  done
  for __t in $__opt; do
    if os_has_cmd "$__t"; then
      printf '[ OK ] %s: %s\n' "$__t" "$(command -v "$__t")"
      __ok=$((__ok + 1))
    else
      printf '[SKIP] %s: 未安装（相关功能会跳过）\n' "$__t"
      __warn=$((__warn + 1))
    fi
  done

  # shellkit 库（自带 vendor 或查找链命中的共享副本）
  if [ -n "${SHELLKIT_ROOT:-}" ] && [ -r "$SHELLKIT_ROOT/lib/bootstrap.sh" ]; then
    printf '[ OK ] shellkit: %s (%s)\n' \
      "$(tr -d '[:space:]' <"$SHELLKIT_ROOT/VERSION" 2>/dev/null || echo '?')" \
      "$SHELLKIT_ROOT"
    __ok=$((__ok + 1))
  else
    printf '[FAIL] shellkit 缺失（SHELLKIT_DIR / vendor / 组装根共享副本都没有）\n'
    __fail=$((__fail + 1))
  fi

  # 基础层与注册表
  if [ "${MYTB_API_VERSION:-0}" -ge 1 ] 2>/dev/null; then
    printf '[ OK ] 基础层 API v%s，已注册命令 %s 个\n' "$MYTB_API_VERSION" "${#MYTB_REG_NAME[@]}"
    __ok=$((__ok + 1))
  else
    printf '[FAIL] 基础层未加载（lib/bootstrap.sh）\n'
    __fail=$((__fail + 1))
  fi

  local __ext=0 __i=0
  while [ "$__i" -lt "${#MYTB_REG_NAME[@]}" ]; do
    case "${MYTB_REG_ORIGIN[$__i]}" in
      ext:*) __ext=$((__ext + 1)) ;;
    esac
    __i=$((__i + 1))
  done
  printf '[ OK ] 扩展: %s 个命令来自扩展\n' "$__ext"

  # 命令依赖体检
  local __miss=0
  for __t in $(mytb_cmd_list); do
    if ! mytb_cmd_ready "$__t" 2>/dev/null; then
      __miss=$((__miss + 1))
      printf '[WARN] %s 依赖不齐（mysqltoolbox extend doc / api 看 --requires）\n' "$__t"
    fi
  done
  if [ "$__miss" -eq 0 ]; then
    printf '[ OK ] 全部命令依赖满足\n'
  fi

  # 配置文件
  if [ -f "$APP_CONF" ]; then
    printf '[ OK ] 配置文件: %s\n' "$APP_CONF"
  else
    printf '[SKIP] 配置文件不存在（用默认值）: %s\n' "$APP_CONF"
    printf '       可从 %s 复制\n' "${MYTB_ROOT:-$APP_ROOT}/config.example"
    __warn=$((__warn + 1))
  fi

  # 操作留痕
  local __logdir=""
  __logdir=$(mysql_conf MYTB_LOG_DIR "${HOME}/.local/share/mysqltoolbox/logs")
  if [ -d "$__logdir" ] && [ -w "$__logdir" ]; then
    local __nops=""
    __nops=$(find "$__logdir" -maxdepth 1 -name 'ops-*.jsonl' 2>/dev/null | mysql_count_lines)
    printf '[ OK ] 操作日志: %s（%s 个审计文件）\n' "$__logdir" "$__nops"
    __ok=$((__ok + 1))
  else
    printf '[WARN] 操作日志目录不可用: %s（留痕停用）\n' "$__logdir"
    __warn=$((__warn + 1))
  fi

  # 目录可写
  local __d=""
  for __d in "$(mysql_conf MYTB_BACKUP_DIR "${HOME}/.local/share/mysqltoolbox/backups")" "$(mysql_conf MYTB_COLLECT_DIR "${HOME}/.local/share/mysqltoolbox/collect")"; do
    if mkdir -p "$__d" 2>/dev/null && [ -w "$__d" ]; then
      printf '[ OK ] 可写: %s\n' "$__d"
      __ok=$((__ok + 1))
    else
      printf '[WARN] 不可写: %s（备份/收集会失败，改 config 或用 -o 指定目录）\n' "$__d"
      __warn=$((__warn + 1))
    fi
  done

  printf '%s\n' "----- 自检汇总: ok=${__ok} warn=${__warn} fail=${__fail} -----"
  if [ "$__fail" -gt 0 ]; then
    return "$SK_ERR"
  fi
  return 0
}

mytb_cmd doctor "工具链与工程自检" "doctor" \
  --group "扩展与基础" --risk low
