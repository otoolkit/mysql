#!/usr/bin/env bash
#
# bootstrap.sh —— MySQLToolbox 基础层入口（给别人引用的唯一入口）。
# 只装配能力，不装配界面；公开 API（mysql_* / mytb_*）破坏性改动会升 MYTB_API_VERSION。

__mytb_self=${BASH_SOURCE[0]}
while [ -L "$__mytb_self" ]; do
  __mytb_linkdir=$(cd -P "$(dirname "$__mytb_self")" &>/dev/null && pwd)
  __mytb_self=$(readlink "$__mytb_self")
  case "$__mytb_self" in
    /*) ;;
    *) __mytb_self="$__mytb_linkdir/$__mytb_self" ;;
  esac
done
MYTB_ROOT="$(cd -P "$(dirname "$__mytb_self")/.." &>/dev/null && pwd)"
export MYTB_ROOT
unset __mytb_self __mytb_linkdir

MYTB_HOME="${MYTB_HOME:-$MYTB_ROOT}"
export MYTB_HOME

MYTB_API_VERSION=1
export MYTB_API_VERSION

. "$MYTB_ROOT/lib/find_shellkit.sh"
if ! load_shellkit "$MYTB_ROOT" "$MYTB_HOME"; then
  return 3 2>/dev/null || exit 3
fi

. "$MYTB_ROOT/lib/mysql.sh"
. "$MYTB_ROOT/lib/mysql_query.sh"
. "$MYTB_ROOT/lib/registry.sh"

if ! declare -F _t >/dev/null 2>&1; then
  _t() { printf '%s' "${1:-}"; }
fi
