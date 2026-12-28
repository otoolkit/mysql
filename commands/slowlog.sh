#!/usr/bin/env bash
#
# slowlog 子命令：slow_log 表或本地慢日志文件分析。

_slowlog_table() {
  local __json=${1:-0} __limit=${2:-20} __out="" __rc=0 __sql="" __logout=""
  __logout=$(mysql_query_try rows "SELECT @@log_output" 2>/dev/null) || __logout=""
  case "$(printf '%s' "$__logout" | tr '[:lower:]' '[:upper:]')" in
    *TABLE*) ;;
    *)
      log_warn "SKIP: log_output 未包含 TABLE（当前: ${__logout:-unknown}）"
      if [ "$__json" = "1" ]; then printf '{"enabled":false,"rows":[]}\n'; fi
      return "$SK_PRECOND"
      ;;
  esac
  __sql="SELECT start_time, user_host, query_time, lock_time, rows_sent, rows_examined, IFNULL(db,'') AS db, REPLACE(REPLACE(LEFT(IFNULL(sql_text,''),500),'\t',' '),'\n',' ') AS sql_text FROM mysql.slow_log ORDER BY start_time DESC LIMIT $__limit"
  __out=$(mysql_query_try rows "$__sql") || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    log_warn "SKIP: 无法读取 mysql.slow_log（权限不足或表不存在）"
    if [ "$__json" = "1" ]; then printf '{"enabled":true,"available":false,"rows":[]}\n'; fi
    return "$SK_PRECOND"
  fi
  local __start="" __user="" __qtime="" __lock="" __rsent="" __rexam="" __db="" __sqltext="" __masked=""
  local __json_rows="" __first=1
  if [ "$__json" != "1" ]; then
    printf 'START_TIME\tUSER_HOST\tQUERY_TIME\tLOCK_TIME\tROWS_SENT\tROWS_EXAMINED\tDB\tSQL\n'
  fi
  while IFS=$'\037' read -r __start __user __qtime __lock __rsent __rexam __db __sqltext; do
    [ -n "$__start" ] || continue
    __masked=$(printf '%s' "$__sqltext" | mysql_mask_sql 120)
    if [ "$__json" = "1" ]; then
      if [ "$__first" = "1" ]; then __first=0; else __json_rows="$__json_rows,"; fi
      __json_rows="$__json_rows{\"start_time\":\"$(mysql_json_escape "$__start")\",\"user_host\":\"$(mysql_json_escape "$__user")\",\"query_time\":\"$(mysql_json_escape "$__qtime")\",\"lock_time\":\"$(mysql_json_escape "$__lock")\",\"rows_sent\":\"$(mysql_json_escape "$__rsent")\",\"rows_examined\":\"$(mysql_json_escape "$__rexam")\",\"db\":\"$(mysql_json_escape "$__db")\",\"sql\":\"$(mysql_json_escape "$__masked")\"}"
    else
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$__start" "$__user" "$__qtime" "$__lock" "$__rsent" "$__rexam" "$__db" "$__masked"
    fi
  done < <(printf '%s\n' "$__out" | tr $'\t' $'\037')
  if [ "$__json" = "1" ]; then printf '[%s]\n' "$__json_rows"; fi
  return 0
}

_slowlog_file() {
  local __path=${1:-} __json=${2:-0} __limit=${3:-20} __parsed=""
  if [ -z "$__path" ]; then log_error "用法: mysqltoolbox slowlog file PATH [--limit N]"; return "$SK_USAGE"; fi
  if [ ! -r "$__path" ]; then log_error "慢日志文件不可读: $__path"; return "$SK_PRECOND"; fi
  __parsed=$(awk '
    function emit() {
      if (sql == "") return
      gsub(/\t/, " ", sql); gsub(/\r/, " ", sql)
      printf "%.3f\t%s\t%s\t%s\n", qtime + 0, time, rows, sql
      sql = ""; qtime = ""; rows = ""
    }
    /^# Time:/ {
      emit()
      time = $0; sub(/^# Time: */, "", time)
      next
    }
    /^# Query_time:/ {
      line = $0; sub(/^# Query_time: */, "", line)
      split(line, p, /[ \t]+/); qtime = p[1]
      if (match($0, /Rows_examined: *[0-9]+/)) {
        s = substr($0, RSTART, RLENGTH); sub(/Rows_examined: */, "", s); rows = s
      }
      next
    }
    /^# User@Host/ || /^SET timestamp=/ || /^use / || /^$/ { next }
    {
      if (line_seen && $0 ~ /^# /) next
      if (sql == "") sql = $0; else sql = sql " " $0
      if ($0 ~ /;[ \t]*$/) emit()
    }
    END { emit() }
  ' "$__path" 2>/dev/null) || __parsed=""
  if [ -z "$__parsed" ]; then
    if [ "$__json" = "1" ]; then printf '{"file":"%s","entries":[]}\n' "$(mysql_json_escape "$__path")"; else printf '未解析到慢日志条目: %s\n' "$__path"; fi
    return 0
  fi
  local __lines="" __lines2=""
  __lines=$(printf '%s\n' "$__parsed" | sort -t $'\t' -k1,1 -rn)
  __lines2=$(printf '%s\n' "$__lines" | awk -F '\t' -v n="$__limit" 'NR <= n')
  local __t="" __start="" __rows="" __sql="" __masked="" __json_rows="" __first=1
  if [ "$__json" != "1" ]; then
    printf 'QUERY_TIME\tSTART_TIME\tROWS_EXAMINED\tSQL\n'
  fi
  while IFS=$'\037' read -r __t __start __rows __sql; do
    [ -n "$__t" ] || continue
    __masked=$(printf '%s' "$__sql" | mysql_mask_sql 160)
    if [ "$__json" = "1" ]; then
      if [ "$__first" = "1" ]; then __first=0; else __json_rows="$__json_rows,"; fi
      __json_rows="$__json_rows{\"query_time\":\"$(mysql_json_escape "$__t")\",\"start_time\":\"$(mysql_json_escape "$__start")\",\"rows_examined\":\"$(mysql_json_escape "$__rows")\",\"sql\":\"$(mysql_json_escape "$__masked")\"}"
    else
      printf '%s\t%s\t%s\t%s\n' "$__t" "$__start" "$__rows" "$__masked"
    fi
  done < <(printf '%s\n' "$__lines2" | tr $'\t' $'\037')
  if [ "$__json" = "1" ]; then printf '{"file":"%s","entries":[%s]}\n' "$(mysql_json_escape "$__path")" "$__json_rows"; fi
  return 0
}

cmd_slowlog() {
  local __inst="" __json=0 __limit=20 __act="" __path=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opt __limit --limit 1
  cli_opts "$@" || return $?
  app_conf_load || return $?
  __act=${SK_OPTS_LEFT[0]:-table}
  if ! mysql_is_number "$__limit" || [ "$__limit" -le 0 ]; then
    log_error "limit 必须是正整数: $__limit"
    return "$SK_USAGE"
  fi
  case "$__act" in
    table)
      mysql_instance_load "$__inst" || return $?
      _slowlog_table "$__json" "$__limit"
      ;;
    file)
      __path=${SK_OPTS_LEFT[1]:-}
      _slowlog_file "$__path" "$__json" "$__limit"
      ;;
    *)
      mysql_suggest_action "$__act" table file
      return "$SK_USAGE"
      ;;
  esac
}

mytb_cmd slowlog "慢查询分析（slow_log 表 / 本地慢日志文件）" "slowlog [table|file PATH] [-i INSTANCE] [--limit N] [--json]" \
  --group "性能与空间" --risk low
