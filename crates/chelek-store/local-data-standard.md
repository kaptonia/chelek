# Local data standard (CHELEK)

The family's standard for files an app seals on its own machine, as CHELEK does it: the family's envelope byte for byte,
with CHELEK's own magic and literals. This text says only what CHELEK's code does today; the code is
`crates/chelek-seal/src/envelope.rs` (the envelope, one implementation for the desktop and the command line),
`crates/chelek-seal/src/keybox.rs` (the keys) and `crates/chelek-vault/src/local.rs` (which files, where); the test
vectors are `crates/chelek-seal/tests/local_standard.rs`.

## 1 · A file's identity is its owner and its place

- **Owner.** A machine-directory file is the machine's (`machine`); a home file is its home's (`home:<number>`, 32
  lowercase hex digits drawn when the home is made and kept in the home's sealed label); the label itself is
  `home-label`, opened before the home's number is known.
- **Place.** The file's kind and its logical name inside its home or the machine directory (`settings.json`,
  `identity.json`, `companies/<id>/record.json`, …). Never its path or its name on disk: names on disk are keyed tokens,
  so moving the data folder, renaming everything under a new master key or restoring onto another machine leaves every
  identity as it was.
- **The digest.** 16 bytes: 8 from the owner (`SHA-256("chelek-local/owner" ‖ 0 ‖ owner)[..8]`), 8 from the place, keyed
  (`HMAC-SHA256(K, "chelek-local/place" ‖ 0 ‖ logical name)[..8]`, `K = HKDF-SHA256(D, info "chelek-local/place-key")`).
  A logical name can carry a public id (a company's, a proposal's); keyed, the heads on a locked disk cannot be matched
  against them.

## 2 · The envelope

| bytes | what |
|---|---|
| 15 | magic `chelek-local/2\n` (each product its own, in its family literal register) |
| 1 | algorithm: `2` = XChaCha20-Poly1305 with the place half keyed (a later algorithm takes another number and keeps the magic) |
| 1 + n | kind tag length, kind tag (ASCII, `chelek/local/<kind>`) |
| 2 | the kind's format version, big-endian (every kind is at 1) |
| 16 | identity digest (§1) |
| 24 | nonce, fresh for every seal |
| rest | ciphertext and 16-byte tag, under the local data key D = `HKDF-SHA256(M, info "chelek/local/v1")`, M the key vault's master key |

- The additional data is the whole head, nonce included: any byte of the head changed, or the file put in another place
  or home, does not open.
- The plaintext carries the owner and the logical name again: `u16 length ‖ owner text ‖ u16 length ‖ logical name ‖ the
  file's own bytes` (lengths big-endian). Once opened they are checked against what was asked for.
- D exists only while the key vault is open: locked, every read and write of a sealed file is refused (`LOCKED`).

## 3 · Reading

- One envelope, read as it is. A file that does not read is refused with one member (`LOCAL_SEAL`). Its evidence's first
  word names one of six reasons, a closed table:

| reason | when |
|---|---|
| `not-sealed` | not this envelope: no magic (a plain file, another product's), the first envelope an earlier version wrote (magic `chelek-local/1\n`), or the unkeyed algorithm 1 |
| `truncated` | the magic is there but the head, or the ciphertext's tag, is cut short |
| `other-kind` | sealed as another kind, or a kind tag this version does not know |
| `newer-version` | a format version or an algorithm past this version's |
| `swapped` | another file: the owner or place is not the one asked for |
| `unopenable` | another key, or a byte altered |

## 4 · Writing

- Only this envelope is written. There is no migration step: nothing is sealed again in bulk, and a file in any earlier
  shape (the first envelope, algorithm 1, a key vault or identity register of an earlier shape) is refused whole by name,
  never read as this one, and left on disk as it was.
- A file that is there but does not read is never written over: the write is refused by name and the file left as it was;
  only "not there" counts as not there.
- Writing lands through the one atomic write (a temporary name beside the target, owner-only, synced, renamed, the
  directory synced).
- Plaintext opened from an envelope is wiped once copied out.
- Left plain, and never read through the envelope: what is read before the key vault opens (the machine directory's
  pointer, the key vault `keys-<account>.json`, sealed inside by its own scheme, and its lock, the plain machine settings
  `machine.json` holding only appearance and language, the machine mark, a data root's lock file `.lock` and writer mark
  `.writer-mark`), and exports meant for other people (record bundles, key files, backups). Every other file is an
  envelope; the rest of the machine settings is the sealed `machine-<account>.ck-sealed`.

## 5 · Known limits

- An older copy of the same file put back in its place is not told.
- Two whole homes swapped, labels included, are not told by the envelope (opening a home checks its label's owner
  against the opening identity).
- There is no way back: a file this version writes does not read in a version before it (refused by name there, the file
  untouched).

## 6 · Test vectors

Local data key D: bytes `00 01 … 1f`. Nonce: bytes `40 41 … 57`. Home number: `0123456789abcdef0123456789abcdef`. Each
vector gives the owner, kind, logical name, plaintext, the identity digest and the whole envelope in hex;
`crates/chelek-seal/tests/local_standard.rs` holds them and checks them byte for byte, with two more tests for §3's
reasons.

### `global-settings`

- owner: `machine`
- kind: `chelek/local/global-settings`
- logical name: `settings.json`
- plaintext: `{"language":"zh"}`
- digest: `2def62199efcdb54c0bbad94f99a1406`
- envelope:

```
6368656c656b2d6c6f63616c2f320a021c6368656c656b2f6c6f63616c2f676c6f62616c2d73657474696e677300012def62199efcdb54c0bbad94f99a1406404142434445464748494a4b4c4d4e4f5051525354555657d43e6811b3881078eaf48acdcae811fbfcdddeea792a3cf411139124676356f1719c205477e8ec3282ee00c197e71d09decc1d4f2d44e32167
```

### `identity-settings`

- owner: `home:0123456789abcdef0123456789abcdef`
- kind: `chelek/local/identity-settings`
- logical name: `identity.json`
- plaintext: `{"entries":[]}`
- digest: `df5eed13093181b50b13ccd0111e7a74`
- envelope:

```
6368656c656b2d6c6f63616c2f320a021e6368656c656b2f6c6f63616c2f6964656e746974792d73657474696e67730001df5eed13093181b50b13ccd0111e7a74404142434445464748494a4b4c4d4e4f5051525354555657d41c6d1fbd854326bec6b48a9aaa52aaabdbcfa7773c35aa5b03ce713c3214a82f98600d31f7e210f2db902964aeb385e245179b00ebcfbed3927c867ad73f766070a50f3fc3ca993633af0f8c8effb7fe8f600a
```

### `company`

- owner: `home:0123456789abcdef0123456789abcdef`
- kind: `chelek/local/company`
- logical name: `companies/c1/record.json`
- plaintext: `{"id":"c1"}`
- digest: `df5eed13093181b5f50cd56ed03a684d`
- envelope:

```
6368656c656b2d6c6f63616c2f320a02146368656c656b2f6c6f63616c2f636f6d70616e790001df5eed13093181b5f50cd56ed03a684d404142434445464748494a4b4c4d4e4f5051525354555657d41c6d1fbd854326bec6b48a9aaa52aaabdbcfa7773c35aa5b03ce713c3214a82f98600d31f7e210e7d19b217abbb498fe18528b5eaac6f9d5937a903dd83f3b3450da1b70917feae63292820e4e1cd11c541c529064fe1c5d35fc32
```
