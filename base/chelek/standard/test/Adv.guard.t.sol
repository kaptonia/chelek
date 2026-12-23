// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// The seat-holding half of a bidder: holds seats at the company, has approved
/// the book, and sells into whatever bid its owner names.
contract AdvSellerHalf {
    function approve(Chelek co, address book) external {
        co.approveSeats(book, type(uint256).max);
    }

    function sellInto(ChelekBook book, address token, uint256 n, uint256 bidId, address to) external {
        uint256[] memory ids = new uint256[](1);
        ids[0] = bidId;
        book.sell(token, n, 0, new address[](0), ids, to);
    }
}

/// A bidder that holds no seat of its own but owns an `AdvSellerHalf` with
/// one seat: it empties its own bid at any moment by selling the one seat
/// into it and taking it back, as often as the bid has seats, in one call.
contract AdvYanker {
    AdvSellerHalf public half;

    constructor() {
        half = new AdvSellerHalf();
    }

    function admit(Chelek co) external {
        co.bindWallet(address(this), address(0));
        co.acceptFunding(address(this));
    }

    function approveHalf(Chelek co, address book) external {
        half.approve(co, book);
    }

    function placeBid(ChelekBook book, MockERC20 t, uint256 price, uint256 seats) external returns (uint256 id) {
        t.approve(address(book), type(uint256).max);
        id = book.bid(address(t), price, seats, address(this), block.timestamp + 400 days, Chelek(book.company()).proposalCount());
    }

    /// Fills its own bid seat by seat from its other half, the money coming home to this contract.
    function yank(Chelek co, ChelekBook book, address token, uint256 bidId) external {
        while (true) {
            (address bidder,,,, uint256 left,,) = book.bidOf(bidId);
            if (bidder == address(0) || left == 0) break;
            half.sellInto(book, token, 1, bidId, address(this));
            co.transferSeats(address(half), 1);
        }
    }
}

/// ADV: a standing bid's money stays through its `until`, against the
/// bidder who holds a seat elsewhere: a fill by the bidder's own other
/// address is the one way back before that second, known and not closed,
/// and it pays the escrow back at once.
contract AdvGuard is BookBase {
    function setUp() public {
        setUpBook(); // A 10, B 6, C 4 at `co`; X, Y, Z, W admitted and funded
        vm.prank(B);
        co.approveSeats(address(book), type(uint256).max);
    }

    /// The bidder X shows a high bid and a low one; it also holds seats at
    /// address C. An honest seller B sends a sale into both with the low one
    /// as its least price. X, seeing B's sale in the pool, empties its high
    /// bid first by selling C's seats into it: the escrow comes home to X's
    /// hand at once, before its last second, and B's sale fills the low bid.
    function test_selfFill_emptiesTheTopBidAtOnce_andTheSaleFillsTheLowOne() public {
        // attacker: X is the bidder, C is its seat-holding address
        uint256 hi = placeBid(X, 1000, 4);
        uint256 lo = placeBid(X, 600, 4);
        vm.prank(C);
        co.approveSeats(address(book), 4);
        uint256 xBefore = tok.balanceOf(X);
        uint256 bBefore = tok.balanceOf(OUT);

        // the front-run, in the seller's block, ahead of the seller
        vm.prank(C);
        (uint256 s1, uint256 p1) = book.sell(address(tok), 4, 0, nobody(), one(hi), X);
        assertEq(s1, 4);
        assertEq(p1, 4000);
        (address gone,,,,,,) = book.bidOf(hi);
        assertEq(gone, address(0), "the top bid is gone with no request");

        // the honest sale lands in the same block
        vm.prank(B);
        (uint256 sold, uint256 proceeds) = book.sell(address(tok), 4, 600, nobody(), two(hi, lo), OUT);
        assertEq(sold, 4);
        assertEq(proceeds, 2400, "the seller gets the low bid, not the quote it saw");
        assertEq(tok.balanceOf(OUT) - bBefore, 2400);

        // the attacker: its 4000 of escrow came straight back, it holds 8 seats
        // (its own 4 moved from C to X, and B's 4) and paid 2400 for B's four
        assertEq(tok.balanceOf(X) - xBefore, 4000);
        assertEq(co.seatsOf(X), 8);
        assertEq(co.seatsOf(C), 0);
        emit log_named_uint("the seller's loss against the quote it saw", 4 * 1000 - 2400);
    }

    /// One seat is enough: a contract bidder with a one-seat other half empties a bid of any size in one call.
    function test_selfFill_oneSeatEmptiesABidOfTwentySeats_inOneTransaction() public {
        AdvYanker y = new AdvYanker();
        y.admit(co);
        tok.mint(address(y), 1e24);
        address half = address(y.half());
        vm.prank(A);
        co.transferSeats(half, 1); // the attacker holds one seat
        y.approveHalf(co, address(book));
        uint256 id = y.placeBid(book, tok, 1000, 20);
        uint256 before = tok.balanceOf(address(y));
        uint256 g0 = gasleft();
        y.yank(co, book, address(tok), id);
        uint256 used = g0 - gasleft();
        (address gone,,,,,,) = book.bidOf(id);
        assertEq(gone, address(0));
        assertEq(tok.balanceOf(address(y)) - before, 20_000, "the whole escrow is back in the bidder's hand");
        assertEq(co.seatsOf(address(y.half())), 1, "and the seat is where it started");
        assertEq(co.seatsOf(address(y)), 0);
        emit log_named_uint("gas to empty a 20-seat bid with one seat", used);
        emit log_named_uint("gas per seat of the bid", used / 20);
        // an honest seller now finds nothing
        vm.prank(B);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), OUT);
    }

    /// The same bidder without a seat anywhere cannot: its escrow leaves only by a fill or after the bid's last second.
    function test_withoutASeat_theMoneyStaysThroughUntil() public {
        uint256 id = placeBid(X, 1000, 4);
        vm.warp(untilOfBid(book, id));
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        // X cannot sell into its own bid
        vm.prank(X);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), X);
        vm.prank(B);
        (uint256 sold,) = book.sell(address(tok), 4, 0, nobody(), one(id), OUT);
        assertEq(sold, 4);
    }
}
