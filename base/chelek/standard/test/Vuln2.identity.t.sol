// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekLedger} from "../src/ChelekLedger.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// Answers any founding salt it was made with.
contract SaltLiar {
    bytes32 internal s;

    constructor(bytes32 s_) {
        s = s_;
    }

    function foundingSalt() external view returns (bytes32) {
        return s;
    }
}

/// Answers a founding salt that depends on the moment: the zero salt in an
/// even second, the company's salt in an odd one, a third in a block of its own.
contract SaltFlipper {
    bytes32 internal a;
    bytes32 internal b;

    constructor(bytes32 a_, bytes32 b_) {
        a = a_;
        b = b_;
    }

    function foundingSalt() external view returns (bytes32) {
        if (block.number % 3 == 2) return b;
        return block.timestamp % 2 == 1 ? a : bytes32(0);
    }
}

/// Answers more than one word.
contract SaltWide {
    bytes32 internal s;

    constructor(bytes32 s_) {
        s = s_;
    }

    fallback() external {
        bytes32 v = s;
        assembly {
            mstore(0, v)
            mstore(32, v)
            return(0, 64)
        }
    }
}

/// The company proxy's runtime whose creation code writes a founding salt
/// (and, here, nothing else) before it returns the runtime.
contract SaltedTwin {
    constructor(address logic, bytes32 salt) {
        assembly {
            sstore(4, salt)
        }
        bytes memory rt = abi.encodePacked(hex"363d3d373d3d3d363d73", logic, hex"5af43d82803e903d91602b57fd5bf3");
        assembly {
            return(add(rt, 32), mload(rt))
        }
    }
}

/// A contract that makes a wallet proxy at the address derived from its own
/// under the zero salt, binds it to itself, and bids at a book.
contract OwnWallet {
    function make(address walletLogic) external returns (address w) {
        bytes memory init = abi.encodePacked(
            hex"3d602d80600a3d3981f3363d3d373d3d3d363d73", walletLogic, hex"5af43d82803e903d91602b57fd5bf3"
        );
        assembly {
            w := create2(0, add(init, 0x20), mload(init), 0)
        }
        require(w != address(0), "create2");
        ChelekWallet(w).init();
    }

    function admit(Chelek c) external {
        c.bindWallet(address(this), address(0));
        c.acceptFunding(address(this));
    }

    function allow(address w, address token, address spender, uint256 amount) external {
        ChelekWallet(w).allow(token, spender, amount);
    }

    function bid(ChelekBook b, address token, uint256 price, uint256 seats, address payer) external returns (uint256) {
        return b.bid(token, price, seats, payer, block.timestamp + 400 days, Chelek(b.company()).proposalCount());
    }

    function callAny(address to, bytes calldata data) external returns (bytes memory) {
        (bool ok, bytes memory ret) = to.call(data);
        if (!ok) {
            assembly {
                revert(add(ret, 32), mload(ret))
            }
        }
        return ret;
    }
}

/// VULN round 2, the identity class: every false company and every false
/// wallet the seat could build, against `open`'s and `_checkPayer`'s
/// derivations, and the bytecode the derivations stand on.
contract Vuln2Identity is VulnBase {
    bytes internal constant PROXY_PREFIX = hex"3d602d80600a3d3981f3363d3d373d3d3d363d73";
    bytes internal constant PROXY_SUFFIX = hex"5af43d82803e903d91602b57fd5bf3";

    function setUp() public {
        setUpVuln();
    }

    function _notCompany(address a) internal {
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(a);
        assertEq(bookLogic.bookOf(a).code.length, 0, "a book stands for a non-company");
    }

    function _walletInitHash() internal view returns (bytes32) {
        return keccak256(abi.encodePacked(PROXY_PREFIX, address(walletLogic), PROXY_SUFFIX));
    }

    /// Any salt a contract chooses to report, from any way of standing
    /// anywhere: plain CREATE, CREATE2 through the public deployer under
    /// the company's own salt, CREATE2 through a factory of its own.
    function test_v2id_aSelfReportedSalt_neverMatchesItsOwnAddress() public {
        bytes32[5] memory salts =
            [co.foundingSalt(), P.foundingSalt(), bytes32(uint256(1)), bytes32(type(uint256).max), keccak256("x")];
        for (uint256 i = 0; i < salts.length; i++) {
            _notCompany(address(new SaltLiar(salts[i])));
            address viaDeployer = deployThrough(salts[i], abi.encodePacked(type(SaltLiar).creationCode, abi.encode(salts[i])));
            assertTrue(viaDeployer != address(co) && viaDeployer != address(P));
            _notCompany(viaDeployer);
            address viaOwn = address(new SaltLiar{salt: salts[i]}(salts[i]));
            _notCompany(viaOwn);
        }
        // the company's answer is answered by the company alone
        assertEq(bookLogic.open(address(co)), address(book));
    }

    /// The public deployer's address is a function of the initcode: the
    /// company's salt under any other initcode lands elsewhere, and the
    /// company's own address takes no second deployment.
    function test_v2id_theDerivedAddress_takesNoOtherCode() public {
        bytes32 s = co.foundingSalt();
        bytes memory liar = abi.encodePacked(type(SaltLiar).creationCode, abi.encode(s));
        bytes memory twin = abi.encodePacked(type(SaltedTwin).creationCode, abi.encode(address(logic), s));
        address a1 = deployThrough(s, liar);
        address a2 = deployThrough(s, twin);
        assertTrue(a1 != address(co) && a2 != address(co));
        // the twin runs the company's code and reports the company's salt from storage its creation wrote
        assertEq(a2.codehash, address(co).codehash);
        assertEq(Chelek(a2).foundingSalt(), s);
        _notCompany(a2);
        // the proxy's own initcode under the same salt: the address is taken
        bytes memory code = address(co).code;
        (bool ok,) = DEPLOYER.call(abi.encodePacked(s, proxyInitcode(address(logic))));
        assertFalse(ok, "a second deployment landed");
        assertEq(address(co).code, code);
        assertEq(co.foundingSalt(), s);
    }

    /// A copy of the public deployer at another address: the same initcode
    /// under the same founding salt is a different address, `found` refuses
    /// it there with the charter's own values, and no salt written into its
    /// storage makes it a company.
    function test_v2id_anotherDeployer_sameInitcodeSameSalt() public {
        address d2 = address(0xD2D2D2);
        vm.etch(d2, DEPLOYER_CODE);
        CharterValues memory c = allWeekCharter(keccak256("a third company"));
        bytes32 s = foundingSalt(c);
        (bool ok, bytes memory ret) = d2.call(abi.encodePacked(s, proxyInitcode(address(logic))));
        assertTrue(ok);
        address elsewhere = address(bytes20(ret));
        assertTrue(elsewhere != companyAddress(c));
        assertEq(elsewhere.codehash, address(co).codehash);
        vm.expectRevert(Chelek.WrongAddress.selector);
        Chelek(elsewhere).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        _notCompany(elsewhere);
        vm.store(elsewhere, bytes32(uint256(4)), s);
        assertEq(Chelek(elsewhere).foundingSalt(), s);
        _notCompany(elsewhere);
        // the one at the derived address founds and opens
        Chelek real = foundCompany(c);
        assertEq(real.foundingSalt(), s);
        assertTrue(bookLogic.open(address(real)).code.length != 0);
    }

    /// A proxy of a proxy: an EIP-1167 proxy aimed at a founded company runs
    /// the company's logic over its own storage and answers the zero salt;
    /// one aimed at a liar answers the liar's salt, which derives no address of its.
    function test_v2id_aProxyOfAProxy() public {
        address pp = address(_create(proxyInitcode(address(co))));
        assertEq(Chelek(pp).foundingSalt(), bytes32(0));
        _notCompany(pp);
        address pp2 = deployThrough(co.foundingSalt(), proxyInitcode(address(co)));
        assertEq(Chelek(pp2).foundingSalt(), bytes32(0));
        _notCompany(pp2);
        SaltLiar liar = new SaltLiar(co.foundingSalt());
        address pl = address(_create(proxyInitcode(address(liar))));
        assertEq(SaltLiar(pl).foundingSalt(), bytes32(0)); // the liar's storage is not the proxy's
        _notCompany(pl);
        vm.store(pl, bytes32(0), co.foundingSalt());
        assertEq(SaltLiar(pl).foundingSalt(), co.foundingSalt());
        _notCompany(pl);
        // a proxy of the book's company never founds: the address is not the charter's
        CharterValues memory c = allWeekCharter(keccak256("the book's company"));
        vm.expectRevert(Chelek.WrongAddress.selector);
        Chelek(pp).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
    }

    /// An answer that moves with the moment, and the founded company's own
    /// answer, which nothing a holder, a manager, a majority or a stranger
    /// does moves.
    function test_v2id_aSaltThatMoves_andOneThatCannot() public {
        SaltFlipper f = new SaltFlipper(co.foundingSalt(), keccak256("b"));
        for (uint256 i = 0; i < 6; i++) {
            vm.warp(vm.getBlockTimestamp() + 1);
            vm.roll(vm.getBlockNumber() + 1);
            _notCompany(address(f));
        }
        _notCompany(address(new SaltWide(co.foundingSalt())));
        bytes32 s = co.foundingSalt();
        // a transfer, an operator's move, a mint, a schedule change, a successor
        vm.prank(A);
        co.transferSeats(B, 1);
        vm.prank(B);
        co.approveSeats(address(book), 1);
        uint256 bidId = placeBid(X, 3, 1);
        sellInto(B, 1, 0, one(bidId));
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(Y, Y, 2, 0);
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(tok), 0, issue, 0);
        _all(id);
        co.executeProposal(id);
        id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(new SaltLiar(s))))));
        _all(id);
        co.executeProposal(id);
        assertEq(co.foundingSalt(), s);
        // the successor reports the predecessor's salt and is no company; the book stays the predecessor's
        _notCompany(co.successor());
        assertEq(bookLogic.open(address(co)), address(book));
        assertEq(book.company(), address(co));
    }

    function _all(uint256 id) internal {
        address[] memory hs = co.holders();
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            co.affirm(id);
        }
    }

    /// The proxy never founded and the zero-salt proxy: no salt, no book;
    /// the zero-salt proxy is never founded under the default charter, and
    /// even a nonzero salt in its storage derives no address of its.
    function test_v2id_theUnfoundedAndTheZeroSalt() public {
        CharterValues memory c = allWeekCharter(keccak256("not yet"));
        address a = deployThrough(foundingSalt(c), proxyInitcode(address(logic)));
        _notCompany(a);
        Chelek(a).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        assertTrue(bookLogic.open(a).code.length != 0);
        address z = deployThrough(bytes32(0), proxyInitcode(address(logic)));
        _notCompany(z);
        vm.expectRevert(Chelek.WrongAddress.selector);
        Chelek(z).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        vm.store(z, bytes32(uint256(4)), keccak256("z"));
        _notCompany(z);
    }

    /// Every other kind of address: the logics, the organs, the book and its
    /// logic, the deployer, the token, an account, zero and the precompiles.
    function test_v2id_everyOtherAddress() public {
        address[11] memory xs = [
            address(logic),
            address(walletLogic),
            address(ledgerLogic),
            address(bookLogic),
            address(book),
            co.wallet(),
            co.ledger(),
            DEPLOYER,
            address(tok),
            X,
            address(0)
        ];
        for (uint256 i = 0; i < xs.length; i++) {
            _notCompany(xs[i]);
        }
        for (uint160 p = 1; p <= 10; p++) {
            _notCompany(address(p));
        }
    }

    /// The four logics carry no SELFDESTRUCT, DELEGATECALL, CALLCODE or
    /// CREATE; the company makes its two organs and the book its proxies
    /// by CREATE2 alone; each proxy's one DELEGATECALL is to its logic. So
    /// the code at a derived address is the code its initcode returned,
    /// for good, under Cancun's SELFDESTRUCT as under any.
    function test_v2id_theBytecodeTheDerivationsStandOn() public view {
        _ops(address(logic).code, 0, 2);
        _ops(address(walletLogic).code, 0, 0);
        _ops(address(ledgerLogic).code, 0, 0);
        _ops(address(bookLogic).code, 0, 1);
        address[5] memory proxies = [address(co), co.wallet(), co.ledger(), address(book), address(P)];
        address[5] memory impls =
            [address(logic), address(walletLogic), address(ledgerLogic), address(bookLogic), address(logic)];
        for (uint256 i = 0; i < 5; i++) {
            bytes memory rt = proxies[i].code;
            assertEq(rt.length, 45);
            assertEq(keccak256(rt), keccak256(abi.encodePacked(hex"363d3d373d3d3d363d73", impls[i], PROXY_SUFFIX)));
            _ops(rt, 1, 0);
        }
    }

    function _ops(bytes memory code, uint256 delegates, uint256 create2s) internal pure {
        uint256 sd;
        uint256 dc;
        uint256 cc;
        uint256 cr;
        uint256 c2;
        for (uint256 i = 0; i < code.length; i++) {
            uint8 op = uint8(code[i]);
            if (op == 0xff) sd++;
            else if (op == 0xf4) dc++;
            else if (op == 0xf2) cc++;
            else if (op == 0xf0) cr++;
            else if (op == 0xf5) c2++;
            else if (op >= 0x60 && op <= 0x7f) i += op - 0x5f;
        }
        assertEq(sd, 0, "SELFDESTRUCT");
        assertEq(cc, 0, "CALLCODE");
        assertEq(cr, 0, "CREATE");
        assertEq(dc, delegates, "DELEGATECALL");
        assertEq(c2, create2s, "CREATE2");
    }

    /// A contract that puts a wallet proxy of its own at the address derived
    /// from its own reaches that wallet's allowance and nothing else: not an
    /// account's that approved the book without limit, not a company
    /// wallet's standing allowance.
    function test_v2id_aWalletOfItsOwn_reachesItsOwnAlone() public {
        OwnWallet m = new OwnWallet();
        address w = m.make(address(walletLogic));
        assertEq(w, create2Address(address(m), bytes32(0), _walletInitHash()));
        assertEq(w.codehash, co.wallet().codehash);
        m.admit(co);
        // victims: X approved the book without limit; P's wallet holds a standing allowance
        assertEq(tok.allowance(X, address(book)), type(uint256).max);
        passAtP(oneCall(address(pw), abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 1e20))));
        uint256 xBal = tok.balanceOf(X);
        uint256 pwBal = tok.balanceOf(address(pw));
        address[4] memory victims = [X, address(pw), co.wallet(), address(P)];
        for (uint256 i = 0; i < victims.length; i++) {
            vm.expectRevert(ChelekBook.BadPayer.selector);
            m.bid(book, address(tok), 1, 1, victims[i]);
        }
        // its own wallet: empty and unapproved, nothing moves; funded and approved by its company, it pays
        vm.expectRevert(ChelekBook.PullFailed.selector);
        m.bid(book, address(tok), 1, 1, w);
        tok.mint(w, 100);
        m.allow(w, address(tok), address(book), 100);
        uint256 id = m.bid(book, address(tok), 10, 10, w);
        (address bidder, address payer,,,,,) = book.bidOf(id);
        assertEq(bidder, address(m));
        assertEq(payer, w);
        assertEq(tok.balanceOf(w), 0);
        assertEq(tok.balanceOf(X), xBal);
        assertEq(tok.balanceOf(address(pw)), pwBal);
    }

    /// A company's wallet is the standard's wallet proxy at the address
    /// derived from the company's, bound to the company in `found`; its
    /// exits answer the company alone, and its binding takes no second word.
    function test_v2id_theCompanyWallet_answersItsCompanyAlone() public {
        address w = co.wallet();
        assertEq(w, create2Address(address(co), bytes32(0), _walletInitHash()));
        assertEq(ChelekWallet(w).company(), address(co));
        vm.expectRevert(ChelekWallet.Bound.selector);
        ChelekWallet(w).init();
        address[6] memory callers = [A, X, address(book), address(bookLogic), address(P), co.ledger()];
        for (uint256 i = 0; i < callers.length; i++) {
            vm.startPrank(callers[i]);
            vm.expectRevert(ChelekWallet.NotCompany.selector);
            ChelekWallet(w).allow(address(tok), callers[i], 1);
            vm.expectRevert(ChelekWallet.NotCompany.selector);
            ChelekWallet(w).pay(address(tok), callers[i], 1);
            vm.expectRevert(ChelekWallet.NotCompany.selector);
            ChelekWallet(w).pull(address(tok), X, 1);
            vm.expectRevert(ChelekWallet.NotCompany.selector);
            ChelekWallet(w).fund(address(co));
            vm.stopPrank();
        }
        assertEq(tok.allowance(w, A), 0);
    }

    function _create(bytes memory init) internal returns (address a) {
        assembly {
            a := create(0, add(init, 0x20), mload(init))
        }
        require(a != address(0), "create");
    }
}
