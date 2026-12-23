#!/bin/sh
# Run as root inside the test VM, in a directory containing the built files.
set -eu
cd "$(dirname "$0")/.."
[ "$(grep -c '^processor' /proc/cpuinfo)" -ge 2 ]
[ ! -d /sys/module/sbpipe ]
tmp=$(mktemp -d)
marker="sbpipe-suite-start-$$"
# Capture the kernel stream while the cases run, including rapid bursts.
cat /dev/kmsg > "$tmp/live" &
monitor=$!
printf '<6>%s\n' "$marker" > /dev/kmsg
case_id=TC01
finish() {
    rc=$?
    trap - EXIT
    if [ "$rc" -ne 0 ]; then echo "FAIL $case_id (exit=$rc)"; fi
    if [ -d /sys/module/sbpipe_buggy ]; then rmmod sbpipe_buggy || rc=1; fi
    if [ -d /sys/module/sbpipe ]; then rmmod sbpipe || rc=1; fi
    monitor_ok=1
    kill -0 "$monitor" 2>/dev/null || monitor_ok=0
    kill "$monitor" 2>/dev/null || :
    wait "$monitor" 2>/dev/null || :
    dmesg > "$tmp/kernel" || rc=1
    if [ "$monitor_ok" -ne 1 ] || ! grep -Fq "$marker" "$tmp/kernel"; then
        echo "FAIL TC20: kernel log incomplete"; rc=1
    elif { sed -n "/$marker/,$ p" "$tmp/live"; sed -n "/$marker/,$ p" "$tmp/kernel"; } | grep -Ei 'Oops:|BUG:|\bWARNING\b|kernel panic|general protection fault|blocked for more than|soft lockup|KASAN:|UBSAN:|possible circular locking'; then
        echo "FAIL TC20"; rc=1
    else
        echo "PASS TC20"
    fi
    if [ "$rc" -eq 0 ]; then echo "SUMMARY 20/20 PASS"; fi
    rm -rf "$tmp"
    exit "$rc"
}
trap finish EXIT
nodes_ready() {
    i=0
    until [ -c /dev/sbpipe0 ] && [ -c /dev/sbpipe1 ]; do
        i=$((i + 1)); [ "$i" -lt 50 ] || return 1; sleep 0.1
    done
}
removed() {
    i=0
    while [ -e /dev/sbpipe0 ] || [ -e /dev/sbpipe1 ]; do
        i=$((i + 1)); [ "$i" -lt 50 ] || return 1; sleep 0.1
    done
    [ ! -e /sys/class/sbpipe ] && [ ! -e /sys/module/sbpipe ] && [ ! -e /sys/module/sbpipe_buggy ] &&
        ! grep -q ' sbpipe$' /proc/devices
}
[ "$(uname -m)" = x86_64 ]
case "$(uname -r)" in 7.0.*-generic) ;; *) exit 1 ;; esac
[ -s logs/build.log ]
if grep -Ei '(^|[[:space:]])warning:' logs/build.log; then exit 1; fi
echo 'PASS TC01'

case_id=TC02
insmod ./driver/sbpipe.ko
nodes_ready
major=$(awk '$2 == "sbpipe" {print $1}' /proc/devices)
[ -n "$major" ] && [ "$major" -gt 0 ] || exit 1
for minor in 0 1; do
    [ "$(cat "/sys/class/sbpipe/sbpipe$minor/dev")" = "$major:$minor" ]
    [ "$(stat -c '%t:%T' "/dev/sbpipe$minor")" = "$(printf '%x:%x' "$major" "$minor")" ]
done
rmmod sbpipe
removed
echo 'PASS TC02'
insmod ./driver/sbpipe.ko capacity=131
nodes_ready
for case_id in TC03 TC04 TC05 TC06 TC07 TC08 TC09 TC10 TC11 TC12 TC13 TC14 TC15 TC16; do
    ./tests/test_suite "$case_id"
    if [ "$case_id" = TC15 ]; then
        exec 3</dev/sbpipe1
        if rmmod sbpipe; then exit 1; fi
        exec 3<&-
        rmmod sbpipe
        removed
        insmod ./driver/sbpipe.ko capacity=131
        nodes_ready
    fi
    echo "PASS $case_id"
done
case_id=TC17
./tests/test_stress
echo "PASS TC17"
case_id=TC18
rmmod sbpipe
removed
insmod ./driver/sbpipe_buggy.ko capacity=131
nodes_ready
if ./tests/test_suite TC05 > "$tmp/mutant" 2>&1; then
    echo 'Mutant survived TC05'; exit 1
else
    status=$?
fi
echo "TC18 mutant TC05 exit=$status"
cat "$tmp/mutant"
[ "$status" = 1 ]
grep -q 'FAIL TC05 .*read(r, buf, 1).*errno=110' "$tmp/mutant"
rmmod sbpipe_buggy
removed
insmod ./driver/sbpipe.ko capacity=131
nodes_ready
./tests/test_suite TC05
echo 'PASS TC18 (TC05 normal=0 mutant=1 restored=0)'

case_id=TC19
rmmod sbpipe
removed
for bad in 0 63; do
    if insmod ./driver/sbpipe.ko "capacity=$bad"; then exit 1; fi
    removed
done
for cap in 4096 64 65 127 4093; do
    if [ "$cap" = 4096 ]; then insmod ./driver/sbpipe.ko; else insmod ./driver/sbpipe.ko "capacity=$cap"; fi
    nodes_ready
    [ "$(cat /sys/module/sbpipe/parameters/capacity)" = "$cap" ]
    ./tests/test_suite TC19 "$cap"
    echo "capacity=$cap OK"
    rmmod sbpipe
    removed
done
echo 'PASS TC19'
case_id=TC20
