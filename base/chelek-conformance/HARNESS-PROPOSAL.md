# chp convergence harness: command-line contract for chelek.proposal/1

The measuring interface shared by every independent implementation of
`chelek.proposal/1` (docs/chelek-proposal-v1.md). It defines nothing about
the law. Every implementation carries its own canonical form (the law's §2),
`sha256`, and `keccak256`; the criterion here
(`chelek-conformance/proposal-py/`) is four files of pure Python 3 over
the standard library and nothing else.

All output is one canonical JSON value (the law's §2.4 form) on stdout,
no trailing newline. Exit 0 whenever the program produced its JSON answer (a
rejection is an answer); exit 2 with empty stdout for every outcome in
which the command produced no JSON answer: harness misuse, and a refusal
above the sixteen-mebibyte bound. Harness misuse is: a path the command
cannot read, absent or otherwise; bad arguments; an argument beyond a
command's own list; no command or an unknown command; and an argument
outside the form its line below names. A command reads every path its arguments name and tests
every constraint this contract places on a named file or argument before
it decides anything, so an unreadable path and an argument outside its
stated form are each misuse whatever the other inputs would have decided.
A command's argument list is the token sequence its line below spells,
positional arguments only, every token taken literally (a path beginning
with `-` is a path); any other token sequence is misuse. The
diagnostic an exit 2 writes to stderr is the implementation's own; only
the exit code and the empty stdout are part of this contract. No command
exits with any code but 0 and 2. Sixteen mebibytes is the bound on each
file a command reads; no corpus file exceeds it, no candidate refuses a
file of sixteen mebibytes or less for its size, and above that bound it
may answer or refuse.

## Arguments

- `<proposal.json>`: a file of any bytes; every readable file of at most
  sixteen mebibytes receives an answer.

## The fault object

Every rejection is `{"ok":false,"token":"E_..."}` with, where the law
says the token carries a value, `"index":k` (an element index counted
from 0). `E_PROPOSAL_DUP_DOCUMENT`, `E_PROPOSAL_DUP_ISSUE`, `E_TAG`, and
every token whose name begins with `E_CALL`, `E_DOCUMENT`, or `E_ISSUE`
carry `index`; no other token of this law carries anything, and no token
of this law carries another token.

Executable name: `chp`. Commands:

## `chp check <proposal.json>`

§3.3 over the file's bytes, then §4. Accepted:
`{"contribution":<bool>,"digest":"0x<64>","gated":<bool>,"ok":true,"priced":<bool>,"proposalHash":"0x<64>","structural":<bool>}`,
`digest` and `proposalHash` each a `hex32` as the law's §1 spells it,
`digest` being §4.1's `proposalDigest`, `proposalHash` §3.1's identity,
`structural` §4.2's reading, and `contribution`, `priced`, and `gated` the
three readings of §4.3. Rejected: the fault object.
