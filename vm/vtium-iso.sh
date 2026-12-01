#!/bin/sh
# VTium console checks on a live ISO (v0.15.9): boot it in UEFI or BIOS mode, then check over ssh
# that vtium runs on tty1 with its 7x14 cell, tetron-wm runs under it, the suite versions, and that
# kmscon takes tty1 when vtium fails for good. Screen captures in OUTDIR.
#   vm/vtium-iso.sh ISO bios|uefi OUTDIR
# Live login: tetronos / tetronos (hosts/iso.nix). Port 2225.
set -u
iso=${1:?iso}; mode=${2:?bios|uefi}; out=${3:?outdir}
port=${VTIUM_PORT:-2225}
mkdir -p "$out"
run=$(mktemp -d)
trap 'kill "$(cat "$run/pid" 2>/dev/null)" 2>/dev/null || true; rm -rf "$run"' EXIT
fw=""
if [ "$mode" = uefi ]; then
	cp /usr/share/OVMF/OVMF_VARS_4M.fd "$run/vars.fd"
	fw="-drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd -drive if=pflash,format=raw,file=$run/vars.fd"
fi
# shellcheck disable=SC2086
qemu-system-x86_64 -enable-kvm -cpu host -smp 2 -m 3G $fw \
	-cdrom "$iso" -boot d -device virtio-vga -display none \
	-monitor "unix:$run/mon,server,nowait" -serial "file:$out/serial-$mode.log" \
	-nic "user,hostfwd=tcp::$port-:22" -daemonize -pidfile "$run/pid" || exit 1
mon() { python3 -c 'import socket,sys,time; s=socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); time.sleep(0.3); s.recv(4096); s.sendall((sys.argv[2]+"\n").encode()); time.sleep(1); s.close()' "$run/mon" "$1"; }
shot() { mon "screendump $run/s.ppm"; convert "$run/s.ppm" "$out/vtium-$mode-$1.png"; }
s() { sshpass -p tetronos ssh -p "$port" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=3 -o PreferredAuthentications=password tetronos@127.0.0.1 "$@"; }
start=$(date +%s); up=""
while [ $(( $(date +%s) - start )) -lt 240 ]; do s true 2>/dev/null && { up=1; break; }; sleep 3; done
[ -n "$up" ] || { shot timeout; echo "FAIL ssh within 240 s"; exit 1; }
sleep 15
shot desktop
fails=0
check() { if s "$2" >/dev/null 2>&1; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
check "tetron 0.15.9" "tetron --version | grep -q 0.15.9"
check "tetron-wm 0.15.34" "tetron-wm --version | grep -q 0.15.34"
check "tetron-tui 0.15.5" "tetron-tui --version | grep -q 0.15.5"
check "vtium features gpu images logind split" "vtium --version | grep -q 'features gpu images logind split'"
check "vtium@tty1 active" "systemctl is-active vtium@tty1"
check "kmscon not on tty1" "! systemctl is-active kmsconvt@tty1"
check "vtium reads its config (7x14 cell)" "sudo journalctl -b -u vtium@tty1 --no-pager | grep -q 'cell size 7x14'"
# The client runs under vtium's login (its process is .tetron-wm-wrapped on Nix); the daemon is detached.
check "tetron-wm runs under vtium" "for p in \$(pgrep -f tetron-wm-wrapped); do while [ \"\${p:-1}\" -gt 1 ]; do case \$(cat /proc/\$p/comm) in vtium*) exit 0;; esac; p=\$(awk '/^PPid:/{print \$2}' /proc/\$p/status); done; done; exit 1"
check "vtium-image account" "getent passwd vtium-image"
check "batch.conf lists DejaVu Sans Mono" "grep -q DejaVuSansMono.ttf /etc/vtium/batch.conf"
check "no libX11 in the system" "! ls /nix/store | grep -q -- '-libx11-'"
s 'sudo journalctl -b -u vtium@tty1 --no-pager | tail -20' > "$out/vtium-$mode-journal.txt" 2>&1
# vtium fails for good (a runtime drop-in with a bad ExecStart, Restart= used up): kmscon takes tty1.
s 'sudo mkdir -p /run/systemd/system/vtium@tty1.service.d && printf "[Service]\nExecStart=\nExecStart=/run/current-system/sw/bin/false\n" | sudo tee /run/systemd/system/vtium@tty1.service.d/zz-fail.conf >/dev/null && sudo systemctl daemon-reload && sudo systemctl restart vtium@tty1; sleep 20' >/dev/null 2>&1
check "kmscon took tty1 after vtium failed" "systemctl is-active kmsconvt@tty1"
shot fallback
echo "failed: $fails"
