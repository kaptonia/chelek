#!/usr/bin/env python3
"""Tooling: the charter and proposal vectors the forge tests assert, drawn
from the seed-1 corpora by running the two criteria (never by reading them).
Each founding vector carries the criterion's `address` answer under the
standard's own three logic addresses, read from CODEHASH.md.
Run from chelek/standard: python3 test/vectors/make.py"""
import json, os, subprocess, sys
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "..", ".."))
CONF = os.path.join(ROOT, "chelek-conformance")
def run(law, args, cwd):
    exe = os.path.join(CONF, "charter-py/chc.py" if law == "charter" else "proposal-py/chp.py")
    p = subprocess.run(["python3", exe] + args, capture_output=True, cwd=cwd)
    return json.loads(p.stdout) if p.returncode == 0 else None
# the standard's logic addresses, lowercased as the harness takes a hex20
import re
_code = open(os.path.join(ROOT, "chelek", "standard", "CODEHASH.md")).read()
LOGICS = [re.search(r"\| `%s` \| `(0x[0-9a-fA-F]{40})` \|" % k, _code).group(1).lower() for k in ("logic", "walletLogic", "ledgerLogic")]
# charter: every walk and bound case whose answer is accepted
cdir = os.path.join(CONF, "charter-corpus")
m = json.load(open(os.path.join(cdir, "manifest.json")))
walks, bounds, checks = [], [], []
for c in m["cases"]:
    if "argv" in c or c["predicted"] is None or not c["predicted"].get("ok"):
        continue
    doc = json.load(open(os.path.join(cdir, c["args"][0])))
    base = {"offset": doc["offset"], "mask": doc["mask"], "window": doc["window"]}
    if c["cmd"] == "walk":
        a = run("charter", ["walk"] + c["args"], cdir)
        walks.append(dict(base, t=c["args"][1], w=c["args"][2] if len(c["args"]) == 3 else str(doc["window"]), deadline=a["deadline"], expiry=a["expiry"]))
    elif c["cmd"] == "bound":
        a = run("charter", ["bound"] + c["args"], cdir)
        bounds.append(dict(base, w=c["args"][1] if len(c["args"]) == 2 else str(doc["window"]), bound=a["bound"]))
    elif c["cmd"] == "check":
        a = run("charter", ["check"] + c["args"], cdir)
        checks.append(dict(base, path=c["args"][0], chain=doc["chain"], seats=doc["seats"], holders=doc["holders"], charterHash=a["charterHash"], salt=a["salt"], bound=a["bound"], watched=a["watched"]))
masks = []
def mi(m):
    if m not in masks:
        masks.append(m)
    return masks.index(m)
for group in (walks, bounds, checks):
    for e in group:
        e["maskIndex"] = mi(e.pop("mask"))
D = os.path.dirname(__file__)
json.dump({"masks": masks, "n": len(masks)}, open(os.path.join(D, "masks.json"), "w"), indent=1)
json.dump({"walks": walks, "n": len(walks)}, open(os.path.join(D, "walks.json"), "w"), indent=1)
json.dump({"bounds": bounds, "n": len(bounds)}, open(os.path.join(D, "bounds.json"), "w"), indent=1)
seen = set()
checks = [e for e in checks if not (e["salt"] in seen or seen.add(e["salt"]))]
for e in checks:
    e["n_holders"] = len(e["holders"])
    ad = run("charter", ["address", e.pop("path")] + LOGICS, cdir)
    assert ad["salt"] == e["salt"]
    for k in ("company", "wallet", "ledger", "proxyCodeHash", "walletCodeHash", "ledgerCodeHash"):
        e[k] = ad[k]
json.dump({"checks": checks, "n": len(checks)}, open(os.path.join(D, "checks.json"), "w"), indent=1)
# proposal: every accepted proposal's fields and digest
pdir = os.path.join(CONF, "proposal-corpus")
m = json.load(open(os.path.join(pdir, "manifest.json")))
props = []
for c in m["cases"]:
    if "argv" in c or c["predicted"] is None or not c["predicted"].get("ok"):
        continue
    doc = json.load(open(os.path.join(pdir, c["args"][0])))
    a = run("proposal", ["check"] + c["args"], pdir)
    props.append({"chain": doc["chain"], "window": doc.get("window", 0), "calls": doc["calls"], "token": doc.get("token", "0x" + "00" * 20),
                  "share": doc.get("share", "0"), "issue": doc.get("issue", []), "digest": a["digest"], "structural": a["structural"]})
for e in props:
    e["n_calls"] = len(e["calls"]); e["n_issue"] = len(e["issue"])
json.dump({"proposals": props, "n": len(props)}, open(os.path.join(os.path.dirname(__file__), "proposals.json"), "w"), indent=1)
print(len(walks), "walks", len(bounds), "bounds", len(checks), "checks", len(props), "proposals")
