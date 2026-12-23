// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBoundFuzz, ChelekProbe} from "./Chelek.bound.t.sol";

/// The founding costs the same whatever the mask, and the bound, a view,
/// stays under 17 M gas on any mask (about 1.6k per watched minute).
contract GasProbe is ChelekBoundFuzz {
    function _holes(uint256 g) internal pure returns (uint256[40] memory m) {
        for (uint256 i = 0; i < 10080; i++) {
            if (g != 0 && i % (10080 / g) == 0) continue;
            m[i / 256] |= uint256(1) << (i % 256);
        }
    }

    function _measure(string memory name, uint256[40] memory m, uint256 w, bool cross) internal {
        uint256 g0 = gasleft();
        ChelekProbe p = _found(m, 480, w);
        uint256 gf = g0 - gasleft();
        g0 = gasleft();
        uint256 b = p.calendarBound();
        uint256 gb = g0 - gasleft();
        if (cross) assertEq(b, p.boundByGaps(w), name);
        emit log_named_uint(string.concat(name, " found"), gf);
        emit log_named_uint(string.concat(name, " bound"), gb);
        assertLt(gf, 3_000_000, "found");
        assertLt(gb, 17_000_000, "bound");
        // the quantity a caller must supply, against the cap that binds it: the view answers under a 2^24 stipend less the intrinsic cost
        uint256 b2 = p.calendarBound{gas: (1 << 24) - 21_000}();
        assertEq(b2, b, "bound under the cap");
    }

    function test_gas_foundIndependentOfMask_boundUnderTheCap() public {
        uint256[40] memory alt;
        for (uint256 i = 0; i < 10080; i += 2) {
            alt[i / 256] |= uint256(1) << (i % 256);
        }
        _measure("alternating", alt, 90, true);
        _measure("office", officeMask(), 10800, true);
        _measure("197 holes w591982", _holes(197), 591982, true);
        _measure("1000 holes", _holes(1000), 591982, false);
        _measure("all but one minute", _holes(1), (1 << 53) - 1, true);
        _measure("all week", allWeekMask(), 10800, false);
    }
}
