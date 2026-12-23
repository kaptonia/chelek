#!/usr/bin/env python3
"""Arc-level branch witnessing of a CHELEK criterion over its corpus (a
measure, never a criterion).

Usage: bcov.py charter|proposal [corpus-dir] [out.json]

Records every (previous line -> line) arc executed inside the criterion's
four files while every case of the manifest runs in this process, then lists
every branch point (if, while, for, except handler, function) one of whose
arms no case took.  An arm no input can take is listed all the same: the
list is read by a person, who says which rows are unreachable.  Tooling
only; the criterion is never modified."""
import ast
import collections
import contextlib
import io
import json
import os
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))
CORE = {"charter": ("charter-py", ("chc.py", "chclaw.py", "chccanon.py", "chchash.py"), "charter-corpus", "chc"),
        "proposal": ("proposal-py", ("chp.py", "chplaw.py", "chpcanon.py", "chphash.py"), "proposal-corpus", "chp")}
if len(sys.argv) < 2 or sys.argv[1] not in CORE:
    sys.exit(__doc__)
d, files, corp, name = CORE[sys.argv[1]]
corpus = os.path.abspath(sys.argv[2]) if len(sys.argv) > 2 else os.path.join(ROOT, corp)
out = os.path.abspath(sys.argv[3]) if len(sys.argv) > 3 else None
FILES = [os.path.join(ROOT, d, f) for f in files]
TARGET = set(FILES)
ARCS = collections.defaultdict(set)
PREV = {}


def tracer(frame, event, arg):
    f = frame.f_code.co_filename
    if f not in TARGET:
        return None
    k = id(frame)
    if event == "call":
        PREV[k] = frame.f_lineno
        ARCS[f].add((0, frame.f_lineno))
    elif event == "line":
        ARCS[f].add((PREV.get(k, 0), frame.f_lineno))
        PREV[k] = frame.f_lineno
    elif event == "return":
        ARCS[f].add((PREV.get(k, 0), -1))
        PREV.pop(k, None)
    elif event == "exception":
        ARCS[f].add((frame.f_lineno, -2))
        PREV[k] = frame.f_lineno
    return tracer


sys.path.insert(0, os.path.join(ROOT, d))
sys.dont_write_bytecode = True
sys.setrecursionlimit(10000)
mod = __import__(name)
m = json.load(open(os.path.join(corpus, "manifest.json")))
os.chdir(corpus)
cases = 0
sys.settrace(tracer)
for c in m["cases"]:
    argv = c["argv"] if "argv" in c else [c["cmd"]] + c["args"]
    buf = io.TextIOWrapper(io.BytesIO())
    with contextlib.redirect_stdout(buf), contextlib.redirect_stderr(io.StringIO()):
        try:
            mod.main([name] + argv)
        except SystemExit:
            pass
        except RecursionError:
            pass
    cases += 1
sys.settrace(None)


def lines_of(nodes):
    s = set()
    for n in nodes:
        for x in ast.walk(n):
            if hasattr(x, "lineno"):
                s.update(range(x.lineno, (x.end_lineno or x.lineno) + 1))
    return s


misses = []
total = 0
for f in FILES:
    src = open(f, encoding="utf-8").read().splitlines()
    tree = ast.parse("\n".join(src))
    arcs = ARCS.get(f, set())
    executed = {b for a, b in arcs} | {a for a, b in arcs}

    def add(kind, line, arm, ok):
        global total
        total += 1
        if not ok:
            misses.append({"file": os.path.relpath(f, ROOT), "line": line, "kind": kind, "arm": arm, "src": src[line - 1].strip()[:110]})

    for node in ast.walk(tree):
        if isinstance(node, (ast.If, ast.While)):
            test = set(range(node.test.lineno, node.test.end_lineno + 1)) | {node.lineno}
            body = lines_of(node.body)
            orelse = lines_of(node.orelse)
            outs = {b for a, b in arcs if a in test and b not in test}
            if not outs and node.lineno not in executed:
                add(type(node).__name__, node.lineno, "reached", False)
                continue
            add(type(node).__name__, node.lineno, "true", bool(outs & body))
            add(type(node).__name__, node.lineno, "false", bool(outs & orelse) if orelse else bool(outs - body))
        elif isinstance(node, ast.For):
            head = set(range(node.lineno, node.iter.end_lineno + 1))
            body = lines_of(node.body)
            outs = {b for a, b in arcs if a in head and b not in head}
            if not outs and node.lineno not in executed:
                add("For", node.lineno, "reached", False)
                continue
            add("For", node.lineno, "enter", bool(outs & body))
            add("For", node.lineno, "exhaust", bool(outs - body))
        elif isinstance(node, ast.Try):
            for h in node.handlers:
                add("Except", h.lineno, "caught", h.lineno in executed or bool(lines_of([h]) & executed))
        elif isinstance(node, ast.FunctionDef):
            add("Def", node.lineno, "called", bool([b for a, b in arcs if a == 0 and b in lines_of([node])]))
if out:
    json.dump({"law": sys.argv[1], "seed": m.get("seed"), "cases": cases, "branch_arms": total, "misses": misses}, open(out, "w"), indent=1)
print(sys.argv[1], "seed", m.get("seed"), "cases", cases, "arms", total, "missed", len(misses))
for x in misses:
    print("  %s:%d %s/%s  %s" % (x["file"], x["line"], x["kind"], x["arm"], x["src"]))
