#!/usr/bin/env python3
"""Build the two corpora of one seed in a directory of its own.

Usage: seedtree.py <seed> <out-dir>

Copies the two generators and the shared helpers into <out-dir> and runs
them there, leaving <out-dir>/charter-corpus and <out-dir>/proposal-corpus,
each a corpus `compare.py charter|proposal <dir>` reads.  The committed
seed-1 corpora beside this file are never touched.  Tooling."""
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def build(seed, out, corpora=("charter-corpus", "proposal-corpus")):
    os.makedirs(out, exist_ok=True)
    for f in ("gencommon.py", "toolcanon.py", "toolkeccak.py"):
        shutil.copy(os.path.join(HERE, f), os.path.join(out, f))
    for c in corpora:
        d = os.path.join(out, c)
        if os.path.isdir(d):
            shutil.rmtree(d)
        os.makedirs(d)
        for f in ("gen.py", "README.md"):
            shutil.copy(os.path.join(HERE, c, f), os.path.join(d, f))
        subprocess.run([sys.executable, "-B", "gen.py", "--seed", str(seed)], cwd=d, check=True, stdout=subprocess.DEVNULL)
    for f in ("gencommon.py", "toolcanon.py", "toolkeccak.py"):
        os.remove(os.path.join(out, f))


if __name__ == "__main__":
    if len(sys.argv) != 3 or not sys.argv[1].isdigit():
        sys.stderr.write(__doc__)
        sys.exit(2)
    build(int(sys.argv[1]), os.path.abspath(sys.argv[2]))
    print("seed %s built in %s" % (sys.argv[1], os.path.abspath(sys.argv[2])))
