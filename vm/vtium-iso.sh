#!/bin/sh
# Console checks on a live ISO: boot it in UEFI or BIOS mode, then check over ssh the Debian
# TetronOS console layout (tty3 the tetron console, shown at boot; tty1 a plain login; F4 and F5
# vtium on demand), vtium's 7x14 cell, tetron-wm under vtium on tty3 (live autologin), the suite
# versions, and that kmscon takes tty3 when vtium fails for good. Screen captures in OUTDIR.
# Env: TETRON, TETRON_WM, TETRON_TUI: the versions to expect.
#   vm/vtium-iso.sh ISO bios|uefi OUTDIR
# Live login: tetronos / tetronos (hosts/iso.nix); ssh after live_ssh_unlock (live-ssh.sh). Port 2225.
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
. "$(dirname "$0")/live-ssh.sh"
s() { live_ssh "$LIVE_PW" "$port" "$@"; }
fails=0
# The boot screen first: unlocking ssh logs in on tty1.
live_ssh tetronos "$port" true 2>/dev/null; i=0
until live_ssh tetronos "$port" true 2>&1 | grep -q "Permission denied" || [ $i -ge 80 ]; do i=$((i+1)); sleep 3; done
sleep 15
shot desktop
live_ssh_unlock "$run/mon" "$port" || { shot timeout; exit 1; }
s 'sudo busctl call org.freedesktop.login1 /org/freedesktop/login1/seat/seat0 org.freedesktop.login1.Seat SwitchTo u 3; sleep 2' >/dev/null 2>&1
check() { if s "$2" >/dev/null 2>&1; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
check "tetron ${TETRON:-0.15.12}" "tetron --version | grep -q ${TETRON:-0.15.12}"
check "tetron-wm ${TETRON_WM:-0.15.39}" "tetron-wm --version | grep -q ${TETRON_WM:-0.15.39}"
check "tetron-tui ${TETRON_TUI:-0.15.5}" "tetron-tui --version | grep -q ${TETRON_TUI:-0.15.5}"
check "vtium features gpu images logind split" "vtium --version | grep -q 'features gpu images logind split'"
check "hostname tetronos" "test \"\$(hostname)\" = tetronos"
check "vtium@tty3 active, switch unit ran" "systemctl is-active vtium@tty3 && systemctl show -p Result --value tetron-console-switch-to-tty3 | grep -qx success"
check "tty1 is the rescue agetty, not vtium or kmscon" "systemctl is-active tetron-rescue-getty && ! systemctl is-active vtium@tty1 && ! systemctl is-active kmsconvt@tty1 && pgrep -af 'agetty.* tty1 '"
check "live autologin on tty3 only" "systemctl cat vtium@tty3 | grep -q -- '--autologin tetronos' && ! grep -q -- --autologin /etc/vtium/vtium.conf"
check "vtium reads its config (7x14 cell)" "sudo journalctl -b -u vtium@tty3 --no-pager | grep -q 'cell size 7x14'"
# The client runs under vtium's login (its process is .tetron-wm-wrapped on Nix); the daemon is detached.
check "tetron-wm runs under vtium" "for p in \$(pgrep -f tetron-wm-wrapped); do while [ \"\${p:-1}\" -gt 1 ]; do case \$(cat /proc/\$p/comm) in vtium*) exit 0;; esac; p=\$(awk '/^PPid:/{print \$2}' /proc/\$p/status); done; done; exit 1"
check "vtium-image account" "getent passwd vtium-image"
check "batch.conf lists DejaVu Sans Mono" "grep -q DejaVuSansMono.ttf /etc/vtium/batch.conf"
check "no libX11 in the system" "! ls /nix/store | grep -q -- '-libx11-'"
s 'sudo journalctl -b -u vtium@tty3 --no-pager | tail -20' > "$out/vtium-$mode-journal.txt" 2>&1
# F4: logind starts autovt@tty4 on the switch, which is vtium there.
s 'sudo busctl call org.freedesktop.login1 /org/freedesktop/login1/seat/seat0 org.freedesktop.login1.Seat SwitchTo u 4; sleep 6' >/dev/null 2>&1
check "F4 starts vtium on demand" "pgrep -af 'vtium --vt=tty4'"
shot f4
s 'sudo busctl call org.freedesktop.login1 /org/freedesktop/login1/seat/seat0 org.freedesktop.login1.Seat SwitchTo u 1; sleep 3' >/dev/null 2>&1
shot f1
s 'sudo busctl call org.freedesktop.login1 /org/freedesktop/login1/seat/seat0 org.freedesktop.login1.Seat SwitchTo u 3; sleep 3' >/dev/null 2>&1
# vtium fails for good (a runtime drop-in with a bad ExecStart, Restart= used up): kmscon takes tty3.
s 'sudo mkdir -p /run/systemd/system/vtium@tty3.service.d && printf "[Service]\nExecStart=\nExecStart=/run/current-system/sw/bin/false\n" | sudo tee /run/systemd/system/vtium@tty3.service.d/zz-fail.conf >/dev/null && sudo systemctl daemon-reload && sudo systemctl restart vtium@tty3; sleep 20' >/dev/null 2>&1
check "kmscon took tty3 after vtium failed" "systemctl is-active kmsconvt@tty3"
shot fallback
echo "failed: $fails"
