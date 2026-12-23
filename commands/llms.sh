#!/usr/bin/env bash
#
# llms 子命令：打印 AI 参考文档（docs/llms.txt）。

cmd_llms() {
  local __f="${MYTB_ROOT:-$APP_ROOT}/docs/llms.txt"
  cli_opt_init
  cli_opts "$@" || return $?
  if [ ! -f "$__f" ]; then
    log_error "llms.txt 不存在: $__f"
    return "$SK_PRECOND"
  fi
  cat "$__f"
  return 0
}

mytb_cmd llms "打印 AI 参考文档（同 docs/llms.txt）" "llms" \
  --group "收集与工具" --risk low
