// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test, console} from "forge-std/Test.sol";
import {AcrossBase} from "./AcrossBase.sol";
import {ProposalsRead} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// Drives a book with bids across chains, sales into them, holds under any
/// deal (the sales' own among them), subscriptions, and every ending in any
/// order and at any second, and records what each call that succeeded did.
contract K4TogetherHandler is Test, ProposalsRead {
    uint256 internal constant ORDER = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;

    Chelek public co;
    ChelekBook public book;
    MockERC20 public tok;
    address[3] internal sellers;
    address[2] internal bidders;
    address[3] internal signers;
    uint256[3] internal keys;

    struct Sale {
        uint256 fid;
        uint256 lid;
        address payee;
        uint256 amount;
        bool released;
        bool thawed;
        bool unlocked;
    }

    Sale[] public sales;
    mapping(uint256 => uint256) public saleOfFreeze; // fid -> index + 1
    mapping(uint256 => uint256) public saleOfLock; // lid -> index + 1
    uint256[] public bids;
    bytes32[] public deals;
    uint256 public freezes;
    uint256 public locks;

    // what must never happen
    uint256 public saleLockCollected;
    uint256 public releaseWithoutPay;
    uint256 public plainReleasePaid;
    uint256 public unlockAfterRelease;
    uint256 public payAfterUnlock;

    // coverage
    uint256 public nRelease;
    uint256 public nPlainRelease;
    uint256 public nUnlock;
    uint256 public nThaw;
    uint256 public nCollectTried;
    uint256 public nSubCollect;

    constructor(
        Chelek c,
        ChelekBook b,
        MockERC20 t,
        address[3] memory s,
        address[2] memory bd,
        address[3] memory sg,
        uint256[3] memory ks
    ) {
        co = c;
        book = b;
        tok = t;
        sellers = s;
        bidders = bd;
        signers = sg;
        keys = ks;
    }

    function saleCount() external view returns (uint256) {
        return sales.length;
    }

    function saleAt(uint256 i) external view returns (Sale memory) {
        return sales[i];
    }

    function _keyOf(address s) internal view returns (uint256) {
        for (uint256 i = 0; i < 3; i++) {
            if (signers[i] == s) return keys[i];
        }
        return 0;
    }

    function _sig(uint256 pk, bytes32 deal) internal view returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, book.receiptDigest(deal));
        if (uint256(s) > ORDER / 2) {
            s = bytes32(ORDER - uint256(s));
            v = v == 27 ? 28 : 27;
        }
        return abi.encodePacked(r, s, v);
    }

    function _receipt(address[] memory list, bytes32 deal) internal view returns (bytes[] memory out) {
        out = new bytes[](list.length);
        for (uint256 i = 0; i < list.length; i++) {
            out[i] = _sig(_keyOf(list[i]), deal);
        }
    }

    function _list(uint256 mask) internal view returns (address[] memory l) {
        mask = (mask % 7) + 1;
        uint256 n;
        for (uint256 i = 0; i < 3; i++) {
            if (mask & (1 << i) != 0) n++;
        }
        l = new address[](n);
        uint256 k;
        for (uint256 i = 0; i < 3; i++) {
            if (mask & (1 << i) != 0) l[k++] = signers[i];
        }
    }

    function _paidOut() internal view returns (uint256[] memory p) {
        p = new uint256[](sales.length);
        for (uint256 i = 0; i < sales.length; i++) {
            p[i] = tok.balanceOf(sales[i].payee);
        }
    }

    // ---- actions ----

    function bidAcross(uint256 who, uint256 price, uint256 seats, uint256 mask, uint256 hold) external {
        address b = bidders[who % 2];
        price = bound(price, 1, 1e6);
        seats = bound(seats, 1, 6);
        hold = bound(hold, 1 hours, 7 days); // the bid's own time; each sale picks its term within it
        vm.prank(b);
        uint256 id = book.bidAcross(address(tok), price, seats, b, _list(mask), vm.getBlockTimestamp() + hold);
        bids.push(id);
    }

    function sellAcross(uint256 who, uint256 which, uint256 n) external {
        if (bids.length == 0) return;
        address s = sellers[who % 3];
        uint256 id = bids[which % bids.length];
        (,,, uint256 price, uint256 left, uint256 bidUntil,) = book.bidOf(id);
        if (left == 0) return;
        n = bound(n, 1, left);
        address payee = address(uint160(0x5A1E0000 + sales.length));
        // the seller's term: any second from the next to the bid's own last
        uint256 now_ = vm.getBlockTimestamp();
        uint256 until = bidUntil > now_ ? now_ + 1 + uint256(keccak256(abi.encode(which, n))) % (bidUntil - now_) : bidUntil;
        vm.prank(s);
        try book.sellAcross(id, n, payee, until) returns (bytes32 deal, uint256 fid, uint256 lid) {
            sales.push(Sale(fid, lid, payee, price * n, false, false, false));
            saleOfFreeze[fid] = sales.length;
            saleOfLock[lid] = sales.length;
            deals.push(deal);
            freezes = fid;
            locks = lid;
        } catch {}
    }

    /// A hold of the seller's own seats under a sale's deal and the sale's signers, or under a deal of its own.
    function freeze(uint256 who, uint256 which, uint256 toWho, uint256 n, uint256 mask, uint256 life) external {
        address s = sellers[who % 3];
        bytes32 deal = deals.length != 0 && which % 3 != 0 ? deals[which % deals.length] : keccak256(abi.encode(which));
        address[] memory list = _list(mask);
        if (deals.length != 0 && which % 3 == 1) {
            uint256 si = saleOfLock[book.lockCount()] ;
            if (si != 0) {
                (,,,, list,,) = book.freezeOf(sales[si - 1].fid);
                deal = deals[deals.length - 1];
            }
        }
        address to = toWho % 3 == 2 ? s : bidders[toWho % 2];
        n = bound(n, 1, 3);
        life = bound(life, 1, 3 days);
        vm.prank(s);
        try book.freeze(deal, to, n, list, block.timestamp + life) returns (uint256 fid) {
            freezes = fid;
        } catch {}
    }

    function subscribe(uint256 amount, uint256 mask, uint256 life) external {
        amount = bound(amount, 1, 1e9);
        life = bound(life, 1, 3 days);
        vm.prank(bidders[1]);
        try book.subscribeAcross(address(tok), amount, 1, bidders[1], _list(mask), block.timestamp + life) returns (
            bytes32, uint256 lid
        ) {
            locks = lid;
        } catch {}
    }

    function release(uint256 which) external {
        uint256 fc = book.freezeCount();
        if (fc == 0) return;
        uint256 fid = (which % fc) + 1;
        (,,, bytes32 deal, address[] memory list,, bool live) = book.freezeOf(fid);
        if (!live) return;
        uint256[] memory before = _paidOut();
        uint256 bookBefore = tok.balanceOf(address(book));
        try book.release(fid, _receipt(list, deal)) {
            uint256 si = saleOfFreeze[fid];
            if (si != 0) {
                Sale storage x = sales[si - 1];
                nRelease++;
                if (x.unlocked) payAfterUnlock++;
                if (tok.balanceOf(x.payee) != before[si - 1] + x.amount) releaseWithoutPay++;
                x.released = true;
            } else {
                nPlainRelease++;
                if (tok.balanceOf(address(book)) != bookBefore) plainReleasePaid++;
            }
        } catch {}
    }

    function thaw(uint256 which) external {
        uint256 fc = book.freezeCount();
        if (fc == 0) return;
        uint256 fid = (which % fc) + 1;
        try book.thaw(fid) {
            nThaw++;
            uint256 si = saleOfFreeze[fid];
            if (si != 0) sales[si - 1].thawed = true;
        } catch {}
    }

    /// `collect` on any lock, with the receipt of the signers its lock names
    /// or, for a sale's lock, with the receipt of the hold's signers and with none.
    function collect(uint256 which, uint256 how) external {
        uint256 lc = book.lockCount();
        if (lc == 0) return;
        uint256 lid = (which % lc) + 1;
        (,,,, bytes32 deal, address[] memory list,,,) = book.lockOf(lid);
        uint256 si = saleOfLock[lid];
        bytes[] memory sigs;
        if (si != 0) {
            nCollectTried++;
            if (how % 2 == 0) {
                (,,,, address[] memory fl,,) = book.freezeOf(sales[si - 1].fid);
                sigs = _receipt(fl, deal);
            } else {
                sigs = new bytes[](0);
            }
        } else {
            sigs = _receipt(list, deal);
        }
        try book.collect(lid, sigs) {
            if (si != 0) saleLockCollected++;
            else nSubCollect++;
        } catch {}
    }

    function unlock(uint256 which) external {
        uint256 lc = book.lockCount();
        if (lc == 0) return;
        uint256 lid = (which % lc) + 1;
        try book.unlock(lid) {
            nUnlock++;
            uint256 si = saleOfLock[lid];
            if (si != 0) {
                if (sales[si - 1].released) unlockAfterRelease++;
                sales[si - 1].unlocked = true;
            }
        } catch {}
    }

    function withdraw(uint256 which) external {
        if (bids.length == 0) return;
        try book.withdraw(bids[which % bids.length]) {} catch {}
    }

    function warp(uint256 dt) external {
        dt = bound(dt, 0, 2 days);
        vm.warp(block.timestamp + dt);
        vm.roll(block.number + 1 + dt / 12);
    }
}

/// On the chain of the money the seats of a sale across chains and their
/// price go together or not at all, whatever the order of the entries, the
/// second, the holds made under the same deal and the subscriptions beside.
contract VulnK4TogetherTest is AcrossBase {
    K4TogetherHandler internal h;

    function setUp() public {
        setUpAcross();
        address[3] memory s = [A, B, C];
        for (uint256 i = 0; i < 3; i++) {
            approveBook(co, book, s[i], 1000);
        }
        h = new K4TogetherHandler(co, book, tok, s, [X, Y], [S1, S2, S3], [k1, k2, k3]);
        targetContract(address(h));
    }

    function invariant_k4_nothingSplit() public view {
        _checkFlags();
    }

    function invariant_k4_eachSale_paidIffReleased() public view {
        _checkSales();
    }

    function invariant_k4_account() public view {
        _checkAccount();
    }

    function _checkFlags() internal view {
        assertEq(h.saleLockCollected(), 0, "a sale's lock collected");
        assertEq(h.releaseWithoutPay(), 0, "a sale's hold released without its price");
        assertEq(h.plainReleasePaid(), 0, "a plain hold paid");
        assertEq(h.unlockAfterRelease(), 0, "a released sale's lock unlocked");
        assertEq(h.payAfterUnlock(), 0, "an unlocked sale's hold released");
    }

    function _checkSales() internal view {
        uint256 n = h.saleCount();
        for (uint256 i = 0; i < n; i++) {
            K4TogetherHandler.Sale memory x = h.saleAt(i);
            assertEq(tok.balanceOf(x.payee), x.released ? x.amount : 0, "payee");
            assertFalse(x.released && x.unlocked, "both ends");
            assertFalse(x.released && x.thawed, "released and thawed");
            (,,,,,,, bool lockLive,) = book.lockOf(x.lid);
            (,,,,,, bool freezeLive) = book.freezeOf(x.fid);
            assertEq(lockLive, !x.released && !x.unlocked, "lock state");
            assertEq(freezeLive, !x.released && !x.thawed, "freeze state");
        }
    }

    /// The book holds exactly what its standing bids escrow and its live locks hold.
    function _checkAccount() internal view {
        uint256 sum;
        uint256 nb = book.bidCount();
        for (uint256 i = 1; i <= nb; i++) {
            (,,, uint256 price, uint256 seats,,) = book.bidOf(i);
            sum += price * seats;
        }
        uint256 nl = book.lockCount();
        for (uint256 i = 1; i <= nl; i++) {
            (,, uint256 amount,,,,, bool live,) = book.lockOf(i);
            if (live) sum += amount;
        }
        assertEq(tok.balanceOf(address(book)), sum, "account");
    }

    /// One long play per seed, every check after every step, and the outcomes reached.
    function testFuzz_k4_play(uint256 seed) public {
        _play(seed);
    }

    /// Four fixed seeds, with the outcomes each reached: the play does not run idle.
    function test_k4_play_coverage() public {
        uint256[6] memory tot;
        for (uint256 s = 1; s <= 4; s++) {
            uint256 snap = vm.snapshotState();
            _play(s * 7919);
            tot[0] += h.saleCount();
            tot[1] += h.nRelease();
            tot[2] += h.nPlainRelease();
            tot[3] += h.nUnlock();
            tot[4] += h.nCollectTried();
            tot[5] += h.nSubCollect();
            vm.revertToState(snap);
        }
        console.log("sales", tot[0]);
        console.log("sale releases (paid)", tot[1]);
        console.log("plain releases", tot[2]);
        console.log("unlocks", tot[3]);
        console.log("sale-lock collects tried (all refused)", tot[4]);
        console.log("subscription collects", tot[5]);
        assertGt(tot[1], 0);
        assertGt(tot[2], 0);
        assertGt(tot[3], 0);
        assertGt(tot[4], 0);
    }

    function _play(uint256 seed) internal {
        h.bidAcross(seed, seed >> 8, seed >> 16, seed >> 24, type(uint256).max); // the first bid stands the longest
        for (uint256 i = 0; i < 120; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, i)));
            uint256 a = r % 12;
            uint256 p = r >> 8;
            uint256 q = r >> 72;
            uint256 t = r >> 136;
            if (a == 0) h.bidAcross(p, q, t, r >> 200, r >> 40);
            else if (a == 1 || a == 2) h.sellAcross(p, q, t);
            else if (a == 3) h.freeze(p, q, t, r >> 200, r >> 40, r >> 100);
            else if (a == 4) h.subscribe(p, q, t);
            else if (a == 5 || a == 6) h.release(p);
            else if (a == 7) h.thaw(p);
            else if (a == 8) h.collect(p, q);
            else if (a == 9) h.unlock(p);
            else if (a == 10) h.warp((r >> 250) % 3 == 0 ? (q % 2 days) : (q % 300));
            else h.withdraw(p);
            _checkFlags();
            _checkSales();
            _checkAccount();
        }
        assertGt(h.saleCount(), 0);
    }
}
