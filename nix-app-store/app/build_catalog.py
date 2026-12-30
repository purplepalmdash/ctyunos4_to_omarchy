#!/usr/bin/python3
"""在目标机上把 catalog_src.json 补全成 catalog.json：
逐 attr 调用 nix eval 获取版本号；不可用的条目剔除；套装跟随过滤。
"""
import json
import os
import subprocess
import sys
import time
from pathlib import Path

BASE = Path(__file__).resolve().parent
SRC = BASE / "catalog_src.json"
OUT = BASE / "catalog.json"
NIX = os.environ.get("NIX_APP_STORE_NIX", "/nix/var/nix/profiles/default/bin/nix")
SNAP = os.environ.get("NIX_APP_STORE_SNAPSHOT", "/opt/nixpkgs-src")
ENV = dict(os.environ)
ENV.setdefault("PATH", "/nix/var/nix/profiles/default/bin:/usr/bin:/bin")


def eval_name(attr):
    try:
        p = subprocess.run([NIX, "eval", "--raw", "path:%s#%s.name" % (SNAP, attr)],
                           env=ENV, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                           text=True, timeout=120)
        if p.returncode == 0:
            return p.stdout.strip()
    except Exception:
        pass
    return None


def main():
    data = json.loads(SRC.read_text(encoding="utf-8"))
    items_out, missing = [], []
    for item in data["items"]:
        ver = eval_name(item["attr"])
        if not ver:
            missing.append(item["attr"])
            print("  [miss] %s" % item["attr"])
            continue
        it = dict(item)
        it["version"] = ver
        items_out.append(it)
        print("  [ok]   %-28s %s" % (item["attr"], ver))
    valid = {i["attr"] for i in items_out}
    groups_out = []
    for g in data.get("groups", []):
        members = [a for a in g["items"] if a in valid]
        if members:
            gg = dict(g); gg["items"] = members
            groups_out.append(gg)
    data["items"] = items_out
    data["groups"] = groups_out
    data.setdefault("meta", {})
    data["meta"]["generated"] = time.strftime("%Y-%m-%d %H:%M:%S")
    data["meta"]["count"] = len(items_out)
    OUT.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    print("catalog.json: %d items, %d groups, %d missing" % (len(items_out), len(groups_out), len(missing)))
    if missing:
        print("missing attrs:", ", ".join(missing))


if __name__ == "__main__":
    main()