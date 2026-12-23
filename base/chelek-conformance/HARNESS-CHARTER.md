# chc convergence harness: command-line contract for chelek.charter/1

The measuring interface shared by every independent implementation of
`chelek.charter/1` (docs/chelek-charter-v1.md). It defines nothing about
the law. Every implementation carries its own canonical form (the law's §2),
`sha256`, and `keccak256`; the criterion here
(`chelek-conformance/charter-py/`) is four files of pure Python 3 over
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

- `<charter.json>`: a file of any bytes; every readable file of at most
  sixteen mebibytes receives an answer.
- `<t>`, `<w>`: an `int` spelled as the law's §2.2 spells one (the digits
  `0` through `9`, no sign, no leading zero, the single digit `0` included,
  in [0, 2^53 − 1]); any other spelling, the empty string included, is
  misuse. Under `walk`, `<w>` of any value in that range is the law's
  question (§5.4 answers `E_WALK_WINDOW` below the charter's `window`, `0`
  included); under `bound`, `<w>` is at least 1, and `0` is misuse, §5.5
  taking a window at least 1 and refusing nothing.
- `<logic>`, `<walletLogic>`, `<ledgerLogic>`: each a `hex20` as the
  law's §1 spells it; any other spelling (uppercase digits, a
  checksummed address, a wrong length) is misuse; the zero address is
  admitted in each place, §6.2 being arithmetic over any 20 bytes.

## The fault object

Every rejection is `{"ok":false,"token":"E_..."}` with, where the law
says the token carries a value, `"index":k` (an element index counted
from 0). `E_MASK_WORD`, `E_CHARTER_DUP_HOLDER`, and every token whose
name begins with `E_HOLDER` carry `index`; no other token of this law
carries anything, and no token of this law carries another token.

## Numbers in answers

A deadline, an expiry, and a calendar bound are written as `dec` strings
(`chelek.charter/1` §1): decimal digits, no sign, no leading zero, of
any length, since a bound over a long window passes 2^53 − 1. `watched`
is an int.

Executable name: `chc`. Commands:

## `chc check <charter.json>`

§3.3 over the file's bytes. Accepted:
`{"bound":"<dec>","charterHash":"0x<64>","ok":true,"salt":"0x<64>","watched":<int>}`,
every `0x<64>` and `0x<40>` of this contract a `hex32` or `hex20` as the
law's §1 spells it, `bound` being §5.5's `bound(C, window)`, `salt` the founding digest of
§6.1, and `watched` the count of §4.3. Rejected: the fault object.

## `chc walk <charter.json> <t> [<w>]`

§3.3, then §5.4 over the posting second `<t>` and the window `<w>`, the
charter's `window` where `<w>` is absent. Accepted:
`{"deadline":"<dec>","expiry":"<dec>","ok":true}`. Rejected: the fault
object of §3.3, or `E_WALK_WINDOW`.

## `chc bound <charter.json> [<w>]`

§3.3, then §5.5 over `<w>`, the charter's `window` where `<w>` is absent.
Accepted: `{"bound":"<dec>","ok":true}`. Rejected: the fault object of
§3.3.

## `chc address <charter.json> <logic> <walletLogic> <ledgerLogic>`

§3.3, then §6.2. Accepted:
`{"company":"0x<40>","ledger":"0x<40>","ledgerCodeHash":"0x<64>","ok":true,"proxyCodeHash":"0x<64>","salt":"0x<64>","wallet":"0x<40>","walletCodeHash":"0x<64>"}`,
`company` being `company(C, logic)`, `wallet` being `walletOf(company,
walletLogic)`, `ledger` being `ledgerOf(company, ledgerLogic)`,
`proxyCodeHash`, `walletCodeHash`, and `ledgerCodeHash` being
`proxyCodeHash(logic)`, `proxyCodeHash(walletLogic)`, and
`proxyCodeHash(ledgerLogic)`, and `salt` the founding digest. Rejected:
the fault object of §3.3.
