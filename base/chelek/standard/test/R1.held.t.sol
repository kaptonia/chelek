// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";

/// While a finalized issue stands at the company, a subscription's price
/// leaves the book only in the call that fires that issue. The company
/// holds back only issues while one stands, so a proposal of the note alone
/// (or the note and a spend) executes beside the standing minting; fired
/// through `mint`, it pays nothing.
contract R1Held is R0Base {
    uint256 internal constant P = 1e18;
    address internal M = address(0x3A3A); // a manager, holding no seat

    function setUp() public {
        setUpR0();
    }

    /// X subscribes for 20 seats at a company of 20 with signer S1; its
    /// minting is posted and finalized. Beside it, a proposal of the note
    /// and `extra`, by `poster`, passes its window unobjected.
    function _ready(address poster, Chelek.Call[] memory extra)
        internal
        returns (bytes32 deal, uint256 lockId, uint256 pid, uint256 q)
    {
        uint256 until = now_() + 3 days;
        (deal, lockId) = subscribeAs(X, P, 20, l1(S1), until);
        pid = postMint(X, 20, deal, l1(S1), until);
        Chelek.Call[] memory calls = new Chelek.Call[](1 + extra.length);
        calls[0] = Chelek.Call(address(book), 0, noteData(deal, l1(S1), until));
        for (uint256 i = 0; i < extra.length; i++) {
            calls[1 + i] = extra[i];
        }
        vm.prank(poster);
        q = co.propose(0, calls, address(0), 0, noIssue(), keccak256("note alone"));
        passAndFinalize(co, pid);
        assertEq(co.standing(), pid + 1, "the minting stands finalized");
    }

    function test_noteAloneBesideTheStandingMinting_paysNothing_thePriceGoesWithTheSeats() public {
        (bytes32 deal, uint256 lockId, uint256 pid, uint256 q) = _ready(C, noCalls());
        bytes[] memory receipt = r1(k1, deal);
        ChelekWallet wallet = ChelekWallet(co.wallet());
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lockId, receipt);
        // the note alone, fired through `mint`, is held as `collect` is
        vm.expectRevert(ChelekBook.TooEarly.selector);
        vm.prank(C);
        book.mint(q, receipt);
        assertTrue(lockV(book, lockId).live);
        assertEq(bal(address(wallet)), 0, "nothing reached the wallet");
        // a sweep ahead of the minting finds none of the price
        vm.prank(C);
        wallet.sweep(address(tok));
        assertEq(co.attributed(A, address(tok)), 0);
        // the standing minting pays the lock and mints in one call
        book.mint(pid, receipt);
        assertTrue(lockV(book, lockId).paid);
        assertEq(co.seatsOf(X), 20);
        vm.prank(C);
        wallet.sweep(address(tok));
        assertEq(co.attributed(X, address(tok)), 10 * P, "X shares its own 20 P by its seats");
        assertEq(co.attributed(A, address(tok)), 5 * P);
        assertEq(co.attributed(C, address(tok)), 2 * P);
        // the note alone then goes with nothing to pay
        book.mint(q, receipt);
        assertEq(bal(address(book)), 0);
    }

    /// The note and a spend of the wallet in one proposal, posted by a
    /// manager: while the minting stands it takes no price out of the book.
    function test_noteWithASpend_byAManager_takesNoPriceAheadOfTheSeats() public {
        string[] memory tags = new string[](0);
        actAt(co, address(co), abi.encodeCall(Chelek.appoint, (M, tags)));
        Chelek.Call[] memory spend =
            oneCall(co.wallet(), abi.encodeWithSignature("pay(address,address,uint256)", address(tok), M, 20 * P));
        (bytes32 deal, uint256 lockId, uint256 pid, uint256 q) = _ready(M, spend);
        bytes[] memory receipt = r1(k1, deal);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lockId, receipt);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.mint(q, receipt);
        assertEq(bal(M), 0);
        assertTrue(lockV(book, lockId).live);
        book.mint(pid, receipt);
        assertEq(co.seatsOf(X), 20, "the seats and their price in one call");
        assertEq(bal(co.wallet()), 20 * P);
    }

    /// With no finalized issue standing, a passed proposal that carries the
    /// note pays the lock on the receipt, as `collect` does.
    function test_noStandingIssue_theNoteAlonePaysOnTheReceipt() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 20, l1(S1), until);
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(address(book), 0, noteData(deal, l1(S1), until));
        vm.prank(C);
        uint256 q = co.propose(0, calls, address(0), 0, noIssue(), keccak256("note alone"));
        warpPast(co, q);
        assertEq(co.standing(), 0);
        book.mint(q, r1(k1, deal));
        assertTrue(lockV(book, lockId).paid);
        assertEq(bal(co.wallet()), 20 * P);
    }
}
