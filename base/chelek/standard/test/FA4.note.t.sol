// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Vm} from "forge-std/Vm.sol";
import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// FA4 differential: the deal the gate reads off a standing issue's first
/// call, and the deal `mint` decodes from the same bytes when it fires that
/// issue. The first call's data is drawn at random: canonical notes, notes
/// encoded otherwise but decodable, notes no decoder reads, data shorter than
/// a selector and a word, other selectors, other targets. The gate is read
/// through what can be seen: whether `collect` of the deal's subscription
/// answers `TooEarly` while the issue stands; the decoding through the deal
/// `MintFired` names and the lock it pays.
contract FA4Note is R0Base {
    bytes32 internal D;
    uint256 internal L;
    uint256 internal UNTIL;

    function setUp() public {
        setUpR0();
        UNTIL = now_() + 10 * WINDOW;
        (D, L) = subscribeAs(X, 10, 1, l1(S1), UNTIL);
    }

    function _word(bytes memory d) internal pure returns (bytes32 w) {
        assembly ("memory-safe") {
            w := mload(add(d, 36))
        }
    }

    /// The first call's data, by form: 0 canonical; 1 the array behind a gap;
    /// 2 trailing bytes; 3 a dirty address; 4 an offset past the end; 5 a
    /// length past the end; 6 the selector and the word alone; 7 a prefix
    /// shorter than 36 bytes; 8 another selector before a canonical body;
    /// 9 canonical with a random last second.
    function _data(uint256 form, bytes32 w, uint256 junk) internal view returns (bytes memory d) {
        bytes4 sel = ChelekBook.note.selector;
        uint256 f = form % 10;
        if (f == 0) {
            d = abi.encodeWithSelector(sel, w, l1(S1), UNTIL);
        } else if (f == 1) {
            d = abi.encodePacked(sel, w, uint256(0x80), UNTIL, junk, uint256(1), uint256(uint160(S1)));
        } else if (f == 2) {
            d = abi.encodePacked(abi.encodeWithSelector(sel, w, l1(S1), UNTIL), junk, bytes7(0));
        } else if (f == 3) {
            d = abi.encodePacked(sel, w, uint256(0x60), UNTIL, uint256(1), junk | (uint256(1) << 200));
        } else if (f == 4) {
            d = abi.encodePacked(sel, w, uint256(0x1000), UNTIL);
        } else if (f == 5) {
            d = abi.encodePacked(sel, w, uint256(0x60), UNTIL, uint256(type(uint64).max));
        } else if (f == 6) {
            d = abi.encodePacked(sel, w);
        } else if (f == 7) {
            bytes memory full = abi.encodeWithSelector(sel, w, l1(S1), UNTIL);
            d = new bytes(4 + junk % 32);
            for (uint256 i = 0; i < d.length; i++) {
                d[i] = full[i];
            }
        } else if (f == 8) {
            d = abi.encodePacked(bytes4(uint32(junk)), w, uint256(0x60), UNTIL, uint256(1), uint256(uint160(S1)));
        } else {
            d = abi.encodeWithSelector(sel, w, l1(S1), junk % (2 * UNTIL));
        }
    }

    function testFuzz_FA4_note_theGateReadsTheDealMintDecodes(uint256 form, bool same, bytes32 other, uint256 junk, uint8 where)
        public
    {
        bytes32 w = same ? D : other;
        bytes memory d = _data(form, w, junk);
        address target = where % 8 == 0 ? address(tok) : address(book);
        uint256 g = postRaw(co, oneCall(target, d), 0, oneIssue(A, A, 1, 0));
        passAndFinalize(co, g);
        assertEq(co.standing(), g + 1);
        bool holds = target == address(book) && d.length >= 36 && bytes4(d) == ChelekBook.note.selector && _word(d) == D;

        uint256 snap = vm.snapshotState();
        vm.prank(T);
        (bool ok, bytes memory ret) = address(book).call(abi.encodeCall(ChelekBook.collect, (L, r1(k1, D))));
        if (holds) {
            assertFalse(ok, "collect paid while an issue whose first call notes the deal stands");
            assertEq(bytes4(ret), ChelekBook.TooEarly.selector);
        } else {
            assertTrue(ok, "collect refused while no issue noting the deal stands");
            assertEq(bal(co.wallet()), 10);
        }
        vm.revertToState(snap);

        bytes32 wd = d.length >= 36 ? _word(d) : bytes32(0);
        vm.recordLogs();
        vm.prank(T);
        (ok, ret) = address(book).call(abi.encodeCall(ChelekBook.mint, (g, r1(k1, wd))));
        if (ok) {
            Vm.Log[] memory logs = vm.getRecordedLogs();
            uint256 found;
            for (uint256 i = 0; i < logs.length; i++) {
                if (logs[i].emitter == address(book) && logs[i].topics[0] == ChelekBook.MintFired.selector) {
                    assertEq(logs[i].topics[2], wd, "mint fired a deal other than the word the gate reads");
                    assertEq(uint256(logs[i].topics[1]), g, "MintFired names the proposal fired");
                    found++;
                }
            }
            assertEq(found, 1);
            assertTrue(target == address(book) && d.length >= 36 && bytes4(d) == ChelekBook.note.selector);
            (,,,,,,, bool live, bool paid) = book.lockOf(L);
            assertEq(paid, wd == D, "the lock paid is the lock of the decoded deal");
            assertEq(live, wd != D);
            assertEq(co.standing(), 0);
        }
        uint256 f = form % 10;
        if (target == address(book) && (f == 0 || f == 1 || f == 2)) assertTrue(ok, "a decodable note did not fire");
        if (target == address(book) && (f == 3 || f == 4 || f == 5 || f == 6 || f == 7)) assertFalse(ok, "an undecodable note fired");
    }
}
