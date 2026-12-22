#!/usr/bin/env bash
#
# innodb 子命令：InnoDB 引擎状态关键指标。

cmd_innodb() {
  local __inst="" __json=0 __raw="" __rc=0
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opts "$@" || return $?
  app_conf_load || return $?
  mysql_instance_load "$__inst" || return $?
  __raw=$(mysql_query_try raw "SHOW ENGINE INNODB STATUS") || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    log_warn "SKIP: 无法读取 InnoDB 状态（需要 PROCESS 权限）"
    if [ "$__json" = "1" ]; then printf '{"available":false}\n'; fi
    return "$SK_PRECOND"
  fi
  local __values=""
  __values=$(printf '%s\n' "$__raw" | awk '
    function clean(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
    /History list length/ { sub(/.*History list length/, "", $0); hist = clean($0) }
    /Buffer pool hit rate/ { sub(/.*Buffer pool hit rate/, "", $0); hit = clean($0) }
    /Pending normal aio reads/ { sub(/.*Pending normal aio reads:/, "", $0); aio = clean($0); sub(/[^0-9].*$/, "", aio) }
    /Pending flushes \(fsync\) log/ { sub(/.*log:/, "", $0); fsync = clean($0); sub(/[^0-9].*$/, "", fsync) }
    /Log sequence number/ && logseq == "" { sub(/.*Log sequence number/, "", $0); logseq = clean($0) }
    /Last checkpoint at/ { sub(/.*Last checkpoint at/, "", $0); chk = clean($0) }
    END {
      printf "history_list_length\t%s\n", hist
      printf "buffer_pool_hit_rate\t%s\n", hit
      printf "pending_normal_aio_reads\t%s\n", aio
      printf "pending_fsync_flushes\t%s\n", fsync
      printf "log_sequence_number\t%s\n", logseq
      printf "last_checkpoint_at\t%s\n", chk
    }
  ')
  if [ "$__json" = "1" ]; then
    local __keys="" __vals="" __k="" __v=""
    __keys=$(printf '%s\n' "$__values" | awk -F '\t' '{printf "%s\"%s\":\"%s\"", (NR>1?",":""), $1, $2}')
    printf '{"available":true,%s}\n' "$__keys"
  else
    printf '%s\n' "$__values" | awk -F '\t' '{printf "%s: %s\n", $1, $2}'
  fi
  return 0
}

mytb_cmd innodb "InnoDB 引擎状态关键指标" "innodb [-i INSTANCE] [--json]" \
  --group "性能与空间" --risk low
