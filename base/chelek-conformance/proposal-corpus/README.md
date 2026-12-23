# proposal corpus

The generated corpus of `chelek.proposal/1` (docs/chelek-proposal-v1.md),
built by `gen.py --seed N` from the law and HARNESS-PROPOSAL.md, with the
shared helpers in `../gencommon.py`. Seed 1 is committed;
`../compare.py proposal` runs a candidate named by `CHP_CANDIDATE` and
the criterion `../proposal-py/chp.py` over `manifest.json` and prints
every divergence and every disagreement with the manifest.

- `docs/`: proposals and near-proposals for `check`.

`manifest.json` is the corpus. Its `cases` list every case as `{cmd, args,
path, note, predicted, slug}`, or as `{argv, path, note, predicted, slug}`
where `argv` is the whole argument vector after the executable name (an
empty `argv` runs `chp` alone); paths are relative to this directory; a case
whose `predicted` is `null` is harness misuse and the expected answer is
exit code 2 with no output; the `slug` names the case once, here and in the
boundary list. Beside the cases the manifest carries `seed`, `law`,
`harness`, `generator`, `counts` (the cases by command), `vocabularies` (the
closed vocabularies of the law and of the harness's answers: every token,
every accepted answer, each of the four readings on each side and each
combination of the four a proposal can take, and misuse), `coverage` (how
many cases witness each label), `unwitnessed` (the labels no case of this
seed witnesses, an empty list), `boundaries` (the boundary list of the law's
§8.1, each row `[name, one side, the other side]`, a side a list of `[slug,
spec]`: the case and what the criterion answers on it, `ok`, `ok:` with the
members its answer carries, a token with its index as `E_X@k`, or `exit2`),
and `unobservable` (the boundaries whose two sides give one answer on every
input, each with the reason). `compare.py` holds `counts` to the cases,
`vocabularies` to its own list of the closed vocabularies, and `coverage`,
`unwitnessed` and every case the boundary list names to what the criterion
answers at the seed it is run on; it tests `unobservable` for its shape, and
the whole corpus, manifest and files, byte for byte against what `gen.py`
builds at the manifest's `seed`.

The seed draws content, and never the list of the hand-written cases:
the addresses and digests of every case, and the whole of the `seeded_*`
cases (proposals whose calls, calldata, documents, token, share, issue, window, tags, and note are drawn). The uppercase cases are spelled from fixed lettered
values, so no answer depends on the draw. `../seedtree.py N <dir>`
builds the corpora of seed N in a directory of its own. The
prediction is the generator's own reading, written by hand from the
text, and never authoritative: where two implementations agree with each
other and disagree with it, the prediction is wrong.

## Closed boundaries (law §8.1's precondition)

### §2 canonical form (`check`)

| boundary | fails | passes |
|---|---|---|
| §2.5 tests 1 through 6 and canonical before the root | `canon_utf8`, `canon_json`, `canon_number`, `canon_depth`, `canon_dup_key`, `canon_key_charset`, `canon_value_charset`, `canon_value_charset_name`, `canon_pretty`, `canon_unsorted`, `canon_root_pretty` | every accepted case |
| §2.2 the integer bound, both sides | `canon_number_2p53` | `ok_chain_big` |
| §2.5 depth 128 passing and 129 failing | `canon_depth` | `canon_depth_128` (past test 2, then `E_PROPOSAL`) |
| §2.1 and §2.5 the rules stated by example: `+`, `.`, `0x10`, `-Infinity`, `NaN`, an exponent, a lone and a paired surrogate escape, a byte order mark, a raw control byte inside a prose string | `canon_plus`, `canon_dot`, `canon_0x`, `canon_neg_infinity`, `canon_nan`, `canon_exponent`, `canon_surrogate_lone`, `canon_surrogate_pair`, `canon_bom`, `canon_raw_tab_in_prose` | |
| §2.5 the earliest triggering byte between `E_DEPTH` and `E_NUMBER` | `canon_depth_before_number`, `canon_number_before_depth` | |
| §2.5 order, every adjacent pair of tests 1 through 6; test 2 decided whole before test 3; position never selecting among tests 3 through 6 | `canon_order_utf8_before_json`, `canon_order_json_before_dup`, `canon_order_json_before_dup_closed`, `canon_order_dup_before_key`, `canon_order_dup_after_bad_key`, `canon_order_key_before_value`, `canon_order_key_after_bad_value`, `canon_order_value_after_bad_order` (position never selects between tests 5 and 6), `canon_order_value_before_canonical` | |
| §2.3 the charset edges: the empty key, U+001F and U+007F in a key and in a value, an escaped control outside prose | `canon_key_empty`, `canon_key_1f`, `canon_key_del`, `canon_value_1f`, `canon_value_del`, `canon_value_escaped_lf` | `ok_tags_spaces` (U+0020 and U+007E in a skeleton value), `charset_pass_key_space_tilde` (in a key, then beyond the list) |
| §2.3 the suffix decided after escape decoding | | `value_charset_escaped_suffix` (an escaped `_md` opens a subtree and its control passes the charset; the escape then fails canonical form) |
| §2.4 the lowercase escape | `canon_escape_upper_hex` | `ok_unicode_note` (U+001F emitted as `\u001f`) |
| §2.3 the prose subtree, witnessed with a non-ASCII value | `canon_value_charset` (a tag), `canon_value_charset_name` (a document name), `value_charset_note_without_suffix`, `value_charset_md_mid_key` (no suffix, no subtree), `value_charset_suffix_md_only`, `value_charset_suffix_upper` (`md` and `_MD` open none), `closed_md_bare` (a bare `_md` opens one and is then beyond the list), `call_closed` (a `note_md` inside an element opens one and is then beyond the list), `note_array` (an array under `note_md` is prose inside and no string) | `ok_unicode_note` |

### §3 the proposal (`check`)

| boundary | fails | passes |
|---|---|---|
| root an object | `root_array`, `root_int` | |
| required, then closed; `_md` bare; `note` without the suffix | `missing_note`, `missing_calls`, `missing_and_extra`, `closed`, `closed_md_bare`, `closed_note_without_suffix`, `closed_before_v`, `empty_object` | `ok_spend` (the six required alone), `ok_all_members` (all ten) |
| `v`, `chain`, `window` | `v_2`, `v_null`, `chain_string`, `chain_bool`, `window_zero`, `window_null`, `window_string` | `ok_chain_big`, `ok_chain_zero` (the int's passing edge at 0), `ok_window`, `ok_window_one`, `ok_window_max` (2^53 − 1) |
| `calls` an array; each call's table with its index; the hex20 edges of `to` (zero, short, long, uppercase digits, uppercase prefix, no prefix); the hexbytes edges of `data` (odd, uppercase digits, uppercase prefix, no prefix) | `calls_object`, `calls_string`, `call_string`, `call_missing`, `call_missing_and_closed`, `call_closed`, `call_to_zero`, `call_to_null` (null is present, never missing), `call_data_null`, `call_to_short`, `call_to_long`, `call_to_odd_short`, `call_to_odd_long` (39 and 41 digits: a reader that drops a trailing nibble is caught), `call_to_upper`, `call_to_prefix_upper`, `call_to_no_prefix`, `call_value_leading_zero`, `call_value_int`, `call_value_over`, `call_value_empty`, `call_value_plus`, `call_value_minus_zero`, `call_value_space` (dec256 admits no sign, no blank and no empty string: a numeric parser that does is caught), `call_value_hex`, `call_data_odd`, `call_data_upper`, `call_data_prefix_upper`, `call_data_no_prefix`, `call_data_empty_string`, `call_data_int`, `call_second_faulting`, `call_first_of_two` | `ok_spend`, `ok_empty_data`, `ok_value`, `ok_many_calls`, `ok_contribution` (no calls) |
| `documents` an array; each document's table with its index; the hex32 edges of `sha256` (zero, short, long, uppercase digits, uppercase prefix, no prefix); the `symbol` edges of `kind` and a `name` with a space; the repeat | `documents_object`, `documents_null`, `document_string`, `document_missing`, `document_missing_and_closed`, `document_closed`, `document_sha_zero`, `document_sha_null`, `document_sha_short`, `document_sha_odd_short`, `document_sha_odd_long`, `document_sha_long`, `document_sha_upper`, `document_sha_prefix_upper`, `document_sha_no_prefix`, `document_kind_empty`, `document_kind_space`, `document_kind_int`, `document_name_empty`, `document_name_int`, `document_second_faulting`, `document_first_of_two`, `document_dup`, `document_dup_first_of_two` | `ok_documents`, `ok_kind_symbol_edges`, `ok_kind_one_char_low`, `ok_kind_one_char_high` (a symbol of one character: non-empty is the whole length rule), `ok_no_documents_no_tags` |
| `token`, `share`, the pairing | `token_zero`, `token_short`, `token_long`, `token_odd_short`, `token_odd_long`, `token_upper`, `token_prefix_upper`, `token_no_prefix`, `token_null`, `share_leading_zero`, `share_plus`, `share_minus_zero`, `share_space`, `share_empty`, `share_int`, `share_over`, `contribution_token_alone`, `contribution_share_alone` | `ok_contribution`, `ok_share_one`, `ok_share_max` |
| `issue` non-empty; `token` present; each issue's table with its index; the repeat | `issue_empty`, `issue_object`, `issue_null`, `issue_without_token`, `issue_element_string`, `issue_missing`, `issue_missing_and_closed`, `issue_closed`, `issue_holder_zero`, `issue_holder_null`, `issue_holder_int`, `issue_holder_short`, `issue_holder_odd_short`, `issue_holder_odd_long`, `issue_holder_prefix_upper`, `issue_holder_upper`, `issue_holder_long`, `issue_holder_no_prefix`, `issue_payer_zero`, `issue_payer_short`, `issue_payer_upper`, `issue_payer_prefix_upper`, `issue_payer_long`, `issue_payer_odd_short`, `issue_payer_odd_long`, `issue_payer_no_prefix`, `issue_seats_zero`, `issue_seats_string`, `issue_amount_leading_zero`, `issue_amount_plus`, `issue_amount_minus_zero`, `issue_amount_space`, `issue_amount_empty`, `issue_amount_int`, `issue_amount_over`, `issue_second_faulting`, `issue_first_of_two`, `issue_dup`, `issue_dup_first_of_two` | `ok_issue`, `ok_issue_two`, `ok_issue_seats_max` (2^53 − 1 seats), `issue_same_payer_two_holders` |
| `share` zero only beside an issue; the empty rule | `share_zero_no_issue`, `share_zero_with_calls`, `empty` | `ok_issue_share_zero`, `ok_contribution` (no calls, a token), `ok_contribution_with_calls` (a contribution its calls spend), `ok_consent_call` (a venue's consent registered by call, with the originals among the documents) |
| `tags`, `note_md` | `tags_object`, `tags_string`, `tag_empty`, `tag_int`, `tag_null`, `tag_first_of_two`, `note_int`, `note_null`, `note_array` | `ok_tags_spaces`, `ok_empty_note` |
| the order of decision, stated per test over the six tests of §2.5 and every test of §3.3 and §3.4 in one sequence: for every test T the corpus carries a document whose first fault in that sequence is the nearest earlier test T' that a document can fail beside T with every member T and T' read well formed, and another whose first fault is T itself beside the nearest later such test, so that no test moved earlier or later, whether or not it runs only on well-formed members, survives (`order_canonical_before_missing`: canonical form whole before any member is read; the witnesses across the exclusive element blocks and against guarded moves: `order_calls_before_documents`, `order_documents_before_token`, `order_tags_before_note`, `order_document_element_before_token`, `order_call_element_before_dup_document`, `order_contribution_before_issue_token`, `order_issue_token_before_dup_issue`; `order_window_before_call_element`, `order_call_element_before_document_element`, `order_issue_token_before_empty`, `order_issue_before_empty`, `order_contribution_before_share_zero`, `order_empty_before_tag_element`, `order_issue_element_before_tags`) | `missing_and_extra`, `closed_before_v`, `order_v_before_chain`, `order_chain_before_window`, `order_window_before_calls`, `order_calls_before_element`, `order_call_element_before_documents`, `order_documents_before_element`, `order_document_element_before_dup`, `order_dup_before_token`, `order_token_before_share`, `order_share_before_contribution`, `order_contribution_before_issue`, `order_issue_before_issue_token`, `order_issue_token_before_element`, `order_issue_element_before_dup`, `order_empty_before_tags`, `order_dup_issue_before_tags`, `order_share_zero_before_tags`, `order_issue_token_before_tags`, `order_issue_before_tags`, `order_tag_before_note`; the exclusive pairs are witnessed one side at a time (`dup_issue_share_zero`: a zero share beside an issue fails nothing; `order_contribution_before_share_zero`: a present share means a present token once the pairing has passed, so the empty rule cannot fail beside the share rule and a zero share without a token fails the pairing; `order_calls_before_element`, `order_documents_before_element`, `order_tags_before_tag`: an object in place of the array reaches no element); each element table's rows `call_missing_and_closed`, `call_order_closed_before_to`, `call_order_to_before_value`, `call_order_value_before_data`, `document_missing_and_closed`, `document_order_closed_before_sha`, `document_order_sha_before_kind`, `document_order_kind_before_name`, `issue_missing_and_closed`, `issue_order_closed_before_holder`, `issue_order_holder_before_payer`, `issue_order_payer_before_seats`, `issue_order_seats_before_amount`; the first of two faulting elements and of two repeats in every array | |

### The member tables, one row at a time (`check`)

One case a row of every member table for each way a row is failed
whatever the member, written by the generator's `gen_tables` from the
table itself, so that a row added to a table brings its cases with it.

| boundary | fails | passes |
|---|---|---|
| §3.3, §3.4 each required member absent alone, every other member well formed (an absent `data` is no empty calldata) | `row_absent_v`, `row_absent_chain`, `row_absent_calls`, `row_absent_documents`, `row_absent_tags`, `row_absent_note_md`, `row_absent_call_*`, `row_absent_document_*`, `row_absent_issue_*` | `ok_spend` |
| §1 a member present as null is a member present and fails its own row (`token`, `share` and `issue` each beside the other members of a contribution) | `row_null_*`, one for each of the ten members and each member of a call, a document and an issue | `ok_all_members` |
| §1 the int form refuses a boolean, in every int row | `row_bool_chain`, `row_bool_window`, `row_bool_issue_seats` | `ok_window_one` |
| §1 the digit alphabet of hex20, hex32 and hexbytes, at the right length under the right prefix: a `g`, an underscore, two spaces where a byte's digits stand | `row_hex_call_to_*`, `row_hex_token_*`, `row_hex_issue_holder_*`, `row_hex_issue_payer_*`, `row_hex_document_sha256_*`, `row_hex_call_data_*` | `ok_issue` |
| §1 dec256: digits and nothing beside them (an underscore between digits, a space after them, a radix prefix) in `value`, `share` and `amount` | `row_dec_*_underscore`, `row_dec_*_trailing_space`, `row_dec_*_binary_prefix` | `ok_value` |
| §1 dec256: a digit string of any length is answered, 78 digits holding 2^256 − 1 (79 digits, and 4301, past the 4300 at which a common integer conversion refuses to convert: a reader that converts before it measures is caught) | `row_dec_*_one_digit_over`, `row_dec_*_4301_digits` | `ok_value`, `ok_share_max`, `reading_priced_amount_max` |
| §3.3 the first element an earlier one answers, the key alone repeating | `document_dup_abba`, `issue_dup_abba` (a, b, b, a: index 2), `document_dup`, `issue_dup` | `ok_documents`, `ok_issue_two` |
| §3.2, §3.4 what no rule makes distinct: a tag, a document's name, a call, a holder and its payer | `document_dup` | `ok_tag_twice`, `ok_documents_one_name`, `ok_call_twice`, `ok_issue_holder_is_payer` |

### §4 the digest and the readings (`check`)

Every accepted case's `proposalHash` and `digest`. `structural` true by
`issue` and by each of the thirteen selectors (each to one random address,
`affirm` beside a non-structural call to a second target, `allow` on the
wallet, `bindWallet` and `approveSeats` at an upper table, a selector in the
last of three calls), by a data of exactly four bytes, by the whole hash of
a string, and under a nonzero `value` (`structural_*`); false, for each of
the thirteen strings, under its first three bytes alone, its first three
bytes and a fourth byte off, its selector at offset 1 and at offset 4, and
its hash without the first four bytes (`miss_short_*`, `miss_prefix3_*`,
`miss_offset1_*`, `miss_offset4_*`, `miss_hash_tail_*`); false under the
operator's move `transferSeatsFrom` and its hold (`holdSeats`,
`releaseSeats`, `heldSeats`), the allowance's view, and every entry of the
book (`open`, `bookOf`, `bid`, `sell`, `requestCancel`, `withdraw(uint256)`,
`declare` of six arguments, `bidIssue`, `close`, `endorse`, `settle`,
`void`, `refund`, `bidAcross`, `sellAcross`, `freeze`, `release`, `thaw`,
`subscribe`, `collect`, `unlock`, `declareAcross`, `bidIssueAcross`, `note`,
`mint`), under the neighbours of the four strings of the two books (the
succession book's `current`, `root`, `pending` and `entered`, the copies
book's `copyOf` and `chainsOf`, `record` with its arguments exchanged, `strike` with one
argument over), under every other entry of the standard and its organs, and the views
`standing`, `bookOf`, `seatAllowance`, `heldSeats`, `copyOf`, `chainsOf` and
`note` (`dismiss`, `acceptFunding`, the wallet's `pay`, `found`,
`propose`, `object`, `objectUpstream`, `executeProposal`, `finalize`,
`consentIssue`, `rescue`, `book`, `withdraw`, `withdrawFor`, `withdrawUpTo`,
`pull`, `fund`, `sweep`, `init()`, `init(address)`), and under a string one
byte off or one argument over (`affirm(uint8)`, a two-argument
`setSuccessor`) (`not_structural_*`). `contribution` under a nonzero `share`
(one, 2^256 − 1, and one bit set in each byte of its 32 and the top bit:
2^8, 2^16 and so on to 2^248, and 2^255), under a zero `share` beside an
`issue`, and with no `token`; `priced` under one nonzero `amount`, under the first and under the
last of three, under 2^256 − 1, under one bit set in each byte of its 32 and
the top bit, under two amounts that sum to 2^256, under an `issue` of zero
amounts alone (one element and three), and with no `issue`; `gated` under a nonzero `amount`
whose payer is its holder (one element, the first and the last of three
each naming one address twice, an amount of one bit in each byte of its 32,
the lowest bit among them (an amount of one), and of the top bit, and two amounts that sum to 2^256, so that a reader that tests a
`dec256` for zero by some of its bytes or limbs alone, whatever their
width from eight bits up, or that sums the amounts in 256 bits, is caught), under a zero `amount` whose payer is another address (one element,
the first and the last of three, the last naming an earlier element's
holder, and two elements each paying for the other), under an `issue` each of whose elements pays
nothing and names one address twice (one element and three), and with no
`issue`; the four readings together in each of the eight combinations a
proposal can take, the shape of a minting at one price to several bidders
through one payer and the shape of a minting on several chains among them
(`reading_*`). The generator refuses to write a case it predicts priced and
not gated, or gated and not structural. A zero `share` without an `issue`
stays refused (`share_zero_no_issue`).

### The canonical family and the seeded cases

`cf_*`: the cases `../gencommon.py`'s `canon_family` writes for both
corpora, §2 being stated in full by each law; a byte string that passes §2.5
answers `E_PROPOSAL` where its root is no object and `E_PROPOSAL_MISSING`
where it is one. The family tries the UTF-8 ranges of §1 and the surrogate
and control ranges of §2.3 at their edges: the shortest forms of two, three,
and four bytes, the surrogate range from U+D800 through U+DFFF with U+D7FF
and U+E000 beside it, as UTF-8 and as `\u` escapes, the control bytes
through 0x1F, and U+10FFFF with the value above it; the edges of the
skeleton charset, U+0020 and U+007E, are tried by cases outside this family.
A digit run of 4301 digits stands at a value position, a byte order mark
after a value and inside an object, and the characters a common encoder
escapes (`<`, `>`, `&`, `'`, U+2028, U+2029) raw inside a prose string.
`canon_depth_refused_bracket`, `canon_zero_minus`, and
`canon_array_space_minus` are three rules §2 states by consequence.
`seeded_NN`: twenty-eight proposals drawn whole from the seed, the first
twelve covering every shape (a spend, a contribution, a contribution beside
a minting, a minting under a zero share) three times.

### HARNESS-PROPOSAL

No command, an unknown command, an argument beyond the list spelled
like an option (`misuse_harness_*`), an argument short, an argument
beyond the list, an unreadable path (`check_02` to `check_04`), a
directory as the path (`misuse_check_directory`); every token taken
literally, a document at the corpus root named `-dash.json` checked by
its name (`dash_path_is_a_path`).
