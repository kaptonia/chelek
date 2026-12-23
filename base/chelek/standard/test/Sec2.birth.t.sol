// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekLedger} from "../src/ChelekLedger.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// The book's internals, exposed: the two initcode hashes, the CREATE2
/// derivation, the company test and the payer test, compiled exactly as
/// the book compiles them.
contract SecBookProbe is ChelekBook {
    function companyInitcodeHash() external view returns (bytes32) {
        return COMPANY_INITCODE_HASH;
    }

    function walletInitcodeHash() external view returns (bytes32) {
        return WALLET_INITCODE_HASH;
    }

    function create2Of(address f, bytes32 s, bytes32 h) external pure returns (address) {
        return _create2(f, s, h);
    }

    function isCompany(address a) external view returns (bool) {
        return _isCompany(a);
    }

    function checkPayer(address payer) external view {
        _checkPayer(payer);
    }
}

/// Whatever answers `foundingSalt()`: nothing, too short, too long, a revert,
/// the whole gas, a bomb of return data, a static re-entry, or exactly 32
/// bytes of a salt that is not its own.
contract SaltShape {
    uint256 public immutable mode;
    bytes32 public immutable salt;
    address public immutable logic;
    address public immutable victim;

    constructor(uint256 m, bytes32 s, address l, address v) {
        mode = m;
        salt = s;
        logic = l;
        victim = v;
    }

    fallback(bytes calldata) external returns (bytes memory) {
        uint256 m = mode;
        if (m == 0) return "";
        if (m == 1) return abi.encodePacked(bytes31(salt));
        if (m == 2) return abi.encodePacked(salt, bytes1(0x01));
        if (m == 3) return abi.encode(salt, salt);
        if (m == 4) revert("no");
        if (m == 5) {
            assembly {
                invalid()
            }
        }
        if (m == 6) {
            bytes memory big = new bytes(200_000);
            for (uint256 i = 0; i < 32; i++) {
                big[i] = salt[i];
            }
            return big;
        }
        if (m == 7) {
            // a re-entry into `open` from inside its own staticcall: refused, the static frame writing nothing
            (bool ok,) = logic.call(abi.encodeWithSelector(ChelekBook.open.selector, victim));
            ok;
            return abi.encode(salt);
        }
        return abi.encode(salt);
    }
}

/// A CREATE2 factory other than the public deployer.
contract OtherFactory {
    function make(bytes32 salt, bytes memory code) external returns (address a) {
        assembly {
            a := create2(0, add(code, 0x20), mload(code), salt)
        }
        require(a != address(0), "create2");
    }
}

/// SEC seat, round 2: the three changed parts of the book's bytes as
/// targets: `_isCompany` (the founding salt and the derivation), `_create2`
/// and the two initcode hashes, `_checkPayer` against the company's
/// `_organ`.
contract Sec2Birth is BookBase {
    SecBookProbe internal probe;

    function setUp() public {
        setUpBook();
        probe = new SecBookProbe();
    }

    // ------------------------------------------------------------ the initcode hashes and the derivation

    /// charter/1 s1's 55 bytes, built from the law's text, hash to the two
    /// immutables, and the constants are the standard's logics.
    function test_sec2_initcodeHashes_areTheCharters55Bytes() public view {
        bytes memory ci = abi.encodePacked(
            hex"3d602d80600a3d3981f3363d3d373d3d3d363d73", probe.COMPANY_LOGIC(), hex"5af43d82803e903d91602b57fd5bf3"
        );
        bytes memory wi = abi.encodePacked(
            hex"3d602d80600a3d3981f3363d3d373d3d3d363d73", probe.WALLET_LOGIC(), hex"5af43d82803e903d91602b57fd5bf3"
        );
        assertEq(ci.length, 55);
        assertEq(wi.length, 55);
        assertEq(probe.companyInitcodeHash(), keccak256(ci));
        assertEq(probe.walletInitcodeHash(), keccak256(wi));
        assertEq(probe.COMPANY_LOGIC(), address(logic));
        assertEq(probe.WALLET_LOGIC(), address(walletLogic));
        assertEq(probe.COMPANY_LOGIC(), bookLogic.COMPANY_LOGIC());
        assertEq(probe.WALLET_LOGIC(), bookLogic.WALLET_LOGIC());
        // and the company's own immutables name the same wallet logic the book derives from
        assertEq(logic.WALLET_LOGIC(), bookLogic.WALLET_LOGIC());
        assertEq(Chelek(address(co)).WALLET_LOGIC(), bookLogic.WALLET_LOGIC());
        // the company logic's own initcode hash for its proxies is the one the book uses
        assertEq(keccak256(proxyInitcode(address(logic))), probe.companyInitcodeHash());
    }

    /// `_create2` is EIP-1014's derivation for every deployer, salt and hash.
    function testFuzz_sec2_create2_isEip1014(address f, bytes32 s, bytes32 h) public view {
        assertEq(probe.create2Of(f, s, h), vm.computeCreate2Address(s, h, f));
        assertEq(probe.create2Of(f, s, h), create2Address(f, s, h));
    }

    // ------------------------------------------------------------ `_isCompany` against every shape of answer

    function test_sec2_isCompany_everyShapeOfAnswerIsNoCompany() public {
        bytes32 real = co.foundingSalt();
        CharterValues memory c = allWeekCharter(keccak256("not yet opened, the victim of a static re-entry"));
        Chelek v = foundCompany(c);
        for (uint256 m = 0; m <= 8; m++) {
            if (m == 5) continue; // the burner: its own test, under a stipend
            SaltShape s = new SaltShape(m, real, address(bookLogic), address(v));
            (bool ok, bytes memory ret) =
                address(probe).staticcall{gas: 3_000_000}(abi.encodeCall(SecBookProbe.isCompany, (address(s))));
            assertTrue(ok, "shape answers");
            assertFalse(abi.decode(ret, (bool)), "shape");
            _refusedUnderStipend(address(s));
        }
        // the static re-entry left the victim's book unopened
        assertEq(bookLogic.bookOf(address(v)).code.length, 0);
        // no code at all, the precompiles of cancun and after, and the zero address
        address[14] memory odd = [
            address(0),
            address(1),
            address(2),
            address(3),
            address(4),
            address(5),
            address(6),
            address(7),
            address(8),
            address(9),
            address(10),
            address(0x0b),
            address(0x100),
            address(0xdead)
        ];
        for (uint256 i = 0; i < odd.length; i++) {
            (bool ok, bytes memory ret) =
                address(probe).staticcall{gas: 3_000_000}(abi.encodeCall(SecBookProbe.isCompany, (odd[i])));
            assertTrue(ok, "odd answers");
            assertFalse(abi.decode(ret, (bool)), "odd");
            _refusedUnderStipend(odd[i]);
        }
        // the company's organs, its book, the four logics
        address[7] memory kin =
            [co.wallet(), co.ledger(), address(book), address(logic), address(walletLogic), address(ledgerLogic), address(bookLogic)];
        for (uint256 i = 0; i < kin.length; i++) {
            assertFalse(probe.isCompany(kin[i]), "kin");
        }
        // the real one, and the victim, are companies
        assertTrue(probe.isCompany(address(co)));
        assertTrue(probe.isCompany(address(v)));
        bookLogic.open(address(v));
        assertEq(ChelekBook(bookLogic.bookOf(address(v))).company(), address(v));
    }

    function _refusedUnderStipend(address a) internal {
        (bool ok, bytes memory ret) =
            address(bookLogic).call{gas: 3_000_000}(abi.encodeWithSelector(ChelekBook.open.selector, a));
        assertFalse(ok);
        assertEq(bytes4(ret), ChelekBook.NotCompany.selector);
    }

    /// A gas-burning answer costs its caller and nobody else: with a modest
    /// stipend `open` still answers NotCompany, the burn bounded by 63/64.
    function test_sec2_isCompany_aBurnerCostsOnlyItsCaller() public {
        SaltShape s = new SaltShape(5, co.foundingSalt(), address(bookLogic), address(0));
        (bool ok, bytes memory ret) =
            address(bookLogic).call{gas: 2_000_000}(abi.encodeWithSelector(ChelekBook.open.selector, address(s)));
        assertFalse(ok);
        assertEq(bytes4(ret), ChelekBook.NotCompany.selector);
        // the logic's lock is down again
        assertEq(uint256(vm.load(address(bookLogic), bytes32(uint256(0)))), 0);
    }

    // ------------------------------------------------------------ birth: who reaches a nonzero salt at its own derived address

    function _saltOn(CharterValues memory c, uint256 chain) internal pure returns (bytes32) {
        bytes memory hb;
        for (uint256 i = 0; i < c.holders.length; i++) {
            hb = abi.encodePacked(
                hb, keccak256(abi.encodePacked(TH_HOLDER, uint256(uint160(c.holders[i].holder)), c.holders[i].seats))
            );
        }
        return keccak256(
            abi.encodePacked(
                TH_FOUNDING, chain, c.charterHash, c.seats, c.window, c.offset, keccak256(abi.encodePacked(c.mask)), keccak256(hb)
            )
        );
    }

    /// The proxy under a charter's own founding salt, but made by another
    /// factory: `found` refuses it (WrongAddress), its salt stays zero, and
    /// it opens no book. Through the public deployer, under the salt of the
    /// same charter for another chain: the same. Of another logic (another
    /// generation), founded at its own address: a company of that
    /// generation, which this book does not serve.
    function test_sec2_birth_otherFactoryOtherChainOtherLogic() public {
        CharterValues memory c = allWeekCharter(keccak256("born elsewhere"));
        bytes32 here = foundingSalt(c);
        // another factory, the right salt and the right initcode
        OtherFactory fac = new OtherFactory();
        address p1 = fac.make(here, proxyInitcode(address(logic)));
        assertEq(p1.codehash, address(co).codehash);
        vm.expectRevert(Chelek.WrongAddress.selector);
        Chelek(p1).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        assertEq(Chelek(p1).foundingSalt(), bytes32(0));
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(p1);
        // the public deployer, the salt of chain 999
        bytes32 there = _saltOn(c, 999);
        assertTrue(there != here);
        address p2 = deployThrough(there, proxyInitcode(address(logic)));
        vm.expectRevert(Chelek.WrongAddress.selector);
        Chelek(p2).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(p2);
        // another generation: the same source deployed under another salt is another logic
        Chelek l2 = Chelek(deployThrough(keccak256("chelek/2"), type(Chelek).creationCode));
        address p3 = deployThrough(here, proxyInitcode(address(l2)));
        Chelek(p3).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        assertEq(Chelek(p3).foundingSalt(), here);
        assertFalse(probe.isCompany(p3));
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(p3);
        // and the charter's own address, this generation, founded: the company
        Chelek p4 = foundCompany(c);
        assertTrue(probe.isCompany(address(p4)));
        assertTrue(address(p4) != p1 && address(p4) != p2 && address(p4) != p3);
    }

    /// The other generation's company shares the wallet logic, so its wallet
    /// stands at the address this book derives from it: it pays from its
    /// own wallet at this book, and from nobody else's.
    function test_sec2_otherGeneration_paysFromItsOwnWalletOnly() public {
        Chelek l2 = Chelek(deployThrough(keccak256("chelek/2"), type(Chelek).creationCode));
        CharterValues memory c = allWeekCharter(keccak256("a company of another generation"));
        c.holders = new Chelek.Holder[](1);
        c.holders[0] = Chelek.Holder(A, 20);
        Chelek g = Chelek(deployThrough(foundingSalt(c), proxyInitcode(address(l2))));
        g.found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        address gw = g.wallet();
        assertEq(gw, create2Address(address(g), bytes32(0), probe.walletInitcodeHash()));
        // g binds at co and its wallet accepts; g's wallet allows the book exactly; g bids from its wallet
        tok.mint(gw, 300);
        Chelek.Call[] memory calls = new Chelek.Call[](4);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.bindWallet, (gw, address(0))));
        calls[1] = Chelek.Call(gw, 0, abi.encodeCall(ChelekWallet.fund, (address(co))));
        calls[2] = Chelek.Call(gw, 0, abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 300)));
        calls[3] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.bid, (address(tok), 100, 3, gw, vm.getBlockTimestamp() + LIFE, postedOf(book))));
        vm.prank(A);
        uint256 id = g.propose(0, calls, address(0), 0, noIssue(), 0);
        vm.prank(A);
        g.affirm(id);
        g.executeProposal(id);
        (address bidder, address payer,,, uint256 seats,,) = book.bidOf(book.bidCount());
        assertEq(bidder, address(g));
        assertEq(payer, gw);
        assertEq(seats, 3);
        assertEq(tok.balanceOf(gw), 0);
        assertEq(tok.allowance(gw, address(book)), 0);
        // naming co's wallet instead: refused
        calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, co.wallet(), vm.getBlockTimestamp() + LIFE, postedOf(book))));
        vm.prank(A);
        id = g.propose(0, calls, address(0), 0, noIssue(), 0);
        vm.prank(A);
        g.affirm(id);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekBook.BadPayer.selector))
        );
        g.executeProposal(id);
    }

    /// Founded under fuzzed charters: every one is a company to the book,
    /// opens its book at the derivation, and the wallet the book derives
    /// from it is the wallet its `found` made (`_checkPayer` against
    /// `_organ`, byte for byte), the ledger at the salt word(1).
    function testFuzz_sec2_founded_isACompany_andItsWalletIsTheDerivation(bytes32 name, uint8 a, uint8 b) public {
        CharterValues memory c = allWeekCharter(name);
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(A, uint256(a) + 1);
        c.holders[1] = Chelek.Holder(B, uint256(b) + 1);
        c.seats = uint256(a) + uint256(b) + 2;
        Chelek q = foundCompany(c);
        assertTrue(probe.isCompany(address(q)));
        assertEq(q.wallet(), probe.create2Of(address(q), bytes32(0), probe.walletInitcodeHash()));
        assertEq(q.ledger(), create2Address(address(q), bytes32(uint256(1)), keccak256(proxyInitcode(address(ledgerLogic)))));
        address qw = q.wallet();
        address ql = q.ledger();
        vm.prank(address(q));
        probe.checkPayer(qw);
        vm.prank(address(q));
        vm.expectRevert(ChelekBook.BadPayer.selector);
        probe.checkPayer(ql);
        address bk = bookLogic.open(address(q));
        assertEq(bk, bookLogic.bookOf(address(q)));
        assertEq(ChelekBook(bk).company(), address(q));
    }

    /// The payer is the caller or the address derived from it, and nothing else.
    function testFuzz_sec2_payer_callerOrItsDerivationAlone(address caller, address payer) public {
        address derived = create2Address(caller, bytes32(0), keccak256(proxyInitcode(address(walletLogic))));
        vm.prank(caller);
        if (payer == caller || payer == derived) {
            probe.checkPayer(payer);
        } else {
            vm.expectRevert(ChelekBook.BadPayer.selector);
            probe.checkPayer(payer);
        }
        vm.prank(caller);
        probe.checkPayer(caller);
        vm.prank(caller);
        probe.checkPayer(derived);
    }

    /// A company mid-execution (its lock held) opens its own book: the
    /// staticcall reads a view that takes no lock.
    function test_sec2_aLockedCompanyOpensItsOwnBook() public {
        Chelek q = foundCompany(allWeekCharter(keccak256("opens its own book from inside an act")));
        address derived = bookLogic.bookOf(address(q));
        assertEq(derived.code.length, 0);
        uint256 id = post(q, A, oneCall(address(bookLogic), abi.encodeCall(ChelekBook.open, (address(q)))));
        vm.prank(A);
        q.affirm(id);
        vm.prank(B);
        q.affirm(id);
        vm.prank(C);
        q.affirm(id);
        q.executeProposal(id);
        assertEq(ChelekBook(derived).company(), address(q));
    }

}
