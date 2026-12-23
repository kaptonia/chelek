// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {MockERC20} from "./MockERC20.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// A token one administrator can stop: the issuer, a third party, or the buyer itself.
contract AdvK5AdminTok is MockERC20 {
    address public admin;
    bool public paused;

    constructor(address admin_) {
        admin = admin_;
    }

    function setPaused(bool p) external {
        require(msg.sender == admin, "admin");
        paused = p;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        require(!paused, "paused");
        _move(msg.sender, to, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        require(!paused, "paused");
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - value;
        _move(from, to, value);
        return true;
    }
}

/// ADV, round 5: the round-four sentences of the book's document, run as
/// written, and the sale across chains under a closed company and under a
/// standing issue.
contract AdvK5Sale is AcrossBase {
    address internal ISSUER = address(0x155E);
    Chelek internal co2; // the company's copy on "chain Q", here a second company and book
    ChelekBook internal book2;

    function setUp() public {
        setUpAcross();
        co2 = foundCompany(allWeekCharter(keccak256("the copy on Q")));
        bind(co2, A, FA);
        bind(co2, B, FB);
        bind(co2, C, FC);
        book2 = ChelekBook(bookLogic.open(address(co2)));
        admit(co2, X);
        admit(co2, Y);
    }

    // ------------------------------------------------------------------
    // §5, §12: "A deal's name does not repeat within one history of its chain"
    // ------------------------------------------------------------------

    function test_advk5_deal_unrepeatedWithinOneHistory_andOnlyThere() public {
        approveBook(co, book, A, 10);
        bytes32[] memory deals = new bytes32[](8);
        uint256 bid = bidAcrossAs(X, 2, 10, l1(S1), 500);
        (deals[0],,) = sellAcrossAs(A, bid, 1, OUT);
        (deals[1],) = subscribeAs(Y, 7, l1(S2), now_() + 500);
        (deals[2],,) = sellAcrossAs(A, bid, 2, OUT);
        (deals[3],) = subscribeAs(Z, 9, l2(S1, S2), now_() + 500);
        // the other company's book on the same chain counts its locks from one too
        give(tok, Y, address(book2), 1e30);
        vm.prank(Y);
        (deals[4],) = book2.subscribeAcross(address(tok), 7, 1, Y, l1(S2), now_() + 500);
        vm.prank(Y);
        (deals[5],) = book2.subscribeAcross(address(tok), 7, 1, Y, l1(S2), now_() + 500);
        // the same book's lock 1 under another chain id
        deals[6] = specDeal(block.chainid + 1, address(book), 1);
        deals[7] = specDeal(block.chainid, address(book), 5); // not yet made
        for (uint256 i = 0; i < deals.length; i++) {
            for (uint256 j = 0; j < i; j++) {
                assertTrue(deals[i] != deals[j], "a deal's name repeats");
            }
        }
        for (uint256 id = 1; id <= 4; id++) {
            assertEq(lockV(book, id).deal, specDeal(block.chainid, address(book), id));
        }
        // nothing at the book carries the name of lock 5 before lock 5 is made
        assertEq(lockV(book, 5).deal, bytes32(0));

        // within another history the same number names another lock: the
        // name is unique within a history and nowhere else (the client acts on final blocks)
        uint256 snap = vm.snapshotState();
        (bytes32 d5a,, uint256 lockA) = sellAcrossAs(A, bid, 1, OUT);
        LockV memory ka = lockV(book, lockA);
        vm.revertToState(snap);
        (bytes32 d5b, uint256 lockB) = subscribeAs(W, 11, l1(S3), now_() + 500);
        LockV memory kb = lockV(book, lockB);
        assertEq(lockA, lockB);
        assertEq(d5a, d5b);
        assertEq(d5a, deals[7]);
        assertTrue(ka.payee != kb.payee && ka.amount != kb.amount);
    }

    // ------------------------------------------------------------------
    // §12: "from the second after `until` the seats come back at once by
    // `thaw` and the money by `unlock` once the token moves"
    // ------------------------------------------------------------------

    function _adminBid(AdvK5AdminTok t, address bidder, uint256 price, uint256 seats, uint256 hold)
        internal
        returns (uint256 id)
    {
        t.mint(bidder, 1e30);
        vm.prank(bidder);
        t.approve(address(book), type(uint256).max);
        vm.prank(bidder);
        id = book.bidAcross(address(t), price, seats, bidder, l1(S1), vm.getBlockTimestamp() + hold);
    }

    function test_advk5_afterUntil_seatsAtOnceByThaw_moneyByUnlockWhenTheTokenMoves() public {
        AdvK5AdminTok t = new AdvK5AdminTok(ISSUER);
        uint256 bidId = _adminBid(t, X, 5, 3, 100);
        approveBook(co, book, A, 3);
        uint256 x0 = t.balanceOf(X);
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, 2, OUT);
        uint256 until = lockV(book, lid).until;
        assertEq(freezeV(book, fid).until, until);

        vm.warp(until - 1);
        vm.prank(ISSUER);
        t.setPaused(true);
        vm.warp(until);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, r1(k1, deal));

        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fid, r1(k1, deal));
        // the seats: back at once
        book.thaw(fid);
        (uint256 mine,) = heldBy(co, A, address(book));
        assertEq(mine, 0);
        assertEq(co.seatsOf(A), 10);
        vm.prank(A);
        co.transferSeats(Y, 2); // free to move again
        // the money: not while the token is stopped, and nothing else can take it
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.unlock(lid);
        assertTrue(lockV(book, lid).live);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(lid, r1(k1, deal));
        vm.warp(until + 30 days);
        vm.prank(ISSUER);
        t.setPaused(false);
        book.unlock(lid);
        assertEq(t.balanceOf(X), x0 + 10);
        assertEq(t.balanceOf(OUT), 0);
        assertEq(t.balanceOf(address(book)), 5); // the bid's last seat
    }

    // ------------------------------------------------------------------
    // §12: "an issuer that stops transfers before the lock's last second
    // ends as the buyer's own stop does"
    // ------------------------------------------------------------------

    struct End {
        uint256 aSeatsP;
        uint256 xSeatsP;
        uint256 aSeatsQ;
        uint256 xSeatsQ;
        uint256 xMoney;
        uint256 outMoney;
        uint256 bookMoney;
        bool lockLive;
    }

    function _course(address admin) internal returns (End memory e) {
        AdvK5AdminTok t = new AdvK5AdminTok(admin);
        uint256 bidId = _adminBid(t, X, 5, 2, 400);
        approveBook(co, book, A, 2);
        approveBook(co2, book2, A, 2);
        (bytes32 deal, uint256 fidP, uint256 lid) = sellAcrossAs(A, bidId, 2, OUT);
        uint256 untilP = lockV(book, lid).until;
        // on chain Q, on the final block of the sale: the seller's hold to the buyer, ending earlier
        vm.prank(A);
        uint256 fidQ = book2.freeze(deal, X, 2, l1(S1), untilP - 100);
        // the buyer receipts, and before the last second of the lock the token stops
        bytes[] memory rc = r1(k1, deal);
        vm.prank(admin);
        t.setPaused(true);
        book2.release(fidQ, rc);
        vm.warp(untilP);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fidP, rc);
        vm.warp(untilP + 1);
        book.thaw(fidP);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.unlock(lid);
        e.lockLive = lockV(book, lid).live;
        vm.prank(admin);
        t.setPaused(false);
        book.unlock(lid);
        e.aSeatsP = co.seatsOf(A);
        e.xSeatsP = co.seatsOf(X);
        e.aSeatsQ = co2.seatsOf(A);
        e.xSeatsQ = co2.seatsOf(X);
        e.xMoney = t.balanceOf(X);
        e.outMoney = t.balanceOf(OUT);
        e.bookMoney = t.balanceOf(address(book));
    }

    function test_advk5_issuerStop_endsAsTheBuyersOwnStop() public {
        uint256 snap = vm.snapshotState();
        End memory byIssuer = _course(ISSUER);
        vm.revertToState(snap);
        End memory byBuyer = _course(X);
        assertEq(abi.encode(byIssuer), abi.encode(byBuyer));
        // and what that end is: Q's seats went on the receipt, P's came back, the money came back
        assertEq(byIssuer.xSeatsQ, 2);
        assertEq(byIssuer.aSeatsQ, 8);
        assertEq(byIssuer.aSeatsP, 10);
        assertEq(byIssuer.xSeatsP, 0);
        assertEq(byIssuer.xMoney, 1e30);
        assertEq(byIssuer.outMoney, 0);
        assertEq(byIssuer.bookMoney, 0);
        assertTrue(byIssuer.lockLive);
    }

    // ------------------------------------------------------------------
    // a closed company: seats still move, are approved and held, so a
    // sale on the chain of the money goes or comes back whole
    // ------------------------------------------------------------------

    function _close(Chelek c) internal {
        uint256 id = post(c, A, oneCall(address(c), abi.encodeCall(Chelek.setSuccessor, (address(0x5CC)))));
        vm.prank(A);
        c.affirm(id);
        vm.prank(B);
        c.affirm(id);
        warpPast(c, id);
        c.executeProposal(id);
        assertEq(c.successor(), address(0x5CC));
    }

    function test_advk5_closedCompany_aSaleInFlight_stillGoesTogether() public {
        approveBook(co, book, A, 3);
        uint256 bidId = bidAcrossAs(X, 4, 3, l1(S1), 30 days);
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, 3, OUT);
        _close(co);
        vm.prank(A);
        vm.expectRevert(Chelek.Closed.selector);
        co.propose(0, oneCall(address(co), ""), address(0), 0, new Chelek.Issue[](0), bytes32(0));
        uint256 out0 = tok.balanceOf(OUT);
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT) - out0, 12);
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatsOf(A), 7);
        assertFalse(lockV(book, lid).live);
    }

    function test_advk5_closedCompany_aSaleAfterTheClose_comesBackWhole() public {
        _close(co);
        approveBook(co, book, A, 3);
        uint256 bidId = bidAcrossAs(X, 4, 3, l1(S1), 100);
        uint256 x0 = tok.balanceOf(X);
        (, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, 3, OUT);
        assertEq(tok.balanceOf(X), x0); // the money left the bid for the lock, not the book
        vm.warp(lockV(book, lid).until + 1);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(co.seatsOf(A), 10);
        assertEq(tok.balanceOf(X), x0 + 12);
        assertEq(tok.balanceOf(OUT), 0);
    }

    // ------------------------------------------------------------------
    // a standing issue: a sale's hold and release change nothing it reads
    // ------------------------------------------------------------------

    function test_advk5_standingIssue_aSaleAcrossBesideIt_andTheMintStillFires() public {
        // a subscription and its minting, finalized: it stands
        (bytes32 dSub, uint256 lSub) = subscribeAs(Z, 50, l1(S2), now_() + 30 days);
        uint256 pid = postMint(Z, 2, dSub, l1(S2), now_() + 30 days);
        passAndFinalize(co, pid);
        assertEq(co.standing(), pid + 1);
        // beside it a sale across chains: hold, then release on its receipt
        approveBook(co, book, B, 2);
        uint256 bidId = bidAcrossAs(Y, 3, 2, l1(S1), 1 days);
        (bytes32 dSale, uint256 fid,) = sellAcrossAs(B, bidId, 2, OUT);
        assertEq(co.standing(), pid + 1);
        book.release(fid, r1(k1, dSale));
        assertEq(co.seatsOf(Y), 2);
        assertEq(co.seatCount(), 20);
        // the standing issue fires on its own receipt, untouched by the sale; while it stands its
        // price leaves the book only with its seats
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lSub, r1(k2, dSub));
        uint256 w0 = tok.balanceOf(co.wallet());
        book.mint(pid, r1(k2, dSub));
        assertEq(tok.balanceOf(co.wallet()), w0 + 50, "the price with the seats");
        assertEq(co.seatsOf(Z), 2);
        assertEq(co.seatCount(), 22);
        assertEq(co.standing(), 0);
    }
}
