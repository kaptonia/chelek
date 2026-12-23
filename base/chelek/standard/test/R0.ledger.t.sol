// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {MockERC20} from "./MockERC20.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// Every entry of the book, mixed at random with time, the company's
/// proposals, its copies and its holders' keys. The ghost keeps its own model
/// of every bid, lock and hold, predicts each call (whether it is admitted
/// and where each unit of money and each seat goes), and after the call
/// compares the whole world with the prediction: every tracked balance in
/// both tokens, every seat and hold, and every record of the book.
contract R0LedgerHandler is Test {
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;
    address internal constant COPIES = 0x7a6d7d7404ff3b9A0B87A152abd1fA9567DeB000;
    uint256 internal constant ORDER = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
    uint256 internal constant CAP = 36; // the most bids, locks and holds a play makes
    uint8 internal constant SALE = 0;
    uint8 internal constant SUB_PLAIN = 1;
    uint8 internal constant SUB_NAMED = 2;

    Chelek internal co;
    ChelekBook internal book;
    MockERC20[2] internal toks;
    address internal wallet;

    address[3] internal founders;
    address[4] public keyOf; // each buyer's current key
    address[][4] internal oldKeys;
    uint256[4] internal gen;
    address[4] internal signer;
    uint256[4] internal signerKey;
    mapping(address => address) internal outOf; // a seller's payee
    mapping(address => uint8) internal buyerOf; // key -> buyer index + 1
    address[] internal tracked;
    mapping(address => bool) internal isTracked;

    struct GBid {
        bool exists;
        address bidder;
        address payer;
        uint8 t;
        uint256 price;
        uint256 seats;
        uint256 until;
        bool named;
        uint256 posted;
        uint8 buyer;
        bool restoredOnce;
    }

    struct GLock {
        uint8 kind;
        uint8 t;
        uint256 amount;
        address payer;
        address payee;
        uint256 until;
        uint256 bidId;
        uint8 buyer;
        address buyerKey;
        uint256 seats;
        uint256 posted;
        bytes32 deal;
        bool live;
        bool paid;
        bool afterRestore;
    }

    struct GFreeze {
        address seller;
        address to;
        uint256 seats;
        bytes32 deal;
        uint8 signer;
        uint256 until;
        uint256 lockId;
        bool live;
    }

    mapping(uint256 => GBid) public gb;
    mapping(uint256 => GLock) public gl;
    mapping(uint256 => GFreeze) public gf;
    uint256 public nBids;
    uint256 public nLocks;
    uint256 public nFreezes;
    uint256[2] public dust;
    bool public recorded;

    // the prediction of the call under way
    uint256 internal round;
    mapping(uint256 => mapping(uint256 => mapping(address => int256))) internal expMoney;
    mapping(uint256 => mapping(address => int256)) internal expSeats;
    mapping(uint256 => mapping(address => int256)) internal expHeld;
    int256 internal expCount;
    uint256[2][] internal snapMoney;
    uint256[] internal snapSeats;
    uint256[] internal snapHeld;
    uint256[2] internal snapBook;
    uint256 internal snapCount;

    uint256 public violations;
    string public lastViolation;

    // what the play has reached
    uint256 public cPaidRelease;
    uint256 public cRestored;
    uint256 public cResoldPaid;
    uint256 public cPlainMint;
    uint256 public cNamedMintPaid;
    uint256 public cEarlyAfterPosted;
    uint256 public cSellFilled;
    uint256 public cLateReturn;
    uint256 public cNotAlone;
    uint256 public cForeignReceiptRefused;
    uint256 public cRotations;
    uint256 public cCollect;

    constructor(Chelek co_, ChelekBook book_, MockERC20 t0, MockERC20 t1, address[4] memory buyers) {
        co = co_;
        book = book_;
        toks[0] = t0;
        toks[1] = t1;
        wallet = co.wallet();
        founders = [address(0xA11CE), address(0xB0B), address(0xCA11)];
        for (uint256 i = 0; i < 4; i++) {
            keyOf[i] = buyers[i];
            buyerOf[buyers[i]] = uint8(i + 1);
            (signer[i], signerKey[i]) = makeAddrAndKey(string(abi.encodePacked("ledger signer ", vm.toString(i))));
            _track(buyers[i]);
        }
        for (uint256 i = 0; i < 3; i++) {
            _track(founders[i]);
        }
        _track(wallet);
    }

    function _track(address a) internal {
        if (isTracked[a]) return;
        isTracked[a] = true;
        tracked.push(a);
        if (outOf[a] == address(0)) {
            address o = address(uint160(0x9000 + tracked.length));
            outOf[a] = o;
            isTracked[o] = true;
            tracked.push(o);
        }
    }

    function _now() internal view returns (uint256) {
        return vm.getBlockTimestamp();
    }

    function _flag(string memory why) internal {
        violations++;
        lastViolation = why;
    }

    function _current(address a) internal view returns (address) {
        return GaleedSuccessionBook(SUCCESSION).current(a);
    }

    function _free(address a) internal view returns (uint256) {
        (, uint256 h) = co.heldSeats(a, address(book));
        return co.seatsOf(a) - h;
    }

    function _heldByBook(address a) internal view returns (uint256 mine) {
        (mine,) = co.heldSeats(a, address(book));
    }

    /// The sellers: among the founders and each buyer's current key, those
    /// with free seats, by index; the first founder where none has any.
    function _seller(uint256 sel) internal view returns (address) {
        address[7] memory all = [founders[0], founders[1], founders[2], keyOf[0], keyOf[1], keyOf[2], keyOf[3]];
        uint256 m;
        for (uint256 i = 0; i < 7; i++) {
            if (_free(all[i]) != 0) m++;
        }
        if (m == 0) return founders[0];
        uint256 pick = sel % m;
        for (uint256 i = 0; i < 7; i++) {
            if (_free(all[i]) != 0) {
                if (pick == 0) return all[i];
                pick--;
            }
        }
        return founders[0];
    }

    // ------------------------------------------------------------------
    // the prediction
    // ------------------------------------------------------------------

    function _begin() internal {
        round++;
        expCount = 0;
        delete snapMoney;
        delete snapSeats;
        delete snapHeld;
        for (uint256 i = 0; i < tracked.length; i++) {
            address a = tracked[i];
            snapMoney.push([toks[0].balanceOf(a), toks[1].balanceOf(a)]);
            snapSeats.push(co.seatsOf(a));
            snapHeld.push(_heldByBook(a));
        }
        snapBook = [toks[0].balanceOf(address(book)), toks[1].balanceOf(address(book))];
        snapCount = co.seatCount();
    }

    function _money(uint8 t, address from, address to, uint256 amount) internal {
        expMoney[round][t][from] -= int256(amount);
        expMoney[round][t][to] += int256(amount);
    }

    function _seats(address from, address to, uint256 n) internal {
        expSeats[round][from] -= int256(n);
        expSeats[round][to] += int256(n);
    }

    function _end(string memory what) internal {
        for (uint256 i = 0; i < tracked.length; i++) {
            address a = tracked[i];
            for (uint8 t = 0; t < 2; t++) {
                if (int256(toks[t].balanceOf(a)) - int256(snapMoney[i][t]) != expMoney[round][t][a]) {
                    _flag(string(abi.encodePacked(what, ": money of ", vm.toString(a))));
                }
            }
            if (int256(co.seatsOf(a)) - int256(snapSeats[i]) != expSeats[round][a]) {
                _flag(string(abi.encodePacked(what, ": seats of ", vm.toString(a))));
            }
            if (int256(_heldByBook(a)) - int256(snapHeld[i]) != expHeld[round][a]) {
                _flag(string(abi.encodePacked(what, ": hold of ", vm.toString(a))));
            }
        }
        for (uint8 t = 0; t < 2; t++) {
            if (int256(toks[t].balanceOf(address(book))) - int256(snapBook[t]) != expMoney[round][t][address(book)]) {
                _flag(string(abi.encodePacked(what, ": the book's money")));
            }
        }
        if (int256(co.seatCount()) - int256(snapCount) != expCount) _flag(string(abi.encodePacked(what, ": count")));
        _compare(what);
    }

    /// The book's records against the ghost's.
    function _compare(string memory what) internal {
        for (uint256 i = 1; i <= nBids; i++) {
            GBid storage g = gb[i];
            (address bidder,,, uint256 price, uint256 seats, uint256 until,) = book.bidOf(i);
            if (g.exists != (bidder != address(0)) || (g.exists && (seats != g.seats || price != g.price || until != g.until)))
            {
                _flag(string(abi.encodePacked(what, ": bid ", vm.toString(i))));
            }
        }
        for (uint256 i = 1; i <= nLocks; i++) {
            GLock storage g = gl[i];
            (,, uint256 amount,,,,, bool live, bool paid) = book.lockOf(i);
            if (live != g.live || paid != g.paid || amount != g.amount) {
                _flag(string(abi.encodePacked(what, ": lock ", vm.toString(i))));
            }
        }
        for (uint256 i = 1; i <= nFreezes; i++) {
            (,,,,,, bool live) = book.freezeOf(i);
            if (live != gf[i].live) _flag(string(abi.encodePacked(what, ": hold ", vm.toString(i))));
        }
        if (co.seatsOf(address(book)) != 0) _flag("seats in the book's name");
        if (book.bidCount() != nBids || book.lockCount() != nLocks || book.freezeCount() != nFreezes) {
            _flag(string(abi.encodePacked(what, ": counters")));
        }
    }

    function _call(bytes memory data) internal returns (bool ok) {
        (ok,) = address(book).call(data);
    }

    function _check(bool ok, bool want, string memory what) internal {
        if (ok != want) {
            _flag(string(abi.encodePacked(what, ok ? ": admitted against the model" : ": refused against the model")));
        }
    }

    // ------------------------------------------------------------------
    // receipts
    // ------------------------------------------------------------------

    function _sig(uint256 pk, bytes32 deal) internal pure returns (bytes[] memory s) {
        bytes32 domain = keccak256(
            abi.encode(keccak256("EIP712Domain(string name,string version)"), keccak256("chelek.book"), keccak256("1"))
        );
        bytes32 digest = keccak256(
            abi.encodePacked(bytes2(0x1901), domain, keccak256(abi.encode(keccak256("Receipt(bytes32 deal)"), deal)))
        );
        (uint8 v, bytes32 r, bytes32 ss) = vm.sign(pk, digest);
        if (uint256(ss) > ORDER / 2) {
            ss = bytes32(ORDER - uint256(ss));
            v = v == 27 ? 28 : 27;
        }
        s = new bytes[](1);
        s[0] = abi.encodePacked(r, ss, v);
    }

    function _one(address a) internal pure returns (address[] memory r) {
        r = new address[](1);
        r[0] = a;
    }

    /// Zero three times in four; else one or two: the proposals more than
    /// read an order chooses to stand past.
    function _slack(uint256 seed) internal pure returns (uint256) {
        return (seed >> 100) % 4 == 3 ? 1 + (seed >> 102) % 2 : 0;
    }

    // ------------------------------------------------------------------
    // bids
    // ------------------------------------------------------------------

    /// A plain bid names the proposal count its bidder reads, and one bid in
    /// four stands past one or two proposals more; a bid with signers names none.
    function bid(uint256 who, uint256 t, uint256 price, uint256 seats, uint256 life, bool named) public {
        if (nBids >= CAP) return;
        uint8 i = uint8(who % 4);
        address k = keyOf[i];
        uint8 tt = uint8(t % 2);
        uint256 posted = named ? 0 : co.proposalCount() + _slack(who);
        price = bound(price, 1, 50) * 1e15;
        seats = bound(seats, 1, 4);
        life = bound(life, 30 minutes, 2 days);
        uint256 until = _now() + life;
        _begin();
        vm.prank(k);
        bool ok = named
            ? _call(abi.encodeCall(ChelekBook.bidAcross, (address(toks[tt]), price, seats, k, _one(signer[i]), until)))
            : _call(abi.encodeCall(ChelekBook.bid, (address(toks[tt]), price, seats, k, until, posted)));
        _check(ok, true, "bid");
        if (ok) {
            uint256 id = ++nBids;
            gb[id] = GBid(true, k, k, tt, price, seats, until, named, posted, i, false);
            _money(tt, k, address(book), price * seats);
        }
        _end("bid");
    }

    function sell(uint256 who, uint256 t, uint256 n, uint256 pick, uint256 minSel) public {
        address s = _seller(who);
        uint256 free = _free(s);
        if (free == 0 || nBids == 0) return;
        n = bound(n, 1, free);
        uint8 tt = uint8(t % 2);
        uint256 minPrice = minSel % 3 == 0 ? (minSel % 50) * 1e15 : 0;
        uint256 len = (pick % 5) + 1;
        uint256[] memory ids = new uint256[](len);
        for (uint256 j = 0; j < len; j++) {
            uint256 id = ((pick >> (8 * (j + 1))) % nBids) + 1;
            for (uint256 q = 0; q < j; q++) {
                if (ids[q] == id) id = 0; // no candidate twice
            }
            ids[j] = id;
        }
        _sell(s, n, tt, minPrice, ids);
    }

    function _sell(address s, uint256 n, uint8 tt, uint256 minPrice, uint256[] memory ids) internal {
        uint256 len = ids.length;
        uint256 count = co.proposalCount();
        uint256 sold;
        uint256 proceeds;
        uint256[] memory ks = new uint256[](len);
        for (uint256 j = 0; j < len && sold < n; j++) {
            GBid storage g = gb[ids[j]];
            if (
                !g.exists || g.bidder == s || g.t != tt || g.price < minPrice || g.named || _now() > g.until
                    || count > g.posted
            ) continue;
            uint256 k = n - sold;
            if (k > g.seats) k = g.seats;
            ks[j] = k;
            sold += k;
            proceeds += k * g.price;
        }
        bool want = !recorded && sold != 0;
        _begin();
        vm.prank(s);
        bool ok = _call(abi.encodeCall(ChelekBook.sell, (address(toks[tt]), n, minPrice, new address[](0), ids, outOf[s])));
        _check(ok, want, "sell");
        if (ok && want) {
            for (uint256 j = 0; j < len; j++) {
                if (ks[j] == 0) continue;
                GBid storage g = gb[ids[j]];
                g.seats -= ks[j];
                if (g.seats == 0) g.exists = false;
                _seats(s, g.bidder, ks[j]);
            }
            _money(tt, address(book), outOf[s], proceeds);
            cSellFilled++;
        }
        if (!ok && recorded) cNotAlone++;
        _end("sell");
    }

    function sellAcross(uint256 who, uint256 which, uint256 n, uint256 untilSel) public {
        if (nBids == 0 || nLocks >= CAP || nFreezes >= CAP) return;
        address s = _seller(who);
        uint256 free = _free(s);
        if (free == 0) return;
        uint256 id = (which % nBids) + 1;
        GBid storage g = gb[id];
        n = bound(n, 1, free);
        uint256 until;
        if (g.exists && g.until > _now()) {
            until = untilSel % 2 == 0
                ? _now() + bound(untilSel >> 1, 1, 1 hours)
                : _now() + bound(untilSel >> 1, 1, g.until - _now());
            if (until > g.until) until = g.until;
        } else {
            until = _now() + 1 + (untilSel % 1 hours);
        }
        bool want = g.exists && g.named && g.bidder != s && n <= g.seats && until > _now() && until <= g.until;
        _begin();
        vm.prank(s);
        bool ok = _call(abi.encodeCall(ChelekBook.sellAcross, (id, n, outOf[s], until)));
        _check(ok, want, "sellAcross");
        if (ok && want) {
            uint256 lockId = ++nLocks;
            uint256 fid = ++nFreezes;
            bytes32 deal = keccak256(abi.encode(block.chainid, address(book), lockId));
            gl[lockId] = GLock(
                SALE, g.t, g.price * n, g.payer, outOf[s], until, id, g.buyer, g.bidder, n, 0, deal, true, false, g.restoredOnce
            );
            gf[fid] = GFreeze(s, g.bidder, n, deal, g.buyer, until, lockId, true);
            g.seats -= n;
            expHeld[round][s] += int256(n);
        }
        _end("sellAcross");
    }

    function withdraw(uint256 which) public {
        if (nBids == 0) return;
        uint256 id = (which % nBids) + 1;
        GBid storage g = gb[id];
        bool early = _now() <= g.until;
        bool past = co.proposalCount() > g.posted;
        bool want = g.exists && (!early || (!g.named && past));
        address to = _current(g.payer);
        _begin();
        bool ok = _call(abi.encodeCall(ChelekBook.withdraw, (id)));
        _check(ok, want, "withdraw");
        if (ok && want) {
            _money(g.t, address(book), to, g.price * g.seats);
            g.exists = false;
            if (early) cEarlyAfterPosted++;
            else cLateReturn++;
        }
        _end("withdraw");
    }

    // ------------------------------------------------------------------
    // holds
    // ------------------------------------------------------------------

    function freeze(uint256 who, uint256 toSel, uint256 n, uint256 dealSel, uint256 life) public {
        if (nFreezes >= CAP) return;
        address s = _seller(who);
        uint256 free = _free(s);
        if (free == 0) return;
        uint8 j = uint8(toSel % 4);
        address to = keyOf[j];
        if (to == s) return;
        n = bound(n, 1, free);
        bytes32 deal = nLocks != 0 && dealSel % 2 == 0 ? gl[(dealSel >> 1) % nLocks + 1].deal : keccak256(abi.encode(dealSel));
        uint256 until = _now() + bound(life, 1, 1 days);
        _begin();
        vm.prank(s);
        bool ok = _call(abi.encodeCall(ChelekBook.freeze, (deal, to, n, _one(signer[j]), until)));
        _check(ok, true, "freeze");
        if (ok) {
            gf[++nFreezes] = GFreeze(s, to, n, deal, j, until, 0, true);
            expHeld[round][s] += int256(n);
        }
        _end("freeze");
    }

    function release(uint256 which, uint256 whose) public {
        if (nFreezes == 0) return;
        uint256 fid = (which % nFreezes) + 1;
        _release(fid, whose % 3 == 0 ? uint8((whose >> 2) % 4) : gf[fid].signer);
    }

    function _release(uint256 fid, uint8 j) internal {
        GFreeze storage f = gf[fid];
        bool want = f.live && _now() <= f.until && j == f.signer;
        _begin();
        bool ok = _call(abi.encodeCall(ChelekBook.release, (fid, _sig(signerKey[j], f.deal))));
        _check(ok, want, "release");
        if (!ok && j != f.signer && f.live && _now() <= f.until) cForeignReceiptRefused++;
        if (ok && want) {
            f.live = false;
            expHeld[round][f.seller] -= int256(f.seats);
            _seats(f.seller, f.to, f.seats);
            if (f.lockId != 0) {
                GLock storage k = gl[f.lockId];
                if (!k.live) _flag("a hold released over a lock no longer standing");
                k.live = false;
                k.paid = true;
                _money(k.t, address(book), k.payee, k.amount);
                cPaidRelease++;
                if (k.afterRestore) cResoldPaid++;
            }
        }
        _end("release");
    }

    function thaw(uint256 which) public {
        if (nFreezes == 0) return;
        uint256 fid = (which % nFreezes) + 1;
        GFreeze storage f = gf[fid];
        bool want = f.live && _now() > f.until;
        _begin();
        bool ok = _call(abi.encodeCall(ChelekBook.thaw, (fid)));
        _check(ok, want, "thaw");
        if (ok && want) {
            f.live = false;
            expHeld[round][f.seller] -= int256(f.seats);
        }
        _end("thaw");
    }

    // ------------------------------------------------------------------
    // subscriptions
    // ------------------------------------------------------------------

    function subscribe(uint256 who, uint256 t, uint256 price, uint256 seats, uint256 life, bool named) public {
        if (nLocks >= CAP) return;
        uint8 i = uint8(who % 4);
        address k = keyOf[i];
        uint8 tt = uint8(t % 2);
        price = bound(price, 1, 50) * 1e15;
        seats = bound(seats, 1, 3);
        life = bound(life, 30 minutes, 2 days);
        uint256 until = _now() + life;
        // a plain subscription names the count read and one, its minting, and one in four stands past more
        uint256 posted = named ? 0 : co.proposalCount() + 1 + _slack(who);
        _begin();
        vm.prank(k);
        bool ok = named
            ? _call(abi.encodeCall(ChelekBook.subscribeAcross, (address(toks[tt]), price, seats, k, _one(signer[i]), until)))
            : _call(abi.encodeCall(ChelekBook.subscribe, (address(toks[tt]), price, seats, k, until, posted)));
        _check(ok, true, "subscribe");
        if (ok) {
            uint256 lockId = ++nLocks;
            bytes32 deal = keccak256(abi.encode(block.chainid, address(book), lockId));
            gl[lockId] = GLock(
                named ? SUB_NAMED : SUB_PLAIN,
                tt,
                price * seats,
                k,
                wallet,
                until,
                0,
                i,
                k,
                seats,
                posted,
                deal,
                true,
                false,
                false
            );
            _money(tt, k, address(book), price * seats);
        }
        _end("subscribe");
    }

    function collect(uint256 which, uint256 whose) public {
        if (nLocks == 0) return;
        uint256 id = (which % nLocks) + 1;
        _collect(id, whose % 3 == 0 ? uint8((whose >> 2) % 4) : gl[id].buyer);
    }

    function _collect(uint256 id, uint8 j) internal {
        GLock storage k = gl[id];
        bool want = k.kind == SUB_NAMED && k.live && _now() <= k.until && co.standing() == 0 && j == k.buyer;
        _begin();
        bool ok = _call(abi.encodeCall(ChelekBook.collect, (id, _sig(signerKey[j], k.deal))));
        _check(ok, want, "collect");
        if (!ok && k.kind == SUB_NAMED && k.live && _now() <= k.until && j != k.buyer) cForeignReceiptRefused++;
        if (ok && want) {
            k.live = false;
            k.paid = true;
            _money(k.t, address(book), wallet, k.amount);
            cCollect++;
        }
        _end("collect");
    }

    function unlock(uint256 which) public {
        if (nLocks == 0) return;
        uint256 id = (which % nLocks) + 1;
        GLock storage k = gl[id];
        bool early = _now() <= k.until;
        bool past = co.proposalCount() > k.posted;
        bool want = k.live && (!early || (k.kind == SUB_PLAIN && past));
        address to = _current(k.payer);
        _begin();
        bool ok = _call(abi.encodeCall(ChelekBook.unlock, (id)));
        _check(ok, want, "unlock");
        if (ok && want) {
            k.live = false;
            if (k.kind == SALE && gb[k.bidId].exists && _now() <= gb[k.bidId].until) {
                GBid storage g = gb[k.bidId];
                g.seats += k.seats;
                g.restoredOnce = true;
                cRestored++;
            } else {
                _money(k.t, address(book), to, k.amount);
                if (early) cEarlyAfterPosted++;
                else cLateReturn++;
            }
        }
        _end("unlock");
    }

    // ------------------------------------------------------------------
    // the company
    // ------------------------------------------------------------------

    /// Every holder that is a current key affirms; where one is not, the
    /// window runs out instead of waiting on unanimity, and whether the
    /// proposal passes is the company's answer: a finalize tried and undone.
    function _pass(uint256 pid) internal returns (bool passes) {
        for (uint256 i = 0; i < 4; i++) {
            sweep(i);
        }
        address[] memory hs = co.holders();
        bool all = true;
        for (uint256 i = 0; i < hs.length; i++) {
            if (_current(hs[i]) != hs[i]) {
                all = false;
                continue;
            }
            vm.prank(hs[i]);
            co.affirm(pid);
        }
        passes = true;
        if (!all) {
            (,,, uint256 deadline,,,,,,,) = co.proposalOf(pid);
            vm.warp(deadline);
            uint256 snap = vm.snapshotState();
            try co.finalize(pid) {}
            catch {
                passes = false;
            }
            vm.revertToState(snap);
        }
    }

    /// Posted by the first holder that is a current key.
    function _post(Chelek.Call[] memory calls, address token, Chelek.Issue[] memory issue) internal returns (uint256 pid) {
        address[] memory hs = co.holders();
        address poster = hs[0];
        for (uint256 i = 0; i < hs.length; i++) {
            if (_current(hs[i]) == hs[i]) {
                poster = hs[i];
                break;
            }
        }
        vm.prank(poster);
        pid = co.propose(0, calls, token, 0, issue, keccak256("ledger"));
    }

    function mint(uint256 which, uint256 whose) public {
        if (nLocks == 0) return;
        uint256 id = (which % nLocks) + 1;
        GLock storage k = gl[id];
        if (k.kind == SALE) return;
        bool named = k.kind == SUB_NAMED;
        uint8 j = named && whose % 4 == 0 ? uint8((whose >> 2) % 4) : k.buyer;
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(k.buyerKey, address(book), k.seats, 0);
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(
            address(book), 0, abi.encodeCall(ChelekBook.note, (k.deal, named ? _one(signer[k.buyer]) : new address[](0), k.until))
        );
        uint256 pid = _post(calls, address(toks[k.t]), issue);
        bool passes = _pass(pid);
        bytes[] memory sigs = named ? _sig(signerKey[j], k.deal) : new bytes[](0);
        bool inTime = _now() <= k.until;
        uint256 pc = co.proposalCount();
        bool want = named
            ? passes && inTime && j == k.buyer && (k.live || k.paid)
            : passes && inTime && (k.live || k.paid) && !recorded && pc == pid + 1 && pc <= k.posted;
        _begin();
        bool ok = _call(abi.encodeCall(ChelekBook.mint, (pid, sigs)));
        _check(ok, want, "mint");
        if (named && !ok && j != k.buyer && inTime && k.live) cForeignReceiptRefused++;
        if (!named && !ok && recorded) cNotAlone++;
        if (ok && want) {
            if (k.live) {
                k.live = false;
                k.paid = true;
                _money(k.t, address(book), wallet, k.amount);
                if (named) cNamedMintPaid++;
                else cPlainMint++;
            }
            _seats(address(0), k.buyerKey, k.seats);
            expCount += int256(k.seats);
        }
        _end("mint");
    }

    function grow() public {
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(founders[0], founders[0], 1, 0);
        uint256 pid = _post(new Chelek.Call[](0), address(toks[0]), issue);
        _pass(pid);
        _begin();
        try co.executeProposal(pid) {
            _seats(address(0), founders[0], 1);
            expCount = 1;
        } catch {}
        _end("grow");
    }

    function copies(bool strike) public {
        if (strike != recorded) return;
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(
            COPIES,
            0,
            strike
                ? abi.encodeCall(ChelekCopies.strike, (uint256(10)))
                : abi.encodeCall(ChelekCopies.record, (uint256(10), address(0xC0B1)))
        );
        uint256 pid = _post(calls, address(0), new Chelek.Issue[](0));
        _pass(pid);
        _begin();
        try co.executeProposal(pid) {
            recorded = !strike;
        } catch {}
        _end("copies");
    }

    // ------------------------------------------------------------------
    // keys, time, gifts
    // ------------------------------------------------------------------

    /// Buyer `who`'s current key hands its record on to a fresh key, which
    /// binds at the company, is funded, and takes the former key's free seats.
    function rotate(uint256 who) public {
        uint8 i = uint8(who % 4);
        address old = keyOf[i];
        address next = address(uint160(0x30000 + uint256(i) * 0x100 + (++gen[i])));
        vm.prank(old);
        GaleedSuccessionBook(SUCCESSION).declare(next);
        vm.prank(next);
        GaleedSuccessionBook(SUCCESSION).accede(old);
        oldKeys[i].push(old);
        keyOf[i] = next;
        buyerOf[next] = i + 1;
        _track(next);
        vm.startPrank(next);
        co.bindWallet(next, address(0));
        co.acceptFunding(next);
        co.approveSeats(address(book), type(uint256).max);
        for (uint8 t = 0; t < 2; t++) {
            toks[t].approve(address(book), type(uint256).max);
        }
        vm.stopPrank();
        for (uint8 t = 0; t < 2; t++) {
            toks[t].mint(next, 1e24);
        }
        cRotations++;
        sweep(i);
    }

    /// The current key takes every former key's free seats into its own name.
    function sweep(uint256 who) public {
        uint8 i = uint8(who % 4);
        address next = keyOf[i];
        for (uint256 j = 0; j < oldKeys[i].length; j++) {
            address old = oldKeys[i][j];
            uint256 free = _free(old);
            if (free == 0) continue;
            vm.prank(next);
            co.transferSeatsFrom(old, next, free);
        }
    }

    function warp(uint256 dt) public {
        vm.warp(_now() + bound(dt, 1, 3 hours));
    }

    /// Time to the last second of an order, or the one after it.
    function warpToEdge(uint256 which, bool after_) public {
        uint256 u;
        if (which % 2 == 0 && nBids != 0) u = gb[(which >> 1) % nBids + 1].until;
        else if (nLocks != 0) u = gl[(which >> 1) % nLocks + 1].until;
        if (after_) u += 1;
        if (u > _now()) vm.warp(u);
    }

    function donate(uint256 t, uint256 amount) public {
        uint8 tt = uint8(t % 2);
        amount = bound(amount, 1, 1e18);
        toks[tt].mint(address(book), amount);
        dust[tt] += amount;
    }

    // ------------------------------------------------------------------
    // pickers: the same entries, aimed where an outcome waits
    // ------------------------------------------------------------------

    function _nthBid(uint256 which, uint8 mode, address s) internal view returns (uint256) {
        uint256 count = co.proposalCount();
        uint256 m;
        for (uint256 pass = 0; pass < 2; pass++) {
            uint256 pick = m == 0 ? 0 : which % m;
            for (uint256 i = 1; i <= nBids; i++) {
                GBid storage g = gb[i];
                bool hit = g.exists && g.bidder != s && g.seats != 0
                    && (mode == 0
                        ? !g.named && _now() <= g.until && count <= g.posted
                        : mode == 1 ? g.named && _now() < g.until : !g.named && _now() <= g.until && count > g.posted);
                if (!hit) continue;
                if (pass == 0) {
                    m++;
                } else {
                    if (pick == 0) return i;
                    pick--;
                }
            }
            if (m == 0) return 0;
        }
        return 0;
    }

    function _nthLock(uint256 which, uint8 mode) internal view returns (uint256) {
        uint256 count = co.proposalCount();
        uint256 m;
        for (uint256 pass = 0; pass < 2; pass++) {
            uint256 pick = m == 0 ? 0 : which % m;
            for (uint256 i = 1; i <= nLocks; i++) {
                GLock storage k = gl[i];
                if (!k.live) continue;
                bool hit;
                if (mode == 0) hit = _now() > k.until;
                else if (mode == 1) hit = k.kind == SALE && _now() > k.until && gb[k.bidId].exists && _now() <= gb[k.bidId].until;
                else if (mode == 2) hit = k.kind == SALE && k.until >= _now() && k.until < gb[k.bidId].until;
                else if (mode == 3) hit = k.kind != SALE && _now() <= k.until;
                else if (mode == 4) hit = k.kind == SUB_NAMED && _now() <= k.until;
                else if (mode == 5) hit = k.kind == SUB_PLAIN && _now() <= k.until && count > k.posted;
                else hit = k.kind == SUB_PLAIN && _now() <= k.until && count < k.posted;
                if (!hit) continue;
                if (pass == 0) {
                    m++;
                } else {
                    if (pick == 0) return i;
                    pick--;
                }
            }
            if (m == 0) return 0;
        }
        return 0;
    }

    function _nthFreeze(uint256 which) internal view returns (uint256) {
        uint256 m;
        for (uint256 pass = 0; pass < 2; pass++) {
            uint256 pick = m == 0 ? 0 : which % m;
            for (uint256 i = 1; i <= nFreezes; i++) {
                if (!(gf[i].live && _now() <= gf[i].until)) continue;
                if (pass == 0) {
                    m++;
                } else {
                    if (pick == 0) return i;
                    pick--;
                }
            }
            if (m == 0) return 0;
        }
        return 0;
    }

    /// A sale into bids that stand, name no signers and name no fewer proposals than posted.
    function sellLive(uint256 who, uint256 n, uint256 which) public {
        address s = _seller(who);
        uint256 free = _free(s);
        uint256 a = _nthBid(which, 0, s);
        if (free == 0 || a == 0) return;
        uint256 b = _nthBid(which >> 16, 0, s);
        uint256[] memory ids = b == a ? new uint256[](1) : new uint256[](2);
        ids[0] = a;
        if (b != a) ids[1] = b;
        _sell(s, bound(n, 1, free), gb[a].t, 0, ids);
    }

    /// A sale into a bid with signers that stands.
    function sellAcrossLive(uint256 who, uint256 n, uint256 untilSel) public {
        uint256 id = _nthBid(n >> 8, 1, _seller(who));
        if (id != 0) sellAcross(who, id - 1, n, untilSel);
    }

    /// A sale into a bid that a lapsed sale's price went back to.
    function sellAcrossRestored(uint256 who, uint256 n, uint256 untilSel) public {
        address s = _seller(who);
        for (uint256 i = 1; i <= nBids; i++) {
            GBid storage g = gb[i];
            if (g.restoredOnce && g.exists && g.seats != 0 && g.until > _now() && g.bidder != s) {
                return sellAcross(who, i - 1, n, untilSel | 1);
            }
        }
    }

    /// The road to a restored bid resold and paid, from wherever the play
    /// stands: where no restored bid stands, a sale whose bid outlives it is
    /// taken past its last second and restored; a restored bid is then sold
    /// into and released on its receipt in the same step.
    function resellRestored(uint256 who, uint256 n, uint256 untilSel) public {
        address s = _seller(who);
        uint256 id = _restoredBid(s);
        if (id == 0) {
            uint256 k = _nthLock(n, 1);
            if (k == 0) {
                k = _nthLock(n, 2);
                if (k == 0) return;
                vm.warp(gl[k].until + 1);
            }
            unlock(k - 1);
            id = _restoredBid(s);
            if (id == 0) return;
        }
        uint256 free = _free(s);
        if (free == 0) return;
        uint256 m = gb[id].seats < free ? gb[id].seats : free;
        uint256 before = nFreezes;
        sellAcross(who, id - 1, bound(n, 1, m), untilSel | 1);
        if (nFreezes != before) _release(nFreezes, gf[nFreezes].signer);
    }

    function _restoredBid(address s) internal view returns (uint256) {
        for (uint256 i = 1; i <= nBids; i++) {
            GBid storage g = gb[i];
            if (g.restoredOnce && g.exists && g.seats != 0 && g.until > _now() && g.bidder != s) return i;
        }
        return 0;
    }

    /// A lock that stands past its last second.
    function unlockDue(uint256 which) public {
        uint256 id = _nthLock(which, 0);
        if (id != 0) unlock(id - 1);
    }

    /// A sale's lock past its last second whose bid still stands.
    function restoreDue(uint256 which) public {
        uint256 id = _nthLock(which, 1);
        if (id != 0) unlock(id - 1);
    }

    /// Time to the second after a sale's last, while its bid still stands.
    function warpPastSale(uint256 which) public {
        uint256 id = _nthLock(which, 2);
        if (id != 0) vm.warp(gl[id].until + 1);
    }

    /// An order without signers made void by a proposal past its count, returned early.
    function returnVoid(uint256 which) public {
        uint256 id;
        if (which % 2 == 0) {
            id = _nthBid(which >> 1, 2, address(0));
            if (id != 0) withdraw(id - 1);
        } else {
            id = _nthLock(which >> 1, 5);
            if (id != 0) unlock(id - 1);
        }
    }

    /// A subscription that stands, minted; one time in three a plain one
    /// whose count leaves room for a minting posted now.
    function mintLive(uint256 which, uint256 whose) public {
        uint256 id = which % 3 == 0 ? _nthLock(which >> 2, 6) : 0;
        if (id == 0) id = _nthLock(which, 3);
        if (id != 0) mint(id - 1, whose);
    }

    /// A subscription with signers that stands, collected on its own receipt.
    function collectLive(uint256 which) public {
        uint256 id = _nthLock(which, 4);
        if (id != 0) _collect(id, gl[id].buyer);
    }

    /// A subscription with signers that stands, offered another buyer's receipt.
    function collectForeign(uint256 which, uint256 whose) public {
        uint256 id = _nthLock(which, 4);
        if (id != 0) _collect(id, uint8((gl[id].buyer + 1 + whose % 3) % 4));
    }

    /// A hold that stands in its time, released on its own receipt.
    function releaseLive(uint256 which) public {
        uint256 id = _nthFreeze(which);
        if (id != 0) _release(id, gf[id].signer);
    }

    /// The latest hold, released on its own receipt.
    function releaseLatest() public {
        if (nFreezes != 0) _release(nFreezes, gf[nFreezes].signer);
    }

    /// A hold that stands in its time, offered another buyer's receipt.
    function releaseForeign(uint256 which, uint256 whose) public {
        uint256 id = _nthFreeze(which);
        if (id != 0) _release(id, uint8((gf[id].signer + 1 + whose % 3) % 4));
    }

    // ------------------------------------------------------------------
    // the end of a play
    // ------------------------------------------------------------------

    function latest() public view returns (uint256 u) {
        for (uint256 i = 1; i <= nBids; i++) {
            if (gb[i].until > u) u = gb[i].until;
        }
        for (uint256 i = 1; i <= nLocks; i++) {
            if (gl[i].until > u) u = gl[i].until;
        }
        for (uint256 i = 1; i <= nFreezes; i++) {
            if (gf[i].until > u) u = gf[i].until;
        }
    }

    /// Past every last second, everything is thawed, unlocked and withdrawn.
    function drain() public {
        uint256 u = latest();
        if (u >= _now()) vm.warp(u + 1);
        for (uint256 i = 1; i <= nFreezes; i++) {
            if (gf[i].live) thaw(i - 1);
        }
        for (uint256 i = 1; i <= nLocks; i++) {
            if (gl[i].live) unlock(i - 1);
        }
        for (uint256 i = 1; i <= nBids; i++) {
            if (gb[i].exists) withdraw(i - 1);
        }
    }

    function owed(uint8 t) public view returns (uint256 sum) {
        for (uint256 i = 1; i <= nBids; i++) {
            (,, address token, uint256 price, uint256 seats,,) = book.bidOf(i);
            if (token == address(toks[t])) sum += price * seats;
        }
        for (uint256 i = 1; i <= nLocks; i++) {
            (, address token, uint256 amount,,,,, bool live,) = book.lockOf(i);
            if (live && token == address(toks[t])) sum += amount;
        }
    }

    function heldTotal() public view returns (uint256 sum, uint256 ghost) {
        for (uint256 i = 0; i < tracked.length; i++) {
            sum += _heldByBook(tracked[i]);
        }
        for (uint256 i = 1; i <= nFreezes; i++) {
            if (gf[i].live) ghost += gf[i].seats;
        }
    }

    function counters() public view returns (uint256[12] memory c) {
        c = [
            cPaidRelease,
            cRestored,
            cResoldPaid,
            cPlainMint,
            cNamedMintPaid,
            cEarlyAfterPosted,
            cSellFilled,
            cLateReturn,
            cNotAlone,
            cForeignReceiptRefused,
            cRotations,
            cCollect
        ];
    }
}

/// The ledger's invariants under the handler, and a fixed long play that
/// must reach every kind of outcome.
contract R0Ledger is R0Base {
    R0LedgerHandler internal h;

    function setUp() public {
        setUpR0();
        h = new R0LedgerHandler(co, book, tok, tok2, [X, Y, Z, W]);
        // the handler's founders sell through the book; buyers sell once they hold
        address[4] memory bs = [X, Y, Z, W];
        for (uint256 i = 0; i < 4; i++) {
            approveBook(co, book, bs[i], type(uint256).max);
        }
        bytes4[] memory sel = new bytes4[](33);
        sel[32] = R0LedgerHandler.resellRestored.selector;
        sel[31] = R0LedgerHandler.collectForeign.selector;
        sel[19] = R0LedgerHandler.unlockDue.selector;
        sel[20] = R0LedgerHandler.releaseLive.selector;
        sel[21] = R0LedgerHandler.sellAcrossRestored.selector;
        sel[22] = R0LedgerHandler.sellLive.selector;
        sel[23] = R0LedgerHandler.sellAcrossLive.selector;
        sel[24] = R0LedgerHandler.restoreDue.selector;
        sel[25] = R0LedgerHandler.warpPastSale.selector;
        sel[26] = R0LedgerHandler.returnVoid.selector;
        sel[27] = R0LedgerHandler.mintLive.selector;
        sel[28] = R0LedgerHandler.collectLive.selector;
        sel[29] = R0LedgerHandler.releaseLatest.selector;
        sel[30] = R0LedgerHandler.releaseForeign.selector;
        sel[0] = R0LedgerHandler.bid.selector;
        sel[1] = R0LedgerHandler.sell.selector;
        sel[2] = R0LedgerHandler.sellAcross.selector;
        sel[3] = R0LedgerHandler.withdraw.selector;
        sel[4] = R0LedgerHandler.freeze.selector;
        sel[5] = R0LedgerHandler.release.selector;
        sel[6] = R0LedgerHandler.thaw.selector;
        sel[7] = R0LedgerHandler.subscribe.selector;
        sel[8] = R0LedgerHandler.collect.selector;
        sel[9] = R0LedgerHandler.unlock.selector;
        sel[10] = R0LedgerHandler.mint.selector;
        sel[11] = R0LedgerHandler.grow.selector;
        sel[12] = R0LedgerHandler.copies.selector;
        sel[13] = R0LedgerHandler.rotate.selector;
        sel[14] = R0LedgerHandler.warp.selector;
        sel[15] = R0LedgerHandler.warpToEdge.selector;
        sel[16] = R0LedgerHandler.donate.selector;
        sel[17] = R0LedgerHandler.sweep.selector;
        sel[18] = R0LedgerHandler.release.selector;
        targetSelector(FuzzSelector(address(h), sel));
        targetContract(address(h));
    }

    function _books() internal view {
        assertEq(h.violations(), 0, h.lastViolation());
        assertEq(tok.balanceOf(address(book)), h.owed(0) + h.dust(0), "token 0: bids + live locks + dust");
        assertEq(tok2.balanceOf(address(book)), h.owed(1) + h.dust(1), "token 1: bids + live locks + dust");
        (uint256 heldNow, uint256 ghost) = h.heldTotal();
        assertEq(heldNow, ghost, "holds = live freezes");
        assertEq(co.seatsOf(address(book)), 0);
    }

    function invariant_ledger() public view {
        _books();
    }

    function afterInvariant() public {
        h.drain();
        _books();
        assertEq(tok.balanceOf(address(book)), h.dust(0), "drained: token 0");
        assertEq(tok2.balanceOf(address(book)), h.dust(1), "drained: token 1");
        (uint256 heldNow,) = h.heldTotal();
        assertEq(heldNow, 0, "drained: no hold");
    }

    function _step(uint256 seed) internal {
        uint256 op = seed % 100;
        uint256 a = seed >> 8;
        uint256 b = seed >> 64;
        uint256 c = seed >> 128;
        uint256 d = seed >> 192;
        if (op < 5) h.bid(a, b, c, d, c >> 20, false);
        else if (op < 11) h.bid(a, b, c, d, c >> 20, true);
        else if (op < 14) h.sell(a, b, c, d, a >> 30);
        else if (op < 21) h.sellLive(a, b, c);
        else if (op < 24) h.sellAcross(a, b, c, d);
        else if (op < 30) h.sellAcrossLive(a, b, c);
        else if (op < 33) h.sellAcrossRestored(a, b, c);
        else if (op < 35) h.withdraw(a);
        else if (op < 36) h.freeze(a, b, c, d, a >> 40);
        else if (op < 38) h.release(a, b);
        else if (op < 43) h.releaseLive(a);
        else if (op < 45) h.releaseLatest();
        else if (op < 46) h.releaseForeign(a, b);
        else if (op < 48) h.thaw(a);
        else if (op < 51) h.subscribe(a, b, c, d, c >> 20, false);
        else if (op < 54) h.subscribe(a, b, c, d, c >> 20, true);
        else if (op < 55) h.collect(a, b);
        else if (op < 57) h.collectLive(a);
        else if (op < 59) h.unlock(a);
        else if (op < 62) h.unlockDue(a);
        else if (op < 64) h.restoreDue(a);
        else if (op < 66) h.warpPastSale(a);
        else if (op < 68) h.returnVoid(a);
        else if (op < 69) h.mint(a, b);
        else if (op < 73) h.mintLive(a, b);
        else if (op < 75) h.grow();
        else if (op < 78) {
            if (h.recorded() || op == 77) h.copies(h.recorded());
        } else if (op < 80) h.rotate(a);
        else if (op < 84) h.warp(a % 1 hours);
        else if (op < 87) h.releaseForeign(a, b);
        else if (op < 90) h.collectForeign(a, b);
        else if (op < 92) h.warpToEdge(a, b % 2 == 0);
        else if (op < 93) h.donate(a, b);
        else if (op < 95) h.sweep(a);
        else if (op < 97) h.releaseLive(a);
        else h.resellRestored(a, b, c);
    }

    /// A fixed play: every step checked, then everything drained, and every
    /// kind of outcome reached at least once. R0_LEDGER_STEPS lengthens it.
    function test_fixedPlay_everyOutcomeReached_andDrainedToZero() public {
        uint256 steps = vm.envOr("R0_LEDGER_STEPS", uint256(220));
        uint256 seed = vm.envOr("R0_LEDGER_SEED", uint256(0x0b00c));
        for (uint256 i = 0; i < steps; i++) {
            seed = uint256(keccak256(abi.encode(seed, i)));
            _step(seed);
            _books();
        }
        afterInvariant();
        uint256[12] memory c = h.counters();
        string[12] memory names = [
            "release paid a sale",
            "a sale's price restored to its bid",
            "a restored bid resold and paid",
            "an unsigned subscription minted",
            "a signed subscription paid by its minting",
            "an early return after a proposal past the count",
            "an unsigned sale filled",
            "a return after until",
            "a NotAlone refusal",
            "another buyer's receipt refused",
            "a key rotated",
            "a collect"
        ];
        for (uint256 i = 0; i < 12; i++) {
            emit log_named_uint(names[i], c[i]);
        }
        emit log_named_uint("bids", h.nBids());
        emit log_named_uint("locks", h.nLocks());
        emit log_named_uint("holds", h.nFreezes());
        for (uint256 i = 0; i < 12; i++) {
            assertGt(c[i], 0, names[i]);
        }
    }
}
