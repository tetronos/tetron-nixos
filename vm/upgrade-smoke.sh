#!/bin/sh
# In-place upgrade test: boot an installed disk (from install-smoke.sh) on a
# qcow2 overlay (the base is untouched), run tetron-nixos-upgrade as the
# non-root user through the polkit unit, check the result, power off.
#   vm/upgrade-smoke.sh BASEDIR OUTDIR COLLECTION...
# Port 2226. BASEDIR holds disk.qcow2 and vars.fd.
set -eu
base=${1:?basedir}; out=${2:?outdir}; shift 2
port=${UPGRADE_PORT:-2226}
[ ! -e "$out/disk.qcow2" ] || { echo "$out/disk.qcow2 exists; use a new OUTDIR"; exit 1; }
mkdir -p "$out"
qemu-img create -q -f qcow2 -F qcow2 -b "$base/disk.qcow2" "$out/disk.qcow2"
cp "$base/vars.fd" "$out/vars.fd"
pid="$out/qemu.pid"
trap 'kill "$(cat "$pid" 2>/dev/null)" 2>/dev/null || true' EXIT
qemu-system-x86_64 -enable-kvm -cpu host -smp 4 -m 6G \
	-drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
	-drive if=pflash,format=raw,file="$out/vars.fd" \
	-drive file="$out/disk.qcow2",if=none,id=d0 -device virtio-blk-pci,drive=d0,serial=tetron-smoke \
	-vga std -display none -nic "user,hostfwd=tcp::$port-:22" \
	-serial "file:$out/serial.log" -daemonize -pidfile "$pid"
ssh_() { sshpass -p tetronos ssh -p "$port" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=3 -o PreferredAuthentications=password tetronos@127.0.0.1 "$@"; }
t=$(date +%s)
until ssh_ true 2>/dev/null; do [ $(( $(date +%s) - t )) -lt 240 ] || { echo "no ssh"; exit 1; }; sleep 3; done
names=$(echo "$@" | tr ' ' ':')
ssh_ 'set -x; tetron-nixos-upgrade status; tetron-nixos-upgrade list | head -c 600; echo; df -h / | tail -1' > "$out/before.txt" 2>&1 || true
cat "$out/before.txt"
start=$(date +%s)
if ssh_ "systemctl start --wait tetron-nixos-upgrade@add-$names.service" > "$out/upgrade.log" 2>&1; then echo "upgrade: ok in $(( $(date +%s) - start ))s"; else echo "upgrade: FAILED"; fi
ssh_ 'tail -15 /var/log/tetron-nixos-upgrade.log; cat /etc/tetronos-config/install.json | head -c 400; echo; git -C /etc/tetronos-config log --oneline; nixos-rebuild list-generations | head -4; tetron-nixos-upgrade status; df -h / | tail -1; for c in btop bat mpv htop; do command -v $c || echo "missing $c"; done; systemctl --failed --no-legend' > "$out/after.txt" 2>&1 || true
cat "$out/after.txt"
# A clean shutdown: the trap's kill would lose unflushed writes.
ssh_ 'echo tetronos | sudo -S -p "" systemctl poweroff' 2>/dev/null || true
for _ in $(seq 60); do kill -0 "$(cat "$pid" 2>/dev/null)" 2>/dev/null || break; sleep 2; done
