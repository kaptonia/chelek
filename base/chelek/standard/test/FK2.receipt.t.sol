// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ReceiptProbe} from "./FK1.receipt.t.sol";

/// FUZZ seat, round 2: the receipt over lists the book did not write itself.
/// A note's list and the joined list of an auction's winners can be longer
/// than MAX_SIGNERS and can name one key in several places (book document
/// s7, s8): the receipt passes if and only if every place has one conforming
/// signature of the key of that place, in order. Three ways in: the compiled
/// check through a probe, over lists of 1 to 64 places drawn from a pool of
/// twelve keys; the lock of an auction across chains, whose list is the
/// winners' lists joined in the board's order; and `mint`, whose list is the
/// note's.
contract FK2Receipt is AcrossBase {
    uint256 internal constant HALF = 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;
    uint256 internal constant POOL = 12;

    ReceiptProbe internal probe;

    function setUp() public {
        setUpAcross();
        probe = new ReceiptProbe();
    }

    function _pk(uint256 i) internal pure returns (uint256) {
        return uint256(keccak256(abi.encode("fk2 receipt key", i))) % (ORDER - 1) + 1;
    }

    function _signLow(uint256 pk, bytes32 digest) internal pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, digest);
        if (uint256(s) > HALF) {
            s = bytes32(ORDER - uint256(s));
            v = v == 27 ? 28 : 27;
        }
        return abi.encodePacked(r, s, v);
    }

    /// The document's words: a signature per place, each 65 bytes, s in the
    /// lower half, v 27 or 28, recovering the address of its place exactly.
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
        uint256[] keyAt; // pool index of each place
        address[] signers;
        bytes[] sigs;
        bool want;
    }

    function _build(uint256 seed, uint8 nIn) internal pure returns (Case memory c) {
        uint256 n = 1 + uint256(nIn) % 64;
        c.deal = keccak256(abi.encode("fk2 deal", seed));
        c.keyAt = new uint256[](n);
        c.signers = new address[](n);
        c.sigs = new bytes[](n);
        bytes32 digest = specDigest(c.deal);
        for (uint256 i = 0; i < n; i++) {
            c.keyAt[i] = uint256(keccak256(abi.encode(seed, i))) % POOL;
            c.signers[i] = vm.addr(_pk(c.keyAt[i]));
            c.sigs[i] = _signLow(_pk(c.keyAt[i]), digest);
        }
        c.want = true;
    }

    /// Spoils one way; the construction says whether it must still pass (a
    /// change between two places of one key changes nothing).
    function _spoil(Case memory c, uint8 kindIn, uint256 r) internal pure {
        uint256 n = c.signers.length;
        uint256 i = r % n;
        uint256 j = (r >> 8) % n;
        uint8 kind = kindIn % 11;
        if (kind == 0) return;
        c.want = false;
        if (kind == 1) {
            uint256 at = (r >> 16) % 65;
            c.sigs[i][at] = bytes1(uint8(c.sigs[i][at]) ^ uint8(1 << ((r >> 24) % 8)));
        } else if (kind == 2) {
            if (n < 2) return _spoil(c, 3, r);
            if (i == j) j = (i + 1) % n;
            (c.sigs[i], c.sigs[j]) = (c.sigs[j], c.sigs[i]);
            c.want = c.keyAt[i] == c.keyAt[j];
        } else if (kind == 3) {
            bytes[] memory s = new bytes[](n - 1);
            for (uint256 k = 0; k < n - 1; k++) {
                s[k] = c.sigs[k < i ? k : k + 1];
            }
            c.sigs = s;
        } else if (kind == 4) {
            bytes[] memory s = new bytes[](n + 1);
            for (uint256 k = 0; k < n; k++) {
                s[k] = c.sigs[k];
            }
            s[n] = c.sigs[i];
            c.sigs = s;
        } else if (kind == 5) {
            // one place signed over another deal
            c.sigs[i] = _signLow(_pk(c.keyAt[i]), specDigest(c.deal ^ bytes32(uint256(1) << (r % 256))));
        } else if (kind == 6) {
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
            uint8 v = uint8(r >> 32);
            if (v == 27 || v == 28) v = 1;
            c.sigs[i][64] = bytes1(v);
        } else if (kind == 8) {
            // another key of the pool signs this place
            uint256 other = (c.keyAt[i] + 1 + (r >> 40) % (POOL - 1)) % POOL;
            c.sigs[i] = _signLow(_pk(other), specDigest(c.deal));
        } else if (kind == 9) {
            // a place names the zero address, with a signature that recovers nothing
            c.signers[i] = address(0);
            c.sigs[i] = abi.encodePacked(bytes32(0), bytes32(uint256(1)), uint8(27));
        } else {
            // the signature of one place copied over a later place of another key
            if (n < 2) return _spoil(c, 8, r);
            if (i == j) j = (i + 1) % n;
            c.sigs[j] = c.sigs[i];
            c.want = c.keyAt[i] == c.keyAt[j];
        }
    }

    /// The compiled check answers as the construction and the model say,
    /// over lists of 1 to 64 places that repeat keys.
    function testFuzz_fk2_longListsWithRepeats(uint256 seed, uint8 n, uint8 kind, uint256 r) public view {
        Case memory c = _build(seed, n);
        _spoil(c, kind, r);
        assertEq(_model(c.deal, c.signers, c.sigs), c.want, "the model and the construction");
        (bool ok,) = address(probe).staticcall(abi.encodeCall(ReceiptProbe.check, (c.deal, c.signers, c.sigs)));
        assertEq(ok, c.want, "the book's receipt");
    }

    // ------------------------------------------------------------------
    // the lock of an auction across chains: the winners' lists joined
    // ------------------------------------------------------------------

    address[8] internal people;

    function _people() internal {
        for (uint256 i = 0; i < 8; i++) {
            address p = address(uint160(0xB1D000 + i));
            people[i] = p;
            admit(co, p);
            give(tok, p, address(book), 1e30);
        }
    }

    function _signersFor(uint256 seed, uint256 i) internal pure returns (address[] memory s, uint256[] memory ks) {
        uint256 n = 1 + uint256(keccak256(abi.encode(seed, "n", i))) % 8;
        s = new address[](n);
        ks = new uint256[](n);
        uint256 start = uint256(keccak256(abi.encode(seed, "s", i))) % POOL;
        for (uint256 k = 0; k < n; k++) {
            ks[k] = (start + k) % POOL;
            s[k] = vm.addr(_pk(ks[k]));
        }
    }

    function _sigsFor(address[] memory signers, bytes32 deal) internal pure returns (bytes[] memory out) {
        out = new bytes[](signers.length);
        for (uint256 i = 0; i < signers.length; i++) {
            uint256 pk;
            for (uint256 k = 0; k < POOL; k++) {
                if (vm.addr(_pk(k)) == signers[i]) pk = _pk(k);
            }
            out[i] = _signLow(pk, specDigest(deal));
        }
    }

    function _namedFor(uint256 seed, uint8 nNamed) internal view returns (address[] memory named) {
        uint256 k = 1 + uint256(nNamed) % 8;
        named = new address[](k);
        for (uint256 i = 0; i < k; i++) {
            named[i] = people[(seed % 8 + i) % 8];
        }
    }

    function _caseOf(bytes32 deal, address[] memory joined) internal pure returns (Case memory c) {
        c.deal = deal;
        c.signers = joined;
        c.sigs = _sigsFor(joined, deal);
        c.keyAt = new uint256[](joined.length);
        for (uint256 i = 0; i < joined.length; i++) {
            for (uint256 q = 0; q < POOL; q++) {
                if (vm.addr(_pk(q)) == joined[i]) c.keyAt[i] = q;
            }
        }
        c.want = true;
    }

    // ------------------------------------------------------------------
    // `mint`: the note's list as written
    // ------------------------------------------------------------------

    /// A note of 1 to 20 places drawn from the pool (repeats natural), now
    /// and then with the zero address in one place: the minting fires on the
    /// whole receipt alone, and never where a place is zero.
    function testFuzz_fk2_mintReadsTheNotesListAsWritten(uint256 seed, uint8 nIn, uint8 kind, uint256 r, bool zero)
        public
    {
        uint256 n = 1 + uint256(nIn) % 20;
        bytes32 deal = keccak256(abi.encode("fk2 mint", seed));
        Case memory c;
        c.deal = deal;
        c.keyAt = new uint256[](n);
        c.signers = new address[](n);
        for (uint256 i = 0; i < n; i++) {
            c.keyAt[i] = uint256(keccak256(abi.encode(seed, i))) % POOL;
            c.signers[i] = vm.addr(_pk(c.keyAt[i]));
        }
        uint256 zat = r % n;
        if (zero) c.signers[zat] = address(0);
        uint256 until = now_() + 30 * WINDOW;
        uint256 pid = postMint(X, 2, deal, c.signers, until);
        passAndFinalize(co, pid);
        // signatures by the pool's keys at every nonzero place
        c.sigs = new bytes[](n);
        for (uint256 i = 0; i < n; i++) {
            c.sigs[i] = c.signers[i] == address(0)
                ? abi.encodePacked(bytes32(0), bytes32(uint256(1)), uint8(27))
                : _signLow(_pk(c.keyAt[i]), specDigest(deal));
        }
        c.want = !zero;
        uint8 kk = kind % 11;
        if (kk == 9) kk = 0;
        if (kk != 0) {
            bool w = c.want;
            _spoil(c, kk, r >> 8);
            c.want = c.want && w;
        }
        assertEq(_model(deal, c.signers, c.sigs), c.want, "model");
        uint256 count = co.seatCount();
        (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.mint, (pid, c.sigs)));
        assertEq(ok, c.want, "mint on the receipt");
        assertEq(co.seatCount(), ok ? count + 2 : count, "the seats");
    }
}
