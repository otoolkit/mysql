#!/usr/bin/env bash
#
# health 子命令：基础健康巡检（--json 输出单行 JSON 汇总）。

cmd_health() {
  local __json=0 __scope="" __rc=0 __h_dir="" __h_count=0 __h_log=""
  cli_opt_init
  cli_opt __json --json
  cli_opts "$@" || return $?
  app_conf_load || return $?
  __scope=${SK_OPTS_LEFT[0]:-all}
  case "$__scope" in all | config | instance | runtime) ;; *) mysql_suggest_action "$__scope" all config instance runtime; return "$SK_USAGE" ;; esac
  if [ "$__json" = "1" ]; then MYTB_CHECK_QUIET=1; export MYTB_CHECK_QUIET; fi
  mysql_check_begin "MySQL 健康巡检"
  if [ -n "${SHELLKIT_ROOT:-}" ] && [ -r "$SHELLKIT_ROOT/lib/bootstrap.sh" ]; then mysql_check_ok "shellkit 已加载: ${SHELLKIT_ROOT}"; else mysql_check_fail "shellkit 未加载"; fi
  if [ -f "$APP_ROOT/VERSION" ]; then mysql_check_ok "工程版本文件存在: $(tr -d '[:space:]' <"$APP_ROOT/VERSION" 2>/dev/null || printf '?')"; else mysql_check_fail "缺少 VERSION 文件"; fi
  __h_dir=$(mysql_instance_dir) || __h_dir=""
  if [ -d "$__h_dir" ]; then __h_count=$(find "$__h_dir" -maxdepth 1 -name '*.conf' 2>/dev/null | mysql_count_lines); fi
  if [ "$__h_count" -gt 0 ]; then mysql_check_ok "已注册实例配置: ${__h_count} 个"; else mysql_check_skip "尚未注册实例（mysqltoolbox instance add NAME）"; fi
  if mysql_client_available; then mysql_check_ok "客户端可用: $(mysql_client_bin 2>/dev/null || printf '?')"; else mysql_check_skip "未安装可用客户端（离线环境下相关功能跳过）"; fi
  __h_log=$(mysql_conf MYTB_LOG_DIR "${HOME}/.local/share/mysqltoolbox/logs")
  if [ -d "$__h_log" ] && [ -w "$__h_log" ]; then mysql_check_ok "日志目录可写: $__h_log"; else mysql_check_warn "日志目录不可写: $__h_log"; fi
  mysql_check_end || __rc=$?
  if [ "$__json" = "1" ]; then mysql_check_summary_json; fi
  unset MYTB_CHECK_QUIET
  return "$__rc"
}

mytb_cmd health "健康巡检（--json 单行汇总）" "health [all|config|instance|runtime] [--json]" \
  --group "巡检与诊断" --risk low
