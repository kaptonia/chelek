// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// The book's receipt check, exposed: the same `_receipt` the compiled book
/// runs, so that a fuzzer can put every shape of list and signatures to it
/// without a lock to spend.
contract ReceiptProbe is ChelekBook {
    function check(bytes32 deal, address[] memory signers, bytes[] calldata sigs) external view {
        _receipt(deal, signers, sigs);
    }
}

/// FUZZ seat, round 1: the receipt passes if and only if every named signer
/// has one conforming signature over this deal, in the list's order (book
/// document s5; revision s1.2.3). Each case builds a good receipt over a
/// random deal for a random list of 1 to MAX_SIGNERS keys and then spoils it
/// one way or none; the oracle is the construction (only the unspoilt one
/// passes) and, beside it, a model written from the document's words.
contract FK1Receipt is AcrossBase {
    uint256 internal constant HALF = 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;

    ReceiptProbe internal probe;

    uint256 public seenPass;
    uint256 public seenFail;

    function setUp() public {
        setUpAcross();
        probe = new ReceiptProbe();
    }

    function _key(uint256 seed, uint256 i) internal pure returns (uint256) {
        return uint256(keccak256(abi.encode("fk1 receipt key", seed, i))) % (ORDER - 1) + 1;
    }

    function _signLow(uint256 pk, bytes32 digest) internal pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, digest);
        if (uint256(s) > HALF) {
            s = bytes32(ORDER - uint256(s));
            v = v == 27 ? 28 : 27;
        }
        return abi.encodePacked(r, s, v);
    }

    /// The document's words, read independently: as many signatures as
    /// signers, at least one signer, each 65 bytes r || s || v, s at most
    /// half the order, v 27 or 28, recovering exactly the signer of its place.
    function _model(bytes32 deal, address[] memory signers, bytes[] memory sigs) internal pure returns (bool) {
        if (signers.length == 0 || sigs.length != signers.length) return false;
        bytes32 digest = specDigest(deal);
        for (uint256 i = 0; i < sigs.length; i++) {
            bytes memory g = sigs[i];
            if (g.length != 65) return false;
            bytes32 r;
            bytes32 s;
            uint8 v;
            assembly {
                r := mload(add(g, 32))
                s := mload(add(g, 64))
                v := byte(0, mload(add(g, 96)))
            }
            if (uint256(s) > HALF || (v != 27 && v != 28)) return false;
            address got = ecrecover(digest, v, r, s);
            if (got == address(0) || got != signers[i]) return false;
        }
        return true;
    }

    struct Case {
        bytes32 deal;
        address[] signers;
        uint256[] keys;
        bytes[] sigs;
        bool want; // by construction
    }

    function _build(uint256 seed, uint8 nIn) internal pure returns (Case memory c) {
        uint256 n = 1 + uint256(nIn) % 8;
        c.deal = keccak256(abi.encode("fk1 deal", seed));
        c.keys = new uint256[](n);
        c.signers = new address[](n);
        c.sigs = new bytes[](n);
        bytes32 digest = specDigest(c.deal);
        for (uint256 i = 0; i < n; i++) {
            c.keys[i] = _key(seed, i);
            c.signers[i] = vm.addr(c.keys[i]);
            c.sigs[i] = _signLow(c.keys[i], digest);
        }
        c.want = true;
    }

    /// Spoils the receipt by `kind`; the case says whether it must still pass.
    function _spoil(Case memory c, uint8 kindIn, uint256 r) internal pure {
        uint256 n = c.signers.length;
        uint256 i = r % n;
        uint256 j = (r >> 8) % n;
        uint8 kind = kindIn % 14;
        bytes32 digest = specDigest(c.deal);
        if (kind == 0) return;
        c.want = false;
        if (kind == 1) {
            // one bit of one signature
            uint256 at = (r >> 16) % 65;
            uint8 bit = uint8(1 << ((r >> 24) % 8));
            c.sigs[i][at] = bytes1(uint8(c.sigs[i][at]) ^ bit);
        } else if (kind == 2) {
            // two signatures exchanged
            if (n < 2) return _spoil(c, 3, r);
            if (i == j) j = (i + 1) % n;
            (c.sigs[i], c.sigs[j]) = (c.sigs[j], c.sigs[i]);
        } else if (kind == 3) {
            // one signature short
            bytes[] memory s = new bytes[](n - 1);
            for (uint256 k = 0; k < n - 1; k++) {
                s[k] = c.sigs[k < i ? k : k + 1];
            }
            c.sigs = s;
        } else if (kind == 4) {
            // one signature over
            bytes[] memory s = new bytes[](n + 1);
            for (uint256 k = 0; k < n; k++) {
                s[k] = c.sigs[k];
            }
            s[n] = c.sigs[i];
            c.sigs = s;
        } else if (kind == 5) {
            // every signature over another deal
            bytes32 other = c.deal ^ bytes32(uint256(1) << (r % 256));
            bytes32 d2 = specDigest(other);
            for (uint256 k = 0; k < n; k++) {
                c.sigs[k] = _signLow(c.keys[k], d2);
            }
        } else if (kind == 6) {
            // the same signature in its upper-half form
            bytes memory g = c.sigs[i];
            bytes32 rr;
            bytes32 ss;
            uint8 v;
            assembly {
                rr := mload(add(g, 32))
                ss := mload(add(g, 64))
                v := byte(0, mload(add(g, 96)))
            }
            c.sigs[i] = abi.encodePacked(rr, bytes32(ORDER - uint256(ss)), v == 27 ? uint8(28) : uint8(27));
        } else if (kind == 7) {
            // a v other than 27 and 28
            uint8 v = uint8(r >> 32);
            if (v == 27 || v == 28) v = 0;
            c.sigs[i][64] = bytes1(v);
        } else if (kind == 8) {
            // a key not named signs in one place
            c.sigs[i] = _signLow(_key(r, 999), digest);
        } else if (kind == 9) {
            // one signature a byte long
            c.sigs[i] = abi.encodePacked(c.sigs[i], bytes1(0));
        } else if (kind == 10) {
            // one signature a byte short
            bytes memory g = c.sigs[i];
            bytes memory h = new bytes(64);
            for (uint256 k = 0; k < 64; k++) {
                h[k] = g[k];
            }
            c.sigs[i] = h;
        } else if (kind == 11) {
            // one named key signs for two places
            if (n < 2) return _spoil(c, 8, r);
            if (i == j) j = (i + 1) % n;
            c.sigs[i] = c.sigs[j];
        } else if (kind == 12) {
            // the zero address named, and a signature that recovers nothing
            c.signers[i] = address(0);
            c.sigs[i] = abi.encodePacked(bytes32(0), bytes32(uint256(1)), uint8(27));
        } else {
            // an empty list with no signatures
            c.signers = new address[](0);
            c.sigs = new bytes[](0);
        }
    }

    /// The probe answers as the construction and the model say.
    function testFuzz_fk1_receiptIffEverySignerInOrder(uint256 seed, uint8 n, uint8 kind, uint256 r) public {
        Case memory c = _build(seed, n);
        _spoil(c, kind, r);
        bool model = _model(c.deal, c.signers, c.sigs);
        assertEq(model, c.want, "the model and the construction");
        (bool ok,) = address(probe).staticcall(abi.encodeCall(ReceiptProbe.check, (c.deal, c.signers, c.sigs)));
        assertEq(ok, c.want, "the book's receipt");
    }

    /// Through a real lock of the book's proxy: a subscription whose list is
    /// the case's; a spoilt receipt is refused and leaves the lock, and the
    /// good one then collects it.
    function testFuzz_fk1_collectOnlyOnTheWholeReceipt(uint256 seed, uint8 n, uint8 kind, uint256 r) public {
        Case memory c = _build(seed, n);
        uint256 until = now_() + 1000;
        vm.prank(X);
        (bytes32 deal, uint256 lid) = book.subscribeAcross(address(tok), 777, 1, X, c.signers, until);
        // the receipt is over the deal the book named
        bytes32 digest = specDigest(deal);
        for (uint256 i = 0; i < c.signers.length; i++) {
            c.sigs[i] = _signLow(c.keys[i], digest);
        }
        c.deal = deal;
        bytes[] memory good = new bytes[](c.sigs.length);
        for (uint256 i = 0; i < c.sigs.length; i++) {
            good[i] = abi.encodePacked(c.sigs[i]);
        }
        uint8 k = kind % 14;
        if (k == 12 || k == 13) k = 1; // the list is the book's, written with no zero and never empty
        _spoil(c, k, r);
        address wal = co.wallet();
        uint256 w0 = tok.balanceOf(wal);
        (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.collect, (lid, c.sigs)));
        assertEq(ok, c.want, "collect on the spoilt receipt");
        if (!ok) {
            assertEq(tok.balanceOf(wal), w0);
            (,,,,,,, bool live,) = book.lockOf(lid);
            assertTrue(live, "a refused receipt leaves the lock");
            book.collect(lid, good);
        }
        assertEq(tok.balanceOf(wal), w0 + 777);
    }

    /// The same receipt at another book on another chain id: one digest.
    function testFuzz_fk1_oneDigestEverywhere(bytes32 deal, uint64 chain) public {
        bytes32 here = book.receiptDigest(deal);
        vm.chainId(uint256(chain >> 1) + 1);
        assertEq(probe.receiptDigest(deal), here);
        assertEq(book.receiptDigest(deal), specDigest(deal));
    }
}
