#!/usr/bin/env bash
#
# mysql_query.sh —— MySQL 连接与只读查询辅助层。
#
# 约定：
#   - 凭证只通过 --defaults-extra-file=<file>（必须是第一个参数）传入
#   - 查询默认带 --batch；需要表头用 mysql_query_table，需要多行原文用 raw 变体
#   - 不把客户端错误里的内容当数据，错误一律走 log_*（stderr）
#   - Bash 3.2：不用关联数组 / nameref / mapfile

# ---------- 配置项 ----------

# mysql_dump_bin —— 解析逻辑备份工具：显式配置(MYTB_DUMP_BIN) > 与客户端配套的 dump 工具
# 客户端为 mariadb 时优先 mariadb-dump；其余情况 mysqldump 优先、mariadb-dump 兜底。
mysql_dump_bin() {
  local __b="" __client=""
  __b=$(mysql_conf MYTB_DUMP_BIN "")
  if [ -n "$__b" ]; then
    printf '%s\n' "$__b"
    return 0
  fi
  __client=$(mysql_client_bin)
  case "$(basename "$__client")" in
    *mariadb*)
      if os_has_cmd mariadb-dump; then
        printf 'mariadb-dump\n'
        return 0
      fi
      ;;
  esac
  if os_has_cmd mysqldump; then
    printf 'mysqldump\n'
    return 0
  fi
  if os_has_cmd mariadb-dump; then
    printf 'mariadb-dump\n'
    return 0
  fi
  printf 'mysqldump\n'
}

# mysql_dump_opt_supported OPT [BIN] —— 逻辑备份二进制是否支持某个选项
# 未知选项会让 mysqldump/mariadb-dump 直接报错退出，不能盲加（例如 MariaDB 不认
# MySQL 8 的 --set-gtid-purged / --column-statistics）。help 文本按二进制路径缓存，
# 同一进程只跑一次 --help；第二个参数缺省时用 mysql_dump_bin 的解析结果。
# 命中返回 0，未命中返回 1（不打印日志，调用方决定怎么用）。
mysql_dump_opt_supported() {
  local __opt=${1:-} __bin=${2:-}
  [ -n "$__opt" ] || return 1
  if [ -z "$__bin" ]; then
    __bin=$(mysql_dump_bin)
  fi
  [ -n "$__bin" ] || return 1
  if [ "${MYTB_DUMP_HELP_BIN:-}" != "$__bin" ]; then
    MYTB_DUMP_HELP=$("$__bin" --help 2>&1 || true)
    MYTB_DUMP_HELP_BIN=$__bin
  fi
  case "${MYTB_DUMP_HELP:-}" in
    *"$__opt"*) return 0 ;;
  esac
  return 1
}

mysql_connect_timeout() {
  local __t=""
  __t=$(mysql_conf MYTB_CONNECT_TIMEOUT "5")
  mysql_is_number "$__t" || __t=5
  printf '%s\n' "$__t"
}

mysql_query_timeout() {
  local __t=""
  __t=$(mysql_conf MYTB_QUERY_TIMEOUT "30")
  mysql_is_number "$__t" && [ "$__t" -gt 0 ] || __t=30
  printf '%s\n' "$__t"
}

# ---------- 实例解析 ----------

# mysql_instance_load [NAME] —— 解析实例（空则取当前实例），把配置写入 MYTB_I_*
# @exitcode 0 成功
# @exitcode 2 实例名非法 / 未指定
# @exitcode 3 实例不存在
mysql_instance_load() {
  local __name=${1:-} __file=""
  if [ -z "$__name" ]; then
    __name=$(mysql_instance_current 2>/dev/null) || __name=""
    if [ -z "$__name" ]; then
      log_error "未指定实例（用 -i NAME 或先 mysqltoolbox instance use NAME）"
      return "$SK_PRECOND"
    fi
  fi
  mysql_instance_valid_name "$__name" || {
    log_error "实例名非法: $__name"
    return "$SK_USAGE"
  }
  __file=$(mysql_instance_file "$__name") || {
    log_error "实例名非法: $__name"
    return "$SK_USAGE"
  }
  [ -r "$__file" ] || {
    log_error "实例不存在: $__name"
    return "$SK_PRECOND"
  }
  MYTB_I_NAME="$__name"
  MYTB_I_FILE="$__file"
  MYTB_I_ENGINE=$(mysql_profile_get "$__file" MYTB_ENGINE "mysql")
  MYTB_I_ENV=$(mysql_profile_get "$__file" MYTB_ENV "")
  MYTB_I_HOST=$(mysql_profile_get "$__file" MYTB_HOST "127.0.0.1")
  MYTB_I_PORT=$(mysql_profile_get "$__file" MYTB_PORT "3306")
  MYTB_I_USER=$(mysql_profile_get "$__file" MYTB_USER "")
  MYTB_I_DATABASE=$(mysql_profile_get "$__file" MYTB_DATABASE "")
  MYTB_I_CRED=$(mysql_profile_get "$__file" MYTB_CREDENTIAL_FILE "")
  MYTB_I_TLS=$(mysql_profile_get "$__file" MYTB_TLS_MODE "")
  MYTB_I_ROLE=$(mysql_profile_get "$__file" MYTB_EXPECTED_ROLE "")
  MYTB_I_DEPLOY=$(mysql_profile_get "$__file" MYTB_DEPLOYMENT "")
  return 0
}

# mysql_instance_is_loaded —— 当前进程里是否已有可用实例上下文
mysql_instance_is_loaded() {
  [ -n "${MYTB_I_NAME:-}" ] && [ -r "${MYTB_I_FILE:-}" ]
}

# _mysql_args_push ARG... —— 往全局 MYTB_CLIENT_ARGS 追加
_mysql_args_push() {
  local __a=""
  for __a in "$@"; do
    MYTB_CLIENT_ARGS[${#MYTB_CLIENT_ARGS[@]}]="$__a"
  done
  return 0
}

# mysql_client_args_build —— 按 MYTB_I_* 构造连接参数（不含查询模式与 -e）
# 结果放进 MYTB_CLIENT_ARGS，二进制名放进 MYTB_CLIENT_BIN。
# @exitcode 0 成功
# @exitcode 3 缺客户端或凭证文件不可读
mysql_client_args_build() {
  local __bin="" __cred=""
  MYTB_CLIENT_ARGS=()
  MYTB_CLIENT_BIN=""
  __bin=$(mysql_client_bin)
  os_has_cmd "$__bin" || {
    log_error "缺少客户端: $__bin"
    return "$SK_PRECOND"
  }
  MYTB_CLIENT_BIN="$__bin"
  __cred="${MYTB_I_CRED:-}"
  if [ -n "$__cred" ]; then
    [ -r "$__cred" ] || {
      log_error "凭证文件不可读: $__cred"
      return "$SK_PRECOND"
    }
    _mysql_args_push "--defaults-extra-file=$__cred"
  fi
  _mysql_args_push "-h" "${MYTB_I_HOST:-127.0.0.1}" "-P" "${MYTB_I_PORT:-3306}"
  if [ -n "${MYTB_I_USER:-}" ]; then
    _mysql_args_push "-u" "$MYTB_I_USER"
  fi
  if [ -n "${MYTB_I_TLS:-}" ]; then
    _mysql_args_push "--ssl-mode=${MYTB_I_TLS}"
  fi
  _mysql_args_push "--connect-timeout=$(mysql_connect_timeout)"
  return 0
}

# mysql_conn_args —— 构造可用于 mysql/mysqldump 的公共连接参数（包含 extra-file、host 等）
mysql_conn_args() {
  mysql_client_args_build
}

# ---------- 错误归类与 DSN 解析 ----------

# mysql_classify_error TEXT —— 把客户端 stderr 文本归成一类
# 输出一行：auth | database | network | timeout | other
# 调用方按类别给提示或映射退出码（network/timeout → SK_NET，其余 → SK_ERR）。
# 分类顺序：先超时（连接超时文案常同时含 "Can't connect"），再认证/库/网络。
mysql_classify_error() {
  local __txt=${1:-}
  case "$__txt" in
    *"timed out"* | *"Timeout"* | *"timeout expired"*)
      printf 'timeout\n'
      ;;
    *"Access denied"* | *"using password"* | *"not allowed to connect"* | *"authentication plugin"*)
      printf 'auth\n'
      ;;
    *"Unknown database"*)
      printf 'database\n'
      ;;
    *"Can't connect"* | *"Connection refused"* | *"Lost connection"* | \
    *"Unknown server host"* | *"Unknown MySQL server host"* | \
    *"Name or service not known"* | *"No route to host"* | \
    *"Network is unreachable"* | *"getaddrinfo"*)
      printf 'network\n'
      ;;
    *) printf 'other\n' ;;
  esac
  return 0
}

# mysql_dsn_parse DSN —— 解析 Go MySQL DSN（user:pass@tcp(host:port)/db?params）
# 成功时 stdout 输出一行 TAB 分隔：user<TAB>password<TAB>host<TAB>port<TAB>database
# 约定：
#   - 仅支持 tcp 形态（@unix(...) 等不支持，直接返回 1）
#   - 用户与口令以第一个 ':' 分隔，口令里允许再出现 ':' 或 '@'
#   - host 允许 IPv6 方括号写法（[::1]），输出时去掉括号
#   - 端口必须是 1-65535 的十进制数；库名同 MySQL 标识符上限（字母开头，≤64）
#   - 查询参数（?charset=...）不进结果
# 失败返回 1，不打印错误（是否提示、怎么提示由调用方决定）。
mysql_dsn_parse() {
  local __dsn=${1:-} __auth="" __rest="" __endpoint="" __db=""
  local __user="" __pass="" __host="" __port=""
  case "$__dsn" in
    *'@tcp('*')/'*) ;;
    *) return 1 ;;
  esac
  __auth=${__dsn%%'@tcp('*}
  __rest=${__dsn#*'@tcp('}
  __endpoint=${__rest%%)/*}
  __db=${__rest#*)/}
  __db=${__db%%\?*}
  case "$__auth" in
    *:*) ;;
    *) return 1 ;;
  esac
  __user=${__auth%%:*}
  __pass=${__auth#*:}
  case "$__endpoint" in
    '['*']':*)
      __host=${__endpoint%%']':*}
      __host=${__host#'['}
      __port=${__endpoint##*']':}
      ;;
    *:*)
      __host=${__endpoint%:*}
      __port=${__endpoint##*:}
      ;;
    *) return 1 ;;
  esac
  case "$__port" in
    '' | *[!0-9]*) return 1 ;;
  esac
  [ "$__port" -ge 1 ] && [ "$__port" -le 65535 ] || return 1
  [ -n "$__user" ] && [ -n "$__host" ] && [ -n "$__db" ] || return 1
  case "$__db" in
    [!A-Za-z]* | *[!A-Za-z0-9_]*) return 1 ;;
  esac
  [ "${#__db}" -le 64 ] || return 1
  printf '%s\t%s\t%s\t%s\t%s\n' "$__user" "$__pass" "$__host" "$__port" "$__db"
  return 0
}

# ---------- SQL 执行 ----------

# _mysql_run MODE SQL QUIET —— 实际执行；MODE: rows|table|raw|table_raw
# 输出先写临时文件再回放，保持 stdout 纯净与错误可控。
_mysql_run() {
  local __mode=${1:-rows} __sql=${2:-} __quiet=${3:-0}
  local __timeout=0 __errf="" __outf="" __rc=0 __line="" __allerr="" __mapped=0
  mysql_client_args_build || return $?
  _mysql_args_push "--batch"
  case "$__mode" in
    rows) _mysql_args_push "--skip-column-names" ;;
    table) ;;
    raw) _mysql_args_push "--raw" "--skip-column-names" ;;
    table_raw) _mysql_args_push "--raw" ;;
  esac
  _mysql_args_push "-e" "$__sql"

  __errf=$(mktemp "${TMPDIR:-/tmp}/mytb-err.XXXXXX" 2>/dev/null) || __errf="/dev/null"
  __outf=$(mktemp "${TMPDIR:-/tmp}/mytb-out.XXXXXX" 2>/dev/null) || __outf="/dev/null"
  __timeout=$(mysql_query_timeout)
  if [ "$__timeout" -gt 0 ]; then
    run_timeout "$__timeout" "$MYTB_CLIENT_BIN" "${MYTB_CLIENT_ARGS[@]}" </dev/null >"$__outf" 2>"$__errf" || __rc=$?
  else
    "$MYTB_CLIENT_BIN" "${MYTB_CLIENT_ARGS[@]}" </dev/null >"$__outf" 2>"$__errf" || __rc=$?
  fi

  if [ "$__rc" -ne 0 ]; then
    if [ "$__quiet" != "1" ]; then
      if [ -s "$__errf" ]; then
        while IFS= read -r __line; do
          [ -n "$__line" ] && log_error "mysql: $__line"
        done <"$__errf"
      fi
      log_error "MySQL 查询失败（实例 ${MYTB_I_NAME:-?}，rc=${__rc}）"
    fi
    __allerr=$(cat "$__errf" 2>/dev/null || printf '')
    if [ "$__rc" -eq 124 ]; then
      __mapped=$SK_NET
    else
      case "$(mysql_classify_error "$__allerr")" in
        network | timeout) __mapped=$SK_NET ;;
        *) __mapped=$SK_ERR ;;
      esac
    fi
    [ "$__errf" != "/dev/null" ] && rm -f "$__errf"
    [ "$__outf" != "/dev/null" ] && rm -f "$__outf"
    return "$__mapped"
  fi
  if [ -s "$__outf" ]; then
    while IFS= read -r __line || [ -n "$__line" ]; do
      printf '%s\n' "$__line"
    done <"$__outf"
  fi
  [ "$__errf" != "/dev/null" ] && rm -f "$__errf"
  [ "$__outf" != "/dev/null" ] && rm -f "$__outf"
  return 0
}

# mysql_query_rows SQL —— 无表头 TSV（值里的制表符/换行按 mysql batch 规则转义）
mysql_query_rows() { _mysql_run rows "${1:-}" 0; }

# mysql_query_table SQL —— 带表头 TSV
mysql_query_table() { _mysql_run table "${1:-}" 0; }

# mysql_query_raw SQL —— 无表头原文（用于 SHOW CREATE TABLE / ENGINE STATUS）
mysql_query_raw() { _mysql_run raw "${1:-}" 0; }

# mysql_query_table_raw SQL —— 带表头原文（多行字段保留换行）
mysql_query_table_raw() { _mysql_run table_raw "${1:-}" 0; }

# mysql_query_try MODE SQL —— 探测用：失败不打印错误；返回原 rc
mysql_query_try() { _mysql_run "${1:-rows}" "${2:-}" 1; }

# mysql_scalar SQL —— 取首行首列值（没有结果输出空，rc 0）
mysql_scalar() {
  local __out="" __rc=0
  __out=$(mysql_query_rows "${1:-}") || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    return "$__rc"
  fi
  __out=${__out%%$'\n'*}
  __out=${__out%%$'\t'*}
  printf '%s\n' "$__out"
  return 0
}

# ---------- 服务端探测与版本能力 ----------

# mysql_probe_server —— 查询并缓存版本/发行版信息到 MYTB_SRV_*
# 依赖当前已加载实例（mysql_instance_load）。
mysql_probe_server() {
  local __out="" __rc=0 __ver="" __comment="" __flavor="" __nums=""
  if [ "${MYTB_PROBE_INSTANCE:-}" = "${MYTB_I_NAME:-}" ] && [ -n "${MYTB_SRV_VERSION:-}" ]; then
    return 0
  fi
  __out=$(mysql_query_rows "SELECT VERSION(), @@version_comment") || __rc=$?
  if [ "$__rc" -ne 0 ]; then
    return "$__rc"
  fi
  IFS=$'\t' read -r __ver __comment <<EOF
$__out
EOF
  case "$__ver $__comment" in
    *[Mm]aria[Dd][Bb]*) __flavor="mariadb" ;;
    *[Pp]ercona*) __flavor="percona" ;;
    *) __flavor="mysql" ;;
  esac
  __nums=$(printf '%s' "$__ver" | awk -F'[.-]' '{printf "%s %s %s", $1+0, $2+0, $3+0}')
  MYTB_SRV_VERSION="$__ver"
  MYTB_SRV_COMMENT="$__comment"
  MYTB_SRV_FLAVOR="$__flavor"
  MYTB_SRV_VER_MAJOR=$(printf '%s' "$__nums" | awk '{print $1}')
  MYTB_SRV_VER_MINOR=$(printf '%s' "$__nums" | awk '{print $2}')
  MYTB_SRV_VER_PATCH=$(printf '%s' "$__nums" | awk '{print $3}')
  MYTB_PROBE_INSTANCE="$MYTB_I_NAME"
  return 0
}

# mysql_version_ge MAJOR MINOR PATCH —— 服务端版本 >= 给定版本
mysql_version_ge() {
  local __a=0 __b=0 __c=0
  [ -n "${MYTB_SRV_VER_MAJOR:-}" ] || return 1
  __a=${1:-0}
  __b=${2:-0}
  __c=${3:-0}
  if [ "$MYTB_SRV_VER_MAJOR" -gt "$__a" ] 2>/dev/null; then return 0; fi
  if [ "$MYTB_SRV_VER_MAJOR" -lt "$__a" ] 2>/dev/null; then return 1; fi
  if [ "$MYTB_SRV_VER_MINOR" -gt "$__b" ] 2>/dev/null; then return 0; fi
  if [ "$MYTB_SRV_VER_MINOR" -lt "$__b" ] 2>/dev/null; then return 1; fi
  if [ "$MYTB_SRV_VER_PATCH" -ge "$__c" ] 2>/dev/null; then return 0; fi
  return 1
}

# ---------- 输入校验与 SQL 片段 ----------

# mysql_ident_ok VALUE —— 允许库名/表名常见字符（含中文）；拒绝引号、反引号、反斜杠、分号、空白
mysql_ident_ok() {
  local __v=${1:-}
  [ -n "$__v" ] || return 1
  case "$__v" in *'`'* | *'\'* | *";"* | *"'"* | *'"'* | *[[:space:]]* | *[[:cntrl:]]*) return 1 ;; esac
  return 0
}

# mysql_like_ok PATTERN —— LIKE 模式只允许字母数字、下划线、百分号、短横、点
mysql_like_ok() {
  case "${1:-}" in
    '' | *[!A-Za-z0-9_%.-]*) return 1 ;;
  esac
  return 0
}

# mysql_bt IDENT —— 反引号包裹（调用前先用 mysql_ident_ok 校验）
mysql_bt() {
  printf '`%s`' "${1:-}"
}

# mysql_quote_single TEXT —— 单引号字面量（调用前先校验，避免注入）
mysql_quote_single() {
  printf "'%s'" "${1:-}"
}

# mysql_mask_sql [MAX] —— stdin 逐行脱敏：去掉引号字面量、折叠空白、截断
mysql_mask_sql() {
  local __max=${1:-120}
  mysql_is_number "$__max" || __max=120
  tr '\n\r\t' '   ' | sed -E "s/'[^']*'/'?'/g; s/\"[^\"]*\"/\"?\"/g" | awk -v m="$__max" '{ gsub(/[ ]+/, " "); if (length($0) > m) print substr($0, 1, m) "..."; else print }'
}

# ---------- JSON 辅助 ----------

# mysql_tsv_to_json —— 从 stdin 读带表头 TSV，输出 JSON 对象数组（单行）
mysql_tsv_to_json() {
  awk -F '\t' '
    function esc(s) {
      gsub(/\\/, "\\\\", s)
      gsub(/"/, "\\\"", s)
      gsub(/\r/, " ", s)
      gsub(/\n/, " ", s)
      return s
    }
    NR == 1 {
      n = NF
      for (i = 1; i <= NF; i++) h[i] = $i
      printf "["
      next
    }
    {
      if (count++ > 0) printf ","
      printf "{"
      for (i = 1; i <= n; i++) {
        v = (i <= NF ? $i : "")
        if (i > 1) printf ","
        printf "\"%s\":\"%s\"", esc(h[i]), esc(v)
      }
      printf "}"
    }
    END { printf "]\n" }
  '
}

# mysql_tsv_lines_to_json —— 从 stdin 读无表头 TSV，KEY1 KEY2 ... 作为字段名
mysql_tsv_lines_to_json() {
  local __keys="$*"
  awk -F '\t' -v keys="$__keys" '
    function esc(s) {
      gsub(/\\/, "\\\\", s)
      gsub(/"/, "\\\"", s)
      gsub(/\r/, " ", s)
      gsub(/\n/, " ", s)
      return s
    }
    BEGIN {
      n = split(keys, h, " ")
      printf "["
    }
    {
      if (count++ > 0) printf ","
      printf "{"
      for (i = 1; i <= n; i++) {
        v = (i <= NF ? $i : "")
        if (i > 1) printf ","
        printf "\"%s\":\"%s\"", h[i], esc(v)
      }
      printf "}"
    }
    END { printf "]\n" }
  '
}

# mysql_manifest_get FILE KEY —— 从单层 pretty JSON 清单里取字符串/数字值
mysql_manifest_get() {
  local __f=${1:-} __k=${2:-}
  [ -r "$__f" ] || return 1
  awk -v k="$__k" '
    index($0, "\"" k "\":") {
      line = $0
      sub(/^[^:]*:[ ]*/, "", line)
      sub(/,$/, "", line)
      gsub(/^"|"$/, "", line)
      print line
      exit
    }
  ' "$__f"
}

# mysql_sha256_file FILE —— 输出十六进制摘要；无工具时输出空并返回 1
mysql_sha256_file() {
  local __f=${1:-} __out=""
  [ -r "$__f" ] || return 1
  if os_has_cmd sha256sum; then
    __out=$(sha256sum "$__f" 2>/dev/null) || return 1
  elif os_has_cmd shasum; then
    __out=$(shasum -a 256 "$__f" 2>/dev/null) || return 1
  else
    return 1
  fi
  printf '%s\n' "${__out%% *}"
  return 0
}

# mysql_file_size FILE —— 字节数
mysql_file_size() {
  local __f=${1:-} __s=""
  [ -r "$__f" ] || return 1
  __s=$(wc -c <"$__f" 2>/dev/null | tr -d '[:space:]') || return 1
  mysql_is_number "$__s" || return 1
  printf '%s\n' "$__s"
  return 0
}

# mysql_file_mtime FILE —— 文件修改时间（epoch 秒）
mysql_file_mtime() {
  local __f=${1:-} __m=""
  [ -r "$__f" ] || return 1
  __m=$(stat -f '%m' "$__f" 2>/dev/null) || __m=$(stat -c '%Y' "$__f" 2>/dev/null) || return 1
  mysql_is_number "$__m" || return 1
  printf '%s\n' "$__m"
  return 0
}

# mysql_safe_name TEXT —— 仅保留 [A-Za-z0-9._-]，其余替换为 _（用于备份文件/目录名）
mysql_safe_name() {
  printf '%s' "${1:-}" | tr -c 'A-Za-z0-9._-' '_' | sed 's/^_*//; s/_*$//'
}
