#!/usr/bin/env bash
# Host entry point. All module operations take place in a disposable guest.
set -euo pipefail
cd "$(dirname "$0")/.."
release=$(uname -r)
kernel=${KERNEL_IMAGE:-/boot/vmlinuz-$release}
[[ -r "$kernel" ]] || { echo "Set KERNEL_IMAGE to a readable Ubuntu x86-64 kernel image." >&2; exit 2; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
logs=${LOG_DIR:-logs}
mkdir -p "$logs"
{
    make -C driver CC="${KERNEL_CC:-x86_64-linux-gnu-gcc-13}" &&
        for name in test_suite test_stress; do
            "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -pthread -static "tests/$name.c" -o "tests/$name" || exit 1
        done
} 2>&1 | tee "$logs/build.log"
if grep -Ei '(^|[[:space:]])warning:' "$logs/build.log"; then
    echo 'FAIL TC01 build warning'; exit 1
fi
root=$tmp/root
mkdir -p "$root"/{bin,dev,sys,proc,tmp,project/{driver,tests,scripts,logs}}
cp "$(command -v busybox)" "$root/bin/"
cp driver/{sbpipe,sbpipe_buggy}.ko "$root/project/driver/"
cp tests/{test_suite,test_stress} "$root/project/tests/"
cp scripts/run_tests.sh "$root/project/scripts/"
cp "$logs/build.log" "$root/project/logs/"
cat > "$root/init" <<'INIT'
#!/bin/busybox sh
/bin/busybox --install -s /bin
export PATH=/bin
mount -t devtmpfs dev /dev && mount -t proc proc /proc && mount -t sysfs sys /sys || poweroff -f
exec </dev/console >/dev/console 2>&1
echo "guest $(uname -r), CPUs=$(grep -c '^processor' /proc/cpuinfo)"
/project/scripts/run_tests.sh
rc=$?
dmesg > /dev/ttyS1 || rc=1
echo "SBPIPE_SUITE_EXIT=$rc"
poweroff -f
INIT
chmod +x "$root/init"
(cd "$root" && find . -print0 | cpio --quiet -o -0 -H newc | gzip -1) > "$tmp/initrd"
timeout 240 qemu-system-x86_64 -machine q35 -accel tcg,thread=multi -cpu max -smp 4 -m 768M \
    -display none -nic none -monitor none -no-reboot -serial stdio -serial "file:$logs/final_dmesg_run.log" \
    -kernel "$kernel" -initrd "$tmp/initrd" -append 'console=ttyS0 rdinit=/init loglevel=4 panic=1' \
    | tee "$logs/final_test_run.log"
awk '/^TC18 mutant TC05 exit=/ { capture=1 } /^PASS TC18/ { capture=0 } capture' "$logs/final_test_run.log" > "$logs/buggy_run.log"
grep -qx 'SBPIPE_SUITE_EXIT=0' <(tr -d '\r' < "$logs/final_test_run.log")
