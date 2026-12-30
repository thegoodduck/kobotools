#!/bin/sh
# ktmock's own test: a tiny app (selftest/kt_mocktest.koplugin) driven by selftest/uitest.lua, without
# and with the mock clock. Prints each run's summary; exits non-zero if either has errors.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
D="$ROOT/tools/ktmock/selftest"
rc=0
for clock in "" 60; do
    d="$(mktemp -d)"
    HOME="$d" KT_MOCK_DATA="$d" KT_MOCK_PLUGIN="$D/kt_mocktest.koplugin" KT_MOCK_SCRIPT="$D/uitest.lua" KT_MOCK_TIMER_CAP=200 \
        KT_MOCK_CLOCK="$clock" KT_MOCK_CLOCK_START=1767225600 timeout 60 luajit "$ROOT/tools/ktmock/ktmock.lua" mocktest "" 0 || rc=1
    rm -rf "$d"
done
exit $rc
