#!/usr/bin/env bash
#
# gtid 子命令：GTID / binlog 格式相关变量。

cmd_gtid() {
  local __inst="" __json=0 __v="" __gtid_mode="" __cons="" __exec="" __purged="" __uuid="" __logbin="" __fmt="" __pos=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?
  mysql_probe_server || return $?

  __gtid_mode=$(mysql_query_try rows "SELECT @@gtid_mode" 2>/dev/null) || __gtid_mode=""
  __cons=$(mysql_query_try rows "SELECT @@enforce_gtid_consistency" 2>/dev/null) || __cons=""
  __exec=$(mysql_query_try rows "SELECT @@gtid_executed" 2>/dev/null) || __exec=""
  __purged=$(mysql_query_try rows "SELECT @@gtid_purged" 2>/dev/null) || __purged=""
  __uuid=$(mysql_query_try rows "SELECT @@server_uuid" 2>/dev/null) || __uuid=""
  __logbin=$(mysql_query_try rows "SELECT @@log_bin" 2>/dev/null) || __logbin=""
  __fmt=$(mysql_query_try rows "SELECT @@binlog_format" 2>/dev/null) || __fmt=""
  __pos=$(mysql_query_try rows "SELECT @@gtid_current_pos" 2>/dev/null) || __pos=""

  # 只保留首行并截断长 GTID 集合
  __exec=$(printf '%s' "$__exec" | awk 'NR==1{print; exit}'); __exec="${__exec:0:300}"
  __purged=$(printf '%s' "$__purged" | awk 'NR==1{print; exit}'); __purged="${__purged:0:300}"
  __pos=$(printf '%s' "$__pos" | awk 'NR==1{print; exit}'); __pos="${__pos:0:300}"

  if [ "$__json" = "1" ]; then
    printf '{"instance":"%s","flavor":"%s","gtid_mode":"%s","enforce_gtid_consistency":"%s","log_bin":"%s","binlog_format":"%s","server_uuid":"%s","gtid_executed":"%s","gtid_purged":"%s","gtid_current_pos":"%s"}\n' \
      "$(mysql_json_escape "$MYTB_I_NAME")" "$(mysql_json_escape "$MYTB_SRV_FLAVOR")" \
      "$(mysql_json_escape "$__gtid_mode")" "$(mysql_json_escape "$__cons")" \
      "$(mysql_json_escape "$__logbin")" "$(mysql_json_escape "$__fmt")" \
      "$(mysql_json_escape "$__uuid")" "$(mysql_json_escape "$__exec")" \
      "$(mysql_json_escape "$__purged")" "$(mysql_json_escape "$__pos")"
  else
    printf 'gtid_mode: %s\n' "${__gtid_mode:-unknown}"
    printf 'enforce_gtid_consistency: %s\n' "${__cons:-unknown}"
    printf 'log_bin: %s\n' "${__logbin:-unknown}"
    printf 'binlog_format: %s\n' "${__fmt:-unknown}"
    printf 'server_uuid: %s\n' "${__uuid:-unknown}"
    printf 'gtid_executed: %s\n' "${__exec:-}"
    printf 'gtid_purged: %s\n' "${__purged:-}"
    [ -n "$__pos" ] && printf 'gtid_current_pos: %s\n' "$__pos"
  fi
  return 0
}

mytb_cmd gtid "查看 GTID / binlog 相关配置" "gtid [-i INSTANCE] [--json]" \
  --group "巡检与诊断" --risk low
