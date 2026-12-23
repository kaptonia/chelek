// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {AcrossBase} from "./AcrossBase.sol";
import {ProposalsRead} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// VULN k5: the book under keys that change at random. Four buyers trade
/// through every money entry of the book (standing bids, bids across
/// chains, subscriptions, auctions across chains) from their current key,
/// and at any step one of them hands its record to a fresh key at the
/// family's succession book. Every step of a former key is taken after it
/// retired. The invariants: a retired key's balance never moves again (the
/// book pays refunds, withdrawals and unlocks to the current key and pulls
/// from nobody but the caller), no entry admits a retired key, the book
/// holds exactly what it owes, and no token is made or lost.
contract K5KeysHandler is Test, ProposalsRead {
    ChelekBook internal book;
    Chelek internal co;
    MockERC20 internal tok;
    GaleedSuccessionBook internal sb;
    address internal constant OUT = address(0x7777);
    address internal A;
    address internal B;

    address[4] internal cur;
    address[] public keys; // every buyer key ever used
    mapping(address => bool) public retired;
    mapping(address => uint256) public snap;
    uint256 public retiredCount;
    uint256 internal fresh = 0x5000;
    uint256 public minted;

    uint256[3] internal pk;
    address[3] internal sg;

    bool public violated;
    string public why;
    uint256 public calls;

    constructor(
        ChelekBook book_,
        Chelek co_,
        MockERC20 tok_,
        address a,
        address b,
        address[4] memory buyers,
        uint256[3] memory pks,
        address[3] memory sgs
    ) {
        book = book_;
        co = co_;
        tok = tok_;
        sb = GaleedSuccessionBook(0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c);
        A = a;
        B = b;
        for (uint256 i = 0; i < 4; i++) {
            cur[i] = buyers[i];
            keys.push(buyers[i]);
        }
        pk = pks;
        sg = sgs;
    }

    function keyCount() external view returns (uint256) {
        return keys.length;
    }

    function _flag(string memory w) internal {
        violated = true;
        why = w;
    }

    function _sig(uint256 k, bytes32 deal) internal view returns (bytes memory) {
        bytes32 dom = keccak256(
            abi.encode(keccak256("EIP712Domain(string name,string version)"), keccak256("chelek.book"), keccak256("1"))
        );
        bytes32 dg = keccak256(abi.encodePacked(bytes2(0x1901), dom, keccak256(abi.encode(keccak256("Receipt(bytes32 deal)"), deal))));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(k, dg);
        if (uint256(s) > 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0) {
            s = bytes32(0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141 - uint256(s));
            v = v == 27 ? 28 : 27;
        }
        return abi.encodePacked(r, s, v);
    }

    /// The receipt of `deal` by `list`, each signer one of the three keys made here.
    function _receipt(address[] memory list, bytes32 deal) internal view returns (bytes[] memory sigs) {
        sigs = new bytes[](list.length);
        for (uint256 i = 0; i < list.length; i++) {
            for (uint256 j = 0; j < 3; j++) {
                if (list[i] == sg[j]) sigs[i] = _sig(pk[j], deal);
            }
        }
    }

    function _one(uint256 seed) internal view returns (address[] memory l) {
        l = new address[](1);
        l[0] = sg[seed % 3];
    }

    // ---- keys ----

    function rotate(uint256 who) external {
        calls++;
        if (retiredCount >= 12) return;
        uint256 i = who % 4;
        address old = cur[i];
        address nk = address(uint160(++fresh));
        vm.prank(old);
        sb.declare(nk);
        vm.prank(nk);
        sb.accede(old);
        retired[old] = true;
        retiredCount++;
        snap[old] = tok.balanceOf(old);
        cur[i] = nk;
        keys.push(nk);
        vm.startPrank(nk);
        co.bindWallet(nk, address(0));
        co.acceptFunding(nk);
        tok.approve(address(book), type(uint256).max);
        vm.stopPrank();
        tok.mint(nk, 1e24);
        minted += 1e24;
        // the former key is refused at once
        vm.prank(old);
        try book.bid(address(tok), 1, 1, old, vm.getBlockTimestamp() + 400 days, postedOf(book)) {
            _flag("a retired key placed a bid");
        } catch {}
        vm.prank(old);
        try book.subscribeAcross(address(tok), 1, 1, old, _one(0), block.timestamp + 10) {
            _flag("a retired key subscribed");
        } catch {}
        // the current key cannot spend the former key's allowance
        vm.prank(nk);
        try book.bid(address(tok), 1, 1, old, vm.getBlockTimestamp() + 400 days, postedOf(book)) {
            _flag("the current key spent the former key's allowance");
        } catch {}
    }

    // ---- buyers ----

    function bid(uint256 who, uint256 price, uint256 seats) external {
        calls++;
        address k = cur[who % 4];
        vm.prank(k);
        try book.bid(address(tok), bound(price, 1, 1e6), bound(seats, 1, 5), k, block.timestamp + 1 + price % 4000, postedOf(book)) {} catch {}
    }

    function bidAcross(uint256 who, uint256 price, uint256 seats, uint256 s, uint256 hold) external {
        calls++;
        address k = cur[who % 4];
        vm.prank(k);
        try book.bidAcross(address(tok), bound(price, 1, 1e6), bound(seats, 1, 5), k, _one(s), vm.getBlockTimestamp() + bound(hold, 1, 4000)) {}
        catch {}
    }

    function subscribe(uint256 who, uint256 amount, uint256 s, uint256 span) external {
        calls++;
        address k = cur[who % 4];
        address[] memory signers = s % 3 == 0 ? new address[](0) : _one(s);
        uint256 until = block.timestamp + bound(span, 1, 4000);
        uint256 posted = postedOf(book) + 1;
        vm.prank(k);
        if (signers.length == 0) {
            try book.subscribe(address(tok), bound(amount, 1, 1e9), 1, k, until, posted) {} catch {}
        } else {
            try book.subscribeAcross(address(tok), bound(amount, 1, 1e9), 1, k, signers, until) {} catch {}
        }
    }

    function withdraw(uint256 seed) external {
        calls++;
        uint256 n = book.bidCount();
        if (n == 0) return;
        try book.withdraw(seed % n + 1) {} catch {}
    }

    // ---- sellers ----

    function sell(bool a, uint256 n, uint256 seed) external {
        calls++;
        uint256 c = book.bidCount();
        if (c == 0) return;
        uint256[] memory ids = new uint256[](1);
        ids[0] = seed % c + 1;
        vm.prank(a ? A : B);
        try book.sell(address(tok), bound(n, 1, 3), 0, new address[](0), ids, OUT) {} catch {}
    }

    function sellAcross(bool a, uint256 n, uint256 seed) external {
        calls++;
        uint256 c = book.bidCount();
        if (c == 0) return;
        (,,,,, uint256 until,) = book.bidOf(seed % c + 1);
        vm.prank(a ? A : B);
        try book.sellAcross(seed % c + 1, bound(n, 1, 3), OUT, until) {} catch {}
    }

    function release(uint256 seed) external {
        calls++;
        uint256 n = book.freezeCount();
        if (n == 0) return;
        uint256 f = seed % n + 1;
        (,,, bytes32 deal, address[] memory list,,) = book.freezeOf(f);
        try book.release(f, _receipt(list, deal)) {} catch {}
    }

    function thaw(uint256 seed) external {
        calls++;
        uint256 n = book.freezeCount();
        if (n == 0) return;
        try book.thaw(seed % n + 1) {} catch {}
    }

    function collect(uint256 seed) external {
        calls++;
        uint256 n = book.lockCount();
        if (n == 0) return;
        uint256 k = seed % n + 1;
        (,,,, bytes32 deal, address[] memory list,,,) = book.lockOf(k);
        if (list.length == 0) {
            // a lock that names no signers: a sale's, or a subscription with none; no receipt collects it
            address[] memory one = _one(seed);
            try book.collect(k, _receipt(one, deal)) {
                _flag("a lock with no signers was collected");
            } catch {}
            return;
        }
        try book.collect(k, _receipt(list, deal)) {} catch {}
    }

    function unlock(uint256 seed) external {
        calls++;
        uint256 n = book.lockCount();
        if (n == 0) return;
        try book.unlock(seed % n + 1) {} catch {}
    }

    // ---- time ----

    function warp(uint16 secs) external {
        calls++;
        vm.warp(block.timestamp + secs);
    }

    function roll(uint8 blocks) external {
        calls++;
        vm.roll(block.number + uint256(blocks % 10) + 1);
    }

}

contract VulnK5KeysStateful is AcrossBase {
    K5KeysHandler internal h;
    uint256 internal supply0;

    function setUp() public {
        setUpAcross();
        putFamily();
        approveBook(co, book, A, 1e9);
        approveBook(co, book, B, 1e9);
        address[4] memory buyers = [X, Y, Z, W];
        h = new K5KeysHandler(book, co, tok, A, B, buyers, [k1, k2, k3], [S1, S2, S3]);
        supply0 = _sum();
        targetContract(address(h));
    }

    function _sum() internal view returns (uint256 s) {
        uint256 n = h.keyCount();
        for (uint256 i = 0; i < n; i++) {
            s += tok.balanceOf(h.keys(i));
        }
        s += tok.balanceOf(address(book)) + tok.balanceOf(OUT) + tok.balanceOf(co.wallet());
    }

    function invariant_k5_noEntryAdmitsARetiredKey_andNoSaleLockIsCollected() public view {
        assertFalse(h.violated(), h.why());
    }

    function invariant_k5_retiredKeysBalanceNeverMoves() public view {
        uint256 n = h.keyCount();
        for (uint256 i = 0; i < n; i++) {
            address k = h.keys(i);
            if (h.retired(k)) assertEq(tok.balanceOf(k), h.snap(k), "a retired key's balance moved");
        }
    }

    function invariant_k5_bookHoldsExactlyWhatItOwes() public view {
        assertEq(tok.balanceOf(address(book)), owed(), "the account");
    }

    function invariant_k5_noTokenMadeOrLost() public view {
        assertEq(_sum(), supply0 + h.minted(), "conservation");
    }

    function invariant_k5_bookHoldsOnlyLiveHolds() public view {
        address[2] memory sellers = [A, B];
        uint256 nf = book.freezeCount();
        for (uint256 s = 0; s < 2; s++) {
            uint256 sum;
            for (uint256 f = 1; f <= nf; f++) {
                (address seller,, uint256 seats,,,, bool live) = book.freezeOf(f);
                if (live && seller == sellers[s]) sum += seats;
            }
            (uint256 mine,) = co.heldSeats(sellers[s], address(book));
            assertEq(mine, sum);
        }
    }

    /// After every run: far past every last second, everything ends by
    /// anyone's call and the current keys of the records, and the book is
    /// left with nothing; no retired key received anything on the way.
    function afterInvariant() public {
        vm.warp(vm.getBlockTimestamp() + 1e7);
        uint256 nb = book.bidCount();
        for (uint256 i = 1; i <= nb; i++) {
            (address bidder,,,,,,) = book.bidOf(i);
            if (bidder != address(0)) book.withdraw(i);
        }
        uint256 nl = book.lockCount();
        for (uint256 k = 1; k <= nl; k++) {
            (,,,,,,, bool live,) = book.lockOf(k);
            if (live) book.unlock(k);
        }
        uint256 nf = book.freezeCount();
        for (uint256 f = 1; f <= nf; f++) {
            (,,,,,, bool live) = book.freezeOf(f);
            if (live) book.thaw(f);
        }
        assertEq(tok.balanceOf(address(book)), 0, "nothing stays in the book");
        (uint256 ma,) = co.heldSeats(A, address(book));
        (uint256 mb,) = co.heldSeats(B, address(book));
        assertEq(ma + mb, 0, "nothing stays on hold");
        invariant_k5_retiredKeysBalanceNeverMoves();
        invariant_k5_noTokenMadeOrLost();
    }

    function test_k5_keysStateful_coverage() public {
        h.rotate(0);
        h.bidAcross(1, 100, 3, 0, 100);
        h.sellAcross(true, 2, 0);
        h.rotate(1);
        h.release(0);
        h.subscribe(1, 500, 1, 50);
        h.rotate(1);
        h.warp(200);
        h.unlock(1);
        h.subscribe(2, 50, 0, 3000);
        h.bid(2, 50, 3);
        h.rotate(2);
        h.warp(3000);
        h.unlock(2);
        h.withdraw(0);
        h.withdraw(1);
        invariant_k5_noEntryAdmitsARetiredKey_andNoSaleLockIsCollected();
        invariant_k5_retiredKeysBalanceNeverMoves();
        invariant_k5_bookHoldsExactlyWhatItOwes();
        invariant_k5_noTokenMadeOrLost();
        invariant_k5_bookHoldsOnlyLiveHolds();
        assertEq(h.retiredCount(), 4);
    }
}
