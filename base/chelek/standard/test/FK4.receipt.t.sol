// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// FUZZ seat, round 4: one receipt offered at the three kinds of lock and
/// hold a book keeps on the chain of the money. A subscription's lock is
/// paid by the receipt of its own signers; a sale's lock names no signers
/// and no receipt pays it at `collect`; the hold `sellAcross` made is
/// released by the receipt of the bid's signers and pays that lock in the
/// same call; a plain hold is released by its own signers' receipt and
/// pays nothing. Signers' lists run from one to MAX_SIGNERS of ten keys;
/// the receipt is whole or spoilt one of thirteen ways (a bit flipped
/// anywhere, a signature dropped, added, swapped, replaced, over another
/// deal, a byte short or long, its upper-s twin, a bad v, the list
/// rotated, none at all, a neighbour's signature twice). Each entry is
/// tried alone on a copy of the state, and passes exactly where the
/// specification's reading of the receipt says it passes.
contract FK4Receipt is AcrossBase {
    uint256 internal constant NK = 10;
    uint256 internal constant HALF = 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;

    uint256[NK] internal pk;
    address[NK] internal ka;
    address internal STRANGER;
    uint256 internal kStranger;
    address internal PAYEE = address(0x9A77);

    function setUp() public {
        setUpAcross();
        for (uint256 i = 0; i < NK; i++) {
            (ka[i], pk[i]) = makeAddrAndKey(string(abi.encodePacked("fk4 receipt key ", vm.toString(i))));
        }
        (STRANGER, kStranger) = makeAddrAndKey("fk4 receipt stranger");
    }

    struct L {
        address[] a;
        uint256[] k;
    }

    function _list(uint256 seed) internal view returns (L memory l) {
        uint256 n = 1 + seed % 8;
        l.a = new address[](n);
        l.k = new uint256[](n);
        uint256 used;
        uint256 x = seed >> 8;
        for (uint256 i = 0; i < n; i++) {
            uint256 j = x % NK;
            x >>= 4;
            while (used & (uint256(1) << j) != 0) {
                j = (j + 1) % NK;
            }
            used |= uint256(1) << j;
            l.a[i] = ka[j];
            l.k[i] = pk[j];
        }
    }

    function _whole(uint256[] memory keys, bytes32 deal) internal pure returns (bytes[] memory s) {
        s = new bytes[](keys.length);
        for (uint256 i = 0; i < keys.length; i++) {
            s[i] = sig(keys[i], deal);
        }
    }

    function _spoil(bytes[] memory s, uint256 kind, uint256 r, bytes32 deal) internal view returns (bytes[] memory o) {
        uint256 n = s.length;
        uint256 at = n == 0 ? 0 : r % n;
        if (kind == 0 || n == 0) return s;
        if (kind == 1) {
            uint256 bit = (r >> 16) % 520;
            bytes memory g = s[at];
            g[bit / 8] = bytes1(uint8(g[bit / 8]) ^ uint8(uint256(1) << (bit % 8)));
            return s;
        }
        if (kind == 2) {
            o = new bytes[](n - 1);
            uint256 j;
            for (uint256 i = 0; i < n; i++) {
                if (i != at) o[j++] = s[i];
            }
            return o;
        }
        if (kind == 3) {
            o = new bytes[](n + 1);
            uint256 j;
            for (uint256 i = 0; i <= n; i++) {
                o[i] = i == at ? sig(kStranger, deal) : s[j++];
            }
            return o;
        }
        if (kind == 4) {
            if (n < 2) return _spoil(s, 5, r, deal);
            uint256 b = (at + 1 + (r >> 32) % (n - 1)) % n;
            (s[at], s[b]) = (s[b], s[at]);
            return s;
        }
        if (kind == 5) {
            s[at] = sig(kStranger, deal);
            return s;
        }
        if (kind == 6) {
            s[at] = sig(pk[(r >> 40) % NK], keccak256(abi.encode(deal, r)));
            return s;
        }
        if (kind == 7) {
            bytes memory g = s[at];
            bytes memory h = new bytes(64);
            for (uint256 i = 0; i < 64; i++) {
                h[i] = g[i];
            }
            s[at] = h;
            return s;
        }
        if (kind == 8) {
            s[at] = abi.encodePacked(s[at], bytes1(0));
            return s;
        }
        if (kind == 9) {
            bytes memory g = s[at];
            bytes32 rr;
            bytes32 ss;
            assembly ("memory-safe") {
                rr := mload(add(g, 32))
                ss := mload(add(g, 64))
            }
            uint8 v = uint8(g[64]);
            s[at] = abi.encodePacked(rr, bytes32(ORDER - uint256(ss)), v == 27 ? uint8(28) : uint8(27));
            return s;
        }
        if (kind == 10) {
            uint8[4] memory vs = [uint8(0), 1, 29, 0];
            bytes memory g = s[at];
            uint256 w = (r >> 48) % 4;
            g[64] = w == 3 ? bytes1(uint8(g[64]) == 27 ? uint8(28) : uint8(27)) : bytes1(vs[w]);
            return s;
        }
        if (kind == 11) {
            o = new bytes[](n);
            for (uint256 i = 0; i < n; i++) {
                o[i] = s[(i + 1) % n];
            }
            return o;
        }
        if (kind == 12) return new bytes[](0);
        // 13: a neighbour's signature in place of one
        if (n < 2) return _spoil(s, 5, r, deal);
        s[at] = s[(at + 1) % n];
        return s;
    }

    /// The receipt as the specification reads it.
    function _spec(address[] memory list, bytes32 deal, bytes[] memory sigs) internal pure returns (bool) {
        uint256 n = list.length;
        if (n == 0 || sigs.length != n) return false;
        bytes32 dg = specDigest(deal);
        for (uint256 i = 0; i < n; i++) {
            bytes memory g = sigs[i];
            if (g.length != 65) return false;
            bytes32 rr;
            bytes32 ss;
            assembly ("memory-safe") {
                rr := mload(add(g, 32))
                ss := mload(add(g, 64))
            }
            uint8 v = uint8(g[64]);
            if (uint256(ss) > HALF || (v != 27 && v != 28)) return false;
            address got = ecrecover(dg, v, rr, ss);
            if (got == address(0) || got != list[i]) return false;
        }
        return true;
    }

    struct World {
        L subL;
        L bidL;
        L plainL;
        bytes32 subDeal;
        uint256 subLock;
        bytes32 saleDeal;
        uint256 saleHold;
        uint256 saleLock;
        bytes32 plainDeal;
        uint256 plainHold;
        uint256 price;
    }

    function _world(uint256 seed) internal returns (World memory w) {
        w.subL = _list(seed);
        w.bidL = _list(seed >> 64);
        w.plainL = _list(seed >> 128);
        w.price = 1 + (seed >> 192) % 1e9;
        (w.subDeal, w.subLock) = subscribeAs(Y, 1 + (seed >> 200) % 1e9, w.subL.a, now_() + 500);
        uint256 bidId = bidAcrossAs(X, w.price, 3, w.bidL.a, 500);
        approveBook(co, book, A, 2);
        (w.saleDeal, w.saleHold, w.saleLock) = sellAcrossAs(A, bidId, 2, PAYEE);
        approveBook(co, book, B, 1);
        w.plainDeal = keccak256(abi.encode("fk4 plain deal", seed));
        w.plainHold = freezeAs(B, w.plainDeal, Z, 1, w.plainL.a, now_() + 500);
    }

    function testFuzz_fk4_oneReceiptAtEveryLockAndHold(uint256 seed, uint8 target, uint8 kind, uint256 r) public {
        World memory w = _world(seed);
        uint256 t = target % 5;
        bytes32 deal;
        uint256[] memory keys;
        if (t == 0) (deal, keys) = (w.subDeal, w.subL.k);
        else if (t == 1) (deal, keys) = (w.saleDeal, w.bidL.k);
        else if (t == 2) (deal, keys) = (w.plainDeal, w.plainL.k);
        else if (t == 3) (deal, keys) = (w.saleDeal, w.subL.k);
        else (deal, keys) = (keccak256(abi.encode(r)), w.bidL.k);
        bytes[] memory sigs = _spoil(_whole(keys, deal), kind % 14, r, deal);

        uint256 wallet0 = tok.balanceOf(co.wallet());
        uint256 payee0 = tok.balanceOf(PAYEE);
        uint256 book0 = tok.balanceOf(address(book));

        // the subscription's lock
        uint256 snap = vm.snapshotState();
        bool ok = _spec(w.subL.a, w.subDeal, sigs);
        LockV memory k = lockV(book, w.subLock);
        try book.collect(w.subLock, sigs) {
            assertTrue(ok, "a subscription paid on a receipt the specification refuses");
            assertEq(tok.balanceOf(co.wallet()), wallet0 + k.amount, "the subscription paid the wallet");
            assertEq(tok.balanceOf(address(book)), book0 - k.amount);
        } catch (bytes memory err) {
            assertFalse(ok, "a subscription refused a whole receipt");
            assertEq(bytes4(err), ChelekBook.BadReceipt.selector);
        }
        vm.revertToState(snap);

        // the sale's lock: no receipt pays it here
        snap = vm.snapshotState();
        try book.collect(w.saleLock, sigs) {
            fail();
        } catch (bytes memory err) {
            assertEq(bytes4(err), ChelekBook.BadReceipt.selector, "a sale's lock answers BadReceipt");
        }
        assertEq(tok.balanceOf(address(book)), book0);
        vm.revertToState(snap);

        // the sale's hold: the bid's signers, and its release pays the lock
        snap = vm.snapshotState();
        ok = _spec(w.bidL.a, w.saleDeal, sigs);
        uint256 x0 = co.seatsOf(X);
        try book.release(w.saleHold, sigs) {
            assertTrue(ok, "a sale's hold released on a receipt the specification refuses");
            assertEq(tok.balanceOf(PAYEE), payee0 + w.price * 2, "the release paid the payee");
            assertEq(tok.balanceOf(address(book)), book0 - w.price * 2);
            assertEq(co.seatsOf(X), x0 + 2, "the release moved the seats");
            assertFalse(lockV(book, w.saleLock).live, "the lock ended with the release");
        } catch (bytes memory err) {
            assertFalse(ok, "a sale's hold refused a whole receipt");
            assertEq(bytes4(err), ChelekBook.BadReceipt.selector);
            assertTrue(lockV(book, w.saleLock).live);
            assertEq(co.seatsOf(X), x0);
        }
        vm.revertToState(snap);

        // the plain hold: its own signers, and nothing paid
        snap = vm.snapshotState();
        ok = _spec(w.plainL.a, w.plainDeal, sigs);
        uint256 z0 = co.seatsOf(Z);
        try book.release(w.plainHold, sigs) {
            assertTrue(ok, "a plain hold released on a receipt the specification refuses");
            assertEq(co.seatsOf(Z), z0 + 1);
            assertEq(tok.balanceOf(address(book)), book0, "a plain release paid");
        } catch (bytes memory err) {
            assertFalse(ok, "a plain hold refused a whole receipt");
            assertEq(bytes4(err), ChelekBook.BadReceipt.selector);
        }
        vm.revertToState(snap);
    }

    /// The whole receipt of every list passes where it belongs and nowhere else.
    function testFuzz_fk4_wholeReceiptsCrossNothing(uint256 seed) public {
        World memory w = _world(seed);
        bytes[] memory subR = _whole(w.subL.k, w.subDeal);
        bytes[] memory saleR = _whole(w.bidL.k, w.saleDeal);
        bytes[] memory plainR = _whole(w.plainL.k, w.plainDeal);
        uint256 snap = vm.snapshotState();
        // the sale's receipt at the subscription: another deal, refused
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(w.subLock, saleR);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(w.saleLock, saleR);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(w.saleLock, subR);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(w.saleHold, subR);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(w.plainHold, saleR);
        book.collect(w.subLock, subR);
        book.release(w.saleHold, saleR);
        book.release(w.plainHold, plainR);
        assertFalse(lockV(book, w.saleLock).live);
        vm.revertToState(snap);
    }
}
