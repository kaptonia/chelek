// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// VULN round 3, the standing-bid half of the book: a random play of
/// bids with random last seconds, sales (with repeated ids, least prices
/// and named buyers), steps of the clock and withdrawals by strangers,
/// against the book's account, the seats, and every fill's price and time.
contract Vuln3Bids is VulnBase {
    struct Rec {
        address bidder;
        uint256 price;
        uint256 seats0;
        uint256 filled;
        uint256 withdrawn; // seats withdrawn
    }

    Rec[] internal recs;
    address[3] internal sellers;
    address[3] internal bidders;

    function setUp() public {
        setUpVuln();
        sellers = [A, B, C];
        bidders = [X, Y, Z];
        for (uint256 i = 0; i < 3; i++) {
            vm.prank(sellers[i]);
            co.approveSeats(address(book), type(uint256).max);
        }
    }

    function _bid(uint256 r) internal {
        address b = bidders[(r >> 8) % 3];
        uint256 price = (1 + (r >> 16) % 5) * 1e18;
        uint256 seats = 1 + (r >> 24) % 4;
        placeBidUntil(b, price, seats, vm.getBlockTimestamp() + 1 + (r >> 32) % 20);
        recs.push(Rec(b, price, seats, 0, 0));
    }

    function _sell(uint256 r) internal {
        if (recs.length == 0) return;
        address s = sellers[(r >> 8) % 3];
        uint256 n = 1 + (r >> 16) % 6;
        uint256 minPrice = ((r >> 24) % 6) * 1e18;
        uint256 k = 1 + (r >> 32) % 5;
        uint256[] memory ids = new uint256[](k);
        for (uint256 i = 0; i < k; i++) {
            ids[i] = 1 + (r >> (40 + 8 * i)) % recs.length;
        }
        address[] memory buyers = new address[]((r >> 80) % 3 == 0 ? 1 : 0);
        if (buyers.length == 1) buyers[0] = bidders[(r >> 88) % 3];
        uint256[] memory before = new uint256[](recs.length + 1);
        uint256[] memory until = new uint256[](recs.length + 1);
        for (uint256 i = 1; i <= recs.length; i++) {
            (,,,, before[i], until[i],) = book.bidOf(i);
        }
        uint256 out0 = tok.balanceOf(OUT);
        uint256 seats0 = co.seatsOf(s);
        vm.prank(s);
        (bool ok, bytes memory ret) =
            address(book).call(abi.encodeCall(ChelekBook.sell, (address(tok), n, minPrice, buyers, ids, OUT)));
        if (!ok) {
            assertTrue(
                bytes4(ret) == ChelekBook.NothingSold.selector || bytes4(ret) == Chelek.BadSeats.selector,
                "a sale fails for nothing sold or the seller's own seats alone"
            );
            return;
        }
        (uint256 sold, uint256 proceeds) = abi.decode(ret, (uint256, uint256));
        assertEq(tok.balanceOf(OUT) - out0, proceeds);
        assertEq(seats0 - co.seatsOf(s), sold);
        assertLe(sold, n);
        uint256 sumK;
        uint256 sumPaid;
        for (uint256 i = 1; i <= recs.length; i++) {
            (address bidder,,,, uint256 left,,) = book.bidOf(i);
            uint256 f = bidder == address(0) ? before[i] : before[i] - left;
            if (f == 0) continue;
            Rec storage rc = recs[i - 1];
            assertGe(rc.price, minPrice, "never below the seller's least price");
            assertTrue(rc.bidder != s, "never the seller's own bid");
            assertLe(vm.getBlockTimestamp(), until[i], "never past its last second");
            if (buyers.length == 1) assertEq(rc.bidder, buyers[0], "never outside the named buyers");
            bool listed;
            for (uint256 j = 0; j < ids.length; j++) {
                if (ids[j] == i) listed = true;
            }
            assertTrue(listed, "never a bid the seller did not name");
            rc.filled += f;
            sumK += f;
            sumPaid += f * rc.price;
        }
        assertEq(sumK, sold);
        assertEq(sumPaid, proceeds, "each fill at its own price, exactly");
    }

    function _withdraw(uint256 r) internal {
        if (recs.length == 0) return;
        uint256 id = 1 + (r >> 8) % recs.length;
        (address bidder, address payer,, uint256 price, uint256 left, uint256 until,) = book.bidOf(id);
        uint256 p0 = tok.balanceOf(payer);
        vm.prank(address(0xD00D));
        (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.withdraw, (id)));
        if (ok) {
            assertTrue(bidder != address(0) && vm.getBlockTimestamp() > until);
            assertEq(tok.balanceOf(payer) - p0, price * left, "the rest goes to its payer, once");
            recs[id - 1].withdrawn = left;
        }
    }

    function _check() internal view {
        uint256 live;
        uint256 paidOut;
        for (uint256 i = 1; i <= recs.length; i++) {
            (,,, uint256 price, uint256 left,,) = book.bidOf(i);
            live += price * left;
            Rec storage rc = recs[i - 1];
            assertEq(rc.seats0, rc.filled + rc.withdrawn + left, "a bid is its fills, its withdrawal and its rest");
            paidOut += rc.filled * rc.price;
        }
        assertEq(tok.balanceOf(address(book)), live, "the book holds what its bids escrow");
        assertEq(tok.balanceOf(OUT), paidOut);
        uint256 spent;
        for (uint256 i = 0; i < 3; i++) {
            spent += 1e30 - tok.balanceOf(bidders[i]);
        }
        assertEq(spent, live + paidOut, "the bidders' money is escrowed or paid for seats");
        uint256 seats = co.seatsOf(A) + co.seatsOf(B) + co.seatsOf(C) + co.seatsOf(X) + co.seatsOf(Y) + co.seatsOf(Z);
        assertEq(seats, 20);
        uint256 got = co.seatsOf(X) + co.seatsOf(Y) + co.seatsOf(Z);
        uint256 filled;
        for (uint256 i = 0; i < recs.length; i++) {
            filled += recs[i].filled;
        }
        assertEq(got, filled, "the bidders hold exactly the seats filled");
    }

    function testFuzz_v3b_thePlayAgainstTheAccount(uint256 seed) public {
        for (uint256 step = 0; step < 48; step++) {
            uint256 r = uint256(keccak256(abi.encode(seed, step)));
            uint256 op = r % 6;
            if (op <= 1) _bid(r);
            else if (op == 2) _sell(r);
            else if (op == 3 || op == 4) vm.warp(vm.getBlockTimestamp() + (r >> 8) % 9);
            else _withdraw(r);
            _check();
        }
    }

    /// One id named twice fills once; a least price passes over a cheaper
    /// bid; the sale stops at the bids named.
    function test_v3b_aRepeatedIdFillsOnce() public {
        uint256 bx = placeBid(X, 5e18, 3);
        uint256 by = placeBid(Y, 7e18, 2);
        uint256 bz = placeBid(Z, 4e18, 4);
        uint256[] memory ids = new uint256[](4);
        ids[0] = bz;
        ids[1] = bx;
        ids[2] = by;
        ids[3] = bx;
        vm.prank(A);
        (uint256 sold, uint256 proceeds) = book.sell(address(tok), 6, 5e18, nobody(), ids, OUT);
        assertEq(sold, 5);
        assertEq(proceeds, 3 * 5e18 + 2 * 7e18);
        assertEq(tok.balanceOf(OUT), proceeds);
        (,,,, uint256 zl,,) = book.bidOf(bz);
        assertEq(zl, 4, "below the least price, untouched");
    }

    /// The proceeds sent to the book itself are refused by the book's own
    /// count (`TransferFailed`), the sale whole; sent to the table's ledger
    /// they are revenue booked to every seat, the seller's choice.
    function test_v3b_proceedsToTheBookOrTheLedger() public {
        uint256 bx = placeBid(X, 5e18, 2);
        vm.prank(A);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.sell(address(tok), 1, 0, nobody(), one(bx), address(book));
        address led = co.ledger();
        vm.prank(A);
        book.sell(address(tok), 2, 0, nobody(), one(bx), led);
        co.book(address(tok));
        assertEq(co.owed(address(tok)), 10e18);
        assertEq(co.attributed(X, address(tok)), 1e18, "the buyer's two seats share in the revenue it paid");
    }
}
