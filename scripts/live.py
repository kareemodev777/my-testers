"""Live view of the Butler role runs on this Mac: every feature x role, as it happens.

    python3 scripts/live.py            # then open http://127.0.0.1:8770
    python3 scripts/live.py --port 8771

Reads runs/ (and the agents' working copies) every few seconds: queued, booting, running with
the phone's latest screenshot, done with score, leaks and gaps. Listens on 127.0.0.1 only and
serves only screenshots of these runs."""
import argparse
import glob
import json
import os
import re
import subprocess
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RUNS = os.path.join(ROOT, "runs")
ROLE_ORDER = ["butler-principal", "butler-family", "butler-teen", "butler-child",
              "butler-hm", "butler-staff", "butler-office"]
ROLE_NAMES = {"butler-principal": "Principal", "butler-family": "Family", "butler-teen": "Teen",
              "butler-child": "Child", "butler-hm": "House manager", "butler-staff": "Staff",
              "butler-office": "Family office"}


def features():
    out = subprocess.run(["bash", os.path.join(ROOT, "scripts/butler_run.sh"), "list"],
                         capture_output=True, text=True).stdout
    plan = []
    for line in out.splitlines():
        parts = line.split()
        if len(parts) == 2:
            plan.append((parts[0], parts[1].split(",")))
    return plan


def run_dirs_by_feature():
    """feature -> [run dirs, oldest first], from brief.txt or the 'Brief ... Results:' lines of the logs."""
    found = {}
    for d in sorted(glob.glob(os.path.join(RUNS, "local-*"))):
        bf = os.path.join(d, "brief.txt")
        if os.path.exists(bf):
            m = re.search(r"briefs/butler/([\w-]+)\.md", open(bf).read())
            if m:
                found.setdefault(m.group(1), []).append(d)
    for log in glob.glob(os.path.join(RUNS, "*.log")):
        try:
            text = open(log, errors="replace").read()
        except OSError:
            continue
        for m in re.finditer(r"Brief briefs/butler/([\w-]+)\.md.*?Results: (\S+)", text):
            feat, d = m.group(1), m.group(2).rstrip("/")
            if os.path.isdir(d) and d not in found.get(feat, []):
                found.setdefault(feat, []).append(d)
    for k in found:
        found[k].sort()
    return found


def workdir(d, p):
    wf = os.path.join(d, p + ".workdir")
    if os.path.exists(wf):
        return open(wf).read().strip()
    return os.path.join(d, "work", p)


def cell(d, p):
    log = os.path.join(d, p + ".log")
    emu = os.path.join(d, p + ".emulator.log")
    findings = os.path.join(d, f"results-{p}", "results", p, "findings.json")
    c = {"run": os.path.basename(d)}
    logtext = open(log, errors="replace").read() if os.path.exists(log) else ""
    m = re.search(r"finished \((\d+) turns, \$([\d.]+)\)", logtext)
    if m:
        c["turns"], c["cost"] = int(m.group(1)), float(m.group(2))
    if os.path.exists(findings):
        try:
            f = json.load(open(findings))
        except ValueError:
            f = {}
        issues = f.get("issues", [])
        by_design = ("pets", "invite friends", "household setup", "family page")   # by design: More page; Identity > Family lists names and roles
        real_leaks = [l for l in f.get("leaks", []) if not any(w in str(l.get("title", "")).lower() for w in by_design)]
        c.update(state="done", score=f.get("score"), leaks=real_leaks, gaps=f.get("gaps", []),
                 situations=f.get("situations", []),
                 issues=sorted(issues, key=lambda i: {"blocker": 0, "major": 1, "minor": 2}.get(i.get("severity"), 3))[:8],
                 nissues=len(issues), created=f.get("created", []))
        shots = sorted(glob.glob(os.path.join(d, f"results-{p}", "results", p, "*.png")))
        c["shots"] = len(shots)
        if shots:
            c["shot"] = shots[-1]
        return c
    shots = sorted(glob.glob(os.path.join(workdir(d, p), "results", p, "*.png")))
    if "Agent finished" in logtext or re.search(r"not installed|stopped on an error", logtext):
        c["state"] = "failed"
        c["why"] = (re.findall(r"(::error::.*|WARNING: .*|stopped.*)", logtext) or ["no report"])[-1][:160]
    elif os.path.exists(os.path.join(d, "SUMMARY.md")) and (logtext or os.path.exists(emu)):
        c["state"] = "failed"          # the run is over and this phone left no report
        c["why"] = "no report (phone dropped out)"
    elif max([os.path.getmtime(x) for x in [log, emu] + shots[-1:] if os.path.exists(x)] or [time.time()]) < time.time() - 1200:
        c["state"] = "failed"          # nothing new for 20 minutes: the phone or its worker stopped
        c["why"] = "stopped responding (no activity for 20 min)"
    elif logtext or shots:
        c["state"] = "running"
    elif os.path.exists(emu):
        c["state"] = "booting"
    else:
        return None
    c["shots"] = len(shots)
    if shots:
        c["shot"] = shots[-1]
        c["since"] = int(time.time() - os.path.getmtime(shots[-1]))
    return c


def state():
    plan = features()
    dirs = run_dirs_by_feature()
    rows, cost, done, total, leaks, gaps = [], 0.0, 0, 0, 0, 0
    for feat, personas in plan:
        cells = {}
        for p in personas:
            total += 1
            best = None
            for d in dirs.get(feat, []):          # later runs (re-runs) win, a finished one over an unfinished one
                c = cell(d, p)
                if c and (best is None or c["state"] == "done" or best["state"] != "done"):
                    best = c
            cells[p] = best or {"state": "queued"}
            if best:
                cost += best.get("cost", 0)
                if best["state"] == "done":
                    done += 1
                    leaks += len(best.get("leaks", []))
                    gaps += len(best.get("gaps", []))
        rows.append({"feature": feat, "personas": personas, "cells": cells})
    tail = ""
    fp = os.path.join(RUNS, "full-pass.log")
    if os.path.exists(fp):
        lines = [l for l in open(fp, errors="replace").read().splitlines() if l.strip()]
        tail = lines[-1] if lines else ""
    return {"roles": ROLE_ORDER, "names": ROLE_NAMES, "rows": rows, "done": done, "total": total,
            "cost": round(cost, 2), "leaks": leaks, "gaps": gaps, "last": tail, "now": time.strftime("%H:%M:%S")}


def allowed(path):
    """Only screenshots of these runs: under runs/, or in an agent's working copy (mat-work)."""
    real = os.path.realpath(path)
    if not real.endswith(".png"):
        return False
    return real.startswith(os.path.realpath(RUNS) + os.sep) or "/mat-work/local-" in real


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def send(self, code, body, ctype):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        u = urlparse(self.path)
        if u.path == "/":
            self.send(200, open(PAGE_FILE, "rb").read(), "text/html; charset=utf-8")
        elif u.path == "/api/state":
            self.send(200, json.dumps(state()).encode(), "application/json")
        elif u.path == "/shot":
            p = parse_qs(u.query).get("p", [""])[0]
            if p and os.path.exists(p) and allowed(p):
                self.send(200, open(p, "rb").read(), "image/png")
            else:
                self.send(404, b"not found", "text/plain")
        else:
            self.send(404, b"not found", "text/plain")


PAGE_FILE = os.path.join(ROOT, "scripts", "live.html")   # read on every request: edit it, reload the page

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8770)
    a = ap.parse_args()
    print(f"Live view: http://127.0.0.1:{a.port}  (Ctrl-C to stop)")
    ThreadingHTTPServer(("127.0.0.1", a.port), Handler).serve_forever()
