# Sourced by the VM scripts that ssh into the live ISO. The live ISO refuses ssh passwords
# while an account still has the password it booted with (tetronos, hosts/iso.nix), so a test
# checks that, then logs in on the tty1 rescue console with QEMU keys, sets LIVE_PW and uses
# that over ssh from then on.
# Needs: an HMP monitor socket (qemu -monitor unix:SOCK,server,nowait) and the forwarded port.
LIVE_PW=tetronos-test

# live_keys SOCK TEXT: type TEXT, then Enter, on the shown VT (us layout).
live_keys() {
	python3 - "$1" "$2" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); time.sleep(0.3); s.recv(65536)
m = {' ': 'spc', '-': 'minus', ':': 'shift-semicolon', '|': 'shift-backslash', ';': 'semicolon',
     '.': 'dot', '/': 'slash', '=': 'equal', '_': 'shift-minus', '*': 'shift-8'}
for c in sys.argv[2] + '\n':
    k = 'ret' if c == '\n' else m.get(c) or ('shift-' + c.lower() if c.isupper() else c)
    s.sendall(('sendkey %s\n' % k).encode()); time.sleep(0.08)
time.sleep(0.5); s.close()
PY
}

# live_ssh PASSWORD PORT CMD...: one ssh command as tetronos.
live_ssh() {
	_pw=$1 _port=$2; shift 2
	sshpass -p "$_pw" ssh -p "$_port" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
		-o ConnectTimeout=3 -o PreferredAuthentications=password -o NumberOfPasswordPrompts=1 tetronos@127.0.0.1 "$@"
}

# live_ssh_unlock SOCK PORT: wait for sshd (up to 240 s), fail when it takes the default
# password, then change the password on tty1 and wait until ssh takes LIVE_PW.
live_ssh_unlock() {
	_sock=$1 _port=$2 _t=$(date +%s)
	while :; do
		_r=$(live_ssh tetronos "$_port" true 2>&1) && { echo "FAIL ssh took the default password"; return 1; }
		case $_r in *"Permission denied"*) break ;; esac
		[ $(( $(date +%s) - _t )) -lt 240 ] || { echo "FAIL sshd did not answer within 240 s"; return 1; }
		sleep 3
	done
	echo "PASS ssh refuses the default password"
	python3 - "$_sock" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); time.sleep(0.3); s.recv(65536)
s.sendall(b'sendkey ctrl-alt-f1\n'); time.sleep(1); s.close()
PY
	sleep 3
	live_keys "$_sock" tetronos; sleep 3
	live_keys "$_sock" tetronos; sleep 6
	live_keys "$_sock" "echo tetronos:$LIVE_PW | sudo chpasswd; exit"; sleep 2
	_t=$(date +%s)
	until live_ssh "$LIVE_PW" "$_port" true 2>/dev/null; do
		[ $(( $(date +%s) - _t )) -lt 60 ] || { echo "FAIL ssh does not take the changed password"; return 1; }
		sleep 3
	done
	echo "PASS ssh takes a changed password"
}
