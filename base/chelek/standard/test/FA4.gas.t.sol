// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {console} from "forge-std/console.sol";
import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// FA4 gas: the book's documentation (§12) says a payment that does not
/// fire a standing issue reads that proposal's calls, and the reading grows
/// as about a ninth of what posting those calls cost. Measured here with
/// every account cold, against a standing gift whose calls are drawn larger
/// and larger, beside the same gift with no call.
contract FA4Gas is R0Base {
    address internal constant CLOCK = 0x20C7c508d0ea69bF009983B5197b58aBFabe34c3;

    function setUp() public {
        setUpR0();
    }

    function _coolAll() internal {
        vm.cool(address(co));
        vm.cool(co.wallet());
        vm.cool(co.ledger());
        vm.cool(address(tok));
        vm.cool(address(book));
        vm.cool(address(bookLogic));
        vm.cool(address(logic));
        vm.cool(address(walletLogic));
        vm.cool(address(ledgerLogic));
        vm.cool(CLOCK);
        vm.cool(SUCCESSION);
        vm.cool(COPIES);
    }

    function _gas(address caller, address target, bytes memory data) internal returns (uint256 used) {
        _coolAll();
        vm.prank(caller);
        uint256 g0 = gasleft();
        (bool ok,) = target.call(data);
        used = g0 - gasleft();
        require(ok, "the measured call failed");
    }

    function _calls(uint256 n, uint256 len) internal pure returns (Chelek.Call[] memory calls) {
        calls = new Chelek.Call[](n);
        for (uint256 i = 0; i < n; i++) {
            bytes memory d = new bytes(len);
            for (uint256 j = 0; j < len; j++) {
                d[j] = bytes1(uint8(1 + (i + j) % 250));
            }
            calls[i] = Chelek.Call(address(0xCA11ED), 0, d);
        }
    }

    /// Posting a standing gift with `n` calls of `len` bytes, and the gate's
    /// reading of it in a `collect` of a subscription it does not name.
    function _measure(uint256 n, uint256 len) internal returns (uint256 post, uint256 read) {
        uint256 snap0 = vm.snapshotState();
        (bytes32 deal, uint256 lk) = subscribeAs(X, 10, 1, l1(S1), now_() + 10 * WINDOW);
        bytes[] memory sigs = r1(k1, deal);
        bytes memory c = abi.encodeCall(ChelekBook.collect, (lk, sigs));
        uint256 pid = co.proposalCount();
        Chelek.Call[] memory calls = _calls(n, len);
        post = _gas(A, address(co), abi.encodeCall(Chelek.propose, (0, calls, address(tok), 0, oneIssue(A, A, 1, 0), keccak256("g"))));
        passAndFinalize(co, pid);
        assertEq(co.standing(), pid + 1);
        read = _gas(T, address(book), c);
        vm.revertToStateAndDelete(snap0);
    }

    function test_FA4_gas_theGateReadsAboutANinthOfWhatPostingTheCallsCost() public {
        (uint256 post0, uint256 read0) = _measure(0, 0);
        console.log("no call: post", post0, "collect", read0);
        uint256[4] memory ns = [uint256(1), 10, 40, 4];
        uint256[4] memory lens = [uint256(36), 36, 36, 2000];
        for (uint256 i = 0; i < 4; i++) {
            (uint256 post, uint256 read) = _measure(ns[i], lens[i]);
            uint256 dPost = post - post0;
            uint256 dRead = read - read0;
            console.log("calls", ns[i], "bytes each", lens[i]);
            console.log("  post more by", dPost, "collect more by", dRead);
            console.log("  ratio x100", dPost * 100 / dRead);
            assertGt(dRead * 14, dPost, "the reading is more than a fourteenth of the posting");
            assertLt(dRead * 6, dPost, "the reading is less than a sixth of the posting");
        }
    }
}
