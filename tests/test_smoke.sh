#!/usr/bin/env bash
# 冒烟：CLI 基本面。离线可跑。
set -u
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/test_helper.sh"

ENTRY="$TEST_ROOT/bin/mysqltoolbox"
want=$(tr -d '[:space:]' <"$TEST_ROOT/VERSION")
out=$("$ENTRY" --version 2>/dev/null)
assert_eq "$want" "$out" "--version prints the project version"

assert_exit_code 0 "$ENTRY" --help
out=$("$ENTRY" --help 2>/dev/null)
for c in version doctor llms ai cheat extend embed api instance info ping health; do
  assert_contains "$out" "$c" "help lists command $c"
done
assert_exit_code 2 "$ENTRY" definitely-not-a-command
out=$("$ENTRY" cheat list 2>/dev/null)
assert_not_contains "$out" "[INFO]" "logs must not pollute stdout"
assert_exit_code 3 "$ENTRY" --interactive </dev/null
out=$("$ENTRY" version 2>/dev/null)
assert_contains "$out" "mysqltoolbox" "version output has program name"
assert_contains "$out" "api v" "version output has api version"
