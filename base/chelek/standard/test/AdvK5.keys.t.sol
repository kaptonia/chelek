// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// ADV, round 5: "only one move asks no allowance", checked over every
/// caller, source and destination among the keys of one record two hops
/// long and two strangers; and a retired key that can never be named again.
contract AdvK5Keys is AcrossBase {
    address internal A2 = address(0xA2A2);
    address internal A3 = address(0xA3A3);

    function setUp() public {
        setUpAcross();
        putFamily();
        // A hands on to A2, which takes four seats into its name and hands on to A3
        handOnFamily(A, A2);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 4);
        handOnFamily(A2, A3);
        assertEq(co.seatsOf(A), 6);
        assertEq(co.seatsOf(A2), 4);
        assertEq(co.seatsOf(A3), 0);
    }

    function test_advk5_theOneFreeMove_overEveryCallerSourceAndDestination() public {
        address[6] memory who = [A, A2, A3, B, T, address(book)];
        uint256 moves;
        for (uint256 c = 0; c < who.length; c++) {
            for (uint256 f = 0; f < 4; f++) {
                for (uint256 t = 0; t < 4; t++) {
                    address caller = who[c];
                    address from = who[f];
                    address to = who[t];
                    uint256 snap = vm.snapshotState();
                    vm.prank(caller);
                    (bool ok,) = address(co).call(abi.encodeCall(Chelek.transferSeatsFrom, (from, to, 1)));
                    vm.revertToState(snap);
                    bool free = caller == A3 && to == A3 && (from == A || from == A2);
                    assertEq(ok, free, "a move without allowance other than the current key taking a former key's seat");
                    if (ok) moves++;
                }
            }
        }
        assertEq(moves, 2);
    }

    function test_advk5_aRetiredKey_isNeverNamedAgain_andStaysRefused() public {
        GaleedSuccessionBook s = GaleedSuccessionBook(SUCCESSION);
        // neither the current key nor a stranger can hand a record to a retired key
        vm.prank(A3);
        vm.expectRevert();
        s.declare(A);
        vm.prank(T);
        vm.expectRevert();
        s.declare(A2);
        // and a retired key cannot take up a record handed to someone else
        vm.prank(T);
        s.declare(address(0xF4E5));
        vm.prank(A);
        vm.expectRevert();
        s.accede(T);
        // the two retired keys, at the company and at the book
        address[2] memory dead = [A, A2];
        for (uint256 i = 0; i < 2; i++) {
            vm.startPrank(dead[i]);
            vm.expectRevert(Chelek.NotCurrent.selector);
            co.transferSeats(Y, 1);
            vm.expectRevert(Chelek.NotCurrent.selector);
            co.approveSeats(address(book), 1);
            vm.expectRevert(Chelek.NotCurrent.selector);
            co.bindWallet(dead[i], address(0));
            vm.expectRevert(ChelekBook.NotCurrent.selector);
            book.freeze(bytes32(0), X, 1, l1(S1), now_() + 10);
            vm.expectRevert(ChelekBook.NotCurrent.selector);
            book.sell(address(tok), 1, 0, nobody(), one(1), OUT);
            vm.stopPrank();
        }
        assertEq(s.current(A), A3);
        assertEq(s.current(A2), A3);
    }
}
