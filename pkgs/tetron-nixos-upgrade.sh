# tetron-nixos-upgrade: add or remove desktop collections on an installed
# tetron-nixos machine, in place. The host flake is /etc/tetronos-config; its
# install.json lists the collections ("desktop": ["essentials", ...]) and
# lib/host.nix turns them on. A rebuild that fails leaves the running system and
# install.json as they were; the previous generation stays in the boot menu.
#   tetron-nixos-upgrade status            JSON: installed, host, collections, generation
#   tetron-nixos-upgrade list              JSON as `tetron-appstore collection list --json` (the Add apps dialog)
#   tetron-nixos-upgrade plan --remove COLLECTION...   JSON: the apps no other collection keeps
#   tetron-nixos-upgrade size COLLECTION...   JSON: download and unpacked MiB if added
# A collection is essentials, recommended, extras or wmTools (also: tetron-wm-tools).
#   tetron-nixos-upgrade add|remove COLLECTION...
#   tetron-nixos-upgrade --instance add-NAME[:NAME...] | remove-NAME[:NAME...]   (the systemd unit)
export PATH="$PATH:/run/current-system/sw/bin"
CFG=${TETRON_NIXOS_CONFIG:-/etc/tetronos-config}
ALL="essentials recommended extras wmTools"
die() { echo "tetron-nixos-upgrade: $*" >&2; exit 1; }

norm() { case "$1" in tetron-wm-tools) echo wmTools;; *) echo "$1";; esac; }
valid() { for c in "$@"; do c=$(norm "$c"); case " $ALL " in *" $c "*) ;; *) die "unknown collection $c (one of: $ALL)";; esac; done; }
# The source of this machine's flake: the collection lists and the name map.
src() { for d in "$CFG/tetron-nixos" /etc/tetron-nixos/source; do [ -f "$d/lib/collections.json" ] && { echo "$d"; return; }; done; die "no collection lists in the tetron-nixos source"; }
# The apps of a collection that this flake installs (dropped and later ones left out).
apps_of() { local d; d=$(src); jq -r --arg c "$1" --slurpfile nm "$d/lib/name-map.json" '.[$c][] | select(. as $a | ($nm[0].drop + $nm[0].later) | index($a) | not)' "$d/lib/collections.json"; }
appname() { case "$1" in wmTools) echo tetron-wm-tools;; *) echo "$1";; esac; }
need_installed() { [ -f "$CFG/install.json" ] && [ -f "$CFG/flake.nix" ] || die "not an installed system ($CFG missing): install first, the live system is not changed in place"; }
host() { jq -er .hostname "$CFG/install.json"; }
current() { jq -r '(.desktop // []) | .[]' "$CFG/install.json"; }
generation() { readlink /nix/var/nix/profiles/system | sed 's/^system-\([0-9]*\)-link$/\1/'; }

# Plan (dry build) as: "download_MiB unpacked_MiB" for the install.json now in DIR (default $CFG).
plan() {
  local out
  out=$(nixos-rebuild dry-build --flake "${1:-$CFG}#$(host)" 2>&1) || { printf '%s\n' "$out" >&2; return 1; }
  printf '%s\n' "$out" | awk '
    function mib(v, u) { return u == "GiB" ? v * 1024 : u == "KiB" ? v / 1024 : v }
    match($0, /\(([0-9.]+) (KiB|MiB|GiB) download, ([0-9.]+) (KiB|MiB|GiB) unpacked\)/, m) { d = mib(m[1], m[2]); u = mib(m[3], m[4]) }
    END { printf "%d %d\n", d, u }'
}

# jq program: set the collection list to the given words.
# setlist DIR WORD...: DIR/install.json gets that collection list.
setlist() { local d=$1 tmp; shift; tmp=$(mktemp); jq --argjson l "$(printf '%s\n' "$@" | jq -R . | jq -sc 'map(select(length>0))')" '.desktop = $l' "$d/install.json" > "$tmp" && cat "$tmp" > "$d/install.json"; rm -f "$tmp"; }

case "${1:-}" in
status)
  if [ ! -f "$CFG/install.json" ]; then echo '{"installed":false}'; exit 0; fi
  jq -n --arg host "$(host)" --arg gen "$(generation)" --argjson on "$(current | jq -R . | jq -sc .)" --arg all "$ALL" \
    '{installed:true, host:$host, generation:($gen|tonumber? // null), collections:($all|split(" ")|map({name:., on:(. as $n | $on|index($n) != null)}))}' ;;
list)
  need_installed; d=$(src); on=$(current | tr '\n' ' ')
  for c in $ALL; do
    n=$(appname "$c"); ch=false; case " $on " in *" $c "*) ch=true;; esac
    apps_of "$n" | jq -R . | jq -sc --arg n "$n" --argjson ch "$ch" --slurpfile meta "$d/lib/collections-meta.json" \
      '{name:$n, description:($meta[0][$n].description // ""), advises:($meta[0][$n].advises // []), chosen:$ch, apps:length,
        missing:(if $ch then [] else map({id:., kind:"package", package:.}) end)}'
  done | jq -sc '{collections:.}' ;;
plan)
  need_installed; [ "${2:-}" = --remove ] || die "usage: tetron-nixos-upgrade plan --remove COLLECTION..."
  shift 2; valid "$@"
  gone=$(for c in "$@"; do norm "$c"; done | tr '\n' ' '); keep=$(for c in $(current); do case " $gone " in *" $c "*) ;; *) echo "$c";; esac; done)
  kept=$(for c in $keep; do apps_of "$(appname "$c")"; done | sort -u)
  for c in $gone; do apps_of "$(appname "$c")"; done | sort -u | grep -vxF -f <(printf '%s\n' "$kept" | grep . || echo __none__) | jq -R '{id:.}' | jq -sc '{action:"remove", metapackages:[], apps:.}' ;;
size)
  need_installed; shift; [ $# -ge 1 ] || die "usage: tetron-nixos-upgrade size COLLECTION..."; valid "$@"
  # A temporary copy, so this works as the operator and changes nothing.
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
  cp -a "$CFG/." "$tmp"
  # shellcheck disable=SC2046
  setlist "$tmp" $(current) $(for c in "$@"; do norm "$c"; done); git -C "$tmp" add -A; r=$(plan "$tmp") || die "dry build failed"
  echo "$r" | jq -R --arg c "$*" 'split(" ") | {collections:$c, download_mib:(.[0]|tonumber), unpacked_mib:(.[1]|tonumber)}' ;;
add|remove|--instance)
  [ "$(id -u)" = 0 ] || die "run as root (or: systemctl start tetron-nixos-upgrade@add-NAME)"
  need_installed
  # The unit instance is add-A:B or remove-A:B (a unit name has no spaces).
  # shellcheck disable=SC2086
  if [ "$1" = --instance ]; then act=${2%%-*}; rest=${2#*-}; set -- "$act" ${rest//:/ }; fi
  act=$1; shift
  # shellcheck disable=SC2046
  set -- $(for c in "$@"; do norm "$c"; done); [ $# -ge 1 ] || die "usage: tetron-nixos-upgrade $act COLLECTION..."
  valid "$@"
  exec 9>/run/lock/tetron-nixos-upgrade.lock; flock -n 9 || die "an upgrade is running"
  want=$(current)
  for c in "$@"; do
    if [ "$act" = add ]; then want=$(printf '%s\n%s\n' "$want" "$c"); else want=$(printf '%s\n' "$want" | grep -vx "$c" || true); fi
  done
  # shellcheck disable=SC2046
  want=$(printf '%s\n' "$want" | { grep -v '^$' || true; } | sort -u | tr '\n' ' ')
  keep=$(mktemp); cp "$CFG/install.json" "$keep"
  # shellcheck disable=SC2086
  setlist "$CFG" $want
  git -C "$CFG" add -A
  echo "== plan: $act $* (collections after: ${want:-none})"
  if ! r=$(plan); then cat "$keep" > "$CFG/install.json"; git -C "$CFG" add -A; die "dry build failed; the system and install.json are unchanged"; fi
  read -r dl un <<<"$r"
  free=$(df -BM --output=avail /nix/store | tail -1 | tr -dc 0-9)
  echo "== download $dl MiB, unpacked $un MiB, free $free MiB"
  if [ "$free" -lt $(( un * 12 / 10 + 1024 )) ]; then cat "$keep" > "$CFG/install.json"; git -C "$CFG" add -A; die "not enough free space on /nix/store ($free MiB free, need $(( un * 12 / 10 + 1024 )) MiB)"; fi
  echo "== nixos-rebuild switch"
  if nixos-rebuild switch --flake "$CFG#$(host)"; then
    git -C "$CFG" add -A
    git -C "$CFG" -c user.name=tetron-nixos-upgrade -c user.email=upgrade@tetron-nixos.invalid commit -qm "desktop: $act $*" || true
    sync # a power cut after "applied" must not leave empty files in the store or the config repo
    echo "== applied: generation $(generation)"
  else
    cat "$keep" > "$CFG/install.json"; git -C "$CFG" add -A
    die "rebuild failed; the system and install.json are unchanged"
  fi
  rm -f "$keep" ;;
*) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
