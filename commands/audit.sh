#!/usr/bin/env bash
#
# audit 子命令：账号与关键安全配置审计（只读；--json 输出单行汇总）。

_audit_accounts() {
  local __out="" __rc=0 __anon_flag="" __host="" __user="" __plugin=""
  __out=$(mysql_query_try rows "SELECT IF(User='',1,0) AS ANON, Host, IFNULL(User,'') AS USER_NAME, IFNULL(plugin,'') AS PLUGIN FROM mysql.user ORDER BY User, Host" 2>/dev/null) || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    __rc=0
    __out=$(mysql_query_try rows "SELECT IF(User='',1,0) AS ANON, Host, IFNULL(User,'') AS USER_NAME FROM mysql.user ORDER BY User, Host" 2>/dev/null) || __rc=$?
  fi
  if [ "$__rc" -ne 0 ]; then
    mysql_check_skip "无法读取 mysql.user（权限不足或视图不存在）"
    return 0
  fi
  local __anon=0 __root_remote=0 __wild=0 __native=0 __total=0 __seen_plugin=0
  local __examples=""
  while IFS=$'\037' read -r __anon_flag __host __user __plugin; do
    [ -n "$__host" ] || [ -n "$__user" ] || [ -n "$__anon_flag" ] || continue
    __total=$((__total + 1))
    if [ "$__anon_flag" = "1" ] || [ -z "$__user" ]; then
      __anon=$((__anon + 1))
      if [ "$__anon" -le 3 ]; then __examples="$__examples $__host"; fi
    fi
    if [ "$__user" = "root" ]; then
      case "$__host" in
        localhost | 127.0.0.1 | ::1) ;;
        *) __root_remote=$((__root_remote + 1)) ;;
      esac
    fi
    if [ "$__host" = "%" ]; then __wild=$((__wild + 1)); fi
    if [ -n "$__plugin" ]; then
      __seen_plugin=1
      if [ "$__plugin" = "mysql_native_password" ]; then __native=$((__native + 1)); fi
    fi
  done < <(printf '%s\n' "$__out" | tr $'\t' $'\037')
  if [ "$__total" -eq 0 ]; then
    mysql_check_skip "mysql.user 中未读取到账号"
    return 0
  fi
  if [ "$__anon" -gt 0 ]; then
    mysql_check_fail "存在匿名账号: $__anon 个（Host:${__examples}）"
  else
    mysql_check_ok "无匿名账号"
  fi
  if [ "$__root_remote" -gt 0 ]; then
    mysql_check_fail "存在可远程登录的 root 账号: $__root_remote 个"
  else
    mysql_check_ok "root 仅允许本地登录"
  fi
  if [ "$__wild" -gt 0 ]; then
    mysql_check_warn "存在 Host=% 的通配账号: $__wild 个"
  else
    mysql_check_ok "无 Host=% 通配账号"
  fi
  if [ "$__seen_plugin" = "1" ]; then
    if [ "$__native" -gt 0 ]; then
      mysql_check_warn "存在使用 mysql_native_password 的账号: $__native 个"
    else
      mysql_check_ok "未发现 mysql_native_password 账号"
    fi
  else
    mysql_check_skip "未读取到认证插件列，跳过弱认证插件检查"
  fi
  return 0
}

_audit_config() {
  local __out="" __rc=0 __name="" __val=""
  local __seen_any=0 __seen_local=0 __seen_secure=0 __seen_ssl=0 __seen_tls=0
  local __seen_secure_transport=0 __seen_skip_dns=0 __seen_bind=0 __seen_auth=0 __seen_general=0
  local __local="" __secure="" __ssl="" __tls="" __transport="" __skip_dns="" __bind="" __auth="" __general=""
  __out=$(mysql_query_try rows "SHOW GLOBAL VARIABLES WHERE Variable_name IN ('local_infile','secure_file_priv','have_ssl','tls_version','require_secure_transport','skip_name_resolve','bind_address','default_authentication_plugin','general_log')" 2>/dev/null) || __rc=$?
  if [ "$__rc" -ne 0 ] || [ -z "$__out" ]; then
    mysql_check_skip "无法读取安全配置变量（权限不足或版本差异）"
    return 0
  fi
  while IFS=$'\037' read -r __name __val; do
    case "$__name" in
      local_infile) __local="$__val"; __seen_local=1 ;;
      secure_file_priv) __secure="$__val"; __seen_secure=1 ;;
      have_ssl) __ssl="$__val"; __seen_ssl=1 ;;
      tls_version) __tls="$__val"; __seen_tls=1 ;;
      require_secure_transport) __transport="$__val"; __seen_secure_transport=1 ;;
      skip_name_resolve) __skip_dns="$__val"; __seen_skip_dns=1 ;;
      bind_address) __bind="$__val"; __seen_bind=1 ;;
      default_authentication_plugin) __auth="$__val"; __seen_auth=1 ;;
      general_log) __general="$__val"; __seen_general=1 ;;
    esac
    __seen_any=1
  done < <(printf '%s\n' "$__out" | tr $'\t' $'\037')
  if [ "$__seen_any" != "1" ]; then
    mysql_check_skip "未返回安全配置变量，跳过配置基线检查"
    return 0
  fi
  if [ "$__seen_local" = "1" ]; then
    case "$__local" in
      ON | on | 1) mysql_check_fail "local_infile 已开启（允许 SQL 读取本地文件）" ;;
      *) mysql_check_ok "local_infile 已关闭" ;;
    esac
  else
    mysql_check_skip "未读取到 local_infile"
  fi
  if [ "$__seen_secure" = "1" ]; then
    case "$__secure" in
      '' | NULL | null) mysql_check_fail "secure_file_priv 为空（允许任意路径导入/导出）" ;;
      *) mysql_check_ok "secure_file_priv=$__secure" ;;
    esac
  else
    mysql_check_skip "未读取到 secure_file_priv"
  fi
  if [ "$__seen_ssl" = "1" ]; then
    case "$__ssl" in
      YES | yes) mysql_check_ok "SSL 可用（have_ssl=${__ssl}）" ;;
      *) mysql_check_warn "SSL 未启用或不可用（have_ssl=${__ssl}）" ;;
    esac
  else
    mysql_check_skip "未读取到 have_ssl"
  fi
  if [ "$__seen_tls" = "1" ]; then
    case "$__tls" in
      *TLSv1.0* | *TLSv1.1* | TLSv1 | '') mysql_check_warn "TLS 版本偏旧: $__tls" ;;
      *) mysql_check_ok "TLS 版本: $__tls" ;;
    esac
  else
    mysql_check_skip "未读取到 tls_version"
  fi
  if [ "$__seen_secure_transport" = "1" ]; then
    case "$__transport" in
      ON | on | 1) mysql_check_ok "已强制加密传输（require_secure_transport=${__transport}）" ;;
      *) mysql_check_warn "未强制加密传输（require_secure_transport=${__transport}）" ;;
    esac
  else
    mysql_check_skip "未读取到 require_secure_transport"
  fi
  if [ "$__seen_skip_dns" = "1" ]; then
    case "$__skip_dns" in
      ON | on | 1) mysql_check_ok "skip_name_resolve 已开启" ;;
      *) mysql_check_warn "skip_name_resolve 未开启（存在 DNS 反查风险）" ;;
    esac
  else
    mysql_check_skip "未读取到 skip_name_resolve"
  fi
  if [ "$__seen_bind" = "1" ]; then
    case "$__bind" in
      '*' | 0.0.0.0 | ::) mysql_check_warn "bind_address 监听所有地址: $__bind" ;;
      *) mysql_check_ok "bind_address=$__bind" ;;
    esac
  else
    mysql_check_skip "未读取到 bind_address"
  fi
  if [ "$__seen_auth" = "1" ]; then
    case "$__auth" in
      mysql_native_password) mysql_check_warn "默认认证插件为 mysql_native_password" ;;
      *) mysql_check_ok "默认认证插件: $__auth" ;;
    esac
  else
    mysql_check_skip "未读取到 default_authentication_plugin"
  fi
  if [ "$__seen_general" = "1" ]; then
    case "$__general" in
      ON | on | 1) mysql_check_warn "general_log 已开启（会记录全部 SQL，注意敏感信息）" ;;
      *) mysql_check_ok "general_log 已关闭" ;;
    esac
  else
    mysql_check_skip "未读取到 general_log"
  fi
  return 0
}

cmd_audit() {
  local __inst="" __json=0 __rc=0 __conn_rc=0 __out=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __json --json
  cli_opts "$@" || return $?
  app_conf_load || return $?
  if [ -z "$__inst" ]; then
    __inst=$(mysql_instance_current 2>/dev/null) || {
      log_error "未指定实例（用 -i NAME 或先 mysqltoolbox instance use NAME）"
      return "$SK_PRECOND"
    }
  fi
  mysql_instance_load "$__inst" || return $?
  if [ "$__json" = "1" ]; then MYTB_CHECK_QUIET=1; export MYTB_CHECK_QUIET; fi
  mysql_check_begin "MySQL 安全审计"

  if ! mysql_client_available; then
    mysql_check_skip "未安装可用客户端，跳过在线审计"
  else
    __out=$(mysql_query_try rows "SELECT 1" 2>/dev/null) || __conn_rc=$?
    if [ "$__conn_rc" -ne 0 ]; then
      mysql_check_fail "无法连接实例: ${__inst}（$MYTB_I_HOST:${MYTB_I_PORT}，rc=${__conn_rc}）"
    else
      mysql_check_ok "实例连接正常: $__inst ($MYTB_I_HOST:$MYTB_I_PORT)"
      if mysql_probe_server 2>/dev/null; then
        mysql_check_ok "服务端版本: $MYTB_SRV_FLAVOR $MYTB_SRV_VERSION"
      else
        mysql_check_skip "无法读取服务端版本"
      fi
      _audit_accounts
      _audit_config
    fi
  fi

  mysql_check_end || __rc=$?
  if [ "$__json" = "1" ]; then mysql_check_summary_json; fi
  unset MYTB_CHECK_QUIET
  return "$__rc"
}

mytb_cmd audit "安全审计（账号风险与关键配置基线，--json 单行汇总）" "audit [-i INSTANCE] [--json]" \
  --group "安全审计" --risk low
