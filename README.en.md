# Chelek

[中文](README.md) | English

**The Cooperation and Property Rights Protocol**

Chelek is an on-chain protocol of cooperation and property rights: how several people pay in together, decide together and each own what comes of it is written in contracts. Its basic form is the company, and a company is a contract with no owner.

**Seats and revenue.** Seats record each shareholder's share. Revenue is split among the shareholders by the seats of the moment it is booked, and the company may retain a part of it. Seats can be transferred, and bought and sold through the company's own book.

**Capital.** The capital in the company wallet is paid in by the shareholders. Any one of them can sweep it back at any time, split among all shareholders by the seats of that moment.

**Decisions.** A company has no private key: everything done in its name is written as a proposal and put to the shareholders. An ordinary proposal passes when its veto period ends with no veto. A proposal that changes the company's structure also needs seats holding more than half to agree.

**Several chains.** A company can stand on several chains at once, with a complete copy on each.

This repository is the home of the protocol's specifications, its standard contracts and its desktop client. The client drafts proposals for shareholders and managers, checks every item, reads the chain, says plainly where each contract stands now, and sends the user's own transactions. It has no server and holds no one's money.

## Status

The client is in development and has no release yet. The standard contracts are deployed on no chain yet.

This repository holds three things. [`chelek.md`](chelek.md) says why the protocol is built the way it is. `base/` holds the specifications, reference implementations, conformance corpora and standard contracts. `crates/` holds the source of the desktop client, which is in development and has no window yet. `chelek.md` is background reading; behaviour is decided by the specifications and contracts in `base/`.

## What is in `base/`

| Path | Content |
|---|---|
| `base/docs/chelek-charter-v1.md` | The charter specification `chelek.charter/1`: the roster, the seats and the attention schedule a company is founded with; the company's address follows from its charter |
| `base/docs/chelek-proposal-v1.md` | The proposal specification `chelek.proposal/1`: the form of a proposal file, its file hash and its on-chain digest, and which proposals need more than half of the seats |
| `base/docs/chelek-standard-v1.md` | The standard document: how the company contract behaves on chain, from founding, proposals and the registry to the wallet, the ledger and succession |
| `base/docs/chelek-book-v1.md` | The book document: how seats are traded for money, through bids, sales, subscriptions, receipts and minting |
| `base/chelek-conformance/` | The reference implementation (Python) of each of the two specifications, the harness contracts, the conformance corpora (537 charter cases, 740 proposal cases) and the comparison tools. An implementation conforms when it answers byte for byte as these do |
| `base/chelek/standard/` | The Solidity sources of the standard contracts and their Foundry tests (1,379): the company, the company wallet, the ledger, the book, the clock and the copies registry. The contracts' identity values are in `CODEHASH.md` |
| `base/chelek/standard/lib/forge-std/` | The Foundry test library (third party, under its own licence) |
| `base/docs/eravon-standard-v1.md`, `base/eravon-standard/src/interfaces.sol` | Eravon's standard document and contract interfaces, read when the client is built; from [Eravon](https://github.com/kaptonia/eravon) `v0.1.5.1`, byte for byte |
| `base/galeed-core/contracts/` | The source of Galeed's succession book and the contracts' identity values, read when the client is built; from [Galeed](https://github.com/kaptonia/galeed) `v0.1.4`, byte for byte |

To understand the protocol, read [`chelek.md`](chelek.md). To implement it, start from [`base/chelek-conformance/README.md`](base/chelek-conformance/README.md) and [`base/docs/chelek-standard-v1.md`](base/docs/chelek-standard-v1.md).

## The family

Chelek belongs to one family with [Eravon](https://github.com/kaptonia/eravon), [Miknah](https://github.com/kaptonia/miknah), [Galeed](https://github.com/kaptonia/galeed) and [Zikaron](https://github.com/kaptonia/zikaron). A company can be a party to an Eravon order or a Miknah contract, and can act as a guild of judges on Galeed. Key rotation and contract upgrades go through Galeed's succession book. The chain-reading layer comes from Zikaron. Each of them keeps its specifications in its own repository.

## License

The specification texts, standard contracts, conformance corpora and reference implementations under `base/`, wherever the copyright in them belongs to Kaptonia, are dedicated to the public domain: the copyright holder, Kaptonia, waives all copyright and related rights in them under CC0 1.0, see [`LICENSE-CC0`](LICENSE-CC0). The waiver applies whatever licence line a file there carries. Third-party material there is not covered and keeps its own licence: `base/chelek/standard/lib/forge-std` (the Foundry test library). Code and documents outside `base/` are under the MIT licence, see [`LICENSE`](LICENSE).
