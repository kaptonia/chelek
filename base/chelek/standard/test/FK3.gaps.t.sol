// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Vm} from "forge-std/Vm.sol";
import {AcrossBase} from "./AcrossBase.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// FUZZ seat, round 3: the two gaps the mutants of the paying release left.
/// A release that pays writes the lock ended and says `Collected` naming the
/// lock before it calls the company, as every step of the book writes its
/// state before the call it makes: the company's `SeatsHeld` and
/// `Transferred` come after the book's `Released` and `Collected`. And the
/// `Collected` of a release names the lock, not the hold: here the hold's
/// number and the lock's part (two plain holds come first).
contract FK3Gaps is AcrossBase {
    bytes32 internal constant COLLECTED = keccak256("Collected(uint256,bytes32)");
    bytes32 internal constant RELEASED = keccak256("Released(uint256,bytes32)");
    bytes32 internal constant TRANSFERRED = keccak256("Transferred(address,address,uint256)");
    bytes32 internal constant SEATS_HELD = keccak256("SeatsHeld(address,address,uint256)");

    function setUp() public {
        setUpAcross();
    }

    function _at(Vm.Log[] memory logs, address emitter, bytes32 sig) internal pure returns (uint256 n, uint256 at) {
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].emitter == emitter && logs[i].topics.length != 0 && logs[i].topics[0] == sig) {
                if (n == 0) at = i;
                n++;
            }
        }
    }

    function test_fk3_thePayingRelease_namesTheLock_andPaysBeforeTheCompanyMovesTheSeats() public {
        approveBook(co, book, B, 2);
        freezeAs(B, keccak256("plain one"), X, 1, l1(S2), now_() + WINDOW);
        freezeAs(B, keccak256("plain two"), Y, 1, l1(S2), now_() + WINDOW);
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), WINDOW);
        approveBook(co, book, A, 2);
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, 2, OUT);
        assertEq(fid, 3);
        assertEq(lid, 1);
        vm.recordLogs();
        book.release(fid, r1(k1, deal));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        (uint256 nr, uint256 rAt) = _at(logs, address(book), RELEASED);
        (uint256 nc, uint256 cAt) = _at(logs, address(book), COLLECTED);
        (uint256 nh, uint256 hAt) = _at(logs, address(co), SEATS_HELD);
        (uint256 nt, uint256 tAt) = _at(logs, address(co), TRANSFERRED);
        assertEq(nr, 1);
        assertEq(nc, 1);
        assertEq(nh, 1);
        assertEq(nt, 1);
        assertEq(uint256(logs[rAt].topics[1]), fid, "Released names the hold");
        assertEq(uint256(logs[cAt].topics[1]), lid, "Collected names the lock");
        assertEq(logs[cAt].topics[2], deal);
        assertLt(rAt, cAt, "Released, then Collected");
        assertLt(cAt, hAt, "the lock is paid before the company lets the seats go");
        assertLt(hAt, tAt);
    }
}
