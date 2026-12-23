// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";

/// ADV round A1: a subscription with signers is paid by `collect` on the
/// receipt by anyone through its `until`, apart from the call that mints its
/// seats, only while no finalized issue stands at the company. While the
/// minting stands finalized, `collect` answers `TooEarly`: the price leaves
/// the book with the seats, and a holder's sweep ahead of the minting books
/// none of it to the seats standing before.
contract AdvA1Collect is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
    }

    /// X subscribes for 20 seats at a company of 20 (A 10, B 6, C 4) with
    /// signer S1; the minting passes and is finalized; X signs.
    function _ready() internal returns (bytes32 deal, uint256 lockId, uint256 pid) {
        uint256 until = now_() + 3 days;
        (deal, lockId) = subscribeAs(X, P, 20, l1(S1), until);
        pid = postMint(X, 20, deal, l1(S1), until);
        passAndFinalize(co, pid);
    }

    /// The course of §9: the receipt is carried to `mint`, which pays and
    /// mints in one call; a later sweep books the price to all 40 seats.
    function test_honest_mintThenSweep_subscriberSharesItsPrice() public {
        (bytes32 deal,, uint256 pid) = _ready();
        vm.prank(T);
        book.mint(pid, r1(k1, deal));
        assertEq(co.seatsOf(X), 20);
        ChelekWallet w = ChelekWallet(co.wallet());
        vm.prank(C);
        w.sweep(address(tok));
        assertEq(co.attributed(X, address(tok)), 10 * P, "X's 20 of 40 seats share its 20 P");
        assertEq(co.attributed(A, address(tok)), 5 * P);
    }

    /// The same receipt, once public, is carried by holder C to `collect`
    /// ahead of the minting: refused while the minting stands finalized. C's
    /// sweep finds nothing of the price; the minting pays and mints, and a
    /// later sweep books the price to all 40 seats.
    function test_collectAheadOfAFinalizedMinting_TooEarly_subscriberSharesItsPrice() public {
        (bytes32 deal, uint256 lockId, uint256 pid) = _ready();
        assertEq(co.standing(), pid + 1);
        bytes[] memory receipt = r1(k1, deal);
        ChelekWallet w = ChelekWallet(co.wallet());
        vm.startPrank(C);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lockId, receipt);
        w.sweep(address(tok));
        vm.stopPrank();
        assertEq(co.attributed(A, address(tok)), 0, "nothing of the price swept ahead");
        vm.prank(X);
        book.mint(pid, receipt);
        assertEq(co.seatsOf(X), 20, "minted");
        vm.prank(C);
        w.sweep(address(tok));
        assertEq(co.attributed(X, address(tok)), 10 * P, "X's 20 of 40 seats share its 20 P");
        assertEq(co.attributed(A, address(tok)), 5 * P);
        assertEq(co.attributed(C, address(tok)), 2 * P);
    }

    /// A stranger carrying the public receipt to `collect` is refused the
    /// same way; the holder's sweep ahead of the minting books nothing.
    function test_strangerCollectsAheadOfAFinalizedMinting_TooEarly() public {
        (bytes32 deal, uint256 lockId, uint256 pid) = _ready();
        vm.prank(T);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lockId, r1(k1, deal));
        ChelekWallet w = ChelekWallet(co.wallet());
        vm.prank(A);
        w.sweep(address(tok));
        book.mint(pid, r1(k1, deal));
        vm.prank(A);
        w.sweep(address(tok));
        assertEq(co.seatsOf(X), 20);
        assertEq(co.attributed(X, address(tok)), 10 * P);
    }

    /// The documented course of a minting across chains (book document §9):
    /// `co` and `co2` record each other as copies; the subscription stands
    /// on `co`, the minting is finalized on both; the receipt is carried to
    /// `co2` first. From then on it is public; on the chain of the money a
    /// holder's `collect` is refused while the minting stands finalized,
    /// and the minting there pays with the seats.
    function test_course_acrossChains_receiptShownElsewhereFirst_collectTooEarly_mintPays() public {
        actAt(co, COPIES, abi.encodeCall(ChelekCopies.record, (OTHER_CHAIN, address(co2))));
        actAt(co2, COPIES, abi.encodeCall(ChelekCopies.record, (OTHER_CHAIN + 1, address(co))));
        uint256 until = now_() + 3 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 20, l1(S1), until + 1 hours);
        uint256 pidA = postMintAt(co, book, X, 20, deal, l1(S1), until);
        uint256 pidB = postMintAt(co2, book2, X, 20, deal, l1(S1), until - 10 minutes);
        passAndFinalize(co, pidA);
        passAndFinalize(co2, pidB);
        bytes[] memory receipt = r1(k1, deal);
        // step 5, the other chain first
        book2.mint(pidB, receipt);
        assertEq(co2.seatsOf(X), 20);
        // on the chain of the money, holder B tries to collect and sweep ahead
        ChelekWallet w = ChelekWallet(co.wallet());
        vm.startPrank(B);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lockId, receipt);
        w.sweep(address(tok));
        vm.stopPrank();
        book.mint(pidA, receipt);
        assertEq(co.seatsOf(X), 20, "minted on the chain of the money");
        vm.prank(B);
        w.sweep(address(tok));
        assertEq(co.attributed(X, address(tok)), 10 * P, "X's seats share its price");
        assertEq(co.attributed(B, address(tok)), 3 * P, "B takes its share after the minting");
    }

    /// The minting's window runs out unexecuted: no finalized issue stands,
    /// and `collect` pays on the receipt again.
    function test_finalizedMintingExpired_collectPays() public {
        (bytes32 deal, uint256 lockId, uint256 pid) = _ready();
        (,,,, uint256 expiry,,,,,,) = co.proposalOf(pid);
        vm.warp(expiry);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lockId, r1(k1, deal));
        vm.warp(expiry + 1);
        assertEq(co.standing(), 0);
        uint256 w0 = bal(co.wallet());
        book.collect(lockId, r1(k1, deal));
        assertEq(bal(co.wallet()), w0 + 20 * P);
    }
}
