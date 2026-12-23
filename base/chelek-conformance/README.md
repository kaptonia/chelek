# chelek-conformance

The criterion layer of the two CHELEK document laws: what an
implementation is measured against, and the tools that measure it.
Nothing here is an implementation for use; the implementations below the
laws (a table's client, a venue's client in company mode) are born
elsewhere and read against this. Each law is self-sufficient and its
core embeds no other: canonical form, `sha256`, and `keccak256` are each
core's own files.

## The charter law (`chelek.charter/1`, docs/chelek-charter-v1.md)

- `charter-py/`: the criterion candidate, pure Python 3 over the
  standard library (`chc.py`, `chclaw.py`, `chccanon.py`, `chchash.py`).
  `criterion-digest-charter.sh` computes its release digest (sha256 over
  the four files' digest lines), the digest §10.5 of the law names once
  the core is named.
- `HARNESS-CHARTER.md`: the command-line contract every candidate
  implements (`chc check|walk|bound|address`).
- `charter-corpus/gen.py`: the corpus generator with hand-written
  predictions; seed 1 is committed; the manifest carries the boundary
  list the law's §10.1 makes a precondition, and the README describes
  it.

## The proposal law (`chelek.proposal/1`, docs/chelek-proposal-v1.md)

- `proposal-py/`: the criterion candidate (`chp.py`, `chplaw.py`,
  `chpcanon.py`, `chphash.py`); `criterion-digest-proposal.sh` computes
  its release digest, the digest §8.5 of the law names once the core is
  named.
- `HARNESS-PROPOSAL.md`: `chp check`.
- `proposal-corpus/gen.py`, seed 1 committed, with its boundary list in
  the manifest.

## Shared tooling

- `gencommon.py`: the generators' shared helpers, with their own walk
  (a minute at a time with a whole-week skip, and a second by prefix
  sums for the seeded cases), typed data, CREATE2, selector code, and
  readings (a third opinion), the canonical family both corpora carry,
  and the two tooling copies beside it, `toolcanon.py` and
  `toolkeccak.py`; no prediction passes through a criterion.
- `compare.py charter|proposal [corpus-dir]`: runs a candidate named by
  `CHC_CANDIDATE` or `CHP_CANDIDATE` and the criterion over a corpus and
  prints every divergence and every disagreement with the manifest: the
  predictions, the counts, the coverage of the closed vocabularies, the
  boundary list case by case, the corpus tree, and the corpus rebuilt at its
  seed, byte for byte; without a candidate it checks the criterion against
  the manifest alone and says so. It starts the criterion isolated (`-I` and
  `-B`), so that no variable of the environment changes an answer and the
  criterion writes nothing into the tree.
- `seedtree.py N <dir>`: the two corpora of seed N in a directory of
  their own.
- `batch.py charter|proposal`: a criterion over many argument vectors in one
  process, one outcome a line, for fuzzing and for the measure below.
- `readings.py`: for every point of the two laws where another reading
  could be taken, the criterion with that one reading swapped in; every
  such variant is told apart from the criterion by some case at every
  seed, or the corpus grows.
- `bcov.py charter|proposal`: the branch arms of a criterion no case of
  a corpus takes.

A commit that changes a form column of a member table, or a law's §1,
names in the same commit the boundary it adds in the corpus README, or
says the clause states no boundary; the README diff is the reviewer's
checklist.

Review records: `docs/chelek-charter-v1-review.md`,
`docs/chelek-proposal-v1-review.md`.
