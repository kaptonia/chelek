# CHELEK charter v1 (`chelek.charter/1`)

The charter law of CHELEK: the first of the two document laws a company's
tooling needs beside the standard contract, so that a founder's client,
every holder's client, a venue's client that reads the company, and a
judge's desk agree byte for byte on what a charter is, on the minutes of
the week a table watches, on the second a proposal's window ends, on the
worst calendar span that window can take, and on the address the
company will live at before any code exists. The standard's own document
says what the contract does with these values; `chelek.charter/1` says
what the values are and how each is derived from a document. This
document is the whole law and it is self-sufficient:
every predicate a verifier needs, the byte law of §2 included, is stated
here in full, and nothing in any design document, construction document,
or implementation adds to or subtracts from it.

**Status.** The law is the set of total predicates in this text. Every
rule is a machine decision defined over all inputs; there are no
example-based prohibitions and no blacklists. A conforming
implementation agrees with the core named in §10.5 of this text on every
input; until that core is named this text is the criterion, and a
disagreement is settled by reading it and, where the reading is
contested, by amending it. After the naming this text is the core's
textbook: it says the same thing in prose, and where the two could ever
be read apart, the core binds. Evolution goes through
`chelek.charter/2`.

**Rule classes.** One class of predicate appears, and every rule below is
marked with it; a passage that states no predicate (a definition, a
meaning passage, a list of tokens or literals, a passage on what lies
outside the grammar) carries no mark, §3.5, §4.4, §5.6, and §6.3 among
them:

- **[D]** document predicates: decided offline from the byte strings and
  the arguments the predicate is given, and nothing else. No predicate of
  this law consults a chain, a clock, or a registry; what a contract does
  with a value is the standard's business, and what a client shows or
  offers is the client's.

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
- **`dec(x)`**: the decimal spelling of a non-negative integer `x`, no
  sign, no leading zero (zero is written `0`), of any length; a string
  and never a JSON number, since a value this law computes may pass
  §2.2's bound of 2^53 − 1.
- **`sha256`**: FIPS 180-4 SHA-256 over bytes. **`keccak256`**: the
  Keccak-256 function as used by Ethereum (the pre-FIPS Keccak padding),
  over bytes.
- **Unix seconds**: an integer counting seconds since
  1970-01-01T00:00:00Z.
- **`zero`**: an address or a digest is zero when every byte of it is
  `0x00`; `nonzero` is its negation.
- **`word(x)`**: the 32-byte big-endian encoding of an integer `x` in
  [0, 2^256 − 1]; `word(a)` for a 20-byte address is 12 zero bytes then
  the address.
- **`⌊x⌋`**: the integer part of a non-negative rational `x`; `a mod m`,
  for every integer `a` and every positive integer `m`, the one value in
  [0, m − 1] that differs from `a` by a multiple of `m`.
- **`DEPLOYER`**: the address `0x4e59b44847b379578588920ca78fbf26c0b4956c`,
  the keyless CREATE2 deployment proxy the standard is deployed through;
  the one constant address of this law.
- **`initcode(L)`** for a 20-byte address `L`: the 55 bytes
  `0x3d602d80600a3d3981f3363d3d373d3d3d363d73` ‖ `L` ‖
  `0x5af43d82803e903d91602b57fd5bf3`, the EIP-1167 minimal proxy's
  creation code with `L` as the implementation. **`runtime(L)`** is its
  last 45 bytes, `0x363d3d373d3d3d363d73` ‖ `L` ‖
  `0x5af43d82803e903d91602b57fd5bf3`, the proxy's runtime code.
  **`proxyCodeHash(L)`** = `keccak256(runtime(L))`, the code hash every
  proxy of the logic at `L` carries.
- **`create2(D, s, h)`** = the last 20 bytes of
  `keccak256(0xff ‖ D ‖ s ‖ h)` for a 20-byte address `D`, a 32-byte salt
  `s`, and a 32-byte digest `h`, as EIP-1014 fixes it.
- **EIP-712.** `hashStruct` and `typeHash` are as EIP-712 fixes them,
  restated in §6.1 in full for the two types this law uses, and where
  EIP-712's wording and §6.1 could be read apart, §6.1 governs; this law
  signs nothing and has no domain.
- **Member tables.** In every member table of this law, `required` means the
  key is present, `optional` means the key may be absent, and a key present
  with any value, `null` included, is a member present; the only spelling of
  an absent optional member is the absent key. A row's form names the shape
  a member must have at the step that reads it, after §2.5 has already
  decided charset and number shape: a row whose form is `prose string` tests
  that the value is a string and nothing else; a row whose form is `int` is
  failed by a value of non-numeric shape (`true`, `false`, a string, `null`,
  an array, an object), every numeric spelling outside §2.2 having failed
  `E_NUMBER` at §2.5; a row whose form is `hex20` or `hex32` tests the value
  against that form, a string of another length or another charset failing
  it; a row whose form is `string` or `array` tests that shape and nothing
  else, the rule column and §3.3 saying what is tested next. A failure of a
  row's form is named by the first token of the clause of §3.3 that opens
  with that member's key, or of the member's own row of §3.4, and every
  other failure is named where §3.3 or §3.4 names it (this paragraph decides
  tokens and is a [D] rule); a rule column's clauses about the standard or a
  client describe and decide nothing.

---

## 2. Canonical form

**[D]** `chelek.charter/1` uses one serialization of one closed value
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
  included; the one key of a charter that ends in `_md` is
  `statement_md` at the root (§3.2), and every other string value of a
  charter, at any depth, is a skeleton string before any table below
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

## 3. The charter

A charter is the founding statement of one company: the seat count, the
shortest objection window, the attention hours, the founding holders,
and the founders' words, in one canonical object whose digest the
company's contract pins at founding and whose members that contract
takes as its founding parameters.

**[D] 3.1 Bytes and hash.** A charter is a byte string `b`. Its digest is
`charterHash(b)` = `sha256(b)`, defined for every byte string: whether
`b` is a charter is §3.3's separate question, so that a contract may pin
the digest of bytes nobody has read yet and a reader may name a charter
that fails to verify.

**[D] 3.2 Members, closed.** A charter is a canonical object with exactly
these members and no others:

| key | presence | form | rule |
|---|---|---|---|
| `v` | required | string | byte-equal to `chelek.charter/1` |
| `chain` | required | int | the chain the company is founded on; read by the founding digest of §6, which the standard's `found` computes with its own chain id and never with a value it is handed, so that a charter founds on the chain it names and nowhere else |
| `seats` | required | int | at least 1: the founding seat count; equal to the sum of the `seats` of `holders` |
| `window` | required | int | at least 1: the shortest objection window a proposal at this table may carry, in attention seconds (§5); with `offset` and `mask` the founding schedule (§4) |
| `offset` | required | int | at most 10079: the shift of the hours, in minutes east of UTC modulo 10080 (§4.1); a table at UTC+8 writes 480, one at UTC−5 writes 9780 |
| `mask` | required | array | exactly forty hex32 words: the minutes of the week the table watches (§4.2); bits 96 through 255 of word 39 clear; at least one bit set over the forty |
| `holders` | required | array | at least one holder element (§3.4): the founding registry; no `holder` repeated |
| `predecessor` | optional | hex20 | nonzero: the vessel this company succeeds, data for readers, who resolve the succession by the predecessor's own pointer and never by this member (§8) |
| `statement_md` | required | prose string | who founds this company and what it is for, in the founders' words |

**[D] 3.3 Order of decision.** `charter(b)` yields the charter or one
token, decided in this order: `canonical(b)` (its tokens); the root is an
object (`E_CHARTER`); the eight required members are present
(`E_CHARTER_MISSING`), then no member beyond the nine (`E_CHARTER_CLOSED`);
`v` (`E_CHARTER_V`); `chain` an int (`E_CHARTER_CHAIN`); `seats` an int
at least 1 (`E_CHARTER_SEATS`); `window` an int at least 1
(`E_CHARTER_WINDOW`); `offset` an int at most 10079 (`E_CHARTER_OFFSET`);
`mask` an array of exactly forty elements (`E_CHARTER_MASK`), then each
element in order a hex32 (`E_MASK_WORD`, carrying the index of the first
element that is not), then bits 96 through 255 of word 39 clear
(`E_CHARTER_MASK_TAIL`), then at least one bit set over the forty words
(`E_CHARTER_MASK_EMPTY`); `holders` a non-empty array
(`E_CHARTER_HOLDERS`), then each element in order under §3.4's table, the
first faulting element naming the fault with its index counted from 0,
then no `holder` repeated (`E_CHARTER_DUP_HOLDER`, carrying the index of
the first element whose `holder` an earlier element already carries),
then the sum of the elements' `seats` equal to `seats`
(`E_CHARTER_SUM`); `predecessor`, where present, a nonzero hex20
(`E_CHARTER_PREDECESSOR`); `statement_md` a string
(`E_CHARTER_STATEMENT`). A byte string that passes is a charter; nothing
else is.

**[D] 3.4 The holder element** (token prefix `E_HOLDER`). An element is
an object (`E_HOLDER`) with exactly these members and no others, the
required members present (`E_HOLDER_MISSING`) and then no member beyond
the two (`E_HOLDER_CLOSED`), the rows then decided in the order written:

| key | presence | form | rule |
|---|---|---|---|
| `holder` | required | hex20 | nonzero (`E_HOLDER_ADDRESS`): the founding holder's address |
| `seats` | required | int | at least 1 (`E_HOLDER_SEATS`): the whole seats it holds at founding |

The element's index in the array is its position in the founding
registry and nothing else; the registry the contract keeps is a mapping
from holder to seats, and order carries no right.

**3.5 Meaning.** The charter is what the founders hand the standard's
`found`: the contract pins `charterHash(b)` and takes `seats`, `window`,
`offset`, `mask`, and `holders` as its founding parameters, and proves
the address it was founded at from the same values and its own chain id
(§6). The parameters that govern consent, `seats`, `window`, and the
hours, are the founding values alone: the seat count grows by
minting, and the window and the hours change together by a
structural act into another schedule of §4, each on the chain and none
in the document, so a reader who wants the current values reads the
contract, and a reader who wants the founding values reads the charter
(§8). `predecessor` is what a
successor's founders say about their lineage; a reader resolves lineage
by the predecessor's own succession pointer, which a founder cannot
write, and a `predecessor` no pointer answers to is a claim and nothing
more. The `statement_md` is the founders' words, bound by the digest and
read by no predicate.

---

## 4. The schedule

A **schedule** `S` is a triple `(window, offset, mask)` of a window,
an int at least 1, an offset, an int at most 10079, and a mask of exactly
forty hex32 words with bits 96 through 255 of word 39 clear and at least
one bit set over the forty: the rules §3.3 decides over a charter's three
members of those names; the **hours** of `S` are its `offset` and
`mask`. A charter's **founding schedule** is the triple its `window`,
`offset`, and `mask` spell, and every predicate of this
section and of §5 is defined over a schedule, a charter standing for its
founding schedule wherever one is handed in; the standard's current
schedule after a structural act is another schedule of the same shape
(§8, §9), and nothing below reads anything else.

**[D] 4.1 Minutes.** For a schedule `S` and a non-negative integer `t`
of Unix seconds, the **minute index** `minute(S, t)` = `(⌊t / 60⌋ +
offset + 4320) mod 10080`, `offset` being `S`'s. The week runs from
index 0, the first minute of Monday in the table's own clock, to index
10079, the last minute of Sunday; 1970-01-01 was a Thursday, 5760 minutes
before the first Monday, and 4320 is 10080 − 5760, so that with `offset`
0 index 0 is Monday 00:00 UTC, and with `offset` 480 it is Monday 00:00
at UTC+8. The offset is fixed: a jurisdiction's seasonal shift moves the
table's watched block by an hour twice a year, and a table that minds
sets the block with an hour to spare (§8).

**[D] 4.2 Watched minutes.** Word `k` of `S`'s mask, read as a 256-bit
big-endian integer, carries minutes `256k` through `256k + 255`, bit `j`
(bit 0 the least significant) standing for minute `256k + j`. Minute `i`
is **watched** iff bit `i mod 256` of word `⌊i / 256⌋` is 1. Word 39
carries minutes 9984 through 10079 in its bits 0 through 95 and nothing
in its bits 96 through 255, which §3.3 requires clear.

**[D] 4.3 The count.** `watched(S)` is the number of watched minutes in
the week, an int in [1, 10080], a schedule having no empty mask.

**4.4 Meaning.** The hours are the company's public statement of when
its holders look: a window of §5 counts only these minutes, so a
proposal posted at any hour is visible for its whole window to anyone
keeping the hours the charter declares. A minute is the finest promise
anyone keeps, and the client's picker of hours offers nothing finer.
Holidays are not in the mask: a day the mask marks is a day the table
watches, and a table that keeps a holiday lengthens its window to cover
it or keeps one holder watching (§8).

---

## 5. The walk

**[D] 5.1 Attention seconds.** For a schedule `S` and non-negative
integers `t` and `T` of Unix seconds with `t ≤ T`, `A(S, t, T)` is the
number of integers `s` with `t ≤ s < T` such that `minute(S, s)` is
watched: the attention seconds in the half-open span from `t` to `T`.

**[D] 5.2 The deadline.** `deadline(S, t, w)` over a schedule `S`, a
**posting second** `t`, a non-negative integer, and a window `w`, an
integer at least 1, is the least `T` with `A(S, t, T) = w`. Neither
argument is bounded by §2.2: the expiry of §5.3 walks from a deadline
that may pass 2^53 − 1, and the harness hands in what its own contract
bounds. It exists, some minute being watched, and it lands on a second:
`A(S, t, T)` rises by at most one per unit of `T`, so the least
`T` is the one at which the `w`-th attention second ends. The seconds
left in the posting minute count where that minute is watched, every
watched minute after it counts sixty, and an unwatched minute counts
nothing; a posting outside the watched minutes starts its clock at the
next watched minute. An implementation may take the week's period and
the mask's words in steps of any size it likes, since the value is the
same however it is reached.

**[D] 5.3 The expiry.** `expiry(S, t, w)` = `deadline(S, deadline(S, t,
w), w)`: one more window on the same clock, walked from the deadline
second.

**[D] 5.4 The window rule.** `walk(S, t, w)` over a schedule, a posting
second and a window, the last two each a non-negative integer, yields the
pair `(deadline, expiry)` of §5.2 and §5.3, or `E_WALK_WINDOW` where `w` is
below `S`'s window: a proposal's window is the table's shortest or a longer
one, never a shorter, as the standard's `propose` refuses it under its
current schedule. `walk(S, t)` with no window is `walk(S, t, window)`.

**[D] 5.5 The calendar bound.** `bound(S, w)` over a schedule and a
window, an integer at least 1, is the greatest value of `deadline(S, T, w)
− T` over the seconds `T` at which a minute begins, one per minute index
`i` in 0 through 10079, any second with `minute(S, T) = i` and `T mod 60
= 0` serving for `i`, the value being the same for every such second by
the week's period. A schedule's **calendar bound** is `bound(S, window)`
for its own window, and a charter's is its founding schedule's.
`bound(S, w)` is `w` where every minute is watched. Where some minute is
unwatched, the greatest value is attained at the start of an unwatched
minute `i` whose predecessor, minute `(i − 1) mod 10080`, is watched,
since the span `deadline(S, T, w) − T` never falls as `T` moves through a
watched second and falls by one as it moves through an unwatched one; an
implementation may confine its search to those starts, or reach the
value any other way, since it is the same however it is reached, and the
walk from any other second is bounded by it. The rule of §5.4 does not
apply here: `bound` takes any window at least 1, so that a client may
price a window it has not yet chosen.

**5.6 Meaning.** The deadline is the calendar timestamp the standard stores
when a proposal is posted, and the expiry is the second after which nobody
may fire it; the two walks run at posting, on the proposer's gas. The
calendar bound is the number a venue compares against its own windows. A
venue that requires a company-side response or confirmation window to exceed
it checks this in its contract at activation where that contract takes the
number, and otherwise in its client before the client exports the activating
proposal (§8). The next opening from a second `t`, which clients show beside
every pending proposal, is `deadline(S, t, 1) − 1`: `t` itself where its
minute is watched, and the first second of the next watched minute
otherwise. The standard refuses execution at a second after the expiry, and
at a second before the deadline unless every seat has affirmed and the
standard admits an early act at that second: `T ≤ expiry` is necessary,
`deadline ≤ T` is necessary short of unanimity and at every second at which
the standard holds acts to their windows, and what else execution requires
is the standard's.

---

## 6. The founding digest and the company address

**[D] 6.1 Typed data.** Two type strings, byte for byte:

    Holder(address holder,uint256 seats)

    Founding(uint256 chain,bytes32 charterHash,uint256 seats,uint256 window,uint256 offset,uint256[40] mask,Holder[] holders)Holder(address holder,uint256 seats)

each type's hash being `keccak256` of its string as ASCII. Then:

- `hashStruct(h)` for a holder element `h` = `keccak256(typeHash(Holder)
  ‖ word(h.holder) ‖ word(h.seats))`, `h.holder` taken as the 20-byte
  address its hex20 spells.
- `foundingDigest(C)` for a charter `C` accepted from a byte string `b` =
  `keccak256(typeHash(Founding) ‖ word(C.chain) ‖ charterHash(b) ‖
  word(C.seats) ‖ word(C.window) ‖ word(C.offset) ‖ keccak256(m_0 ‖ … ‖
  m_39) ‖ keccak256(hashStruct(h_0) ‖ … ‖ hashStruct(h_(n−1))))`, the
  four members taken as the integers their `int` values are, the forty
  mask words `m_0` through `m_39`
  each written as the 32 bytes its hex32 spells and concatenated in
  index order, the `n` holder elements' hashes concatenated in array
  order, and `charterHash(b)` written as its 32 bytes.

Nobody signs the founding digest and it has no domain: it is the salt
under which the company's contract is deployed, so that the address
proves the charter it was founded under.

**[D] 6.2 The address.** `company(C, L)` over a charter `C` and a logic
address `L` = `create2(DEPLOYER, foundingDigest(C),
keccak256(initcode(L)))`: the address at which the standard's `found`
accepts this charter and no other, since `found` recomputes the salt from
the values it is handed and its own chain id and refuses an address that
does not match. `walletOf(a, W)` over a company address `a` and a wallet
logic address `W` = `create2(a, word(0), keccak256(initcode(W)))`, and
`ledgerOf(a, G)` over a company address `a` and a ledger logic address `G` =
`create2(a, word(1), keccak256(initcode(G)))`: the addresses of the
company's two organs, which the company's contract creates at founding by
CREATE2 from its own address, the wallet under the salt `word(0)` and the
ledger under the salt `word(1)`. `address(C, L, W, G)` yields the triple
`(company(C, L), walletOf(company(C, L), W), ledgerOf(company(C, L), G))`
with `proxyCodeHash(L)`, `proxyCodeHash(W)`, and `proxyCodeHash(G)`, the
three code hashes a reader compares against the code at those addresses.
This law fixes no logic address and reads no code: `L`, `W`, and `G` are
arguments, the standard's identity document names their values, and whether
code stands at the addresses is the chain's answer (§8).

**6.3 Meaning.** A founder's client computes the company's address from the
charter and the standard's logic before anything is deployed; whoever
deploys the proxy at that address and calls `found` with the charter's
values founds the same company, and a call with other values at that address
fails the self-proof. The two organs are the only contracts the company's
own code creates, both at founding. The wallet's address and the ledger's
follow from the company's, so a client that reads `wallet()` or `ledger()`
may check each answer against this arithmetic and the code hash.

---

## 7. Tokens and vocabularies

**Canonical tokens** (closed; by §2.5): `E_UTF8`, `E_JSON`, `E_NUMBER`,
`E_DEPTH`, `E_DUP_KEY`, `E_KEY_CHARSET`, `E_VALUE_CHARSET`,
`E_NOT_CANONICAL`.

**Document tokens** (closed; one per rejection, by the orders of §3.3
and §3.4): the canonical tokens; `E_CHARTER`, `E_CHARTER_MISSING`,
`E_CHARTER_CLOSED`, `E_CHARTER_V`, `E_CHARTER_CHAIN`, `E_CHARTER_SEATS`,
`E_CHARTER_WINDOW`, `E_CHARTER_OFFSET`, `E_CHARTER_MASK`,
`E_CHARTER_MASK_TAIL`, `E_CHARTER_MASK_EMPTY`, `E_CHARTER_HOLDERS`,
`E_CHARTER_SUM`, `E_CHARTER_PREDECESSOR`, `E_CHARTER_STATEMENT`; with an
index: `E_MASK_WORD`, `E_CHARTER_DUP_HOLDER`, `E_HOLDER`,
`E_HOLDER_MISSING`, `E_HOLDER_CLOSED`, `E_HOLDER_ADDRESS`,
`E_HOLDER_SEATS`.

**Walk tokens** (closed; by §5.4): `E_WALK_WINDOW`.

Every rejection carries exactly one token from these closed sets,
decided by the orders of §2.5, §3.3, §3.4, and §5.4; a verifier that
rejects for the wrong reason is distinguishable from one that rejects
correctly.

**Literals this law fixes**: inside a document, the version literal
`chelek.charter/1`, which §3.3 matches, the key suffix `_md` of §2.3, the
member keys of §3.2 and §3.4, the prefix `0x` and the lengths 42 and 66 of
§1's hex forms, the charset bounds U+0020 and U+007E of §1 and §2.3, and the
lower bound 1 of `seats` and `window`; outside one, the bounds 2^53 − 1 of
§2.2 and 128 of §2.5, the forty words and the tail at bit 96 of §3.2 and
§4.2, the offset's bound 10079, the constants 10080, 4320, 256, and 60 of §4
and §5, the two type strings of §6.1, the two organ salts `word(0)` and
`word(1)` of §6.2, and the deployer address and the two EIP-1167 byte
strings of §1.

---

## 8. Outside the grammar

- **Chains, clocks, registries.** This law reads none of them. Whether a
  charter was ever founded, at which address, and whether the code there is
  the standard: the chain, read by the tooling at the moment of use through
  the standard's `charterHash()` and the code hash at the address. Whether
  `L`, `W`, and `G` name the standard's logics: the standard's identity
  document, and the client that compares.
- **The current values.** The seat count after minting, the registry after
  transfers, the window and the hours after a structural act, and the
  calendar bound the contract serves under them: the contract's views
  (`seatCount()`, `holds(address)`, `seatsOf(address)`, `holders()`,
  `window()`, `schedule()` (which returns the hours and the watched count,
  not the triple), `calendarBound()`, whose shapes the standard's own
  document fixes), never the charter, which states the founding values alone
  (§3.5); the current window and hours are a schedule of §4, the standard's
  `found` and `setSchedule` admitting no other triple.
- **Lineage.** Whether `predecessor` names a vessel whose succession pointer
  names this company: the predecessor's `successor()`, read on the chain,
  equal to this company's address. Which vessel now carries a lineage: a
  reader follows the pointers, successor by successor, from the address it
  holds to the first vessel that answers `successor()` with the zero
  address, where the pointers reach one. `predecessor` and every pointer
  each name an address on the charter's own chain, and a succession from one
  chain to another is outside this law. A vessel whose pointer is aimed
  posts and performs no further proposal, by the standard's own rule, and
  what arrives there afterwards is its holders' to claim.
- **Copies on other chains.** A company may stand on several chains, one
  copy on each, each copy founded by a charter of its own that names its own
  chain and seats the holders as they then stand, each under the key that
  then acts for it where the company already stands. A copy is a company of
  this law in full, at the address its own charter determines, which differs
  from chain to chain since the founding digest of §6.1 reads the charter's
  `chain`. Which companies on other chains are copies of this one: the
  standard's copies book, in which each copy records the others by a
  structural act, read on every chain concerned, a record only one side has
  made being a claim and nothing more. A charter names one chain, and no
  predicate here reads another.
- **Who acts for a holder.** A `holder` of §3.4 is an address. Which key
  acts for that address at each call: the succession book the standard reads
  on its chain, as it answers at that call, whose current key for the
  address is the one the standard's entries admit, as the standard's own
  document says entry by entry. The charter states the founding registry
  (§3.5) and says nothing of keys.
- **Holidays, seasonal shifts, and the lead.** A day the mask marks is
  a day the table watches; the offset is fixed, and a daylight shift
  moves the watched block by an hour; the lead a client adds for the
  transactions that carry an answer up through nested tables is the
  client's constant. None of these is in the mask or in any predicate.
- **The venue's comparison.** Whether a venue's window exceeds the
  calendar bound, and what a venue does where it does not: the venue's
  contract where it takes the number, and its client otherwise.
- **The founders' words.** What `statement_md` promises: the founders,
  and whoever reads it before buying a seat.
- **The chain's rules.** The address law of §6.2 names a company on a chain
  on which `DEPLOYER` stands and CREATE2 derives addresses as EIP-1014 fixes
  them, and on such a chain alone.
- **The chain's id.** The `chain` of §3.2 spells the ids from 0 through 2^53
  − 1; a chain with a greater id lies beyond every charter.
- **The chain's clock.** The standard takes the posting second of §5 from
  its chain's block timestamp at the posting, and holds the deadline
  against the block timestamp at an objection, at a finalization and at an
  execution, and the expiry against it at the last two. Where one block
  producer alone orders and stamps a chain's transactions, a holder's
  objection can wait as long as that chain's forced inclusion takes, and
  one that lands at or after the deadline second is refused; a table there
  that minds sets its window above that delay.
- **The founding transaction.** Whether one transaction can found a
  charter's registry, however many holders it names: the chain's gas bound,
  and the client that estimates before it sends. A charter stays a charter
  whatever its founding costs.
- **Size.** A verifier may refuse a byte string above a bound it
  publishes; such a refusal is not a rejection and carries no token.

---

## 9. Relation to the standard

A charter's `charterHash` is the `bytes32 charterHash` the standard's
`found` pins, and its members are that function's other arguments; the
founding digest of §6.1 is the CREATE2 salt the standard's address
self-proof recomputes with the standard's own chain id; the standard keeps a
schedule of §4 at every moment, the founding schedule until a structural act
replaces it with another, refuses any triple that is no schedule, walks §5
over its current schedule at every posting, and serves `calendarBound()` as
§5.5 defines it over that schedule and its window, the arithmetic of §4
and §5 standing in a calculator apart from the company's own code, which
the company asks over its own schedule: on a chain where no one has yet
deployed the calculator no company is founded. A standard whose
schedules differ from §4, whose walk or calendar bound differs from §5, or
whose founding digest or addresses differ from §6, on some input, is a
standard this law does not describe; the discrepancy is a defect in one
artifact or the other, settled by amending whichever is wrong, and until
then the core of §10.5 decides what this law says, and where §10.5 names
none, this text does.

---

## 10. Freeze and evolution

**10.1** The reference implementation freezes when independently written
implementations, produced from this text, its harness contract, and a
generated corpus with its README alone, agree with it on every input of that
corpus (every token of §2.5 over the inputs the corpus carries, an accepted
input being its own canonical bytes, every document token with its index,
every accepted charter's `charterHash`, `watched`, `salt`, and calendar
bound, every walk's deadline and expiry, `E_WALK_WINDOW` on both sides of
the charter's `window`, every bound over a window handed in, and every
address triple with its three code hashes; a schedule reaching the corpus as
a charter's founding schedule), with every closed boundary of this text
witnessed on both sides by at least one corpus input under every seed the
corpus is generated with, the boundary list being a precondition on the
corpus and never a property claimed of it afterwards; the corpus carries the
list beside itself. No token of this law carries another token. A closed
boundary of this text is a boundary the corpus can witness on the surface
the parenthesis above lists; the form halves of the arguments of the walk,
the bound, and the address, where the harness makes a malformed argument
misuse, are witnessed once and state no boundary in this sense. The freeze
further requires one independently written implementation to agree with the
reference implementation on each of three surfaces, over at least one
hundred thousand fuzzed samples of each: §2.5, a sample being a fuzzed byte
string; the walk and the calendar bound, §5.2 through §5.5, a sample being a
schedule of random mask, offset, and window with a random posting second and
a random window handed in, answered with the walk and the bound over the
window handed in, every such sample answered alike by a third implementation
that applies §5.4, counts the attention seconds of §5.1 with no step longer
than a minute, and takes the bound of §5.5 over every one of the 10080
minute starts; and the mask words, a sample being a random array of words,
answered by the mask clauses of §3.3 and the count of §4.3; each with no
crash, no hang, no nondeterminism, and no false acceptance. §10.5 records
beside the digest it names the sample count and the result of each surface,
and the ranges the schedule's window and the window handed in of the second
surface were each drawn from.

**10.2** Once §10.5 names a release digest, agreement with the frozen
core on the corpus is the test anyone can run in seconds, and it is
evidence of conformance and never its definition: conformance is
agreement on every input, and an input outside the corpus on which a
verifier differs from the core is a non-conformance the corpus did not
catch and a reason to grow it.

**10.3** `chelek.charter/2` is a new version literal; a charter accepted
under `chelek.charter/1` is accepted under it forever, and a later law reads
it by this one. A standard whose schedules differ from §4, whose walk or
calendar bound differs from §5, or whose founding digest or addresses differ
from §6, is a standard this law does not describe; a charter's own `v` names
the version of this law its tooling reads.

**10.4** This law names its own core and embeds no other: the canonical
form of §2 is this law's own predicate, stated in full, and an
implementation that reuses code written for another law's canonical
form is measured against this text and this text alone.

**10.5 The core's identity.** Naming a release digest here is the freeze,
and it is the only act that performs it. The release digest of the reference
implementation in `chelek-conformance/charter-py/` (`chc.py`, `chclaw.py`,
`chccanon.py`, `chchash.py`; the language's standard library and nothing
else), as `criterion-digest-charter.sh` computes it, is

`0x580a17df6bec22f6b5bd09119e00778cb67c3a53551f77feae2994da18c234e8`

named on 2026-11-29. An implementation in Rust agreed with the reference
implementation on 100,000 fuzzed samples of each surface of §10.1, with no
crash, no hang, no nondeterminism, and no false acceptance: §2.5; the walk
and the calendar bound, the window handed in drawn from 1 through the lesser
of 30,000 seconds and twice the schedule's attention seconds in a week, the
schedule's `window` from 1 through five seconds above the window handed in,
and every sample answered alike by the third implementation; and the mask
words. Implementations in Node and in Python agreed with it on at least
100,000 samples of each surface with the same result, the third
implementation answering every walk and bound its count finishes. The review
record beside this text (docs/chelek-charter-v1-review.md) carries their
ranges and counts, how the core converged, and the digests this one
supersedes.
