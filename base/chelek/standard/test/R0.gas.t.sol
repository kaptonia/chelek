// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// Gas of the book's entries, measured around the call as the first touch
/// of each kind in its test and logged as "gas <entry>". The bound each
/// asserts is a ceiling against runaway loops, not the measure itself.
contract R0Gas is R0Base {
    uint256 internal constant P = 1e18;
    uint256 internal constant CEIL = 1_500_000;

    function setUp() public {
        setUpR0();
    }

    function _log(string memory what, uint256 g) internal {
        emit log_named_uint(string(abi.encodePacked("gas ", what)), g);
        assertLt(g, CEIL, what);
    }

    function _eight() internal pure returns (address[] memory r) {
        r = new address[](8);
        for (uint256 i = 0; i < 8; i++) {
            r[i] = address(uint160(0x5100 + i));
        }
    }

    function test_gas_orders() public {
        uint256 until = now_() + 1 days;
        uint256 pc = co.proposalCount();
        uint256 g;
        vm.prank(X);
        g = gasleft();
        book.bid(address(tok), P, 2, X, until, pc);
        _log("bid", g - gasleft());
        vm.prank(Y);
        g = gasleft();
        book.bidAcross(address(tok), P, 2, Y, l1(S1), until);
        _log("bidAcross (1 signer)", g - gasleft());
        vm.prank(Z);
        g = gasleft();
        book.subscribe(address(tok), P, 2, Z, until, pc + 1);
        _log("subscribe (no signers)", g - gasleft());
        vm.prank(W);
        g = gasleft();
        book.subscribeAcross(address(tok), P, 2, W, l1(S1), until);
        _log("subscribeAcross (1 signer)", g - gasleft());
        vm.prank(X);
        g = gasleft();
        book.subscribeAcross(address(tok), P, 2, X, _eight(), until);
        _log("subscribeAcross (8 signers)", g - gasleft());
    }

    function test_gas_sell() public {
        uint256 until = now_() + 1 days;
        uint256 a = bidAs(X, P, 1, until);
        uint256 b = bidAs(Y, P, 1, until);
        uint256 c = bidAs(Z, P, 1, until);
        uint256 d = bidAs(W, P, 1, until);
        uint256 e = bidAs(X, P, 5, until);
        uint256[] memory four = new uint256[](4);
        (four[0], four[1], four[2], four[3]) = (a, b, c, d);
        vm.prank(C);
        uint256 g = gasleft();
        book.sell(address(tok), 1, 0, nobody(), one(e), OUT);
        _log("sell (1 bid, partial)", g - gasleft());
        vm.prank(B);
        g = gasleft();
        book.sell(address(tok), 4, 0, nobody(), four, OUT);
        _log("sell (4 bids, each whole)", g - gasleft());
    }

    function test_gas_sellAcross_release() public {
        uint256 until = now_() + 1 days;
        uint256 id = bidAcrossAs(Y, P, 3, l1(S1), until);
        vm.prank(C);
        uint256 g = gasleft();
        (bytes32 deal, uint256 fid,) = book.sellAcross(id, 2, OUT, until);
        _log("sellAcross", g - gasleft());
        bytes[] memory sigs = r1(k1, deal);
        g = gasleft();
        book.release(fid, sigs);
        _log("release (pays its lock)", g - gasleft());
    }

    function test_gas_withdraw() public {
        uint256 until = now_() + 1 days;
        uint256 id = bidAs(X, P, 2, until);
        vm.warp(until + 1);
        uint256 g = gasleft();
        book.withdraw(id);
        _log("withdraw", g - gasleft());
    }

    function test_gas_unlock_subscription() public {
        uint256 until = now_() + 1 days;
        (, uint256 lockId) = subscribeAs(X, P, 2, noSigners(), until);
        vm.warp(until + 1);
        uint256 g = gasleft();
        book.unlock(lockId);
        _log("unlock (subscription to its payer)", g - gasleft());
    }

    function test_gas_unlock_saleRestored() public {
        uint256 until = now_() + 1 days;
        uint256 id = bidAcrossAs(Y, P, 3, l1(S1), until);
        (,, uint256 lockId) = sellAcrossAs(C, id, 2, now_() + 1 hours);
        vm.warp(now_() + 1 hours + 1);
        uint256 g = gasleft();
        book.unlock(lockId);
        _log("unlock (sale's price back to its bid)", g - gasleft());
    }

    function test_gas_unlock_saleToPayer() public {
        uint256 until = now_() + 1 days;
        uint256 id = bidAcrossAs(Y, P, 3, l1(S1), until);
        (,, uint256 lockId) = sellAcrossAs(C, id, 2, until);
        vm.warp(until + 1);
        uint256 g = gasleft();
        book.unlock(lockId);
        _log("unlock (sale's price to its payer)", g - gasleft());
    }

    function test_gas_mint_unsigned() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal,) = subscribeAs(X, P, 3, noSigners(), until);
        uint256 pid = postMint(X, 3, deal, noSigners(), until);
        affirmAB(co, pid);
        warpPast(co, pid);
        uint256 g = gasleft();
        book.mint(pid, noSigs());
        _log("mint (no signers, pays and mints)", g - gasleft());
    }

    function test_gas_mint_signed() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal,) = subscribeAs(X, P, 3, l1(S1), until);
        uint256 pid = postMint(X, 3, deal, l1(S1), until);
        affirmAB(co, pid);
        warpPast(co, pid);
        bytes[] memory sigs = r1(k1, deal);
        uint256 g = gasleft();
        book.mint(pid, sigs);
        _log("mint (1 signer, pays and mints)", g - gasleft());
    }

    function test_gas_collect() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 3, l1(S1), until);
        bytes[] memory sigs = r1(k1, deal);
        uint256 g = gasleft();
        book.collect(lockId, sigs);
        _log("collect (1 signer)", g - gasleft());
    }
}
