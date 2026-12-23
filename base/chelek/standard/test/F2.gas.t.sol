// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {SaltSayer, Writer} from "./F2.identity.t.sol";

/// Returns `n` bytes from `foundingSalt()`.
contract Bomb {
    uint256 internal immutable N;

    constructor(uint256 n) {
        N = n;
    }

    fallback() external {
        uint256 n = N;
        assembly {
            return(0, n)
        }
    }
}

/// Burns whatever it is given.
contract Burner {
    fallback() external {
        assembly {
            for {} 1 {} { mstore(0, add(mload(0), 1)) }
        }
    }
}

/// FUZZ seat, round 2: what `open` costs, by what it is handed, with every
/// account cold. The caller pays for what it hands over; nobody else's
/// transaction ever reads a would-be company.
contract F2Gas is BookBase {
    function setUp() public {
        setUpBook();
    }

    function _measure(string memory what, address a, uint256 stipend) internal returns (uint256 used, bool ok) {
        vm.cool(a);
        vm.cool(address(bookLogic));
        vm.cool(address(logic));
        vm.cool(bookLogic.bookOf(a));
        uint256 g0 = gasleft();
        (ok,) = address(bookLogic).call{gas: stipend}(abi.encodeCall(ChelekBook.open, (a)));
        used = g0 - gasleft();
        emit log_named_uint(string.concat("open: ", what, ok ? " (opened)" : " (refused)"), used);
    }

    function test_f2_gas_open_byWhatItIsHanded() public {
        Chelek c2 = foundCompany(allWeekCharter(keccak256("gas: a new company")));
        (uint256 first, bool ok1) = _measure("a founded company, first", address(c2), 1_000_000);
        assertTrue(ok1);
        (uint256 again, bool ok2) = _measure("the same, opened already", address(c2), 1_000_000);
        assertTrue(ok2);
        (uint256 eoa, bool ok3) = _measure("an address with no code", address(0xE0A), 1_000_000);
        assertFalse(ok3);
        (uint256 tokGas, bool ok4) = _measure("a token (no foundingSalt)", address(tok), 1_000_000);
        assertFalse(ok4);
        address shell = deployThrough(keccak256("gas shell"), proxyInitcode(address(logic)));
        (uint256 sh, bool ok5) = _measure("a proxy never founded", shell, 1_000_000);
        assertFalse(ok5);
        bytes32[] memory slots = new bytes32[](1);
        bytes32[] memory vals = new bytes32[](1);
        slots[0] = bytes32(uint256(4));
        vals[0] = co.foundingSalt();
        address cf = address(
            new Writer(
                slots,
                vals,
                abi.encodePacked(hex"363d3d373d3d3d363d73", address(logic), hex"5af43d82803e903d91602b57fd5bf3")
            )
        );
        (uint256 cfg, bool ok6) = _measure("a counterfeit naming a real salt", cf, 1_000_000);
        assertFalse(ok6);
        address say = address(new SaltSayer(abi.encode(co.foundingSalt()), false));
        (uint256 sayg, bool ok7) = _measure("a contract answering a real salt", say, 1_000_000);
        assertFalse(ok7);
        (uint256 bombg, bool ok8) = _measure("a contract answering 100,000 bytes", address(new Bomb(100_000)), 30_000_000);
        assertFalse(ok8);
        // a contract that burns what it is given: the trace shows the staticcall spending ~0.96 M of a 1 M stipend
        // and the refusal NotCompany after it; the caller's own gas (the gasleft difference is not reliable here)
        (, bool ok9) = _measure("a contract that burns what it is given, 1M given", address(new Burner()), 1_000_000);
        assertFalse(ok9);
        // every refusal costs about what the lock's first write costs and a cold account; an answer opened
        // already, the same; the caller pays for any size of answer it hands over
        assertLt(first, 200_000);
        assertLt(again, 70_000);
        assertLt(eoa, 70_000);
        assertLt(tokGas, 70_000);
        assertLt(sh, 70_000);
        assertLt(cfg, 70_000);
        assertLt(sayg, 70_000);
        assertGt(bombg, sayg);

    }
}
