# charter corpus

The generated corpus of `chelek.charter/1` (docs/chelek-charter-v1.md),
built by `gen.py --seed N` from the law and HARNESS-CHARTER.md, with the
shared helpers in `../gencommon.py`. Seed 1 is committed;
`../compare.py charter` runs a candidate named by `CHC_CANDIDATE` and the
criterion `../charter-py/chc.py` over `manifest.json` and prints every
divergence and every disagreement with the generator's prediction.

- `docs/`: charters and near-charters for `check`, and the charters the
  `walk`, `bound`, and `address` cases read.

`manifest.json` is the corpus. Its `cases` list every case as `{cmd, args,
path, note, predicted, slug}`, or as `{argv, path, note, predicted, slug}`
where `argv` is the whole argument vector after the executable name (an
empty `argv` runs `chc` alone); paths are relative to this directory; a case
whose `predicted` is `null` is harness misuse and the expected answer is
exit code 2 with no output; the `slug` names the case once, here and in the
boundary list. Beside the cases the manifest carries `seed`, `law`,
`harness`, `generator`, `counts` (the cases by command), `vocabularies` (the
closed vocabularies of the law and of the harness's answers: every token,
every accepted answer, and misuse), `coverage` (how many cases witness each
label), `unwitnessed` (the labels no case of this seed witnesses, an empty
list), `boundaries` (the boundary list of the law's §10.1, each row `[name,
one side, the other side]`, a side a list of `[slug, spec]`: the case and
what the criterion answers on it, `ok`, `ok:` with the members its answer
carries, a token with its index as `E_X@k`, or `exit2`), and `unobservable`
(the boundaries whose two sides give one answer on every input, each with
the reason). `compare.py` holds `counts` to the cases, `vocabularies` to its
own list of the closed vocabularies, and `coverage`, `unwitnessed` and every
case the boundary list names to what the criterion answers at the seed it is
run on; it tests `unobservable` for its shape, and the whole corpus,
manifest and files, byte for byte against what `gen.py` builds at the
manifest's `seed`.

The seed draws content, and never the list of the hand-written cases:
the addresses and digests of every case, and the whole of the `seeded_*`
cases (charters whose masks, offsets, windows, registries, and statements are drawn, with drawn posting seconds, windows, and logic addresses for their walks, bounds, and addresses). The uppercase cases are spelled from fixed lettered
values, so no answer depends on the draw. `../seedtree.py N <dir>`
builds the corpora of seed N in a directory of its own. The
generator predicts every deadline and bound twice, by a walk that steps a
minute at a time with a whole-week skip and by a count over prefix sums,
neither of which is the criterion's word stepping; its predictions are
the generator's own reading, written by hand from the text, and never
authoritative: where two implementations agree with each other and
disagree with it, the prediction is wrong.

## Closed boundaries (law §10.1's precondition)

### §2 canonical form (`check`)

| boundary | fails | passes |
|---|---|---|
| §2.5 tests 1 through 6, one case per token, and canonical before the root | `canon_utf8`, `canon_json`, `canon_number`, `canon_number_negative`, `canon_number_float`, `canon_depth`, `canon_dup_key`, `canon_key_charset`, `canon_value_charset`, `canon_pretty`, `canon_trailing_newline`, `canon_unsorted`, `canon_escape`, `canon_root_pretty_array` | every accepted case |
| §2.2 the integer bound, both sides | `canon_number_2p53` | `ok_max_seats`, `ok_big_window` |
| §2.5 depth 128 passing and 129 failing | `canon_depth` | `canon_depth_128` (past test 2, then `E_CHARTER`) |
| §2.1 and §2.5 the rules stated by example: `+`, `.`, `0x10`, `-Infinity`, `NaN`, an exponent, a lone and a paired surrogate escape, a byte order mark, a raw control byte inside a prose string | `canon_plus`, `canon_dot`, `canon_0x`, `canon_neg_infinity`, `canon_nan`, `canon_exponent`, `canon_surrogate_lone`, `canon_surrogate_pair`, `canon_bom`, `canon_raw_tab_in_prose` | |
| §2.5 the earliest triggering byte between `E_DEPTH` and `E_NUMBER` | `canon_depth_before_number`, `canon_number_before_depth` | |
| §2.5 order, every adjacent pair of tests 1 through 6; test 2 decided whole before test 3; position never selecting among tests 3 through 6 | `canon_order_utf8_before_json`, `canon_order_json_before_dup`, `canon_order_json_before_dup_closed`, `canon_order_dup_before_key`, `canon_order_dup_after_bad_key`, `canon_order_key_before_value`, `canon_order_key_after_bad_value`, `canon_order_value_before_canonical`, `canon_order_value_after_bad_order` (a bad value after an order fault: position never selects between tests 5 and 6) | |
| §2.3 the charset edges: the empty key, U+001F and U+007F in a key and in a value, an escaped control outside prose | `canon_key_empty`, `canon_key_1f`, `canon_key_del`, `canon_value_1f`, `canon_value_del`, `canon_value_escaped_lf` | `charset_pass_v_space`, `charset_pass_v_tilde`, `charset_pass_key_space_tilde` (U+0020 and U+007E pass §2.5 and fail a later test, no accepted charter carrying a free skeleton string) |
| §2.3 the suffix decided after escape decoding | | `value_charset_escaped_suffix` (an escaped `_md` opens a subtree and its control passes the charset; the escape then fails canonical form) |
| §2.4 the lowercase escape | `canon_escape_upper_hex` | `ok_unicode_statement` (U+001F emitted as `\u001f`) |
| §2.3 the prose subtree, witnessed with a non-ASCII value | `value_charset_statement_without_suffix`, `value_charset_md_mid_key`, `value_charset_suffix_md_only` (a key ending in `md` without the underscore), `value_charset_suffix_upper` (`_MD`) (no suffix, no subtree), `closed_md_bare` (a bare `_md` opens one and is then beyond the list), `holder_closed` (a `note_md` inside an element opens one and is then beyond the list), `statement_object` (an object under `statement_md` is prose inside and no string) | `ok_unicode_statement` |

### §3 the charter (`check`)

| boundary | fails | passes |
|---|---|---|
| root an object | `root_array`, `root_string`, `root_null` | |
| required, then closed; a key that is exactly `_md` is prose and then beyond the list; `statement` without the suffix | `missing_statement`, `missing_v`, `missing_and_extra`, `closed`, `closed_md_bare`, `closed_statement_without_suffix`, `closed_before_v`, `empty_object` | `ok_minimal`, `ok_predecessor` (the one optional member) |
| `v`, `chain`, `seats`, `window`, `offset` | `v_2`, `v_int`, `v_case`, `chain_string`, `chain_bool`, `seats_zero`, `seats_string`, `window_zero`, `window_null`, `offset_week`, `offset_string` | `ok_other_chain`, `ok_chain_zero`, `ok_chain_max` (2^53 − 1), `ok_max_seats`, `ok_minimal` (seats 1, window 1, offset 0), `ok_offset_max`, `ok_offset_west`, `ok_big_window` |
| `mask` forty words; each word a hex32 with its index (short, long, uppercase, no prefix, a number); the tail; the empty rule | `mask_39`, `mask_41`, `mask_object`, `mask_string`, `mask_word_upper`, `mask_word_short`, `mask_word_odd_short`, `mask_word_odd_long`, `mask_word_long`, `mask_word_prefix_upper`, `mask_word_no_prefix`, `mask_word_int`, `mask_word_first_of_two`, `mask_tail_bit_96`, `mask_tail_bit_255`, `tail_only_bit`, `mask_empty` | `ok_last_minute` (bit 95 of word 39), `ok_words_full`, `ok_one_minute`, `ok_all_week` |
| `holders` non-empty; each element's table with its index; the hex20 edges (zero, short, long, uppercase digits, uppercase prefix, no prefix); the repeat; the sum | `holders_empty`, `holders_object`, `holder_string`, `holder_missing`, `holder_missing_and_closed`, `holder_closed`, `holder_zero`, `holder_null` (null is present, never missing), `holder_seats_null`, `holder_short`, `holder_long`, `holder_odd_short`, `holder_odd_long` (39 and 41 digits: a reader that drops a trailing nibble is caught), `holder_upper`, `holder_prefix_upper`, `holder_no_prefix`, `holder_seats_zero`, `holder_seats_string`, `holder_second_faulting`, `holder_first_of_two_faulting`, `holder_dup`, `holder_dup_first_of_two`, `sum_short`, `sum_over`, `sum_overflow` | `ok_office_hours`, `ok_twenty_holders`, `ok_max_seats` |
| `predecessor` (zero, null, short, long, uppercase digits, uppercase prefix, no prefix), `statement_md` | `predecessor_zero`, `predecessor_null`, `predecessor_short`, `predecessor_long`, `predecessor_odd_short`, `predecessor_odd_long`, `predecessor_upper`, `predecessor_prefix_upper`, `predecessor_no_prefix`, `statement_int`, `statement_null`, `statement_object` | `ok_predecessor`, `ok_minimal` (an empty statement) |
| the order of decision, stated per test over the six tests of §2.5 and every test of §3.3 and §3.4 in one sequence: for every test T the corpus carries a document whose first fault in that sequence is the nearest earlier test T' that a document can fail beside T with every member T and T' read well formed, and another whose first fault is T itself beside the nearest later such test, so that no test moved earlier or later, whether or not it runs only on well-formed members, survives (`order_canonical_before_missing`: canonical form whole before any member is read; `order_offset_before_word`, `order_mask_count_before_holders`, `order_holders_before_predecessor`; the witnesses across the exclusive element blocks and against guarded moves: `order_offset_before_tail`, `order_offset_before_empty`, `order_empty_before_dup_holder`, `order_holder_element_before_predecessor`; `order_empty_before_holder_element`: the empty rule before any holder element; `order_word_before_empty`: a word's form before the empty rule across the exclusive tail pair; `order_tail_before_holder_element`: the tail rule before any holder element across the exclusive holders pair) | `missing_and_extra`, `closed_before_v`, `order_v_before_chain`, `order_chain_before_seats`, `order_seats_before_window`, `order_window_before_offset`, `order_offset_before_mask`, `order_mask_count_before_word`, `order_word_before_tail` (word 5 malformed beside a set tail), `order_word_before_holders`, `order_tail_before_holders`, `order_empty_before_holders`, `order_element_before_dup`, `order_dup_before_sum`, `order_sum_before_predecessor`, `order_predecessor_before_statement`; the holder table's rows `holder_missing_and_closed`, `holder_order_closed_before_address`, `holder_order_address_before_seats`; the first of two faulting elements and of two repeats (`mask_word_first_of_two`, `holder_first_of_two_faulting`, `holder_dup_first_of_two`); the exclusive pairs, witnessed one side at a time: the tail and the empty rule (`tail_only_bit`: the empty rule counts every bit), the array form and its element table (`order_holders_before_element`: an object in place of the array reaches no element), the root and the element-object rows against their members | |

### The member tables, one row at a time (`check`)

One case a row of every member table for each way a row is failed
whatever the member, written by the generator's `gen_tables` from the
table itself, so that a row added to a table brings its cases with it.

| boundary | fails | passes |
|---|---|---|
| §3.3, §3.4 each required member absent alone, every other member well formed | `row_absent_v`, `row_absent_chain`, `row_absent_seats`, `row_absent_window`, `row_absent_offset`, `row_absent_mask`, `row_absent_holders`, `row_absent_statement_md`, `row_absent_holder_holder`, `row_absent_holder_seats` | `ok_office_hours` |
| §1 a member present as null is a member present and fails its own row | `row_null_*`, one for each of the nine members and the two of a holder element | `ok_predecessor` |
| §1 the int form refuses a boolean, in every int row | `row_bool_chain_false`, `row_bool_seats`, `row_bool_window`, `row_bool_offset`, `row_bool_holder_seats` (true where one holder of one seat would sum to it), `chain_bool` | `ok_chain_zero` |
| §1 the digit alphabet of hex20 and hex32, at the right length under the right prefix: a `g`, an underscore, two spaces where a byte's digits stand | `row_hex_holder_*`, `row_hex_predecessor_*`, `row_hex_mask_word_*` | `ok_predecessor` |
| §3.3 no holder repeated: the holder alone is the key, and the index is the first element an earlier one answers | `holder_dup_other_seats` (one holder twice under different seats, the sum standing), `holder_dup_abba` (a, b, b, a: index 2), `holder_dup`, `holder_dup_first_of_two` | `ok_twenty_holders` |
| §3.3 the sum past 2^53 − 1 and past 2^64 | `sum_overflow`, `sum_wraps_2p64` (a sum of 2^64 + 5 against `seats` 5: a sum kept in 64 bits lands on the seat count) | `ok_max_seats` |

### §4 and §5 the schedule and the walk (`walk`, `bound`)

Four hand-checked anchors on office hours at UTC+8 (`anchor_friday_midnight`,
`anchor_friday_four`, `anchor_tuesday_ten`, `anchor_saturday_last`); the
posting minute watched and unwatched with seconds in hand
(`mid_minute_watched`, `mid_minute_unwatched`, `last_second_before_close`);
the window equal to the charter's and one second longer
(`w_equal_window`, `w_longer`); a deadline landing on a minute boundary
and one second past it (`w_one_day_of_hours`, `w_eight_hours_plus_one`);
a whole week of hours, a minute past it, ten weeks, and the largest int
(`w_week_of_hours`, `w_week_plus`, `w_many_weeks`, `w_huge`); the epoch
and the largest int as posting seconds (`t_zero`, `t_max`); every minute
watched (`all_week_plain`); one watched minute at the week's start and at
its end, posted before, inside, at the last second of and after it, with
windows of one second, a minute, a minute and a second, and the largest
int (`one_minute_at_start`, `one_minute_mid`, `one_minute_last_second`,
`one_minute_after`, `one_minute_w120`, `one_minute_huge`,
`last_minute_at_start`, `last_minute_last_second`, `last_minute_wrap`,
`last_minute_w61`), the last second of a watched minute whose next
minute is unwatched being where a window equal to the seconds left ends
at the boundary; minute 10078 watched alone, whose gap start is the
top of the index range (`ok_minute_10078`); alternating minutes across a word boundary
(`alternating_start`, `alternating_odd`, `alternating_word_edge`); a
watched block that ends at the wrap (`wrap_from_monday`, `wrap_inside`);
the charter's own window of 2^53 − 1 (`big_window_default`).
`E_WALK_WINDOW` one second below the charter's window and at 0
(`walk_window_short`, `walk_window_zero`, `all_week_window_short`,
`one_minute_window_short`), the window equal to the charter's admitted,
and the document's fault before the window rule
(`walk_doc_fault_first`, `walk_doc_fault_before_window`). The bound
(`bound_08` through `bound_21`, in the generator's order): office hours
under the charter's window and under 1, 28800, 28801, the largest int
and 3600; every minute watched under the charter's window and under 7;
one minute a week under a minute and under a second; the last minute of
the week; alternating minutes; the gap across the wrap; a bound past
2^53 − 1; minute 10078 alone under a second and under a minute
(`bound_10078`, `bound_10078_w60`); the document's fault first with and
without a window (`bound_doc_fault_first`, `bound_doc_fault_before_window`).
Every minute watched (`ok_all_week`), every other minute
(`ok_alternating`), and a watched block ending at the wrap
(`ok_wrap_gap`) are the charters those walks and bounds read.

### §6 the address (`address`)

Three charters under three random logic addresses each
(`address_office`, `address_one`, `address_big`): the company, its wallet
and its ledger, with the three code hashes. One charter under three
logic addresses (`address_base`) and beside it: another ledger logic,
which moves `ledger` and `ledgerCodeHash` and nothing else
(`address_ledger_logic_changed`); the wallet logic handed in as the
ledger logic too, where one code hash appears twice and the two organ
addresses still differ, their salts differing
(`address_same_organ_logic`); the two organ logics exchanged, where
neither organ address of the base case returns, the salt belonging to
the organ and never to the argument (`address_organ_logics_exchanged`);
one address in all three places (`address_one_logic_thrice`); the zero
address in all three (`address_zero_logic`); and the document's fault
first (`address_doc_fault_first`).

### The canonical family and the seeded cases

`cf_*`: the cases `../gencommon.py`'s `canon_family` writes for both
corpora, §2 being stated in full by each law: the escapes of §2.4 and their
non-canonical spellings, the raw scalar values a prose string carries, the
grammar's refusals inside and outside a string, the numeric run of §2.1,
whitespace and member order, UTF-8, repeated keys, and depth; a byte string
that passes §2.5 answers `E_CHARTER` where its root is no object and
`E_CHARTER_MISSING` where it is one. The family tries the UTF-8 ranges of §1
and the surrogate and control ranges of §2.3 at their edges: the shortest
forms of two, three, and four bytes, the surrogate range from U+D800 through
U+DFFF with U+D7FF and U+E000 beside it, as UTF-8 and as `\u` escapes, the
control bytes through 0x1F, and U+10FFFF with the value above it; the edges
of the skeleton charset, U+0020 and U+007E, are tried by cases outside this
family. A digit run of 4301 digits stands at a value position, a byte order
mark after a value and inside an object, and the characters a common encoder
escapes (`<`, `>`, `&`, `'`, U+2028, U+2029) raw inside a prose string.
`canon_depth_refused_bracket`, `canon_zero_minus`, and
`canon_array_space_minus` are three rules §2 states by consequence: a
bracket the grammar refuses opens no container, the bytes there are the
maximal run, and a sign after a value opens no value position.
`seeded_NN_check`, `_walk_0` to `_walk_2`, `_walk_short`, `_bound`,
`_address`: ten charters drawn whole from the seed and what each command
answers over them, every drawn window being 2 or more so that each charter
has a window below its own.

### HARNESS-CHARTER

An argument short and an argument beyond the list under every command
(`check`, `walk`, `bound`, `address`, each with no argument at all), no
command, an unknown command, an argument beyond the list spelled like
an option (`misuse_harness_beyond_the_list`), `<t>` with a leading
zero, a sign, a fraction, empty, and past 2^53 − 1, `<w>` outside the
int spelling, past 2^53 − 1 under `walk` and under `bound`
(`walk_w_past_max`, `bound_w_past_max`) and at 0 under `bound`, `hex20`
uppercase and short in each of the three places, an unreadable path under every command, and
misuse before the document's fault under every command that takes an
argument (`misuse_*` and the numbered `check_25` to `check_27`,
`walk_28` to `walk_37`, `bound_39` to `bound_41`, `address_42` to
`address_46`, `address_one_address`, `address_ledger_*`, whose `predicted`
is null). Every token is taken
literally: a document at the corpus root named `-dash.json` is checked
by its name (`dash_path_is_a_path`).

| boundary | misuse | answered |
|---|---|---|
| `<t>` and `<w>`: the digits `0` through `9` and nothing beside them (a plus sign, a space before and after, an underscore, a fullwidth digit, an Arabic-Indic digit) | `misuse_t_*` under `walk`, `misuse_w_*` under `bound` | `t_max`, `bound_13` |
| `<t>` and `<w>`: a digit string of any length is answered, 16 digits holding 2^53 − 1 (17 digits, and 4301, past the 4300 at which a common integer conversion refuses to convert: a reader that converts before it measures is caught) | `long_t_*`, `long_walk_w_*`, `long_bound_w_*` | `t_max`, `w_huge` |
| `address`: the digit alphabet, the prefix and the case of each hex20 argument (an uppercase prefix, a `g`, an underscore, mixed case) in each of the three places | `misuse_address_logic_*`, `misuse_address_wallet_*`, `misuse_address_ledger_*`, `address_wallet_upper` | `address_base` |
| a directory is no readable path | `misuse_check_directory` | `dash_path_is_a_path` |
