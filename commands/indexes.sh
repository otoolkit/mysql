#!/usr/bin/env bash
#
# indexes 子命令：索引清单；--unused 查 performance_schema 中零使用的索引。

cmd_indexes() {
  local __inst="" __json=0 __unused=0 __db="" __table="" __sql="" __out="" __rc=0
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opt __unused --unused
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?
  __db=${SK_OPTS_LEFT[0]:-${MYTB_I_DATABASE:-}}
  __table=${SK_OPTS_LEFT[1]:-}
  if [ -z "$__db" ]; then
    log_error "用法: mysqltoolbox indexes DB [TABLE] [-i INSTANCE] [--unused] [--json]"
    return "$SK_USAGE"
  fi
  mysql_ident_ok "$__db" || { log_error "库名非法: $__db"; return "$SK_USAGE"; }
  if [ -n "$__table" ]; then
    mysql_ident_ok "$__table" || { log_error "表名非法: $__table"; return "$SK_USAGE"; }
  fi

  if [ "$__unused" = "1" ]; then
    local __ps=""
    __ps=$(mysql_query_try rows "SELECT @@performance_schema" 2>/dev/null) || __ps=""
    if [ "$__ps" != "1" ]; then
      log_warn "SKIP: performance_schema 未启用或无权限，无法判断未使用索引"
      if [ "$__json" = "1" ]; then printf '{"enabled":false,"rows":[]}\n'; fi
      return "$SK_PRECOND"
    fi
    __sql="SELECT OBJECT_SCHEMA, OBJECT_NAME, INDEX_NAME FROM performance_schema.table_io_waits_summary_by_index_usage WHERE OBJECT_SCHEMA='$__db' AND INDEX_NAME IS NOT NULL AND COUNT_STAR=0"
    if [ -n "$__table" ]; then __sql="$__sql AND OBJECT_NAME='$__table'"; fi
    __sql="$__sql ORDER BY OBJECT_NAME, INDEX_NAME"
    log_info "未使用索引统计依赖 performance_schema 且自上次统计重置以来；索引使用情况以实际为准"
  else
    __sql="SELECT TABLE_NAME, INDEX_NAME, IF(NON_UNIQUE=0,'UNIQUE','NON_UNIQUE') AS UNIQUENESS, GROUP_CONCAT(COLUMN_NAME ORDER BY SEQ_IN_INDEX SEPARATOR ',') AS COLUMNS, MAX(INDEX_TYPE) AS INDEX_TYPE FROM information_schema.STATISTICS WHERE TABLE_SCHEMA='$__db'"
    if [ -n "$__table" ]; then __sql="$__sql AND TABLE_NAME='$__table'"; fi
    __sql="$__sql GROUP BY TABLE_NAME, INDEX_NAME, NON_UNIQUE ORDER BY TABLE_NAME, INDEX_NAME"
  fi
  __out=$(mysql_query_table "$__sql") || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    if [ "$__unused" = "1" ]; then
      log_warn "SKIP: 无法读取 performance_schema 索引使用统计（权限不足或版本不支持）"
      if [ "$__json" = "1" ]; then printf '{"enabled":false,"rows":[]}\n'; fi
      return "$SK_PRECOND"
    fi
    return "$__rc"
  fi
  if [ "$__json" = "1" ]; then
    printf '%s\n' "$__out" | mysql_tsv_to_json
  else
    printf '%s\n' "$__out"
  fi
  return 0
}

mytb_cmd indexes "查看索引清单 / 未使用索引" "indexes DB [TABLE] [-i INSTANCE] [--unused] [--json]" \
  --group "巡检与诊断" --risk low
