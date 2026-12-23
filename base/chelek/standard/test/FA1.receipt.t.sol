// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// FUZZ seat, round a1: the receipt under random lists and random damage.
/// A list of one to eight signers in a random order; the receipt is the
/// list's signatures of the deal in that order, then damaged one way at
/// random. It passes if and only if it is undamaged: each named signer one
/// lawful signature of this deal, in the list's order. Read through
/// `collect` (a subscription's own list), `release` (a hold's list) and
/// `mint` (a note's list).
contract FA1Receipt is R0Base {
    uint256[8] internal pks;
    address[8] internal who;
    uint256 internal constant KINDS = 13;

    function setUp() public {
        setUpR0();
        for (uint256 i = 0; i < 8; i++) {
            (who[i], pks[i]) = makeAddrAndKey(string(abi.encodePacked("fa1 signer ", vm.toString(i))));
        }
    }

    /// `n` distinct signers out of eight, in an order drawn from `perm`.
    function _list(uint256 n, uint256 perm) internal view returns (address[] memory l, uint256[] memory k) {
        uint256[8] memory idx = [uint256(0), 1, 2, 3, 4, 5, 6, 7];
        for (uint256 i = 7; i > 0; i--) {
            uint256 j = uint256(keccak256(abi.encode(perm, i))) % (i + 1);
            (idx[i], idx[j]) = (idx[j], idx[i]);
        }
        l = new address[](n);
        k = new uint256[](n);
        for (uint256 i = 0; i < n; i++) {
            l[i] = who[idx[i]];
            k[i] = pks[idx[i]];
        }
    }

    /// A signer of the eight that the list leaves out, or a fresh key where it names all eight.
    function _outsider(address[] memory l) internal returns (uint256) {
        for (uint256 i = 0; i < 8; i++) {
            bool named;
            for (uint256 j = 0; j < l.length; j++) {
                if (l[j] == who[i]) named = true;
            }
            if (!named) return pks[i];
        }
        (, uint256 pk) = makeAddrAndKey("fa1 outsider");
        return pk;
    }

    function _sigs(uint256[] memory k, bytes32 deal) internal pure returns (bytes[] memory s) {
        s = new bytes[](k.length);
        for (uint256 i = 0; i < k.length; i++) {
            s[i] = sig(k[i], deal);
        }
    }

    /// Damages the receipt one way; answers whether it should still pass.
    function _damage(bytes[] memory s, address[] memory l, uint256[] memory k, bytes32 deal, uint256 kind, uint256 where, uint256 bit)
        internal
        returns (bytes[] memory out, bool want)
    {
        uint256 n = s.length;
        uint256 i = where % n;
        out = s;
        want = false;
        if (kind == 0) {
            want = true;
        } else if (kind == 1) {
            // one bit of one signature
            bytes memory b = out[i];
            uint256 at = bit % 520;
            b[at / 8] = bytes1(uint8(b[at / 8]) ^ uint8(1 << (at % 8)));
        } else if (kind == 2) {
            // two signatures change places; one signer has no other place
            if (n < 2) return (out, true);
            uint256 j = (i + 1 + (bit % (n - 1))) % n;
            (out[i], out[j]) = (out[j], out[i]);
        } else if (kind == 3) {
            // one signature short
            out = new bytes[](n - 1);
            for (uint256 m = 0; m < n - 1; m++) {
                out[m] = s[m < i ? m : m + 1];
            }
        } else if (kind == 4) {
            // one signature more, by a signer the list leaves out
            out = new bytes[](n + 1);
            for (uint256 m = 0; m < n; m++) {
                out[m] = s[m];
            }
            out[n] = sig(_outsider(l), deal);
        } else if (kind == 5) {
            // the same signature with s in the upper half
            bytes memory b = out[i];
            bytes32 r_;
            bytes32 s_;
            assembly ("memory-safe") {
                r_ := mload(add(b, 32))
                s_ := mload(add(b, 64))
            }
            uint8 v = uint8(b[64]);
            out[i] = abi.encodePacked(r_, bytes32(ORDER - uint256(s_)), v == 27 ? uint8(28) : uint8(27));
        } else if (kind == 6) {
            // one signature of another deal
            out[i] = sig(k[i], keccak256(abi.encode(deal, bit)));
        } else if (kind == 7) {
            // one signature by a signer the list leaves out
            out[i] = sig(_outsider(l), deal);
        } else if (kind == 8) {
            // one signature cut to 64 bytes
            bytes memory b = out[i];
            bytes memory c = new bytes(64);
            for (uint256 m = 0; m < 64; m++) {
                c[m] = b[m];
            }
            out[i] = c;
        } else if (kind == 9) {
            // one signature with a byte appended
            out[i] = abi.encodePacked(out[i], bytes1(uint8(bit)));
        } else if (kind == 10) {
            // v written as 0 or 1
            bytes memory b = out[i];
            b[64] = bytes1(uint8(b[64]) - 27);
        } else if (kind == 11) {
            // a signer's signature stands twice, another's not at all
            if (n < 2) return (out, true);
            uint256 j = (i + 1) % n;
            out[j] = out[i];
        } else {
            // no signatures at all
            out = new bytes[](0);
        }
    }

    function _bounded(uint8 n_, uint8 kind_) internal pure returns (uint256 n, uint256 kind) {
        n = bound(n_, 1, 8);
        kind = uint256(kind_) % KINDS;
    }

    function _expect(bool ok, bytes memory ret, bool want, string memory where) internal pure {
        assertEq(ok, want, where);
        if (!ok) {
            assertEq(ret.length, 4, "a selector");
            assertEq(bytes4(ret), ChelekBook.BadReceipt.selector, "BadReceipt");
        }
    }

    function testFuzz_collect_passesIffUndamaged(uint8 n_, uint256 perm, uint8 kind_, uint256 where, uint256 bit) public {
        (uint256 n, uint256 kind) = _bounded(n_, kind_);
        (address[] memory l, uint256[] memory k) = _list(n, perm);
        (bytes32 deal, uint256 lockId) = subscribeAs(X, 3, 2, l, now_() + 1000);
        (bytes[] memory s, bool want) = _damage(_sigs(k, deal), l, k, deal, kind, where, bit);
        uint256 w0 = bal(co.wallet());
        vm.prank(T);
        (bool ok, bytes memory ret) = address(book).call(abi.encodeCall(ChelekBook.collect, (lockId, s)));
        _expect(ok, ret, want, "collect");
        assertEq(bal(co.wallet()) - w0, ok ? 6 : 0, "wallet paid iff passed");
        assertEq(lockV(book, lockId).live, !ok);
    }

    function testFuzz_release_passesIffUndamaged(uint8 n_, uint256 perm, uint8 kind_, uint256 where, uint256 bit) public {
        (uint256 n, uint256 kind) = _bounded(n_, kind_);
        (address[] memory l, uint256[] memory k) = _list(n, perm);
        bytes32 deal = keccak256(abi.encode("fa1 deal", perm));
        vm.prank(A);
        uint256 fid = book.freeze(deal, X, 2, l, now_() + 1000);
        (bytes[] memory s, bool want) = _damage(_sigs(k, deal), l, k, deal, kind, where, bit);
        uint256 x0 = co.seatsOf(X);
        vm.prank(T);
        (bool ok, bytes memory ret) = address(book).call(abi.encodeCall(ChelekBook.release, (fid, s)));
        _expect(ok, ret, want, "release");
        assertEq(co.seatsOf(X) - x0, ok ? 2 : 0, "seats moved iff passed");
    }

    /// The note's list on a chain that holds no lock for the deal: the
    /// minting fires on the note's receipt alone.
    function testFuzz_mintNote_passesIffUndamaged(uint8 n_, uint256 perm, uint8 kind_, uint256 where, uint256 bit) public {
        (uint256 n, uint256 kind) = _bounded(n_, kind_);
        (address[] memory l, uint256[] memory k) = _list(n, perm);
        bytes32 deal = keccak256(abi.encode("fa1 foreign deal", perm));
        uint256 until = now_() + 30 days;
        uint256 pid = postMint(X, 1, deal, l, until);
        passAndFinalize(co, pid);
        (bytes[] memory s, bool want) = _damage(_sigs(k, deal), l, k, deal, kind, where, bit);
        uint256 x0 = co.seatsOf(X);
        vm.prank(T);
        (bool ok, bytes memory ret) = address(book).call(abi.encodeCall(ChelekBook.mint, (pid, s)));
        _expect(ok, ret, want, "mint");
        assertEq(co.seatsOf(X) - x0, ok ? 1 : 0, "minted iff passed");
    }

    /// A note may name the zero address (a note's list is the table's, not
    /// written by `_newSet`); a signature that recovers nothing is no
    /// receipt of it.
    function test_mintNote_zeroSigner_isNotSignedByAGarbageSignature() public {
        address[] memory l = new address[](1);
        bytes32 deal = keccak256("fa1 zero signer");
        uint256 pid = postMint(X, 1, deal, l, now_() + 30 days);
        passAndFinalize(co, pid);
        bytes[] memory s = new bytes[](1);
        // r = 0 recovers nothing
        s[0] = abi.encodePacked(bytes32(0), bytes32(uint256(1)), uint8(27));
        vm.prank(T);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, s);
    }

    /// The receipt of one deal is no receipt of another, whatever the list:
    /// a subscription's receipt cannot pay a second subscription with the
    /// same signers.
    function testFuzz_receiptOfOneDeal_paysNoOther(uint8 n_, uint256 perm) public {
        uint256 n = bound(n_, 1, 8);
        (address[] memory l, uint256[] memory k) = _list(n, perm);
        (bytes32 d1,) = subscribeAs(X, 3, 2, l, now_() + 1000);
        (, uint256 lock2) = subscribeAs(Y, 3, 2, l, now_() + 1000);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lock2, _sigs(k, d1));
    }
}
