#!/usr/bin/env bash
#
# cheat 子命令：离线命令速查。动作：list（默认）| show TOPIC

cmd_cheat() {
  local __action=""
  cli_opt_init
  cli_opts "$@" || return $?
  __action=${SK_OPTS_LEFT[0]:-list}
  case "$__action" in
    list) cheat_list ;;
    show)
      if [ -z "${SK_OPTS_LEFT[1]:-}" ]; then
        log_error "用法: mysqltoolbox cheat show <topic>"
        return "$SK_USAGE"
      fi
      cheat_show "${SK_OPTS_LEFT[1]}"
      ;;
    *)
      mysql_suggest_action "$__action" list show
      return "$SK_USAGE"
      ;;
  esac
  return $?
}

cheat_list() {
  cat <<'EOF'
sql        基础 SQL 与库表查看
locks      锁等待与长事务
replication 复制状态
backup     逻辑备份
perf       性能排查
EOF
  return 0
}

cheat_show() {
  local __topic=${1:-}
  case "$__topic" in
    sql)
      cat <<'EOF'
SHOW DATABASES;
SHOW TABLES;
SHOW CREATE TABLE t;
SELECT VERSION();
SHOW GLOBAL STATUS LIKE 'Threads%';
EOF
      ;;
    locks)
      cat <<'EOF'
SELECT * FROM performance_schema.data_lock_waits;
SELECT * FROM information_schema.innodb_trx ORDER BY trx_started;
SHOW ENGINE INNODB STATUS;
EOF
      ;;
    replication)
      cat <<'EOF'
SHOW REPLICA STATUS;
SHOW BINARY LOGS;
SELECT @@gtid_mode, @@server_uuid;
EOF
      ;;
    backup)
      cat <<'EOF'
mysqldump --single-transaction --routines --triggers db > db.sql
mysql db < db.sql
EOF
      ;;
    perf)
      cat <<'EOF'
SHOW GLOBAL STATUS LIKE 'Threads_connected';
SHOW PROCESSLIST;
SHOW VARIABLES LIKE 'max_connections';
EOF
      ;;
    *)
      mysql_suggest_action "$__topic" sql locks replication backup perf
      return "$SK_USAGE"
      ;;
  esac
  return 0
}

mytb_cmd cheat "离线命令速查" "cheat [list|show TOPIC]" \
  --group "收集与工具" --risk low
