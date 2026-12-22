#!/usr/bin/env bash
# 命令功能：离线只读命令、实例配置闭环、JSON 契约。
set -u
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/test_helper.sh"

ENTRY="$TEST_ROOT/bin/mysqltoolbox"
export HOME="$TEST_TMP_ROOT/home"
mkdir -p "$HOME"

out=$("$ENTRY" doctor 2>/dev/null)
assert_exit_code 0 "$ENTRY" doctor
assert_contains "$out" "自检汇总" "doctor prints summary"

out=$("$ENTRY" llms 2>/dev/null)
assert_contains "$out" "mysqltoolbox" "llms mentions project"

out=$("$ENTRY" ai commands 2>/dev/null)
assert_contains "$out" "instance" "ai commands has instance"
assert_contains "$out" "health" "ai commands has health"
out=$("$ENTRY" ai recipes 2>/dev/null)
assert_contains "$out" "mysqltoolbox" "ai recipes mentions project"
assert_exit_code 2 "$ENTRY" ai nonsense

out=$("$ENTRY" api 2>/dev/null)
assert_contains "$out" "API" "api prints API version"

out=$("$ENTRY" cheat list 2>/dev/null)
assert_contains "$out" "sql" "cheat list has first topic"
assert_exit_code 2 "$ENTRY" cheat show no-such-topic

assert_exit_code 0 "$ENTRY" instance list
assert_exit_code 2 "$ENTRY" instance no-such-action
assert_exit_code 0 "$ENTRY" instance add demo --host 127.0.0.1
out=$("$ENTRY" instance list 2>/dev/null)
assert_contains "$out" "demo" "instance list shows demo"
out=$("$ENTRY" instance show demo 2>/dev/null)
assert_contains "$out" "MYTB_" "instance show prints prefixed keys"
assert_exit_code 0 "$ENTRY" instance validate demo
assert_exit_code 0 "$ENTRY" instance use demo
out=$("$ENTRY" instance current 2>/dev/null)
assert_eq "demo" "$out" "instance current returns demo"
out=$("$ENTRY" info 2>/dev/null)
assert_contains "$out" "mysqltoolbox" "info has toolbox name"
assert_contains "$out" "instance: demo" "info shows current instance"

assert_exit_code 3 "$ENTRY" ping -i no-such-instance

out=$("$ENTRY" health --json 2>/dev/null)
assert_contains "$out" '"ok"' "health json has ok"
assert_contains "$out" '"skip"' "health json has skip"
assert_not_contains "$out" "[INFO]" "json stdout must not have logs"
rc=0
"$ENTRY" health >/dev/null 2>&1 || rc=$?
case "$rc" in
  0 | 1) ;;
  *) _fail "health returned $rc (want 0 or 1)" ;;
esac
assert_exit_code 2 "$ENTRY" health no-such-scope

assert_exit_code 3 "$ENTRY" instance remove demo
assert_exit_code 0 "$ENTRY" instance remove demo --yes
assert_exit_code 3 "$ENTRY" instance current
