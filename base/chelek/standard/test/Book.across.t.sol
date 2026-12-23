// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";

/// The two sources of a lock: a bid across chains and the sale into it (one
/// call that names the deal, holds the seats and locks the price for the
/// seller's term), and a subscription paid to the company's wallet. Every
/// refusal of these entries; `sell` passing over bids across chains; a bid
/// across chains standing through its last second; and a company on either
/// side of a sale across chains.
contract BookAcross is AcrossBase {
    address internal S4;
    uint256 internal k4;

    function setUp() public {
        setUpAcross();
        (S4, k4) = makeAddrAndKey("signer four");
        approveBook(co, book, A, 10);
        approveBook(co, book, B, 6);
    }

    function _bal() internal view returns (uint256) {
        return tok.balanceOf(address(book));
    }

    // =====================================================================
    // a: bids across chains
    // =====================================================================

    function test_bidAcross_escrowsAndRecordsItsSignersAndUntil() public {
        uint256 y0 = tok.balanceOf(Y);
        vm.expectEmit(true, true, false, true, address(book));
        emit BidPlaced(1, Y, address(tok), 25, 4, Y, now_() + 900);
        uint256 id = bidAcrossAs(Y, 25, 4, l2(S1, S2), 900);
        assertEq(tok.balanceOf(Y), y0 - 100);
        assertEq(_bal(), 100);
        (address bidder, address payer, address token, uint256 price, uint256 seats, uint256 until, uint256 posted) =
            book.bidOf(id);
        assertEq(bidder, Y);
        assertEq(payer, Y);
        assertEq(token, address(tok));
        assertEq(price, 25);
        assertEq(seats, 4);
        assertEq(until, now_() + 900);
        assertEq(posted, 0, "a bid with signers names no proposals");
        address[] memory signers = book.signersOf(id);
        assertEq(signers.length, 2);
        assertEq(signers[0], S1);
        assertEq(signers[1], S2);
        // a plain bid answers none
        uint256 plain = placeBid(Y, 1, 1);
        assertEq(book.signersOf(plain).length, 0);
    }

    function test_bidAcross_refusals() public {
        vm.prank(Y);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.bidAcross(address(tok), 10, 1, Y, l1(S1), vm.getBlockTimestamp()); // its last second already here
        vm.prank(Y);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.bidAcross(address(tok), 0, 1, Y, l1(S1), vm.getBlockTimestamp() + 60);
        vm.prank(Y);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.bidAcross(address(tok), 10, 0, Y, l1(S1), vm.getBlockTimestamp() + 60);
        vm.prank(Y);
        vm.expectRevert(ChelekBook.BadList.selector);
        book.bidAcross(address(tok), 10, 1, Y, noSigners(), vm.getBlockTimestamp() + 60);
        vm.prank(Y);
        vm.expectRevert(ChelekBook.BadList.selector);
        book.bidAcross(address(tok), 10, 1, Y, l2(S1, S1), vm.getBlockTimestamp() + 60);
        address[] memory nine = new address[](9);
        for (uint256 i = 0; i < 9; i++) {
            nine[i] = address(uint160(0x5100 + i));
        }
        vm.prank(Y);
        vm.expectRevert(ChelekBook.BadList.selector);
        book.bidAcross(address(tok), 10, 1, Y, nine, vm.getBlockTimestamp() + 60);
        vm.prank(Y);
        vm.expectRevert(ChelekBook.BadList.selector);
        book.bidAcross(address(tok), 10, 1, Y, l2(S1, address(0)), vm.getBlockTimestamp() + 60);
        vm.prank(Y);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.bidAcross(address(tok), 10, 1, X, l1(S1), vm.getBlockTimestamp() + 60); // another's money
        vm.prank(T);
        vm.expectRevert(ChelekBook.NotAdmitted.selector);
        book.bidAcross(address(tok), 10, 1, T, l1(S1), vm.getBlockTimestamp() + 60);
        vm.prank(address(co));
        vm.expectRevert(ChelekBook.NotAdmitted.selector);
        book.bidAcross(address(tok), 10, 1, address(co), l1(S1), vm.getBlockTimestamp() + 60);
        putStub().handOn(Y, address(0xB2));
        vm.prank(Y);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bidAcross(address(tok), 10, 1, Y, l1(S1), vm.getBlockTimestamp() + 60);
        assertEq(_bal(), 0);
        assertEq(book.bidCount(), 0);
    }

    function test_sell_passesOverABidAcross() public {
        uint256 across = bidAcrossAs(Y, 50, 3, l1(S1), 600);
        uint256 plain = placeBid(X, 10, 2);
        address[] memory named = new address[](1);
        named[0] = Y;
        vm.prank(A);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 3, 0, nobody(), one(across), OUT);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 3, 0, named, one(across), OUT);
        vm.prank(A);
        (uint256 sold, uint256 proceeds) = book.sell(address(tok), 5, 0, nobody(), two(across, plain), OUT);
        assertEq(sold, 2);
        assertEq(proceeds, 20);
        (, , , , uint256 left,,) = book.bidOf(across);
        assertEq(left, 3, "the bid across chains is untouched");
        assertEq(co.seatsOf(Y), 0);
        assertEq(co.seatsOf(X), 2);
        (uint256 held,) = heldBy(co, A, address(book));
        assertEq(held, 0);
    }

    function test_sellAcross_refusals() public {
        uint256 across = bidAcrossAs(Y, 10, 3, l1(S1), 600);
        uint256 plain = placeBid(Y, 10, 3);
        // a plain bid
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(plain, 1, OUT, untilOfBid(book, plain));
        // a bid that never was
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(99, 1, OUT, untilOfBid(book, 99));
        // no seats, more than are left, nowhere to be paid
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(across, 0, OUT, untilOfBid(book, across));
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(across, 4, OUT, untilOfBid(book, across));
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(across, 1, address(0), untilOfBid(book, across));
        // the caller's own
        give(tok, A, address(book), 1e6);
        uint256 mine = bidAcrossAs(A, 10, 2, l1(S1), 600);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(mine, 1, OUT, untilOfBid(book, mine));
        // no allowance, or too little
        vm.prank(C);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sellAcross(across, 1, OUT, untilOfBid(book, across));
        approveBook(co, book, C, 1);
        vm.prank(C);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sellAcross(across, 2, OUT, untilOfBid(book, across));
        // a third party with no seats
        vm.prank(X);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sellAcross(across, 1, OUT, untilOfBid(book, across));
        // a bid already gone
        sellAcrossAs(B, across, 3, OUT);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(across, 1, OUT, untilOfBid(book, across));
        // a term not after this second, or past the bid's own last second
        uint256 later = bidAcrossAs(Y, 10, 3, l1(S1), 600);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(later, 1, OUT, now_());
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(later, 1, OUT, untilOfBid(book, later) + 1);
        // a bid past its last second
        vm.warp(untilOfBid(book, later) + 1);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(later, 1, OUT, now_() + 1);
        // and a key no longer current
        uint256 fresh = bidAcrossAs(Y, 10, 3, l1(S1), 600);
        putStub().handOn(A, address(0xA2));
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.sellAcross(fresh, 1, OUT, untilOfBid(book, fresh));
    }

    function test_sellAcross_holdsAndLocksOneDeal_inOneCall() public {
        uint256 id = bidAcrossAs(Y, 30, 5, l2(S1, S2), 1800);
        uint256 t = now_();
        bytes32 expect = specDeal(31337, address(book), 1);
        vm.expectEmit(true, true, false, true, address(book));
        emit Locked(1, expect, Y, address(tok), 60, OUT, t + 1800);
        vm.expectEmit(true, true, true, true, address(book));
        emit Frozen(1, expect, A, Y, 2, t + 1800);
        (bytes32 deal, uint256 f, uint256 lk) = sellAcrossAs(A, id, 2, OUT);
        assertEq(deal, expect);
        FreezeV memory fv = freezeV(book, f);
        LockV memory kv = lockV(book, lk);
        assertEq(fv.deal, deal);
        assertEq(kv.deal, deal);
        assertEq(fv.until, t + 1800);
        assertEq(kv.until, t + 1800);
        assertEq(keccak256(abi.encode(fv.signers)), keccak256(abi.encode(l2(S1, S2))));
        assertEq(kv.signers.length, 0, "the lock names no signers: its hold's release pays it");
        assertEq(fv.seller, A);
        assertEq(fv.to, Y, "the seats are held for the bidder");
        assertEq(fv.seats, 2);
        assertEq(kv.amount, 60, "price times n");
        assertEq(kv.payee, OUT);
        assertEq(kv.payer, Y, "the bid's payer");
        assertEq(kv.token, address(tok));
        (uint256 held, uint256 all) = heldBy(co, A, address(book));
        assertEq(held, 2);
        assertEq(all, 2);
        assertEq(co.seatsOf(A), 10, "the seats stay the seller's");
        (,,,, uint256 left,,) = book.bidOf(id);
        assertEq(left, 3);
        assertEq(_bal(), 150, "nothing has left the book");
        // sold out, the bid stands with nothing left, for a lapsed sale's price to come back to
        sellAcrossAs(B, id, 3, address(0xBB));
        (address bidder,,,, uint256 rest,,) = book.bidOf(id);
        assertEq(bidder, Y);
        assertEq(rest, 0);
        // `collect` never pays the lock of a sale
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk, r2(k1, k2, deal));
        // the receipt moves the seats and pays the seller, in the one release
        book.release(f, r2(k1, k2, deal));
        assertEq(co.seatsOf(Y), 2);
        assertEq(co.seatsOf(A), 8);
        assertEq(tok.balanceOf(OUT), 60);
        assertEq(_bal(), 90);
        assertFalse(lockV(book, lk).live, "the lock is ended");
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lk, r2(k1, k2, deal));
        vm.warp(t + 1801);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lk);
        assertEq(tok.balanceOf(OUT), 60);
        assertEq(_bal(), 90);
    }

    /// A bid across chains stands through its last second: sold into then,
    /// withdrawn after it; what its sales still lock stays locked.
    function test_theLastSecond_governsBidsAcrossChains() public {
        uint256 id = bidAcrossAs(Y, 10, 4, l1(S1), 600);
        uint256 until = untilOfBid(book, id);
        vm.warp(until - 1);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        sellAcrossAs(A, id, 1, OUT);
        vm.warp(until);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        vm.warp(until + 1);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(id, 1, OUT, until + 2);
        // what the bid still holds goes back to its payer
        uint256 y0 = tok.balanceOf(Y);
        book.withdraw(id);
        assertEq(tok.balanceOf(Y), y0 + 30);
        assertEq(_bal(), 10, "the lock alone");
        (address bidder,,,,,,) = book.bidOf(id);
        assertEq(bidder, address(0));
    }

    // =====================================================================
    // b: subscriptions
    // =====================================================================

    function test_subscribe_refusals() public {
        uint256 u = now_() + 600;
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.subscribeAcross(address(tok), 0, 1, X, l1(S1), u);
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.subscribeAcross(address(tok), 100, 0, X, l1(S1), u);
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.subscribeAcross(address(tok), 100, 1, X, l1(S1), now_());
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.subscribeAcross(address(tok), 100, 1, X, l1(S1), now_() - 1);
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadList.selector);
        book.subscribeAcross(address(tok), 100, 1, X, l2(S1, S1), u);
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.subscribeAcross(address(tok), 100, 1, Y, l1(S1), u);
        vm.prank(T);
        vm.expectRevert(ChelekBook.NotAdmitted.selector);
        book.subscribeAcross(address(tok), 100, 1, T, l1(S1), u);
        putStub().handOn(X, address(0xC2));
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.subscribeAcross(address(tok), 100, 1, X, l1(S1), u);
        assertEq(book.lockCount(), 0);
        assertEq(_bal(), 0);
    }

    function test_subscribe_locksForTheWallet_andEitherExitClosesIt() public {
        uint256 u = now_() + 600;
        uint256 x0 = tok.balanceOf(X);
        (bytes32 deal, uint256 lk) = subscribeAs(X, 1000, l1(S1), u);
        assertEq(deal, specDeal(31337, address(book), lk));
        LockV memory kv = lockV(book, lk);
        assertEq(kv.payee, co.wallet());
        assertEq(kv.payer, X);
        assertEq(kv.amount, 1000);
        assertEq(kv.until, u);
        assertFalse(kv.paid);
        TermsV memory tv = termsV(book, lk);
        assertEq(tv.seats, 1);
        assertEq(tv.buyer, X);
        assertEq(tv.bidId, 0);
        assertEq(tv.posted, 0, "a subscription with signers names no proposals");
        assertEq(book.subscriptionOf(deal), lk);
        assertEq(tok.balanceOf(X), x0 - 1000);
        uint256 snap = vm.snapshotState();
        uint256 w0 = tok.balanceOf(co.wallet());
        book.collect(lk, r1(k1, deal));
        assertEq(tok.balanceOf(co.wallet()), w0 + 1000);
        assertEq(tok.balanceOf(X), x0 - 1000);
        assertTrue(lockV(book, lk).paid);
        vm.revertToState(snap);
        vm.warp(u + 1);
        book.unlock(lk);
        assertEq(tok.balanceOf(X), x0);
        assertEq(tok.balanceOf(co.wallet()), w0);
    }

    // =====================================================================
    // a company on either side (s1.2.8)
    // =====================================================================

    /// A company P (P1 15, P2 5) that holds five seats at `co` and is bound there.
    function _companyP() internal returns (Chelek P, ChelekWallet pw) {
        CharterValues memory c = allWeekCharter(keccak256("a company that trades"));
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(address(0xA1), 15);
        c.holders[1] = Chelek.Holder(address(0xA2), 5);
        P = foundCompany(c);
        pw = ChelekWallet(P.wallet());
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.bindWallet, (address(pw), P.ledger())));
        calls[1] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.fund, (address(co))));
        _everySeatOfP(P, calls);
        vm.prank(A);
        co.transferSeats(address(P), 5);
    }

    function _everySeatOfP(Chelek P, Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(P, address(0xA1), calls);
        vm.prank(address(0xA1));
        P.affirm(id);
        vm.prank(address(0xA2));
        P.affirm(id);
        P.executeProposal(id);
    }

    /// The company sells on the paying chain by one structural proposal
    /// (allowance, sale, allowance withdrawn); the deal exists once it has run.
    function test_aCompanySellsAcrossChains_byItsOwnProposal() public {
        (Chelek P,) = _companyP();
        uint256 bidId = bidAcrossAs(Y, 40, 4, l1(S1), 2 * WINDOW);
        Chelek.Call[] memory calls = new Chelek.Call[](3);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.approveSeats, (address(book), 3)));
        calls[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.sellAcross, (bidId, 3, P.ledger(), untilOfBid(book, bidId))));
        calls[2] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.approveSeats, (address(book), 0)));
        uint256 pid = _everySeatOfP(P, calls);
        (,, bool structural,,,,,,,,) = P.proposalOf(pid);
        assertTrue(structural);
        assertEq(co.seatAllowance(address(P), address(book)), 0, "no allowance outlives the act");
        FreezeV memory f = freezeV(book, 1);
        LockV memory k = lockV(book, 1);
        assertEq(f.seller, address(P));
        assertEq(f.to, Y);
        assertEq(f.deal, k.deal);
        assertEq(k.payee, P.ledger());
        (uint256 held,) = heldBy(co, address(P), address(book));
        assertEq(held, 3);
        book.release(1, r1(k1, k.deal)); // the seats and, in the same call, the price
        assertEq(co.seatsOf(Y), 3);
        assertEq(co.seatsOf(address(P)), 2);
        assertEq(tok.balanceOf(P.ledger()), 120);
        assertFalse(lockV(book, 1).live, "the lock is ended");
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(1, r1(k1, k.deal));
        vm.warp(k.until + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(1);
        assertEq(tok.balanceOf(P.ledger()), 120);
    }

    /// The company holds seats on another chain for a deal named elsewhere, by one structural proposal.
    function test_aCompanyHoldsItsSeats_forADealNamedElsewhere() public {
        (Chelek P,) = _companyP();
        bytes32 deal = keccak256("a deal named on the paying chain");
        Chelek.Call[] memory calls = new Chelek.Call[](3);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.approveSeats, (address(book), 2)));
        calls[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.freeze, (deal, X, 2, l2(S1, S2), now_() + 3 * WINDOW)));
        calls[2] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.approveSeats, (address(book), 0)));
        _everySeatOfP(P, calls);
        assertEq(freezeV(book, 1).seller, address(P));
        vm.prank(address(P));
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeats(B, 4);
        book.release(1, r2(k1, k2, deal));
        assertEq(co.seatsOf(X), 2);
    }
}
