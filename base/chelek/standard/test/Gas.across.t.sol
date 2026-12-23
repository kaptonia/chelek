// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekClock} from "../src/ChelekClock.sol";
import {IERC20} from "../src/interfaces.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// Gas of the new paths (revision s1.2.2 and s1.4; the figures of the book
/// document's bounds): through the book's proxy, with the company, its two
/// organs, the token, the book, every logic, the calculator and the
/// succession book cold, each figure the least transaction gas limit
/// within 256 (the least stipend plus the intrinsic cost, or the calldata
/// floor of EIP-7623 where that is more), logged beside the stipend. The family's succession book stands at its address
/// unless a figure says otherwise. Measures only, apart from what the
/// revision states: the settlement after `finalize` costs the same under 2
/// and 2,002 affirmers and fits 2^24 with a tenth to spare.
abstract contract GasAcrossBase is BookBase {
    uint256 internal constant CAP = 1 << 24;
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;
    /// The order of secp256k1, and the bound the book holds `s` to.
    uint256 internal constant ORDER = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
    uint256 internal constant HALF = 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;
    /// Where a proposal's affirmers stand in the company's storage (as test/Adv3.gas.t.sol writes them).
    uint256 internal constant PROPOSALS_SLOT = 64;
    uint256 internal constant PROPOSAL_SLOTS = 13;
    uint256 internal constant AFFIRMERS_MEMBER = 11;

    address internal clock;
    address internal wal;
    address internal led;
    bytes internal familyBook;
    uint256 internal maxSigners;

    function setUpGas() internal {
        setUpBook();
        clock = create2Address(DEPLOYER, keccak256("chelek/1/clock"), keccak256(type(ChelekClock).creationCode));
        require(clock.code.length != 0, "the calculator");
        wal = co.wallet();
        led = co.ledger();
        familyBook = address(new GaleedSuccessionBook()).code;
        vm.etch(SUCCESSION, familyBook);
        maxSigners = book.MAX_SIGNERS();
    }

    function _coolAll() internal {
        vm.cool(address(co));
        vm.cool(wal);
        vm.cool(led);
        vm.cool(address(tok));
        vm.cool(address(book));
        vm.cool(address(bookLogic));
        vm.cool(address(logic));
        vm.cool(address(walletLogic));
        vm.cool(address(ledgerLogic));
        vm.cool(clock);
        vm.cool(SUCCESSION);
    }

    // ---- measuring ----

    /// The transaction's intrinsic cost for `data`, and the calldata floor of EIP-7623.
    function _intrinsic(bytes memory data) internal pure returns (uint256 std, uint256 floor) {
        uint256 z;
        uint256 nz;
        for (uint256 i = 0; i < data.length; i++) {
            if (data[i] == 0) z++;
            else nz++;
        }
        std = 21000 + 4 * z + 16 * nz;
        floor = 21000 + 10 * (z + 4 * nz);
    }

    /// One call under `stipend`, every account cold, the state put back after.
    function _go(address caller, address target, bytes memory data, uint256 stipend)
        internal
        returns (bool ok, uint256 used)
    {
        uint256 snap = vm.snapshotState();
        _coolAll();
        vm.prank(caller);
        uint256 g0 = gasleft();
        (ok,) = target.call{gas: stipend}(data);
        used = g0 - gasleft();
        vm.revertToStateAndDelete(snap);
    }

    /// The least stipend under which the call goes through, within 256, and the gas a roomy run used.
    function _least(address caller, address target, bytes memory data)
        internal
        returns (uint256 stipend, uint256 used)
    {
        bool ok;
        (ok, used) = _go(caller, target, data, 60_000_000);
        require(ok, "the call does not go through at all");
        uint256 lo = used > 40_000 ? used - 40_000 : 0;
        uint256 hi = used + used / 16 + 40_000;
        (ok,) = _go(caller, target, data, lo);
        if (ok) lo = 0;
        (ok,) = _go(caller, target, data, hi);
        require(ok, "bracket");
        while (hi - lo > 256) {
            uint256 mid = (lo + hi) / 2;
            (ok,) = _go(caller, target, data, mid);
            if (ok) hi = mid;
            else lo = mid;
        }
        stipend = hi;
    }

    /// Logs and returns the least transaction gas limit of the call.
    function _measure(string memory what, address caller, address target, bytes memory data)
        internal
        returns (uint256 limit)
    {
        (uint256 stipend,) = _least(caller, target, data);
        (uint256 std, uint256 floor) = _intrinsic(data);
        limit = std + stipend > floor ? std + stipend : floor;
        emit log_named_uint(string.concat(what, " | least tx gas limit"), limit);
        emit log_named_uint(string.concat(what, " | least stipend"), stipend);
        if (data.length > 1000) {
            emit log_named_uint(string.concat(what, " | calldata bytes"), data.length);
            emit log_named_uint(string.concat(what, " | intrinsic"), std);
            emit log_named_uint(string.concat(what, " | calldata floor"), floor);
        }
    }

    // ---- signers and receipts ----

    function _keys(uint256 n, uint256 salt) internal pure returns (uint256[] memory k) {
        k = new uint256[](n);
        for (uint256 i = 0; i < n; i++) {
            k[i] = uint256(keccak256(abi.encode("tc signer", salt, i))) % (ORDER - 1) + 1;
        }
    }

    function _addrs(uint256[] memory k) internal pure returns (address[] memory a) {
        a = new address[](k.length);
        for (uint256 i = 0; i < k.length; i++) {
            a[i] = vm.addr(k[i]);
        }
    }

    function _sig(uint256 key, bytes32 digest) internal pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, digest);
        if (uint256(s) > HALF) {
            s = bytes32(ORDER - uint256(s));
            v = v == 27 ? 28 : 27;
        }
        return abi.encodePacked(r, s, v);
    }

    function _sigs(uint256[] memory keys, bytes32 deal) internal view returns (bytes[] memory sigs) {
        bytes32 digest = book.receiptDigest(deal);
        sigs = new bytes[](keys.length);
        for (uint256 i = 0; i < keys.length; i++) {
            sigs[i] = _sig(keys[i], digest);
        }
    }

    function _counts() internal view returns (uint256[2] memory n) {
        n = [uint256(1), maxSigners];
    }

    function _tag(string memory what, uint256 n, string memory unit) internal pure returns (string memory) {
        return string.concat(what, ", ", vm.toString(n), " ", unit);
    }

    /// Writes `k` more affirmers into the proposal, addresses that hold nothing (as a relay leaves them).
    function _append(uint256 pid, uint256 k) internal {
        uint256 lenSlot = uint256(keccak256(abi.encode(PROPOSALS_SLOT))) + pid * PROPOSAL_SLOTS + AFFIRMERS_MEMBER;
        uint256 len = uint256(vm.load(address(co), bytes32(lenSlot)));
        uint256 data = uint256(keccak256(abi.encode(lenSlot)));
        for (uint256 i = 0; i < k; i++) {
            address a = address(uint160(uint256(keccak256(abi.encode("tc relay", i)))));
            vm.store(address(co), bytes32(data + len + i), bytes32(uint256(uint160(a))));
        }
        vm.store(address(co), bytes32(lenSlot), bytes32(len + k));
    }
}

/// The book's entries: those that name signers each under one signer and
/// under MAX_SIGNERS, and those that name none.
contract GasAcrossEntries is GasAcrossBase {
    function setUp() public {
        setUpGas();
    }

    /// The bid with no signers, the sale into it, and its withdrawal after its last second.
    function test_gas_bid_sell_withdraw() public {
        uint256 until = vm.getBlockTimestamp() + 3600;
        _measure("bid, 5 seats, no signers", X, address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 100, 5, X, until, postedOf(book))));
        vm.prank(X);
        uint256 id = book.bid(address(tok), 100, 5, X, until, postedOf(book));
        vm.prank(A);
        co.approveSeats(address(book), 10);
        address[] memory none = new address[](0);
        uint256[] memory ids = new uint256[](1);
        ids[0] = id;
        _measure(
            "sell, 3 seats into one bid, to a new holder",
            A,
            address(book),
            abi.encodeCall(ChelekBook.sell, (address(tok), 3, 0, none, ids, OUT))
        );
        vm.warp(until + 1);
        _measure("withdraw, past the bid's last second", Y, address(book), abi.encodeCall(ChelekBook.withdraw, (id)));
    }

    function test_gas_bidAcross() public {
        uint256[2] memory ns = _counts();
        for (uint256 t = 0; t < 2; t++) {
            address[] memory signers = _addrs(_keys(ns[t], t));
            _measure(
                _tag("bidAcross, 5 seats", ns[t], "signers"),
                X,
                address(book),
                abi.encodeCall(ChelekBook.bidAcross, (address(tok), 100, 5, X, signers, vm.getBlockTimestamp() + 3600))
            );
        }
    }

    function test_gas_sellAcross() public {
        vm.prank(A);
        co.approveSeats(address(book), 10);
        uint256[2] memory ns = _counts();
        for (uint256 t = 0; t < 2; t++) {
            address[] memory signers = _addrs(_keys(ns[t], 10 + t));
            vm.prank(X);
            uint256 id = book.bidAcross(address(tok), 100, 5, X, signers, vm.getBlockTimestamp() + 3600);
            _measure(
                _tag("sellAcross, 3 of a bid of 5", ns[t], "signers"),
                A,
                address(book),
                abi.encodeCall(ChelekBook.sellAcross, (id, 3, OUT, vm.getBlockTimestamp() + 3600))
            );
        }
    }

    function test_gas_freeze_release_thaw() public {
        vm.prank(A);
        co.approveSeats(address(book), 10);
        uint256[2] memory ns = _counts();
        for (uint256 t = 0; t < 2; t++) {
            uint256 s0 = vm.snapshotState();
            uint256[] memory keys = _keys(ns[t], 20 + t);
            address[] memory signers = _addrs(keys);
            bytes32 deal = keccak256(abi.encode("a deal named on the paying chain", t));
            uint256 until = vm.getBlockTimestamp() + 3600;
            _measure(
                _tag("freeze, 3 seats", ns[t], "signers"),
                A,
                address(book),
                abi.encodeCall(ChelekBook.freeze, (deal, X, 3, signers, until))
            );
            vm.prank(A);
            uint256 fid = book.freeze(deal, X, 3, signers, until);
            _measure(
                _tag("release, 3 seats to a new holder", ns[t], "signers"),
                Y,
                address(book),
                abi.encodeCall(ChelekBook.release, (fid, _sigs(keys, deal)))
            );
            vm.warp(until + 1);
            _measure(_tag("thaw, 3 seats", ns[t], "signers"), Y, address(book), abi.encodeCall(ChelekBook.thaw, (fid)));
            vm.revertToStateAndDelete(s0);
        }
    }

    /// The release of a hold `sellAcross` made, which pays the sale's lock
    /// to a payee that held none of the token in the same call.
    function test_gas_release_ofASaleAcross_paysItsLock() public {
        vm.prank(A);
        co.approveSeats(address(book), 10);
        uint256[2] memory ns = _counts();
        for (uint256 t = 0; t < 2; t++) {
            uint256 s0 = vm.snapshotState();
            uint256[] memory keys = _keys(ns[t], 50 + t);
            vm.prank(X);
            uint256 id = book.bidAcross(address(tok), 100, 5, X, _addrs(keys), vm.getBlockTimestamp() + 3600);
            vm.prank(A);
            (bytes32 deal, uint256 fid, uint256 lid) = book.sellAcross(id, 3, OUT, vm.getBlockTimestamp() + 3600);
            uint256 g = _measure(
                _tag("release of a sale across chains, 3 seats to a new holder, paying its lock", ns[t], "signers"),
                Y,
                address(book),
                abi.encodeCall(ChelekBook.release, (fid, _sigs(keys, deal)))
            );
            assertLe(g, CAP / 5);
            vm.prank(Y);
            book.release(fid, _sigs(keys, deal));
            assertEq(tok.balanceOf(OUT), 300, "the release paid the lock");
            (,,,,,,, bool live,) = book.lockOf(lid);
            assertFalse(live);
            vm.revertToStateAndDelete(s0);
        }
    }

    function test_gas_subscribe_collect_unlock() public {
        uint256[2] memory ns = _counts();
        for (uint256 t = 0; t < 2; t++) {
            uint256 s0 = vm.snapshotState();
            uint256[] memory keys = _keys(ns[t], 30 + t);
            address[] memory signers = _addrs(keys);
            uint256 until = vm.getBlockTimestamp() + 3600;
            _measure(
                _tag("subscribe", ns[t], "signers"),
                X,
                address(book),
                abi.encodeCall(ChelekBook.subscribeAcross, (address(tok), 1000, 1, X, signers, until))
            );
            vm.prank(X);
            (bytes32 deal, uint256 lid) = book.subscribeAcross(address(tok), 1000, 1, X, signers, until);
            _measure(
                _tag("collect, a subscription to the wallet", ns[t], "signers"),
                Y,
                address(book),
                abi.encodeCall(ChelekBook.collect, (lid, _sigs(keys, deal)))
            );
            vm.warp(until + 1);
            _measure(
                _tag("unlock, a subscription back to its payer", ns[t], "signers"),
                Y,
                address(book),
                abi.encodeCall(ChelekBook.unlock, (lid))
            );
            vm.revertToStateAndDelete(s0);
        }
        uint256 u = vm.getBlockTimestamp() + 3600;
        address[] memory none = new address[](0);
        _measure("subscribe, no signers", X, address(book), abi.encodeCall(ChelekBook.subscribe, (address(tok), 1000, 1, X, u, postedOf(book) + 1)));
        vm.prank(X);
        (, uint256 lid0) = book.subscribe(address(tok), 1000, 1, X, u, postedOf(book) + 1);
        vm.warp(u + 1);
        _measure("unlock, a subscription with no signers back to its payer", Y, address(book), abi.encodeCall(ChelekBook.unlock, (lid0)));
    }

    /// The price of a sale across chains unlocked unpaid: back into its bid
    /// while the bid stands, and to the payer once the bid's time is over.
    function test_gas_unlock_ofASaleAcross() public {
        vm.prank(A);
        co.approveSeats(address(book), 10);
        uint256[2] memory ns = _counts();
        for (uint256 t = 0; t < 2; t++) {
            uint256 s0 = vm.snapshotState();
            address[] memory signers = _addrs(_keys(ns[t], 60 + t));
            uint256 bidUntil = vm.getBlockTimestamp() + 3600;
            vm.prank(X);
            uint256 id = book.bidAcross(address(tok), 100, 5, X, signers, bidUntil);
            vm.prank(A);
            (,, uint256 early) = book.sellAcross(id, 2, OUT, vm.getBlockTimestamp() + 100);
            vm.prank(A);
            (,, uint256 late) = book.sellAcross(id, 3, OUT, bidUntil);
            vm.warp(vm.getBlockTimestamp() + 101);
            _measure(
                _tag("unlock, the price of a sale back into its standing bid", ns[t], "signers"),
                Y,
                address(book),
                abi.encodeCall(ChelekBook.unlock, (early))
            );
            vm.warp(bidUntil + 1);
            _measure(
                _tag("unlock, the price of a sale to its payer, the bid's time over", ns[t], "signers"),
                Y,
                address(book),
                abi.encodeCall(ChelekBook.unlock, (late))
            );
            vm.revertToStateAndDelete(s0);
        }
    }

    /// A proposal of the s1.2.6 shape, finalized: the note first, `holders` issues at no price paid by the book.
    function _mintProposal(uint256 holders, address[] memory signers, bytes32 deal, uint256 until)
        internal
        returns (uint256 pid)
    {
        Chelek.Call[] memory calls = oneCall(address(book), abi.encodeCall(ChelekBook.note, (deal, signers, until)));
        Chelek.Issue[] memory issue = new Chelek.Issue[](holders);
        for (uint256 i = 0; i < holders; i++) {
            issue[i] = Chelek.Issue(address(uint160(0x5500000 + i)), address(book), 1, 0);
        }
        vm.prank(A);
        pid = co.propose(0, calls, address(tok), 0, issue, keccak256("a minting on a receipt"));
        affirmMajority(pid);
        warpPast(co, pid);
        co.finalize(pid);
    }

    /// A minting on a receipt: on the chain of its subscription, paying it in
    /// the same call, and on another chain, paying nothing; to one holder and to a hundred.
    function test_gas_mint() public {
        uint256[2] memory ns = _counts();
        uint256[2] memory hs = [uint256(1), 100];
        for (uint256 h = 0; h < 2; h++) {
            for (uint256 t = 0; t < 2; t++) {
                for (uint256 paying = 0; paying < 2; paying++) {
                    uint256 s0 = vm.snapshotState();
                    uint256[] memory keys = _keys(ns[t], 40 + t);
                    address[] memory signers = _addrs(keys);
                    bytes32 deal = keccak256(abi.encode("a deal subscribed on another chain", h, t));
                    if (paying == 1) {
                        vm.prank(X);
                        (deal,) = book.subscribeAcross(address(tok), 1000, 1, X, signers, vm.getBlockTimestamp() + 20 * WINDOW);
                    }
                    uint256 pid = _mintProposal(hs[h], signers, deal, vm.getBlockTimestamp() + 10 * WINDOW);
                    uint256 limit = _measure(
                        string.concat(
                            "mint, ",
                            vm.toString(hs[h]),
                            " holders, ",
                            vm.toString(ns[t]),
                            paying == 1 ? " signers, paying its subscription" : " signers, no subscription here"
                        ),
                        Y,
                        address(book),
                        abi.encodeCall(ChelekBook.mint, (pid, _sigs(keys, deal)))
                    );
                    assertLe(limit, CAP, "a minting of a hundred new holders fits one transaction");
                    vm.prank(Y);
                    book.mint(pid, _sigs(keys, deal));
                    assertEq(co.seatCount(), 20 + hs[h]);
                    vm.revertToStateAndDelete(s0);
                }
            }
        }
    }

    /// A minting that names no signers, paying its subscription in the same call.
    function test_gas_mint_noSigners() public {
        address[] memory none = new address[](0);
        vm.prank(X);
        (bytes32 deal,) = book.subscribe(address(tok), 1000, 4, X, vm.getBlockTimestamp() + 20 * WINDOW, postedOf(book) + 1);
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(X, address(book), 4, 0);
        vm.prank(A);
        uint256 pid = co.propose(
            0,
            oneCall(address(book), abi.encodeCall(ChelekBook.note, (deal, none, vm.getBlockTimestamp() + 10 * WINDOW))),
            address(tok),
            0,
            issue,
            keccak256("a minting with no signers")
        );
        affirmMajority(pid);
        warpPast(co, pid);
        co.finalize(pid);
        _measure(
            "mint, no signers, 1 holder, paying its subscription",
            Y,
            address(book),
            abi.encodeCall(ChelekBook.mint, (pid, new bytes[](0)))
        );
        vm.prank(Y);
        book.mint(pid, new bytes[](0));
        assertEq(co.seatCount(), 24);
        assertEq(tok.balanceOf(co.wallet()), 4000);
    }
}

/// The company's new entries, and `propose` and `transferSeats`, each with
/// no code at the succession book's address and with the family's book there.
contract GasAcrossCompany is GasAcrossBase {
    address internal OP = address(0x0909);
    address internal D = address(0xD00D);
    address internal M = address(0x11A);

    function setUp() public {
        setUpGas();
    }

    function _both(string memory what, address caller, address target, bytes memory data) internal {
        uint256 snap = vm.snapshotState();
        vm.etch(SUCCESSION, "");
        uint256 without = _measure(string.concat(what, " [no succession book]"), caller, target, data);
        vm.etch(SUCCESSION, familyBook);
        uint256 with_ = _measure(string.concat(what, " [the family's book]"), caller, target, data);
        emit log_named_int(string.concat(what, " | the book adds"), int256(with_) - int256(without));
        vm.revertToStateAndDelete(snap);
    }

    function test_gas_companyEntries_withAndWithoutTheSuccessionBook() public {
        // propose, by a holder and by a manager, neither the company's first proposal
        bytes memory silent = abi.encodeCall(IERC20.balanceOf, (A));
        string[] memory tags = new string[](0);
        uint256 ap = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.appoint, (M, tags))));
        affirmMajority(ap);
        warpPast(co, ap);
        co.executeProposal(ap);
        _both(
            "propose, one silent call, by a holder",
            A,
            address(co),
            abi.encodeCall(Chelek.propose, (0, oneCall(address(tok), silent), address(0), 0, noIssue(), keccak256("file")))
        );
        _both(
            "propose, one silent call, by a manager",
            M,
            address(co),
            abi.encodeCall(Chelek.propose, (0, oneCall(address(tok), silent), address(0), 0, noIssue(), keccak256("file")))
        );
        // transferSeats
        _both("transferSeats, 1 seat to a new holder", A, address(co), abi.encodeCall(Chelek.transferSeats, (D, 1)));
        // the hold
        vm.prank(A);
        co.approveSeats(OP, 10);
        _both("holdSeats, 3 seats", OP, address(co), abi.encodeCall(Chelek.holdSeats, (A, 3)));
        vm.prank(OP);
        co.holdSeats(A, 3);
        _both("releaseSeats, 3 seats back to the holder", OP, address(co), abi.encodeCall(Chelek.releaseSeats, (A, A, 3)));
        _both("releaseSeats, 3 seats to a new holder", OP, address(co), abi.encodeCall(Chelek.releaseSeats, (A, D, 3)));
        // finalize: a silent proposal, and an issue affirmed by two that then stands
        uint256 p1 = post(co, A, oneCall(address(tok), silent));
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(D, D, 1, 0);
        vm.prank(A);
        uint256 p2 = co.propose(0, noCalls(), address(tok), 0, issue, keccak256("gift"));
        affirmMajority(p2);
        warpPast(co, p2);
        _both("finalize, a silent proposal", Y, address(co), abi.encodeCall(Chelek.finalize, (p1)));
        _both("finalize, an issue of 2 affirmers, which then stands", Y, address(co), abi.encodeCall(Chelek.finalize, (p2)));
    }
}

/// A read of the succession book starved of gas answers as if no book
/// stood there (the read's failure makes every address its own key); the
/// entry then has a sixty-fourth of what the read was given, and nothing an
/// entry does after that read fits in it. Swept over stipends, every
/// account cold: a former key never acts, a refund never goes to a former
/// payer, a claim never goes to what a former key bound. Each step of the
/// play: the key rotation happens first; every call is made after it, by or
/// for the retired key.
contract GasAcrossStarved is GasAcrossBase {
    address internal A2 = address(0xA2);
    address internal X2 = address(0x1002002);

    function setUp() public {
        setUpGas();
    }

    function _rotate(address from, address to) internal {
        vm.prank(from);
        GaleedSuccessionBook(SUCCESSION).declare(to);
        vm.prank(to);
        GaleedSuccessionBook(SUCCESSION).accede(from);
        assertEq(GaleedSuccessionBook(SUCCESSION).current(from), to);
    }

    function test_starved_aRetiredKeyNeverMovesSeats() public {
        // the edge: what the same call by a holder never rotated needs
        (uint256 edge,) = _least(B, address(co), abi.encodeCall(Chelek.transferSeats, (address(0xD00D), 1)));
        _rotate(A, A2);
        bytes memory data = abi.encodeCall(Chelek.transferSeats, (address(0xD00D), 1));
        uint256 tried;
        for (uint256 s = 0; s <= edge + 20_000; s += 48) {
            (bool ok,) = _go(A, address(co), data, s);
            assertFalse(ok, "a retired key moved seats");
            tried++;
        }
        emit log_named_uint("transferSeats by a retired key: stipends tried", tried);
        emit log_named_uint("transferSeats by a current key: least stipend", edge);
        assertEq(co.seatsOf(A), 10);
    }

    function test_starved_aRetiredKeyNeverBids() public {
        (uint256 edge,) = _least(Y, address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 100, 1, Y, vm.getBlockTimestamp() + LIFE, postedOf(book))));
        _rotate(X, X2);
        bytes memory data = abi.encodeCall(ChelekBook.bid, (address(tok), 100, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book)));
        for (uint256 s = 0; s <= edge + 20_000; s += 48) {
            (bool ok,) = _go(X, address(book), data, s);
            assertFalse(ok, "a retired key bid");
        }
        assertEq(book.bidCount(), 0);
    }

    function test_starved_anUnlockNeverPaysARetiredPayer() public {
        address[] memory signers = new address[](1);
        signers[0] = address(0x5167);
        uint256 until = vm.getBlockTimestamp() + 100;
        vm.prank(X);
        (, uint256 lid) = book.subscribeAcross(address(tok), 1000, 1, X, signers, until);
        _rotate(X, X2);
        vm.warp(until + 1);
        bytes memory data = abi.encodeCall(ChelekBook.unlock, (lid));
        (uint256 edge,) = _least(Y, address(book), data);
        uint256 xBefore = tok.balanceOf(X);
        uint256 paidRight;
        for (uint256 s = 0; s <= edge + 20_000; s += 48) {
            uint256 snap = vm.snapshotState();
            _coolAll();
            vm.prank(Y);
            (bool ok,) = address(book).call{gas: s}(data);
            assertEq(tok.balanceOf(X), xBefore, "the retired payer was paid");
            if (ok) {
                assertEq(tok.balanceOf(X2), 1000);
                paidRight++;
            }
            vm.revertToStateAndDelete(snap);
        }
        assertGt(paidRight, 0);
        emit log_named_uint("unlock: least stipend", edge);
    }

    function test_starved_aClaimNeverGoesWhereARetiredKeyBound() public {
        // A bound FA in setUpBook; A rotates to A2, who binds nothing: the claim goes to A2
        tok.mint(led, 2000);
        co.book(address(tok));
        _rotate(A, A2);
        bytes memory data = abi.encodeCall(Chelek.withdrawFor, (A, address(tok)));
        (uint256 edge,) = _least(Y, address(co), data);
        uint256 paidRight;
        for (uint256 s = 0; s <= edge + 20_000; s += 48) {
            uint256 snap = vm.snapshotState();
            _coolAll();
            vm.prank(Y);
            (bool ok,) = address(co).call{gas: s}(data);
            assertEq(tok.balanceOf(FA), 0, "what the retired key bound was paid");
            assertEq(tok.balanceOf(A), 0, "the retired key was paid");
            if (ok) {
                assertEq(tok.balanceOf(A2), 1000);
                paidRight++;
            }
            vm.revertToStateAndDelete(snap);
        }
        assertGt(paidRight, 0);
        emit log_named_uint("withdrawFor a retired key: least stipend", edge);
    }
}
