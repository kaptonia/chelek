// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// VULN round 3, the book and its company together: the table's own act
/// at its own book; a settlement interleaved with another priced issue
/// of the same table; a settlement that the company refuses, and the
/// allowance it leaves; succession; a bidder pushed off that comes back
/// under another payer.
contract Vuln3Combo is VulnBase {
    function setUp() public {
        setUpVuln();
    }

    /// Every seat of `co` affirms a one-call act, which fires at once.
    function _runAtCo(address to, bytes memory data) internal returns (bool ok, bytes memory ret) {
        uint256 id = post(co, A, oneCall(to, data));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        vm.prank(C);
        co.affirm(id);
        (ok, ret) = address(co).call(abi.encodeCall(Chelek.executeProposal, (id)));
    }

    /// Succession moves nothing of the book: the old table's book stays
    /// bound to it and its seats still sell into standing bids; the
    /// successor's book is another address, empty. The closed vessel
    /// performs no act, so its book settles no issue auction any more: the
    /// endorsed auction cannot settle, voids once its time is out, and every
    /// bid on its board comes back whole.
    function test_v3x_successionLeavesTheBookWithItsTable() public {
        CharterValues memory c2 = allWeekCharter(keccak256("the successor"));
        Chelek co2 = foundCompany(c2);
        uint256 xBefore = tok.balanceOf(X);
        (bool ok,) = _runAtCo(address(co), abi.encodeCall(Chelek.setSuccessor, (address(co2))));
        assertTrue(ok);
        assertEq(co.successor(), address(co2));
        assertEq(book.company(), address(co));
        assertEq(bookLogic.open(address(co)), address(book));
        address b2 = bookLogic.open(address(co2));
        assertTrue(b2 != address(book));
        assertEq(ChelekBook(b2).company(), address(co2));
        uint256 id = placeBid(X, 1e18, 2);
        vm.prank(C);
        co.approveSeats(address(book), 2);
        sellInto(C, 2, 0, one(id));
        assertEq(co.seatsOf(X), 2);
        assertEq(co2.seatsOf(X), 0);
        assertEq(tok.balanceOf(X), xBefore - 2e18); // what X paid for the two seats it bought
        assertEq(co.seatCount(), 20);
        assertEq(co2.seatCount(), 20);
    }

}
