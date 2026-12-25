# Chelek

中文 | [English](README.en.md)

**The Cooperation and Property Rights Protocol**

Chelek 是一套链上的合作与产权协议：几个人怎样共同出资、共同决定、各自占有所得，都由合约写定。它的基本形式是公司，一家公司就是一份没有主人的合约。

**席位与收入。** 席位记着每位股东占几份。收入入账时按当时的席位分给股东，公司可以留成一部分。席位可以转让，也可以经公司自己的交易簿买卖。

**资本。** 公司钱包里的资本由股东注入。任何一位股东随时都能把它扫回，按当时的席位分给全体股东。

**决定。** 公司没有私钥，以公司名义做的每一件事都写成提案，由股东表决。普通提案在否决期内无人否决即通过，改动公司结构的提案另要过半席位赞成。

**多条链。** 一家公司可以同时设在几条链上，每条链上各有完整的一份。

这个仓库是协议的规范、标准合约与桌面客户端的所在。客户端替股东与经理人起草提案、逐项核对、读链、把合约此刻的状态说清楚，并发出本人的交易。它没有服务器，也不保管任何人的钱。

## 现在的状态

客户端还在开发，没有发布过版本；标准合约还没有部署到任何一条链上。

这个仓库有三样：[`chelek.md`](chelek.md)（英文）讲这套协议为什么这样设计；`base/` 是规范文本、参考实现、一致性语料与标准合约；`crates/` 是桌面客户端的源码，还在开发，没有窗口。`chelek.md` 是说明性的读物，行为以 `base/` 里的规范与合约为准。

## `base/` 里有什么

| 路径 | 内容 |
|---|---|
| `base/docs/chelek-charter-v1.md` | 章程规范 `chelek.charter/1`：一家公司创立时定下的名册、席位与值守时间表，公司地址由章程推出 |
| `base/docs/chelek-proposal-v1.md` | 提案规范 `chelek.proposal/1`：提案文件的形、它的文件哈希与链上摘要，以及哪些提案要过半席位赞成 |
| `base/docs/chelek-standard-v1.md` | 标准文档：公司合约在链上的行为，从创立、提案、名册到公司钱包、分红账本与继任 |
| `base/docs/chelek-book-v1.md` | 交易簿文档：席位怎样换成钱，买方挂单、卖出、认购、签收与增发 |
| `base/chelek-conformance/` | 章程与提案两部规范各自的参考实现（Python）、量具约定与一致性语料（章程 537 例、提案 740 例），以及比对工具。任何实现都以与它逐字节同答为准 |
| `base/chelek/standard/` | 标准合约的 Solidity 源码与 Foundry 测试（1,379 项）：公司、公司钱包、分红账本、交易簿、时间计算、多链登记六份。合约身份值见 `CODEHASH.md` |
| `base/chelek/standard/lib/forge-std/` | Foundry 测试库（第三方，保留其原有许可） |
| `base/docs/eravon-standard-v1.md`、`base/eravon-standard/src/interfaces.sol` | Eravon 的标准文档与合约接口，构建客户端时要读，取自 [Eravon](https://github.com/kaptonia/eravon) `v0.1.5.1`，逐字节相同 |
| `base/galeed-core/contracts/` | Galeed 的继任簿合约源与合约身份值，构建客户端时要读，取自 [Galeed](https://github.com/kaptonia/galeed) `v0.1.4`，逐字节相同 |

想先了解协议，读 [`chelek.md`](chelek.md)；要照着实现，从 [`base/chelek-conformance/README.md`](base/chelek-conformance/README.md) 与 [`base/docs/chelek-standard-v1.md`](base/docs/chelek-standard-v1.md) 读起。

## 同一家族

Chelek 与 [Eravon](https://github.com/kaptonia/eravon)、[Miknah](https://github.com/kaptonia/miknah)、[Galeed](https://github.com/kaptonia/galeed)、[Zikaron](https://github.com/kaptonia/zikaron) 出自同一家族。公司可以作 Eravon 订单与 Miknah 合同的一方，可以作 Galeed 的判官行会；换钥与合约升级经 Galeed 的继任簿；读链的一层取自 Zikaron。这几家的规范各在自己的仓库里。

## 许可

`base/` 下的规范文本、标准合约、一致性语料与参考实现，凡版权属 Kaptonia 的，由版权人 Kaptonia 以 CC0 1.0 放弃全部著作权及相关权利，归入公有领域，见 [`LICENSE-CC0`](LICENSE-CC0)；各档内若另有许可标注，此项放弃仍然适用。其中的第三方材料不在此列，保留其原有许可：`base/chelek/standard/lib/forge-std`（Foundry 测试库）。`base/` 之外的代码与文档以 MIT 许可，见 [`LICENSE`](LICENSE)。
