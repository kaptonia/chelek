// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// VULN round a1: every act the table passes while an order with no
/// signers stands is a proposal posted after its buyer read the table, and
/// leaves the order void from its posting: a succession, a spend of the
/// wallet, a record of another chain. The one way back off the book that
/// remains is a holder that returns the money itself.
contract VulnA1After is R0Base {
    function setUp() public {
        setUpR0(); // A 10, B 6, C 4: 20 seats
    }

    /// A succession posted while the bid stood: the sale into it fills
    /// nothing, before or after the succession executes, and the buyer's
    /// money is free at once.
    function test_unsignedBid_successionPostedAfterIt_saleSkipsIt_moneyFree() public {
        uint256 bidId = bidAs(X, 1e18, 5, now_() + 30 days);
        uint256 s = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0xBEEF)))));
        affirmAB(co, s);
        warpPast(co, s);
        vm.prank(B);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 5, 0, nobody(), one(bidId), OUT);
        co.executeProposal(s);
        assertEq(co.successor(), address(0xBEEF));
        vm.prank(B);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 5, 0, nobody(), one(bidId), OUT);
        uint256 x0 = bal(X);
        book.withdraw(bidId);
        assertEq(bal(X) - x0, 5e18);
        assertEq(co.seatsOf(X), 0);
    }

    /// The buyer wrote a count wide enough to stand past every proposal (its
    /// own stated choice): it buys into a vessel closed right after the fill.
    function test_buyerWroteWidePosted_closedRightAfterTheFill_closureStands() public {
        uint256 bidId = bidAsP(X, 1e18, 5, now_() + 30 days, type(uint256).max);
        uint256 s = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0xBEEF)))));
        affirmAB(co, s);
        warpPast(co, s);
        vm.prank(B);
        book.sell(address(tok), 5, 0, nobody(), one(bidId), OUT);
        co.executeProposal(s);
        assertEq(co.successor(), address(0xBEEF));
        assertEq(co.seatsOf(X), 5);
    }

    /// A spend of the wallet posted while a subscription stood, to pay away
    /// what the minting brings in: posted after the minting, the minting is
    /// no longer the last proposal; posted before it, the company has posted
    /// more than the subscriber named. Either way the minting is refused,
    /// the money never reaches the wallet, and the subscriber takes it back.
    function test_unsignedSubscription_spendPosted_eitherOrder_mintRefused_moneyBack() public {
        uint256 until = now_() + 30 days;
        Chelek.Call[] memory spend =
            oneCall(co.wallet(), abi.encodeWithSignature("pay(address,address,uint256)", address(tok), A, 5e18));
        // the spend after the minting
        (bytes32 d1, uint256 l1_) = subscribeAs(X, 1e18, 5, noSigners(), until);
        uint256 m1 = postMint(X, 5, d1, noSigners(), until);
        uint256 s1 = post(co, A, spend);
        affirmAB(co, m1);
        affirmAB(co, s1);
        warpPast(co, s1);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(m1, noSigs());
        // the spend before the minting, the subscription made before both
        (bytes32 d2, uint256 l2_) = subscribeAs(Y, 1e18, 5, noSigners(), until);
        uint256 s2 = post(co, A, spend);
        uint256 m2 = postMint(Y, 5, d2, noSigners(), until);
        affirmAB(co, s2);
        affirmAB(co, m2);
        warpPast(co, m2);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(m2, noSigs());
        assertEq(bal(co.wallet()), 0, "nothing reached the wallet");
        uint256 x0 = bal(X);
        uint256 y0 = bal(Y);
        book.unlock(l1_);
        book.unlock(l2_);
        assertEq(bal(X) - x0, 5e18);
        assertEq(bal(Y) - y0, 5e18);
    }

    /// A spend posted while a plain bid stood: the bid is void, the sale
    /// fills nothing, and the money is free.
    function test_unsignedBid_spendPostedAfterIt_saleSkipsIt_moneyFree() public {
        uint256 bidId = bidAs(X, 1e18, 2, now_() + 30 days);
        post(co, A, oneCall(co.wallet(), abi.encodeWithSignature("pay(address,address,uint256)", address(tok), A, 1)));
        vm.prank(C);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 2, 0, nobody(), one(bidId), OUT);
        uint256 x0 = bal(X);
        book.withdraw(bidId);
        assertEq(bal(X) - x0, 2e18);
    }

    /// A record of another chain posted while the bid stood, the company
    /// alone at that moment: the bid is void from the posting, so no sale
    /// settles on one chain only, before or after the record executes.
    function test_unsignedBid_recordPostedAfterIt_noSaleBeforeOrAfter_moneyFree() public {
        uint256 bidId = bidAs(X, 1e18, 2, now_() + 30 days);
        uint256 r = post(co, A, oneCall(COPIES, abi.encodeWithSignature("record(uint256,address)", OTHER_CHAIN, address(0xC0B1))));
        affirmAB(co, r);
        warpPast(co, r);
        vm.prank(C);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 2, 0, nobody(), one(bidId), OUT); // alone still, and void
        co.executeProposal(r);
        vm.prank(C);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.sell(address(tok), 2, 0, nobody(), one(bidId), OUT);
        uint256 x0 = bal(X);
        book.withdraw(bidId);
        assertEq(bal(X) - x0, 2e18);
        assertEq(co.seatsOf(X), 0);
    }

    /// Any holder that will sell into a bid and be paid back off the book
    /// returns the bidder's money before `until`: the proceeds go where the
    /// seller says, the bidder's own address among them. Both forms.
    function test_cooperatingHolder_returnsAnOutsidersMoneyEarly_bothForms() public {
        uint256 ub = bidAs(X, 1e18, 2, now_() + 30 days);
        uint256 sb = bidAcrossAs(X, 1e18, 2, l1(S1), now_() + 30 days);
        uint256 x0 = bal(X);
        vm.prank(C);
        book.sell(address(tok), 2, 0, nobody(), one(ub), X);
        vm.prank(C);
        (bytes32 d, uint256 f,) = book.sellAcross(sb, 2, X, now_() + 1 days);
        book.release(f, r1(k1, d));
        assertEq(bal(X) - x0, 4e18);
        vm.prank(X);
        co.transferSeats(C, 4); // the seats go back off the book
        assertEq(co.seatsOf(C), 4);
        assertEq(bal(address(book)), 0);
    }
}
