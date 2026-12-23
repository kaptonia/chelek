# CHELEK: The Cooperation and Property Rights Protocol

CHELEK (חֵלֶק, the share: 1 Samuel 30:24, David's statute at the brook
Besor, as the share of him who goes down to the battle, so the share of him
who sits by the baggage, fixed that day as a statute in Israel; and Genesis
14:24, where Abram waives his own take and shields his partners' shares) is
a protocol of cooperation and property rights, native to a chain that no
sovereign backs. Its form is the ownerless company, whose substance is a
flow: revenue that splits itself the moment it is booked, obligations paid
from a wallet the shareholders filled before each promise takes effect and
any one of them can empty, and a name whose value is its record.
Adjudication of everything the company signs lives in the venues where it
signs, ERAVON for orders and MIKNAH for standing service contracts, before
judges who work through GALEED.

This volume says why the company is built the way it is. It is background
reading: what decides behaviour is the texts and the code named under The
criteria at the end.

## Foundations

Two facts about a stateless chain decide the whole shape.

**Only pre-staked value can be enforced.** Compulsion after the fact belongs
to sovereigns; here a commitment is real exactly to the extent it was funded
in advance. The trust spectrum available to this world has four rungs, and
the middle two are ours:

| Rung | Bridge | Enforcer |
|---|---|---|
| Atomicity | zero time gap | the EVM itself |
| Pre-staked funds | escrowed stakes | the contract holds the money; rulings self-execute |
| Reputation | public records, rosters, histories | self-interest in future income |
| Law | seizure, bankruptcy, police | the sovereign (absent here) |

**Only plumbing is real.** A certificate promises performance and needs a
court behind it. A seat is a ratio written into the splitter that revenue
physically passes through: dividends are the shape of the pipe, and they
arrive because water flows, with nobody to compel.

Lending, wages, retained earnings and the legal person are all certificate
shapes, so the company built here has none of them. What it has instead is
set out below.

## What a company is

Three portable things:

- **A name**: the succession chain of contract addresses, read the same way
  judge and guild successions are read. Vessels are disposable; the name's
  substance is its unbroken record.
- **A charter**: a hash-pinned document (`chelek.charter/1`) naming the
  chain, the founding seat count and the founding holders with their seats,
  the shortest objection window a proposal may carry, the attention hours
  windows run in, and the founders' statement. The company's address is
  derived from the charter before anything is deployed, and founding accepts
  at that address the charter's values and no others.
- **A consensus**: the current shareholders, the acts they fund and the ones
  they let pass.

The contract itself is three parts, a decision machine, a splitter and a
purse, at three addresses. The **vessel** stores authority and arithmetic
and holds nothing. The **ledger** receives every payment to the company and
holds its revenue. The **wallet** holds the capital the table has
contributed for its acts. Everything else that holds value for a purpose
lives outside, in a venue: contracts and their escrows.

No address holds anything anyone can direct. The ledger custodies
attribution already made: revenue belongs to named holders by frozen
arithmetic from the booking, and waits only because each holder withdraws on
their own schedule and gas. The wallet's capital has two exits and no third:
the acts the table consents to, each windowed and killed by one objection
inside its window, and the holders' own pockets, to which any single holder
may send the whole of it at any moment. So there is no treasury for a
majority or a thief to reach, migration carries nothing because nothing that
matters is inside, and the core stays small enough to read in a sitting,
which is the only kind of immutable contract worth trusting.

## Roles

Two relations and one appointment, combinable in one person, on rails that
never mix:

| Relation | Instrument | Money rail | Disputes |
|---|---|---|---|
| Shareholder | seat registry | instant attribution, pull withdrawal | none possible: pure mechanism |
| Contractor | hash-pinned contract in the venue | fees paid by the table's spends, the contract's escrow behind them | judges at the venue |
| Manager | appointment by the table, plus a contract in the venue like any contractor's | the contract's fee; gas their own | judges at the venue, as any contractor |

Everyone who works is a contractor: an individual, or a team company with
its own internal split. The protections employment law used to provide map
onto sharper equivalents:

- **Pay**: a deposit of the periods the terms name sits escrowed, signed by
  both sides, before the first period begins; a fee that misses its due date
  is claimable that day.
- **Severance**: early-termination and committed-duration rungs in the same
  escrow, priced at formation.
- **The union**: the team company. Internal distribution is the team's own,
  bargaining is collective, the whole team can walk to another client
  intact, and every split is public.

## The flow

Revenue arriving at the company has one station:

```
revenue → attribution   (belongs to shareholders the moment it is booked)
```

Everything the company pays anyone leaves by the other door: a contract's
fee for a period, a purchase, an escrow are spends from the wallet by
proposal, each a call the table let pass. So the company has no fiscal
period, no netting window, no books to close and no order among creditors.
What arrives is attributed by cumulative per-seat accounting the moment it
is booked; what is owed is paid when the table pays it. Cost is what the
wallet paid out, profit is what was attributed, and accounting is finished
the moment money is booked.

A token transfer runs none of the receiver's code, so arrival is a fact the
contract cannot see until a transaction books it. Booking is folded into the
acts that need it (a withdrawal books its token before it pays, and so does
a payment from the wallet), and a bare booking is a poke anyone may send.
The holder of record at the booking is who the money belongs to, so a holder
about to sell a seat books first.

Outflow follows consent and nothing else, so no balance can go negative. A
fee the table has not paid by its due date is a missed due date, a fact, and
its backstop was funded into the contract's escrow at signing: the
counterparty claims there, the judge rules, and a table that chose not to
pay has chosen breach at the price it signed.

A table that wants its capital replenished from what it earns sets a
**retention**, a rule per token: so much of every arrival of that token, or
so much per period up to a cap, is booked to the wallet instead of the
seats. It is set and changed by a structural act, since it diverts a share
of every holder's income, and what it has fed is swept back by any holder at
any moment. It is a standing contribution the table can end at will.

In a drought the wallet runs dry: spends die at execution for want of
capital, fees fall due unpaid and become escrow claims, whatever revenue
arrives is attributed as before, and the machine holds still. Nothing is
owed.

## Seats: equity is integer

The charter fixes the founding seat count; twenty is the size this volume
has in mind. Equity exists only as whole seats: a company of twenty seats is
held in twentieths, and the smallest possible shareholder holds one. A
holder is one atom at this table, one voice and one wallet, whatever stands
behind it: an investment company with a thousand shareholders of its own, a
state-registered corporation, anything addressable. The table never looks
behind a seat.

The seat count is what makes veto governance livable. Every holder's stake
is large enough that obstruction burns the obstructor: a refused proposal
kills the refuser's own slice of its expected profit, at least one seat's
worth, so free-riding shrinks as holdings grow and spite is never free. The
table stays small enough to know its own members, which is the scale consent
was ever workable at.

Seats denominate everything: every contribution is pulled seat by equal
seat, and every attribution splits by the seats at the booking. The count
moves in one direction only: a funding act may mint seats for the investor
who funds it, and nothing shrinks the count or splits a seat. A table that
wants a smaller or finer shape founds fresh at the new count.

## The table is a protocol

The company contract's public functions are the whole interface of the
company, and they are an open protocol: whoever holds a seat, or the table's
appointment as a manager, calls them from whatever they like. An app renders
them as a proposal center; a command line calls them raw; a script, an
agent, or another contract standing behind a seat calls them as code. The
contract receives an action and checks two things, the seat and the act's
rules. Every surface a client offers is a convenience over this protocol:
nothing exists that only an app can do, and the charter and the proposal
file are content-addressed documents any client can compose and verify.

## Governance: consent in the act's own currency

The company has no keys, and nobody at it, holder or hired manager, can act
alone. A holder and a manager are each a key, and a key may change: the
company admits the current key of each one's record, as the family's
succession book answers it on the company's chain. The seats under a
replaced key are gathered by the key that replaced it, and a manager's
appointment follows the manager's record from key to key. One entry that
asks for a seat asks less: until the current key has gathered the seats, a
former key can still sweep the wallet, which sends money to the ledger and
nowhere else.

Everything the company does walks one machine, and **a proposal is the act
itself, in executable form**: the calls the company is to make, with the
documents they rest on attached by hash and whatever tags the proposer
chooses. Any holder posts one, and so does any manager the table has
appointed; the contract refuses every other poster.

One objection window runs, counted on the company's attention clock, its
calendar deadline fixed at posting. The charter sets the shortest window and
the proposer may give a proposal a longer one. An objection is admitted
inside the window and refused from the deadline second on; from that second,
with consent complete in the act's currency, the proposal is executable.
Anyone may also fix its passage by one transaction that executes nothing,
which reads the majority and a manager's appointment there and then, so that
what seats and managers do afterwards unmakes nothing.

**Unanimity completes consent in every currency, on any clock.** The window
exists for the holders who are not there to say so, and a proposal every
seat has affirmed is executable at once. One case waits all the same: while
a minting whose passage has been fixed stands unexecuted, every act of the
table runs its window out, so that whoever is to sign for those seats finds
the table it read.

From the deadline an **execution window** of the same length runs, on the
same clock: an act nobody fires inside it is dead, so a table never carries
a passed act it has stopped wanting. The proposer carries the act's gas,
posting and execution alike, and execution stays open to anyone, so another
hand may step in where a proposer lapses. The company performs its calls in
one transaction, all or none.

Every act needs the whole table's consent, paid in the act's own currency.

1. **Funding acts** move the company's capital, and consent is silence and
   money. Capital enters the wallet by **contribution**: the proposal names
   a token and each seat's equal share, and at execution the company pulls
   every holder's shares from the **funding wallet** each holder has bound,
   which may be another address than the one the holder acts from, so a
   holder has two planes, the voice that signs and the wallet that pays. A
   wallet unbound or not yet accepted, a pull unhonored, a balance one wei
   short kills the contribution at execution. Capital leaves the wallet by a
   **spend**: a purchase, a period's fee, an advance are payments the wallet
   makes, and they pass when the window closes with nobody objecting, since
   the money is already the table's to spend. What keeps that from being
   silence parting with an asset is the sweep, any holder's at any moment,
   which hands the whole wallet back before the act can fire. A contribution
   that fails leaves no debt, and a spend that fails leaves the wallet as it
   was.
2. **Costless acts** (terminating a contract, contesting a claim) pass on
   silence: the window closes with no seat having objected.
3. **Structural acts** take voice and silence together, and money too where
   the act pulls it: no objection inside the window, and seats holding more
   than half affirming at the moment passage is fixed. Apathy defeats what
   silence must never ratify, and one objection still kills.

The structural set is exactly the thirteen functions the proposal law names,
and the minting of seats, read from each call's own bytes: the schedule, the
succession pointer, the appointing of a manager, the retention, an
affirmation at another table, a transfer of seats the company holds, the
approval of an operator over them, a binding at another table, an allowance
the wallet grants, the handing of the company's record to another key and
the taking up of another's, and the recording and the striking of a copy on
another chain. The rule behind the list is that silence must never part with
a position. An allowance is on it because an allowance given away is a spend
given away: where a venue pulls the company's side of an escrow from the
wallet under an allowance (a selling company's deposit at ERAVON, either
side's escrow at MIKNAH), granting it takes the majority, while a payment
the wallet makes itself passes on silence. A manager may post anything that
is not structural.

An act that brings capital in names its source, and there are three: the
seats alone, each pulled its equal share; an investor alone, named with the
wallet that pays and the number of new seats the payment buys; or both. An
act that mints seats is structural. An investor's payment is pulled only on
the payer's own word for that proposal, only while the seat count stands
where the act was posted, and only in a transaction the payer sends, so the
price is paid when the payer says so, having read the seats and the capital
it priced against. A payment of zero is admitted: a table that seats a
partner for what they bring mints the seats against no pull.

Affirmation is open on every proposal. It is a seat's, recorded by the
holder of the seat at the time, and lapses if the seat changes hands before
passage, so unanimity is always the consent of the table as it stands. An
objection kills whatever affirmations stand beside it.

Deadlock resolves the way it always has at small tables: talk, price, or
part. The objector is bought out at a negotiated price, or the table is left
by refounding. What no rule provides is a way to proceed over a standing
objection, and that is the point: a company here is the persistence of its
consensus, and when consent ends, the table stops, everything already funded
running out its clocks.

Free riders have no perch: contribution is all seats or none, so every
escrow the company ever holds a claim through was funded by everyone at the
table equally. Three properties fall out unasked:

- **A natural leverage ban**: the company commits exactly as far as its
  wallet holds, which is what every seat contributed.
- **Limited liability by construction**: an unwilling or empty wallet kills
  contributions and creates no debt; the most anyone can lose is what has
  already been contributed and not swept back. The construction reaches as
  far as the chain enforces. There is no legal person here, and a sovereign
  that finds the holders behind the table may treat them as partners; a
  legal wrapper, where a holder lives under one, is chosen for liability and
  never for assets.
- **Loss, defined**: a claim consuming an escrow the table funded while you
  held your seat. There is no other form.

## Attention hours: the window runs on the company's clock

A window measured in calendar time has to outlast the longest stretch in
which nobody at the table is looking: a night, a weekend, a holiday. That
floor sits around three days, so a company built on calendar windows answers
every counterparty in days. The charter declares instead when its holders
watch, and the objection window counts only that time.

The **attention hours** are an offset from UTC and a mask of the week's
10,080 minutes naming the minutes the table watches: office hours, an
evening shift, a weekend watch or the whole week. The **objection window**
is a count of attention seconds. When a proposal is posted, the contract
walks the schedule forward until the window is spent and stores the calendar
second it reaches as the deadline, then walks one window further and stores
the expiry. A proposal posted outside attention hours starts its clock at
the next watched minute, so posting is free at any time: at a table that
watches from nine on weekdays, a proposal posted at midnight on Friday under
a three-hour window can execute from noon on Monday.

What the schedule buys is a window of hours in place of days, under the same
guarantee: every proposal is visible for the whole window to anyone keeping
the hours the charter declares. Keeping those hours is the holder's side of
the bargain, and the schedule is the company's public statement of it, so a
counterparty knows when the table answers.

Two derived numbers travel with the schedule. The **calendar bound** is the
longest calendar span the shortest window can take. The venues' clocks run
in calendar time, so a company-side response or confirmation window must
exceed the bound, and the venue's client checks this before it exports the
proposal that activates the terms. The **next opening** is when the clock
next ticks; clients show it beside every pending proposal.

The schedule and the shortest window change together by a structural act,
and the client checks such an act against the remaining windows of every
contract the company holds open. Holidays are outside the contract: a table
that keeps one lengthens its window to cover it or keeps one holder
watching. Where a table's holders are themselves tables, the proposer sets a
window long enough for the tables below to answer through their own
machines.

## Attention filters: what a holder chooses to watch

A table of twenty runs several lines of business, and a holder who answers
for one of them does not want the others' proposals in front of them every
morning. The client gives each holder a **filter**: a set of departments
whose proposals the proposal center shows. The filter is the holder's own
setting, held in the holder's client; the contract knows nothing of it, and
it changes no rule of consent. Silence under a filter is still consent, and
the veto knows no department.

Three rules keep the filter from becoming a blindfold:

- **Two kinds are never folded away**, since both pass on silence: a
  contribution that would pull from the holder's own wallet, and a manager's
  proposal outside the manager's department.
- **The fold is counted.** A standing line reads how many proposals the
  filter is hiding and what they would draw if every one of them passed.
- **One switch clears it.**

A filter is a division of attention between holders who trust each other
with it.

## Managers: the pen without the seat

A table of holders does not run the business it owns; it hires people who
do, and those people need to put acts in front of the table without holding
a seat. A **manager** is an address the table appoints by a structural act,
and any single holder dismisses by one transaction, at any moment, with no
proposal and no window. Dismissal ends the appointment and every proposal
posted under it whose passage is not yet fixed. It is the sweep's shape
applied to the pen: a compromised or runaway key can post until one holder
notices, and not one minute past.

A manager's right is one right, to post any proposal that is not structural.
Everything else about a manager's proposal is unchanged: the table consents
in the act's currency and one objection kills. A manager holds no seat, so
affirms nothing, objects to nothing, and is pulled for nothing; what a
manager has is the pen.

The manager's economic relation to the company is a contract, never a
status: a service contract at the venue, with its fee and its escrow like
any contractor's, and its disputes before the judges like anyone's. Gas is
the manager's own, priced into the fee. A dismissal pays nothing and
forgives nothing there.

A department is a tag and nothing more. The act that appoints a manager
names the department tags the manager answers for, and the contract stores
them and reads nothing into them: they are the table's public statement of
what the pen was handed for. A proposal a manager posts outside the
appointed department the contract accepts like any other, and the client
shows it to every holder as overreach. The answer to overreach is the
dismissal. A table whose lines of business must be kept apart is two
companies.

## The obligation escrows

Every contract the company signs carries its own dedicated escrow in the
venue, computed at formation by the venue's law and signed by both sides. At
ERAVON a buying company pays the order's price, and a selling company stands
a deposit that covers the judge's standing fee and its own litigation fee.
At MIKNAH the paying side stands the deposit, the judge's standby reserve
and the litigation rows, and the serving side its bond and, where the terms
say so, its own row. Claims execute against the escrow; at the end each part
goes to its owner, and what returns to the company's side lands in the
company's wallet, where it waits for the table's next act or any holder's
sweep. Nothing passes through the vessel. One escrow, one counterparty: with
no shared pot anywhere, no claimant's payout can depend on filing faster
than another, and runs have nowhere to happen.

## The company wallet: capital any holder can hand back

The company keeps its capital in one **wallet**, the only place the table's
money ever waits. Everything that comes back from a venue lands there: the
address a venue pays a buying company back at, and the funder of whatever
the company pays in, is the wallet. Everything the company spends leaves
from there, and only the vessel, executing a passed proposal, can make it
pay. And any holder of a seat may **sweep** it at any moment, with no
proposal and no window: the whole balance in a token goes to the company's
ledger, is booked as revenue and splits by the seats of that moment. Those
are the wallet's only exits. What a malicious act can reach is what the
holders chose to contribute, after a window in front of every one of them,
and any one of them can empty it first.

The sweep is the wallet's veto. A holder who sweeps on the eve of an act
leaves it short, and it dies at execution for want of capital. The sweep
costs the sweeper nothing but the signature on the chain for the table to
see, and it hands every holder their share. Money that stays in the wallet
is the table's standing consent to whatever it lets pass, and the balance is
the table's exposure dial, turned by contributions in and sweeps out.

Capital in the wallet belongs to the seats as they stand when it comes home:
a contribution pulled from twenty seats and swept after a minting splits
among twenty-one. A table that does not want a return in flight shared
prices that into the issuance or objects until the return lands.

A company that holds a seat at another table binds this same wallet there as
its funding wallet and gives the upper table's wallet its allowance once,
each by a structural act here. From there the nesting runs on three rails.

**Money goes up on silence.** The upper table pulls its share from the
wallet as it pulls from any holder's, and the balance standing there is this
company's standing consent at that table. An upper act whose share the
wallet covers asks nothing of this table. Where the wallet is short, a
contribution is posted here for the shortfall, consented to in this table's
own currency inside its own window; one objection kills it, the wallet stays
short, and the upper act dies at execution. A table whose holders are tables
does the same one level down. So silence all the way up is consent all the
way up, and where the wallets hold enough it takes no transaction anywhere.

**Voice goes up by proposal.** Silence affirms nothing, so where an upper
act needs this company's affirmation, this company affirms through an act of
its own, and that act is structural here, since affirming a dilution or a
succession above disposes of a position this company holds.

**The veto comes down direct.** Any natural holder above this table, a
holder of a seat here or of a seat in a company that holds one here, however
many companies stand between, may object at the upper table in this
company's name by one transaction, to any proposal there, inside that
proposal's window. The caller hands this company the chain of holdings down
to their own seat, the company reads each registry along it, and finding
every link standing fires the objection above. No window of this table
stands between and no consent here is asked. What a person can do to an act
at their own table, they can do to an act at any table their capital
reaches, which is what nesting must never dilute. The sweep is the blunt
form of the same veto: it kills at once every upper act this wallet stood
behind.

What an upper table pays this company goes where this company named when it
bound: its wallet, where a dividend joins the capital, or its ledger, where
it is revenue at once. Revenue the company earns as a seller is always the
ledger's.

One kind of act can outrun the nesting: an act with a venue's deadline on it
that needs capital the wallet does not hold, such as a buying company's
dispute at ERAVON, which must be filed inside the confirmation window with
the fee in hand. The client shows, against every open order, what a dispute
would need and what the wallet holds. Where the gap arises anyway, the fee
can be sent to the order's instance beforehand from any address, so a
manager or a holder can send it from their own pocket. The company's dispute
then moves no capital and passes on silence, and a later spend can repay
them.

## Capital acts

- **Capital in** comes into the wallet from the source the proposal names:
  the seats, seat by equal seat, on silence and money; an investor, against
  new seats; or both.
- **Minting seats** is the only way the count grows. New whole seats are
  minted for the investor the proposal names, diluting every incumbent alike
  and seating one more voice at the table, in the same transaction the
  investor's payment enters the wallet. Attribution already made stays with
  the holders of record at its booking. A company that enters another table
  against a payment subscribes at that table's book from its own wallet.
  Each round is a spot act at that day's terms. Investor protection is the
  charter and the record: the parameters entered under, and the whole
  history read before entering.
- **Cashing out** is what transfers are for, and so is entry without
  dilution: an investor who wants seats already at the table buys them from
  their holders, at the sellers' price, with no vote and no proposal.

## Succession and refounding

Two different events wear the shape of a second vessel, and the difference
is whether the consensus held.

**Succession is the consensus changing vessels.** The company contract is
immutable, so adopting newer code means moving to another contract on the
same chain. Succession is a structural act: the table founds a successor
seeded from this registry, same holders, same ratios, and aims the
succession pointer at it. From that moment the old vessel is closed: it
posts and executes no further proposal; money still arrives and is paid out,
and seats still change hands. Left open, a vessel nobody watches any longer
would let a silent spend pass its window unseen. The proposal that aims the
pointer is its last and carries what must be settled: the allowances its
wallet gave withdrawn, its retention zeroed, and its record at the
succession book handed to the successor. Bindings do not carry, so each
holder binds a wallet at the successor before its first contribution can
pass.

The pointer resolves: any reader handed the old address walks the chain to
its head and composes against the current vessel, the same reading law that
follows judge and guild successions. Resolution is for readers; money is
never forwarded. What still arrives at the old vessel is runoff, and by
right: revenue earned under its in-force contracts, splitting on its own
registry until their clocks run out. The payment addresses an order or a
contract recorded do not move, so that money still arrives at the old ledger
and is claimed by the old registry. Once the old vessel has handed its
record on and the successor has taken it up, the successor acts wherever the
old address is named, at a venue and at every table the old vessel holds
seats at. Counterparties who continue sign fresh terms with the successor.
Migration costs standing every live relation up again, which is why nobody
migrates casually.

**Refounding is the way out when consent ends.** A split the table cannot
talk or buy its way through has one exit: a majority done negotiating founds
a genuinely new company, a new table drawn among themselves, and this needs
nobody's permission. The name and the company record stay behind,
necessarily: any rule that let a partial table carry them would be the
squeeze-out rebuilt, and the mechanism cannot tell a fleeing majority from a
predatory one. What the refounders carry is everything that was theirs all
along: their personal records, their seats in the old vessel, and their
provenance, the seats they held there at a given block, which anyone checks
against the old registry. The old vessel stays as a jointly owned archive:
its contracts run out, and what still arrives splits on its registry.

Lineage, in every form, is read and never granted. Succession carries the
name by consensus; a refounding carries the people by proof; a vessel that
merely copies a registry carries nothing, whatever code it runs; and the
market prices each vessel by who actually does business there.

## Several chains

A company does business on a chain by standing there whole. Each chain has
its own copy: a company in full, founded by a charter of its own that names
that chain and seats the holders as they stand, with its own registry,
wallet, ledger, proposals and book. Nothing is bridged and no copy commands
another. What makes several copies one company is that each records the
others in the standard's copies book, by a structural act; a client reads
two companies as copies of one another only where each side has recorded the
other.

Seats are meant to stand alike on every chain, and the two acts that change
them are built to land on every chain or on none. The money is locked first,
in the book on one chain, for this one deal. The seats then wait on every
chain: a seller's seats are put on hold, and a minting is passed and its
passage fixed on each chain. The receiving side reads every chain and signs
one sentence, a receipt of the deal. That one signature, the same bytes on
every chain, releases the seats to the buyer on each, fires the minting on
each, and pays the money. Without it everything returns: the holds end, the
mintings expire, the money goes back.

A hold is the holder's own affair. The seats on hold affirm, object, earn
and are pulled as before; only their moving waits.

What the machine leaves to the parties is stated in the book's document: a
signer that has not read every chain may pay in full for seats one chain
never delivers, and whoever transfers or mints on one chain alone makes the
registries differ, which a client shows.

## Winding down: there is no liquidation

A company ends by doing nothing new, and no act declares it. Every
commitment it ever made was escrowed before it took effect, so a
counterparty is protected by the escrow, never by the company's continued
existence; there is no estate, no creditor, and nothing a declaration could
protect. A table that is done simply activates no new terms. In-force
contracts run out their own periods and windows, each escrow releases to the
company's wallet, which any holder sweeps home, and when the last window
closes there is nothing left but the record. Desertion and winding down are
the same thing, because the obligations never depended on anyone staying.

## Seat transfer

Transfer is free, always: the two parties trade, and the buyer takes the
seat's ratio and voice from the transfer block on, and with them the seat's
share of everything the table holds in its wallet and its escrows.
Attribution binds at each booking to the holder of record at that moment:
what was booked before the transfer stays with the seller, and what is
booked after belongs to the buyer. At no moment does the company hold a wei
that is not already someone's, so a sale carries nothing in suspense to
argue over.

Seats move whole. Exit by sale is the load-bearing valve of the bargaining
geometry, so nobody's hand may rest on it. A seat carries income, one voice,
and no operational power, so a hostile buyer acquires exactly that and no
more, and a team that is its people keeps its people in the team companies
and the contracts. Sale is also the only exit: no redeemable money exists
inside the company, so a holder leaves by finding a buyer.

## The book: seats for money

A bare transfer moves a seat with no money beside it and no price. Three
kinds of holder are left stuck by that: one who wants out finds no price at
which a sale is sure; a table that wants to issue has no price to issue at;
and a company whose business is holding other tables' seats has no road to
buy or sell them. The standard therefore ships one more contract, the book.
Every company has one, at an address anyone derives from the company's. It
has no owner, takes no fee, and cannot be changed. The company's contract
does not know the book: the book is an operator like any other and a payer
like any other.

**Bids stand, sellers take.** In ordinary times only buyers quote. A bid is
its money, escrowed at the book when it is placed, so a quote is never a
promise. A holder sells in one call that moves the seats and the money
together, into the bids it names, down to a least price it sets. By default
a sale names its buyers, since a seat carries a veto and a holder minds who
joins; the table keeps no list of its own, because whoever may sell a seat
already holds that veto. A bid names its last second, and its money stays at
the book through it: a bidder who sees a sale coming cannot withdraw the
best price from under it. A bid that names no signer is a price for a seat
of the table its bidder read: it names how many proposals the table may have
posted when it is sold into, and once the table has posted more it is void
and its money free.

**New seats are sold to subscribers.** A buyer of new seats subscribes: so
many seats at so much each, its money locked at the book for the company's
wallet through a last second it writes. Subscriptions stand side by side,
and the price of a new seat is what subscribers lock against one another's
offers. The holders answer the one they choose by a proposal that mints
exactly its seats to its subscriber, structural as every minting is. In the
call that fires it the money goes from the book to the company's wallet and
the seats to the subscriber.

**A company is a holder like any other.** It bids, sells and subscribes
through the same entries, by proposals of its own. What it lets the book
move does not outlive the act: a sale is one proposal that approves, sells
and clears, and every such proposal needs its own majority, so that a
manager's key in the wrong hands finds no seat and no token left for a
silent act to take.

**Across chains** an order names the keys whose receipt it waits on, and the
one receipt settles every chain (see Several chains).

**A seat has a floor.** Any holder may sweep the wallet home and withdraw
its share, so what the wallet holds and what the ledger holds unbooked, per
seat, is the least a seat is worth, and what a bid offers above it buys the
income to come and the veto.

## Gas

Gas falls on whoever acts: withdraw and you pay that gas, object or affirm
and you pay yours. The act itself rides on its proposer, who posts it and
fires it. Seats pay for their consents, the proposer pays for the act, and
the company pays for nothing, having nothing. Value and gas never mix.

Nothing here fires by itself: a contract wakes only when a transaction calls
it. Firing a passed proposal and booking revenue are pokes anyone may send
(a minting at a price is its payer's alone to fire), and the clients send
them. At a venue the same holds where the venue opens an entry to anyone; an
entry it reserves to the parties is sent by the company, through a proposal.
No keeper stands in for the client: a keeper would be a third party at the
table. A chain of tables pays gas level by level and never across levels.

Three acts grow with a count and can pass a chain's per-transaction gas cap:
a founding registry of about 116 holders, a contribution over about 550
holders, and an issue to about 110 investors in one proposal. The laws limit
no count; a client estimates before posting and says so where the estimate
passes the cap.

## The company signs by acting

Persons sign with keys; a company's signature is the executed proposal, a
contract call carrying the collective silence of everyone who could have
objected. Nothing corporate ever produces a key signature. The one signature
made on a company's behalf is the receipt of a seat trade across chains,
signed by the keys the company named for it, and a captured one releases the
locked money to the payee written and nowhere else. Theft has no other
target: a malicious proposal must survive the window in front of every
shareholder, then can spend only what shareholders chose to contribute and
left in the wallet.

## The proposal file: `chelek.proposal/1`

A proposal travels as one content-addressed document that any client
composes and any table imports. A venue's own client exports one when the
company acts there, and the table's client imports it like a proposal
written at the table. Its members are the chain, an optional longer window,
the calls, the documents the calls rest on (by digest), the token and share
of a contribution, the issue of a minting, the proposer's tags, and a note
in the proposer's words.

The file's identity is the sha256 of its canonical bytes, posted beside the
proposal's digest, which the contract computes over the acting members
exactly as the law computes it over the file. So a file and the chain's
record bind through one value, and the documents, tags and note reach the
chain through the identity alone. The law also fixes the four readings a
client shows as the act's currency: structural, contribution, priced and
gated.

Two rules the importer keeps, both for the holders who will read the
proposal:

- **Every call is shown decoded.** A call the client cannot decode is shown
  as raw bytes under a warning, and every argument that is an address value
  can flow to is highlighted.
- **A consent carries its original.** A call that registers the company's
  consent at a venue is accompanied by the document its digest derives from,
  and the importer recomputes the digest by the venue's own law before it
  lists the proposal; a digest that does not recompute refuses the import. A
  venue records a consent under the party the call names and takes it from
  that party's current key, so the importer accepts a consent that names
  this company, or a company whose record this one has taken up, and refuses
  any other.

Execution is one transaction: any call that reverts reverts them all, so a
proposal never half-fires.

## What a seat is worth: the capture boundary

A seat is a ratio of what actually flows through the company. Its value has
three tiers, by how the revenue is captured:

1. **Venue payouts**: the company's ledger is the payout written into each
   order and each contract the business sells under, in terms both sides
   signed, so no key at the company can redirect this revenue.
2. **Direct payments**: revenue customers send to the ledger on their own,
   by a link or an invoice that names it. Diverting it means talking each
   customer into paying elsewhere.
3. **Off-chain cash**: promissory, priced as reputation, presented as what
   it is.

Rational investment weighs a company by its tier mix; a business living on
these venues is tier one and two by construction. Financing forms that
survive here all degenerate into equity: the only collateral the chain can
hold is an on-chain stream, and a "loan" against a stream collects the
stream itself on default, which is equity by another name. Nothing rigid can
be built, so nothing can cascade.

## Physical assets: rented, never owned

Title to equipment, premises and buildings lives with whoever can defend it:
a person under a state registry today, a self-secured holder wherever
sovereignty has receded. Physical capital enters the company as a service:
periodic contracts in the venue, the holder's obligations escrowed like
anyone else's. Labor and capital equipment are symmetric: both rented by the
period, neither owned, and the company is a bundle of current rentals plus a
distribution topology. An equipment purchase is a proposal that funds a
supply contract: a person or a team takes title and stands behind the
periods of availability it promised. Winding down strands no assets, because
none were ever inside.

## Every seat can be a company

Addresses compose freely, so every entity in this system nests into every
other. A judges' guild can be a company; a shareholder can itself be a
company whose own machine turns before its money goes out. A person here is
whatever can receive, stake, split and be bound by records, and a company
does all four.

A company that holds a seat at another table funds that seat the way a
person does, from a bound wallet: its own company wallet. Nothing in the
nesting reads code: a table reads the registries below it and the words
wallets give, never what contract an address runs, so companies of different
generations of the standard hold at, fund and veto through one another.

One boundary holds through every nesting: **the signature plane is always
keys held by people; the economics plane is always an address, and any
address can be a company.** A judge that is a company is a practice: the
seat stays a keypair, its payout is a company's ledger, and investors hold
seats in the practice's income. Because the judge is paid the same whichever
way the ruling goes, those seats pay on volume and reputation and never on
verdicts: the practice can be invested in with nothing for sale. A guild
that is a company gains a second column, the roster being who serves and
vouches, the registry who funded and splits, and the two need never
coincide.

## Failure and attack table

| Scenario | Bearing wall |
|---|---|
| Squeeze-out via succession | one objection kills the act, and the client compares the successor's registry with this one before it shows the act as sound; seats in the old vessel are untouched |
| Majority refounds without the minority | the name and company record stay behind; provenance travels by proof; the old vessel archives with every seat intact |
| The wallet as a treasury | two exits and no third: the table's windowed, vetoable acts, and the holders' pockets by any holder's sweep |
| A holder sweeps the wallet on the eve of an act | the act dies for want of capital, a single seat's veto at the price of the sweeper's own signature on the chain; every holder's share goes home |
| Malicious proposals | every act needs the whole table: money withheld, an objection raised, or affirmation refused each kill it; what it can spend is what holders contributed, and any holder sweeps it home first |
| Spam and harassment proposals | only a holder or an appointed manager can post, so a table hears from known peers and its own hires |
| A manager's key compromised | posting is all the key can do: every act it posts waits its window in front of every holder and dies on one objection; any one holder dismisses the key at once, and what it posted and is not yet fixed dies with it |
| A manager's key posts a silent act to move seats the company holds elsewhere, or to draw on an allowance left at a book | the approval and the allowance are structural, so a manager cannot post them; a company's sale approves, sells and clears in one act and its bid allows exactly its escrow, so nothing is left at a book for a silent act to draw on |
| An act two tables down draws on my capital | the veto comes down direct: any natural holder above a table objects there in the intermediate company's name by one transaction |
| A proposal posted when nobody is watching | the window counts attention time only: the clock starts at the next watched minute |
| A passed act fired long after the table stopped wanting it | the execution window: a passed proposal stays executable for one more window and is dead after |
| An objection thrown after the window | refused from the deadline second; anyone's transaction fixes the passage |
| An emergency outside attention hours | unanimity: every seat affirming passes a proposal on the spot, except while a fixed minting stands unexecuted |
| Free-riding and holdout | integer seats make refusal burn the refuser's own slice; funding records are public, and a passenger's seat trades at a passenger's price; the remedies are buyout, and refounding when buying fails |
| A bidder quotes a price it does not mean to pay, or withdraws as a sale lands | a bid is its escrow, committed through the last second its bidder wrote |
| The table posts an act while a bid stands, sells into the bid, and executes after | a bid without signers names how many proposals its bidder read, and one posted past that count leaves it void and its money free; a bidder that names signers reads the table again before it signs |
| A proposal that differs from what a subscriber asked seeks the subscriber's money | where the subscription names no signer the book fires only the proposal that mints exactly its seats to its subscriber; where it names signers the money moves on their receipt alone |
| A seller across chains puts the seats in place on one chain alone | the buyer signs once every chain holds its seats; unsigned, the deal lapses, the seats return and the price goes back |
| A buyer places an order to hold a seller or the table still, and never signs | the time is the seller's or the table's own to set, and the buyer's money stood committed throughout |
| A second minting slipped between a subscriber's signature and its landing | a minting whose passage is fixed stands alone until it is executed or expires |
| A false company or a false book draws bids | a book opens only for an address derived from that company's own founding; a client uses only the book address it derives |
| A chain reorganises after a party acted on what it read | a client acts across chains on final blocks alone |
| Revenue diversion | tier one is fixed in each order's and each contract's terms; tier two is each customer's own payment; tier three is priced |
| Creditor runs | one escrow, one counterparty; no shared pot anywhere |
| Over-commitment | the company commits exactly as far as its wallet holds |
| Drought | spends die, fees fall due unpaid and become escrow claims, revenue is attributed as before; nothing is owed |
| A holder's key is stolen | the holder changes key at the succession book on each chain: the current key alone acts and gathers the seats; until it has, the former key can still sweep, which pays the ledger and nobody else |
| The old vessel spends after its table moved to a successor | a vessel whose pointer is aimed posts and executes nothing |

## Currency: a level field, chosen per contract

The venues speak only ERC-20. ETH enters wrapped as WETH at the door, so
there is one code path; the token is a parameter of the terms, signed by
both sides and frozen exactly like the judge.

The design endorses no currency. It offers a level field where currencies
compete, and which one a contract runs on is the parties' own choice, frozen
when they sign. Three load-bearing edges:

- **A token with an owner is an owner at the table.** Pre-staked value can
  be enforced only where the stake itself cannot be seized by a third party.
  ETH and admin-less tokens hold; a stablecoin with a freeze list, a pause
  switch, or an upgradeable proxy does not. The venue cannot remove this
  hand, only make it visible: to choose the coin is to choose its issuer
  too, and clients show the issuer as a fact, never ranked.
- **Value is counted as received.** A transfer is measured by the change in
  balance: revenue is booked as what arrived, and where a named amount is
  due a transfer that falls short is refused. A token whose balances move by
  themselves is outside the standard.
- **Approvals are exact.** The client grants precise-amount allowances only,
  and states the scope when a funding wallet is bound.

Wherever the client asks for a currency it offers a list the holder keeps on
the machine, shipped with the family's settlement tokens and open to any
other; the contract takes any ERC-20.

**Gas is native ETH, and the design keeps it in its own drawer.** Every
identity holds two things. The **key** on the signature plane carries a
small float for gas and signs. The **wallet** on the economics plane holds
token balances and allowances and may take any form. Convenience lives on
the wallet; the record lives on the key. A funding wallet is replaced by
binding another; a key is replaced at the succession book, by a declaration
the old key itself sends, so a holder prepares the next key while the
present one is in hand.

Pull payments make the rest smooth: contributions and escrow pulls are drawn
against standing allowances, in transactions the proposer or the venue's
caller pays gas for, so the wallet being pulled sends nothing. Exposure
stays under two dials the holder owns: the balance parked and the allowance
granted. No adapter contract stands between users and the venue: a gateway
would be a new authorization surface and a new custodian of funds.

## Contract sketch

**The vessel** keeps the charter's hash and the current schedule, the seat
registry with each holder's bound funding wallet and payout, the retention,
the attribution accounting, the proposals, the managers with their tags, and
the succession pointer. Its own address holds nothing. A holder posts,
affirms, objects, binds a wallet, transfers seats, lets an operator move or
hold them, withdraws, and dismisses a manager; a manager posts; anyone fixes
a passage, executes, books a token, or withdraws for a holder to the
holder's bound address. The acts on the company's own state (the schedule,
the successor, an appointment, the retention) are calls the company makes on
itself from an executing proposal, never separate powers. There is no owner,
no admin, no upgrade, no pause and no bare-transfer function.

**The wallet** pays on the vessel's word inside an executing proposal, pulls
a contribution's shares and an issue's payments, grants an allowance by a
structural act, gives its word that it funds the company at another table,
and is swept by any holder.

**The ledger** receives every payment to the company. Its only exits are a
holder's withdrawal and the retention's share.

Beside them stand three small contracts with no owner: **the book** of each
company, **the calculator** that walks the schedule, and **the copies book**
in which the copies of one company on several chains record each other.

## The client

The contract is the company; a client is a way to read it and act on it. The
family's client is one program with a window, a command line and an agent
interface that do the same things, a few actions apart, and it holds no
one's money and runs no server. In outline:

- **Roles are read from the chain.** The same key is a shareholder at one
  company, a manager at another and nothing at a third, and the client shows
  what the key is where it is pointed.
- **The proposal center** shows every pending proposal with its deadline and
  expiry on the attention clock, the affirmations and what stands between it
  and passing at once, decoded call by call.
- **The composing desk** writes the company's own acts from templates and
  imports the proposal files a venue's client exports. Before a funding act
  is posted the client reads the chain: which wallets are short, what the
  pending acts together would draw, and whether the window gives the tables
  below time to answer.
- **What it does by itself** is only what has already been decided, and only
  while unlocked: completing a seat trade once its receipt is signed,
  minting a subscription once its proposal has passed, returning money and
  releasing held seats once a last second has passed, fixing the passage of
  a structural proposal that has its majority, and gathering seats left
  under a former key. Further steps are switches the person sets: firing
  their own passed proposals, booking, withdrawing, and posting the routine
  proposals of the company (a shortfall at an upper table, a fee falling
  due, an affirmation at an upper table), each of which still runs its
  window. Affirming, objecting, signing a receipt, giving a payer's word,
  sweeping and dismissing are always a person's.
- **The guard** keeps in front of the person every pending proposal at every
  table the key's capital reaches, directly or through companies, with the
  objection key beside it.
- **A frozen token.** A token's issuer can freeze an address of the
  company's or pause the token whole. The client finds by simulation which
  address refuses, and says what is stopped and what is left to do. The hard
  case is a frozen wallet while a retention stands: the retention's share
  cannot be paid, and withdrawals in that token wait with it until a sweep
  or a structural act that zeroes the retention lets them through.
- **Messages** between holders, managers and the parties to a seat trade
  travel under the family's case-post protocol, encrypted end to end and
  relayed by stations that see ciphertext and its envelope. Nothing of a
  message is on the chain. A group's members are read from the registry and
  the appointments, and a message changes no vote.
- **The machine's data** (contacts, drafts, filters, messages, settings) is
  sealed at rest with the keys and carried by one backup file.

## The criteria

What this volume describes is decided by these texts and nothing here:

| criterion | identity |
|---|---|
| `chelek.charter/1` ([`base/docs/chelek-charter-v1.md`](base/docs/chelek-charter-v1.md)) | the core its §10.5 names |
| `chelek.proposal/1` ([`base/docs/chelek-proposal-v1.md`](base/docs/chelek-proposal-v1.md)) | the core its §8.5 names |
| the company contract standard ([`base/docs/chelek-standard-v1.md`](base/docs/chelek-standard-v1.md), [`base/docs/chelek-book-v1.md`](base/docs/chelek-book-v1.md), sources in `base/chelek/standard/`) | the code hashes and logic addresses of [`base/chelek/standard/CODEHASH.md`](base/chelek/standard/CODEHASH.md), recomputed by `identity.sh` |

What a venue asks of a company that signs there is the venue's own law to
say: ERAVON's and MIKNAH's documents, in their own repositories.
