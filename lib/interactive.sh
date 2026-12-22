#!/usr/bin/env bash
#
# interactive.sh —— 交互式前端。
#
# 原则：
#   1. 不重复实现业务。菜单只是「选命令 + 收参数」，最后派发给 cmd_* 函数。
#   2. 元数据驱动。分组、依赖、风险全部来自 registry，菜单自动跟着命令走。
#   3. 非交互环境明确拒绝（退出码 3），不假装能跑、不挂住等输入。
#   4. 高危动作（risk=high）必须显式确认，默认拒绝。
#
# 结构：
#   mytb_interactive       主循环
#   _mytb_menu_main        主菜单（分组）
#   _mytb_menu_group       组内命令
#   _mytb_run_interactive  命令页：元数据 → 参数 → 确认 → 派发
#   _mytb_repl             命令行 REPL：逐行读入 → 派发，直到 exit/quit

# ---------- 入口 ----------

# mytb_interactive —— 启动交互模式
# @exitcode 0 用户退出
# @exitcode 3 非交互环境（stdin 不是终端）
# @stability stable
mytb_interactive() {
  if [ ! -t 0 ]; then
    log_error "交互模式需要终端。直接执行请指定子命令，例如：mysqltoolbox health all"
    return "$SK_PRECOND"
  fi

  app_conf_load || true

  local __choice="" __rc=0
  while :; do
    _mytb_banner
    _mytb_menu_main
    if ! ask_choice __choice "请选择" "$(_mytb_main_choices)" "q" ""; then
      printf '\n'
      return 0
    fi
    case "$__choice" in
      q | Q)
        log_info "再见"
        return 0
        ;;
      c | C)
        # 命令行 REPL：循环读入直到 exit/quit，失败不带走整个会话
        _mytb_repl || true
        ;;
      *)
        __rc=0
        _mytb_menu_group "$(_mytb_group_at "$__choice")" || __rc=$?
        if [ "$__rc" -eq 10 ]; then
          log_info "再见"
          return 0
        fi
        ;;
    esac
  done
}

# ---------- 画面 ----------

_mytb_banner() {
  printf '\n'
  printf '════════════════════════════════════════════════════\n'
  printf '  MySQLToolbox  %s   主机: %s   %s\n' \
    "$(tr -d '[:space:]' <"$MYTB_HOME/VERSION" 2>/dev/null || echo dev)" \
    "$(uname -n 2>/dev/null || echo '?')" \
    "$(mysql_distro)"
  printf '  API v%s   命令 %s 个（含扩展 %s 个）\n' \
    "$MYTB_API_VERSION" \
    "${#MYTB_REG_NAME[@]}" \
    "$(_mytb_ext_count)"
  printf '════════════════════════════════════════════════════\n'
  return 0
}

_mytb_ext_count() {
  local __i=0 __n=0
  while [ "$__i" -lt "${#MYTB_REG_NAME[@]}" ]; do
    case "${MYTB_REG_ORIGIN[$__i]}" in
      ext:*) __n=$((__n + 1)) ;;
    esac
    __i=$((__i + 1))
  done
  printf '%s' "$__n"
}

# _mytb_main_choices —— 主菜单可选项串（给 ask_choice）
_mytb_main_choices() {
  local __g="" __n=0 __out=""
  while IFS= read -r __g; do
    [ -z "$__g" ] && continue
    if mytb_group_has "$__g"; then
      __n=$((__n + 1))
      __out="$__out|$__n"
    fi
  done < <(mytb_group_list)
  __out="$__out|c|q"
  printf '%s' "${__out#|}"
}

# _mytb_group_at N —— 第 N 个「有命令的」分组名
_mytb_group_at() {
  local __want=${1:-} __g="" __n=0
  while IFS= read -r __g; do
    [ -z "$__g" ] && continue
    if mytb_group_has "$__g"; then
      __n=$((__n + 1))
      if [ "$__n" = "$__want" ]; then
        printf '%s\n' "$__g"
        return 0
      fi
    fi
  done < <(mytb_group_list)
  return 1
}

# ---------- 主菜单 ----------

_mytb_menu_main() {
  local __g="" __n=0
  printf '\n'
  while IFS= read -r __g; do
    [ -z "$__g" ] && continue
    if mytb_group_has "$__g"; then
      __n=$((__n + 1))
      printf '  %s) %-12s %s 条\n' "$__n" "$__g" "$(mytb_cmd_list "$__g" | mysql_count_lines)"
    fi
  done < <(mytb_group_list)
  printf '  %s\n' "c) 命令行模式（逐条输入，exit 退出）"
  printf '  %s\n' "q) 退出"
  return 0
}

# ---------- 分组菜单 ----------

# _mytb_menu_group GROUP —— 显示组内命令并处理选择
_mytb_menu_group() {
  local __group=${1:-} __choice="" __names="" __name="" __n=0 __rc=0
  [ -z "$__group" ] && return 0

  # 这里主菜单的输出要在 ask_choice 之前打印，所以先画菜单
  while :; do
    printf '\n  【%s】\n' "$__group"
    __names=""
    __n=0
    while IFS= read -r __name; do
      [ -z "$__name" ] && continue
      __n=$((__n + 1))
      __names="$__names|$__n"
      printf '  %s) %-12s %s\n' "$__n" "$__name" "$(mytb_cmd_get "$__name" desc)"
    done < <(mytb_cmd_list "$__group")
    printf '  %s\n' "b) 返回"

    if ! ask_choice __choice "请选择" "${__names#|}|b|q" "b" ""; then
      return 0
    fi
    case "$__choice" in
      b | B) return 0 ;;
      q | Q) return 10 ;;
      *)
        # 只接受数字序号；ask_choice 之外再兜一道，避免脏输入进 sed
        if ! mysql_is_number "$__choice"; then
          log_warn "无效选择: ${__choice}"
          continue
        fi
        __name=$(mytb_cmd_list "$__group" | sed -n "${__choice}p")
        if [ -n "$__name" ]; then
          __rc=0
          _mytb_run_interactive "$__name" || __rc=$?
        fi
        ;;
    esac
  done
}

# ---------- 命令页 ----------

# _mytb_run_interactive NAME —— 展示元数据、收参数、确认、派发
_mytb_run_interactive() {
  local __name=${1:-} __usage="" __desc="" __risk="" __req="" __args=""
  local __rc=0

  [ -z "$__name" ] && return "$SK_USAGE"

  __desc=$(mytb_cmd_get "$__name" desc) || return $?
  __usage=$(mytb_cmd_get "$__name" usage) || return $?
  __risk=$(mytb_cmd_get "$__name" risk) || return $?
  __req=$(mytb_cmd_get "$__name" requires) || return $?

  printf '\n'
  printf '  ── %s ─────────────────────────────────\n' "$__name"
  printf '  %s\n' "$__desc"
  [ -n "$__usage" ] && printf '  用法: %s\n' "$__usage"
  [ -n "$__req" ] && printf '  依赖: %s\n' "$__req"
  printf '  风险: %s\n' "$__risk"
  printf '  ──────────────────────────────────────\n'

  # 依赖检查：缺工具直接说清楚，别跑到一半死
  if ! mytb_cmd_ready "$__name"; then
    log_warn "依赖不满足，仍可继续，但相关步骤会被跳过"
  fi

  if ! ask __args "参数（回车=默认，如: all -o /tmp/x）" "" ""; then
    return 0
  fi

  # 风险确认：high 默认拒绝；medium 默认拒绝但文案不同；low 也过一道（可回车跳过）
  case "$__risk" in
    high)
      if ! confirm "这是高危操作，确认执行 ${__name}？" n; then
        log_warn "已取消"
        return 0
      fi
      ;;
    medium)
      if ! confirm "将改动系统状态/文件，确认执行 ${__name}？" n; then
        log_warn "已取消"
        return 0
      fi
      ;;
    *)
      if ! confirm "执行 ${__name}？" y; then
        return 0
      fi
      ;;
  esac

  __rc=0
  # 菜单路径已做过风险确认（上面的 confirm）—— 告诉 mysql_confirm_danger
  # 跳过它的第一步 y/N，只留逐字输入，避免三连问
  MYTB_INTERACTIVE_CONFIRMED=1
  export MYTB_INTERACTIVE_CONFIRMED
  _mytb_dispatch "$__name" $__args || __rc=$?
  unset MYTB_INTERACTIVE_CONFIRMED
  if [ "$__rc" -eq 0 ]; then
    log_ok "$__name 完成"
  else
    log_warn "$__name 结束，退出码 $__rc"
  fi
  return "$__rc"
}

# ---------- 命令行 REPL ----------

# _mytb_repl —— 循环读入命令行并派发；exit/quit/q / EOF 返回
# 每条命令的失败只影响本轮，不结束会话。
# 用 read 而不是 ask：REPL 没有「默认值」语义，EOF（Ctrl-D）自然退出，
# 且管道输入也能跑（测试可注入命令序列）。提示符走 stderr，stdout 只给数据。
_mytb_repl() {
  local __line="" __rc=0
  printf '\n命令行模式（输入 help 查看命令，exit 退出）\n' >&2
  while :; do
    printf 'mysqltoolbox> ' >&2
    if ! IFS= read -r __line; then
      printf '\n' >&2
      return 0
    fi
    # 去首尾空白
    __line=$(printf '%s' "$__line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
    [ -z "$__line" ] && continue
    case "$__line" in
      exit | quit | q) return 0 ;;
      help)
        _mytb_repl_help
        continue
        ;;
    esac
    # shellcheck disable=SC2086
    set -- $__line
    __rc=0
    _mytb_dispatch_line "$@" || __rc=$?
    if [ "$__rc" -ne 0 ]; then
      log_warn "退出码 $__rc"
    fi
  done
}

# _mytb_repl_help —— REPL 内的 help：列命令名 + 描述
_mytb_repl_help() {
  local __i=0
  printf '%-14s %s\n' "COMMAND" "DESCRIPTION"
  while [ "$__i" -lt "${#MYTB_REG_NAME[@]}" ]; do
    printf '%-14s %s\n' "${MYTB_REG_NAME[$__i]}" "${MYTB_REG_DESC[$__i]}"
    __i=$((__i + 1))
  done
  printf '%-14s %s\n' "exit" "退出命令行模式"
  return 0
}

# _mytb_dispatch_line ARGS... —— 首参为命令名，校验存在后派发
_mytb_dispatch_line() {
  local __name=${1:-}
  if [ -z "$__name" ]; then
    return "$SK_USAGE"
  fi
  shift
  if ! mytb_cmd_get "$__name" desc >/dev/null 2>&1; then
    log_error "未知命令: ${__name}（help 查看列表）"
    return "$SK_USAGE"
  fi
  _mytb_dispatch "$__name" "$@"
  return $?
}

# _mytb_dispatch NAME ARGS... —— 按注册表找到 handler 并调用
_mytb_dispatch() {
  local __name=${1:-} __fn=""
  shift
  __fn=$(mytb_cmd_get "$__name" handler) || return "$?"
  if ! declare -F "$__fn" >/dev/null 2>&1; then
    log_error "命令 $__name 的处理函数不存在: $__fn"
    return "$SK_ERR"
  fi
  local __t0=$SECONDS __drc=0
  "$__fn" "$@" || __drc=$?
  # 菜单/REPL 里每条命令单独留痕（直接执行由 bin 记总账）
  mysql_op_log "$__name" "$__drc" "$((SECONDS - __t0))" "$*"
  return "$__drc"
}
