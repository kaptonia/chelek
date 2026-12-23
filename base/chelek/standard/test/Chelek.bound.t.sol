// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekClock} from "../src/ChelekClock.sol";

/// A probe over the logic: the standard's calendar bound (one pass over the
/// watched minutes by rank) beside a second way to it (one walk per gap start), and a minute-by-minute walk written as charter/1
/// s5.2 reads.
contract ChelekProbe is Chelek {
    uint256 internal constant SHIFT = 4320;

    /// The index of a word's one set bit.
    function _bit(uint256 x) internal pure returns (uint256 r) {
        while (x > 1) {
            x >>= 1;
            r++;
        }
    }

    /// The other way to the same value: one walk of s5.2 from each gap start.
    function boundByGaps(uint256 w) external view returns (uint256 best) {
        uint256[40] memory m = _loadMask();
        uint256 carry = (m[39] >> 95) & 1;
        for (uint256 k = 0; k < 40; k++) {
            uint256 wd = m[k];
            uint256 valid = k == 39 ? (uint256(1) << 96) - 1 : type(uint256).max;
            uint256 g = ~wd & ((wd << 1) | carry) & valid;
            carry = (wd >> (k == 39 ? 95 : 255)) & 1;
            while (g != 0) {
                uint256 lsb = g & (~g + 1);
                uint256 i = (k << 8) + _bit(lsb);
                uint256 t = ((i + 2 * WEEK - _offset - SHIFT) % WEEK + WEEK) * 60;
                uint256 span = ChelekClock(CLOCK).walk(m, _offset, _watched, t, w) - t;
                if (span > best) best = span;
                g ^= lsb;
            }
        }
    }

    function walkOne(uint256 t, uint256 w) external view returns (uint256) {
        return _walk(t, w);
    }

    /// s5.2 as written, a second at a time, for small windows.
    function walkNaive(uint256 t, uint256 w) external view returns (uint256 T) {
        T = t;
        uint256 got;
        while (got < w) {
            uint256 i = (T / 60 + _offset + SHIFT) % WEEK;
            if ((_mask[i >> 8] >> (i & 255)) & 1 == 1) got++;
            T++;
        }
    }
}

contract ChelekBoundFuzz is ChelekBase {
    ChelekProbe internal probeLogic;
    uint256 internal nonce;

    /// The calculator's own answer for the probe's schedule.
    function _ranks(ChelekProbe p, uint256 w) internal view returns (uint256) {
        (, uint256[40] memory m, uint256 watched) = p.schedule();
        return ChelekClock(
            create2Address(DEPLOYER, keccak256("chelek/1/clock"), keccak256(type(ChelekClock).creationCode))
        ).bound(m, watched, w);
    }

    function setUp() public {
        setUpBase();
        vm.chainId(1);
        probeLogic = ChelekProbe(deployThrough(keccak256("probe"), type(ChelekProbe).creationCode));
    }

    function _found(uint256[40] memory mask, uint256 offset, uint256 window) internal returns (ChelekProbe p) {
        CharterValues memory c;
        c.charterHash = keccak256(abi.encode("probe", nonce++));
        c.seats = 1;
        c.window = window;
        c.offset = offset;
        c.mask = mask;
        c.holders = new Chelek.Holder[](1);
        c.holders[0] = Chelek.Holder(A, 1);
        bytes memory hb = abi.encodePacked(keccak256(abi.encodePacked(TH_HOLDER, uint256(uint160(A)), uint256(1))));
        bytes32 salt = keccak256(
            abi.encodePacked(
                TH_FOUNDING,
                block.chainid,
                c.charterHash,
                c.seats,
                c.window,
                c.offset,
                keccak256(abi.encodePacked(c.mask)),
                keccak256(hb)
            )
        );
        p = ChelekProbe(deployThrough(salt, proxyInitcode(address(probeLogic))));
        p.found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
    }

    function _randomMask(bytes32 seed, uint256 density) internal pure returns (uint256[40] memory m) {
        // density: bits set per 256 on average, 1 to 255
        for (uint256 k = 0; k < 40; k++) {
            uint256 r = uint256(keccak256(abi.encode(seed, k)));
            uint256 word;
            for (uint256 b = 0; b < 256; b++) {
                if ((uint256(keccak256(abi.encode(r, b))) & 255) < density) word |= uint256(1) << b;
            }
            m[k] = word;
        }
        m[39] &= (uint256(1) << 96) - 1;
        if (m[0] == 0 && m[1] == 0) m[0] = 1;
    }

    function testFuzz_boundPathsAgree(bytes32 seed, uint8 density, uint32 window, uint16 offset) public {
        density = uint8(bound(density, 1, 255));
        window = uint32(bound(window, 1, 40 * 3600));
        offset = uint16(bound(offset, 0, 10079));
        ChelekProbe p = _found(_randomMask(seed, density), offset, window);
        (,, uint256 watched) = p.schedule();
        if (watched == 10080) return;
        assertEq(p.boundByGaps(window), _ranks(p, window), "gaps vs ranks");
        assertEq(p.calendarBound(), _ranks(p, window), "served");
    }

    function testFuzz_walkAgreesWithNaive(bytes32 seed, uint8 density, uint16 window, uint32 t, uint16 offset) public {
        density = uint8(bound(density, 8, 255));
        window = uint16(bound(window, 1, 3000));
        offset = uint16(bound(offset, 0, 10079));
        ChelekProbe p = _found(_randomMask(seed, density), offset, 1);
        uint256 from = MONDAY + uint256(t);
        assertEq(p.walkOne(from, window), p.walkNaive(from, window));
    }

    function test_boundPaths_onShapes() public {
        uint256[40] memory alt;
        for (uint256 i = 0; i < 10080; i += 2) {
            alt[i / 256] |= uint256(1) << (i % 256);
        }
        ChelekProbe p = _found(alt, 480, 90);
        assertEq(p.boundByGaps(90), 210);
        assertEq(_ranks(p, 90), 210);
        assertEq(p.boundByGaps(10800), _ranks(p, 10800));
        p = _found(officeMask(), 480, 10800);
        assertEq(_ranks(p, 10800), 241200);
        assertEq(p.boundByGaps(1), _ranks(p, 1));
        assertEq(p.boundByGaps(28801), _ranks(p, 28801));
        p = _found(oneMinuteMask(10079), 0, 1);
        assertEq(p.boundByGaps(1), 604741);
        assertEq(_ranks(p, 1), 604741);
        assertEq(_ranks(p, 70), p.boundByGaps(70));
    }
}
