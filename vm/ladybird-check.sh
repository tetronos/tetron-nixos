#!/bin/sh
# Runs on the tested system as a normal user: tetron-ladybird must show its start
# page and a page with text and dates, and no page process may crash. A crash is
# easy to miss: the page shows for a moment and is blank afterwards.
log=$HOME/.local/state/tetron-ladybird/log; bad=0
mkdir -p "$HOME/p"
echo "<p id=a>x</p><script>document.getElementById('a').textContent='Release check page: '+new Date(0).getUTCFullYear()+' '+new Date(0).toString()</script>" > "$HOME/p/date.html"
check() { # name, text that must show (no spaces), arguments
	n=$1 want=$2; shift 2; rm -f "$log" "$HOME/out"
	# An open, silent input: the browser takes what comes in as keys.
	sleep 12 | TERM=xterm-256color timeout 11 script -qfec "stty cols 120 rows 40; tetron-ladybird $*" "$HOME/out" >/dev/null 2>&1
	c=$(grep -c 'process crashed' "$log" 2>/dev/null)
	if [ "${c:-0}" != 0 ]; then echo "FAIL tetron-ladybird $n: $c page crashes"; bad=1
	elif ! sed -e 's/\x1b\[[0-9;?<>:]*[a-zA-Z]//g' "$HOME/out" | tr -d ' \r\n' | grep -q "$want"; then echo "FAIL tetron-ladybird $n: text not shown"; bad=1
	else echo "PASS tetron-ladybird $n"; fi
}
check "start page" DuckDuckGo
check "page with dates" 'Releasecheckpage:1970' "file://$HOME/p/date.html"
exit $bad
