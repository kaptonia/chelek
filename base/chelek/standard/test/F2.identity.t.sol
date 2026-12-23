// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {PlainTok} from "./FuzzTokens.sol";

/// Answers `foundingSalt()` with whatever it was given, of whatever length,
/// or reverts with it.
contract SaltSayer {
    bytes internal _say;
    bool internal _revert;

    constructor(bytes memory say, bool rev) {
        _say = say;
        _revert = rev;
    }

    fallback(bytes calldata) external returns (bytes memory) {
        bytes memory s = _say;
        if (_revert) {
            assembly {
                revert(add(s, 32), mload(s))
            }
        }
        return s;
    }
}

/// Creation code that writes the given slots and then returns the given runtime.
contract Writer {
    constructor(bytes32[] memory slots, bytes32[] memory vals, bytes memory runtime) {
        for (uint256 i = 0; i < slots.length; i++) {
            bytes32 s = slots[i];
            bytes32 v = vals[i];
            assembly {
                sstore(s, v)
            }
        }
        assembly {
            return(add(runtime, 32), mload(runtime))
        }
    }
}

/// FUZZ seat, round 2: the book's two identities under fuzz.
///
/// 1. Who opens a book. Random "companies" of every make: random code,
///    contracts answering a random salt (of any length, or reverting with
///    it), counterfeits whose creation code writes random storage (a forged
///    founding salt among it, a real company's or random) and returns the
///    company proxy's runtime, the real proxy at a random address with a
///    forged salt, proxies the public deployer made under a random salt and
///    never founded, the zero-salt proxy, the deployer's own address,
///    precompiles, the logics, the organs, a book, and charters founded at
///    random. Invariant: `open` succeeds exactly for an address the public
///    deployer made under the standard's proxy initcode and that was
///    founded; on success the book stands at `bookOf` bound to it; on a
///    refusal nothing is created.
///
/// 2. Whose money a book pulls. Every one of those, and any random address,
///    as an admitted caller of `bid` and of `subscribe`, naming a payer at
///    random among: a victim who left the book an unlimited approval, a
///    founded company's wallet that left the book a standing allowance, the
///    caller itself, the address derived from the caller (`walletOf`), the
///    address derived from the victim, the company's wallet, zero, a random
///    address. Invariant: every `transferFrom` the book makes is from the
///    caller or from `walletOf(caller)`; no victim's balance or allowance
///    moves.
contract F2Identity is BookBase {
    PlainTok internal pt;
    address internal V1 = address(0x5101);
    address internal V2 = address(0x5102);
    Chelek internal P; // a founded company whose wallet left `book` a standing allowance
    address internal pw;
    bytes32 internal walletInit;
    bytes32 internal companyInit;

    function setUp() public {
        setUpBook();
        pt = new PlainTok();
        pt.watch(address(book));
        walletInit = keccak256(proxyInitcode(address(walletLogic)));
        companyInit = keccak256(proxyInitcode(address(logic)));
        for (uint256 i = 0; i < 2; i++) {
            address v = i == 0 ? V1 : V2;
            pt.mint(v, 1e30);
            vm.prank(v);
            pt.approve(address(book), type(uint256).max);
            admit(co, v);
        }
        CharterValues memory c = allWeekCharter(keccak256("the victim company"));
        c.holders = new Chelek.Holder[](1);
        c.holders[0] = Chelek.Holder(A, 20);
        P = foundCompany(c);
        pw = P.wallet();
        pt.mint(pw, 1e24);
        uint256 id = post(P, A, oneCall(pw, abi.encodeCall(ChelekWallet.allow, (address(pt), address(book), 1e24))));
        vm.prank(A);
        P.affirm(id);
        P.executeProposal(id);
        assertEq(pt.allowance(pw, address(book)), 1e24);
    }

    // ------------------------------------------------------------ makers

    function _proxyRuntime(address impl) internal pure returns (bytes memory) {
        return abi.encodePacked(hex"363d3d373d3d3d363d73", impl, hex"5af43d82803e903d91602b57fd5bf3");
    }

    function _salt(uint256 r) internal view returns (bytes32) {
        uint256 k = r % 5;
        if (k == 0) return bytes32(0);
        if (k == 1) return co.foundingSalt(); // a real company's
        if (k == 2) return P.foundingSalt();
        return keccak256(abi.encode(r, "salt"));
    }

    /// A random would-be company; `real` where it is one (the deployer made
    /// it under the proxy initcode and it was founded).
    function _make(uint256 seed) internal returns (address a, bool real) {
        uint256 kind = seed % 16;
        uint256 r = uint256(keccak256(abi.encode(seed, "r")));
        if (kind == 0) {
            // random code: a random byte string, never 0xEF first
            uint256 len = 1 + r % 120;
            bytes memory code = new bytes(len);
            for (uint256 i = 0; i < len; i++) {
                code[i] = bytes1(uint8(uint256(keccak256(abi.encode(r, i)))));
            }
            if (code[0] == 0xEF) code[0] = 0x00;
            a = address(uint160(uint256(keccak256(abi.encode(r, "at")))));
            vm.etch(a, code);
        } else if (kind == 1) {
            // a contract answering a salt of some length, or reverting with it
            uint256 len = [uint256(0), 31, 32, 32, 32, 33, 64, 96][r % 8];
            bytes memory say = new bytes(len);
            bytes32 s = _salt(r >> 8);
            for (uint256 i = 0; i < len && i < 32; i++) {
                say[i] = s[i];
            }
            a = address(new SaltSayer(say, (r >> 16) % 3 == 0));
        } else if (kind == 2 || kind == 3) {
            // a counterfeit: random storage, the company's runtime; a forged salt in slot 4
            uint256 n = 1 + r % 8;
            bytes32[] memory slots = new bytes32[](n + 3);
            bytes32[] memory vals = new bytes32[](n + 3);
            for (uint256 i = 0; i < n; i++) {
                slots[i] = bytes32(uint256(keccak256(abi.encode(r, i, "slot"))) % 60);
                vals[i] = keccak256(abi.encode(r, i, "val"));
            }
            slots[n] = bytes32(uint256(4));
            vals[n] = _salt(r >> 8);
            slots[n + 1] = bytes32(uint256(51)); // a seat count: founded, as far as its code can tell
            vals[n + 1] = bytes32(uint256(1 + (r >> 16) % 1000));
            slots[n + 2] = bytes32(uint256(48)); // a "wallet"
            vals[n + 2] = bytes32(uint256(uint160(V1)));
            bytes memory rt = _proxyRuntime(address(logic));
            if (kind == 2) {
                a = address(new Writer(slots, vals, rt));
            } else {
                // the same, through the public deployer under the forged salt itself
                bytes memory init = abi.encodePacked(type(Writer).creationCode, abi.encode(slots, vals, rt));
                a = deployThrough(vals[n] == bytes32(0) ? keccak256(abi.encode(r)) : vals[n], init);
            }
            assertEq(a.codehash, address(co).codehash);
        } else if (kind == 4) {
            // the real proxy at a random address, its salt forged
            a = address(uint160(uint256(keccak256(abi.encode(r, "stray")))));
            vm.etch(a, _proxyRuntime(address(logic)));
            vm.store(a, bytes32(uint256(4)), _salt(r >> 8));
            vm.store(a, bytes32(uint256(51)), bytes32(uint256(7)));
        } else if (kind == 5) {
            // a proxy the deployer made under a random salt, never founded, perhaps a salt forged in
            bytes32 s = keccak256(abi.encode(r, "unfounded"));
            a = deployThrough(s, proxyInitcode(address(logic)));
            if ((r >> 8) % 2 == 0) {
                bytes32 f = _salt(r >> 16);
                if (f == s) f = bytes32(0);
                vm.store(a, bytes32(uint256(4)), f);
            }
        } else if (kind == 6) {
            // the zero-salt proxy
            a = create2Address(DEPLOYER, bytes32(0), companyInit);
            if (a.code.length == 0) a = deployThrough(bytes32(0), proxyInitcode(address(logic)));
        } else if (kind == 7) {
            // proxies of the other logics through the deployer, the company's salt among the salts
            address impl = [address(walletLogic), address(ledgerLogic), address(bookLogic)][r % 3];
            bytes32 s = (r >> 8) % 2 == 0 ? co.foundingSalt() : keccak256(abi.encode(r, "other"));
            a = create2Address(DEPLOYER, s, keccak256(proxyInitcode(impl)));
            if (a.code.length == 0) a = deployThrough(s, proxyInitcode(impl));
        } else if (kind == 8) {
            address[11] memory fixed_ = [
                DEPLOYER,
                address(logic),
                address(walletLogic),
                address(ledgerLogic),
                address(bookLogic),
                address(book),
                co.wallet(),
                co.ledger(),
                pw,
                address(0),
                address(pt)
            ];
            a = fixed_[r % 11];
        } else if (kind == 9) {
            a = address(uint160(1 + r % 10)); // a precompile
        } else if (kind == 10) {
            a = address(uint160(uint256(keccak256(abi.encode(r, "eoa"))))); // nothing there
        } else if (kind == 11) {
            // the derived wallet address of a company, before and after anything stands there
            a = (r % 2 == 0) ? co.wallet() : create2Address(address(co), bytes32(uint256(5)), walletInit);
        } else {
            // a charter founded at random: a company
            CharterValues memory c = allWeekCharter(keccak256(abi.encode(r, "charter")));
            uint256 nh = 1 + r % 3;
            c.holders = new Chelek.Holder[](nh);
            uint256 sum;
            for (uint256 i = 0; i < nh; i++) {
                uint256 s = 1 + (uint256(keccak256(abi.encode(r, i, "seats"))) % 1000);
                c.holders[i] = Chelek.Holder(address(uint160(0x9000 + i + (r % 1000) * 8)), s);
                sum += s;
            }
            c.seats = sum;
            if ((r >> 40) % 2 == 0) {
                c.window = 60 + (r >> 48) % 100000;
            }
            a = companyAddress(c);
            if (a.code.length == 0) {
                Chelek made = foundCompany(c);
                assertEq(address(made), a);
            }
            real = true;
        }
    }

    // ------------------------------------------------------------ 1: open

    function testFuzz_open_onlyAFoundedCompanyOfTheDeployer(uint256 seed) public {
        (address a, bool real) = _make(seed);
        address want = bookLogic.bookOf(a);
        bool existed = want.code.length != 0;
        (bool ok, bytes memory ret) = address(bookLogic).call{gas: 3_000_000}(abi.encodeCall(ChelekBook.open, (a)));
        if (real) {
            assertTrue(ok, "a founded company opens");
            assertEq(abi.decode(ret, (address)), want);
            assertEq(ChelekBook(want).company(), a);
            assertEq(want.codehash, bookLogic.BOOK_CODEHASH());
        } else {
            assertFalse(ok, "no other opens");
            assertEq(bytes4(ret), ChelekBook.NotCompany.selector);
            assertEq(want.code.length != 0, existed);
            if (!existed) assertEq(want.code.length, 0);
        }
        // whatever it is, it is no company of the book's own: a book was opened at most for a company
        if (want.code.length != 0) assertEq(ChelekBook(want).company(), a);
    }

    /// The deployer's companies: whatever salt a contract at the deployer's
    /// addresses reports, only its own founding salt proves it, and only a
    /// founded proxy holds one.
    function testFuzz_open_aDeployerProxyWithAForgedSalt(bytes32 s, bytes32 forged) public {
        vm.assume(s != forged);
        address a = create2Address(DEPLOYER, s, companyInit);
        if (a.code.length == 0) a = deployThrough(s, proxyInitcode(address(logic)));
        vm.store(a, bytes32(uint256(4)), forged);
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(a);
    }

    // ------------------------------------------------------------ 2: payers

    function _payer(uint256 r, address caller) internal view returns (address) {
        uint256 k = r % 9;
        if (k == 0) return V1;
        if (k == 1) return pw;
        if (k == 2) return caller;
        if (k == 3) return create2Address(caller, bytes32(0), walletInit);
        if (k == 4) return create2Address(V1, bytes32(0), walletInit);
        if (k == 5) return co.wallet();
        if (k == 6) return address(0);
        if (k == 7) return create2Address(caller, bytes32(uint256(1)), walletInit);
        return address(uint160(uint256(keccak256(abi.encode(r, "payer")))));
    }

    function _bal() internal view returns (uint256[4] memory b) {
        b = [pt.balanceOf(V1), pt.balanceOf(V2), pt.balanceOf(pw), pt.allowance(pw, address(book))];
    }

    function testFuzz_payer_onlyTheCallerOrItsDerivedWallet(uint256 seed, uint256 price, uint256 seats) public {
        address caller;
        if (seed % 4 == 0) caller = address(uint160(uint256(keccak256(abi.encode(seed, "caller")))));
        else (caller,) = _make(seed >> 2);
        vm.assume(caller != address(0) && caller != V1 && caller != V2 && caller != address(co));
        vm.assume(caller != address(book) && caller != address(bookLogic) && caller != pw);
        // the caller is admitted at the company, whatever it is
        admit(co, caller);
        address payer = _payer(seed >> 128, caller);
        address derived = create2Address(caller, bytes32(0), walletInit);
        // the caller's own two addresses may hold money and have approved the book: theirs to spend
        if ((seed >> 200) % 2 == 0) {
            pt.mint(caller, 1e20);
            vm.prank(caller);
            pt.approve(address(book), type(uint256).max);
            pt.mint(derived, 1e20);
            vm.prank(derived);
            pt.approve(address(book), type(uint256).max);
        }
        price = bound(price, 1, 1e15);
        uint256 flows0 = pt.flowCount();
        uint256[4] memory b0 = _bal();
        bool issue = (seed >> 210) % 2 == 0;
        bool ok;
        bytes memory ret;
        seats = issue ? bound(seats, 10, 1000) : bound(seats, 1, 1e6);
        bytes memory data = issue
            ? abi.encodeCall(ChelekBook.subscribe, (address(pt), price, seats, payer, vm.getBlockTimestamp() + 30 days, postedOf(book) + 1))
            : abi.encodeCall(ChelekBook.bid, (address(pt), price, seats, payer, vm.getBlockTimestamp() + LIFE, postedOf(book)));
        vm.prank(caller);
        (ok, ret) = address(book).call(data);
        if (payer != caller && payer != derived) {
            assertFalse(ok, "another's address is no payer");
            assertEq(bytes4(ret), ChelekBook.BadPayer.selector);
        }
        for (uint256 i = flows0; i < pt.flowCount(); i++) {
            (address from, address to,) = pt.flowAt(i);
            if (to == address(book)) assertTrue(from == caller || from == derived, "pulled from a third party");
        }
        uint256[4] memory b1 = _bal();
        for (uint256 i = 0; i < 4; i++) {
            assertEq(b1[i], b0[i], "a victim moved");
        }
    }

    /// The same through a counterfeit that runs the company's code and acts
    /// by proposals of its own: its storage names V1 as its wallet, and the
    /// book never asks it.
    function testFuzz_payer_aCounterfeitActingByItsOwnProposals(uint256 seed) public {
        address MAL = address(0xBAD);
        bytes32[] memory slots = new bytes32[](12);
        bytes32[] memory vals = new bytes32[](12);
        // seats: MAL holds all; a schedule under which every act fires at once
        slots[0] = bytes32(uint256(5));
        vals[0] = bytes32(uint256(60));
        slots[1] = bytes32(uint256(48));
        vals[1] = bytes32(uint256(uint160(seed % 2 == 0 ? V1 : pw)));
        slots[2] = bytes32(uint256(49));
        vals[2] = bytes32(uint256(uint160(address(0xD00D))));
        slots[3] = bytes32(uint256(51));
        vals[3] = bytes32(uint256(1));
        slots[4] = keccak256(abi.encode(MAL, uint256(52)));
        vals[4] = bytes32(uint256(1));
        slots[5] = bytes32(uint256(53));
        vals[5] = bytes32(uint256(1));
        slots[6] = keccak256(abi.encode(uint256(53)));
        vals[6] = bytes32(uint256(uint160(MAL)));
        slots[7] = keccak256(abi.encode(MAL, uint256(54)));
        vals[7] = bytes32(uint256(1));
        slots[8] = bytes32(uint256(47));
        vals[8] = bytes32(uint256(10080));
        slots[9] = bytes32(uint256(46));
        vals[9] = bytes32((uint256(1) << 96) - 1);
        slots[10] = bytes32(uint256(4));
        vals[10] = _salt(seed >> 8);
        slots[11] = bytes32(uint256(6));
        vals[11] = bytes32(0);
        Writer w = new Writer(slots, vals, _proxyRuntime(address(logic)));
        Chelek f = Chelek(address(w));
        for (uint256 k = 0; k < 39; k++) {
            vm.store(address(f), bytes32(uint256(7 + k)), bytes32(type(uint256).max));
        }
        assertTrue(f.holds(MAL));
        bool viaProposal = true;
        // bind at `co` by its own act
        {
            Chelek.Call[] memory calls = new Chelek.Call[](1);
            calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.bindWallet, (MAL, address(0))));
            vm.prank(MAL);
            uint256 id = f.propose(0, calls, address(0), 0, noIssue(), 0);
            vm.prank(MAL);
            f.affirm(id);
            f.executeProposal(id);
            vm.prank(MAL);
            co.acceptFunding(address(f));
        }
        address payer = _payer(seed >> 64, address(f));
        address derived = create2Address(address(f), bytes32(0), walletInit);
        uint256 flows0 = pt.flowCount();
        uint256[4] memory b0 = _bal();
        Chelek.Call[] memory c2 = new Chelek.Call[](1);
        c2[0] = Chelek.Call(
            address(book),
            0,
            (seed >> 32) % 2 == 0
                ? abi.encodeCall(ChelekBook.bid, (address(pt), 1e18, 1, payer, vm.getBlockTimestamp() + LIFE, postedOf(book)))
                : abi.encodeCall(ChelekBook.subscribe, (address(pt), 1e18, 10, payer, vm.getBlockTimestamp() + 30 days, postedOf(book) + 1))
        );
        vm.prank(MAL);
        uint256 id2 = f.propose(0, c2, address(0), 0, noIssue(), 0);
        vm.prank(MAL);
        f.affirm(id2);
        (bool ok,) = address(f).call(abi.encodeCall(Chelek.executeProposal, (id2)));
        if (payer != address(f) && payer != derived) assertFalse(ok);
        for (uint256 i = flows0; i < pt.flowCount(); i++) {
            (address from, address to,) = pt.flowAt(i);
            if (to == address(book)) assertTrue(from == address(f) || from == derived);
        }
        uint256[4] memory b1 = _bal();
        for (uint256 i = 0; i < 4; i++) {
            assertEq(b1[i], b0[i]);
        }
        assertTrue(viaProposal);
        // and it opens no book
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(address(f));
    }

    /// A contract that is no company may still pay from the address derived
    /// from its own, where it put a wallet itself: the book reads no code
    /// there and no word of the caller's.
    function test_payer_aPlainContractPaysFromItsOwnDerivedWallet() public {
        Deriver d = new Deriver();
        address w = d.makeWallet(proxyInitcode(address(walletLogic)));
        assertEq(w, create2Address(address(d), bytes32(0), walletInit));
        assertEq(ChelekWallet(w).company(), address(d));
        pt.mint(w, 1000);
        d.run(w, abi.encodeCall(ChelekWallet.allow, (address(pt), address(book), 1000)));
        admit(co, address(d));
        (bool ok,) = d.run(address(book), abi.encodeCall(ChelekBook.bid, (address(pt), 10, 100, w, vm.getBlockTimestamp() + LIFE, postedOf(book))));
        assertTrue(ok);
        assertEq(pt.balanceOf(w), 0);
        assertEq(pt.balanceOf(address(book)), 1000);
        // nor can anyone else name that wallet
        vm.prank(V2);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.bid(address(pt), 1, 1, w, vm.getBlockTimestamp() + LIFE, postedOf(book));
    }
}

/// Admission is a binding at the company whatever the caller is: a contract
/// that never bound is refused as an address with no code is (the suite's
/// other refusals of an unbound caller are all of addresses with no code).
contract F2Admission is BookBase {
    function setUp() public {
        setUpBook();
    }

    function test_admission_anUnboundContractIsRefused_bothEntries() public {
        Deriver d = new Deriver();
        address w = d.makeWallet(proxyInitcode(address(walletLogic)));
        tok.mint(address(d), 1e18);
        tok.mint(w, 1e18);
        d.run(address(tok), abi.encodeWithSignature("approve(address,uint256)", address(book), type(uint256).max));
        d.run(w, abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 1e18)));
        address[2] memory payers = [address(d), w];
        for (uint256 i = 0; i < 2; i++) {
            (bool ok, bytes memory ret) = d.run(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 10, 1, payers[i], vm.getBlockTimestamp() + LIFE, postedOf(book))));
            assertFalse(ok);
            assertEq(bytes4(ret), ChelekBook.NotAdmitted.selector);
            (ok, ret) = d.run(
                address(book),
                abi.encodeCall(ChelekBook.subscribe, (address(tok), 10, 1, payers[i], vm.getBlockTimestamp() + LIFE, postedOf(book) + 1))
            );
            assertFalse(ok);
            assertEq(bytes4(ret), ChelekBook.NotAdmitted.selector);
        }
        // one half of a binding is none either
        d.run(address(co), abi.encodeCall(Chelek.bindWallet, (address(d), address(0))));
        (bool ok2, bytes memory ret2) = d.run(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 10, 1, address(d), vm.getBlockTimestamp() + LIFE, postedOf(book))));
        assertFalse(ok2);
        assertEq(bytes4(ret2), ChelekBook.NotAdmitted.selector);
        // both halves: admitted
        d.run(address(co), abi.encodeCall(Chelek.acceptFunding, (address(d))));
        (ok2,) = d.run(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 10, 1, address(d), vm.getBlockTimestamp() + LIFE, postedOf(book))));
        assertTrue(ok2);
        assertEq(tok.balanceOf(address(book)), 10);
    }
}

/// A plain contract that puts a wallet proxy at the address derived from its own.
contract Deriver {
    function makeWallet(bytes memory init) external returns (address w) {
        assembly {
            w := create2(0, add(init, 0x20), mload(init), 0)
        }
        ChelekWallet(w).init();
    }

    function run(address target, bytes calldata data) external returns (bool ok, bytes memory ret) {
        (ok, ret) = target.call(data);
    }

    function bindWallet(address, address) external {}
}
