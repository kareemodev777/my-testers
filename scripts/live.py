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
            self.send(200, PAGE.encode(), "text/html; charset=utf-8")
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


PAGE = r"""<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Butler Live Runs</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Geist+Mono:wght@400;500&family=Inter:wght@400;500;600&display=swap">
<style>
:root{--bg:#08090C;--lift:#0E0F14;--panel:#141620;--fg:#E8E8E5;--body:#DCDCD8;--muted:#8B8B86;--rule:#2C2D35;--mars:#D4553A;--ok:#7FB38A;
--sans:Inter,system-ui,sans-serif;--mono:"Geist Mono",ui-monospace,Menlo,monospace;color-scheme:dark}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--body);font:14px/1.5 var(--sans)}
.wrap{padding:24px max(16px,env(safe-area-inset-left))}
.cap{font:500 11px/1.4 var(--mono);letter-spacing:.2em;text-transform:uppercase;color:var(--muted)}
h1{font:600 26px/1.2 var(--sans);color:var(--fg);margin:6px 0 16px}
.facts{display:flex;flex-wrap:wrap;gap:1px;background:var(--rule);border:1px solid var(--rule);margin-bottom:20px}
.fact{background:var(--lift);padding:10px 16px;min-width:130px}.fact b{display:block;font:500 22px var(--mono);color:var(--fg)}
.fact.alert b{color:var(--mars)}
.grid{overflow-x:auto;border:1px solid var(--rule)}table{border-collapse:collapse;min-width:1100px;width:100%}
th,td{border-bottom:1px solid var(--rule);border-right:1px solid var(--rule);vertical-align:top;padding:8px}
thead th{background:var(--panel);font:500 11px var(--mono);letter-spacing:.14em;text-transform:uppercase;color:var(--muted);text-align:left}
tbody th{font:500 12px var(--mono);color:var(--fg);text-align:left;white-space:nowrap;background:var(--lift)}
td{width:13%;height:96px}td.na{background:repeating-linear-gradient(45deg,transparent 0 6px,rgba(255,255,255,.02) 6px 12px)}
.c{display:flex;gap:8px;cursor:default}.c.click{cursor:pointer}
.c img{width:44px;height:92px;object-fit:cover;object-position:top;border:1px solid var(--rule);background:#000;flex:none}
.st{font:500 10px var(--mono);letter-spacing:.14em;text-transform:uppercase;padding:3px 6px;border:1px solid var(--rule);display:inline-block}
.st.running{border-color:var(--mars);color:var(--mars)}.st.done{color:var(--ok);border-color:var(--ok)}.st.failed{background:var(--mars);color:var(--bg);border-color:var(--mars)}
.st.booting{color:var(--fg)}.st.queued{color:var(--muted);border-style:dashed}
.m{font:12px/1.5 var(--mono);color:var(--muted)}.m b{color:var(--fg);font-weight:500}.m .bad{color:var(--mars)}
@keyframes pulse{50%{opacity:.4}}.running .dot{display:inline-block;width:6px;height:6px;background:var(--mars);margin-right:5px;animation:pulse 1.4s infinite}
#detail{position:fixed;right:0;top:0;bottom:0;width:min(520px,100%);background:var(--lift);border-left:1px solid var(--rule);padding:20px;overflow:auto;display:none}
#detail.open{display:block}#detail h2{font:600 18px var(--sans);color:var(--fg);margin:4px 0 12px}
#detail .x{float:right;background:none;border:1px solid var(--rule);color:var(--fg);font:13px var(--mono);padding:4px 8px;cursor:pointer}
#detail ul{padding-left:18px}#detail li{margin:4px 0}#detail img{max-width:220px;border:1px solid var(--rule)}
.last{font:12px var(--mono);color:var(--muted);margin-top:12px;overflow-wrap:anywhere}
</style></head><body><div class="wrap">
<span class="cap">Butler · QA Household · live</span><h1>Every feature, every role</h1>
<div class="facts" id="facts"></div><div class="grid"><table><thead id="th"></thead><tbody id="tb"></tbody></table></div>
<div class="last" id="last"></div></div>
<aside id="detail"></aside>
<script>
const esc=s=>String(s??'').replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
let S=null;
function shot(p){return '/shot?p='+encodeURIComponent(p)}
function cellHTML(c,key){
 if(!c) return '';
 let st=`<span class="st ${c.state}">${c.state==='running'?'<i class="dot"></i>':''}${c.state}</span>`;
 let img=c.shot?`<img src="${shot(c.shot)}&t=${c.shots}" alt="">`:'';
 let m='';
 if(c.state==='done'){m=`<div class="m">score <b>${c.score??'?'}/10</b><br>${c.leaks.length?`<span class="bad">${c.leaks.length} leak</span>`:'0 leaks'} · ${c.gaps.length} gaps<br>${c.nissues} findings · $${(c.cost||0).toFixed(2)}</div>`}
 else if(c.state==='running'){m=`<div class="m"><b>${c.shots}</b> screenshots<br>${c.since!=null?c.since+'s ago':''}</div>`}
 else if(c.state==='failed'){m=`<div class="m">${esc(c.why)}</div>`}
 return `<div class="c ${c.state==='done'?'click':''}" data-k="${key}">${img}<div>${st}${m}</div></div>`;
}
function render(){
 const f=document.getElementById('facts');
 f.innerHTML=`<div class="fact"><span class="cap">Done</span><b>${S.done}/${S.total}</b></div>
 <div class="fact ${S.leaks?'alert':''}"><span class="cap">Leaks</span><b>${S.leaks}</b></div>
 <div class="fact"><span class="cap">Gaps</span><b>${S.gaps}</b></div>
 <div class="fact"><span class="cap">Model usage</span><b>$${S.cost.toFixed(2)}</b></div>
 <div class="fact"><span class="cap">Updated</span><b>${S.now}</b></div>`;
 document.getElementById('th').innerHTML='<tr><th>Feature</th>'+S.roles.map(r=>`<th>${esc(S.names[r])}</th>`).join('')+'</tr>';
 document.getElementById('tb').innerHTML=S.rows.map((row,i)=>'<tr><th>'+esc(row.feature)+'</th>'+S.roles.map(r=>row.personas.includes(r)?`<td>${cellHTML(row.cells[r],i+'|'+r)}</td>`:'<td class="na"></td>').join('')+'</tr>').join('');
 document.getElementById('last').textContent='Runner: '+S.last;
}
function detail(k){
 const [i,r]=k.split('|');const row=S.rows[+i];const c=row.cells[r];const d=document.getElementById('detail');
 d.innerHTML=`<button class="x" onclick="document.getElementById('detail').className=''">Close</button>
 <span class="cap">${esc(row.feature)}</span><h2>${esc(S.names[r])} · ${c.score}/10</h2>
 ${c.shot?`<img src="${shot(c.shot)}" alt="">`:''}
 ${c.situations.length?'<h3 class="cap">Situations</h3><ul>'+c.situations.map(s=>`<li><b>${esc(s.done)}</b> · ${esc(s.title)}${s.missing?` <span class="m">— ${esc(s.missing)}</span>`:''}</li>`).join('')+'</ul>':''}
 ${c.leaks.length?'<h3 class="cap">Leaks</h3><ul>'+c.leaks.map(l=>`<li>${esc(l.title)} <span class="m">${esc(l.saw)}</span></li>`).join('')+'</ul>':''}
 ${c.gaps.length?'<h3 class="cap">Gaps</h3><ul>'+c.gaps.map(g=>`<li>${esc(g.place)} <span class="m">${esc(g.state)}</span></li>`).join('')+'</ul>':''}
 <h3 class="cap">Top findings</h3><ul>${c.issues.map(x=>`<li><span class="m">${esc(x.severity)}</span> ${esc(x.title)}</li>`).join('')}</ul>
 <p class="m">Run ${esc(c.run)} · ${c.turns||'?'} turns · $${(c.cost||0).toFixed(2)}</p>`;
 d.className='open';
}
document.addEventListener('click',e=>{const c=e.target.closest('.c.click');if(c)detail(c.dataset.k)});
async function tick(){try{S=await (await fetch('/api/state')).json();render()}catch(e){document.getElementById('last').textContent='Cannot reach the live server: is scripts/live.py still running?'}}
tick();setInterval(tick,5000);
</script></body></html>"""

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8770)
    a = ap.parse_args()
    print(f"Live view: http://127.0.0.1:{a.port}  (Ctrl-C to stop)")
    ThreadingHTTPServer(("127.0.0.1", a.port), Handler).serve_forever()
