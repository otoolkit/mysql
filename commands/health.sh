#!/usr/bin/env bash
#
# health 子命令：配置/运行时/实例/在线健康巡检（--json 输出单行 JSON 汇总）。

_health_online() {
  local __inst=${1:-} __ro="" __role="" __expect=""
  if [ -z "$__inst" ]; then
    mysql_check_skip "尚未设置当前实例（mysqltoolbox instance use NAME）"
    return 0
  fi
  mysql_instance_load "$__inst" 2>/dev/null || {
    mysql_check_fail "实例配置不可用: $__inst"
    return 0
  }
  if ! mysql_client_available; then
    mysql_check_skip "未安装可用客户端，跳过在线检查（实例 ${__inst}）"
    return 0
  fi
  local __rc=0 __out=""
  __out=$(mysql_query_try rows "SELECT 1" 2>/dev/null) || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    mysql_check_fail "无法连接实例: ${__inst}（$MYTB_I_HOST:${MYTB_I_PORT}，rc=${__rc}）"
    return 0
  fi
  mysql_check_ok "实例连接正常: $__inst ($MYTB_I_HOST:$MYTB_I_PORT)"

  if mysql_probe_server 2>/dev/null; then
    mysql_check_ok "服务端版本: $MYTB_SRV_FLAVOR $MYTB_SRV_VERSION"
  else
    mysql_check_warn "无法读取服务端版本信息"
  fi

  __ro=$(mysql_query_try rows "SELECT @@read_only" 2>/dev/null) || __ro=""
  case "$__ro" in 1) __role="replica" ;; 0) __role="primary" ;; *) __role="" ;; esac
  if [ -n "$__role" ]; then
    mysql_check_ok "实例角色: ${__role}（read_only=${__ro}）"
    __expect=$(printf '%s' "${MYTB_I_ROLE:-}" | tr '[:upper:]' '[:lower:]')
    case "$__expect" in
      '') ;;
      primary | master | read-write | rw)
        if [ "$__role" = "primary" ]; then mysql_check_ok "角色与期望配置一致: $__expect"; else mysql_check_fail "角色与期望不一致: 期望 ${__expect}，实际 $__role"; fi
        ;;
      replica | slave | standby | read-only | ro)
        if [ "$__role" = "replica" ]; then mysql_check_ok "角色与期望配置一致: $__expect"; else mysql_check_fail "角色与期望不一致: 期望 ${__expect}，实际 $__role"; fi
        ;;
      *)
        mysql_check_warn "配置的期望角色无法识别: $__expect"
        ;;
    esac
  else
    mysql_check_warn "无法读取 @@read_only"
  fi

  local __ps=""
  __ps=$(mysql_query_try rows "SELECT @@performance_schema" 2>/dev/null) || __ps=""
  if [ "$__ps" = "1" ]; then
    mysql_check_ok "performance_schema 已开启"
  else
    mysql_check_warn "performance_schema 未开启或无法读取（摘要/锁诊断受限）"
  fi

  # 复制状态
  local __rout="" __rrc=0
  if mysql_version_ge 8 0 22 || mysql_version_ge 10 5 0; then
    __rout=$(mysql_query_try table "SHOW REPLICA STATUS" 2>/dev/null) || __rrc=$?
    if [ "$__rrc" -ne 0 ]; then __rrc=0; __rout=$(mysql_query_try table "SHOW SLAVE STATUS" 2>/dev/null) || __rrc=$?; fi
  else
    __rout=$(mysql_query_try table "SHOW SLAVE STATUS" 2>/dev/null) || __rrc=$?
    if [ "$__rrc" -ne 0 ]; then __rrc=0; __rout=$(mysql_query_try table "SHOW REPLICA STATUS" 2>/dev/null) || __rrc=$?; fi
  fi
  if [ "$__rrc" -ne 0 ]; then
    mysql_check_skip "无法读取复制状态（权限不足或版本不支持）"
  elif [ -n "$__rout" ] && declare -F _repl_parse >/dev/null 2>&1; then
    local __rows=""
    __rows=$(printf '%s\n' "$__rout" | _repl_parse)
    if [ -z "$__rows" ]; then
      if [ "$__role" = "replica" ]; then
        mysql_check_warn "实例为只读，但未检测到复制线程"
      else
        mysql_check_skip "未配置复制（主库或单机）"
      fi
    else
      local __lag_warn="" __ch="" __h="" __p="" __io="" __sql="" __lag=""
      local __x1="" __x2="" __x3="" __x4="" __x5="" __x6="" __x7="" __x8="" __x9=""
      __lag_warn=$(mysql_conf MYTB_REPL_LAG_WARN "60")
      mysql_is_number "$__lag_warn" || __lag_warn=60
      while IFS=$'\037' read -r __ch __h __p __io __sql __lag __x1 __x2 __x3 __x4 __x5 __x6 __x7 __x8 __x9; do
        [ -n "$__ch" ] || continue
        if [ "$__io" != "Yes" ] || [ "$__sql" != "Yes" ]; then
          mysql_check_fail "复制通道 $__ch 线程异常: IO=$__io SQL=$__sql"
        elif [ -z "$__lag" ]; then
          mysql_check_warn "复制通道 $__ch 延迟未知（Seconds_Behind 为 NULL）"
        elif [ "$__lag" -gt "$__lag_warn" ] 2>/dev/null; then
          mysql_check_warn "复制通道 $__ch 延迟 $__lag 秒（阈值 $__lag_warn 秒）"
        else
          mysql_check_ok "复制通道 $__ch 正常（延迟 $__lag 秒）"
        fi
      done < <(printf '%s\n' "$__rows" | tr $'\t' $'\037')
    fi
  else
    if [ "$__role" = "replica" ]; then
      mysql_check_warn "实例为只读，但未检测到复制线程"
    else
      mysql_check_skip "未配置复制（主库或单机）"
    fi
  fi

  # 长事务
  local __tx=""
  __tx=$(mysql_query_try rows "SELECT COUNT(*) FROM information_schema.INNODB_TRX WHERE TIMESTAMPDIFF(SECOND, trx_started, NOW()) > 60" 2>/dev/null) || __tx=""
  if [ -z "$__tx" ]; then
    mysql_check_skip "无法统计长事务"
  elif [ "$__tx" -gt 0 ] 2>/dev/null; then
    mysql_check_warn "存在运行超过 60 秒的事务: $__tx 个"
  else
    mysql_check_ok "无运行超过 60 秒的事务"
  fi

  # 锁等待
  local __locks=""
  __locks=$(mysql_query_try rows "SELECT COUNT(*) FROM performance_schema.data_lock_waits" 2>/dev/null) || __locks=""
  if [ -z "$__locks" ]; then
    __locks=$(mysql_query_try rows "SELECT COUNT(*) FROM information_schema.INNODB_LOCK_WAITS" 2>/dev/null) || __locks=""
  fi
  if [ -z "$__locks" ]; then
    mysql_check_skip "无法统计锁等待"
  elif [ "$__locks" -gt 0 ] 2>/dev/null; then
    mysql_check_warn "存在锁等待: $__locks 个"
  else
    mysql_check_ok "当前无锁等待"
  fi

  # 备份新鲜度
  local __root="" __f="" __latest=0 __mt=0 __inst_name="" __max_days="" __now=0 __age_days=0
  mysql_backup_root __root
  if [ -d "$__root" ]; then
    for __f in "$__root"/*/manifest.json; do
      [ -r "$__f" ] || continue
      __inst_name=$(mysql_manifest_get "$__f" instance)
      [ "$__inst_name" = "$MYTB_I_NAME" ] || continue
      __mt=$(mysql_file_mtime "$__f" 2>/dev/null) || continue
      if [ "$__mt" -gt "$__latest" ]; then __latest="$__mt"; fi
    done
  fi
  if [ "$__latest" -eq 0 ]; then
    mysql_check_skip "未找到该实例的备份记录（${__root}）"
  else
    __max_days=$(mysql_conf MYTB_BACKUP_MAX_AGE_DAYS "7")
    mysql_is_number "$__max_days" || __max_days=7
    __now=$(date +%s)
    __age_days=$((( __now - __latest ) / 86400))
    if [ "$__age_days" -gt "$__max_days" ]; then
      mysql_check_warn "最近备份已 $__age_days 天前（阈值 $__max_days 天）"
    else
      mysql_check_ok "最近备份时间: $__age_days 天前"
    fi
  fi
  return 0
}

cmd_health() {
  local __json=0 __scope="" __inst="" __rc=0 __h_dir="" __h_count=0 __h_log=""
  cli_opt_init
  cli_opt __json --json
  cli_opt __inst --instance -i 1
  cli_opts "$@" || return $?
  app_conf_load || return $?
  __scope=${SK_OPTS_LEFT[0]:-all}
  case "$__scope" in
    all | config | instance | runtime | online) ;;
    *) mysql_suggest_action "$__scope" all config instance runtime online; return "$SK_USAGE" ;;
  esac
  if [ "$__json" = "1" ]; then MYTB_CHECK_QUIET=1; export MYTB_CHECK_QUIET; fi
  mysql_check_begin "MySQL 健康巡检"

  case "$__scope" in
    all | config)
      if [ -n "${SHELLKIT_ROOT:-}" ] && [ -r "$SHELLKIT_ROOT/lib/bootstrap.sh" ]; then
        mysql_check_ok "shellkit 已加载: ${SHELLKIT_ROOT}"
      else
        mysql_check_fail "shellkit 未加载"
      fi
      if [ -f "${MYTB_ROOT:-$APP_ROOT}/VERSION" ]; then
        mysql_check_ok "工程版本文件存在: $(tr -d '[:space:]' <"${MYTB_ROOT:-$APP_ROOT}/VERSION" 2>/dev/null || printf '?')"
      else
        mysql_check_fail "缺少 VERSION 文件"
      fi
      ;;
  esac

  case "$__scope" in
    all | runtime)
      if mysql_client_available; then
        mysql_check_ok "客户端可用: $(mysql_client_bin 2>/dev/null || printf '?')"
      else
        mysql_check_skip "未安装可用客户端（离线环境下相关功能跳过）"
      fi
      __h_log=$(mysql_conf MYTB_LOG_DIR "${HOME}/.local/share/mysqltoolbox/logs")
      if [ -d "$__h_log" ] && [ -w "$__h_log" ]; then
        mysql_check_ok "日志目录可写: $__h_log"
      else
        mysql_check_warn "日志目录不可写: $__h_log"
      fi
      ;;
  esac

  case "$__scope" in
    all | instance | online)
      if [ "$__scope" != "online" ]; then
        __h_dir=$(mysql_instance_dir) || __h_dir=""
        if [ -d "$__h_dir" ]; then __h_count=$(find "$__h_dir" -maxdepth 1 -name '*.conf' 2>/dev/null | mysql_count_lines); fi
        if [ "$__h_count" -gt 0 ]; then
          mysql_check_ok "已注册实例配置: $__h_count 个"
        else
          mysql_check_skip "尚未注册实例（mysqltoolbox instance add NAME）"
        fi
      fi
      if [ -z "$__inst" ]; then __inst=$(mysql_instance_current 2>/dev/null || true); fi
      _health_online "$__inst"
      ;;
  esac

  mysql_check_end || __rc=$?
  if [ "$__json" = "1" ]; then mysql_check_summary_json; fi
  unset MYTB_CHECK_QUIET
  return "$__rc"
}

mytb_cmd health "健康巡检（配置/运行时/实例/在线，--json 单行汇总）" "health [all|config|instance|runtime|online] [-i INSTANCE] [--json]" \
  --group "巡检与诊断" --risk low
