#!/usr/bin/env bash
#
# replication 子命令：复制状态（MySQL 8.0.22+ 用 REPLICA，老版本/MariaDB 回退 SLAVE）。

_repl_parse() {
  # stdin: 带表头 TSV；输出每通道一行 15 列
  awk -F '\t' '
    NR == 1 {
      i_ch = 0; i_host = 0; i_port = 0; i_io = 0; i_sql = 0; i_lag = 0
      i_ioerr = 0; i_sqlerr = 0; i_state = 0; i_log = 0; i_rpos = 0; i_epos = 0
      i_gret = 0; i_gexec = 0; i_auto = 0
      for (i = 1; i <= NF; i++) {
        h = $i
        if (h == "Channel_Name") i_ch = i
        if (h == "Source_Host" || h == "Master_Host") i_host = i
        if (h == "Source_Port" || h == "Master_Port") i_port = i
        if (h == "Replica_IO_Running" || h == "Slave_IO_Running") i_io = i
        if (h == "Replica_SQL_Running" || h == "Slave_SQL_Running") i_sql = i
        if (h == "Seconds_Behind_Source" || h == "Seconds_Behind_Master") i_lag = i
        if (h == "Last_IO_Error") i_ioerr = i
        if (h == "Last_SQL_Error") i_sqlerr = i
        if (h == "Replica_SQL_Running_State" || h == "Slave_SQL_Running_State") i_state = i
        if (h == "Source_Log_File" || h == "Master_Log_File") i_log = i
        if (h == "Read_Source_Log_Pos" || h == "Read_Master_Log_Pos") i_rpos = i
        if (h == "Exec_Source_Log_Pos" || h == "Exec_Master_Log_Pos") i_epos = i
        if (h == "Retrieved_Gtid_Set") i_gret = i
        if (h == "Executed_Gtid_Set") i_gexec = i
        if (h == "Auto_Position") i_auto = i
      }
      next
    }
    {
      v = (i_ch ? $i_ch : "")
      if (v == "" || v == "NULL") v = "default"
      host = (i_host ? $i_host : "")
      port = (i_port ? $i_port : "")
      io = (i_io ? $i_io : "")
      sql = (i_sql ? $i_sql : "")
      lag = (i_lag ? $i_lag : "")
      ioerr = (i_ioerr ? $i_ioerr : "")
      sqlerr = (i_sqlerr ? $i_sqlerr : "")
      state = (i_state ? $i_state : "")
      logf = (i_log ? $i_log : "")
      rpos = (i_rpos ? $i_rpos : "")
      epos = (i_epos ? $i_epos : "")
      gret = (i_gret ? $i_gret : "")
      gexec = (i_gexec ? $i_gexec : "")
      auto = (i_auto ? $i_auto : "")
      if (lag == "NULL") lag = ""
      if (ioerr == "NULL") ioerr = ""
      if (sqlerr == "NULL") sqlerr = ""
      if (state == "NULL") state = ""
      printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", v, host, port, io, sql, lag, ioerr, sqlerr, state, logf, rpos, epos, gret, gexec, auto
    }
  '
}

cmd_replication() {
  local __inst="" __json=0 __out="" __rc=0 __src=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?
  mysql_probe_server || return $?

  if mysql_version_ge 8 0 22 || mysql_version_ge 10 5 0; then
    __out=$(mysql_query_try table "SHOW REPLICA STATUS") || __rc=$?
    if [ "$__rc" -eq 0 ]; then __src="REPLICA"; else __rc=0; __out=$(mysql_query_try table "SHOW SLAVE STATUS") || __rc=$?; __src="SLAVE"; fi
  else
    __out=$(mysql_query_try table "SHOW SLAVE STATUS") || __rc=$?
    if [ "$__rc" -eq 0 ]; then __src="SLAVE"; else __rc=0; __out=$(mysql_query_try table "SHOW REPLICA STATUS") || __rc=$?; __src="REPLICA"; fi
  fi
  if [ "$__rc" -ne 0 ]; then
    log_warn "SKIP: 无法获取复制状态（权限不足、版本不支持或非复制实例）"
    if [ "$__json" = "1" ]; then printf '{"available":false,"rows":[]}\n'; fi
    return "$SK_PRECOND"
  fi

  local __rows=""
  __rows=$(printf '%s\n' "$__out" | _repl_parse)
  if [ -z "$__rows" ]; then
    if [ "$__json" = "1" ]; then
      printf '{"available":true,"configured":false,"source":"%s","rows":[]}\n' "$__src"
    else
      printf 'replication: not configured (未配置复制线程; 查询=%s)\n' "$__src"
    fi
    return 0
  fi

  local __ch="" __host="" __port="" __io="" __sql="" __lag="" __ioerr="" __sqlerr=""
  local __state="" __log="" __rpos="" __epos="" __gret="" __gexec="" __auto=""
  local __json_rows="" __first=1
  if [ "$__json" != "1" ]; then
    if [ "$__src" = "REPLICA" ]; then printf 'source: SHOW REPLICA STATUS\n'; else printf 'source: SHOW SLAVE STATUS\n'; fi
  fi
  while IFS=$'\037' read -r __ch __host __port __io __sql __lag __ioerr __sqlerr __state __log __rpos __epos __gret __gexec __auto; do
    [ -n "$__ch" ] || continue
    if [ "$__json" = "1" ]; then
      local __lag_json="null"
      if mysql_is_number "$__lag"; then __lag_json="$__lag"; fi
      if [ "$__first" = "1" ]; then __first=0; else __json_rows="$__json_rows,"; fi
      __json_rows="$__json_rows{\"channel\":\"$(mysql_json_escape "$__ch")\",\"source_host\":\"$(mysql_json_escape "$__host")\",\"source_port\":\"$(mysql_json_escape "$__port")\",\"io_running\":\"$(mysql_json_escape "$__io")\",\"sql_running\":\"$(mysql_json_escape "$__sql")\",\"lag_seconds\":$__lag_json,\"last_io_error\":\"$(mysql_json_escape "$__ioerr")\",\"last_sql_error\":\"$(mysql_json_escape "$__sqlerr")\",\"sql_running_state\":\"$(mysql_json_escape "$__state")\",\"source_log_file\":\"$(mysql_json_escape "$__log")\",\"read_pos\":\"$(mysql_json_escape "$__rpos")\",\"exec_pos\":\"$(mysql_json_escape "$__epos")\",\"gtid_retrieved\":\"$(mysql_json_escape "$__gret")\",\"gtid_executed\":\"$(mysql_json_escape "$__gexec")\",\"auto_position\":\"$(mysql_json_escape "$__auto")\"}"
    else
      printf 'channel: %s\n' "$__ch"
      printf 'source: %s:%s\n' "${__host:-?}" "${__port:-?}"
      printf 'io_running: %s\n' "${__io:-?}"
      printf 'sql_running: %s\n' "${__sql:-?}"
      if [ -n "$__lag" ]; then printf 'lag_seconds: %s\n' "$__lag"; else printf 'lag_seconds: unknown\n'; fi
      printf 'last_io_error: %s\n' "${__ioerr:-none}"
      printf 'last_sql_error: %s\n' "${__sqlerr:-none}"
      printf 'sql_running_state: %s\n' "${__state:-}"
      printf 'source_log: %s pos=%s exec_pos=%s\n' "${__log:-?}" "${__rpos:-?}" "${__epos:-?}"
      printf 'gtid_retrieved: %s\n' "${__gret:-}"
      printf 'gtid_executed: %s\n' "${__gexec:-}"
      printf 'auto_position: %s\n' "${__auto:-}"
      printf '\n'
    fi
  done < <(printf '%s\n' "$__rows" | tr $'\t' $'\037')
  if [ "$__json" = "1" ]; then
    printf '{"available":true,"configured":true,"source":"%s","rows":[%s]}\n' "$__src" "$__json_rows"
  fi
  return 0
}

mytb_cmd replication "查看主从复制状态（兼容 REPLICA/SLAVE 与多通道）" "replication [-i INSTANCE] [--json]" \
  --group "巡检与诊断" --risk low
