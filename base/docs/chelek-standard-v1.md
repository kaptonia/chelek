# CHELEK standard v1: the company contract document

The document of the CHELEK standard (concept volume
docs/company-contract.md; the two document laws `chelek.charter/1` and
`chelek.proposal/1`; sources chelek/standard/src/). A venue's client reads a
company through three views, a holder's client through the rest; this
document says how the contracts reach each fact they serve and what a client
finds at each face. The contract source is the authority; this document is a
map.

**Shape.** Six immutable contracts: four logics, `Chelek`, `ChelekWallet`,
`ChelekLedger` and `ChelekBook`, and two contracts that stand without a
proxy, the calculator `ChelekClock` and the copies book `ChelekCopies`, each
deployed once per chain by whoever first uses it through the public keyless
CREATE2 deployer at `0x4e59b44847b379578588920cA78FbF26c0B4956C`, under the
salts `keccak256("chelek/1")`, `keccak256("chelek/1/wallet")`,
`keccak256("chelek/1/ledger")`, `keccak256("chelek/1/book")`,
`keccak256("chelek/1/clock")` and `keccak256("chelek/1/copies")`; one
EIP-1167 minimal proxy per company, deployed by anyone through the same
deployer at the address the charter determines (`chelek.charter/1` §6), and
founded once by `found`; a wallet proxy and a ledger proxy per company,
created by `found` from the company's own address by CREATE2 under the salts
0 and 1 and bound to the company by `init` in the same transaction, `found`
reading each back before it goes on; and a book proxy per company, created
by the book's logic at anyone's `open` (docs/chelek-book-v1.md). Beside its
own organs, the tokens it moves and the registries an upstream objection
walks, the company reads two contracts: the calculator, which holds the
arithmetic of its schedule (§2), and the family's succession book at
`0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c`, whose `current(address)` says
which key acts for an address and whose `root(address)` says under which
record an appointment is kept (§8); the book reads the same succession book.
No owner, no upgrade, no pause, no allow-list, no `selfdestruct`, no
privileged address: a seat is the only authority, and a proposal the whole
table let pass is the only act. The company's own address holds nothing and
receives nothing: revenue is paid to the ledger and booked there, capital
waits in the wallet, and every pull is the wallet's, so that no call an
executing proposal makes reaches a wei that is anyone's. The compile is
pinned (solc 0.8.28, evm_version cancun, optimizer 200, via_ir, no
metadata); the resulting addresses and code hashes are in
chelek/standard/CODEHASH.md, recomputed by `identity.sh`. The code hashes a
reader compares are `proxyCodeHash`, the keccak256 of the 45-byte proxy
runtime code that embeds the company logic's address, and `walletCodeHash`,
`ledgerCodeHash` and `bookCodeHash` likewise for the wallet's, the ledger's
and the book's, the calculator and the copies book being no proxies and
their code hashes those of their own runtime code; a company's identity in a
client's eyes is its address, the one `chelek.charter/1` §6.2 derives from
its charter, with `proxyCodeHash` at it, and its `wallet()` and its
`ledger()` each equal to the CREATE2 derivation of that section with
`walletCodeHash` and `ledgerCodeHash` at them. A code hash says what code
runs at an address and nothing of who wrote the storage beneath it: a
contract whose creation code writes storage and then returns the proxy's
runtime code carries `proxyCodeHash` over a registry of its maker's
choosing, and is no company. The address derived from the charter is the
identity, and the code hash confirms it.

---

## 1. Founding

`found(bytes32 charterHash, uint256 seats, uint256 window, uint256 offset,
uint256[40] mask, Holder[] holders)`, `Holder` being `(address holder,
uint256 seats)`. The salt is the founding digest of `chelek.charter/1` §6.1
computed over the arguments and `block.chainid`; `found` requires
`address(this)` to equal `create2(DEPLOYER, salt,
keccak256(initcode(LOGIC)))`, so a proxy at that address founds this charter
and no other, whoever calls first, and a charter for another chain founds
nowhere here. It refuses a window of zero, an offset at or above 10080, a
mask with any of bits 96 through 255 of word 39 set or with no bit set, an
empty registry, a zero or repeated holder, a holder of zero seats, and a sum
of seats other than `seats`, a window above 2^53 − 1, a seat count above
2^64 − 1, and the company's own address as a holder; it refuses a second
founding (`AlreadyFounded`) and a chain on which the wallet logic, the
ledger logic or the calculator is not yet deployed (`OrganFailed`). It
stores the founding salt and the schedule, asks the calculator for the
watched count, seeds the registry with a checkpoint per holder, creates the
wallet and the ledger, calls each `init` and reads each `company()` back,
and emits `Founded(charterHash, seats, window, offset, wallet, ledger)`. On
an unfounded proxy every function but `found` and the four self-only acts
reverts `NotFounded` (the self-only acts `NotSelf`), `walk` and
`attentionDeadline` among them; the per-proposal views revert `NoProposal`,
and the other views answer zero. Its refusals by name: `BadHolders` (an
empty registry, a zero or repeated holder, a holder of zero seats, a sum
other than `seats`, a count past 2^64 − 1, the company's own address),
`BadWindow`, `BadOffset`, `BadMask`, `WrongAddress`, `AlreadyFounded`,
`OrganFailed`; and `Reentered` on any re-entering call, here as everywhere.

Gas: about 1 M to 1.5 M whatever the mask (forty words stored; the
bound is a view, computed by nobody at founding), plus about 140 k per
founding holder, so a founding registry of more than about 116
holders passes the per-transaction cap of 2^24 and mints the rest
afterwards; a contribution grows by about 30 k per holder (about 550)
and an issue by about 150 k per investor in one proposal (about 110).
The laws limit no count; a client estimates before posting and says so
only where the estimate passes the cap, and shows nothing otherwise.

## 2. The schedule, the walk and the bound

The current schedule is `(window, offset, mask)`: the founding values until
a structural `setSchedule(uint256 window, uint256 offset, uint256[40] mask)`
replaces them, under the same refusals as `found`. `schedule()` returns
`(offset, mask, watched)`, `window()` the shortest objection window in
attention seconds, and `calendarBound()` the bound of `chelek.charter/1`
§5.5 over the current schedule and its window, computed on demand and stored
nowhere, since nothing on the chain reads it (event `ScheduleSet(window,
offset)` at founding and at every change).

The walk is `chelek.charter/1` §5.2 realised by minutes, words and
weeks: the seconds left in a watched posting minute, whole weeks skipped
by the watched count, then at most a week of words by population count,
then the landing word bit by bit. `walk(uint256 from, uint256 window)`
serves `(deadline, expiry)` from any second under any window at least 1,
and `attentionDeadline(uint256 window)` from `block.timestamp` under the
proposal's window (zero for the shortest, refused below it). A deadline
is a `uint256`: under a sparse mask and a long window it passes 2^64.

The bound is computed by one pass over the watched minutes by rank, the mask
held in memory: the span from the minute after each watched minute `p` is
`(lead − p − 1) × 60 + r` for `w = 60 q + r`, `1 ≤ r ≤ 60`, `lead` the `(q +
1)`-th watched minute after `p` counted across weeks, and the greatest is
the bound, a `p` followed by a watched minute never exceeding the gap start
after it. The pass costs at most about 11.7 M of execution on any mask (all
minutes but one watched, measured in test/Gas.probe.t.sol), which an
`eth_call` with a stipend of 2^24 answers and the probe test pins; no
contract reads it inside a transaction, and a venue's contract that wants
the number takes it as an argument. It is asserted equal to the criterion's
answers (test/vectors/) and to one walk of §5.2 from each gap start under
fuzzed masks (test/Chelek.bound.t.sol).

The three computations, the count of watched minutes, the walk and the
bound, stand in the calculator `ChelekClock`: a contract with no storage, no
owner, no entry that writes and no proxy, deployed once per chain by anyone
through the public deployer. The company hands it the mask, the offset and
the watched count by a read-only call and takes back one number, and an
answer that is not 32 bytes is `OrganFailed`. The calculator's address is
computed by the company logic's constructor from the calculator's own
creation code and held as an immutable, as the two organ logics' addresses
are, so that no other bytes can stand where the company asks. What it
answers is a number and nothing else: no registry, proposal or wei passes
through it, and the company's own views (`calendarBound()`, `walk`,
`attentionDeadline`, `schedule()`) and every proposal's deadline and expiry
are what they were. Its three functions take a schedule of
`chelek.charter/1` §4 (a mask watching exactly the count handed in, at least
one minute, an offset below a week, a window of at least 1), which is all a
company ever hands it; on other arguments its answers mean nothing, and they
are answered to their caller alone.

## 3. Proposals

`propose(uint256 window, Call[] calls, address token, uint256 share, Issue[]
issue, bytes32 fileHash)` returns the proposal's id, a `uint256` counted
from 0. `Call` is `(address to, uint256 value, bytes data)`, `Issue` is
`(address holder, address payer, uint256 seats, uint256 amount)`. The caller
is the current key of its record (`NotCurrent`, §8) and holds a seat or an
active appointment (`NotPoster`); a company that has named its successor
posts nothing (`Closed`, §8). `window` is the file's own window, zero where
the file names none; the effective window is the shortest where zero, and a
nonzero window below the shortest is refused (`BadWindow`). The relations of
`chelek.proposal/1` §3.3 are decided again here: a `token` without a `share`
and without an `issue`, a `share` without a `token`, an `issue` without a
`token`, a proposal with no call and no `token` (`BadProposal`), a call to
the zero address (`BadCall`), an issue with a zero holder, payer or seats,
or a repeated holder (`BadIssue`), a window above 2^53 − 1 (`BadWindow`).
The proposal is structural iff `issue` is non-empty or some call's data
begins with one of the thirteen selectors of `chelek.proposal/1` §4.2
(`setSchedule(uint256,uint256,uint256[40])` `0x9ea9a718`,
`setSuccessor(address)` `0x10e5bff8`, `appoint(address,string[])`
`0x61eb4be8`, `setRetention(address,uint16,uint256,uint32)` `0x4c358e55`,
`affirm(uint256)` `0x77e54302`, `transferSeats(address,uint256)`
`0xbcefb5a7`, `approveSeats(address,uint256)` `0x953155dc`,
`bindWallet(address,address)` `0xfe67c6d7`, `allow(address,address,uint256)`
`0xa79fafa4`, the succession book's `declare(address)` `0xa8788022` and
`accede(address)` `0x2e3eadf8`, the copies book's `record(uint256,address)`
`0x83ac0c57` and `strike(uint256)` `0x4674dce3`), whatever the target; a
manager's structural proposal is refused (`ManagerStructural`). The digest
of `chelek.proposal/1` §4.1 is computed over `block.chainid`, `window` as
given, `calls`, `token`, `share`, and `issue`; `propose` takes no `chain`,
so a file written for another chain binds to no record here. The digest is
stored beside `fileHash`, which the contract takes as data; the deadline and
the expiry are walked at posting under the effective window. The calls and
the issue are stored so that anyone may execute by id alone. Event:
`Proposed(id, proposer, digest, fileHash, deadline, expiry, structural)`.

`object(uint256 id)` by any holder kills a pending proposal inside its
window (`Objected`): from the deadline second on it is refused
(`AfterDeadline`), and a proposal that is final is no longer pending
(`NotPending`). `affirm(uint256 id)` by any holder records the holder once
(`Affirmed`; `AlreadyAffirmed` twice); affirmations are counted at passage,
which is the finalization or, for a proposal never finalized, the execution,
by the seats each affirmer holds then, so one lapses with the seats and
grows with them until that moment and is read no more after it. Both
entries, and `objectUpstream`, admit a current key alone (`NotCurrent`).
`objectUpstream(address upper, uint256 id, address[] path)` fires
`object(id)` at `upper` in this company's name for a caller whose chain of
holdings reaches this company: `path[0]` holds a seat here, `path[i + 1]`
holds a seat at `path[i]` (read by `staticcall` of `holds`), and the caller
holds a seat at the last element, or here where the path is empty
(`NotHolder` otherwise). Each link is read from that element's own registry
and nothing else: no element and not `upper` is asked what code it runs, so
the chain crosses generations of the standard, an element that answers no
`holds` is no link, and a seat holder that lets strangers speak through it
gives away a veto it already has.

`executeProposal(uint256 id)` by anyone: refused at a company that has named
its successor (`Closed`), on a proposal that is neither pending nor final
(`NotPending`), and after the expiry (`AfterExpiry`, the expiry second
itself admitted). A pending proposal passes in the same call: it is refused
before the deadline unless the affirmers' seats equal the seat count and no
finalized issue stands (`BeforeDeadline`), on a structural proposal unless
twice the affirmers' seats exceed the seat count (`NoMajority`), and on a
manager's proposal whose appointment has ended or been renewed
(`ManagerGone`). A final proposal passed at its finalization and none of the
three is read again. A proposal with an issue is refused while another's
finalized issue stands (`Held`), and lowers the standing mark where the
issue that stands is its own. It marks the proposal executed, books the
token of every call whose target is the wallet and whose data is at least 36
bytes beginning with `pay`'s selector (the token being the first argument; a
call to any other target, or one too short to name a token, books nothing),
so that the retention's share of what has arrived stands in the wallet
before the spend draws on it, raises the pulling phase and has the wallet
pull the contribution (each holder's `share × seats` from the holder's
funding wallet, named by the holder and accepted by the wallet (§5), into
the company wallet by the wallet's own `transferFrom` against the allowance
granted it, counted by the balance that arrived; `PullFailed` on a holder
whose wallet is unnamed or has not accepted, and the wallet's `PullFailed`
on a false answer or a shortfall), mints each issue (a nonzero payment
pulled from `payer` likewise, and only where `payer` has given its own word
for this proposal by `consentIssue(id)`, admitted while the proposal is
pending or final and from a current key (`PullFailed` otherwise; event
`IssueConsented`; `issueConsented(id, payer)` serves it); an issue element
is gated where its `amount` is nonzero or its `payer` is not its `holder`,
and an act with a gated element is minted only while the seat count stands
where the proposal was posted (`seatsAtPosting(id)`; `SeatsChanged`
otherwise, an offer being an offer against the table it was made to) and
only when fired by the payer of every gated element in it, that payer a
current key (`NotPayer`, `NotCurrent` otherwise: a gated act has one payer,
who decides when it fires, having read the table's seats and capital in the
same transaction, a payer that is a contract checking them there; the gate
reads the proposal's own `payer`, never who has spoken, so no stranger's
word stands in for the payer's; a gated element at no price pulls nothing
and asks no word), the seats minted to `holder`, no binding written, a new
holder binding as any holder does), lowers the phase, and performs the calls
in order with the given value and data, any failure reverting the whole
(`CallFailed(index, reason)`). Event: `Executed(id, by)`. A proposal whose
execution reverts stays what it was, pending or final, and may be fired
again inside its window. The wallet's `pull` answers only while the phase is
raised, so no call of the proposal itself can pull.

`finalize(uint256 id)` by anyone, from the deadline second through the
expiry second, is passage without execution (`NotPending` on a proposal that
is not pending, `BeforeDeadline`, `AfterExpiry`). It makes the checks of
passage there and then: a structural proposal needs twice its affirmers'
seats, as they stand at that moment, to exceed the seat count
(`NoMajority`), and a manager's proposal needs its appointment still in
force (`ManagerGone`). The proposal is then final (event `Finalized(id)`;
state 3 in `proposalOf`). A pending proposal takes affirmations after its
deadline as before it, and the finalization and the execution of a
structural proposal read every affirmer: a holder that passes a seat along a
line of addresses, each affirming once, raises their count past what a
transaction holds, at about 3,500 affirmers, and the proposal then ends at
its expiry. Inside the window that is the holder's objection by another
road; after it, one `finalize` at the deadline second closes the road, so
whoever relies on a passage fixes it then. A final proposal has two ends,
its execution and its expiry: it takes no objection and no affirmation
changes it, and its execution reads neither the majority, nor the
appointment, nor the affirmers, so that what seats do afterwards and who
dismisses whom unmake nothing. What finality fixes is passage alone. What an
execution asks besides stands as before: a contribution's pulls, a priced
issue's word and payment, the gate of a gated issue, and the success of the
calls; where one of these fails the proposal stays final and may be fired
again until its expiry. A proposal nobody finalizes passes at its execution
under the same checks, so one fired at its deadline takes no step more.

A finalized issue stands alone. `finalize` on a proposal with an issue also
asks that the seat count is the one the proposal was posted against
(`SeatsChanged`) and that no other finalized issue stands (`Held`), and from
then until the proposal is executed or its expiry second has passed,
`standing()` answers its id plus one (zero where none stands). While one
stands, on this chain, no other issue is finalized or minted (`Held`), so
the seat count holds still, and no proposal executes before its deadline on
unanimity (`BeforeDeadline`), so no act skips its window: a second minting,
the handing of the company's record to another key, the moving of seats the
company holds elsewhere and a spend to a stranger each wait their window
out, where any holder objects. This is what a subscriber on several chains
reads before it signs (docs/chelek-book-v1.md). `finalize` leaves to the
execution what the minting itself is asked: an issue that would carry the
seat count past 2^64 − 1 (`BadSeats`), or that mints to the company, its
wallet or its ledger (`BadIssue`), can stand and is refused each time it is
fired; the seat count and the list are public, and a subscriber reads both
before it signs. A proposal that names a successor is among the acts that
wait their window: one whose window has run executes while an issue stands,
and the standing issue is then refused at every firing (`Closed`), so a
subscriber signs only where it accepts every proposal on the table as one
that may execute before its minting is fired (docs/chelek-book-v1.md §9). A
wallet's `sweep` is no proposal and is not held: what a wallet holds may go
home to the seats of that moment at any time, and a bid prices seats. An
issue executed without a finalization never stands, its passage and its
minting being one call. At most one stands at a time, for one execution
window at most, and only an issue the table's majority affirmed and no
holder objected to can stand at all.

A company that enters another table against a payment does so through that
table's book (docs/chelek-book-v1.md): the entering company subscribes there
from its own wallet by `allow` and the book's pull, the book is the payer of
the issue the table then passes, and the call that fires that issue pays the
table's wallet. A company's wallet has no call for a payer's word of its
own; without a book, the seller table issues the seats at amount zero, each
element naming its `holder` as its `payer` so that anyone may fire it, and
the entering company pays by its wallet's `pay` in the same act or in one of
its own, the price being what the two acts say. A company may also be named
payer itself: one act of its own has its wallet pay its own address,
approves the other table's wallet from that address, gives the payer's word
there and fires the issue; the act is a spend and passes on silence as any
`pay` does, and nothing stays at the company's address.

## 4. Structural acts on the company itself

Four functions accept the company alone as caller (`NotSelf`), reached only
through an executing proposal's call whose data begins with their selector
(the nine structural acts a company makes elsewhere, `affirm`,
`transferSeats`, `approveSeats` and `bindWallet` at another table, one it
holds or means to hold a seat at, `allow` on its own wallet, `declare` and
`accede` at the succession book, and `record` and `strike` at the copies
book, are ordinary functions there whose selectors the reading treats
alike): `setSchedule` (§2), `setSuccessor(address)` (nonzero, once:
`SuccessorSet_`; event `SuccessorSet`), `appoint(address manager, string[]
tags)` (the appointment made active with a fresh epoch and the tags stored
as given, kept under the root of the appointed address's record, so that the
record's current key is the manager whichever of its keys was named, before
a change of key and after it; event `Appointed(manager, epoch, tags)`), and
the structural `setRetention(address token, uint16 bps, uint256 cap, uint32
period)`, structural because it diverts a share of every holder's income to
the wallet, a rule per token since a cap is a quantity of one token (`bps`
at most 10000, a nonzero `cap` needing a nonzero `period`; the period
restarts; a token with no rule is retained at zero; `BadRetention` on a rate
above 10000 or a cap without a period; event `RetentionSet`); `appoint`
refuses the zero address (`ZeroAddress`). The standard reaches each of the
thirteen structural functions only through a call whose own data begins with
that function's selector: its only other calls as the company carry the
fixed selectors `object`, `init`, `pull`, `pay` and `transfer`, and its
read-only questions are `current` and `root` at the succession book,
`count`, `walk` and `bound` at the calculator, `company` at its organs,
`holds` along an upstream path and `balanceOf` at a token, none among the
thirteen; a seat moves only by its holder's own call, by the call of an
operator its holder approved through `approveSeats`, itself one of the
thirteen, or into the caller's own name by the call of the current key of
its holder's record (§5), a key other than the holder only once the holder
has handed its record on through `declare`, itself one of the thirteen; and
both books write under their caller alone, `record`, `strike` and `declare`
in the caller's own name and `accede` joining the caller to a record only
where that record's current key has declared the caller, so that a call
another contract makes at either for the company changes nothing in the
company's name beyond what the company itself declared. So the structural
reading over the first four bytes is exact.

`dismiss(address manager)` by any holder, a current key, ends the
appointment of `manager`'s record at once and advances its epoch, whichever
key of that record is named, so every proposal posted under it that is
neither final nor executed dies at its passage (`ManagerGone`), and one
already final is executed all the same; event `Dismissed(manager, by)`.
`managerOf(who)` answers for the record `who` belongs to.

## 5. The registry

`transferSeats(address to, uint256 n)` moves whole seats from the caller to
`to`, `n` at least 1 and at most the caller's seats that are on no hold,
`to` nonzero and neither the caller, the company, its wallet nor its ledger
(`BadSeats`, `ZeroAddress`); each side's seats are written as a checkpoint
against the clock (§6), so the move costs the same whatever is on the books,
and a holder whose seats reach zero leaves the holder list.
`approveSeats(address operator, uint256 n)` sets the caller's allowance to
`operator`, in seats, to `n` (set, never added to; zero withdraws it;
`ZeroAddress` on a zero operator; event `SeatsApproved(holder, operator,
seats)`; `seatAllowance(holder, operator)` serves it), and
`transferSeatsFrom(address from, address to, uint256 n)` is the operator's
move: `SeatsNotApproved` where the allowance is below `n`, the allowance
lowered by `n`, and then the same move as `transferSeats` from `from`, under
the same refusals, with the same checkpoints and the same `Transferred(from,
to, n)`. A holder moving its own seats calls `transferSeats`;
`transferSeatsFrom` asks an allowance of every caller, the holder included,
with one exception: the current key of `from`'s record takes into its own
name what stands under a former key of that record, with no allowance, by
`transferSeatsFrom(formerKey, itself, n)`, and from there a further move is
its own `transferSeats`. A record whose key changed several times is
gathered the same way from each former key. A refused move spends no
allowance.

`holdSeats(address from, uint256 n)` is an operator's hold: `n` of `from`'s
seats that are on no hold, taken out of the operator's allowance
(`SeatsNotApproved`, `BadSeats`), stay `from`'s and can be moved by nobody
but that operator. `releaseSeats(address from, address to, uint256 n)`, by
the operator that holds them (`BadSeats` beyond what it holds), ends the
hold over `n` of them: to `to`, which is the same move as `transferSeats`
under the same refusals, or back to `from`, which moves nothing; a release
gives no allowance back. Event `SeatsHeld(holder, operator, seats)` carries
what that operator still holds of the holder's; `heldSeats(holder,
operator)` serves that number and the holder's seats on hold under all
operators. A seat on hold is its holder's in every other way: it affirms,
objects, posts, dismisses, sweeps, is paid and is pulled for a contribution
as before; the registry, the seat count and the majority are what they were,
and an act every seat has affirmed still executes at once. Only moving is
held: the holder's own `transferSeats`, another operator's
`transferSeatsFrom` and the current key's gathering reach the seats on no
hold and no others. A hold is no structural act; a company's seats come
under one only after its structural `approveSeats`. An operator whose own
record changes key leaves its holds where the former key cannot release them
and the new one holds nothing; the standard's own operator is the book,
which has no key. A holder whose own record changes key while seats of it
stand on hold speaks for those seats no further until their operator
releases them: the former key is refused, the current key's gathering
reaches the seats on no hold alone, and what the former key affirmed before
stays counted by them.

Every entry of this section that reads its caller (`transferSeats`,
`approveSeats`, `transferSeatsFrom`, `holdSeats`, `releaseSeats`,
`bindWallet`, `acceptFunding`) admits a current key alone (`NotCurrent`,
§8). A company that holds seats at a table approves an operator there by a
structural act (`approveSeats`, one of the thirteen), and an act that has
the operator move seats within a standing approval passes on silence
(`chelek.proposal/1` §4.4); the book (docs/chelek-book-v1.md) is such an
operator, and a company's sale through it approves, sells and clears in one
proposal, so that no approval outlives the act. A minting refuses the same
three addresses and a seat count past 2^64 − 1. A binding has two halves:
`bindWallet(address funding, address payout)`, open to anyone and binding
the caller alone (`ZeroAddress` on a zero `funding`), names the wallet the
caller's contributions are pulled from and, where `payout` is nonzero, the
address the caller's revenue is paid to (event `Bound`);
`acceptFunding(address holder)`, by the wallet itself, is the wallet's word
that it funds `holder` (event `FundingAccepted`), one holder at a time; a
company's wallet speaks it through the wallet's `fund(table)`, a call of the
company's proposal, and no wallet is accepted by the code it runs, so a
company of any generation funds a table of any other. A holder whose wallet
is unnamed or unaccepted is pulled from nothing (a contribution dies). A
holder is paid as the current key of its record has bound: at that key's
payout, at that key's funding wallet, or at that key's own address, in that
order, so that what a former key bound receives nothing once the key has
changed. Nothing but these two calls writes a binding: an issue binds
nobody, and a company binding at an upper table does so by a structural act
of its own. `seatCount()`, `seatsOf(address)`, `holders()`, `holds(address)`
(true iff the seats are nonzero), `bindingOf(address)` (funding, payout,
accepted), `fundsFor(address)` serve the registry.

## 6. Attribution

`book(address token)` by anyone attributes what stands at the ledger in
`token` above `owed(token)`, the arrival; every withdrawal and every spend
by `pay` books its token first (§3), so this entry is a poke that moves the
attribution's moment earlier; a spend the wallet makes by an allowance (a
bid at a book, docs/chelek-book-v1.md §10) books nothing, and a client that
wants the retention's share in the wallet ahead of such a spend puts a `pay`
of zero in the token before it, or books the token itself. Revenue is paid
to the ledger, and a booking reads nothing else; what was sent to the
company's own address by mistake goes to the ledger by anyone's
`rescue(token)` (event `Rescued`), a stray being no part of an arrival, so
that no token's refusal ever gates a booking or a sweep; an arrival above
2^96 is booked in parts of 2^96, one per call; the retention's share is paid
from the ledger to the wallet first (a share of every arrival of that token,
capped per period where a cap is set, the period's remainder tracked in
`retention(token)`), a booking made inside a sweep retaining nothing, the
sweep being the veto; the rest is booked to the seats of this moment. The
share is paid at the booking, so a token whose issuer has frozen the
wallet's address holds, while a retention rule for it stands, every
withdrawal in that token until the table zeroes the rule by a structural
act; a frozen wallet is the issuer's act, answered by the table's exclusion
of the token, and the standard keeps no reserve at the ledger for it. A
token that keeps a fee on arrival is booked by what the ledger received; a
token whose balances move by themselves (a rebase, or shares rounded on
transfer) is outside the standard, a claim being a quantity of what the
ledger holds. A token that answers at two addresses over one balance is
booked at each address as though the other did not exist, so one arrival is
owed twice and the first holder to withdraw through both takes its share
twice, the second out of the others' shares; it is outside the standard, as
one whose balances move by themselves is. The accounting is by clock: every
seat change writes the holder's seats as a checkpoint against a global
counter, and every booking writes the running sum of the per-seat increment
(the rest times 2^40 over the seat count, floored) against the same counter,
so a booking costs one push whatever the registry, a seat change costs two
whatever the books, and a holder's share of a token is read at withdrawal as
the sum over the holder's intervals of constant seats of seats times the
increments booked inside each, floored once; the dust stays in the ledger
and is never anyone's. A claim anyone may make for a holder floors it then,
so in a token of few decimals a stranger who claims after every arrival
leaves the holder nothing of an arrival whose share is under one unit. Event
`Booked(token, attributed, retained)`.

`attributed(holder, token)` is the holder's balance over the bookings made
so far; a client adds the holder's share of what stands at the ledger
unbooked, net of the retention rule, to show what a withdrawal will pay;
`withdraw(token)` by the holder and `withdrawFor(holder, token)` by anyone,
present holder or past, book the token and pay it from the ledger as the
current key of the holder's record has bound: to that key's payout address,
to the funding wallet it bound where no payout is named, to that key's own
address where neither is (event `Withdrawn`). What stands unclaimed under a
former key is claimed by anyone for it and paid at the current key's
setting, and an address a former key bound receives nothing more. The
company raises its paying phase for the ledger's one call. The claim walks
the holder's checkpoints from the later of its last claim and the token's
first booking; `withdrawUpTo(holder, token, checkpoints)` by anyone
(`BadSeats` on zero) walks at most that many and leaves the rest to the next
call, so that no length of history, natural or pressed by one-seat
transfers, locks a balance. `owed(token)` is the total booked to the ledger
and unwithdrawn, `bookingCount(token)` the bookings so far.

## 7. The wallet and the ledger

`ChelekWallet` behind a proxy per company: `init()` once by its creator
(`Bound` after), `company()`; `pay(address token, address to, uint256
amount)` by the company alone (`NotCompany`), counted by the balance that
left (`TransferFailed`); `pull(address token, address from, uint256 amount)`
by the company alone and only while its pulling phase is raised
(`NotPulling`), an ERC-20 `transferFrom` of `from`'s allowance to this
wallet, counted by the balance that arrived (`PullFailed`); `allow(address
token, address spender, uint256 amount)` by the company alone and, its
selector being structural, by a majority: an ERC-20 `approve`
(`ApproveFailed` on a false answer) to whatever `spender` the majority
named, a wallet of any generation among them, since an allowance given away
is a spend given away, which a silent act can do already; a zero amount
revokes; `fund(address table)` by the company alone (`NotCompany`), the
wallet's word at `table` that it funds the company there
(`table.acceptFunding(company)`; event `Funded`), which moves nothing and is
read as a plain call, the allowance being the majority's act; `sweep(address
token)` by any holder of a seat at the company (`holds`, `NotHolder`
otherwise), which sends the whole balance to the company's ledger and calls
the company's `book`, so the sweep is booked in the same transaction and
without retention. Events `Paid`, `Pulled`, `Allowed`, `Funded(table)`,
`Swept(who, token, amount)`.

`ChelekLedger` behind a proxy per company: `init()` once by its creator,
`company()`, and `pay(address token, address to, uint256 amount)` by the
company alone and only while its paying phase is raised (`NotCompany`,
`NotPaying`), which the company raises for a holder's withdrawal and
for the retention's share at a booking and for nothing else, so no call
of an executing proposal reaches revenue, booked or not. Neither organ
accepts native value by call, and neither does the company; ether
forced onto the company by `selfdestruct` can leave only by a passed
proposal's `value`.

## 8. Succession

`setSuccessor` aims the pointer once; `successor()` serves it, the zero
address until then, and readers resolve past it as `chelek.charter/1` §8
says. A company whose pointer is aimed is closed: `propose` and
`executeProposal` are refused from then on (`Closed`), every proposal posted
before and not yet executed among them. The gate stands at the entry, so the
proposal that aims the pointer performs all its calls, and the closing takes
effect when it has executed; it is the old vessel's last proposal, and what
the vessel must settle goes into it: the allowances its wallet gave are
withdrawn, its retention rules zeroed, its record at the succession book
handed to the new company (`declare`), and the pointer aimed. That road
needs a posting, an affirming majority, an execution and two calls that move
no money, `declare` and `setSuccessor`, so no token, book or account in
trouble blocks it. An allowance withdrawn in the same proposal calls its
token's `approve`, and a call that fails reverts the whole proposal (§3):
the proposal withdraws an allowance only in a token that answers `approve`,
and where a token refuses at the execution the proposal is fired again
inside its window once the token answers, or the closing is posted again
without that allowance. What a closed vessel still does is take money and
pay it out: `book`, `withdraw`, `withdrawFor`, `withdrawUpTo`, `rescue` and
the wallet's `sweep` answer as before, seats move, are approved and held,
bindings are written, and every view serves; `affirm`, `object`,
`objectUpstream`, `consentIssue`, `dismiss` and `finalize` answer as before
and lead to no execution, so a reader of `standing()` reads `successor()`
beside it. What arrives at the old ledger is booked to the old registry and
claimed by anyone for any holder, at the setting of that holder's current
key; what is left in the old wallet goes home by any holder's sweep. The old
vessel is closed because nobody watches it once the table has moved: left
open, a silent spend there would pass its window unseen. The pointer is
aimed once and the closing has no undoing. The new company takes the record
up by a structural act of its own (`accede`), after which it acts wherever
the old company's address is named: at a venue where the old company is a
party, and at every table the old company holds seats at, where it gathers
those seats into its own name by the allowance-free move of §5. A
subscription at the old vessel's book can no longer be minted, every minting
being an execution, and with no receipt it returns once its last second has
passed (the book's document §9); seats there still trade, each from then on
a share of what the old ledger later books.

**Keys.** A holder, a manager, a payer and an operator are each an address,
and the key that acts for an address is the one the family's succession book
answers for it: `current(address)` at
`0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c`, the same address on every
chain the book stands on. Where no code stands at that address, where the
call fails, or where the answer is not 32 bytes, every address is its own
current key and the contract behaves as though no key had ever changed;
where the book arrives later, the rule holds from that block. Thirteen
entries read their caller and admit a current key alone (`NotCurrent`):
`propose`, `object`, `objectUpstream`, `affirm`, `consentIssue`, `dismiss`,
`bindWallet`, `acceptFunding`, `transferSeats`, `approveSeats`,
`transferSeatsFrom`, `holdSeats` and `releaseSeats`; the gate of a gated
issue admits its payer only as a current key. `withdraw` and `withdrawFor`
set no such gate, a claim being anyone's to fire and its destination the
current key's (§6). The wallet is untouched by any of this and asks the
company `holds(caller)` alone: a former key may still `sweep`, which sends
the wallet's balance to the ledger and no part of it to the sweeper, and a
contribution is still pulled from the funding wallet a former key bound,
each until the current key has gathered the seats into its own name (§5),
one transaction. A record changes key on each chain separately: a holder
that changes key does so on every chain its company stands on, and on a
chain where it has not, the former key still acts. A contract as caller is
read the same way: a company that never declared at the book is its own
current key, and an upstream objection is admitted at the upper table from
the lower company's current key; a link of its path whose record has passed
to another key links the objection by its seats until the current key has
gathered them. An appointment follows its record (§4); an affirmation is
kept under the address that gave it and counted by the seats that address
holds at passage, so one given by a former key counts for nothing once its
seats are gathered, and the current key affirms for itself. The succession
pointer of this section is another matter than a record at the succession
book: the pointer names the next generation of the company's contract on its
own chain, and the record names the key that acts for the company's address.
A company hands its own record on, and takes up another's, by structural
acts, `declare` handing it on and `accede` taking one up (§3): from the
accession on, whoever reads `current(company)` finds the acceding address,
or the key at the end of the hand-ons since made from it, each made by a
`declare` of the key then current and the `accede` of the key it names, at a
venue where the company is a party and at every table it holds seats at, and
an accession is never unmade. A company that takes up another's record joins
it with its own address, so that an appointment kept under its own address
lapses (§4). The book lets a declaration be made again toward another
address until it is acceded to, admits no undeclaring, and lets an address
that has declared or acceded accede to nothing more, so a company takes up
one record at most, and before it declares its own.

**Chains.** A company does business on a chain by standing there whole: one
copy per chain, each a company of this standard in full with its own
registry, wallet, ledger, proposals and book, founded by a charter of its
own that names its chain and seats the holders as they then stand, each
holder under its current key, at the address that charter determines, which
differs from chain to chain (`chelek.charter/1` §6.1). A proposal is posted,
passes and is executed on the one chain its copy stands on. Which companies
are copies of one another is recorded in the copies book `ChelekCopies`, one
contract with no proxy, no owner and no value, at one address on every
chain: `record(uint256 chain, address copy)` records under its caller the
caller's copy on another chain (`OwnChain` for the chain it is called on,
`ZeroCopy`, `AlreadyRecorded` where the caller already holds a record for
that chain; event `Recorded(company, chain, copy)`), `strike(uint256 chain)`
strikes the caller's record (`NotRecorded`; event `Struck(company, chain,
copy)`), `copyOf(company, chain)` serves a record and `chainsOf(company)`
the chains a company holds records for. A copy is replaced by a strike and a
record in one proposal. The book asks nothing of its caller: a record stands
under whoever made it, and what it means is the reader's. The reading
clients apply, decidable offline: company X on chain A and company Y on
chain B are copies of one another iff the book on A answers `copyOf(X, B) ==
Y` and the book on B answers `copyOf(Y, A) == X`; a record one side alone
has made is a claim and nothing more. The copies of X are X and every Y so
paired with it; they are aligned where every two of them are so paired, a
client shows a set that is not aligned as it is, and a transfer or a minting
across chains presumes alignment. Recording and striking are structural acts
(§3). To add a chain, a copy is founded there, each standing copy records it
by a structural act, and the new copy records each of them by structural
acts of its own; retention, managers and bindings are each copy's own and
are set there anew. To leave a chain, each remaining copy strikes it, and
the copy struck remains a company on its own chain in the hands of its
registry. Where a chain has no succession book, copies book, calculator or
logic yet, anyone deploys them first under the family's and this standard's
fixed salts.

## 9. The views a venue's client reads

For a venue's client in company mode, three views and one write path:

| view | returns | use |
|---|---|---|
| `calendarBound()` | `uint256` | the worst calendar span of the shortest window under the current schedule, compared against the venue's windows before an export |
| `wallet()` | `address` | the company wallet: the address a venue pays a buying company back at, the funder of whatever the company pays in at a venue, the address a spend's `pay` leaves from |
| `ledger()` | `address` | the company ledger: the address a venue pays a selling company at, where every payment to the company is sent and booked |

and the wallet's `pay(address token, address to, uint256 amount)`, the one
call an exported proposal writes where the company's money moves, with `to`
the instance or whoever the act pays. `holds(address)` serves the sweep's
and the upstream objection's credential and is read by the family's own
contracts, not by a venue's client. A company acting at a venue is the
caller of every call its executing proposal makes, so a consent registered
at a venue's logic is recorded under the company's address. The full ABI of
the six contracts is `out/` after `forge build`, and their code hashes and
addresses are in CODEHASH.md.

## 10. Own events

    Founded(bytes32 indexed charterHash, uint256 seats, uint256 window, uint256 offset, address wallet, address ledger)
    Proposed(uint256 indexed id, address indexed proposer, bytes32 digest, bytes32 fileHash, uint256 deadline, uint256 expiry, bool structural)
    Objected(uint256 indexed id, address indexed by)
    Finalized(uint256 indexed id)
    Affirmed(uint256 indexed id, address indexed by)
    Executed(uint256 indexed id, address indexed by)
    Booked(address indexed token, uint256 attributed, uint256 retained)
    Withdrawn(address indexed holder, address indexed token, address to, uint256 amount)
    Transferred(address indexed from, address indexed to, uint256 seats)
    SeatsApproved(address indexed holder, address indexed operator, uint256 seats)
    SeatsHeld(address indexed holder, address indexed operator, uint256 seats)
    Minted(address indexed holder, uint256 seats, address payer, uint256 amount)
    Bound(address indexed holder, address funding, address payout)
    FundingAccepted(address indexed wallet, address indexed holder)
    IssueConsented(uint256 indexed id, address indexed payer)
    ScheduleSet(uint256 window, uint256 offset)
    SuccessorSet(address indexed successor)
    Appointed(address indexed manager, uint32 epoch, string[] tags)
    Dismissed(address indexed manager, address indexed by)
    RetentionSet(address indexed token, uint16 bps, uint256 cap, uint32 period)
    Rescued(address indexed token, uint256 amount)

and on the wallet `Paid`, `Pulled`, `Allowed`, `Swept`, `Funded`; the book's
events are in docs/chelek-book-v1.md. The other views: `charterHash()`,
`ledger()`, `proposalCount()`, `proposalOf(id)` (proposer, state,
structural, deadline, expiry, the effective window, digest, fileHash, token,
share, the affirmers' seats now; the state is 0 pending, 1 executed, 2
objected, 3 final), `standing()` (§3), `callsOf(id)`, `issueOf(id)`,
`affirmersOf(id)`, `hasAffirmed(id, who)`, `issueConsented(id, payer)`,
`seatsAtPosting(id)`, `seatAllowance(holder, operator)`, `heldSeats(holder,
operator)`, `managerOf(who)` (active, epoch, tags, of `who`'s record),
`retention(token)`, `pulling()`, `paying()`, `foundingSalt()`, `LOGIC()`,
`PROXY_CODEHASH()`, `WALLET_LOGIC()`, `WALLET_CODEHASH()`, `LEDGER_LOGIC()`,
`LEDGER_CODEHASH()`.

## 11. Invariants the tests hold

1. The registry's seats sum to `seatCount()`, the list carries no
   address twice, every listed holder holds and nobody off the list
   does, and the count is the founding's plus what issues minted
   (invariant fuzz, under random transfers and issues).
2. `owed(token)` never exceeds the ledger's balance, and the attributed
   balances of everyone who ever held never exceed `owed`, the difference
   being the dust of the floored accumulator: under one unit per holder and
   per claim made, plus bookings x seats / 2^40 at any seat count up to the
   universe and any arrival up to the part size (invariant fuzz; fuzz;
   symbolic on the per-seat increment).
3. A proposal executes at most once, never before its deadline without
   unanimity, never after its expiry, never after an objection, never
   without a majority where structural, never where the manager that posted
   it was dismissed or reappointed before it passed; an objection is
   admitted inside the window and refused from the deadline second on; the
   majority and the appointment are read once, at passage, which is the
   finalization or the execution of a proposal never finalized, and a final
   proposal reads neither again, whatever seats and managers do after; a
   final proposal is never objected to and ends by its execution or its
   expiry; a failing call reverts every pull, mint and call of the act;
   unanimity and the majority are read from the seats the affirmers hold at
   passage; every execution the random play lets through satisfied each of
   these at that moment, and every refusal left the act pending and moved
   nothing (invariant fuzz).
4. The four exits and no fifth: the ledger holds what arrived less what
   claims paid out and the retention crossed; the wallet holds what
   contributions and issues pulled, what was given and what the
   retention crossed, less what spends paid, sweeps carried home and an
   allowed spender drew; the company's own address holds strays alone;
   no phase is left raised between transactions (invariant fuzz). The
   wallet pays, allows and speaks its funding word for the company
   alone, pulls for the company alone and only while the company
   executes a contribution's pulls or an issue's payments, sweeps for a
   holder alone; the ledger pays for the company's
   withdrawals and retention alone; the company itself, by a call of an
   executing proposal, is refused at `pull` and at the ledger's `pay`
   outside their phases; neither the company nor its organs accept
   native value by call, and value forced onto the company's address is
   spent only by a call of a proposal.
5. A contribution pulls exactly `share x seats` from every holder's named
   and accepted wallet or nothing at all, whatever the seats and the share,
   and passes on silence bounded by each wallet's allowance; an issue pulls
   from a payer only on the payer's own word for that proposal and binds
   nobody; a gated issue, priced or naming a payer that is not its holder,
   is fired by its payer alone, a current key, and only while the seat count
   stands where it was posted, so an act with two gated payers never fires,
   and an issue at no price whose every element names its holder as payer is
   fired by anyone; a wallet's word names one holder and accepting another
   unbinds the first; the company cannot speak a funding word for itself; a
   wallet named without its word, a fee-on-transfer or a false-answering
   token kills a contribution; no call of a proposal can pull, pay from the
   ledger, or reach revenue, since revenue lands at the ledger and never at
   the acting address.
6. `found` accepts at a proxy's address the charter's values and no
   others: any one field changed refuses the founding, the chain's id
   is in the salt and in every digest, a second founding is refused,
   the logic contract itself is nobody's company, and the organs stand
   at the addresses the company derives with the standard's code hashes.
7. The walk, the bound, the founding salt and the proposal digest equal
   the two criteria's answers on every vector of the seed-1 corpora
   (test/Chelek.vectors.t.sol); the two bound computations agree on
   fuzzed masks while the walk agrees with a second-by-second count;
   under any schedule the walk is strictly forward, lands at the end of
   a watched second, is at least the window in calendar time and grows
   with the window; a schedule change moves no clock already set.
8. The company's own structural state changes only through a call
   whose caller is the company; every locked entry of the company
   ordered by its own executing proposal is refused with the lock's
   error; a re-entry from a token inside a withdrawal, a booking, a
   contribution's pull, an issue's payment or an executing call, from a
   named upper inside
   `objectUpstream`, from a named table inside the wallet's `fund`, or
   from another company executing into this one, is refused, the act
   landing whole or not at all; a seated token's sweep from inside a
   pull unwinds.
9. A seat change costs the same whatever is on the books, a booking of
   any token by anyone changes no seat's cost, a founding and a
   schedule change cost at most about 1.5 M whatever the mask, a claim
   can be taken in slices whatever the history and pays what the claim
   whole would short of at most one unit per slice, and affirmers grow
   only by distinct addresses, an act with fifty of them still executing.
10. A withdrawal and every `pay` book first: a withdrawal books its token
    before it pays, and an execution books the token of every `pay` it
    orders at the wallet before any call runs, reading the token from the
    call's first word, a word with dirty high bits killing the call and
    trailing bytes changing nothing; a spend by an allowance books nothing
    (§6, docs/chelek-book-v1.md §10); money attributed to the seats is never
    reached by a spend, the retention's share alone crossing to the wallet,
    and only at a booking.
11. The retention takes at most bps of every arrival, never more than
    the cap in a period, the period aligned to the rule's start and
    the count reset when it rolls; at the full rate everything crosses
    to the wallet and nobody is owed (fuzz, symbolic, invariant fuzz).
12. The structural detector answers by a call's first four bytes alone, for
    each of the thirteen selectors and none of their neighbours, whatever
    the target and whatever follows; the bit count and the logarithm the
    walk and the bound rest on, which stand in the calculator, are exact for
    every word (fuzz, symbolic).
13. A token that returns nothing and refuses a nonzero-to-nonzero
    approval works at every exit, an allowance being changed through
    zero; a token whose balances shrink under the ledger pays no claim
    more than its share, the shortfall falling on the claims after it
    until an arrival covers it.
14. The seat allowance is set and never added to, zero withdraws it, and
    `transferSeatsFrom` equals `transferSeats` in every refusal, checkpoint
    and event, a refused move spending no allowance (differential fuzz
    against the holder's own move over one history and one future: the
    refusal's bytes, the events, the registry, and every holder's
    attribution); seats are conserved and both sides' checkpoints written
    whichever road a seat takes (invariant fuzz). A company's approval of an
    operator at an upper table needs a majority, half being short of it, and
    no manager can post it; under a standing approval an act that has the
    operator move seats passes on silence; an act that approves, moves and
    clears leaves no allowance, and a manager's silent act moves no seat
    after it.
15. Keys: with the succession book standing, a former key is refused at each
    of the thirteen entries that read their caller and at the gate of a
    gated issue, the current key of a record gathers into its own name, with
    no allowance, what stands under each former key of it and on no hold,
    and moves it to no one else without an allowance; what a former key left
    unclaimed is paid at the current key's setting; an allowance a former
    key gave stays spendable by its operator; an appointment follows its
    record from key to key, a dismissal naming any key of the record ends
    the one appointment, and a manager still posts no structural act; with
    no book at the address, a book that does not answer, or an answer that
    is not 32 bytes, every address is its own current key and nothing
    differs from a chain without the book; a book that arrives later rules
    from that block (tests against the family's own book's code at its
    address, and against a stub).
16. A finalized issue stands alone: while `standing()` is nonzero the seat
    count does not move, no other issue is finalized or minted, and an act
    every seat has affirmed waits for its deadline; the mark falls at the
    standing issue's execution and after its expiry second, the expiry
    second itself still standing; at most one stands; an issue at no price
    whose proposal carries no share, once final, is fired inside its expiry
    by its payer where it is gated and by anyone where it is not, unless a
    call it carries fails, the record of a gated element's payer has changed
    key since, or the pointer has been aimed.
17. Holds: a holder's seats on hold never exceed its seats and equal the sum
    of what each operator holds of them; a hold is taken out of the
    operator's allowance and released by that operator alone, to another
    address as a transfer or back to the holder as nothing, the holder's own
    move, another operator's and the current key's gathering reaching the
    seats on no hold alone; a holder all of whose seats are on hold posts,
    affirms, objects, dismisses, is paid and is pulled as before, a
    structural act counts its seats, and an act every seat affirmed executes
    at once (invariant fuzz).
18. The calculator's three answers equal the company's views, the deadline
    and expiry of every proposal, a second algorithm and the criterion's
    vectors; on a chain without it `found` is refused (`OrganFailed`) and
    the same proxy is founded once it is deployed; a schedule change counts
    its minutes through it, and a mask that watches none is refused as
    before.
19. The road of a succession, walked whole in every round: the old vessel's
    last proposal withdraws its wallet's allowances, zeroes its retention,
    hands its record on and aims the pointer; the new company accedes and
    gathers the old one's seats at other tables; from then on the old vessel
    posts and executes nothing, what arrives at its ledger is claimed as
    before and its wallet is swept as before. In every reachable state where
    the company names no successor, is the current key of its own record,
    and the address it names has entered no record, a structural proposal
    holding only the succession book's `declare` and `setSuccessor`,
    affirmed by a majority, by fewer addresses than a transaction holds (§3)
    and unobjected inside its window, executes once the window is over; once
    the pointer is aimed `propose` and `executeProposal` are refused for
    ever and `book`, the claims and the wallet's `sweep` answer for ever
    (invariant fuzz).
20. The copies book writes under its caller alone: a record for the chain it
    stands on, a zero copy and a second record for one chain are refused, a
    strike leaves the chain free to be recorded again, `chainsOf` is the
    chains recorded under any order of records and strikes, and the reading
    of §8 answers as written where both sides recorded each other, where one
    side alone did, where the two name different addresses, and where one
    pair of three is missing; a company records and strikes by structural
    acts, and a contract that calls for a company records under itself.

The default profile runs each fuzz 256 times and the invariant play 64 runs
of 32 calls; the deep profile (`FOUNDRY_PROFILE=deep`) 4096 times and 256
runs of 300 calls with no call reverting; under halmos the logarithm and the
minute are proved for every input and the retention check finds no
counterexample, while the two nonlinear checks (the per-seat increment, the
bit count) exceed the solver's time and rest on the fuzzers. The adversarial
audit that produced the threat model, the tests and the findings is recorded
in docs/chelek-standard-v1-audit.md.

## 12. Succession of the standard

Until a company is founded under the standard for use, a change to a byte of
the sources or to a pinned setting replaces the table of CODEHASH.md in
place, the literal `chelek/1` and the six salts staying. From the first
company founded for use, such a change is a new standard: new logic
addresses, new `proxyCodeHash`, `walletCodeHash`, `ledgerCodeHash`,
`bookCodeHash`, `clockCodeHash` and `copiesCodeHash`, a new table in
CODEHASH.md beside the old, and a succession by every company that wants it:
its last proposal there settles what it must and aims `setSuccessor` at a
company founded on the new logic, after which the old vessel is closed and
takes and pays out money alone (§8). Every deployable contract's runtime
code stays under EIP-170's 24576 bytes; `forge build --sizes --skip test
--skip script` is the measure (company 23,695, wallet 2,557, ledger 879,
book 14,913, calculator 2,236, copies book 1,130), and forge 1.8.3 is the
toolchain every measure is taken under; the deep profile of `foundry.toml`
changes only how much the fuzzers run, never the compile. The two document
laws do not change with the contract unless the values they fix change.
Generations coexist: the company, the wallet and the ledger read no code
hash, a link of the veto's chain, a funding wallet and an allowance's
spender being read from registries and words alone, so a company of any
generation holds seats at, funds and vetoes through a company of any other,
and a table never needs its holders to move with it. The book reads no code
hash either: it carries the company logic's and the wallet logic's addresses
as constants and knows a company and a company's wallet by derivation from
them (docs/chelek-book-v1.md §1, §2), so a book serves the companies of the
generation it was compiled beside, and a company whose wallet runs another
wallet logic cannot name that wallet as its payer there.
