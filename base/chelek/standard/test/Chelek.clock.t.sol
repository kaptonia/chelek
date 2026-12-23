// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekClock} from "../src/ChelekClock.sol";

/// The calculator (ChelekClock) asked directly, beside the judge's probes:
/// its count against a count bit by bit over random masks; its walk and
/// bound against what a company founded on a random schedule serves (the
/// views, a posted proposal's deadline and expiry); and its three answers
/// against the seed-1 vectors the criteria made, read straight from the
/// corpora without a company between.
contract ChelekClockDirect is ChelekBase {
    uint256 internal nonce;

    function setUp() public {
        setUpBase();
        vm.chainId(1);
    }

    function _calc() internal pure returns (ChelekClock) {
        return ChelekClock(
            create2Address(DEPLOYER, keccak256("chelek/1/clock"), keccak256(type(ChelekClock).creationCode))
        );
    }

    function _randomMask(bytes32 seed, uint256 density) internal pure returns (uint256[40] memory m) {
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

    function _countByBits(uint256[40] memory m) internal pure returns (uint256 n) {
        for (uint256 i = 0; i < 10080; i++) {
            if ((m[i / 256] >> (i % 256)) & 1 == 1) n++;
        }
    }

    function testFuzz_count_agreesWithACountBitByBit(bytes32 seed, uint8 density) public view {
        uint256[40] memory m = _randomMask(seed, bound(density, 1, 255));
        assertEq(_calc().count(m), _countByBits(m));
    }

    function test_count_atTheEdges() public view {
        uint256[40] memory none;
        assertEq(_calc().count(none), 0);
        assertEq(_calc().count(allWeekMask()), 10080);
        assertEq(_calc().count(oneMinuteMask(0)), 1);
        assertEq(_calc().count(oneMinuteMask(10079)), 1);
        assertEq(_calc().count(officeMask()), 2400);
    }

    function _found(uint256[40] memory mask, uint256 offset, uint256 window) internal returns (Chelek co) {
        CharterValues memory c;
        c.charterHash = keccak256(abi.encode("clock", nonce++));
        c.seats = 1;
        c.window = window;
        c.offset = offset;
        c.mask = mask;
        c.holders = new Chelek.Holder[](1);
        c.holders[0] = Chelek.Holder(A, 1);
        co = foundCompany(c);
    }

    /// A company on a random schedule serves the calculator's answers: its
    /// stored count, its two walks, a posted proposal's two clocks and its
    /// calendar bound.
    function testFuzz_theCompanyServesTheCalculatorsAnswers(
        bytes32 seed,
        uint8 density,
        uint16 offset,
        uint32 window,
        uint32 t,
        uint32 w2
    ) public {
        uint256[40] memory m = _randomMask(seed, bound(density, 1, 255));
        uint256 off = bound(offset, 0, 10079);
        uint256 win = bound(window, 1, 40 * 3600);
        Chelek co = _found(m, off, win);
        ChelekClock calc = _calc();
        (uint256 o, uint256[40] memory mm, uint256 n) = co.schedule();
        assertEq(o, off);
        assertEq(n, calc.count(m));
        assertEq(keccak256(abi.encode(mm)), keccak256(abi.encode(m)));
        uint256 from = MONDAY + uint256(t);
        uint256 w = bound(w2, 1, 40 * 3600);
        (uint256 d, uint256 e) = co.walk(from, w);
        assertEq(d, calc.walk(m, off, n, from, w), "walk deadline");
        assertEq(e, calc.walk(m, off, n, d, w), "walk expiry");
        uint256 now_ = vm.getBlockTimestamp();
        (d, e) = co.attentionDeadline(0);
        assertEq(d, calc.walk(m, off, n, now_, win), "attention deadline");
        assertEq(e, calc.walk(m, off, n, d, win), "attention expiry");
        uint256 id = post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
        (,,, uint256 pd, uint256 pe,,,,,,) = co.proposalOf(id);
        assertEq(pd, d, "posted deadline");
        assertEq(pe, e, "posted expiry");
        assertEq(co.calendarBound(), calc.bound(m, n, win), "the bound");
    }

    function _u(string memory json, string memory path) internal pure returns (uint256) {
        return vm.parseUint(vm.parseJsonString(json, path));
    }

    function _p(string memory root, uint256 i, string memory tail) internal pure returns (string memory) {
        return string(abi.encodePacked(root, "[", vm.toString(i), "]", tail));
    }

    function _masks() internal view returns (uint256[40][] memory ms) {
        string memory mj = vm.readFile("test/vectors/masks.json");
        uint256 n = vm.parseJsonUint(mj, ".n");
        ms = new uint256[40][](n);
        for (uint256 i = 0; i < n; i++) {
            bytes32[] memory w = vm.parseJsonBytes32Array(mj, string(abi.encodePacked(".masks[", vm.toString(i), "]")));
            require(w.length == 40, "forty");
            for (uint256 k = 0; k < 40; k++) {
                ms[i][k] = uint256(w[k]);
            }
        }
    }

    /// Every walk and every bound of the seed-1 corpora, asked of the
    /// calculator itself over the vector's mask with its own count.
    function test_theCalculator_againstTheVectors() public view {
        uint256[40][] memory ms = _masks();
        ChelekClock calc = _calc();
        string memory j = vm.readFile("test/vectors/walks.json");
        uint256 n = vm.parseJsonUint(j, ".n");
        assertGt(n, 20);
        for (uint256 i = 0; i < n; i++) {
            uint256[40] memory m = ms[vm.parseJsonUint(j, _p(".walks", i, ".maskIndex"))];
            uint256 off = vm.parseJsonUint(j, _p(".walks", i, ".offset"));
            uint256 cnt = calc.count(m);
            uint256 w = _u(j, _p(".walks", i, ".w"));
            uint256 d = calc.walk(m, off, cnt, _u(j, _p(".walks", i, ".t")), w);
            assertEq(d, _u(j, _p(".walks", i, ".deadline")), "deadline");
            assertEq(calc.walk(m, off, cnt, d, w), _u(j, _p(".walks", i, ".expiry")), "expiry");
        }
        j = vm.readFile("test/vectors/bounds.json");
        n = vm.parseJsonUint(j, ".n");
        assertGt(n, 10);
        for (uint256 i = 0; i < n; i++) {
            uint256[40] memory m = ms[vm.parseJsonUint(j, _p(".bounds", i, ".maskIndex"))];
            assertEq(calc.bound(m, calc.count(m), _u(j, _p(".bounds", i, ".w"))), _u(j, _p(".bounds", i, ".bound")), "bound");
        }
    }

    /// The calculator holds nothing and takes nothing: no value is accepted
    /// at any of its entries, and a plain transfer to it is refused.
    function test_theCalculator_takesNoValue() public {
        ChelekClock calc = _calc();
        vm.deal(address(this), 1 ether);
        (bool ok,) = address(calc).call{value: 1}("");
        assertFalse(ok);
        (ok,) = address(calc).call{value: 1}(abi.encodeCall(ChelekClock.count, (officeMask())));
        assertFalse(ok);
        assertEq(address(calc).balance, 0);
    }
}
