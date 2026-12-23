# CHELEK proposal v1 (`chelek.proposal/1`)

The proposal law of CHELEK: the second document law, so that a holder's
client, a manager's client, a venue's client that exports an act for a
company to perform, and every holder who reads the act before its window
closes agree byte for byte on what a proposal file is, on the digest the
standard's `propose` stores for it, and on the currency the table's
consent takes for it. The standard's own document says what the contract
does with a proposal; `chelek.proposal/1` says what the file is and how
each value is derived from it. This document is the whole law and it is
self-sufficient: every predicate a verifier needs, the byte law of §2
included, is stated here in full, and nothing in any design document,
construction document, or implementation adds to or subtracts from it.

**Status.** The law is the set of total predicates in this text. Every
rule is a machine decision defined over all inputs; there are no
example-based prohibitions and no blacklists. A conforming
implementation agrees with the core named in §8.5 of this text on every
input; until that core is named this text is the criterion, and a
disagreement is settled by reading it and, where the reading is
contested, by amending it. After the naming this text is the core's
textbook: it says the same thing in prose, and where the two could ever
be read apart, the core binds. Evolution goes through
`chelek.proposal/2`.

**Rule classes.** Two classes appear, and every rule below is marked; a
passage that states no predicate (a definition, a meaning passage, a
list of tokens or literals, a passage on what lies outside the grammar)
carries no mark, §3.5 and §4.4 among them:

- **[D]** document predicates: decided offline from the byte strings and
  the arguments the predicate is given, and nothing else. No predicate of
  this law consults a chain, a clock, a registry, or the charter of the
  table the proposal is for.
- **[O]** producer obligations: rules a producer keeps, decided by no
  predicate of this law, carried in no answer, and measured by no
  corpus; §3.6 is the one such passage.

---

## 1. Notation

- **byte string**: a finite sequence of octets.
- **`hex20`**: a string of exactly 42 characters: `0x` then 40 lowercase
  hexadecimal digits `0-9a-f`. **`hex32`**: `0x` then 64 such digits (66
  characters). Uppercase digits, an uppercase or absent `0x` prefix, or
  any other length fail the form. `hex20(a)` and `hex32(h)` write a
  20-byte address and a 32-byte digest as `0x` followed by the bytes in
  lowercase hexadecimal, most significant nibble of each byte first.
- **bytewise order**: two octet sequences are compared position by
  position from the first; at the first position where they differ, the
  sequence with the smaller octet orders first; where one is a proper
  prefix of the other, the shorter orders first.
- **UTF-8**: the encoding of RFC 3629 exactly: every scalar value in its
  shortest form, no byte sequence encoding a value in U+D800–U+DFFF, and
  no byte sequence encoding a value above U+10FFFF. Any other byte
  sequence is not valid UTF-8.
- **`skeleton string`**: a string every one of whose scalar values lies
  in U+0020 through U+007E.
- **`prose string`**: a string, whose scalar values are unrestricted
  (§2.3).
- **`int`**: a JSON integer of the universe of §2.1 in the range §2.2
  fixes (0 to 2^53 − 1).
- **`dec256`**: a string of one or more decimal digits, no sign, no
  leading zero (the integer zero is written `0`), whose value lies in
  [0, 2^256 − 1]. It
  spells a `uint256` of the standard. It is a string and never a JSON
  number, since §2.2 bounds numbers at 2^53 − 1 and an ERC-20 amount in
  minimal units passes that bound in ordinary use.
- **`hexbytes`**: a string of `0x` followed by an even number, possibly
  zero, of lowercase hexadecimal digits, spelling a byte string of any
  length; `hex20` and `hex32` are two fixed lengths of the same spelling.
- **`symbol`**: a non-empty string every one of whose scalar values lies
  in U+0021 through U+007E (printable ASCII without the space).
- **`sha256`**: FIPS 180-4 SHA-256 over bytes. **`keccak256`**: the
  Keccak-256 function as used by Ethereum (the pre-FIPS Keccak padding),
  over bytes.
- **`zero`**: an address or a digest is zero when every byte of it is
  `0x00`; `nonzero` is its negation.
- **`word(x)`**: the 32-byte big-endian encoding of an integer `x` in
  [0, 2^256 − 1]; `word(a)` for a 20-byte address is 12 zero bytes then
  the address.
- **`selector(s)`** for an ASCII string `s`: the first 4 bytes of
  `keccak256(s)`, the function selector of the EVM's ABI.
- **EIP-712.** `hashStruct` and `typeHash` are as EIP-712 fixes them,
  restated in §4.1 in full for the three types this law uses, and where
  EIP-712's wording and §4.1 could be read apart, §4.1 governs; this law
  signs nothing and has no domain.
- **Member tables.** In every member table and element table of this law,
  `required` means the key is present, `optional` means the key may be
  absent, and a key present with any value, `null` included, is a member
  present; the only spelling of an absent optional member is the absent key.
  A row's form names the shape a member must have at the step that reads it,
  after §2.5 has already decided charset and number shape: a row whose form
  is `prose string` tests that the value is a string and nothing else; a row
  whose form is `int` is failed by a value of non-numeric shape (`true`,
  `false`, a string, `null`, an array, an object), every numeric spelling
  outside §2.2 having failed `E_NUMBER` at §2.5; a row whose form is
  `hex20`, `hex32`, `hexbytes`, or `dec256` tests the value against that
  form, a string of another length or another charset failing it; a row
  whose form is `symbol` or `skeleton string` tests that the value is a
  string, non-empty where the form is `symbol` or the row says so, and
  carries no U+0020 where the form is `symbol`, the rest of its charset
  having been decided at §2.5; a row whose form is `string` or `array` tests
  that shape and nothing else, the rule column and §3.3 saying what is
  tested next. In §3.4 a row's token names a failure of its form and of its
  rule alike; the tokens of §3.2's members and their relations are the ones
  §3.3 names, in its order, and an element's token is the one §3.4's table
  names for it (`E_TAG` for a tag), reached in §3.3's order (this paragraph
  decides tokens and is a [D] rule). A rule column's clauses about the
  standard, execution, a client, or a producer describe and decide nothing.

---

## 2. Canonical form

**[D]** `chelek.proposal/1` uses one serialization of one closed value
universe, and one acceptance test. The profile is RFC 8785 (JSON
Canonicalization Scheme) with the restrictions stated here; where this
section and the RFC differ, this section governs. `canonical(b)` over a
byte string `b` is §2.5 in full, yielding the value or one of the eight
tokens that section can name.

**[D] 2.1 Value universe.** A value is exactly one of: the literal `null`;
the literal `true`; the literal `false`; an integer; a string; an array of
values; an object whose members map keys to values. Nothing else is a value.
In particular no value is a number carrying a minus sign, a fraction, or an
exponent: floating point is unrepresentable. A **value position of numeric
shape** is a position at which the grammar admits a value and whose first
byte is `-`, `+`, `.`, or a decimal digit; a position at which the grammar
admits a value is one whether or not insignificant whitespace precedes it,
the position immediately after an array's `[` is one, the `]` the grammar
also admits there taking nothing from it, and a member-name position is
never one. **The bytes there** are the maximal run of bytes beginning at
that first byte and drawn from `0`–`9`, `+`, `-`, `.`, `e`, and `E`. A value
position of numeric shape fails `E_NUMBER` when the bytes there are not an
integer under §2.2, whether they fail RFC 8259's number grammar or satisfy
it outside the universe; every other failure to parse fails `E_JSON`.

**[D] 2.2 Integers.** An integer is written in decimal with no sign, no
leading zeros (the integer zero is written `0`), and lies in
[0, 2^53 − 1]. A number outside that range fails acceptance.

**[D] 2.3 Strings.** Strings are sequences of Unicode scalar values (no
surrogate code points), encoded as UTF-8. A `\u` escape whose four
digits name a code point in U+D800–U+DFFF fails `E_JSON`, whether or not
a second such escape follows it; §2.4 defines canonical bytes only over
scalar values, and no accepted byte string reaches it carrying a
surrogate. Two charsets apply:

- **Keys** are skeleton strings (every scalar value in U+0020 through
  U+007E) and non-empty. A key carrying any other scalar value, or none,
  fails `E_KEY_CHARSET`.
- **String values** are skeleton strings, except inside a prose subtree.
  A member whose decoded key is the three bytes `_md`, or ends in them,
  opens a prose subtree: that member's own value, and every string value
  at any depth within it (through arrays and nested objects), is a prose
  string and may carry any scalar value, including U+0000 through U+001F
  and U+007F. Keys inside a prose subtree remain keys under the key
  rule. Outside every prose subtree, a string value carrying a scalar
  value outside U+0020 through U+007E fails `E_VALUE_CHARSET`. A prose
  subtree opens at whatever depth its member sits, the root object
  included; the one key of a proposal that ends in `_md` is
  `note_md` at the root (§3.2), and every other string value of a
  proposal, at any depth, is a skeleton string before any table below
  reads it. U+FEFF has no special standing as a mark: outside a prose
  subtree the key and value charsets refuse it like any scalar value
  above U+007E, inside a prose subtree it is carried and emitted raw
  like any other scalar value, and at every position outside a string,
  the first three bytes of `b` among them, `EF BB BF` is a sequence RFC
  8259's grammar admits nowhere, so `b` fails test 2 where test 1 has
  not already named `E_UTF8` (§2.5).

Every test in this section is applied to decoded strings: the key
charset, the value charset, and the `_md` suffix are each decided after
escape decoding, never on the input's raw bytes. A raw byte in 0x00
through 0x1F inside a string is not admitted by RFC 8259's `unescaped`
production and is a grammar failure at test 2 of §2.5 whose triggering
byte is that raw byte, named `E_JSON` where `b` is valid UTF-8 and no
earlier triggering byte names another fault, whatever charset would
apply to the string it appears in: the permission for prose strings to
carry U+0000 through U+001F is a permission over decoded scalar values
and never over the input's raw bytes, and §2.4 item 3 fixes their only
canonical spelling.

**[D] 2.4 Canonical bytes.** The canonical bytes of a value are produced
by:

1. `null`, `true`, `false` as those four, four, and five ASCII bytes.
2. An integer as its decimal digits per §2.2.
3. A string as `"`, its scalar values in order, `"`, where each scalar
   value is emitted as: `"` → `\"`; `\` → `\\`; U+0008 → `\b`; U+0009 →
   `\t`; U+000A → `\n`; U+000C → `\f`; U+000D → `\r`; any other value in
   U+0000–U+001F → `\u00` followed by two lowercase hexadecimal digits;
   every other scalar value (U+0020 and above, U+007F and the C1 range
   included) as its raw UTF-8 bytes, never escaped.
4. An array as `[`, its elements' canonical bytes in order joined by `,`,
   `]`.
5. An object as `{`, its members as `key-bytes:value-bytes` joined by
   `,`, `}`, where key-bytes are the canonical bytes of the key as a
   string, and members are ordered by the bytewise order of their
   decoded UTF-8 keys. Test 4 of §2.5 restricts every key to U+0020
   through U+007E and runs before test 6, so no value reaches this item
   with a key on which that order differs from the RFC's UTF-16
   code-unit order.
6. No byte lies between the pieces produced by items 1 through 5: no
   whitespace is emitted as structure. A whitespace scalar value inside a
   string is part of that string and is emitted by item 3 like any other
   scalar value. The output is UTF-8.

**[D] 2.5 Acceptance is roundtrip identity.** A byte string `b` is
accepted as canonical iff it passes the following tests, decided in this
order, the first failure naming the fault:

1. `b` is valid UTF-8 (§1) over its whole length, whatever the parse of
   test 2 would have reached: `E_UTF8`.
2. `b` matches RFC 8259's `JSON-text` production: `E_JSON`; within the
   parse, a container (array or object) opening at nesting depth 129,
   the root container counted as depth 1, fails `E_DEPTH` at the moment
   it opens and before any later byte is read; a value position of
   numeric shape that is not an integer under §2.1 and §2.2 fails
   `E_NUMBER`; a surrogate escape fails `E_JSON` (§2.3). Within this test
   the fault named is the one whose triggering byte comes earliest in
   `b`: the triggering byte of `E_DEPTH` is the `[` or `{` of the
   container opening at depth 129, the triggering byte of `E_NUMBER` is
   the first byte of the value position of numeric shape, the triggering
   byte of a surrogate escape is its `\`, and the triggering byte of a
   grammar failure is the first byte no continuation of the `JSON-text`
   production admits, or the position one past the end of `b` when `b`
   is a proper prefix of some JSON text. The fault whose triggering byte
   comes earliest is the one named, and a fault whose triggering byte
   the parse never reaches is never named; one left-to-right parse that
   stops at its first fault realises this rule. Where two faults share a
   triggering byte, the fault named is the one earlier in the order
   `E_DEPTH`, `E_NUMBER`, surrogate escape, grammar failure; in
   particular a value position whose first byte is `+` or `.` names
   `E_NUMBER` and never `E_JSON`, though RFC 8259 admits neither byte
   there. That is the one shape a tie takes: a bracket the grammar
   refuses opens no container, so `E_DEPTH` shares no triggering byte
   with a grammar failure, and an escape the grammar admits is no
   grammar failure, so neither does a surrogate escape. So `0x10` at a
   value position fails `E_JSON` (the numeric run is `0`, an integer,
   and `x` is the fault) while `01` fails `E_NUMBER`, and a byte string
   carrying 128 nested containers passes this test while one carrying
   129 fails it. A scalar root has depth 0.
3. Every object at every depth has distinct keys after escape decoding:
   `E_DUP_KEY`.
4. Every key satisfies §2.3: `E_KEY_CHARSET`.
5. Every string value satisfies §2.3: `E_VALUE_CHARSET`.
6. The canonical bytes of the parsed value, computed by §2.4, equal `b`
   byte for byte: `E_NOT_CANONICAL`.

Test 3 ranges over every object of `b`'s parse and over the member
sequence each object's bytes write, duplicates included; tests 4 and 5
range over every key and every string value of the whole parsed value,
at every depth. Each of the three is decided in full before the next
begins, so a value that both repeats a key and carries a key outside the
charset fails `E_DUP_KEY`; unlike test 2, position within the value
never selects between two of them.

RFC 8259's `JSON-text` production admits insignificant whitespace before
and after the value, so a byte string carrying a trailing newline or a
leading space is one JSON text and, where no earlier test names a fault,
fails at test 6 as `E_NOT_CANONICAL`. A byte order mark is not
whitespace under that production, so a byte string beginning `EF BB BF`,
and one carrying those bytes at any position outside a string, fails
test 2 as `E_JSON` where no earlier test names a fault. Every variant
spelling of a value this universe admits (member order, escape choice)
fails at test 6, except that a spelling carrying a surrogate escape is
named `E_JSON` by test 2, a spelling whose escape decodes to a scalar
value a charset refuses is named by test 4 or test 5, a spelling of a
number outside §2.2's form, a fraction, an exponent, a leading zero, or
a sign among them, is named `E_NUMBER` by test 2, a spelling of a value
nested past 128 containers is named `E_DEPTH` by test 2, and a spelling
RFC 8259's grammar does not admit at all, a raw byte in 0x00 through
0x1F inside a string among them, is named `E_JSON` by test 2; a byte
string that spells no value of this universe, an unknown literal such as
`NaN`, `Infinity`, or `undefined` among them, fails at test 2 as
`E_JSON`, except that `-Infinity` opens a value position of numeric
shape and fails as `E_NUMBER`. None of them needs an individual
prohibition.

---

## 3. The proposal

A proposal is the act itself, in executable form: the calls the company
is to make, the documents they rest on, the contribution the act pulls
where it pulls one, the seats it mints where it mints, and the
proposer's tags and words, in one canonical object that any client
composes and any table imports.

**[D] 3.1 Bytes and hash.** A proposal is a byte string `b`. Its identity
is `proposalHash(b)` = `sha256(b)`, defined for every byte string:
whether `b` is a proposal is §3.3's separate question, so that a table
may hold the identity of a file it has not read and a reader may name a
file that fails to verify.

**[D] 3.2 Members, closed.** A proposal is a canonical object with
exactly these members and no others:

| key | presence | form | rule |
|---|---|---|---|
| `v` | required | string | byte-equal to `chelek.proposal/1` |
| `chain` | required | int | the chain every call goes to; the standard computes §4.1 with its own chain id in this place, so a file for another chain never recomputes to the chain's record |
| `window` | optional | int | at least 1: the proposal's objection window in attention seconds on the table's schedule, an attention second being a second of a minute the schedule watches; absent, the table's shortest applies; present, the standard refuses it below the table's shortest, which this law does not read (§3.6) |
| `calls` | required | array | zero or more call elements (§3.4), performed in order, all or none |
| `documents` | required | array | zero or more document elements (§3.4): the originals the calls rest on, by digest; no `sha256` repeated |
| `token` | optional | hex20 | nonzero: the one ERC-20 the act's shares and payments are pulled in; present exactly when `share` is present; an act that pulls in two ERC-20s is two proposals |
| `share` | optional | dec256 | each seat's equal contribution in `token`, pulled seat by seat at execution; present exactly when `token` is present; zero only where `issue` is present, the act then pulling from its issue's payers alone |
| `issue` | optional | array | at least one issue element (§3.4): the seats the act mints and the payment each rides on; present only where `token` is present; no `holder` repeated |
| `tags` | required | array | zero or more non-empty skeleton strings the proposer chooses (a department, a counterparty, a venue); the standard never reads them, the clients' attention filters do |
| `note_md` | required | prose string | what the act is, in the proposer's words |

**[D] 3.3 Order of decision.** `proposal(b)` yields the proposal or one
token, decided in this order: `canonical(b)` (its tokens); the root is
an object (`E_PROPOSAL`); the six required members are present
(`E_PROPOSAL_MISSING`), then no member beyond the ten
(`E_PROPOSAL_CLOSED`); `v` (`E_PROPOSAL_V`); `chain` an int
(`E_PROPOSAL_CHAIN`); `window`, where present, an int at least 1
(`E_PROPOSAL_WINDOW`); `calls` an array (`E_PROPOSAL_CALLS`), then each
element in order under §3.4's call table, the first faulting element
naming the fault with its index counted from 0; `documents` an array
(`E_PROPOSAL_DOCUMENTS`), then each element in order under §3.4's
document table with its index, then no `sha256` repeated
(`E_PROPOSAL_DUP_DOCUMENT`, carrying the index of the first element whose
`sha256` an earlier element already carries); `token`, where present,
hex20 and nonzero (`E_PROPOSAL_TOKEN`); `share`, where present, dec256
(`E_PROPOSAL_SHARE`); `token` and `share` both present or both absent
(`E_PROPOSAL_CONTRIBUTION`); `issue`, where present, a non-empty array
(`E_PROPOSAL_ISSUE`), then `token` present (`E_PROPOSAL_ISSUE_TOKEN`),
then each element in order under §3.4's issue table with its index, then
no `holder` repeated (`E_PROPOSAL_DUP_ISSUE`, carrying the index of the
first element whose `holder` an earlier element already carries);
`share`, where present and zero, only beside an `issue` present, a
zero `share` without an `issue` being refused (`E_PROPOSAL_SHARE_ZERO`);
`calls` non-empty or `token` present (`E_PROPOSAL_EMPTY`: a proposal
performs a call, pulls a contribution, or mints seats, and one that does
none of these is no act, a present `token` implying a nonzero `share` or
an `issue`); `tags` an array
(`E_PROPOSAL_TAGS`), then each element in order a non-empty skeleton
string (`E_TAG`, carrying the index of the first element that is not);
`note_md` a string (`E_PROPOSAL_NOTE`). A byte string that passes is a
proposal; nothing else is.

**[D] 3.4 Element tables.** Each table below is written as sentences,
its rows being the members named in order, each with its form, its
rule and its token. Each is decided in the order its rows are written,
the element an object first, then its required members present, then
no member beyond its list, then the rows.

A **call** (token prefix `E_CALL`): an object (`E_CALL`); `to`, `value`,
`data` required and no other member (`E_CALL_MISSING`, then
`E_CALL_CLOSED`); `to` hex20 and nonzero (`E_CALL_TO`); `value` dec256
(`E_CALL_VALUE`: the native value the call carries, zero on every call
of a company that holds no native value); `data` hexbytes
(`E_CALL_DATA`: the calldata, possibly empty).

A **document** (token prefix `E_DOCUMENT`): an object (`E_DOCUMENT`);
`sha256`, `kind`, `name` required and no other member
(`E_DOCUMENT_MISSING`, then `E_DOCUMENT_CLOSED`); `sha256` hex32 and
nonzero (`E_DOCUMENT_SHA256`: the digest of the original's bytes, which
travel beside the file or are fetched by digest); `kind` a symbol
(`E_DOCUMENT_KIND`: the original's own version literal where it has one,
or `abi` for a contract's ABI as JSON text; this law matches none of
them); `name` a non-empty skeleton string (`E_DOCUMENT_NAME`: the file
name the proposer gives it).

An **issue** (token prefix `E_ISSUE`): an object (`E_ISSUE`); `holder`,
`payer`, `seats`, `amount` required and no other member (`E_ISSUE_MISSING`,
then `E_ISSUE_CLOSED`); `holder` hex20 and nonzero (`E_ISSUE_HOLDER`: who
receives the new seats); `payer` hex20 and nonzero (`E_ISSUE_PAYER`: the
wallet a nonzero `amount` is pulled from at execution, which the standard
pulls only on that wallet's own word for this proposal, an issue binding
nobody; and, where the element is gated (§4.3), the address the standard
requires of the caller that fires the act); `seats` an int at least 1
(`E_ISSUE_SEATS`: the whole seats minted); `amount` dec256
(`E_ISSUE_AMOUNT`: what `payer` is pulled, in `token`, zero admitted, a
table that seats a partner for what they bring pulling nothing).

**3.5 Meaning.** The file is what the table posts: the standard's `propose`
takes `window` (zero where absent), `calls`, `token` (zero where absent),
`share` (zero where absent), and `issue` (empty where absent) as its
arguments, computes the digest of §4.1 over them with its own chain id as
`chain`, and stores that digest beside the file's `proposalHash`, which it
takes as data; a holder's client fetches the file by `proposalHash`,
recomputes §4.1 from it, and compares. `documents`, `tags`, and `note_md`
reach the chain through `proposalHash` alone. `window` names the proposal's
own objection window where the proposer wants one longer than the table's
shortest, so that the tables above have the time their machines need;
whether it is long enough is the client's arithmetic and whether it is at
least the shortest is the chain's refusal. A nonzero `share` makes the act a
contribution (§4.3), which pulls every holder's shares, one per seat, from
the funding wallet each has bound; `issue` makes it a minting, which is
structural (§4.2); a nonzero `amount` in it makes the minting priced, and a
gated element (§4.3), one that is priced or names a `payer` other than its
`holder`, makes it gated, fired only by a caller that is the payer of every
gated element, so that a minting anyone may fire is one whose every element
pays nothing and names its own `holder` as its `payer`. A spend is `calls`
alone: a call to the company's wallet, or to anything else the company may
call. A call that registers the company's consent at a venue rests on the
originals from which the importer recomputes its digest by the venue's own
law before it lists the proposal (§3.6, §6); which law that is is the
venue's to say, and what it tests and which originals a consent needs are
that law's.

**[O] 3.6 Producers.** A producer omits `window` where the window it wants
is the table's shortest, so that one act has one file and one digest; a
producer that names a window names one longer than the shortest. A producer
that means a minting anyone may fire writes each element's `amount` as `0`
and its `holder` as its `payer`, and one that means a minting one address
alone fires writes that address as the `payer` of every gated element
(§4.3). A producer whose call registers the company's consent at a venue
puts among `documents` the originals from which the venue's law computes the
digest the call carries, each under its own version literal as its `kind`. A
producer puts a document of kind `abi` for every `to` whose ABI it holds. A
producer that appoints a manager names the departments as skeleton strings,
since a proposal's `tags` are skeleton strings and the two are compared byte
for byte by the clients that read them. None of this is decided by a
predicate of this law.

---

## 4. The digest and the readings

**[D] 4.1 Typed data.** Three type strings, byte for byte:

    Call(address to,uint256 value,bytes data)

    Issue(address holder,address payer,uint256 seats,uint256 amount)

    Proposal(uint256 chain,uint256 window,Call[] calls,address token,uint256 share,Issue[] issue)Call(address to,uint256 value,bytes data)Issue(address holder,address payer,uint256 seats,uint256 amount)

each type's hash being `keccak256` of its string as ASCII. Then:

- `hashStruct(call)` = `keccak256(typeHash(Call) ‖ word(to) ‖ word(value)
  ‖ keccak256(data))`, `to` being the 20-byte address its hex20 spells,
  `value` the integer its dec256 spells, and `data` the bytes the member
  spells, the empty byte string hashing to `keccak256` of nothing; every
  other address member below is the address its hex20 spells, and every
  other integer member the integer its form, `int` or `dec256`, spells.
- `hashStruct(issue)` = `keccak256(typeHash(Issue) ‖ word(holder) ‖
  word(payer) ‖ word(seats) ‖ word(amount))`.
- `proposalDigest(P)` = `keccak256(typeHash(Proposal) ‖ word(chain) ‖
  word(window) ‖ keccak256(hashStruct(call_0) ‖ … ‖ hashStruct(call_k)) ‖
  word(token) ‖ word(share) ‖ keccak256(hashStruct(issue_0) ‖ … ‖
  hashStruct(issue_m)))`, `window` taken as 0 where absent, `token` as
  the zero address and `share` as 0 where absent, `issue` as the empty
  array where absent, and an empty array's hash being `keccak256` of the
  empty byte string.

Nobody signs the digest and it has no domain: it is the value the
standard computes over the arguments of `propose` and its own chain id
and stores, so that a file and the chain's record bind to each other
through one value.

**[D] 4.2 The structural reading.** Thirteen ASCII strings, byte for byte:

    setSchedule(uint256,uint256,uint256[40])

    setSuccessor(address)

    appoint(address,string[])

    setRetention(address,uint16,uint256,uint32)

    affirm(uint256)

    transferSeats(address,uint256)

    approveSeats(address,uint256)

    bindWallet(address,address)

    allow(address,address,uint256)

    declare(address)

    accede(address)

    record(uint256,address)

    strike(uint256)

the structural functions, the first nine the standard's own: the first four
the company calls on itself, the next four it calls at another table, one it
holds or means to hold a seat at, and the ninth it calls on its own wallet;
the tenth and the eleventh it calls at the succession book the standard
reads, handing its own record to another key and taking up another's; the
last two it calls at the standard's copies book, recording and striking a
copy of itself on another chain. `structural(P)` over a proposal is `true`
iff `issue` is present, or some element of `calls` has a `data` of at least
4 bytes whose first 4 bytes equal `selector(s)` for one of the thirteen;
otherwise `false`. The reading looks at the bytes alone, whatever `to`
names: a call carrying one of the thirteen selectors to any address takes
the structural voice, which refuses nothing of a holder's and costs nothing
but a majority.

**[D] 4.3 The contribution, priced and gated readings.** `contribution(P)`
over a proposal is `true` iff `share` is present and the integer it spells
is nonzero. An element of `issue` is priced iff the integer its `amount`
spells is nonzero, and gated iff it is priced or the addresses its `payer`
and its `holder` spell differ. `priced(P)` over a proposal is `true` iff
`issue` is present and some element of it is priced. `gated(P)` over a
proposal is `true` iff `issue` is present and some element of it is gated.
So a priced proposal is gated, and a proposal whose `token` is present reads
`false` on all three where `share` is zero and every element of `issue` has
a zero `amount` and one address as its `holder` and its `payer`.

**4.4 Meaning.** The structural reading is what the standard decides at
`propose` (a manager may post no structural proposal) and at passage (a
structural proposal passes only where seats holding more than half have
affirmed, beside the silence every proposal needs inside its window), and
what a client shows a holder as the act's currency: the window and the
schedule, the succession pointer, the appointing of a manager, the
retention, the affirming of an act at an upper table, the company's own
transfer of seats it holds, the approval of an operator over seats the
company holds, the binding of the company's wallet at an upper table, the
allowance the company's wallet grants there, the handing of the company's
record to another key and the taking up of another's, the recording and the
striking of a copy on another chain, and the minting of seats are
structural; everything else passes on silence, a contribution pulling its
shares besides. A gated minting, structural as every minting is, is fired
only by a caller that is the payer of every gated element of its `issue`, so
that a minting whose gated elements name two payers is fired by none. A call
to a foreign contract that happens to carry one of the thirteen selectors is
read as structural, which costs a holder who posts it a majority and nobody
anything else, and which a manager may not post. The approval is structural
because it hands another address the moving of seats the company holds. The
handing-on is structural because the key that then acts for the company acts
for it wherever its address is named, at a venue and at every table it holds
seats at, where it gathers those seats into its own name; the taking-up
because the company then acts for another's address wherever that address is
named, and its own address joins that record, so that an appointment kept
under its own address lapses; and an accession once made is never unmade.
The recording and the striking are structural because each is this company's
word on which companies on other chains are its copies, two such words, one
on each side, making two companies copies of one another. The operator's
move is none of the thirteen: once the approval stands, a call that has the
operator move seats within the allowance adds no structural voice to the act
that carries it, the majority having spoken at the approval, as an allowance
once granted is drawn on without another. So too the operator's hold and its
release, the majority having spoken at the approval that funds the hold, and
the move by which the company, as the current key of a record it took up,
takes into its own name the seats under a former key of that record, the
majority having spoken at the taking-up. The binding by which the company
names, at an upper table it holds or means to hold seats at, the wallet it
is pulled from and the address it is paid at, and the allowance its wallet
grants an upper table's wallet, are structural because each parts with
capital or income on that table's clock, not this one's; the retention is
structural because it diverts a share of every holder's income to the
wallet. A contribution's shares and an issue's payments are pulled by
`transferFrom` against standing allowances at execution and by no predicate
here; a holder's funding wallet unbound, not accepting, or short, a payer of
a nonzero `amount` whose word for the proposal is missing, or a seat count
that moved since the posting under a gated minting, refuses the execution
there, the act standing until its expiry.

---

## 5. Tokens and vocabularies

**Canonical tokens** (closed; by §2.5): `E_UTF8`, `E_JSON`, `E_NUMBER`,
`E_DEPTH`, `E_DUP_KEY`, `E_KEY_CHARSET`, `E_VALUE_CHARSET`,
`E_NOT_CANONICAL`.

**Document tokens** (closed; one per rejection, by the orders of §3.3
and §3.4): the canonical tokens; `E_PROPOSAL`, `E_PROPOSAL_MISSING`,
`E_PROPOSAL_CLOSED`, `E_PROPOSAL_V`, `E_PROPOSAL_CHAIN`,
`E_PROPOSAL_WINDOW`, `E_PROPOSAL_CALLS`, `E_PROPOSAL_DOCUMENTS`,
`E_PROPOSAL_TOKEN`, `E_PROPOSAL_SHARE`, `E_PROPOSAL_CONTRIBUTION`,
`E_PROPOSAL_ISSUE`, `E_PROPOSAL_ISSUE_TOKEN`, `E_PROPOSAL_SHARE_ZERO`,
`E_PROPOSAL_EMPTY`, `E_PROPOSAL_TAGS`, `E_PROPOSAL_NOTE`; with an index:
`E_PROPOSAL_DUP_DOCUMENT`, `E_PROPOSAL_DUP_ISSUE`, `E_TAG`, `E_CALL`,
`E_CALL_MISSING`, `E_CALL_CLOSED`, `E_CALL_TO`, `E_CALL_VALUE`,
`E_CALL_DATA`, `E_DOCUMENT`, `E_DOCUMENT_MISSING`, `E_DOCUMENT_CLOSED`,
`E_DOCUMENT_SHA256`, `E_DOCUMENT_KIND`, `E_DOCUMENT_NAME`, `E_ISSUE`,
`E_ISSUE_MISSING`, `E_ISSUE_CLOSED`, `E_ISSUE_HOLDER`, `E_ISSUE_PAYER`,
`E_ISSUE_SEATS`, `E_ISSUE_AMOUNT`.

Every rejection of a byte string carries exactly one token from these
closed sets, decided by the orders of §2.5, §3.3, and §3.4; a verifier
that rejects for the wrong reason is distinguishable from one that
rejects correctly.

**Readings** (closed): the four booleans `structural`, `contribution`,
`priced`, and `gated` of §4.2 and §4.3, carried by a passing proposal's
answer and by no token.

**Literals this law fixes**: inside a document, the version literal
`chelek.proposal/1`, which §3.3 matches, the key suffix `_md` of §2.3,
the member keys of §3.2 and §3.4, the prefix `0x` and the lengths 42 and
66 of §1's hex forms, the charset bounds U+0020, U+0021, and U+007E of
§1 and §2.3, the lower bound 1 of `window` and `seats`, and the kind
`abi` of §3.4, which this law names and never matches; outside one, the
bounds 2^53 − 1 of §2.2, 2^256 − 1 of §1, and 128 of §2.5, the selector
width 4 of §4.2, the three type strings of §4.1, and the thirteen function
strings of §4.2.

---

## 6. Outside the grammar

- **The table and the chain.** Whether `chain` is the chain the table lives
  on: the holder's client, by the recomputation of §3.5. Whether `window` is
  at least the table's shortest, whether the proposer holds a seat or an
  appointment and is the current key of its record, whether a manager posted
  a structural act, from which second no objection is admitted and at which
  the checks of passage are made, whether the shares and the payments can be
  pulled, whether a minting's payer is the current key of its record and has
  given its word, the seat count still stands and that payer fires the act,
  whether another finalized minting of the table still stands, and whether
  the calls succeed: the standard, at `propose`, at passage and at
  execution; and the client's preflight before each.
- **Other chains.** Whether the company stands on other chains, which
  companies there are its copies, and whether an act a table means to take
  on every chain has been taken on each: the copies book and each chain's
  own record, read by the client. A proposal is posted, passes and is
  performed on the one chain its `chain` names, and what holds the acts of
  several chains together is no predicate here: a party that signs for
  seats on several chains has read each chain first, and a table that lets
  its seats wait on a signature has read the lock of the money first, each
  that party's own care.
- **A venue's documents.** Whether a call that registers the company's
  consent at a venue carries a digest that recomputes from the originals
  among `documents`: the venue's own document law, which the importer
  applies, and never a predicate here; which originals a consent needs
  is the venue's own law to say.
- **The ABI.** Whether a `documents` element of kind `abi` is the ABI of
  the contract at `to`, and what a decoded call means: the importer,
  which shows what it can decode and warns where it cannot.
- **The face.** What `note_md` says, whether it matches the calls, and
  whether the tags name a department the proposer was appointed to, the
  appointment's department names and the tags compared byte for byte:
  the holders who read it, and the guard the client keeps in front of
  them.
- **The originals.** Where the bytes a `documents` element names are
  fetched from, and what happens when they cannot be: the client, which
  lists no proposal whose consent calls it cannot check and lists every
  other with the documents it lacks marked.
- **Execution.** Whether one transaction can perform an act this large,
  a contribution over every holder or a minting among many of them: the
  chain's gas bound, and the client that estimates before it posts. A
  proposal the chain cannot execute in one transaction is a proposal all
  the same.
- **Size.** A verifier may refuse a byte string above a bound it
  publishes; such a refusal is not a rejection and carries no token.

---

## 7. Relation to the standard

A proposal's `proposalHash` is the `bytes32` the standard's `propose` stores
as the file's identity, and its `proposalDigest` is the value that function
computes over its own arguments and its chain id and stores beside it; the
first nine strings of §4.2 are the standard's own function signatures, the
tenth and the eleventh those of the succession book the standard reads, and
the last two those of the standard's copies book, and `structural(P)` is the
reading the standard applies to the same bytes, which is exact because the
standard reaches each of the thirteen functions only through a call whose
own data begins with that function's selector and through no forwarding,
batching, or delegation of its own, because a seat moves only by its
holder's own call, by the call of an operator its holder approved through
`approveSeats`, itself one of the thirteen, or into the caller's own name by
the call of the current key of its holder's record, a key other than the
holder only once the holder has handed its record on through
`declare(address)`, itself one of the thirteen, and because both books write
under their caller alone, `record`, `strike` and `declare` in the caller's
own name and `accede` joining the caller to a record only where that
record's current key has declared the caller, so that a call another
contract makes at either for the company changes nothing in the company's
name beyond what the company itself declared. A standard whose digest
differs from §4.1 on some input whose `chain` is the standard's own chain
id, or whose structural set differs from §4.2 on some input, is a standard
this law does not describe (§8.3); the discrepancy is a defect in one
artifact or the other, settled by amending whichever is wrong, and until
then the core of §8.5 decides what this law says, and where §8.5 names none,
this text does.

---

## 8. Freeze and evolution

**8.1** The reference implementation freezes when independently written
implementations, produced from this text, its harness contract, and a
generated corpus with its README alone, agree with it on every input of that
corpus (every token of §2.5 over the inputs the corpus carries, an accepted
input being its own canonical bytes, every document token with its index,
every accepted proposal's `proposalHash` and `proposalDigest`, and the four
readings on both sides: `structural` by `issue` and by each of the thirteen
selectors, and false under a call whose `data` is shorter than 4 bytes,
matches a selector in its first 3 bytes only, or carries one of the thirteen
strings' hash at any other offset; `contribution` under a nonzero `share`,
under a zero `share` beside an `issue`, and with no `token`; `priced` under
a nonzero `amount`, under an `issue` of zero amounts alone, and with no
`issue`; `gated` under a nonzero `amount` whose `payer` is its `holder`,
under a zero `amount` whose `payer` is not its `holder`, under an `issue`
each of whose elements pays nothing and names its `holder` as its `payer`,
and with no `issue`), with every closed boundary of this text witnessed on
both sides by at least one corpus input under every seed the corpus is
generated with, the boundary list being a precondition on the corpus and
never a property claimed of it afterwards; the corpus carries the list
beside itself. No token of this law carries another token. No `[O]` rule is
decided by a predicate of this law and the freeze certifies none. The freeze
further requires one independently written implementation to agree with the
reference implementation on at least one hundred thousand fuzzed samples of
each of four surfaces: §2.5 over fuzzed byte strings; `hexbytes`; `dec256`;
and the selector scan of §4.2 with the three readings of §4.3; each with no
crash, no hang, no nondeterminism, and no false acceptance. §8.5 records
beside the digest it names the sample count and the result of each surface.

**8.2** Once §8.5 names a release digest, agreement with the frozen core
on the corpus is the test anyone can run in seconds, and it is evidence
of conformance and never its definition: conformance is agreement on
every input, and an input outside the corpus on which a verifier differs
from the core is a non-conformance the corpus did not catch and a
reason to grow it.

**8.3** `chelek.proposal/2` is a new version literal; a proposal accepted
under `chelek.proposal/1` is accepted under it forever, and a later law
reads it by this one. A standard whose typed data differs from §4.1 or
whose structural functions differ from §4.2 is a standard this law does
not describe; a proposal's own `v` names the version of this law its
tooling reads.

**8.4** This law names its own core and embeds no other: the canonical
form of §2 is this law's own predicate, stated in full, and an
implementation that reuses code written for another law's canonical
form is measured against this text and this text alone.

**8.5 The core's identity.** Naming a release digest here is the freeze, and
it is the only act that performs it. The release digest of the reference
implementation in `chelek-conformance/proposal-py/` (`chp.py`, `chplaw.py`,
`chpcanon.py`, `chphash.py`; the language's standard library and nothing
else), as `criterion-digest-proposal.sh` computes it, is

`0xff4de22f316e294e4f0c7a3dc7803a9d7fca3736c9cfa9e113eaa95b06135d5b`

named on 2026-12-14. Implementations in Rust, in Node, and in Python each
agreed with the reference implementation on 100,000 fuzzed samples of each
surface of §8.1, with no crash, no hang, no nondeterminism, and no false
acceptance: §2.5 over fuzzed byte strings; `hexbytes`; `dec256`, decimal
strings of 79 through 5,000 digits among its samples in each of the three;
and the selector scan of §4.2 with the three readings of §4.3. The review
record beside this text (docs/chelek-proposal-v1-review.md) records how it
converged and the digests this one supersedes.
