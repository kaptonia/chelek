// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// Reader seat A, round 2: proposal/1 s7 says the current key of a holder's
/// record is "a key other than the holder only once the holder has named it
/// through declare(address)". Two handings: the holder names K1, K1 names K2;
/// K2 gathers the holder's seats though the holder never named K2.
contract ReaderATwoHop is AcrossBase {
    address internal K1 = address(0x4B01);
    address internal K2 = address(0x4B02);

    function setUp() public {
        setUpAcross();
    }

    /// A natural holder: A names K1, K1 names K2.
    function test_twoHops_naturalHolder() public {
        GaleedSuccessionBook sb = putFamily();
        vm.prank(A);
        sb.declare(K1);
        vm.prank(K1);
        sb.accede(A);
        vm.prank(K1);
        sb.declare(K2); // K1's own word: A says nothing more
        vm.prank(K2);
        sb.accede(K1);
        assertEq(sb.current(A), K2);
        assertEq(sb.pending(A), address(0));
        // K1 is no longer current and is refused
        vm.prank(K1);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeatsFrom(A, K1, 10);
        // K2, never named by A, gathers A's seats with no allowance
        assertEq(co.seatAllowance(A, K2), 0);
        vm.prank(K2);
        co.transferSeatsFrom(A, K2, 10);
        assertEq(co.seatsOf(K2), 10);
        assertEq(co.seatsOf(A), 0);
    }

    /// A company as holder: its one structural act is the declare naming K1;
    /// K1 names K2 by its own word, and K2 gathers the company's seats at an upper table.
    function test_twoHops_companyHolder() public {
        GaleedSuccessionBook sb = putFamily();
        CharterValues memory c = allWeekCharter(keccak256("an upper table"));
        c.seats = 5;
        Chelek.Holder[] memory hs = new Chelek.Holder[](2);
        hs[0] = Chelek.Holder(address(co), 3);
        hs[1] = Chelek.Holder(X, 2);
        c.holders = hs;
        Chelek up = foundCompany(c);
        uint256 id = post(co, A, oneCall(address(sb), abi.encodeCall(GaleedSuccessionBook.declare, (K1))));
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
        vm.prank(K1);
        sb.accede(address(co));
        vm.prank(K1);
        sb.declare(K2);
        vm.prank(K2);
        sb.accede(K1);
        assertEq(sb.current(address(co)), K2);
        vm.prank(K2);
        up.transferSeatsFrom(address(co), K2, 3);
        assertEq(up.seatsOf(K2), 3);
        assertEq(up.seatsOf(address(co)), 0);
    }
}
