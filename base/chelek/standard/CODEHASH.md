# The standard's identity

Computed by `identity.sh` from the compiled creation code under the pinned
settings of `foundry.toml` (solc 0.8.28, evm_version cancun, optimizer 200,
via_ir, no metadata). The four logics are deployed by whoever first uses
them, through the public deployer
`0x4e59b44847b379578588920cA78FbF26c0B4956C` under the salts
`keccak256("chelek/1")`, `keccak256("chelek/1/wallet")`,
`keccak256("chelek/1/ledger")` and `keccak256("chelek/1/book")`, and land at
`logic`, `walletLogic`, `ledgerLogic` and `bookLogic` on every chain the
deployer exists on. Two contracts stand without a proxy, deployed the same
way: the calculator `ChelekClock` under `keccak256("chelek/1/clock")` at
`clock`, and the copies book `ChelekCopies` under
`keccak256("chelek/1/copies")` at `copies`; `clockCodeHash` and
`copiesCodeHash` are the keccak256 of their own runtime code. A company is
founded only on a chain where the calculator stands, and the address at
which a company asks it is an immutable the company logic's constructor
computes from the calculator's creation code, so it is `clock` and can be
nothing else. A company is a proxy whose code hash is `proxyCodeHash`,
founded at the address its charter determines (`chelek.charter/1` §6); its
wallet and its ledger are proxies whose code hashes are `walletCodeHash` and
`ledgerCodeHash`, at the CREATE2 addresses the company derives from its own
under the salts `word(0)` and `word(1)` (`chelek.charter/1` §6.2). A
company's book is a proxy whose code hash is `bookCodeHash`, at
`create2(bookLogic, pad32(company), keccak256(initcode(bookLogic)))`,
`pad32(company)` being the company's address left-padded with zeros to 32
bytes and `initcode` the 55 bytes of `chelek.charter/1` §1; the book's logic
creates it there at anyone's `open(company)`.

The values do not depend on the chain: the deployer, the salts and the
initcode are the same everywhere, so the one table serves any chain the
deployer exists on, a test chain included. The hashes are a client's check
of what code runs at an address it has derived, and a client's identity for
a company, an organ or a book is the derived address: a code hash says
nothing of who wrote the storage beneath the code. No contract of the
standard reads a code hash. The book's logic carries `logic` and
`walletLogic` as the constants `COMPANY_LOGIC` and `WALLET_LOGIC`, opens a
book for the address the public deployer derives from the nonzero founding
salt that address reports, and takes as a caller's wallet the address
derived from the caller's own. The company and the book each carry, as a
constant in their bytes, the address of the family's succession book,
`0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c`, whose `current(address)` the
company and the book read, and whose `root(address)` the company reads for a
manager's record. `identity.sh` refuses a tree in which either constant in
`ChelekBook.sol` is not the address it computes, in which `Chelek.sol` and
`ChelekBook.sol` name different succession books, or in which this table is
not, row for row, the eighteen rows it prints. A company of any generation
holds seats at, funds, and vetoes through a company of any other; a book
serves the companies of the generation it was compiled beside, and a company
whose wallet runs another wallet logic cannot name that wallet as its payer
there.

| key | value |
|---|---|
| `logicInitcodeHash` | `0x78591522423e51f1169f3a3e80046d4508243ee93b5decd0a1271114f92b2369` |
| `logic` | `0xfd7a30a6E27B91e3d40e1D8Bb720a84E1Ddd1F76` |
| `proxyCodeHash` | `0xe9f2d21cd3792d7d3b9ab101e17b6781cbfc32a24eb6cc3cebb66b88ea81cba3` |
| `walletInitcodeHash` | `0x979992a581c60bb97d73a1cc92855a52dcd9b25d346b7b18d0c879a916cc5f4c` |
| `walletLogic` | `0x292B0e78b1cdB4De8255B8697b3F707729e84eEB` |
| `walletCodeHash` | `0x19d6fcdf625bd9d350cffb4f4f50bdb3381e4c37556329f6d68cbfaf4731456b` |
| `ledgerInitcodeHash` | `0xeb92bc01cd70853c34c0874ceece8bebc107f0b8776c5112ca924a4df95eb39b` |
| `ledgerLogic` | `0x5b372B04f569A3af547adcBdFE1c75A42947Ed70` |
| `ledgerCodeHash` | `0xe8ff54c9cffe556a2afce65330a0a612fbd004018259a9f5f9cb5a349186d4a1` |
| `bookInitcodeHash` | `0x13ee7d754f9adc8692f8364ca1930336659228876b7ffbfc21243dce6738bf5c` |
| `bookLogic` | `0x064C4590e6cdc524BaCBeE0F3d4349B502C31C56` |
| `bookCodeHash` | `0x828676d1136da042d8aea93c6ef902add4797727e7ade07427758fbaac80f39b` |
| `clockInitcodeHash` | `0xa584b1a59a377feb0e0424c24e94ece5cc9190baf924ec044a8a4dab575c1876` |
| `clock` | `0x20C7c508d0ea69bF009983B5197b58aBFabe34c3` |
| `clockCodeHash` | `0x20e28e84c224b3503db48e9e00173c677781a43c022e40d8908e415d2cc79ae0` |
| `copiesInitcodeHash` | `0xf19f50af460ebf106bb6dc9ea6dd37be42989524328369d3a72b713cfd586dd7` |
| `copies` | `0x7a6d7d7404ff3b9A0B87A152abd1fA9567DeB000` |
| `copiesCodeHash` | `0xd36ff6cd4a17cdf313a4a71631c1731bf5948a6ce1ed2f2b7a51e8d80e50ad82` |

Runtime sizes under the pinned compile: company 23695 bytes, wallet 2557,
ledger 879, book 14913, calculator 2236, copies book 1130; EIP-170 allows 24576.
Every measure is under forge 1.8.3.

The standard is in its development period: until a company is founded under
it for use, a change to a byte of `src/` or to a setting above replaces this
table in place, the literal `chelek/1` and the six salts staying, and the
table it replaces is kept in the audit record
(docs/chelek-standard-v1-audit.md). From the first company founded for use,
a change is a new standard with a new table beside this one.
