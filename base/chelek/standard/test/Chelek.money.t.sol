// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {MockERC20} from "./MockERC20.sol";

/// Revenue and attribution, contributions, minting, the wallet's three exits,
/// the retention.
contract ChelekMoney is ChelekBase {
    Chelek internal co;
    ChelekWallet internal w;

    function setUp() public {
        setUpBase();
        vm.chainId(1);
        co = foundDefault();
        w = ChelekWallet(co.wallet());
    }

    function _contribution(address who, uint256 share) internal returns (uint256 id) {
        vm.prank(who);
        id = co.propose(0, noCalls(), address(tok), share, noIssue(), keccak256("c"));
    }

    // ---- attribution (concept volume, The flow) ----

    function test_book_attributesBySeats() public {
        tok.mint(co.ledger(), 2000);
        vm.prank(address(0xBAD)); // anyone books
        co.book(address(tok));
        assertEq(tok.balanceOf(co.ledger()), 2000);
        assertEq(tok.balanceOf(address(co)), 0);
        assertEq(co.attributed(A, address(tok)), 1000);
        assertEq(co.attributed(B, address(tok)), 600);
        assertEq(co.attributed(C, address(tok)), 400);
        assertEq(co.owed(address(tok)), 2000);
        // once on the books, anyone books
        tok.mint(co.ledger(), 20);
        vm.prank(address(0xBAD));
        co.book(address(tok));
        assertEq(co.attributed(A, address(tok)), 1010);
        // withdraw pays the payout address, the funding wallet where none is named
        vm.prank(B);
        co.withdraw(address(tok));
        assertEq(tok.balanceOf(FB), 606);
        assertEq(co.attributed(B, address(tok)), 0);
        co.withdrawFor(C, address(tok)); // anyone
        assertEq(tok.balanceOf(FC), 404);
        assertEq(co.owed(address(tok)), 1010);
        assertEq(tok.balanceOf(co.ledger()), 1010);
    }

    function test_book_dustRollsForward() public {
        tok.mint(co.ledger(), 7); // 7 among 20 seats
        vm.prank(A);
        co.book(address(tok));
        assertEq(co.owed(address(tok)), 7);
        tok.mint(co.ledger(), 13);
        vm.prank(A);
        co.book(address(tok));
        assertEq(co.owed(address(tok)), 20);
        uint256 sum = co.attributed(A, address(tok)) + co.attributed(B, address(tok)) + co.attributed(C, address(tok));
        assertLe(sum, 20);
        assertGe(sum, 17); // at most one wei of dust per holder
    }

    function test_attribution_bindsAtBooking() public {
        tok.mint(co.ledger(), 2000);
        vm.prank(A);
        co.book(address(tok));
        // A sells 5 seats after the booking: what was booked stays A's
        vm.prank(A);
        co.transferSeats(address(0xD), 5);
        assertEq(co.attributed(A, address(tok)), 1000);
        assertEq(co.attributed(address(0xD), address(tok)), 0);
        tok.mint(co.ledger(), 2000);
        co.book(address(tok));
        assertEq(co.attributed(A, address(tok)), 1500);
        assertEq(co.attributed(address(0xD), address(tok)), 500);
        assertEq(co.attributed(B, address(tok)), 1200);
        vm.prank(A);
        co.withdraw(address(tok));
        assertEq(tok.balanceOf(FA), 1500);
    }

    function test_withdraw_toNamedPayoutOrHolder() public {
        vm.prank(A);
        co.bindWallet(FA, address(0xA9));
        tok.mint(co.ledger(), 2000);
        vm.prank(A);
        co.book(address(tok));
        vm.prank(A);
        co.withdraw(address(tok));
        assertEq(tok.balanceOf(address(0xA9)), 1000);
        // an unbound holder is paid at its own address
        vm.prank(B);
        co.transferSeats(address(0xE), 6);
        tok.mint(co.ledger(), 2000);
        co.book(address(tok));
        co.withdrawFor(address(0xE), address(tok));
        assertEq(tok.balanceOf(address(0xE)), 600);
    }

    // ---- contributions (concept volume, Governance 1) ----

    function test_contribution_pullsEverySeat() public {
        fund(FA, 1000, address(co));
        fund(FB, 600, address(co));
        fund(FC, 400, address(co));
        uint256 id = _contribution(A, 100);
        (,, bool structural,,,,,, address token, uint256 share,) = co.proposalOf(id);
        assertFalse(structural);
        assertEq(token, address(tok));
        assertEq(share, 100);
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(tok.balanceOf(address(w)), 2000);
        assertEq(tok.balanceOf(FA), 0);
        assertEq(tok.balanceOf(FC), 0);
    }

    function test_contribution_diesOnOneShortWallet() public {
        fund(FA, 1000, address(co));
        fund(FB, 600, address(co));
        fund(FC, 399, address(co)); // one wei short
        uint256 id = _contribution(A, 100);
        warpPast(co, id);
        vm.expectRevert(Chelek.PullFailed.selector);
        co.executeProposal(id);
        assertEq(tok.balanceOf(address(w)), 0);
        assertEq(tok.balanceOf(FA), 1000); // nothing moved
    }

    function test_contribution_diesOnUnboundHolder() public {
        vm.prank(A);
        co.transferSeats(address(0xD), 1); // 0xD has bound nothing
        fund(FA, 1000, address(co));
        fund(FB, 600, address(co));
        fund(FC, 400, address(co));
        uint256 id = _contribution(A, 100);
        warpPast(co, id);
        vm.expectRevert(Chelek.PullFailed.selector);
        co.executeProposal(id);
    }

    function test_contribution_withSpendInSameAct() public {
        fund(FA, 1000, address(co));
        fund(FB, 600, address(co));
        fund(FC, 400, address(co));
        vm.prank(A);
        uint256 id = co.propose(
            0,
            oneCall(address(w), abi.encodeCall(ChelekWallet.pay, (address(tok), address(0x77), 1500))),
            address(tok),
            100,
            noIssue(),
            0
        );
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(tok.balanceOf(address(0x77)), 1500);
        assertEq(tok.balanceOf(address(w)), 500);
    }

    function test_spend_diesForWantOfCapital() public {
        uint256 id =
            post(co, A, oneCall(address(w), abi.encodeCall(ChelekWallet.pay, (address(tok), address(0x77), 1))));
        warpPast(co, id);
        vm.expectRevert();
        co.executeProposal(id);
    }

    // ---- minting (concept volume, Capital acts) ----

    function test_issue_mintsBindsAndDilutes() public {
        address INV = address(0x1234);
        address PAY = address(0x1235);
        fund(PAY, 5000, address(co));
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(INV, PAY, 5, 5000);
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(tok), 0, issue, 0);
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        // the payer's own word for this issue is needed, and the payer fires it: an allowance alone is not consent
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(id);
        vm.prank(PAY);
        co.consentIssue(id);
        assertTrue(co.issueConsented(id, PAY));
        // only the payer fires a priced issue: the price is paid when the payer says so, and nobody's word stands in for it
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(id);
        vm.prank(A);
        co.consentIssue(id); // a stranger's word changes nothing
        vm.prank(A);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(id);
        vm.prank(PAY);
        co.executeProposal(id);
        assertEq(co.seatCount(), 25);
        assertEq(co.seatsOf(INV), 5);
        // an issue writes no binding: the new holder binds as any holder does
        (address f,, bool acc) = co.bindingOf(INV);
        assertEq(f, address(0));
        assertFalse(acc);
        assertEq(co.fundsFor(PAY), address(0));
        assertEq(tok.balanceOf(address(w)), 5000);
        assertEq(co.holders().length, 4);
        // the payment is in the wallet, and any holder, the investor included, sweeps by the new registry
        vm.prank(INV);
        w.sweep(address(tok));
        assertEq(tok.balanceOf(co.ledger()), 5000);
        assertEq(co.attributed(INV, address(tok)), 1000);
        assertEq(co.attributed(A, address(tok)), 2000);
    }

    function test_issue_doesNotRebindAnExistingHolder() public {
        address PAY = address(0x1235);
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(C, PAY, 1, 0);
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(tok), 0, issue, 0);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        // a payer other than the holder fires it itself, and nobody else
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(id);
        vm.prank(PAY);
        co.executeProposal(id);
        assertEq(co.seatsOf(C), 5);
        (address f,,) = co.bindingOf(C);
        assertEq(f, FC);
        (f,,) = co.bindingOf(PAY);
        assertEq(f, address(0));
    }

    function test_issue_withSeatsShareToo() public {
        address INV = address(0x1234);
        address PAY = address(0x1235);
        fund(PAY, 500, address(co));
        fund(FA, 1000, address(co));
        fund(FB, 600, address(co));
        fund(FC, 400, address(co));
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(INV, PAY, 5, 500);
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(tok), 100, issue, 0);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        vm.prank(PAY);
        co.consentIssue(id);
        warpPast(co, id);
        vm.prank(PAY);
        co.executeProposal(id);
        assertEq(tok.balanceOf(address(w)), 2500);
        assertEq(co.seatCount(), 25);
    }

    // ---- the wallet (concept volume, The company wallet) ----

    function test_wallet_payAndAllowOnlyByCompany() public {
        tok.mint(address(w), 100);
        vm.prank(A);
        vm.expectRevert(ChelekWallet.NotCompany.selector);
        w.pay(address(tok), A, 1);
        vm.prank(A);
        vm.expectRevert(ChelekWallet.NotCompany.selector);
        w.allow(address(tok), A, 1);
        vm.prank(A);
        vm.expectRevert(ChelekWallet.NotCompany.selector);
        w.pull(address(tok), FA, 1);
        vm.expectRevert(ChelekWallet.Bound.selector);
        w.init();
        vm.prank(A);
        vm.expectRevert(ChelekWallet.NotCompany.selector);
        w.fund(address(co));
        // an allowance to any address the majority names: a spend given away, which a silent act can do already
        uint256 id =
            post(co, A, oneCall(address(w), abi.encodeCall(ChelekWallet.allow, (address(tok), address(0x99), 40))));
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural); // an allowance is a structural act
        warpPast(co, id);
        vm.expectRevert(Chelek.NoMajority.selector);
        co.executeProposal(id);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        co.executeProposal(id);
        assertEq(tok.allowance(address(w), address(0x99)), 40);
        // a revocation is read structural like any allow (the selector decides)
        id = post(co, A, oneCall(address(w), abi.encodeCall(ChelekWallet.allow, (address(tok), address(0x99), 0))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
        // a pull by a proposal's call outside the contribution phase is refused
        fund(FA, 10, address(co));
        id = post(co, A, oneCall(address(w), abi.encodeCall(ChelekWallet.pull, (address(tok), FA, 10))));
        warpPast(co, id);
        vm.expectRevert(
            abi.encodeWithSelector(
                Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekWallet.NotPulling.selector)
            )
        );
        co.executeProposal(id);
    }

    function test_sweep_byAnyHolderOnly() public {
        tok.mint(address(w), 2000);
        vm.prank(address(0xBAD));
        vm.expectRevert(ChelekWallet.NotHolder.selector);
        w.sweep(address(tok));
        vm.prank(C);
        w.sweep(address(tok));
        assertEq(tok.balanceOf(address(w)), 0);
        assertEq(tok.balanceOf(co.ledger()), 2000);
        assertEq(co.attributed(C, address(tok)), 400);
        // the eve-of-execution veto: a spend dies for want of capital
    }

    function test_sweep_onTheEveKillsTheAct() public {
        tok.mint(address(w), 1000);
        uint256 id =
            post(co, A, oneCall(address(w), abi.encodeCall(ChelekWallet.pay, (address(tok), address(0x77), 1000))));
        warpPast(co, id);
        vm.prank(B);
        w.sweep(address(tok));
        vm.expectRevert();
        co.executeProposal(id);
        assertEq(tok.balanceOf(address(0x77)), 0);
    }

    // ---- the retention ----

    function _retain(uint16 bps, uint256 cap, uint32 period) internal returns (uint256 id) {
        id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), bps, cap, period))));
        vm.prank(A); // 10 of 20 is no majority; 16 is
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
    }

    function test_retention_isStructural_needsMajority() public {
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), 2500, 0, 0))));
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural);
        warpPast(co, id);
        vm.expectRevert(Chelek.NoMajority.selector);
        co.executeProposal(id);
        vm.prank(A); // exactly half
        co.affirm(id);
        vm.expectRevert(Chelek.NoMajority.selector);
        co.executeProposal(id);
        vm.prank(C); // 14 of 20
        co.affirm(id);
        co.executeProposal(id);
        (uint16 bps,,,,) = co.retention(address(tok));
        assertEq(bps, 2500);
    }

    function test_retention_feedsTheWallet() public {
        uint256 id = _retain(2500, 0, 0);
        co.executeProposal(id);
        tok.mint(co.ledger(), 2000);
        vm.prank(A);
        co.book(address(tok));
        assertEq(tok.balanceOf(address(w)), 500);
        assertEq(co.owed(address(tok)), 1500);
        assertEq(co.attributed(A, address(tok)), 750);
        // what a sweep brings home is never retained: the sweep is the veto
        vm.prank(B);
        w.sweep(address(tok));
        assertEq(tok.balanceOf(address(w)), 0);
        assertEq(co.owed(address(tok)), 2000);
    }

    function test_retention_cappedPerPeriod() public {
        uint256 id = _retain(10000, 300, 1 days);
        co.executeProposal(id);
        tok.mint(co.ledger(), 1000);
        vm.prank(A);
        co.book(address(tok));
        assertEq(tok.balanceOf(address(w)), 300);
        tok.mint(co.ledger(), 1000);
        co.book(address(tok));
        assertEq(tok.balanceOf(address(w)), 300); // the cap for this period is spent
        vm.warp(block.timestamp + 1 days);
        tok.mint(co.ledger(), 1000);
        co.book(address(tok));
        assertEq(tok.balanceOf(address(w)), 600);
        (uint16 bps, uint256 cap, uint32 period,,) = co.retention(address(tok));
        assertEq(bps, 10000);
        assertEq(cap, 300);
        assertEq(period, 1 days);
    }

    function test_retention_badValuesRefused() public {
        bytes memory bad =
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(Chelek.BadRetention.selector));
        uint256 id = _retain(10001, 0, 0);
        vm.expectRevert(bad);
        co.executeProposal(id);
        id = _retain(100, 5, 0);
        vm.expectRevert(bad);
        co.executeProposal(id);
    }

    // ---- booking folded into the withdrawal and the spend ----

    function test_withdraw_booksFirst() public {
        tok.mint(co.ledger(), 2000);
        assertEq(co.bookingCount(address(tok)), 0);
        vm.prank(A);
        co.withdraw(address(tok));
        assertEq(tok.balanceOf(FA), 1000); // A's 10 of 20, from an arrival nobody had booked
        assertEq(co.bookingCount(address(tok)), 1);
        assertEq(co.owed(address(tok)), 1000);
        // a later arrival, claimed for a holder by anyone, in slices too
        tok.mint(co.ledger(), 400);
        co.withdrawFor(B, address(tok));
        assertEq(tok.balanceOf(FB), 720); // 6 of 20 of 2400
        tok.mint(co.ledger(), 200);
        co.withdrawUpTo(C, address(tok), 1);
        assertEq(tok.balanceOf(FC), 520); // 4 of 20 of 2600
        assertEq(co.bookingCount(address(tok)), 3);
        assertEq(co.owed(address(tok)), 2600 - 1000 - 720 - 520);
    }

    function test_spend_booksFirst_retentionReachesTheWallet() public {
        uint256 id = _retain(2500, 0, 0);
        co.executeProposal(id);
        tok.mint(co.ledger(), 2000); // unbooked; the wallet is empty
        id = post(co, A, oneCall(address(w), abi.encodeCall(ChelekWallet.pay, (address(tok), address(0x77), 500))));
        warpPast(co, id);
        co.executeProposal(id); // the spend books first: 500 retained lands in the wallet, and leaves
        assertEq(tok.balanceOf(address(0x77)), 500);
        assertEq(tok.balanceOf(address(w)), 0);
        assertEq(co.owed(address(tok)), 1500);
        assertEq(co.bookingCount(address(tok)), 1);
        // the retention's share plus the balance still short: the act dies, and books nothing
        tok.mint(co.ledger(), 2000);
        id = post(co, A, oneCall(address(w), abi.encodeCall(ChelekWallet.pay, (address(tok), address(0x77), 501))));
        warpPast(co, id);
        vm.expectRevert();
        co.executeProposal(id);
        assertEq(co.bookingCount(address(tok)), 1);
        assertEq(co.owed(address(tok)), 1500);
        // the booking is per token of a `pay` at the wallet alone: a foreign target with the same bytes books nothing
        id = post(co, A, oneCall(address(0x77), abi.encodeCall(ChelekWallet.pay, (address(tok), address(0x77), 501))));
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(co.bookingCount(address(tok)), 1);
        // and a `pay` too short to name a token is no booking and no payment
        id = post(co, A, oneCall(address(w), abi.encodePacked(ChelekWallet.pay.selector, uint128(1))));
        warpPast(co, id);
        vm.expectRevert();
        co.executeProposal(id);
    }

    // ---- a second token ----

    function test_twoTokens_settleAcrossTransfers() public {
        MockERC20 tok2 = new MockERC20();
        tok.mint(co.ledger(), 2000);
        tok2.mint(co.ledger(), 4000);
        co.book(address(tok));
        co.book(address(tok2));
        vm.prank(A);
        co.transferSeats(B, 10);
        assertEq(co.attributed(A, address(tok)), 1000);
        assertEq(co.attributed(A, address(tok2)), 2000);
        assertEq(co.attributed(B, address(tok2)), 1200);
        tok2.mint(co.ledger(), 2000);
        co.book(address(tok2));
        assertEq(co.attributed(A, address(tok2)), 2000);
        assertEq(co.attributed(B, address(tok2)), 1200 + 1600);
        assertEq(co.bookingCount(address(tok2)), 2);
        // a claim in the middle, then more bookings and another transfer
        vm.prank(B);
        co.withdraw(address(tok2));
        assertEq(tok.balanceOf(FB), 0);
        assertEq(tok2.balanceOf(FB), 2800);
        assertEq(co.attributed(B, address(tok2)), 0);
        tok2.mint(co.ledger(), 1000);
        co.book(address(tok2));
        vm.prank(B);
        co.transferSeats(C, 16);
        tok2.mint(co.ledger(), 1000);
        co.book(address(tok2));
        assertEq(co.attributed(B, address(tok2)), 800);
        assertEq(co.attributed(C, address(tok2)), 800 + 400 + 200 + 1000);
        assertEq(co.attributed(A, address(tok2)), 2000);
    }
}

contract ChelekMoney2 is ChelekMoney {
    /// A claim over a slice of checkpoints pays the same as a whole one, in parts.
    function test_withdrawUpTo_slicesAClaim() public {
        // A's seats change many times between bookings
        for (uint256 k = 0; k < 12; k++) {
            tok.mint(co.ledger(), 1000);
            co.book(address(tok));
            vm.prank(A);
            co.transferSeats(B, 1);
            vm.prank(B);
            co.transferSeats(A, 1);
        }
        uint256 whole = co.attributed(A, address(tok));
        assertGt(whole, 0);
        uint256 paid;
        uint256 slices;
        for (uint256 k = 0; k < 40 && paid < whole; k++) {
            uint256 before = co.owed(address(tok));
            co.withdrawUpTo(A, address(tok), 3);
            paid += before - co.owed(address(tok));
            slices++;
        }
        assertGt(slices, 3); // paid in parts
        // at most one wei of dust per slice against the whole
        assertLe(whole - paid, 8);
        assertEq(co.attributed(A, address(tok)), 0);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.withdrawUpTo(A, address(tok), 0);
    }

    /// Revenue is paid to the ledger and booked there; what lands at the company's address is rescued by its own act.
    function test_book_readsTheLedger() public {
        tok.mint(co.ledger(), 700);
        tok.mint(address(co), 300);
        co.book(address(tok));
        assertEq(co.owed(address(tok)), 700);
        co.rescue(address(tok));
        co.book(address(tok));
        assertEq(co.owed(address(tok)), 1000);
        assertEq(tok.balanceOf(address(co)), 0);
        assertEq(tok.balanceOf(co.ledger()), 1000);
        assertEq(co.attributed(A, address(tok)), 500);
        // a second booking with nothing new does nothing
        co.book(address(tok));
        assertEq(co.bookingCount(address(tok)), 2);
    }

    /// A token that charges the recipient is booked by what the ledger holds, so owed never exceeds it.
    function test_feeOnArrival_bookedAsReceived() public {
        FeeToken2 ft = new FeeToken2();
        ft.mint(address(this), 1000);
        ft.transfer(co.ledger(), 1000); // the ledger receives 990
        co.book(address(ft));
        assertEq(co.owed(address(ft)), 990);
        assertEq(ft.balanceOf(co.ledger()), 990);
    }
}

/// A token that keeps one percent on every transfer.
contract FeeToken2 is MockERC20 {
    function transfer(address to, uint256 value) external override returns (bool) {
        uint256 fee = value / 100;
        _move(msg.sender, to, value - fee);
        _move(msg.sender, address(0xFEE), fee);
        return true;
    }
}

contract ChelekMoney3 is ChelekMoney {
    /// A priced issue is a price against the table it was offered on: a minting between the word and the execution voids it.
    function test_issue_priceIsAgainstThePostedTable() public {
        address INV = address(0x1234);
        address PAY = address(0x1235);
        fund(PAY, 5000, address(co));
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(INV, PAY, 5, 5000);
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(tok), 0, issue, 0);
        assertEq(co.seatsAtPosting(id), 20);
        vm.prank(PAY);
        co.consentIssue(id);
        Chelek.Issue[] memory grant = new Chelek.Issue[](1);
        grant[0] = Chelek.Issue(A, A, 1000000, 0);
        vm.prank(A);
        uint256 g = co.propose(0, noCalls(), address(tok), 0, grant, 0);
        vm.prank(A);
        co.affirm(g);
        vm.prank(B);
        co.affirm(g);
        vm.prank(C);
        co.affirm(g);
        co.executeProposal(g);
        assertEq(co.seatCount(), 1000020);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        vm.prank(C);
        co.affirm(id);
        vm.prank(PAY);
        vm.expectRevert(Chelek.SeatsChanged.selector);
        co.executeProposal(id);
        assertEq(tok.balanceOf(PAY), 5000);
    }
}
