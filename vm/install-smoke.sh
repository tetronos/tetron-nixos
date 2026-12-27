#!/bin/sh
# Spike 0 install smoke test (A9): boot the ISO (UEFI) with an empty disk,
# install from tests/install/smoke.json with tetron-nixos-install, power off,
# boot the installed disk alone, check login, daemon and console.
#   vm/install-smoke.sh ISO OUTDIR
# Port 2225. OUTDIR keeps the disk, the UEFI vars and every log.
set -eu
iso=${1:?iso}; out=${2:?outdir}
port=${SMOKE_PORT:-2225}
[ ! -e "$out/disk.qcow2" ] || { echo "$out/disk.qcow2 exists; use a new OUTDIR"; exit 1; }
mkdir -p "$out"
qemu-img create -q -f qcow2 "$out/disk.qcow2" 20G
cp /usr/share/OVMF/OVMF_VARS_4M.fd "$out/vars.fd"
pid="$out/qemu.pid"
trap 'kill "$(cat "$pid" 2>/dev/null)" 2>/dev/null || true' EXIT
run() { # extra qemu args
	# shellcheck disable=SC2068
	qemu-system-x86_64 -enable-kvm -cpu host -smp 4 -m 6G \
		-drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
		-drive if=pflash,format=raw,file="$out/vars.fd" \
		-drive file="$out/disk.qcow2",if=none,id=d0 -device virtio-blk-pci,drive=d0,serial=tetron-smoke \
		-vga std -display none -nic "user,hostfwd=tcp::$port-:22" \
		-serial "file:$out/serial-$1.log" -monitor "unix:$out/mon-$1,server,nowait" -daemonize -pidfile "$pid" $2
}
. "$(dirname "$0")/live-ssh.sh"
pw=tetronos # the installed system's (tests/install/smoke.json); the live ISO's comes from live_ssh_unlock
ssh_() { sshpass -p "$pw" ssh -p "$port" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=3 -o PreferredAuthentications=password tetronos@127.0.0.1 "$@"; }
wait_ssh() {
	t=$(date +%s)
	while [ $(( $(date +%s) - t )) -lt 240 ]; do ssh_ true 2>/dev/null && { echo "$1: ssh after $(( $(date +%s) - t ))s"; return 0; }; sleep 3; done
	echo "$1: no ssh within 240 s"; return 1
}
stop() { ssh_ 'echo tetronos | sudo -S -p "" systemctl poweroff' 2>/dev/null || true; t=0; while kill -0 "$(cat "$pid")" 2>/dev/null && [ $t -lt 60 ]; do sleep 2; t=$((t+2)); done; kill "$(cat "$pid")" 2>/dev/null || true; }

run live "-cdrom $iso -boot d"
live_ssh_unlock "$out/mon-live" "$port" || exit 1
pw=$LIVE_PW
wait_ssh live
sshpass -p "$pw" scp -P "$port" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR tests/install/smoke.json tetronos@127.0.0.1:smoke.json
start=$(date +%s)
if ssh_ 'sudo tetron-nixos-install smoke.json' > "$out/install.log" 2>&1; then echo "install: ok in $(( $(date +%s) - start ))s"; else echo "install: FAILED, see $out/install.log"; tail -30 "$out/install.log"; exit 1; fi
# The ISO carries the built packages: none of these may be compiled here.
slow=$(grep -oE "^building '[^']*-(systemd|networkmanager|cairo|pango|pipewire|dbus|bluez|udisks|openssh|vala|graphviz|tetron|tetron-tui|vtium|kmscon)-[0-9][^']*\.drv'" "$out/install.log" | grep -v -e 'tar\.' -e '-dbus-1\.drv' || true) # dbus-1 is the host's bus configuration
if [ -n "$slow" ]; then echo "FAIL the installer compiled packages:"; echo "$slow"; bad=1; else echo "PASS no package was compiled"; bad=0; fi
stop

pw=tetronos
run installed ""
wait_ssh installed
ssh_ 'set -x
hostname; id
systemctl is-active tetron vtium@tty3 tetron-rescue-getty tetron-console-switch-to-tty3 2>&1; cat /sys/class/tty/tty0/active; systemctl is-active vtium@tty1 kmsconvt@tty1 2>&1
tetron --version; tetron-wm --version 2>&1 | head -1; tetron-tui --version
ls ~
bootctl status 2>/dev/null | grep -E "Product|Current Boot|Default Boot" | head -4
findmnt -no SOURCE,FSTYPE / /boot
ls /etc/tetronos-config; git -C /etc/tetronos-config log --oneline
nixos-rebuild list-generations 2>/dev/null | head -3
systemd-analyze 2>/dev/null | head -1
df -h / | tail -1' > "$out/checks.txt" 2>&1 || true
cat "$out/checks.txt"
for c in tetron-ladybird casttui tetron-bmctui tetron-amttui; do
	v=$(ssh_ "$c --version 2>&1 | head -1") && echo "$v" | grep -q '[0-9]\.[0-9]' && echo "PASS $v" || { echo "FAIL $c: $v"; bad=1; }
done
ssh_ 'mkdir -p p && echo "<p>Release check page: tetron works.</p>" > p/i.html; TERM=xterm-256color timeout 15 script -qfec "stty cols 120 rows 40; tetron-ladybird file://$HOME/p/i.html" out >/dev/null 2>&1; sed -e "s/\x1b\[[0-9;?<>:]*[a-zA-Z]//g" out | tr -d " \r\n" | grep -q Releasecheckpage:tetronworks' && echo "PASS tetron-ladybird shows a page" || { echo "FAIL tetron-ladybird shows no page"; bad=1; }
ssh_ 'id -nG | grep -qw audio && id -nG | grep -qw video && cat /etc/udev/rules.d/*brightnessctl* | grep -q backlight && [ -n "$(ls /run/current-system/firmware | grep iwlwifi)" ]' && echo "PASS sound, backlight and wifi firmware are set up" || { echo "FAIL sound, backlight or wifi firmware"; bad=1; }
stop
exit $bad
