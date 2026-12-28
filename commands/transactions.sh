#!/usr/bin/env bash
#
# transactions 子命令：长事务（information_schema.INNODB_TRX）。

cmd_transactions() {
  local __inst="" __json=0 __limit=50 __min=0 __out="" __sql=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opt __limit --limit 1
  cli_opt __min --min-seconds 1
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?
  if ! mysql_is_number "$__limit" || [ "$__limit" -le 0 ]; then
    log_error "limit 必须是正整数: $__limit"
    return "$SK_USAGE"
  fi
  if ! mysql_is_number "$__min"; then
    log_error "min-seconds 必须是非负整数: $__min"
    return "$SK_USAGE"
  fi
  __sql="SELECT trx_id, trx_state, trx_started, TIMESTAMPDIFF(SECOND, trx_started, NOW()) AS elapsed_sec, trx_mysql_thread_id AS thread_id, trx_rows_locked, trx_rows_modified, IFNULL(trx_query,'') AS trx_query FROM information_schema.INNODB_TRX WHERE TIMESTAMPDIFF(SECOND, trx_started, NOW()) >= $__min ORDER BY trx_started ASC LIMIT $__limit"
  __out=$(mysql_query_rows "$__sql") || return $?

  local __id="" __state="" __started="" __elapsed="" __thread="" __rlock="" __rmod="" __query="" __masked=""
  local __json_rows="" __first=1
  if [ "$__json" != "1" ]; then
    printf 'TRX_ID\tSTATE\tSTARTED\tELAPSED_SEC\tTHREAD_ID\tROWS_LOCKED\tROWS_MODIFIED\tQUERY\n'
  fi
  while IFS=$'\037' read -r __id __state __started __elapsed __thread __rlock __rmod __query; do
    [ -n "$__id" ] || continue
    __masked=$(printf '%s' "$__query" | mysql_mask_sql 120)
    if [ "$__json" = "1" ]; then
      if [ "$__first" = "1" ]; then __first=0; else __json_rows="$__json_rows,"; fi
      __json_rows="$__json_rows{\"trx_id\":\"$(mysql_json_escape "$__id")\",\"state\":\"$(mysql_json_escape "$__state")\",\"started\":\"$(mysql_json_escape "$__started")\",\"elapsed_sec\":\"$(mysql_json_escape "$__elapsed")\",\"thread_id\":\"$(mysql_json_escape "$__thread")\",\"rows_locked\":\"$(mysql_json_escape "$__rlock")\",\"rows_modified\":\"$(mysql_json_escape "$__rmod")\",\"query\":\"$(mysql_json_escape "$__masked")\"}"
    else
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$__id" "$__state" "$__started" "$__elapsed" "$__thread" "$__rlock" "$__rmod" "$__masked"
    fi
  done < <(printf '%s\n' "$__out" | tr $'\t' $'\037')
  if [ "$__json" = "1" ]; then printf '[%s]\n' "$__json_rows"; fi
  return 0
}

mytb_cmd transactions "查看 InnoDB 事务/长事务" "transactions [-i INSTANCE] [--min-seconds N] [--limit N] [--json]" \
  --group "巡检与诊断" --risk low
