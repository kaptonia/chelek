// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// A token that keeps a hundredth of every transfer.
contract FeeToken is MockERC20 {
    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        allowance[from][msg.sender] = a - value;
        _move(from, to, value - value / 100);
        _move(from, address(0xFEE), value / 100);
        return true;
    }
}

/// A token whose transfers call back into a book with whatever it was armed with.
contract HookToken is MockERC20 {
    address public target;
    bytes public data;
    bool public lastOk;
    bytes public lastRet;

    function arm(address t, bytes calldata d) external {
        target = t;
        data = d;
    }

    function _hook() internal {
        if (target != address(0)) {
            (lastOk, lastRet) = target.call(data);
        }
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        _hook();
        _move(msg.sender, to, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        _hook();
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - value;
        _move(from, to, value);
        return true;
    }
}

/// A token that returns nothing from its transfers and approvals.
contract MuteToken {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 v) external {
        balanceOf[to] += v;
    }

    function approve(address s, uint256 v) external {
        require(v == 0 || allowance[msg.sender][s] == 0, "zero first");
        allowance[msg.sender][s] = v;
    }

    function transfer(address to, uint256 v) external {
        balanceOf[msg.sender] -= v;
        balanceOf[to] += v;
    }

    function transferFrom(address from, address to, uint256 v) external {
        allowance[from][msg.sender] -= v;
        balanceOf[from] -= v;
        balanceOf[to] += v;
    }
}

/// Standing bids: escrow, the one-call sale, the candidates passed over, the last second.
contract BookBids is BookBase {
    function setUp() public {
        setUpBook();
        vm.prank(A);
        co.approveSeats(address(book), 10);
    }

    // ---- placing ----

    function test_bid_escrowsAndStands() public {
        uint256 before = tok.balanceOf(X);
        vm.expectEmit(true, true, false, true, address(book));
        emit BidPlaced(1, X, address(tok), 500, 3, X, vm.getBlockTimestamp() + LIFE);
        uint256 n0 = co.proposalCount();
        uint256 id = placeBid(X, 500, 3);
        assertEq(id, 1);
        assertEq(tok.balanceOf(address(book)), 1500);
        assertEq(tok.balanceOf(X), before - 1500);
        (address bidder, address payer, address t, uint256 price, uint256 seats, uint256 until, uint256 posted) =
            book.bidOf(id);
        assertEq(bidder, X);
        assertEq(payer, X);
        assertEq(t, address(tok));
        assertEq(price, 500);
        assertEq(seats, 3);
        assertEq(until, vm.getBlockTimestamp() + LIFE);
        assertEq(posted, n0, "the proposals its bidder read");
        assertEq(book.signersOf(id).length, 0);
        assertEq(placeBid(Y, 1, 1), 2);
        assertEq(book.bidCount(), 2);
    }

    function test_bid_refusals() public {
        vm.startPrank(X);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.bid(address(tok), 0, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.bid(address(tok), 1, 0, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.bid(address(tok), 1, 1, X, vm.getBlockTimestamp(), postedOf(book)); // its last second already here
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.bid(address(tok), 1, 1, X, 0, postedOf(book));
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.bid(address(tok), 1, 1, Y, vm.getBlockTimestamp() + LIFE, postedOf(book)); // another's money
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.bid(address(tok), 1, 1, address(0), vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.expectRevert(); // price times seats past 2^256
        book.bid(address(tok), type(uint256).max, 2, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.expectRevert(); // no token at the address
        book.bid(address(0xDEAD), 1, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.expectRevert();
        book.bid(address(0), 1, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.stopPrank();
        address stranger = address(0x5757);
        give(tok, stranger, address(book), 1e18);
        vm.prank(stranger);
        vm.expectRevert(ChelekBook.NotAdmitted.selector);
        book.bid(address(tok), 1, 1, stranger, vm.getBlockTimestamp() + LIFE, postedOf(book)); // no binding
        vm.prank(stranger);
        co.bindWallet(stranger, address(0));
        vm.prank(stranger);
        vm.expectRevert(ChelekBook.NotAdmitted.selector);
        book.bid(address(tok), 1, 1, stranger, vm.getBlockTimestamp() + LIFE, postedOf(book)); // one half of a binding
        assertEq(tok.balanceOf(address(book)), 0);
        assertEq(book.bidCount(), 0);
    }

    function test_bid_shortOfMoneyOrAllowanceIsNoBid() public {
        address poor = address(0x900);
        admit(co, poor);
        tok.mint(poor, 99);
        vm.prank(poor);
        tok.approve(address(book), type(uint256).max);
        vm.prank(poor);
        vm.expectRevert(ChelekBook.PullFailed.selector);
        book.bid(address(tok), 50, 2, poor, vm.getBlockTimestamp() + LIFE, postedOf(book));
        // one balance holds up one bid: the second finds it spent
        tok.mint(poor, 1);
        vm.prank(poor);
        book.bid(address(tok), 50, 2, poor, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.prank(poor);
        vm.expectRevert(ChelekBook.PullFailed.selector);
        book.bid(address(tok), 50, 2, poor, vm.getBlockTimestamp() + LIFE, postedOf(book));
    }

    function test_bid_theCompanyItselfIsRefused() public {
        // a company cannot bind itself (its own `bindWallet` is locked while it executes), and the book
        // refuses it by name besides: a bid at its own book, by a proposal, fails
        uint256 id = post(co, A, oneCall(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, co.wallet(), vm.getBlockTimestamp() + LIFE, postedOf(book)))));
        warpPast(co, id);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekBook.NotAdmitted.selector))
        );
        co.executeProposal(id);
        // the same for a subscription for its own new seats
        id = post(
            co,
            A,
            oneCall(
                address(book),
                abi.encodeCall(
                    ChelekBook.subscribe, (address(tok), 1, 1, co.wallet(), vm.getBlockTimestamp() + LIFE, postedOf(book) + 1)
                )
            )
        );
        warpPast(co, id);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekBook.NotAdmitted.selector))
        );
        co.executeProposal(id);
    }

    // ---- selling ----

    function test_sell_oneCall_seatsAndMoneyBothMove() public {
        uint256 id = placeBid(X, 500, 3);
        vm.expectEmit(true, true, true, true, address(book));
        emit Filled(id, X, A, 3, 1500);
        (uint256 sold, uint256 proceeds) = sellInto(A, 3, 500, one(id));
        assertEq(sold, 3);
        assertEq(proceeds, 1500);
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatsOf(A), 7);
        assertEq(co.seatCount(), 20);
        assertEq(tok.balanceOf(OUT), 1500);
        assertEq(tok.balanceOf(address(book)), 0);
        assertEq(co.seatAllowance(A, address(book)), 7);
        (address bidder,,,,,,) = book.bidOf(id);
        assertEq(bidder, address(0)); // filled whole, gone
    }

    function test_sell_partOfABid_theRestStands() public {
        uint256 id = placeBid(X, 500, 5);
        (uint256 sold, uint256 proceeds) = sellInto(A, 2, 0, one(id));
        assertEq(sold, 2);
        assertEq(proceeds, 1000);
        (address bidder,,,, uint256 seats,,) = book.bidOf(id);
        assertEq(bidder, X);
        assertEq(seats, 3);
        assertEq(tok.balanceOf(address(book)), 1500);
        (sold,) = sellInto(A, 9, 0, one(id)); // more asked than the bid holds: what it holds is sold
        assertEq(sold, 3);
        assertEq(tok.balanceOf(address(book)), 0);
    }

    function test_sell_downTheLadder_eachAtItsOwnPrice() public {
        uint256 a = placeBid(X, 900, 1);
        uint256 b = placeBid(Y, 800, 2);
        uint256 c = placeBid(Z, 700, 5);
        uint256[] memory ids = new uint256[](3);
        ids[0] = a;
        ids[1] = b;
        ids[2] = c;
        (uint256 sold, uint256 proceeds) = sellInto(A, 5, 700, ids);
        assertEq(sold, 5);
        assertEq(proceeds, 900 + 1600 + 1400);
        assertEq(co.seatsOf(X), 1);
        assertEq(co.seatsOf(Y), 2);
        assertEq(co.seatsOf(Z), 2);
        (,,,, uint256 left,,) = book.bidOf(c);
        assertEq(left, 3);
    }

    function test_sell_passesOverEveryDeadCandidate_andFillsTheLiveOne() public {
        MockERC20 other = new MockERC20();
        give(other, X, address(book), 1e18);
        vm.prank(X);
        uint256 otherToken = book.bid(address(other), 999, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        uint256 low = placeBid(Y, 10, 1); // below the least price
        uint256 gone = placeBid(Z, 600, 1);
        sellInto(A, 1, 0, one(gone)); // filled and deleted
        admit(co, A);
        give(tok, A, address(book), 1e18);
        uint256 own = placeBid(A, 950, 1); // the seller's own
        uint256 stale = placeBidUntil(W, 940, 1, vm.getBlockTimestamp() + 5);
        vm.warp(vm.getBlockTimestamp() + 6); // past its last second
        uint256 live = placeBid(X, 500, 1);
        uint256[] memory ids = new uint256[](7);
        ids[0] = 12345; // never placed
        ids[1] = otherToken;
        ids[2] = low;
        ids[3] = gone;
        ids[4] = own;
        ids[5] = stale;
        ids[6] = live;
        uint256 seatsA = co.seatsOf(A);
        (uint256 sold, uint256 proceeds) = sellInto(A, 3, 100, ids);
        assertEq(sold, 1);
        assertEq(proceeds, 500);
        assertEq(co.seatsOf(A), seatsA - 1);
        // each dead candidate alone sells nothing
        for (uint256 i = 0; i < 6; i++) {
            vm.prank(A);
            vm.expectRevert(ChelekBook.NothingSold.selector);
            book.sell(address(tok), 1, 100, nobody(), one(ids[i]), OUT);
        }
        // the passed-over bids stand untouched
        (address b1,,,, uint256 s1,,) = book.bidOf(low);
        assertEq(b1, Y);
        assertEq(s1, 1);
        (b1,,,, s1,,) = book.bidOf(own);
        assertEq(b1, A);
        assertEq(s1, 1);
    }

    function test_sell_aCandidateTwice_fillsOnce() public {
        uint256 id = placeBid(X, 500, 2);
        (uint256 sold,) = sellInto(A, 5, 0, two(id, id));
        assertEq(sold, 2);
    }

    function test_sell_directed_onlyTheNamedBuyers() public {
        uint256 hi = placeBid(X, 900, 1); // not named
        uint256 lo1 = placeBid(Y, 500, 1);
        uint256 lo2 = placeBid(Z, 400, 1);
        address[] memory buyers = new address[](2);
        buyers[0] = Y;
        buyers[1] = Z;
        uint256[] memory ids = new uint256[](3);
        ids[0] = hi;
        ids[1] = lo1;
        ids[2] = lo2;
        vm.prank(A);
        (uint256 sold, uint256 proceeds) = book.sell(address(tok), 3, 0, buyers, ids, OUT);
        assertEq(sold, 2);
        assertEq(proceeds, 900);
        assertEq(co.seatsOf(X), 0);
        assertEq(co.seatsOf(Y), 1);
        assertEq(co.seatsOf(Z), 1);
        // named and absent from the candidates: nothing to fill
        buyers = new address[](1);
        buyers[0] = W;
        vm.prank(A);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 1, 0, buyers, one(hi), OUT);
    }

    function test_sell_refusals() public {
        uint256 id = placeBid(X, 500, 3);
        vm.startPrank(A);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sell(address(tok), 0, 0, nobody(), one(id), OUT);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), address(0));
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sell(address(tok), 1, 0, nobody(), new uint256[](33), OUT);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sell(address(tok), 1, 0, new address[](33), one(id), OUT);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 1, 0, nobody(), new uint256[](0), OUT);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 1, 501, nobody(), one(id), OUT); // above the bid
        vm.stopPrank();
        // thirty-two candidates and thirty-two buyers are read
        address[] memory buyers = new address[](32);
        buyers[31] = X;
        uint256[] memory ids = new uint256[](32);
        ids[31] = id;
        vm.prank(A);
        (uint256 sold,) = book.sell(address(tok), 1, 0, buyers, ids, OUT);
        assertEq(sold, 1);
    }

    function test_sell_theSellersOwnShortfallRevertsTheWhole() public {
        uint256 id = placeBid(X, 500, 3);
        vm.prank(B); // no allowance to the book
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), OUT);
        vm.prank(C);
        co.approveSeats(address(book), 100);
        uint256 big = placeBid(Y, 500, 9);
        vm.prank(C); // holds four
        vm.expectRevert(Chelek.BadSeats.selector);
        book.sell(address(tok), 9, 0, nobody(), one(big), OUT);
        assertEq(tok.balanceOf(address(book)), 1500 + 4500);
    }

    function test_sell_proceedsToTheBookItselfAreRefused() public {
        uint256 id = placeBid(X, 500, 1);
        vm.prank(A);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), address(book));
    }

    function test_sell_aStrangerMovesNobodysSeats() public {
        uint256 id = placeBid(X, 500, 3);
        address thief = address(0x7E1F);
        vm.prank(thief);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), thief);
        assertEq(co.seatsOf(A), 10);
        assertEq(co.seatAllowance(A, address(book)), 10);
    }

    // ---- the bidder cannot spoil a fill ----

    function test_fill_afterTheBidderUnbinds() public {
        uint256 id = placeBid(X, 500, 1);
        vm.prank(X);
        co.bindWallet(address(0xD00D), address(0)); // the binding no longer stands on both halves
        (,, bool accepted) = co.bindingOf(X);
        assertFalse(accepted);
        (uint256 sold,) = sellInto(A, 1, 0, one(id));
        assertEq(sold, 1);
        assertEq(co.seatsOf(X), 1);
    }

    function test_fill_inTheBidsLastSecond() public {
        uint256 t = vm.getBlockTimestamp();
        uint256 id = placeBidUntil(X, 500, 2, t + 100);
        vm.warp(t + 100); // its last second
        (uint256 sold,) = sellInto(A, 1, 0, one(id));
        assertEq(sold, 1);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        (sold,) = sellInto(A, 1, 0, one(id));
        assertEq(sold, 1);
    }

    function test_until_bothSides() public {
        uint256 t = vm.getBlockTimestamp();
        uint256 id = placeBidUntil(X, 500, 2, t + 100);
        vm.warp(t + 100);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        vm.warp(t + 101);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NothingSold.selector); // no longer fills
        book.sell(address(tok), 1, 0, nobody(), one(id), OUT);
        uint256 before = tok.balanceOf(X);
        vm.expectEmit(true, true, false, true, address(book));
        emit Withdrawn(id, X, 1000);
        vm.prank(address(0xA11)); // anyone
        book.withdraw(id);
        assertEq(tok.balanceOf(X), before + 1000);
        assertEq(tok.balanceOf(address(book)), 0);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id); // once
    }

    /// The money stays through the bid's last second whoever asks: the
    /// bidder too has no way to take it back before that second.
    function test_withdraw_noOneBeforeTheLastSecond() public {
        uint256 id = placeBid(X, 500, 2);
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        vm.warp(vm.getBlockTimestamp() + LIFE);
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(999);
    }

    function test_withdraw_whatIsLeftAfterAPartialFill() public {
        uint256 id = placeBid(X, 500, 3);
        sellInto(A, 1, 0, one(id));
        vm.warp(untilOfBid(book, id) + 1);
        uint256 before = tok.balanceOf(X);
        book.withdraw(id);
        assertEq(tok.balanceOf(X), before + 1000);
    }

    // ---- tokens ----

    function test_feeToken_neverEnters() public {
        FeeToken fee = new FeeToken();
        give(MockERC20(address(fee)), X, address(book), 1e18);
        vm.prank(X);
        vm.expectRevert(ChelekBook.PullFailed.selector);
        book.bid(address(fee), 1000, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
    }

    function test_muteToken_bidsFillsAndWithdraws() public {
        MuteToken m = new MuteToken();
        m.mint(X, 1e18);
        vm.prank(X);
        m.approve(address(book), 1e18);
        vm.prank(X);
        uint256 id = book.bid(address(m), 100, 2, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.prank(A);
        book.sell(address(m), 1, 0, nobody(), one(id), OUT);
        assertEq(m.balanceOf(OUT), 100);
        vm.warp(untilOfBid(book, id) + 1);
        book.withdraw(id);
        assertEq(m.balanceOf(address(book)), 0);
    }

    function test_hookToken_everyEntryIsLockedDuringACall() public {
        HookToken h = new HookToken();
        give(MockERC20(address(h)), X, address(book), 1e18);
        give(MockERC20(address(h)), Y, address(book), 1e18);
        vm.prank(X);
        uint256 id = book.bid(address(h), 100, 12, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        uint256 u = vm.getBlockTimestamp() + 100;
        address[] memory none = new address[](0);
        bytes[12] memory tries = [
            abi.encodeCall(ChelekBook.bid, (address(h), 1, 1, address(h), u, postedOf(book))),
            abi.encodeCall(ChelekBook.bidAcross, (address(h), 1, 1, address(h), none, u)),
            abi.encodeCall(ChelekBook.sell, (address(h), 1, 0, nobody(), one(id), address(h))),
            abi.encodeCall(ChelekBook.sellAcross, (id, 1, address(h), u)),
            abi.encodeCall(ChelekBook.withdraw, (id)),
            abi.encodeCall(ChelekBook.subscribe, (address(h), 1, 1, address(h), u, postedOf(book) + 1)),
            abi.encodeCall(ChelekBook.collect, (1, new bytes[](0))),
            abi.encodeCall(ChelekBook.unlock, (1)),
            abi.encodeCall(ChelekBook.freeze, (bytes32(0), X, 1, none, u)),
            abi.encodeCall(ChelekBook.release, (1, new bytes[](0))),
            abi.encodeCall(ChelekBook.thaw, (1)),
            abi.encodeCall(ChelekBook.mint, (1, new bytes[](0)))
        ];
        vm.prank(B);
        co.approveSeats(address(book), 2);
        for (uint256 i = 0; i < tries.length; i++) {
            h.arm(address(book), tries[i]);
            vm.prank(Y);
            book.bid(address(h), 1, 1, Y, vm.getBlockTimestamp() + LIFE, postedOf(book)); // the pull calls back
            assertFalse(h.lastOk());
            assertEq(bytes4(h.lastRet()), ChelekBook.Reentered.selector);
            vm.prank(i < 10 ? A : B);
            book.sell(address(h), 1, 0, nobody(), one(id), OUT); // so does the payment
            assertFalse(h.lastOk());
            assertEq(bytes4(h.lastRet()), ChelekBook.Reentered.selector);
        }
    }

    // ---- what was earned before the sale stays the seller's ----

    function test_sale_movesTheSeatAndLeavesWhatWasBooked() public {
        tok.mint(co.ledger(), 2000);
        co.book(address(tok)); // 100 a seat, booked to the holders of record
        uint256 id = placeBid(X, 500, 10);
        sellInto(A, 10, 0, one(id));
        assertFalse(co.holds(A));
        vm.prank(A);
        co.withdraw(address(tok));
        assertEq(tok.balanceOf(FA), 1000); // paid where A is bound to be paid
        vm.prank(X);
        co.withdraw(address(tok));
        assertEq(tok.balanceOf(X), 1e30 - 5000); // nothing of what was booked before it held
    }

    // ---- the proposals a bid stands on ----

    function _silent() internal returns (uint256 id) {
        id = post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
    }

    /// A bid names the proposals its bidder read; one fewer than the company
    /// has posted is refused, and nothing is pulled.
    function test_bid_namingFewerProposalsThanPosted_isRefused() public {
        _silent();
        _silent();
        uint256 n = co.proposalCount();
        uint256 x0 = tok.balanceOf(X);
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.bid(address(tok), 10, 1, X, vm.getBlockTimestamp() + LIFE, n - 1);
        assertEq(tok.balanceOf(X), x0);
        assertEq(book.bidCount(), 0);
        uint256 id = placeBidPosted(X, 10, 1, vm.getBlockTimestamp() + LIFE, n);
        (,,,,,, uint256 posted) = book.bidOf(id);
        assertEq(posted, n);
    }

    /// One proposal posted past the bid, a silent one that moves no seat:
    /// the bid is void at once, no sale fills it, and its money is free
    /// before its last second; the seat count never entered into it.
    function test_bid_aProposalPostedPastIt_voidsIt_andFreesItsMoney() public {
        uint256 id = placeBid(X, 10, 3);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        _silent();
        assertEq(co.seatCount(), 20);
        vm.prank(A);
        co.approveSeats(address(book), 3);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        sellInto(A, 3, 0, one(id));
        uint256 x0 = tok.balanceOf(X);
        book.withdraw(id);
        assertEq(tok.balanceOf(X), x0 + 30);
        assertEq(owed(), 0);
    }

    /// A bidder that names more than it read stands past as many more
    /// proposals, and not one past them.
    function test_bid_namingMore_standsPastAsManyMore() public {
        uint256 id = placeBidPosted(X, 10, 3, vm.getBlockTimestamp() + LIFE, co.proposalCount() + 1);
        _silent();
        vm.prank(A);
        co.approveSeats(address(book), 3);
        (uint256 sold,) = sellInto(A, 1, 0, one(id));
        assertEq(sold, 1);
        assertEq(co.seatsOf(X), 1);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        _silent();
        vm.expectRevert(ChelekBook.NothingSold.selector);
        sellInto(A, 1, 0, one(id));
        uint256 x0 = tok.balanceOf(X);
        book.withdraw(id);
        assertEq(tok.balanceOf(X), x0 + 20);
    }

    /// A bid with signers names no proposals: a proposal posted leaves it
    /// standing and its money where it is.
    function test_bidAcross_namesNoProposals_andAProposalPostedLeavesItStanding() public {
        address[] memory s = new address[](1);
        s[0] = address(0x5161);
        vm.prank(X);
        uint256 id = book.bidAcross(address(tok), 10, 2, X, s, vm.getBlockTimestamp() + LIFE);
        (,,,,,, uint256 posted) = book.bidOf(id);
        assertEq(posted, 0);
        _silent();
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
    }
}
