// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Vm} from "forge-std/Vm.sol";
import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {FA4Token, FA4Hook} from "./FA4.model.t.sol";
import {BookBase} from "./BookBase.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";

/// FA4 gaps: rules of the book the library suite did not pin, each found by
/// a mutant that lived (audit round a4, seat FUZZ).
contract FA4Gaps is R0Base {
    FA4Token internal wt;
    FA4Hook internal hk;

    function setUp() public {
        setUpR0();
        wt = new FA4Token();
        hk = new FA4Hook(book);
        wt.setHook(address(hk));
        address[3] memory bs = [X, Y, Z];
        for (uint256 i = 0; i < 3; i++) {
            wt.mint(bs[i], 1e30);
            vm.prank(bs[i]);
            wt.approve(address(book), type(uint256).max);
        }
    }

    function _bidW(address who, uint256 price, uint256 n, uint256 until) internal returns (uint256 id) {
        uint256 posted = co.proposalCount();
        vm.prank(who);
        id = book.bid(address(wt), price, n, who, until, posted);
    }

    function _seen(uint256 before) internal view {
        assertGt(hk.seen(), before, "the hook was not reached");
        assertEq(hk.bad(), 0, hk.why());
    }

    // ---- every write before the call it makes, read from inside the token's transfer ----

    function test_gap_bid_theBidStandsBeforeItsMoneyIsPulled() public {
        uint256 s = hk.seen();
        hk.arm(1, book.bidCount() + 1, 0, bytes32(0), X, 3);
        uint256 id = _bidW(X, 100, 3, now_() + WINDOW);
        hk.disarm();
        assertEq(id, 1);
        _seen(s);
    }

    function test_gap_subscribe_theLockAndItsDealStandBeforeTheMoneyIsPulled() public {
        uint256 lk = book.lockCount() + 1;
        bytes32 deal = specDeal(block.chainid, address(book), lk);
        uint256 s = hk.seen();
        hk.arm(2, lk, 0, deal, address(0), 0);
        uint256 u = now_() + WINDOW;
        vm.prank(X);
        book.subscribeAcross(address(wt), 100, 2, X, l1(S1), u);
        hk.disarm();
        _seen(s);
    }

    function test_gap_withdraw_theBidIsGoneBeforeItsMoneyLeaves() public {
        uint256 id = _bidW(X, 100, 3, now_() + WINDOW);
        vm.warp(now_() + WINDOW + 1);
        uint256 s = hk.seen();
        hk.arm(3, id, 0, bytes32(0), address(0), 0);
        book.withdraw(id);
        hk.disarm();
        _seen(s);
    }

    function test_gap_collect_theLockIsEndedBeforeItPays() public {
        uint256 u = now_() + WINDOW;
        vm.prank(X);
        (bytes32 deal, uint256 lk) = book.subscribeAcross(address(wt), 100, 2, X, l1(S1), u);
        uint256 s = hk.seen();
        hk.arm(4, lk, 0, bytes32(0), address(0), 0);
        book.collect(lk, r1(k1, deal));
        hk.disarm();
        _seen(s);
    }

    function test_gap_release_theHoldAndTheLockAreEndedBeforeTheLockPays() public {
        uint256 u = now_() + WINDOW;
        vm.prank(X);
        uint256 id = book.bidAcross(address(wt), 100, 2, X, l1(S1), u);
        (bytes32 deal, uint256 fz, uint256 lk) = sellAcrossAs(A, id, 2, now_() + WINDOW);
        uint256 s = hk.seen();
        hk.arm(4, lk, fz, bytes32(0), address(0), 0);
        book.release(fz, r1(k1, deal));
        hk.disarm();
        _seen(s);
        assertEq(co.seatsOf(X), 2);
    }

    function test_gap_unlock_theLockIsEndedBeforeItsMoneyReturns() public {
        uint256 u = now_() + WINDOW;
        vm.prank(X);
        (, uint256 lk) = book.subscribeAcross(address(wt), 100, 2, X, l1(S1), u);
        vm.warp(now_() + WINDOW + 1);
        uint256 s = hk.seen();
        hk.arm(5, lk, 0, bytes32(0), address(0), 0);
        book.unlock(lk);
        hk.disarm();
        _seen(s);
    }

    /// `Restored` names the bid, then the lock: told apart where the two numbers differ.
    function test_gap_events_restoredNamesTheBidThenTheLock() public {
        bidAcrossAs(Y, 7, 1, l1(S1), now_() + 4 * WINDOW);
        uint256 id = bidAcrossAs(X, 7, 2, l1(S1), now_() + 4 * WINDOW);
        (,, uint256 lk) = sellAcrossAs(A, id, 2, now_() + WINDOW);
        assertEq(id, 2);
        assertEq(lk, 1);
        vm.warp(now_() + WINDOW + 1);
        vm.expectEmit(true, true, false, true, address(book));
        emit Restored(2, 1, 2);
        book.unlock(lk);
    }

    // ---- the receipt's bound on s, at the bound itself ----

    uint256 internal constant HALF = 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;

    function _inv(uint256 a) internal view returns (uint256) {
        (bool ok, bytes memory out) = address(5).staticcall(abi.encodePacked(uint256(32), uint256(32), uint256(32), a, ORDER - 2, ORDER));
        require(ok, "modexp");
        return abi.decode(out, (uint256));
    }

    /// A key whose signature over the receipt of `deal` has s exactly half the
    /// order: the nonce is chosen first, then the key solves s = k^-1 (z + r d).
    function _halfSigner(bytes32 deal) internal returns (address signer, bytes memory atHalf, bytes memory twin) {
        uint256 k = 0xFA4C0FFEE;
        Vm.Wallet memory w = vm.createWallet(k);
        uint256 r = w.publicKeyX % ORDER;
        uint8 v = (w.publicKeyY & 1) == 0 ? 27 : 28;
        uint256 z = uint256(specDigest(deal)) % ORDER;
        uint256 d = mulmod(addmod(mulmod(HALF, k, ORDER), ORDER - z, ORDER), _inv(r), ORDER);
        signer = vm.addr(d);
        assertEq(ecrecover(specDigest(deal), v, bytes32(r), bytes32(HALF)), signer, "the constructed signature");
        atHalf = abi.encodePacked(bytes32(r), bytes32(HALF), v);
        twin = abi.encodePacked(bytes32(r), bytes32(ORDER - HALF), v == 27 ? uint8(28) : uint8(27));
        assertEq(ecrecover(specDigest(deal), v == 27 ? 28 : 27, bytes32(r), bytes32(ORDER - HALF)), signer, "the twin");
    }

    function test_gap_receipt_sAtHalfTheOrderIsTaken_itsTwinJustAboveIsNot() public {
        bytes32 deal = specDeal(block.chainid, address(book), book.lockCount() + 1);
        (address signer, bytes memory atHalf, bytes memory twin) = _halfSigner(deal);
        (bytes32 d_, uint256 lk) = subscribeAs(X, 10, 1, l1(signer), now_() + WINDOW);
        assertEq(d_, deal);
        bytes[] memory s = new bytes[](1);
        s[0] = twin;
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk, s);
        s[0] = atHalf;
        book.collect(lk, s);
        assertEq(bal(co.wallet()), 10);
    }

    // ---- who acts, and in what order the refusals come ----

    /// A former key no binding admits is refused as a former key: the
    /// caller's currency is read before its admission.
    function test_gap_bid_aFormerKeyUnbound_isRefusedAsAFormerKey() public {
        address K = address(0x3001);
        address K2 = address(0x3002);
        tok.mint(K, 1e9);
        vm.prank(K);
        tok.approve(address(book), type(uint256).max);
        handOn(K, K2);
        uint256 posted = co.proposalCount();
        uint256 until = now_() + WINDOW;
        vm.prank(K);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bid(address(tok), 1, 1, K, until, posted);
        vm.prank(K);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.subscribe(address(tok), 1, 1, K, until, posted + 1);
    }

    // ---- what is written stays written: no key's successor is read for it ----

    function test_gap_sell_theSeatsGoToTheBidderAsWritten_notItsSuccessor() public {
        uint256 id = bidAs(X, 7, 2, now_() + WINDOW);
        handOn(X, address(0x3003));
        sellAs(A, 2, one(id));
        assertEq(co.seatsOf(X), 2);
        assertEq(co.seatsOf(address(0x3003)), 0);
    }

    function test_gap_release_theSeatsGoToToAsWritten_andTheSalePaysToAsWritten() public {
        uint256 id = bidAcrossAs(X, 7, 2, l1(S1), now_() + WINDOW);
        (bytes32 deal, uint256 fz, uint256 lk) = sellAcrossAs(A, id, 2, now_() + WINDOW);
        handOn(X, address(0x3003));
        handOn(OUT, address(0x3004));
        uint256 out0 = bal(OUT);
        uint256 z0 = bal(address(0x3004));
        book.release(fz, r1(k1, deal));
        assertEq(co.seatsOf(X), 2);
        assertEq(co.seatsOf(address(0x3003)), 0);
        assertEq(bal(OUT) - out0, 14);
        assertEq(bal(address(0x3004)), z0);
        (address payer,,,,,,, bool live, bool paid) = book.lockOf(lk);
        assertEq(payer, X);
        assertTrue(!live && paid);
    }

    function test_gap_sellAcross_theLockNamesTheBidsPayerAsWritten() public {
        uint256 id = bidAcrossAs(X, 7, 2, l1(S1), now_() + WINDOW);
        handOn(X, address(0x3003));
        (,, uint256 lk) = sellAcrossAs(A, id, 1, now_() + WINDOW);
        (address payer,,,,,,,,) = book.lockOf(lk);
        assertEq(payer, X, "the lock's payer is the bid's record");
        vm.warp(now_() + WINDOW + 1);
        uint256 w0 = bal(address(0x3003));
        book.unlock(lk);
        assertEq(bal(address(0x3003)) - w0, 7, "and its money returns to that record's current key");
    }

    // ---- mint: the subscription's own signers, and the price before the act ----

    function test_gap_mint_theSubscriptionsOwnSignersAreRead_notTheNotes() public {
        (bytes32 deal, uint256 lk) = subscribeAs(X, 10, 1, l1(S2), now_() + 4 * WINDOW);
        uint256 pid = postMint(X, 1, deal, l1(S1), now_() + 4 * WINDOW);
        passAndFinalize(co, pid);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, r1(k1, deal));
        (,,,,,,, bool live,) = book.lockOf(lk);
        assertTrue(live);
    }

    /// The price reaches the wallet before the act runs: a minting that spends
    /// the price it brings, in its own calls, runs.
    function test_gap_mint_thePriceIsInTheWalletBeforeTheActRuns() public {
        (bytes32 deal,) = subscribeAs(X, 10, 1, l1(S1), now_() + 4 * WINDOW);
        address w = co.wallet();
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(book), 0, noteData(deal, l1(S1), now_() + 4 * WINDOW));
        calls[1] = Chelek.Call(w, 0, abi.encodeWithSignature("pay(address,address,uint256)", address(tok), OUT, 10));
        uint256 pid = postRaw(co, calls, 0, oneIssue(X, address(book), 1, 0));
        affirmAB(co, pid);
        warpPast(co, pid);
        uint256 out0 = bal(OUT);
        book.mint(pid, r1(k1, deal));
        assertEq(bal(OUT) - out0, 10);
        assertEq(co.seatsOf(X), 1);
    }
}

/// FA4 gaps at a company that buys from its own wallet: the bidder and the
/// payer are two addresses, and each event names each where it should.
contract FA4GapsCompany is BookBase {
    event Locked(
        uint256 indexed lockId, bytes32 indexed deal, address payer, address token, uint256 amount, address payee, uint256 until
    );

    Chelek internal P;
    address internal P1 = address(0xA1);
    address internal P2 = address(0xA2);
    ChelekWallet internal pw;

    function setUp() public {
        setUpBook();
        CharterValues memory c = allWeekCharter(keccak256("FA4 investing company"));
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(P1, 15);
        c.holders[1] = Chelek.Holder(P2, 5);
        P = foundCompany(c);
        pw = ChelekWallet(P.wallet());
        tok.mint(address(pw), 1e24);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.bindWallet, (address(pw), P.ledger())));
        calls[1] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.fund, (address(co))));
        P.executeProposal(_postAtP(calls));
    }

    function _postAtP(Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(P, P1, calls);
        vm.prank(P1);
        P.affirm(id);
        vm.prank(P2);
        P.affirm(id);
    }

    function _order(bytes memory orderCall, uint256 amount) internal view returns (Chelek.Call[] memory calls) {
        calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), amount)));
        calls[1] = Chelek.Call(address(book), 0, orderCall);
    }

    function test_gap_events_aBidFromAWallet_namesTheBidderAndThePayerApart() public {
        uint256 until = vm.getBlockTimestamp() + LIFE;
        uint256 id = _postAtP(_order(abi.encodeCall(ChelekBook.bid, (address(tok), 500, 3, address(pw), until, postedOf(book))), 1500));
        vm.expectEmit(true, true, false, true, address(book));
        emit BidPlaced(1, address(P), address(tok), 500, 3, address(pw), until);
        P.executeProposal(id);
        vm.warp(until + 1);
        vm.expectEmit(true, true, false, true, address(book));
        emit Withdrawn(1, address(P), 1500);
        book.withdraw(1);
    }

    function test_gap_events_aSubscriptionFromAWallet_namesTheSubscriberAndThePayerApart() public {
        uint256 until = vm.getBlockTimestamp() + LIFE;
        bytes32 deal = keccak256(abi.encode(block.chainid, address(book), uint256(1)));
        address[] memory s = new address[](1);
        s[0] = address(0x51);
        uint256 id = _postAtP(_order(abi.encodeCall(ChelekBook.subscribeAcross, (address(tok), 500, 2, address(pw), s, until)), 1000));
        address cw = co.wallet();
        vm.expectEmit(true, true, false, true, address(book));
        emit Locked(1, deal, address(pw), address(tok), 1000, cw, until);
        vm.expectEmit(true, true, true, true, address(book));
        emit Subscribed(1, deal, address(P), 500, 2);
        P.executeProposal(id);
    }

    function _bidAtP(uint256 price, uint256 n) internal returns (uint256) {
        uint256 until = vm.getBlockTimestamp() + LIFE;
        P.executeProposal(_postAtP(_order(abi.encodeCall(ChelekBook.bid, (address(tok), price, n, address(pw), until, postedOf(book))), price * n)));
        return book.bidCount();
    }

    /// `buyers` names bidders: a bid a company placed from its wallet is
    /// named by the company, not by the wallet that paid it.
    function test_gap_sell_buyersNamesTheBidder_notThePayer() public {
        uint256 id = _bidAtP(500, 2);
        vm.prank(A);
        co.approveSeats(address(book), 10);
        address[] memory buyers = new address[](1);
        buyers[0] = address(P);
        uint256[] memory ids = new uint256[](1);
        ids[0] = id;
        vm.prank(A);
        (uint256 sold, uint256 proceeds) = book.sell(address(tok), 2, 0, buyers, ids, address(0xBEEF));
        assertEq(sold, 2);
        assertEq(proceeds, 1000);
        assertEq(co.seatsOf(address(P)), 2);
    }

    /// A seller passes over the bids it placed itself: the bid's bidder is
    /// read, so a company selling passes over a bid it paid from its wallet
    /// and fills the next.
    function test_gap_sell_aCompanyPassesOverItsOwnBid_readByTheBidderNotThePayer() public {
        uint256 first = _bidAtP(500, 2);
        vm.prank(A);
        co.approveSeats(address(book), 10);
        sellInto(A, 2, 0, one(first));
        assertEq(co.seatsOf(address(P)), 2);
        uint256 own = _bidAtP(400, 1);
        uint256 xs = placeBid(X, 300, 1);
        uint256[] memory ids = new uint256[](2);
        (ids[0], ids[1]) = (own, xs);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.approveSeats, (address(book), 1)));
        calls[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.sell, (address(tok), 1, 0, new address[](0), ids, address(0xBEEF))));
        P.executeProposal(_postAtP(calls));
        assertEq(co.seatsOf(X), 1);
        assertEq(co.seatsOf(address(P)), 1);
        assertEq(tok.balanceOf(address(0xBEEF)), 300);
        (address bidder,,,, uint256 left,,) = book.bidOf(own);
        assertEq(bidder, address(P));
        assertEq(left, 1);
    }

    /// A seller cannot sell into a bid it placed itself, read by the bid's
    /// bidder: a company cannot sell into a bid with signers it paid from its wallet.
    function test_gap_sellAcross_aCompanyCannotSellIntoItsOwnBid() public {
        uint256 first = _bidAtP(500, 2);
        vm.prank(A);
        co.approveSeats(address(book), 10);
        sellInto(A, 2, 0, one(first));
        uint256 until = vm.getBlockTimestamp() + LIFE;
        address[] memory s = new address[](1);
        s[0] = address(0x51);
        P.executeProposal(_postAtP(_order(abi.encodeCall(ChelekBook.bidAcross, (address(tok), 400, 1, address(pw), s, until)), 400)));
        uint256 own = book.bidCount();
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.approveSeats, (address(book), 1)));
        calls[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.sellAcross, (own, 1, address(0xBEEF), until)));
        uint256 id = _postAtP(calls);
        vm.expectRevert(abi.encodeWithSelector(Chelek.CallFailed.selector, 1, abi.encodeWithSelector(ChelekBook.BadSale.selector)));
        P.executeProposal(id);
    }
}
