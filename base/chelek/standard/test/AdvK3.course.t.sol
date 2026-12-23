// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// Forwards any call for anyone.
contract AdvK3Forwarder {
    function fwd(address to, bytes calldata data) external {
        (bool ok,) = to.call(data);
        require(ok, "fwd");
    }
}

/// ADV, round 3: the book's courses against the company's new rules: a
/// finalized minting that stands, a company closed by its successor, a
/// holder whose every seat is on the book's hold, and the two books
/// written to through another contract.
contract AdvK3Course is AcrossBase {
    function setUp() public {
        setUpAcross();
    }

    function _mintProposal(address holder, uint256 seats, bytes32 deal, address[] memory signers, uint256 until, uint256 window_)
        internal
        returns (uint256 pid)
    {
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(holder, address(book), seats, 0);
        vm.prank(A);
        pid = co.propose(window_, oneCall(address(book), noteData(deal, signers, until)), address(tok), 0, issue, keccak256("m"));
    }

    /// While a finalized minting stands: a transfer across chains still
    /// holds, releases and pays (the seat count does not move); an act on
    /// unanimity waits its window; the minting then fires on its receipt
    /// and pays the subscription in the same call.
    function test_advk3_aStandingMinting_letsTransfersRun_holdsEverythingElse() public {
        (bytes32 sd, uint256 sl) = subscribeAs(Y, 500, l1(S2), now_() + 40 * WINDOW);
        uint256 pid = _mintProposal(Y, 2, sd, l1(S2), now_() + 30 * WINDOW, 10 * WINDOW);
        passAndFinalize(co, pid);
        assertEq(co.standing(), pid + 1);
        // a transfer across chains, whole, while it stands
        uint256 bidId = bidAcrossAs(X, 100, 3, l1(S1), WINDOW);
        approveBook(co, book, A, 3);
        (bytes32 deal, uint256 fid,) = sellAcrossAs(A, bidId, 3, OUT);
        book.release(fid, r1(k1, deal));
        assertEq(co.seatsOf(X), 3);
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(co.seatCount(), 20);
        // an act every seat affirms waits its window
        uint256 act = post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
        address[] memory hs = co.holders();
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            co.affirm(act);
        }
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(act);
        // the minting fires on its receipt and pays the subscription in the same call
        book.mint(pid, r1(k2, sd));
        assertEq(co.seatsOf(Y), 2);
        assertEq(co.standing(), 0);
        assertEq(tok.balanceOf(co.wallet()), 500);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(sl, r1(k2, sd));
    }

    /// A company that has named its successor: a transfer across chains
    /// still runs whole on its book; a minting posted before the closing
    /// is refused at its receipt, while the subscription's lock is paid
    /// on the same receipt (the subscriber's client reads `successor()`).
    function test_advk3_aClosedCompany_transfersRun_mintingsDoNot() public {
        (bytes32 sd, uint256 sl) = subscribeAs(Y, 500, l1(S2), now_() + 40 * WINDOW);
        uint256 pid = _mintProposal(Y, 2, sd, l1(S2), now_() + 30 * WINDOW, 0);
        uint256 close_ = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0xBEEF)))));
        address[] memory hs = co.holders();
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            co.affirm(close_);
        }
        co.executeProposal(close_);
        assertEq(co.successor(), address(0xBEEF));
        uint256 bidId = bidAcrossAs(X, 100, 3, l1(S1), WINDOW);
        approveBook(co, book, A, 3);
        (bytes32 deal, uint256 fid,) = sellAcrossAs(A, bidId, 3, OUT);
        book.release(fid, r1(k1, deal));
        assertEq(co.seatsOf(X), 3);
        assertEq(tok.balanceOf(OUT), 300);
        vm.prank(A);
        co.affirm(pid);
        vm.prank(B);
        co.affirm(pid);
        warpPast(co, pid);
        vm.expectRevert(Chelek.Closed.selector);
        book.mint(pid, r1(k2, sd));
        book.collect(sl, r1(k2, sd));
        assertEq(tok.balanceOf(co.wallet()), 500, "paid: the limit the subscriber's client reads before it signs");
        assertEq(co.seatsOf(Y), 0);
    }

    /// Every seat of A on the book's hold (a sale across chains and a
    /// freeze): A posts, affirms, objects, sweeps, is paid and is pulled for
    /// a contribution as before; an act every seat affirms executes at once.
    function test_advk3_everySeatOnTheBooksHold_theHolderActsAsBefore() public {
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), 10 * WINDOW);
        approveBook(co, book, A, 10);
        (bytes32 deal,,) = sellAcrossAs(A, bidId, 5, OUT);
        freezeAs(A, deal, X, 5, l1(S1), now_() + 10 * WINDOW);
        (uint256 mine, uint256 all) = heldBy(co, A, address(book));
        assertEq(mine, 10);
        assertEq(all, 10);
        // income: 200 booked, A's half paid at A's binding
        tok.mint(co.ledger(), 200);
        co.withdrawFor(A, address(tok));
        assertEq(tok.balanceOf(FA), 100);
        // a sweep by A
        ChelekWallet wallet = ChelekWallet(co.wallet());
        tok.mint(address(wallet), 40);
        vm.prank(A);
        wallet.sweep(address(tok));
        assertEq(tok.balanceOf(address(wallet)), 0);
        // a contribution pulls A's share from FA
        fund(FA, 1000, address(co));
        fund(FB, 1000, address(co));
        fund(FC, 1000, address(co));
        vm.prank(A);
        uint256 c = co.propose(0, noCalls(), address(tok), 3, new Chelek.Issue[](0), keccak256("c"));
        uint256 o = post(co, B, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", B)));
        vm.prank(A);
        co.object(o);
        address[] memory hs = co.holders();
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            co.affirm(c);
        }
        uint256 fa0 = tok.balanceOf(FA);
        co.executeProposal(c); // every seat affirmed: at once
        assertEq(fa0 - tok.balanceOf(FA), 30, "A pulled for its ten seats");
        (, Chelek.State st,,,,,,,,,) = co.proposalOf(o);
        assertEq(uint256(st), uint256(Chelek.State.Objected));
    }

    /// The succession book and the copies book write under their caller:
    /// a company's act that reaches them through another contract records
    /// nothing under the company, and reads as no structural act.
    function test_advk3_theTwoBooks_throughAnotherContract_recordNothingForTheCompany() public {
        putFamily();
        ChelekCopies copies =
            ChelekCopies(deployThrough(keccak256("chelek/1/copies"), type(ChelekCopies).creationCode));
        AdvK3Forwarder f = new AdvK3Forwarder();
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(
            address(f), 0, abi.encodeCall(AdvK3Forwarder.fwd, (SUCCESSION, abi.encodeWithSelector(0xa8788022, address(0xE71))))
        );
        calls[1] = Chelek.Call(
            address(f), 0, abi.encodeCall(AdvK3Forwarder.fwd, (address(copies), abi.encodeCall(ChelekCopies.record, (5, address(0xC0))))
        ));
        uint256 id = post(co, A, calls);
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertFalse(structural);
        warpPast(co, id);
        co.executeProposal(id); // on silence
        GaleedSuccessionBook s = GaleedSuccessionBook(SUCCESSION);
        assertEq(s.pending(address(co)), address(0));
        assertEq(s.pending(address(f)), address(0xE71));
        assertEq(s.current(address(co)), address(co));
        assertEq(copies.copyOf(address(co), 5), address(0));
        assertEq(copies.copyOf(address(f), 5), address(0xC0));
    }
}
