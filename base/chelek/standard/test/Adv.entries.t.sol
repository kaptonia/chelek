// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// ADV: the cost of the book's writes at their worst, through the book's proxy, the accounts cold.
contract AdvEntries is BookBase {
    uint256 internal constant CAP = 1 << 24;
    Chelek internal co2;
    ChelekBook internal book2;
    address internal S = address(0x5E11E2);

    function setUp() public {
        setUpBook();
        CharterValues memory c = allWeekCharter(keccak256("the sale's company"));
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(S, 32);
        c.holders[1] = Chelek.Holder(A, 100);
        c.seats = 132;
        co2 = foundCompany(c);
        book2 = ChelekBook(bookLogic.open(address(co2)));
        vm.prank(S);
        co2.approveSeats(address(book2), 32);
    }

    function _cool2() internal {
        vm.cool(address(co2));
        vm.cool(address(book2));
        vm.cool(address(bookLogic));
        vm.cool(address(logic));
        vm.cool(address(tok));
    }

    /// 32 candidates, each a different bidder who holds nothing, all named last-first among 32 buyers;
    /// the seller sells its every seat and leaves the registry.
    function test_gas_sell_theWorst() public {
        uint256[] memory ids = new uint256[](32);
        address[] memory buyers = new address[](32);
        for (uint256 i = 0; i < 32; i++) {
            address b = address(uint160(0xB000 + i));
            admit(co2, b);
            give(tok, b, address(book2), 1e24);
            vm.prank(b);
            ids[i] = book2.bid(address(tok), 1000 - i, 1, b, vm.getBlockTimestamp() + LIFE, postedOf(book2));
            buyers[31 - i] = b; // each found at the far end of the inner walk on average
        }
        _cool2();
        vm.prank(S);
        uint256 g0 = gasleft();
        (uint256 sold,) = book2.sell(address(tok), 32, 0, buyers, ids, OUT);
        uint256 used = g0 - gasleft();
        assertEq(sold, 32);
        assertFalse(co2.holds(S));
        emit log_named_uint("sell, 32 fills to new holders, 32 buyers named", used);
        assertLt(used, CAP / 2);
    }

    function test_gas_theOtherWrites() public {
        // open, cold
        CharterValues memory c = allWeekCharter(keccak256("a third"));
        Chelek co3 = foundCompany(c);
        vm.cool(address(bookLogic));
        vm.cool(address(co3));
        uint256 g0 = gasleft();
        bookLogic.open(address(co3));
        emit log_named_uint("open", g0 - gasleft());
        // bid, cold
        admit(co2, X);
        give(tok, X, address(book2), 1e24);
        _cool2();
        vm.prank(X);
        g0 = gasleft();
        uint256 id = book2.bid(address(tok), 5, 5, X, vm.getBlockTimestamp() + LIFE, postedOf(book2));
        emit log_named_uint("bid", g0 - gasleft());
        vm.warp(vm.getBlockTimestamp() + LIFE + 1);
        _cool2();
        g0 = gasleft();
        book2.withdraw(id);
        emit log_named_uint("withdraw", g0 - gasleft());
    }
}
