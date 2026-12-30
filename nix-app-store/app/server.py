#!/usr/bin/python3
"""Nix 应用商店本地服务（仅标准库）。

- 只监听 127.0.0.1；只接受目录白名单里的 attr。
- 安装/卸载调用 `/nix/var/nix/profiles/default/bin/nix profile ...`（用户级 profile）。
- 异步作业：POST /api/install|remove → 返回 job id，前端轮询 /api/job/<id>。
"""
import argparse
import http.server
import json
import os
import platform
import pwd
import re
import shutil
import socketserver
import subprocess
import sys
import threading
import time
import urllib.parse
from pathlib import Path

BASE = Path(__file__).resolve().parent
WEB = BASE / "web"
NIX_BIN = os.environ.get("NIX_APP_STORE_NIX", "/nix/var/nix/profiles/default/bin/nix")
SNAPSHOT = os.environ.get("NIX_APP_STORE_SNAPSHOT", "/opt/nixpkgs-src")
MAX_BODY = 64 * 1024


def host_arch():
    m = platform.machine().lower()
    return "aarch64" if m in ("aarch64", "arm64") else "x86_64"


NIX_ATTR_PREFIXES = (f"legacyPackages.{host_arch()}-linux.", f"packages.{host_arch()}-linux.")


def deploy_home():
    if os.environ.get("NIX_APP_STORE_HOME"):
        return os.environ["NIX_APP_STORE_HOME"]
    try:
        return pwd.getpwuid(os.getuid()).pw_dir
    except Exception:
        return os.environ.get("HOME", "/home/test")


HOME = deploy_home()
NIX_ENV = dict(os.environ)
NIX_ENV["HOME"] = HOME
NIX_ENV.setdefault("PATH", "/nix/var/nix/profiles/default/bin:/usr/bin:/bin")
if "/nix/var/nix/profiles/default/bin" not in NIX_ENV["PATH"]:
    NIX_ENV["PATH"] = "/nix/var/nix/profiles/default/bin:" + NIX_ENV["PATH"]


def load_catalog():
    p = BASE / "catalog.json"
    if not p.exists():
        p = BASE / "catalog_src.json"
    with open(p, "r", encoding="utf-8") as f:
        data = json.load(f)
    items = data.get("items", [])
    data["item_by_attr"] = {i["attr"]: i for i in items}
    return data


CATALOG = load_catalog()
VALID_ATTRS = set(CATALOG["item_by_attr"].keys())


def nix_run(args, timeout=1800):
    """Run nix with args list (never shell). Returns (rc, text)."""
    cmd = [NIX_BIN] + args
    try:
        p = subprocess.run(cmd, env=NIX_ENV, stdout=subprocess.PIPE,
                           stderr=subprocess.STDOUT, timeout=timeout, text=True)
        return p.returncode, p.stdout
    except subprocess.TimeoutExpired as e:
        out = e.stdout if isinstance(e.stdout, str) else ""
        return 124, out + "\n[timeout after %ss]" % timeout
    except Exception as e:  # noqa: BLE001
        return 127, "failed to run nix: %r" % (e,)


def nix_profile_list():
    rc, out = nix_run(["profile", "list", "--json"], timeout=60)
    if rc != 0:
        return {}
    try:
        data = json.loads(out)
    except Exception:
        return {}
    return data.get("elements", {}) or {}


def parse_attr(attr_path):
    if not attr_path:
        return ""
    for p in NIX_ATTR_PREFIXES:
        if attr_path.startswith(p):
            return attr_path[len(p):]
    # legacyPackages.<any-arch>.<attr> / packages.<any-arch>.<attr>
    m = re.match(r"^(?:legacyPackages|packages)\.[^.]+\.(.+)$", attr_path)
    if m:
        return m.group(1)
    # The attr itself may contain dots (e.g. wineWow64Packages.stable): prefer
    # the longest catalog attr that the path is equal to or ends with.
    matches = [a for a in VALID_ATTRS if attr_path == a or attr_path.endswith("." + a)]
    if matches:
        return max(matches, key=len)
    return attr_path.rsplit(".", 1)[-1]


def is_local_host(value):
    """True when a Host header value (or an Origin's netloc) is loopback-local."""
    if not value:
        return False
    host = value.strip().lower()
    if host.startswith("["):
        return False
    if host.count(":") == 1:
        host = host.rsplit(":", 1)[0]
    return host in ("127.0.0.1", "localhost")


def installed_snapshot():
    elements = nix_profile_list()
    attr_to_name = {}
    all_elements = []
    for name, el in elements.items():
        attr = parse_attr(el.get("attrPath", ""))
        url = str(el.get("originalUrl", ""))
        all_elements.append({"name": name, "attr": attr, "url": url})
        if attr and (url.startswith("path:") or url == SNAPSHOT):
            attr_to_name.setdefault(attr, name)
    catalog_attrs = [a for a in attr_to_name if a in VALID_ATTRS]
    others = [e for e in all_elements if e["attr"] not in VALID_ATTRS]
    return {
        "attrs": sorted(catalog_attrs),
        "elements": sorted(all_elements, key=lambda e: e["attr"]),
        "others": others,
        "count": len(all_elements),
    }


# ---------------------------------------------------------------- job queue
class JobStore:
    def __init__(self):
        self.lock = threading.Lock()
        self.jobs = {}
        self.queue = []
        self.worker = None
        self.seq = 0

    def create(self, type_, attrs):
        with self.lock:
            self.seq += 1
            jid = "j-%d-%d" % (int(time.time()), self.seq)
            steps = []
            for a in attrs:
                item = CATALOG["item_by_attr"].get(a, {})
                steps.append({"attr": a, "name": item.get("name", a),
                              "state": "pending", "log": ""})
            job = {"id": jid, "type": type_, "status": "queued",
                   "created": time.strftime("%H:%M:%S"),
                   "steps": steps, "current": 0}
            self.jobs[jid] = job
            self.queue.append(jid)
            if self.worker is None or not self.worker.is_alive():
                self.worker = threading.Thread(target=self._loop, daemon=True)
                self.worker.start()
            return jid

    def get(self, jid):
        with self.lock:
            j = self.jobs.get(jid)
            if j is None:
                return None
            return json.loads(json.dumps(j, ensure_ascii=False))

    def _update(self, jid, fn):
        with self.lock:
            j = self.jobs.get(jid)
            if j:
                fn(j)

    def _loop(self):
        while True:
            with self.lock:
                if not self.queue:
                    self.worker = None
                    return
                jid = self.queue.pop(0)
                job = self.jobs[jid]
                job["status"] = "running"
            try:
                if job["type"] == "install":
                    self._run_install(jid, job)
                else:
                    self._run_remove(jid, job)
            except Exception as e:  # noqa: BLE001
                self._update(jid, lambda j: j.update(status="failed", error=repr(e)))
            # final status
            def finalize(j):
                if j.get("status") == "running":
                    states = [s["state"] for s in j["steps"]]
                    if all(s in ("done", "skipped") for s in states):
                        j["status"] = "done"
                    elif any(s in ("done", "skipped") for s in states):
                        j["status"] = "partial"
                    else:
                        j["status"] = "failed"
            self._update(jid, finalize)

    def _set_step(self, jid, idx, **kw):
        def fn(j):
            j["current"] = idx
            j["steps"][idx].update(kw)
        self._update(jid, fn)

    def _append_log(self, jid, idx, text):
        def fn(j):
            s = j["steps"][idx]
            s["log"] = (s["log"] + text)[-4000:]
        self._update(jid, fn)

    def _already_installed(self):
        snap = installed_snapshot()
        return set(snap["attrs"]), snap

    def _run_install(self, jid, job):
        installed, snap = self._already_installed()
        for i, step in enumerate(job["steps"]):
            attr = step["attr"]
            if attr in installed:
                self._set_step(jid, i, state="skipped", log="已安装，跳过\n")
                continue
            self._set_step(jid, i, state="running", log="正在安装 %s ...\n" % attr)
            ref = "path:%s#%s" % (SNAPSHOT, attr)
            rc, out = nix_run(["profile", "add", "--accept-flake-config", ref])
            if rc != 0 and "priority" in out.lower():
                self._append_log(jid, i, "检测到优先级冲突，改用 --priority 6 重试...\n")
                rc, out2 = nix_run(["profile", "add", "--accept-flake-config",
                                    "--priority", "6", ref])
                out = out + "\n--- retry (--priority 6) ---\n" + out2
            self._append_log(jid, i, out[-3000:])
            if rc == 0:
                self._set_step(jid, i, state="done", log=(step["log"] + out)[-4000:] + "\n✓ 安装完成\n")
                installed.add(attr)
            else:
                self._set_step(jid, i, state="failed", log=(step["log"] + out)[-4000:] + "\n✗ 安装失败 (rc=%d)\n" % rc)

    def _run_remove(self, jid, job):
        installed, snap = self._already_installed()
        name_by_attr = {}
        for el in snap["elements"]:
            if el["attr"]:
                name_by_attr.setdefault(el["attr"], el["name"])
        for i, step in enumerate(job["steps"]):
            attr = step["attr"]
            name = name_by_attr.get(attr)
            if attr not in installed or not name:
                self._set_step(jid, i, state="skipped", log="未安装，跳过\n")
                continue
            self._set_step(jid, i, state="running", log="正在卸载 %s (%s) ...\n" % (attr, name))
            rc, out = nix_run(["profile", "remove", name], timeout=300)
            self._append_log(jid, i, out[-2000:])
            if rc == 0:
                self._set_step(jid, i, state="done", log=(step["log"] + out)[-4000:] + "\n✓ 已卸载\n")
            else:
                self._set_step(jid, i, state="failed", log=(step["log"] + out)[-4000:] + "\n✗ 卸载失败 (rc=%d)\n" % rc)


JOBS = JobStore()


# ---------------------------------------------------------------- HTTP server
class Handler(http.server.BaseHTTPRequestHandler):
    server_version = "NixAppStore/1.0"

    def log_message(self, fmt, *args):  # quieter logs
        sys.stderr.write("[%s] %s\n" % (time.strftime("%H:%M:%S"), fmt % args))

    def _send(self, code, body, ctype="application/json; charset=utf-8", cache=False):
        if isinstance(body, (dict, list)):
            body = json.dumps(body, ensure_ascii=False).encode("utf-8")
        elif isinstance(body, str):
            body = body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store" if not cache else "public, max-age=3600")
        self.end_headers()
        self.wfile.write(body)

    def _error(self, code, msg):
        self._send(code, {"error": msg})

    def do_GET(self):
        # DNS-rebinding guard: only answer requests addressed to a loopback name.
        if not is_local_host(self.headers.get("Host", "")):
            return self._error(403, "forbidden host")
        u = urllib.parse.urlparse(self.path)
        path = u.path
        if path == "/api/health":
            return self._send(200, {"ok": True, "version": "1.0",
                                    "home": HOME, "nix": NIX_BIN,
                                    "snapshot": SNAPSHOT})
        if path == "/api/catalog":
            cat = {"meta": CATALOG.get("meta", {}),
                   "categories": CATALOG.get("categories", []),
                   "items": CATALOG.get("items", []),
                   "groups": CATALOG.get("groups", [])}
            rev = ""
            try:
                rev = Path(SNAPSHOT, ".source-revision").read_text().strip()
            except Exception:
                pass
            cat["meta"] = dict(cat["meta"], installed_rev=rev)
            return self._send(200, cat)
        if path == "/api/installed":
            return self._send(200, installed_snapshot())
        if path == "/api/jobs":
            with JOBS.lock:
                jobs = [{"id": j["id"], "type": j["type"], "status": j["status"]}
                        for j in JOBS.jobs.values()]
            return self._send(200, {"jobs": jobs[-30:]})
        m = re.match(r"^/api/job/(j-[\w-]+)$", path)
        if m:
            j = JOBS.get(m.group(1))
            if j is None:
                return self._error(404, "job not found")
            return self._send(200, j)
        # static files
        if path == "/":
            path = "/index.html"
        rel = urllib.parse.unquote(path).lstrip("/")
        if ".." in rel or rel.startswith("."):
            return self._error(400, "bad path")
        fp = (WEB / rel).resolve()
        if not str(fp).startswith(str(WEB.resolve())) or not fp.is_file():
            return self._error(404, "not found")
        ctype = {".html": "text/html; charset=utf-8", ".css": "text/css; charset=utf-8",
                 ".js": "application/javascript; charset=utf-8",
                 ".svg": "image/svg+xml", ".png": "image/png",
                 ".json": "application/json"}.get(fp.suffix, "application/octet-stream")
        return self._send(200, fp.read_bytes(), ctype, cache=False)

    def do_POST(self):
        # CSRF / DNS-rebinding guard: a page on another origin must not be able
        # to drive install/remove. Browsers send Origin on POST and a JSON
        # Content-Type forces a CORS preflight (which this server never grants).
        if not is_local_host(self.headers.get("Host", "")):
            return self._error(403, "forbidden host")
        origin = self.headers.get("Origin")
        if origin is not None and not is_local_host(urllib.parse.urlparse(origin).netloc):
            return self._error(403, "forbidden origin")
        ctype = (self.headers.get("Content-Type") or "").split(";", 1)[0].strip().lower()
        if ctype != "application/json":
            return self._error(415, "Content-Type must be application/json")
        u = urllib.parse.urlparse(self.path)
        if u.path not in ("/api/install", "/api/remove"):
            return self._error(404, "not found")
        try:
            n = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            n = 0
        if n <= 0 or n > MAX_BODY:
            return self._error(400, "invalid body size")
        try:
            payload = json.loads(self.rfile.read(n).decode("utf-8"))
        except Exception:
            return self._error(400, "invalid json")
        if not isinstance(payload, dict):
            return self._error(400, "body must be a JSON object")
        attrs = payload.get("attrs")
        if not isinstance(attrs, list) or not attrs or len(attrs) > 60:
            return self._error(400, "attrs must be a non-empty list")
        clean = []
        for a in attrs:
            if not isinstance(a, str) or a not in VALID_ATTRS:
                return self._error(403, "package not in catalog: %r" % (a,))
            if a not in clean:
                clean.append(a)
        if u.path == "/api/install":
            jid = JOBS.create("install", clean)
        else:
            jid = JOBS.create("remove", clean)
        return self._send(200, {"job": jid})


class ThreadingHTTPServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=int(os.environ.get("NIX_STORE_PORT", "7788")))
    ap.add_argument("--bind", default="127.0.0.1")
    args = ap.parse_args()
    srv = ThreadingHTTPServer((args.bind, args.port), Handler)
    sys.stderr.write("[nix-app-store] listening on http://%s:%d/ (home=%s)\n"
                     % (args.bind, args.port, HOME))
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()