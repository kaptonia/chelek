# CHELEK book v1: the seat-trading document

The document of `ChelekBook`, the book of bids of the CHELEK standard
(sources chelek/standard/src/ChelekBook.sol). The rules of the company's own
contract, of its wallet and ledger, of the calculator and of the copies book
are in docs/chelek-standard-v1.md, which this document cites as the
standard's document by section; the two document laws are `chelek.charter/1`
and `chelek.proposal/1`. The contract source is the authority; this document
is a map.

---

A seat is two things: a share of everything the company books from now on,
and one veto over every proposal. `transferSeats` moves it and moves no
money. The seat allowance of the standard's document §5 lets an operator
move a holder's seats inside one transaction, and `ChelekBook` is the
operator the standard ships: the place a seat changes hands for money, and
the place a table takes money for new seats. The company's contract knows
nothing of the book; the book is an operator among others at
`transferSeatsFrom`, `holdSeats` and `releaseSeats`, and a payer among
others at an issue.

Every quote a client shows from a book is escrowed money under a term its
buyer wrote. An order states a price a seat, a number of seats and a last
second, and its money stays at the book through that second whether or not
anyone takes it. The buyer chooses how long its money is committed, the
choice once made is not unmade, and what the buyer gives up for that time is
the measure of its intent. There are two orders. A **bid** buys seats that
exist: a holder sells into it and is paid. A **subscription** buys seats to
be minted: the company mints into it by a proposal of its own, and its
wallet is paid. Buyers bid and sellers take; there is no ask, no matching,
no auction and no market maker.

Each order takes one of two forms, by whether its buyer names signers. With
none, the order settles in the call that takes it, seats and money together,
at a company that stands on one chain. With signers, the buyer's own keys,
taking the order sets its money apart for one deal; the seats are then put
in place on every chain the company stands on, the buyer reads every chain
and signs one receipt, and the same receipt lets each chain go, the chain of
the money moving seats and money in one call (§5 through §9). Every buyer
signs for itself alone: no receipt is owed by two buyers, and no buyer's
receipt moves another's money or seats.

## 1. One book per company

One logic, deployed through the public deployer under
`keccak256("chelek/1/book")`; one EIP-1167 proxy per company, created by the
logic itself by CREATE2 with the company's address, left-padded with zeros
to 32 bytes, as the salt:

    bookOf(c) = create2(bookLogic, pad32(c), keccak256(initcode(bookLogic)))

No owner, no upgrade, no pause, no fee, no native value (no `receive`, no
payable entry, no fallback).

| entry | where | caller | what it does |
|---|---|---|---|
| `open(address company)` returns the book | the logic's address | anyone | `company` must be a company of the standard (`NotCompany`): the address `create2(DEPLOYER, company.foundingSalt(), keccak256(initcode(logic)))`, which the public deployer derives under the company proxy's initcode from the founding salt `company` itself reports, that salt being nonzero; creates the book at `bookOf(company)` (`OpenFailed` if it does not land there) and binds it to the company in the same call (event `Opened(company, book)` on the logic); opened already, it answers the address and changes nothing |
| `bookOf(address company)` | anywhere | view | the derived address, opened or not |
| `init(address company)` | a book | the logic alone, once | the binding `open` performs (`NotLogic` otherwise) |

Every other write answers on a book and nowhere else: called on the logic it
is refused (`NotBook`), and `open` called on a book is refused (`NotLogic`).
A book once opened stays. The logic carries the addresses of the standard's
company logic and wallet logic as the constants `COMPANY_LOGIC` and
`WALLET_LOGIC`, the address of the family's succession book, whose
`current(address)` it reads (§2), and the address of the standard's copies
book, whose `chainsOf(address)` it reads (§3), and takes no contract's code
hash for an identity: it knows a company by where it stands. No contract but
the standard's proxy stands at an address the public deployer derives under
the proxy's initcode (two CREATE2 derivations never meeting at one address,
the premise every address of this standard rests on), that initcode writes
no storage, and the proxy there holds a nonzero founding salt only once
`found` has proved the address from the charter's values; so an address that
is `create2(DEPLOYER, s, keccak256(initcode(logic)))` for the nonzero salt
`s` it reports is a founded company, and a contract of the same code hash
made any other way, whatever its storage says, is none and opens no book. A
proxy never founded reports the zero salt, which is no founding salt, and
opens no book. The address `bookOf(company)` identifies a company's book,
and `bookCodeHash` alone does not: a copy made elsewhere by the 55-byte
initcode is bound to no company and refuses every write, and one whose
creation code wrote the book's storage answers for whatever company and
whatever bids its maker wrote, with nothing escrowed behind them. A client
deposits at the address it derives and nowhere else. Each company's escrow
stands at its own book's address: a token issuer that freezes one book
reaches one company's orders, and no entry of one book moves another's
balance. All books run one logic.

Constants: `MAX_CANDIDATES` 32, the most candidates and the most named
buyers one sale reads; `MAX_SIGNERS` 8, the most signers one buyer names.

## 2. Admission, payers, money

A buyer, at a bid and at a subscription alike, is any address but the
company itself whose binding at the company stands on both halves
(`bindingOf(caller).accepted`; `NotAdmitted` otherwise), so that a seat it
takes leaves no contribution unpullable. Admission is read when the order is
placed and never again: a buyer that unbinds afterwards is filled and minted
all the same. The company's organs speak a fixed handful of selectors, none
of which a book answers, so neither is ever a caller.

The book reads the succession book the company reads, at the same constant
address and by the same view, and where that book does not stand or does not
answer every address is its own current key (the standard's document §8,
Keys). An entry that reads its caller admits a current key alone
(`NotCurrent`): `bid`, `bidAcross`, `sell`, `sellAcross`, `freeze`,
`subscribe` and `subscribeAcross`. Money that goes back goes to the current
key of its payer's record, which is the payer where its key never changed
and where it is a company's wallet: a bid past its last second and a lock
past its last second alike, the rule by which the company pays a holder at
its current key's setting. Returned to the address written, the money of a
buyer whose key was stolen and changed would pay the thief. A sale's
proceeds go where the seller's own call says. Seats bought on the chain of
the money, and seats minted into a subscription with no signers, stand under
the address that placed the order; on every other chain, and in a minting
with signers, they stand under the receiving address the buyer reads before
it signs. Where an address has changed key the current key gathers its seats
(the standard's document §5). The entries anyone may call (`withdraw`,
`release`, `thaw`, `collect`, `unlock`, `mint`) set no such gate. A key that
has been replaced therefore acts at no entry of a book that reads its
caller: the seat allowance it left serves no sale of its own, and its orders
run to their last second, their money going to the current key.

The `payer` of an order is the caller, or the address a company wallet of
the caller stands at, `walletOf(caller, walletLogic)` of `chelek.charter/1`
§6.2 (`BadPayer` otherwise). The address is computed from the caller's and
never asked of the caller, so no caller names another's address as its
wallet, and only the caller can have put a contract there. The caller is
whoever commands the calling address: a contract that forwards any call for
anyone is everyone's caller, and an allowance a book is left from it, or
from the address derived from it, is everyone's to spend. Seats bought are
the caller's; what goes back goes to the current key of the record of the
payer the money came from. Two bounds hold the standing allowances others
give a book, and they are the whole of what keeps a third party from using
them: the book draws on an allowance only inside the call of the one who
gave it.

- a book moves and holds no seats but the caller's own: every
  `transferSeatsFrom` and every `holdSeats` it makes has the caller of that
  very call as `from` (`sell`, `sellAcross`, `freeze`);
- a book pulls no money but the caller's own, or that of the wallet address
  derived from the caller's (`bid`, `bidAcross`, `subscribe`,
  `subscribeAcross`).

The entries anyone may call afterwards (`withdraw`, `release`, `thaw`,
`collect`, `unlock`, `mint`) send seats already on hold and money already
escrowed to the destination recorded when the order, the hold or the lock
was made, or back where they came from, and nowhere else, whoever calls
them.

Any ERC-20 serves. Money enters by `transferFrom` counted by the balance
that arrived, and what arrived other than what was due refuses the entry
(`PullFailed`), so a token that keeps a fee from what it delivers never
enters; money leaves by `transfer` counted by the balance that left
(`TransferFailed`); a token that returns nothing is taken at its word. A
token that debits its payer more than it delivers, or charges the sender on
the way out, is outside the standard, as one whose balances move by
themselves is (§12). A token that begins keeping a fee from what it delivers
after the money entered pays every exit short by that fee, the book counting
what left it. Every entry that writes, `init` excepted, is under one lock
(`Reentered`), and each step writes its state before the call it makes;
`note` and the views take none. A book takes no seat into its own name:
seats on its hold stay in their seller's name at the company. Seats a holder
transfers to a book's address stay there for good, and what is withdrawn for
them stays at the book. A book's balance in a token is at every moment what
its bids still hold and what its locks of §7 hold; anything above that was
sent to it past every entry and stays, the book having no entry that takes
it out.

## 3. Bids

| entry | caller | what it does |
|---|---|---|
| `bid(address token, uint256 price, uint256 seats, address payer, uint256 until, uint256 posted)` returns `bidId` | an admitted buyer, a current key | `price` and `seats` at least 1, `until` after now, and the company's proposal count no more than `posted` (`BadBid`; a product `price × seats` past 2^256 reverts by the arithmetic check); escrows `price × seats` from `payer`; names no signers; records `posted`; event `BidPlaced(bidId, bidder, token, price, seats, payer, until)`; ids count from 1 |
| `bidAcross(address token, uint256 price, uint256 seats, address payer, address[] signers, uint256 until)` returns `bidId` | an admitted buyer, a current key | the same bid with its signers, 1 to `MAX_SIGNERS` of them (§5; `BadList`); `sell` passes such a bid over and `sellAcross` takes it (§7); `signersOf(bidId)` serves the signers |
| `sell(address token, uint256 n, uint256 minPrice, address[] buyers, uint256[] bidIds, address to)` returns `(sold, proceeds)` | a holder that approved the book, a current key | below |
| `withdraw(uint256 bidId)` | anyone | after the bid's `until`: what the bid still holds goes back to the current key of its payer's record and the bid is gone; a bid with no signers leaves so before `until` as well, once the company has posted more proposals than the bid names; `NotWithdrawable` otherwise; event `Withdrawn(bidId, bidder, amount)` |

**The term.** A bid stands through its `until`, and no entry takes its money
out before: there is no cancellation and no notice. Sold into in part, the
rest stands on. The buyer wrote the term, and the time its money cannot be
used elsewhere is what the bid costs it whether or not a seller comes. What
the book cannot tell is a sale undone off the book: a holder sells into the
bid and hands the price back, and the buyer hands the seats back. A buyer
that holds seats of the company under another address does it alone, at the
cost of as many seats as it bid for; any other buyer needs a holder willing
to. Through the book itself a bid's money returns before `until` in one
case, the one under The table below.

**The sale.** A sale sells up to `n` of the caller's seats into the bids
named, in the order given, each at its own price, and sends the proceeds to
`to`. `n` is at least 1, `to` is nonzero, and `buyers` and `bidIds` hold at
most 32 each (`BadSale`). `buyers` non-empty confines the sale to bids those
addresses placed; empty, the sale is open. A candidate is passed over
exactly where it is gone or was never placed, is in another token, asks
below `minPrice`, was placed by the caller's address, names signers, is
outside a non-empty `buyers`, is past its `until`, or names fewer proposals
than the company has posted. Every other candidate fills `k`, the lesser of
what is still to sell and what the bid still wants: the bid is lowered by
`k` or deleted, the company's `transferSeatsFrom(caller, bidder, k)` moves
the seats, and `price × k` joins the proceeds, paid to `to` in one transfer
at the end; event `Filled(bidId, bidder, seller, seats, paid)`. The sale
ends when `n` are sold or the candidates run out; with nothing sold it
reverts (`NothingSold`). The cases passed over are all the cases in which
the company would refuse the move for the bid's sake (a bid by the company
is refused when placed, and one placed by the seller's address is passed
over here), so no bid can make a sale revert; a seller without the allowance
or without the seats reverts its own sale. A candidate may be taken by
another sale first, the bidder's own from another address among them, and
the sale then fills the next candidate or reverts; a seller's `minPrice` and
its further candidates are what it has against that. A fill moves the seat
alone: what was booked to the seller's seats before the sale stays the
seller's (the standard's document §6).

**One chain.** A sale that settles on no receipt is a sale at a company that
stands on one chain. `sell` asks the standard's copies book whether the
company records a copy of itself on any other chain and refuses where it
does (`NotAlone`); where the copies book does not stand on this chain
nothing is recorded there, and the sale goes. At a company on several chains
a seat is a seat on each of them, a buyer names signers, and `sellAcross`
takes its bid (§7). The record of another chain is a proposal like any
other: posted, it voids the bids placed at the count read before it, and a
buyer whose bid was sold into before it was posted is a holder inside its
window, with a holder's objection to a copy whose registry differs.

**The table.** A bid with no signers is a price for a seat of the table its
buyer read, and nobody asks the buyer again before a sale settles. So the
bid names `posted`, the most proposals the company may have posted when it
is sold into. The buyer reads the company's `proposalCount()` and every
proposal not yet executed, pending or final, takes what those will do as
part of the table it prices, and writes that count. Every act of the company
at its own table goes by a proposal, an issue, a spend, a closing, a record
of another chain, an appointment and a schedule alike, and the count never
falls: while it is no more than `posted`, nothing has been posted that the
buyer did not read, and a sale settles; once it is more, the bid is void, no
sale reaches it, and anyone withdraws it at once. A proposal posted ahead of
the bid in its own block leaves it unplaced (`BadBid`). So an issue, a
spend, a closing or a record of another chain posted after the bid was
placed never meets it, executed before the sale or after. What a holder does
alone, the dismissal of a manager or a change of its own binding, posts
nothing: it can leave a proposal the buyer read unexecuted, and adds nothing
the buyer did not read. An objection the company makes at a table above it
comes by `objectUpstream` from any holder below it, at any depth, and posts
nothing here.

A buyer may write a count above the one it read. Its bid then stands through
that many further proposals, whatever they are, an issue passed while it
stood and executed after its sale among them, and a seller reads in `posted`
how far a bid goes. Any holder and any manager posts a proposal: a bid at
the count read lasts until the company next acts, a bidder that may post
voids its own bid so, and a table that acts often is bought into with
signers. A bid with signers carries no such tie: its buyer reads the table
before it signs.

The count holds the proposals and nothing else. What the wallet holds, and
what the ledger holds unbooked, may be booked to the seats of that moment
before a sale, by any holder's sweep and by anyone's booking; a price is
offered for a seat without them.

## 4. Subscriptions

| entry | caller | what it does |
|---|---|---|
| `subscribe(address token, uint256 price, uint256 seats, address payer, uint256 until, uint256 posted)` returns `(deal, lockId)` | an admitted buyer, a current key | `price` and `seats` at least 1, `until` after now, and the company's proposal count no more than `posted` (`BadBid`); names no signers; takes `price × seats` from `payer`, the payer's rule that of a bid; the money is a lock (§7) whose payee is the company's `wallet()`; the deal is named (§5); records the seats, the subscriber and `posted`; events `Locked(lockId, deal, payer, token, amount, payee, until)` and `Subscribed(lockId, deal, subscriber, price, seats)` |
| `subscribeAcross(address token, uint256 price, uint256 seats, address payer, address[] signers, uint256 until)` returns `(deal, lockId)` | the same | the same subscription with signers, 1 to `MAX_SIGNERS` of them (§5; `BadList`); reads no proposal count |

A subscription asks for `seats` new seats at `price` each, whole or not at
all, and commits its money through `until`: no entry returns it before. The
company answers by a proposal of its own that mints those seats (§8). With
none of its own signers, a subscription is minted by anyone once the company
has passed that proposal, the book itself reading that the proposal is
exactly that minting, and the same call pays the wallet. With signers, the
minting is fired on their receipt, the subscriber having read every chain,
and on this chain the call that mints pays the wallet (§8). Subscriptions
stand side by side as bids do, each a price a seat, and the company answers
the one it chooses; a subscriber that would take its seats in lots places as
many subscriptions.

A subscription with no signers stands, as a bid with none does, on the
proposals its subscriber read. It names `posted`, and it is minted only by
the last proposal the company has posted, while the company has posted no
more than that (§8). A subscriber that read the table writes the count it
read and one, the one its own minting: the company's next proposal then
mints it and nothing else does. The subscription comes first: a minting
names the deal of a lock that exists. One posted ahead of its subscription
names a lock number that anyone's subscription or sale can take before it,
and then mints nobody; the subscription meant for it, whose subscriber read
the count with that minting on the table and wrote that count and one, is
minted by the company's next proposal where that proposal is its minting,
and is free from the proposal after. No act posted beside the minting runs
behind it. Once the company has posted more, the subscription is void and
anyone unlocks it at once (§7). Of several such subscriptions made at one
count the company's next proposal mints one, and the others are free from
the proposal after it. A proposal that is not its minting takes the place a
subscription left for one: the subscription then waits for the company's
next proposal, or for its `until` where the company posts no more, a closed
company among such. A minting that can no longer be fired leaves it waiting
in the same way: a minting is void once the seat count moves (the standard's
document §3), as when an issue the subscriber read on the table is executed
after the minting was posted and before it is fired. One with signers
carries no such tie.

`termsOf(lockId)` serves a subscription's seats, its subscriber and its
`posted`, and `subscriptionOf(deal)` the lock a deal names on this chain.

## 5. Receipts

An order with signers is settled deal by deal. A deal has a name of 32
bytes, and a **receipt** is the signature of a named key over that name,
saying «this deal I have received»:

    DOMAIN  = keccak256(abi.encode(
                keccak256("EIP712Domain(string name,string version)"),
                keccak256("chelek.book"), keccak256("1")))
    RECEIPT = keccak256("Receipt(bytes32 deal)")
    digest  = keccak256(0x19 ‖ 0x01 ‖ DOMAIN ‖ keccak256(abi.encode(RECEIPT, deal)))

`RECEIPT_DOMAIN` serves the domain and `receiptDigest(deal)` the digest. The
domain names no chain and no contract, so one digest is the same 32 bytes at
every book on every chain, and one receipt serves them all. A signature is
65 bytes, `r ‖ s ‖ v`, with `s` in the lower half of the curve's order and
`v` 27 or 28, and the address it recovers equals the named signer byte for
byte. Every named signer signs: an entry takes an array of signatures in the
order of the signers, one for each and no more (`BadReceipt` otherwise). A
list of signers holds from 1 to `MAX_SIGNERS` addresses, none zero and no
two alike (`BadList`), and is written once, when the bid, the subscription
or the hold that names it is made. The signers of an order are its buyer's
to choose and are all its buyer's: a buyer names its own key, a cautious one
two of its keys, and a company, which signs nothing itself, the keys its
proposal names (§10). Every one of them signs, so a list is as slow as its
slowest key, and that is the buyer's own affair.

The signers are the addresses written, whatever the succession book says of
them afterwards. Were the current key read instead, a buyer could carry its
receipt to the other chains, take the seats there, change its key on the
chain of the money, and leave the seller a receipt that no longer opens the
lock. A receipt means the same on every chain and cannot be unsaid once it
is seen; an order's signers are fixed when it is placed and stay its signers
through every change of its buyer's key.

A deal is named by the book that locks its money, in the call that locks it:

    deal = keccak256(abi.encode(block.chainid, address(this), lockId))

`lockId` counting that book's locks from 1. So no receipt of a deal exists
before its money is locked, and in one history of its chain no other chain,
book or lock gives the same name (§12 says what a party does about a history
that changes). Were the name the seller's to choose, a seller could lock a
buyer's money under an old name and take it with a receipt long public. A
receipt shown in one transaction is public from then on: anyone copies it
and carries it where it serves.

## 6. Holds

Seats that wait on a receipt stay their seller's. The book puts them on hold
at the company (`holdSeats`, `releaseSeats`; the standard's document §5) as
the operator the seller approved, and takes none into its own name.

| entry | caller | what it does |
|---|---|---|
| `freeze(bytes32 deal, address to, uint256 n, address[] signers, uint256 until)` returns `freezeId` | a holder that approved the book, a current key | `to` is admitted as a buyer is (§2; `NotAdmitted`), the seller itself being a `to` whose release moves nothing, `until` is after now (`TooLate`), `n` at least 1 and within the caller's seats on no hold and its allowance (the company's `BadSeats`, `SeatsNotApproved`); the company's `holdSeats(caller, n)`; records the seller, `to`, `n`, `deal`, the signers and `until`; event `Frozen(freezeId, deal, seller, to, seats, until)`; ids count from 1 |
| `release(uint256 freezeId, bytes[] sigs)` | anyone, through the second `until` (`TooLate` after it) | the receipt of `deal` by the hold's signers; the hold is ended (`NotLive` on one ended; event `Released(freezeId, deal)`); a hold that `sellAcross` made then pays its lock to its payee (§7; event `Collected(lockId, deal)`), the call reverting whole where that payment fails; the company's `releaseSeats(seller, to, n)` moves the seats to `to` |
| `thaw(uint256 freezeId)` | anyone, after `until` (`TooEarly` before) | the company's `releaseSeats(seller, seller, n)` ends the hold and moves nothing; event `Thawed(freezeId, deal)` |

While a hold stands the seller can move those seats to nobody and no other
operator reaches them, which is the fact a buyer reads before it signs
(`heldSeats(seller, book)` at the company, `freezeOf(freezeId)` here).
Nothing else changes: the seller affirms, objects, is paid and is pulled for
a contribution as before, the other holders and the company feel nothing,
and an act every seat has affirmed executes at once. `freezeOf` serves the
seller, `to`, the seats, the deal, the signers, `until`, and whether the
hold still stands.

## 7. Locks

A **lock** is money set apart for one deal through its `until`: its payer,
its token, its amount, its payee, its `deal`, its signers and its last
second. There are two kinds. A subscription (§4) is a lock from the call
that places it, its payee the company's wallet. The price of a sale into a
bid with signers is a lock from the call that makes the sale, its payee the
seller's.

| entry | caller | what it does |
|---|---|---|
| `sellAcross(uint256 bidId, uint256 n, address to, uint256 until)` returns `(deal, freezeId, lockId)` | a holder that approved the book, a current key | the bid stands, names signers and is another's; `n` from 1 to what the bid still wants; `to` nonzero; `until` after now and no later than the bid's own (`BadSale` otherwise, and so for a bid in its last second or past it: a sale's term lies after now, so a bid with signers is taken before its last second). In the one call: the deal is named; `price × n` leaves the bid for a lock whose payee is `to` and whose payer is the bid's; `n` of the caller's seats go on hold for the bidder; hold and lock carry the one `until`; the hold carries the bid's signers and the lock none of its own, the release of the hold being the one call that pays it; the bid is lowered by `n` and its record stays |
| `collect(uint256 lockId, bytes[] sigs)` | anyone, through the second `until` (`TooLate` after it), while no minting of the lock's deal stands at the company (`TooEarly` while one does, the paragraph While a minting stands) | the receipt of `deal` by the lock's own signers (`BadReceipt` otherwise, and on every receipt for a lock that names none: the price of a sale, and a subscription without signers; `TooEarly` comes before `BadReceipt` while a minting of the lock's deal stands); pays the amount to the payee; the lock is ended (`NotLive` on one ended); event `Collected(lockId, deal)` |
| `unlock(uint256 lockId)` | anyone, after `until` (`TooEarly` before) | the lock ends unpaid; event `Unlocked(lockId, deal)`. A subscription returns to the current key of its payer's record (§2); one with no signers ends so before `until` as well, once the company has posted more proposals than it names. The price of a sale returns to the bid it left, which stands again for those seats (event `Restored(bidId, lockId, seats)`), where that bid's own `until` has not passed, and to the current key of the payer's record where it has |

A lock ends once, paid or unpaid, and no other entry moves it. It is paid in
three ways and each lock has its own: a subscription with signers on their
receipt, by `mint` in the call that fires a proposal carrying its note (§8)
or by `collect`, and while a finalized issue that names its deal stands at
the company by the call that fires that issue and by no other; a
subscription without signers by its minting alone; the price of a sale by
the `release` of the hold made with it and by nothing else. That hold is the
`freezeId` `sellAcross` returned, carried by the `Frozen` event of the
transaction that made the lock (§11). On the chain of the money one call
moves the seats and their price, so there the seats leave their seller only
together with their price and the price leaves the lock only together with
the seats, at whatever second the receipt is first shown and whatever either
side can do to the token's transfers. `lockOf(lockId)` serves the payer, the
token, the amount, the payee, the deal, the signers (none where the lock
names none), `until`, whether the lock still stands and whether it was paid;
`termsOf(lockId)` the seats it is for, whose they will be, the bid it left
(zero for a subscription) and, for a subscription with no signers, its
`posted`.

**The seller's term.** The seller that takes a bid with signers writes how
long the deal waits: `until`, its own to choose and no later than the bid's.
It is the time the seller gives itself to put the seats on hold on every
other chain and the buyer to sign, and the time its own seats on this chain
stay on hold; no buyer holds a seller longer than the seller wrote. Through
that second the buyer's signers sign or do not. With no receipt the deal
lapses: `thaw` gives the seats back, and `unlock` puts the price back into
the bid, where the next seller finds it, the buyer's money staying committed
to its own `until` as it would have without the sale. A seller that takes a
bid and puts no seats on hold on the other chains has had its seats on this
chain wait that long for nothing. They keep their voice and their income
meanwhile (§6), and for that time no other seller reaches the seats of the
bid it took: a holder may take a bid whole, for as long as the bid lasts,
and deliver nothing. A buyer that would keep sellers apart places smaller
bids. The price is paid to the address the seller wrote as `to`, whatever
the succession book says of that address by then: a seller writes an address
it will still command when the receipt lands.

**While a minting stands.** A finalized minting stands alone at its company
until it is executed or its expiry has passed (the standard's document §3).
The minting of a deal is the finalized issue whose first call is this book's
note of that deal. While it stands, the price of the deal's subscription
leaves the book only in the call that fires that very issue: `collect`
answers `TooEarly`, and so does `mint` of any other proposal that carries
the note as its first call, one with the note alone or with the note and a
spend among such. A receipt shown on any chain at any second while the
minting stands therefore lets nobody put the price in the wallet ahead of
the seats, where a holder's sweep would book it to the seats that stood
before the minting or a spend would carry it off. With no minting of the
deal standing, the receipt pays the wallet by `collect`, or by `mint` of a
passed proposal that carries the note: the road of a company whose minting
on this chain was objected to, or expired, while the receipt fired the
minting on other chains; a further proposal of the company then mints the
seats here. While another issue stands the company executes no other issue,
so that road is then `collect`, or a proposal with no issue that carries the
note. The gate reads the deal alone, the first word after the selector of
that first call: an issue that names another deal, or none, holds nothing of
this payment back, whoever finalizes it and however long it stands, so that
no other subscription and no stranger's `finalize` comes between a company
and a price whose receipt is shown. The company's own mintings of the deal
are what hold it back, each for as long as it stands, until it is fired or
its expiry has passed: a company gives every minting of a deal an expiry
before the subscription's `until`, with the time `collect` takes after it
(§8).

## 8. Minting into a subscription

| entry | caller | what it does |
|---|---|---|
| `note(bytes32 deal, address[] signers, uint256 until)` | anyone | nothing: it reads nothing, writes nothing and takes no lock |
| `mint(uint256 proposalId, bytes[] sigs)` | anyone, through the second `until` of the proposal's note (`TooLate` after it) | reads the company's `callsOf(proposalId)`: the first call is to this book and is a `note` (`BadNote` otherwise), which gives the deal, the signers and `until`; then, by the note's signers, one of the two ways below; event `MintFired(proposalId, deal)`; where the deal names a subscription of this book, that subscription is paid in the same call, as below; the company's `executeProposal(proposalId)` |

A minting into a subscription is, on every chain, a proposal of one shape:
`token` present, `share` zero; one element of `issue`, with the chain's own
book as `payer`, `amount` zero, `seats` the subscription's and `holder` the
subscriber's receiving address on that chain; and `calls` holding one call,
to the chain's own book, with value zero, its data `note(deal, signers,
until)`, the signers those of the subscription. Such a proposal is gated to
the book (the standard's document §3): no other address fires it.

**With signers.** The book fires the proposal on the receipt of the note's
signers (`BadReceipt` otherwise). The book does not read the list of the
issue: the list is what the holders vote, the subscriber reads it on every
chain before signing, and its signature is its word that each chain's
proposal is the one it wants. A receipt names a deal and no proposal: it
fires whatever proposal the company has passed that carries that deal and
those signers in its note. The subscriber therefore signs once its minting
is final on every chain, `standing()` answering that proposal at each copy,
the chain of the money among them: there a finalized minting stands alone,
no other is fired before it (the standard's document §3), and the price
leaves the book only in the call that fires it (§7). A minting can stand and
yet be refused when it is fired, as one that would carry the seat count past
2^64 − 1 or that mints to the company, its wallet or its ledger (the
standard's document §3): the seat count and the list are public, and the
subscriber reads both before it signs. Its client lands `mint` on the chain
of the money first.

**With no signers.** The note names none and the book asks no receipt; such
a note fires a subscription with no signers and no other. In their place the
book reads the company itself, and fires the proposal only where all of
these hold (`BadNote` otherwise, `NotAlone` for the first): the company
records no copy of itself on another chain (§3); the deal names a
subscription of this book; the proposal carries this one call and no other;
it pulls no share; its issue is one element, the subscription's seats to its
subscriber, with this book as payer at no price; the proposal is the last
the company has posted; and the company has posted no more proposals than
the subscription names (§4). The subscriber gave its word when it
subscribed, on the table it had read, and the book holds the company to
exactly that word: one minting, and nothing posted beside it that the
subscriber did not read. No act posted after the count the subscriber read
runs behind its minting, a spend of the price just paid among such. An act
posted before that count, pending or final, may still execute after the
minting: the subscriber read it and priced it.

**The payment.** On the chain where the deal's subscription stands, the call
that fires the minting pays the subscription to the company's wallet before
it calls the company, and the company's refusal undoes both. The payment
asks the receipt of the subscription's own signers, on the same signatures;
a subscription with none is paid only by a note with none, and a note cannot
put other signers in a subscription's place. A subscription past its `until`
fires nothing (`TooLate`), one returned fires nothing (`NotLive`), and one
already paid by `collect` is not paid again: the minting then goes alone. On
every other chain the deal names no lock of the book and the minting goes on
the receipt alone. So on the chain of the money the seats are minted only
together with their price; a subscription with no signers leaves the book
only together with its seats; and one with signers leaves it apart from its
seats only where no minting of its deal stands at the company (§7): while
one does, a call that would pay it without firing that minting answers
`TooEarly`.

- The deal, the signers and the last second are written in the proposal's
  call, so they are part of the proposal's digest and of what every holder
  votes on, and nobody exchanges them. The company makes that call when it
  executes, and `note` does nothing.
- What the book fires is a proposal the company has passed. Where the note
  names signers, whatever calls it carries besides are the company's to
  make; one that comes back to an entry of this book under its lock fails,
  and the minting with it. Where the company refuses, the call reverts whole
  and may be made again.
- The list of signers in a note is read as written, the book testing no list
  it did not write: a list that names the zero address is never satisfied,
  and such a proposal is never fired.
- A client reads a note as the book does: it decodes the call's data after
  the selector as `(bytes32, address[], uint256)` by the ABI's rules, and
  takes the call for a note only where its value is zero and its data after
  the selector is, byte for byte, the ABI encoding of the values so decoded.
  A subscriber signs only where the proposal on each chain is of exactly the
  shape above, its one call such a note: a call beside it, a value sent with
  it, or data that reads otherwise can leave the proposal never fired, while
  the receipt pays the lock by `collect` whenever no minting of the deal
  stands (§7). A holder objects to a minting of any other shape.

**The last seconds.** On the chain of the money a transfer's hold and lock
share one `until`, and the receipt that releases the hold pays the lock in
the same call; a minting pays its subscription in the call that fires it.
What is left to margins is the other chains. A subscription's `until` is
later than the note's `until` on every chain, by the time it takes to carry
a receipt first shown at a note's last second to the chain of the money.
There the note lasts as long as its proposal stands, so that `mint` takes
the price through the proposal's expiry, and the subscription lasts past
that expiry by the time `collect` takes, which answers once the minting no
longer stands. On every other chain the `until` of a hold or of a note is
earlier than the one on the chain of the money, by the time it takes to
carry a receipt from one chain to another. No chain reads another and the
book compares no note with a lock, so the book tests none of these margins:
each party's client does, the one that lets its seats wait seeing first that
the money is locked and its last second late enough, the one that signs
seeing first that every chain's seats have time left. A buyer or a
subscriber that shows its receipt late risks its own seats alone: those of
every chain whose last second passes before the receipt reaches it.

## 9. The four courses

**A sale at a company on one chain.**

1. The buyer reads the company's proposals and places a `bid`, with no
   signers, at the count it read.
2. A holder calls `sell`: seats and money move in that call.

**A minting at a company on one chain.**

1. The subscriber reads the company's proposals and calls `subscribe`, with
   no signers, at the count it read and one.
2. A holder posts the proposal of §8, the company's next. Inside the window
   every holder reads the subscription and objects to a proposal that is not
   its minting; the company posts nothing else until the minting is fired, a
   further proposal leaving the subscription unminted and free.
3. Once the proposal has passed, anyone calls `mint` with no signature: the
   seats are minted and the wallet is paid in that call.

**A transfer** (a company with a copy on chains A and B; the buyer's bid,
with signers, on A):

1. The seller calls `sellAcross` on A, writing the deal's `until`: its seats
   there go on hold, the price is locked for the deal, and the deal is
   named.
2. Once that call is final on A (§12), the seller calls `freeze(deal, the
   buyer's receiving address, n, the same signers, an earlier until)` on B.
3. The buyer's client reads every copy the copies book records (the
   standard's document §8, Chains) and, chain by chain, that the seats are
   on hold at that company's book for the right number, receiving address,
   signers and deal, that the time left is enough, that it accepts every
   proposal there not yet executed, pending or final, and that the company
   names no successor there (`successor()` answers zero). Then, each of
   these read in a final block, the buyer signs the receipt.
4. Anyone carries the receipt to each chain: `release` on B, and `release`
   on A, which pays the lock as it moves the seats.
5. With no receipt, each chain's hold is thawed after its `until`, and the
   lock on A is unlocked back into the bid.

**A minting across chains** (the subscription, with signers, on A):

1. The subscriber calls `subscribeAcross` on A: the money is locked and the
   deal is named.
2. The company posts the proposal of §8 on every chain. Inside each window
   every holder checks that the lock of this deal stands on A in a final
   block, that its token and amount are the price the table accepts, that
   its seats, payee and signers are those the proposal says, and that its
   `until` is later than the note's on every chain by the margin of §8, and
   on the chain of the money later than the minting's expiry by the time
   `collect` takes, the note there lasting through that expiry; a holder
   that finds otherwise objects.
3. After each window, `finalize` (the standard's document §3): the minting
   then stands alone on that chain.
4. The subscriber's client reads, chain by chain, that the proposal is final
   and stands (`standing()` answers it), that the list and the seat counts
   agree across chains, that the deal and the signers are right, that the
   time left is enough, that it accepts every proposal not yet executed,
   pending or final, as one that may execute before its minting is fired,
   and that the company names no successor on any chain. Then, each of these
   read in a final block, the subscriber signs.
5. The subscriber's client lands `mint` on A, which pays the lock as it
   mints; anyone then carries the receipt to `mint` on every other chain.
6. With no receipt, each chain's proposal expires and the lock on A is
   unlocked after its `until`.

The first two courses are the last two with nothing to read on another chain
and so nothing to sign: the same bid, the same subscription, the same lock
and the same minting.

**The buyer binds on every chain first.** `freeze` asks that the receiving
address is bound on both halves at that chain's copy, so a buyer binds a
funding wallet at each copy before it bids with signers, a company as buyer
doing so by a structural act of its copy on each chain. On a chain where the
buyer is not bound the seller can put nothing on hold, and the deal lapses.

**A company as seller acts twice.** Its act on the chain of the money
approves the book, calls `sellAcross` and clears the approval; the deal
exists once that act has executed, and only once that is final there (§12)
does it post, on each other chain, the act that approves, calls `freeze`
with that deal and clears. Two windows follow one another, and the `until`
its first act writes must cover the second. Posted side by side, the acts on
the other chains would put seats on hold for the buyer even where the act on
the chain of the money failed, with no money locked, and the buyer's one
signature would take them for nothing. Inside the second window every holder
checks that the lock stands on the chain of the money. Where every seat of
the selling company affirms and no finalized issue stands at it (the
standard's document §3), both acts execute at once.

**A closed company's book.** A company that names a successor posts and
executes no proposal (the standard's document §8). Its book still takes
subscriptions, none of which can end in a minting any more: with no receipt
each comes back once its last second has passed, and a receipt shown to
`collect` pays the company's wallet and mints nothing. A closing on the
table and not yet executed when a subscriber signs may execute before the
minting on its chain is fired, and that minting is then refused at every
firing (`Closed`): on the chain of the money the receipt pays the wallet by
`collect` once the minting stands no longer, and on another chain the seats
there stay unminted while the price is paid on the chain of the money. A bid
with no signers placed before the proposal that named the successor is void
by that proposal (§3); bids placed after it fill by `sell` as before, a sale
being a transfer of seats. A bid with signers is placed and taken as before
and fills on the buyer's receipt, which the buyer's client gives only where
every copy answers `successor()` with zero (step 3 of a transfer), so at a
closed company such a sale lapses at its `until`. A client reads
`successor()` before it bids with signers or subscribes.

## 10. A company at the book

A company trades through the same entries by proposals of its own, and no
allowance it gives a book outlives the act that uses it:

| act | the calls of one proposal | reads as |
|---|---|---|
| bid for another company's seats | `wallet.allow(token, book, price × seats)`; `book.bid(token, price, seats, wallet, until, posted)`, or `book.bidAcross(token, price, seats, wallet, signers, until)` | structural (`allow`) |
| subscribe to another company's issue | `wallet.allow(token, book, price × seats)`; `book.subscribe(token, price, seats, wallet, until, posted)`, or `book.subscribeAcross(token, price, seats, wallet, signers, until)` | structural (`allow`) |
| sell seats it holds, at a company on one chain | `table.approveSeats(book, n)`; `book.sell(token, n, minPrice, buyers, bidIds, to)`; `table.approveSeats(book, 0)` | structural (`approveSeats`) |
| sell into a bid with signers, on the chain of the money | `table.approveSeats(book, n)`; `book.sellAcross(bidId, n, to, until)`; `table.approveSeats(book, 0)` | structural (`approveSeats`) |
| the same sale, on every other chain, once the deal is named | `table.approveSeats(book, n)`; `book.freeze(deal, to, n, signers, until)`; `table.approveSeats(book, 0)` | structural (`approveSeats`) |

The book is the other company's, at the address derived from it; it is
opened before the proposal is drafted. The company binds its wallet at that
company first (the standard's document §5), on every chain where it means to
receive seats. An act that bids from the wallet books nothing first; a
client puts `wallet.pay(token, wallet, 0)` ahead of the `allow` where the
retention's share is what pays. The sale's proceeds go to the selling
company's ledger, to be booked to its seats, or to its wallet, to stay
capital. A sale that sells part leaves the rest the company's and the
allowance at zero; selling on takes another proposal and another majority.
An allowance left standing at a book would let a later act carrying only
`sell` or `bid` pass on silence, which a manager may post; the client drafts
the calls together and its voting card says so where an act would leave an
allowance behind. This is the shape of the proposal, and the book does not
test it. A company that bids with signers or subscribes with signers names
the keys it chooses, one or several of its holders', each of whom must sign,
and receives its seats on each other chain at its copy there. A company that
sells into a bid with signers acts twice: the act on the chain of the money
names the deal, and only then can its acts on the other chains carry it
(§9). The term a company writes on an order is the term its holders voted:
its money stays at the book through it. The `posted` of an order with no
signers is written when the act is posted and read when it executes, a
window later, against the other company's count: a proposal posted there in
between leaves the act refused (`BadBid`), and the buying company posts
again or names signers, as it does at any table that acts often.

## 11. Views and events

Views: `company()` (zero on the logic), `bookOf(company)`, `bidCount()`,
`bidOf(bidId)` (bidder, payer, token, price, seats left, `until`, `posted`),
`signersOf(bidId)` (none for a bid that names none), `receiptDigest(deal)`,
`freezeCount()`, `freezeOf(freezeId)`, `lockCount()`, `lockOf(lockId)`,
`termsOf(lockId)`, `subscriptionOf(deal)`; and the constants
`COMPANY_LOGIC`, `WALLET_LOGIC`, `MAX_CANDIDATES`, `MAX_SIGNERS`, `LOGIC`,
`BOOK_CODEHASH`, `RECEIPT_DOMAIN`. At the company a client reads
`proposalCount()`, `seatCount()`, `heldSeats(seller, book)`, `proposalOf`,
`standing()`, `callsOf` and `issueOf` (the standard's document §10), and at
the copies book `chainsOf(company)`.

    Opened(address indexed company, address book)
    BidPlaced(uint256 indexed bidId, address indexed bidder, address token, uint256 price, uint256 seats, address payer, uint256 until)
    Filled(uint256 indexed bidId, address indexed bidder, address indexed seller, uint256 seats, uint256 paid)
    Withdrawn(uint256 indexed bidId, address indexed bidder, uint256 amount)
    Restored(uint256 indexed bidId, uint256 indexed lockId, uint256 seats)
    Subscribed(uint256 indexed lockId, bytes32 indexed deal, address indexed subscriber, uint256 price, uint256 seats)
    Frozen(uint256 indexed freezeId, bytes32 indexed deal, address indexed seller, address to, uint256 seats, uint256 until)
    Released(uint256 indexed freezeId, bytes32 indexed deal)
    Thawed(uint256 indexed freezeId, bytes32 indexed deal)
    Locked(uint256 indexed lockId, bytes32 indexed deal, address payer, address token, uint256 amount, address payee, uint256 until)
    Collected(uint256 indexed lockId, bytes32 indexed deal)
    Unlocked(uint256 indexed lockId, bytes32 indexed deal)
    MintFired(uint256 indexed proposalId, bytes32 indexed deal)

A client derives the book of every company it knows and scans those
addresses; there is no directory. No event carries `posted` or the signers:
a client reads `posted` by `bidOf` and `termsOf`, and the signers by
`signersOf`, `lockOf` and `freezeOf`. The making and the ending of every
hold and lock carry the deal as an indexed topic, by which a client finds on
each chain what belongs to one trade. The hold and the lock of a sale into a
bid with signers are made in one transaction, `Locked` and then `Frozen`
under one deal, and the release that pays the lock emits `Released` and then
`Collected`. A lock paid, by `collect`, by a release or by a minting, emits
`Collected`; one ended unpaid emits `Unlocked`, followed by `Restored` where
its price went back into its bid.

## 12. Bounds and limits

The cap of one transaction is 2^24, 16,777,216 gas. The figures are the
least gas limit under which each entry goes through, measured through the
book's proxy with every account cold, the family's succession book standing
at its address and the tests' plain token (test/Gas.across.t.sol), with one
signer and with eight where the entry reads signers:

| entry | one signer | eight signers |
|---|---|---|
| `bid`, five seats | 282,772 |  |
| `sell`, three seats into one bid, the buyer a new holder | 337,850 |  |
| `withdraw`, a bid past its last second | 114,977 |  |
| `bidAcross`, five seats | 367,551 | 536,373 |
| `sellAcross`, three of five seats | 591,253 | 591,254 |
| `freeze`, three seats | 394,750 | 563,582 |
| `release` of a hold `freeze` made, to a new holder | 309,367 | 362,380 |
| `release` of a hold `sellAcross` made, paying its lock | 354,175 | 407,142 |
| `thaw` | 121,604 | 121,604 |
| `subscribe` | 379,911 |  |
| `subscribeAcross` | 444,731 | 613,481 |
| `collect` of a subscription | 125,330 | 178,182 |
| `collect` of a subscription while another subscription's minting stands | 156,398 | 209,323 |
| `unlock`, a subscription back to its payer | 97,657 | 97,657 |
| `unlock`, the price of a sale back into its bid | 93,237 | 93,237 |
| `unlock`, the price of a sale back to its payer, the bid's time over | 99,805 | 99,805 |
| `mint`, no signers, paying the subscription, one new holder | 419,987 |  |
| `mint`, with signers, paying the subscription, one new holder | 398,525 | 496,356 |
| `mint`, with signers, on a chain that holds no lock, one new holder | 335,153 | 390,534 |

`sellAcross`, `thaw` and `unlock` read no signer, so their cost does not
grow with the list. The book does not read the list of a minting with
signers, and a long one is the costliest call it can be made to fire: a
minting to a hundred new holders costs about 13.6 M, paying its subscription
or not, a fifth of the cap to spare. A subscription with no signers is
minted to one holder. The figures are those of the tests' plain token: a
token adds what its own calls cost above the plain one's. Each reading of a
current key at the succession book adds about 5,200 gas to an entry that
makes one, and `sell` and a minting with no signers each read the copies
book once. While another finalized issue stands, a payment that does not
fire it reads that proposal's calls to see whether its first names the deal:
about 8,800 gas more for a proposal with no call and about 31,100 for
another subscription's minting, and more as that proposal's calls grow,
always less than posting them cost: about a tenth of it for long calls of
nonzero bytes, more for short calls, about a quarter for calls with no data,
and up to about six sevenths for long calls of zero bytes, so that a
proposal that fit one transaction never puts a payment past one. A minting
with signers fired after its proposal was finalized reads no affirmer; fired
without a finalization, the company reads them in that call, and a client
finalizes first (the standard's document §3). A minting with no signers
reads the proposal's share through `proposalOf`, which counts every
affirmer, finalized or not, at two cold reads each: a proposal affirmed from
some thousands of addresses cannot be fired so inside the cap, and the
subscribers of such a table name signers.

What the book does not guard against, stated as it is. An order's term is
its buyer's word and the book keeps the buyer to it: money committed through
`until` is out of its owner's hands for that long, whatever the owner learns
in between; the ways back are the two of §3, a proposal posted past the
count an order with no signers names, and a sale undone off the book. An
order with no signers holds the table to the proposals its buyer read and to
nothing else: what the wallet holds may leave by a sweep before the order is
taken, and a buyer that writes a count above the one it read has taken
whatever the further proposals do. A token frozen or paused by its issuer
returns no escrow while it is frozen, one book's freezing reaching one
company's orders; a token whose balances move by themselves is outside the
standard. A sale that finds its candidate taken fills the next candidate or
reverts.

With signers, stated as it is. A party that signs without reading every
chain bears what follows: the whole price paid and no seats on some chain; a
company's risk as buyer lies with the keys it named, up to the amount of the
deal. Where the buyer does not sign, the deal lapses: the seats waited to
each chain's `until`, the seller's to its own term and the company's minting
to its own expiry, and the money stays committed to the order's `until`.
Neither side is fined: what a party that walks away has cost the other is
the time the other chose to wait, and what it has cost itself is the time
its own asset stood still. A deal's name can be computed before its lock
exists, and a signer signs only a deal whose lock it has read on the chain
of the money. A deal names its lock by the lock's number at its book, and so
names whatever lock stands under that number in the chain's history: where a
chain reorganises, another lock may stand where the one a party read stood,
and another hold where the hold it read stood. A party therefore acts on
what it read once the block it read it in is final on its chain: a seller
holds seats on another chain for a deal once its `sellAcross` is final on
the chain of the money, a holder affirms a minting once the subscription its
note names is final, and a signer signs once every hold, lock and proposal
it read is final. On the chain of the money seats and their price move
together or not at all (§7, §8): whoever can stop the token's transfers
there, the buying side or the selling, stops the whole release or the whole
minting, and from the second after `until` the seats return to their seller
by `thaw` and the money to its bid or its payer by `unlock`, the money once
the token moves again. The seats of every other chain move on the receipt
while the money moves on the chain of the money alone: a token whose
transfers the buying side can stop, or its issuer stops through the lock's
last second, lets that side keep those seats and have its money back after
`until`, so a seller or a company accepts across chains a token whose
transfers stand outside the other side's control, and a client shows the
token's administrator beside every order with signers. A subscriber likewise
subscribes in a token that stands outside the company's control: a company
that can stop the payment to its wallet until its minting on the chain of
the money has expired takes the price by `collect` in the time the
subscription lasts past that expiry, the seats of that chain unminted; and a
token that runs code of the company's holders inside a transfer lets them
act between the payment and the minting, with signers or with none. A chain
that is congested or censored may keep a receipt from landing in time, and a
client signs with room to spare. The money is taken only if someone carries
the receipt to the chain of the money inside the lock's time: to `release`
in a transfer, as the seller's client does once the receipt is shown on any
chain, and in a minting to `mint`, as the subscriber's client does first and
any holder's after, or to `collect` once the minting there stands no longer,
the payee being the company's wallet; where nobody does, the money returns
while the seats have changed hands or been minted on the other chains by the
same receipt. Whoever transfers or mints on one chain alone, outside these
entries, is not stopped, and the registries then differ from chain to chain;
a client shows the difference, and the consequence is the doer's. The
standard's own priced issue, fired by its payer in one call (the standard's
document §3), mints on the chain it is fired on and no other: a company on
several chains issues through subscriptions. Between a buyer's signature and
the landing of its receipt an act every seat of the company has affirmed,
the seller's among them, still executes at once. Where a company's shortest
window is seconds or a minute or two, a silent proposal can be posted and
executed after a receipt is public, and a client warns below its own least
window. A proposal posted after the final block a subscriber read can
execute before its `mint` lands where the company's shortest window is
shorter than the time from that block to the landing, a time that holds the
time the chain takes to make a block final, and a client warns where the
shortest window is below that time.

---

## 13. Invariants the tests hold

1. The book's two bounds: with a holder's seat allowance, buyers' token
   allowances and a company wallet's allowance all standing at a book, no
   third party's call does more than send seats already on hold and money
   already escrowed to the destination recorded at the order, the hold or
   the lock, or back where they came from, whoever calls; a caller names as
   payer itself or the wallet address derived from its own and no other, so
   a contract that answers `wallet()` with another's address, a second
   company, and a counterfeit that carries the company's code hash over
   storage its maker wrote each reach nobody's allowance.
2. The book's account: its balance in a token equals what its bids still
   hold, what its locks hold, and what was sent to it past every entry;
   every lock ends once, paid to its payee or returned, and what goes back
   goes once, to the bid it left or to the current key of the record of the
   payer it came from (invariant fuzz, long plays in which every outcome
   occurs).
3. One book per company: `open` refuses whatever is no company, a proxy
   never founded, the one deployed under the zero salt among such, and a
   counterfeit of the company's code hash among them, creates the book at
   the derived address and binds it in the same call, and a second `open`
   changes nothing; `init` answers the logic alone and once; every write on
   the logic and `open` on a book are refused; two companies' books hold
   their escrows apart; the book answers none of the selectors the company's
   organs speak, takes no native value and has no fallback.
4. The term: no entry and no caller returns an order's money to its buyer
   before the order's `until`, the second `until` included; from the next
   second anyone's call returns it, to the current key of the payer's
   record. The exceptions are the two the document names: an order with no
   signers once the company has posted more proposals than it names, and a
   sale undone off the book, the one a holder makes into its own bid from
   another address among such.
5. Bids with no signers: a sale moves seats and money in one call, fills
   down the candidates each at its own price, passes over every dead
   candidate (gone, another token, below the least price, the seller's own,
   a bid with signers, outside the named buyers, past its `until`, naming
   fewer proposals than the company has posted) without reverting, and
   reverts where nothing sold; a buyer that unbinds in the seller's block is
   filled all the same; a token that keeps a fee never enters, one that
   returns nothing works, and one that calls back finds every entry that
   writes locked.
6. One chain: where the company records a copy of itself on another chain at
   the copies book, no sale and no minting goes without a receipt
   (`NotAlone`); where it has struck the record, or the copies book does not
   stand, they go; a record another address made for itself changes nothing
   for the company.
7. The table: an order with no signers is refused where the company has
   already posted more proposals than it names; once the company has, a bid
   with no signers is passed over by every sale and withdrawn by anyone
   before its `until`, and a subscription with no signers is fired by no
   minting and unlocked by anyone before its `until`; an order with signers
   is touched by neither. An issue, a closing, a spend and a record of
   another chain, each posted after an order at the count its buyer read,
   each leave it void, executed before the order would be taken or after; so
   does an issue the whole table posts, affirms and executes in the block of
   the order, ahead of it.
8. Receipts: the digest is the formula of §5 and the same under another
   chain id and at another company's book; a receipt with one byte of the
   deal changed, a signer short, a signature over, the order exchanged, an
   `s` in the upper half, a `v` other than 27 and 28, a signature of another
   length, one key signing twice for two, or a zero signer is refused; a
   signer's later change of key at the succession book changes nothing: the
   former key's signature opens, the new key's does not; a list of signers
   longer than `MAX_SIGNERS`, one that repeats an address and one that names
   the zero address are refused when written, and an empty one at
   `bidAcross` and at `freeze`.
9. A deal's name is the hash of the chain, the book and the lock's number,
   never repeats at one book, differs between two books and between two
   chains, and is never the caller's to give.
10. Holds: seats on the book's hold cannot be moved by their seller, by
    another operator or by the current key's gathering; the receipt sends
    them to `to` alone, through the second `until`, a hold that `sellAcross`
    made paying its lock in that call, and from the next second they are
    released to the seller alone; a hold ended is ended; the book takes no
    seat into its own name by any entry of its own; a seller whose seats are
    all on hold affirms, objects, is paid and is pulled as before.
11. Sales into a bid with signers: `sell` passes such a bid over without
    reverting; `sellAcross` takes it only inside the bid's time and writes a
    last second of the seller's own, no later than the bid's; it makes the
    hold and the lock in one call, under one deal and one `until`, the hold
    carrying the bid's signers and the lock none, and lowers the bid by what
    it took; the release of that hold pays that lock in the same call, in
    the last second as in any other; `collect` pays that lock on no receipt,
    so a payee that refuses the payment stops the release whole and takes
    nothing by another road; the release of a hold that `freeze` made pays
    nothing; a deal that lapses returns its seats to the seller and its
    price to the bid, which the next seller takes, or to the payer once the
    bid's own time is over; of a withdrawal and an unlocking in either order
    the money leaves once.
12. Subscriptions: the lock is `price × seats`, its payee the company's
    wallet; one with signers is paid on their receipt, once, by `collect` or
    by `mint` of a proposal that carries its note; while a finalized issue
    that names its deal stands at the company it is paid only in the call
    that fires that issue, whatever else carries the note, a proposal of the
    note alone and one of the note and a spend among such, so that no call
    puts the price in the wallet ahead of the seats, and an issue that names
    another deal, or none, holds nothing of it back; one without is paid by
    no receipt at all; past its `until` it returns to the current key of its
    payer's record.
13. Minting with signers: a proposal gated to the book is fired by `mint`
    with the receipt and by no direct call; one with no call, with a first
    call to another address, with another selector first, or with its note
    second is refused; a receipt short, or the note's last second passed, is
    refused; on the chain where the subscription stands the same call pays
    it, on the receipt of the subscription's own signers, and a note that
    names other signers pays nothing and mints nothing; a subscription
    returned fires nothing, one past its `until` fires nothing, and one
    already collected is not paid again; on another chain the minting goes
    on the receipt alone; where the company refuses, nothing has happened
    and the call may be made again; the company's own call of `note` meets
    no lock.
14. Minting with no signers: the money of such a subscription leaves the
    book for the wallet in the call in which the company mints exactly its
    seats to its subscriber, and in no other; a proposal with a second call,
    a share, a second element, another holder, another payer, another number
    of seats or a price, a proposal that is not the last posted, a company
    that has posted more than the subscription names, a company that records
    another chain, a deal the book holds no subscription for, and a note
    that names signers each fire nothing and move nothing.
15. Keys at the book: with the succession book standing, a former key is
    refused at `bid`, `bidAcross`, `sell`, `sellAcross`, `freeze`,
    `subscribe` and `subscribeAcross`; a withdrawal and an unlocking pay the
    current key of the payer's record; the entries anyone may call set no
    gate; without the book, or with one that does not answer, nothing
    differs.
16. A company at the book: as buyer and as subscriber it pays from its
    wallet under an allowance exactly spent; as seller its act approves,
    sells and clears, and a manager's later silent sale is refused at the
    company it holds seats at.
17. The four courses of §9, the last two on two chains, each a company with
    its own book, recorded as copies of one another: each runs to its end; a
    subscriber that signs although the proposal on the chain of the money
    was objected to still pays, by `collect`; a receipt shown on one chain
    is carried by the other side to the chain of the money; a buyer that
    first shows its receipt on the chain of the money in the hold's last
    second pays the seller in that call; and a receipt nobody carries there
    inside the lock's time leaves the money to return.
18. The gas bounds of §12, measured through the book's proxy with every
    account cold.

The book's tests run under the two profiles of `foundry.toml` the standard's
document §11 names, and the adversarial audit is recorded in
docs/chelek-standard-v1-audit.md.
