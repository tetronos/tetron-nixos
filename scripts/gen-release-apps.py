#!/usr/bin/env python3
"""Write pkgs/release-apps.json: the GitHub-only apps of the tetron-appstore
that ship a linux release (apps/*.toml [install.release]), pinned to the latest
release with the sha256 GitHub reports for the asset.
usage: scripts/gen-release-apps.py APPSTORE_DIR [app ...]   (needs gh, python3.11+)"""
import fnmatch, json, subprocess, sys, tomllib, pathlib

store = pathlib.Path(sys.argv[1]) / "apps"
want = sys.argv[2:]
out = pathlib.Path(__file__).resolve().parent.parent / "pkgs" / "release-apps.json"
res = {}
# Debian packages are handled elsewhere; same-name nixpkgs attributes win.
nm = json.loads((out.parent.parent / "lib" / "name-map.json").read_text())
skip = set(nm["nixpkgs-same-name"] + nm["drop"] + list(nm["rename"]))
# Only the apps of the four collections.
inc = {a for c in store.parent.glob("collections/*.toml") for a in tomllib.loads(c.read_text())["apps"]}
for f in sorted(store.glob("*.toml")):
    t = tomllib.loads(f.read_text())
    r = t.get("install", {}).get("release")
    n = t["id"]
    if not r or not r.get("amd64") or (want and n not in want) or n in skip or n not in inc:
        continue
    pat = r["amd64"]
    if pat.endswith(".deb"):
        print(f"{n}: .deb asset, later", file=sys.stderr); continue
    rel = json.loads(subprocess.run(["gh", "api", f"repos/{r['repo']}/releases/latest"], capture_output=True, text=True, check=True).stdout)
    a = next((x for x in rel["assets"] if fnmatch.fnmatch(x["name"], pat)), None)
    if not a or not (a.get("digest") or "").startswith("sha256:"):
        print(f"{n}: no asset or digest for {pat} in {rel['tag_name']}", file=sys.stderr); continue
    res[n] = {
        "repo": r["repo"], "tag": rel["tag_name"], "version": rel["tag_name"].lstrip("v"),
        "asset": a["name"], "sha256": a["digest"][7:], "bin": t.get("bin", n),
        "raw": not any(a["name"].endswith(e) for e in (".tar.gz", ".tar.xz", ".tgz", ".zip")),
        "description": t.get("description", ""), "homepage": t.get("homepage", ""),
    }
    print(f"{n}: {rel['tag_name']} {a['name']}")
out.write_text(json.dumps(dict(sorted(res.items())), indent=2) + "\n")
