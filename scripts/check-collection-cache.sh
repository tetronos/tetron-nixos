#!/bin/sh
# For every app of every collection: how many derivations a build would compile
# (not fetch from cache) with the edition overlay. Run on a machine with nix, in
# a checkout of this flake.   usage: scripts/check-collection-cache.sh [overlay]
# overlay: default (edition, the default) or suite (stock nixpkgs plus the suite).
O="${1:-default}"; D="$(cd "$(dirname "$0")/.." && pwd)"
for n in $(jq -r '[.[][]] | unique[]' "$D/lib/collections.json"); do
  c=$(nix build --impure --dry-run --no-link --expr "let f = builtins.getFlake \"$D\"; pkgs = import f.inputs.nixpkgs { system = \"x86_64-linux\"; overlays = [ f.overlays.$O ]; }; in import $D/lib/collection-packages.nix { lib = pkgs.lib; inherit pkgs; } [ \"$n\" ]" 2>&1 | awk '/will be built/{f=1;next} /will be fetched|^this path/{f=0} f&&/\.drv/{c++} END{print c+0}')
  echo "$c $n"
done | sort -rn
