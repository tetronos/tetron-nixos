#!/usr/bin/env python3
"""Write lib/collections.json from the tetron-appstore collections/*.toml:
{collection: [Debian package names]}.  usage: scripts/gen-collections.py APPSTORE_DIR"""
import json, pathlib, sys, tomllib
d = pathlib.Path(sys.argv[1]) / "collections"
out = pathlib.Path(__file__).resolve().parent.parent / "lib" / "collections.json"
c, meta = {}, {}
for f in sorted(d.glob("*.toml")):
    t = tomllib.loads(f.read_text())
    c[t["name"]] = t["apps"]
    meta[t["name"]] = {"description": t.get("description", ""), "advises": t.get("advises", [])}
out.write_text(json.dumps(c, indent=1) + "\n")
out.with_name("collections-meta.json").write_text(json.dumps(meta, indent=1) + "\n")
