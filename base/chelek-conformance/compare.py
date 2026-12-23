#!/usr/bin/env python3
"""Run a candidate and the criterion over one of the two CHELEK corpora and
report every divergence, and every disagreement with the manifest.

Usage: compare.py charter|proposal [corpus-dir]; the optional corpus-dir
names a corpus generated elsewhere (a seed other than the committed one).
The candidate is named by CHC_CANDIDATE or CHP_CANDIDATE (a command line,
split on spaces); with it unset, the criterion is compared to the manifest
alone and the run says so.  Run from anywhere; paths in the manifest are
relative to the corpus root.

The manifest is the corpus.  For every case the criterion's exit code and
stdout must be the prediction's canonical bytes (exit 2 and no output where
the prediction is null), and the candidate's must be the criterion's.  Beside
the cases the run tests the manifest's machine fields against what the
criterion answered at this seed:

- `counts`: the cases by command;
- `vocabularies`, `coverage`, `unwitnessed`: the closed vocabularies of the
  law (every token, every accepted answer, every reading on each side) are
  this comparator's own list, the coverage is the tally of the criterion's
  answers, and a label nothing witnesses is a disagreement;
- `boundaries`: every row names cases on its two sides with what the
  criterion must answer on each (`ok`, `ok:member=value,...`, a token with
  its index, `exit2`); neither side is empty, and each named case must
  exist once and answer so; whether the list is whole (a row left out, a
  case on the wrong side of a row that still answers its spec) is a
  reader's question, which no run answers;
- `unobservable`: the boundaries whose two sides give one answer, carried as
  written and tested for shape alone;
- the corpus tree: every file under `docs/` is some case's path;
- the corpus itself: the generator beside this file is run at the
  manifest's seed in a temporary directory, and the corpus read must be
  that tree byte for byte, file for file and directory for directory (a
  `__pycache__` at any depth aside).  A manifest edited by hand (a row
  left out, a case moved to the other side,
  a witness exchanged for a weaker file of the same token, another seed
  written in) is therefore a disagreement, and the reader's question that
  remains is whether the generator's own lists are whole.

It prints the manifest's seed and sha256 and a digest over every byte it
read, which CHELEK_EXPECT may pin.  Exits 1 on any divergence or
disagreement, 0 otherwise.  The criterion runs with -I and -B: no
environment variable and no file beside it changes what it answers, and it
writes nothing into the tree.  Tooling: it measures and is never the
criterion."""
import collections
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import seedtree  # noqa: E402
from toolcanon import Obj, canon  # noqa: E402

CHARTER_TOKENS = (
    "E_UTF8", "E_JSON", "E_NUMBER", "E_DEPTH", "E_DUP_KEY", "E_KEY_CHARSET", "E_VALUE_CHARSET", "E_NOT_CANONICAL",
    "E_CHARTER", "E_CHARTER_MISSING", "E_CHARTER_CLOSED", "E_CHARTER_V", "E_CHARTER_CHAIN", "E_CHARTER_SEATS",
    "E_CHARTER_WINDOW", "E_CHARTER_OFFSET", "E_CHARTER_MASK", "E_CHARTER_MASK_TAIL", "E_CHARTER_MASK_EMPTY",
    "E_CHARTER_HOLDERS", "E_CHARTER_SUM", "E_CHARTER_PREDECESSOR", "E_CHARTER_STATEMENT", "E_MASK_WORD",
    "E_CHARTER_DUP_HOLDER", "E_HOLDER", "E_HOLDER_MISSING", "E_HOLDER_CLOSED", "E_HOLDER_ADDRESS", "E_HOLDER_SEATS",
    "E_WALK_WINDOW")
PROPOSAL_TOKENS = (
    "E_UTF8", "E_JSON", "E_NUMBER", "E_DEPTH", "E_DUP_KEY", "E_KEY_CHARSET", "E_VALUE_CHARSET", "E_NOT_CANONICAL",
    "E_PROPOSAL", "E_PROPOSAL_MISSING", "E_PROPOSAL_CLOSED", "E_PROPOSAL_V", "E_PROPOSAL_CHAIN", "E_PROPOSAL_WINDOW",
    "E_PROPOSAL_CALLS", "E_PROPOSAL_DOCUMENTS", "E_PROPOSAL_TOKEN", "E_PROPOSAL_SHARE", "E_PROPOSAL_CONTRIBUTION",
    "E_PROPOSAL_ISSUE", "E_PROPOSAL_ISSUE_TOKEN", "E_PROPOSAL_SHARE_ZERO", "E_PROPOSAL_EMPTY", "E_PROPOSAL_TAGS",
    "E_PROPOSAL_NOTE", "E_PROPOSAL_DUP_DOCUMENT", "E_PROPOSAL_DUP_ISSUE", "E_TAG", "E_CALL", "E_CALL_MISSING",
    "E_CALL_CLOSED", "E_CALL_TO", "E_CALL_VALUE", "E_CALL_DATA", "E_DOCUMENT", "E_DOCUMENT_MISSING",
    "E_DOCUMENT_CLOSED", "E_DOCUMENT_SHA256", "E_DOCUMENT_KIND", "E_DOCUMENT_NAME", "E_ISSUE", "E_ISSUE_MISSING",
    "E_ISSUE_CLOSED", "E_ISSUE_HOLDER", "E_ISSUE_PAYER", "E_ISSUE_SEATS", "E_ISSUE_AMOUNT")
# the index a token carries, by the harness contracts
CHARTER_INDEXED = ("E_MASK_WORD", "E_CHARTER_DUP_HOLDER", "E_HOLDER")
PROPOSAL_INDEXED = ("E_PROPOSAL_DUP_DOCUMENT", "E_PROPOSAL_DUP_ISSUE", "E_TAG", "E_CALL", "E_DOCUMENT", "E_ISSUE")
COMBOS = ("readings:ffff", "readings:ftff", "readings:tfff", "readings:ttff", "readings:tfft", "readings:ttft",
          "readings:tftt", "readings:tttt")

LAWS = {
    "charter": dict(
        corpus="charter-corpus", crit=os.path.join("charter-py", "chc.py"), env="CHC_CANDIDATE",
        law="docs/chelek-charter-v1.md", harness="chelek-conformance/HARNESS-CHARTER.md",
        tokens=CHARTER_TOKENS, indexed=CHARTER_INDEXED,
        vocab=["token:" + t for t in CHARTER_TOKENS] + ["check:ok", "walk:ok", "bound:ok", "address:ok", "misuse"],
        accepted={"check": ("bound", "charterHash", "ok", "salt", "watched"), "walk": ("deadline", "expiry", "ok"),
                  "bound": ("bound", "ok"),
                  "address": ("company", "ledger", "ledgerCodeHash", "ok", "proxyCodeHash", "salt", "wallet",
                              "walletCodeHash")}),
    "proposal": dict(
        corpus="proposal-corpus", crit=os.path.join("proposal-py", "chp.py"), env="CHP_CANDIDATE",
        law="docs/chelek-proposal-v1.md", harness="chelek-conformance/HARNESS-PROPOSAL.md",
        tokens=PROPOSAL_TOKENS, indexed=PROPOSAL_INDEXED,
        vocab=(["token:" + t for t in PROPOSAL_TOKENS] + ["check:ok", "structural:true", "structural:false",
               "contribution:true", "contribution:false", "priced:true", "priced:false", "gated:true",
               "gated:false"] + list(COMBOS) + ["misuse"]),
        accepted={"check": ("contribution", "digest", "gated", "ok", "priced", "proposalHash", "structural")}),
}
CASE_KEYS = ({"cmd", "args", "path", "note", "predicted", "slug"}, {"argv", "path", "note", "predicted", "slug"})
TREE_OTHERS = ("manifest.json", "README.md", "gen.py", "-dash.json")


def _obj(v):
    if isinstance(v, dict):
        return Obj([(k, _obj(x)) for k, x in v.items()])
    if isinstance(v, list):
        return [_obj(x) for x in v]
    return v


def run(cmd, args, cwd):
    try:
        p = subprocess.run(cmd + args, capture_output=True, timeout=300, cwd=cwd)
    except subprocess.TimeoutExpired:
        return ("TIMEOUT", b"")
    if p.returncode != 0:
        return ("EXIT%d" % p.returncode, p.stdout[:300])
    return ("OK", p.stdout)


def tree_of(root):
    """Every directory and every file's bytes under a corpus root, by relative path."""
    t = {}
    for dp, dn, fn in os.walk(root):
        dn[:] = [d for d in dn if d != "__pycache__"]
        for d in dn:
            t[os.path.relpath(os.path.join(dp, d), root) + os.sep] = None
        for f in fn:
            full = os.path.join(dp, f)
            t[os.path.relpath(full, root)] = open(full, "rb").read() if os.path.isfile(full) and not os.path.islink(full) else None
    return t


def rebuilt_differs(corpus_name, seed, corpus):
    """The paths at which the corpus read is not the one the generator builds at that seed."""
    tmp = tempfile.mkdtemp(prefix="chelek-compare-")
    try:
        seedtree.build(seed, tmp, (corpus_name,))
        fresh, read = tree_of(os.path.join(tmp, corpus_name)), tree_of(corpus)
        return sorted(k for k in set(fresh) | set(read) if k not in fresh or k not in read or fresh[k] != read[k])
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def labels_of(law, cmd, answer):
    """The labels of the closed vocabularies one criterion answer witnesses; None is exit 2."""
    if answer is None:
        return ["misuse"]
    if not answer.get("ok"):
        return ["token:" + answer["token"]]
    if law == "proposal":
        tf = lambda v: "true" if v else "false"  # noqa: E731
        s, c, p, g = answer["structural"], answer["contribution"], answer["priced"], answer["gated"]
        return ["check:ok", "structural:" + tf(s), "contribution:" + tf(c), "priced:" + tf(p), "gated:" + tf(g),
                "readings:" + tf(s)[0] + tf(c)[0] + tf(p)[0] + tf(g)[0]]
    return [cmd + ":ok"]


def spec_holds(spec, answer):
    """One side's spec over a criterion answer (None is exit 2)."""
    if spec == "exit2":
        return answer is None
    if answer is None:
        return False
    if spec == "ok" or spec.startswith("ok:"):
        if answer.get("ok") is not True:
            return False
        for kv in (spec[3:].split(",") if spec.startswith("ok:") else []):
            k, v = kv.split("=", 1)
            if k not in answer or answer[k] != json.loads(v):
                return False
        return True
    tok, _, idx = spec.partition("@")
    if answer.get("ok") is not False or answer.get("token") != tok:
        return False
    return ("index" not in answer) if idx == "" else answer.get("index") == int(idx)


def main():
    if len(sys.argv) not in (2, 3) or sys.argv[1] not in LAWS:
        print("usage: compare.py charter|proposal [corpus-dir]", file=sys.stderr)
        return 2
    law = sys.argv[1]
    L = LAWS[law]
    corpus = os.path.abspath(sys.argv[2]) if len(sys.argv) == 3 else os.path.join(HERE, L["corpus"])
    py = [sys.executable, "-I", "-B", os.path.join(HERE, L["crit"])]
    cand = os.environ.get(L["env"])
    cand_cmd = cand.split() if cand else None
    read = hashlib.sha256()
    raw = open(os.path.join(corpus, "manifest.json"), "rb").read()
    read.update(raw)
    m = json.loads(raw)
    print("=== manifest seed %s sha256 0x%s" % (m.get("seed"), hashlib.sha256(raw).hexdigest()))
    print("=== mode", "candidate versus criterion" if cand_cmd else "criterion versus manifest only (no candidate)")
    summary = collections.Counter()
    counts = collections.Counter()
    tally = collections.Counter()
    div, miss = [], []
    answers = {}
    paths = set()
    slugs = collections.Counter()
    for c in m["cases"]:
        if set(c) not in CASE_KEYS:
            miss.append((str(c.get("slug")), "case", sorted(c), "a case's members are not the manifest's shape"))
            continue
        slug = c["slug"]
        slugs[slug] += 1
        args = c["argv"] if "argv" in c else [c["cmd"]] + c["args"]
        label = c.get("cmd") or (args[0] if args else "(none)")
        counts[label] += 1
        for a in args[1:2]:
            full = os.path.join(corpus, a)
            if os.path.isfile(full):
                paths.add(os.path.relpath(full, corpus))
                read.update(open(full, "rb").read())
        read.update(json.dumps([args, c["predicted"]], sort_keys=True).encode("utf-8"))
        b = run(py, args, corpus)
        summary[label] += 1
        if cand_cmd:
            a = run(cand_cmd, args, corpus)
            if a != b:
                div.append((c, a, b))
                summary[label + "_div"] += 1
        pred = c["predicted"]
        want = ("EXIT2", b"") if pred is None else ("OK", canon(_obj(pred)))
        if b != want:
            try:
                got = json.loads(b[1]) if b[0] == "OK" else b
            except Exception:
                got = b
            miss.append((slug, "prediction", pred, "the criterion answers %r" % (got,)))
        if b == ("EXIT2", b""):
            ans = None
        elif b[0] == "OK":
            try:
                ans = json.loads(b[1])
            except Exception:
                miss.append((slug, "answer", None, "the criterion's stdout is no JSON"))
                continue
        else:
            miss.append((slug, "answer", b[0], "the criterion exits with neither 0 nor 2, or wrote beside exit 2"))
            continue
        # the answer's shape, by the harness contract
        if ans is not None:
            if ans.get("ok") is True:
                if tuple(sorted(ans)) != L["accepted"].get(label):
                    miss.append((slug, "answer", sorted(ans), "an accepted answer's members are not its command's"))
            else:
                tok = ans.get("token")
                wants_index = any(tok == t or (t in ("E_HOLDER", "E_CALL", "E_DOCUMENT", "E_ISSUE") and str(tok).startswith(t))
                                  for t in L["indexed"])
                if tok not in L["tokens"] or set(ans) != ({"ok", "token", "index"} if wants_index else {"ok", "token"}):
                    miss.append((slug, "answer", ans, "a fault object outside the law's tokens or its index rule"))
        answers[slug] = ans
        try:
            tally.update(labels_of(law, label, ans))
        except Exception as exc:
            miss.append((slug, "answer", None, "no labels: %r" % (exc,)))
    for s, n in sorted(slugs.items()):
        if n > 1:
            miss.append((s, "slug", n, "a slug names more than one case"))
    for k in ("law", "harness"):
        if m.get(k) != L[k]:
            miss.append(("manifest", k, m.get(k), "the manifest names another %s" % k))
    if m.get("counts") != dict(counts):
        miss.append(("manifest", "counts", dict(counts), "the manifest's counts are not its cases"))
    if m.get("vocabularies") != L["vocab"]:
        miss.append(("manifest", "vocabularies", None, "the manifest's vocabularies are not the comparator's"))
    if m.get("coverage") != dict(tally):
        diff = {k: (m.get("coverage", {}).get(k), tally.get(k)) for k in set(m.get("coverage", {})) | set(tally)
                if m.get("coverage", {}).get(k) != tally.get(k)}
        miss.append(("manifest", "coverage", diff, "the manifest's coverage differs from the criterion's measured tally"))
    residue = sorted(v for v in L["vocab"] if not tally[v])
    if residue or m.get("unwitnessed") != residue:
        miss.append(("manifest", "unwitnessed", residue, "a label of the closed vocabularies has no witness, or the manifest's list is not the measured one"))
    bl = m.get("boundaries")
    if not isinstance(bl, list) or not bl:
        miss.append(("manifest", "boundaries", None, "the manifest carries no boundary list"))
        bl = []
    names = collections.Counter()
    sides = 0
    for row in bl:
        name, one, other = row
        names[name] += 1
        if not one or not other:
            miss.append(("boundary", name, None, "a boundary has a side with no case"))
        for slug, spec in one + other:
            sides += 1
            if slug not in answers:
                miss.append(("boundary", name, slug, "the named case is not a case of this manifest, or it gave no answer"))
            elif not spec_holds(spec, answers[slug]):
                miss.append(("boundary", name, slug, "the criterion's answer does not pass %r" % spec))
    for n, k in names.items():
        if k > 1:
            miss.append(("boundary", n, k, "a boundary is named more than once"))
    un = m.get("unobservable")
    if not isinstance(un, list) or any(not (isinstance(u, list) and len(u) == 2 and all(isinstance(x, str) and x for x in u)) for u in un):
        miss.append(("manifest", "unobservable", None, "the unobservable list is not a list of [boundary, reason]"))
    docs = os.path.join(corpus, "docs")
    for dp, dn, fn in os.walk(corpus):
        for n in dn + fn:
            full = os.path.join(dp, n)
            rel = os.path.relpath(full, corpus)
            if rel.split(os.sep)[0] == "__pycache__":
                continue
            if os.path.islink(full) or not (os.path.isdir(full) or os.path.isfile(full)):
                miss.append((rel, "file", None, "a link or a special file in the corpus tree"))
            elif os.path.isfile(full) and rel not in paths and rel not in TREE_OTHERS:
                miss.append((rel, "file", None, "a corpus file no case names"))
    if not os.path.isdir(docs):
        miss.append(("docs", "file", None, "the corpus has no docs directory"))
    seed = m.get("seed")
    if isinstance(seed, bool) or not isinstance(seed, int) or seed < 0:
        miss.append(("manifest", "seed", seed, "the manifest's seed is no seed of the generator"))
    else:
        other = rebuilt_differs(L["corpus"], seed, corpus)
        if other:
            miss.append(("corpus", "rebuilt", other[:8], "the corpus is not what the generator builds at seed %d: %d paths differ" % (seed, len(other))))
        print("=== rebuilt at seed %d: %s" % (seed, "%d paths differ" % len(other) if other else "identical"))
    print("=== summary")
    for k in sorted(summary):
        print(" ", k, summary[k])
    print("=== boundaries %d rows, %d named cases; unobservable %d; labels %d of %d witnessed"
          % (len(bl), sides, len(un or []), len(L["vocab"]) - len(residue), len(L["vocab"])))
    digest = "0x" + read.hexdigest()
    print("=== bytes read sha256", digest)
    expect = os.environ.get("CHELEK_EXPECT")
    if expect is not None and expect.lower() != digest:
        miss.append(("corpus", expect, digest, "the bytes read digest is not the expected one"))
    print("=== divergences", len(div) if cand_cmd else "not measured (no candidate)")
    groups = collections.defaultdict(list)
    for c, a, b in div:
        groups[(c.get("cmd") or "(argv)", a[0], a[1][:160], b[0], b[1][:160])].append(c["slug"])
    for key_, ps in sorted(groups.items(), key=lambda kv: -len(kv[1])):
        print("\n--- %s x%d e.g. %s" % (key_[0], len(ps), ", ".join(ps[:3])))
        print("  cand:", key_[1], key_[2])
        print("  py  :", key_[3], key_[4])
    print("=== disagreements with the manifest", len(miss))
    for x in miss[:60]:
        print("  ", str(x)[:500])
    out = os.environ.get("CHELEK_OUT")
    if out:
        json.dump([{"case": c["slug"], "candidate": [a[0], a[1].decode("utf-8", "replace")],
                    "criterion": [b[0], b[1].decode("utf-8", "replace")]} for c, a, b in div], open(out, "w"), indent=1)
    return 1 if div or miss else 0


if __name__ == "__main__":
    sys.exit(main())
