// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Vm} from "forge-std/Vm.sol";
import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// A contract party: a holder of two seats that runs a list of calls in one
/// transaction, each caught, so that two entries meet in one call.
contract A4Relay {
    function run(address[] calldata tos, bytes[] calldata datas)
        external
        returns (bool[] memory oks, bytes[] memory rets)
    {
        oks = new bool[](tos.length);
        rets = new bytes[](tos.length);
        for (uint256 i = 0; i < tos.length; i++) {
            (oks[i], rets[i]) = tos[i].call(datas[i]);
        }
    }
}

/// VULN, audit round 4 of the book without bidding contests, cut by
/// combination and boundary: pairs of entries in either order and in one
/// transaction, every time boundary at its second and the next, contracts as
/// parties, numeric edges, two books side by side, a company calling its own
/// book, and the payment gate under shapes of the standing issue not tried
/// before. Each test is an attempt against the bytes of 96330238e; every one
/// fails, and the test holds the way it fails.
contract VulnA4Combos is R0Base {
    uint256 internal constant P = 1e18;
    A4Relay internal relay;

    function setUp() public {
        setUpR0();
        relay = new A4Relay();
        // the relay holds two of A's seats and lets the book move its seats
        vm.prank(A);
        co.transferSeats(address(relay), 2);
        _run1(address(co), abi.encodeCall(Chelek.approveSeats, (address(book), type(uint256).max)));
    }

    // ---- helpers ----

    function _run1(address to, bytes memory data) internal returns (bool ok, bytes memory ret) {
        address[] memory t = new address[](1);
        t[0] = to;
        bytes[] memory d = new bytes[](1);
        d[0] = data;
        (bool[] memory oks, bytes[] memory rets) = relay.run(t, d);
        return (oks[0], rets[0]);
    }

    function _a(address p, address q) internal pure returns (address[] memory r) {
        r = new address[](2);
        (r[0], r[1]) = (p, q);
    }

    function _a(address p, address q, address s) internal pure returns (address[] memory r) {
        r = new address[](3);
        (r[0], r[1], r[2]) = (p, q, s);
    }

    function _a(address p, address q, address s, address t) internal pure returns (address[] memory r) {
        r = new address[](4);
        (r[0], r[1], r[2], r[3]) = (p, q, s, t);
    }

    function _d(bytes memory p, bytes memory q) internal pure returns (bytes[] memory r) {
        r = new bytes[](2);
        (r[0], r[1]) = (p, q);
    }

    function _d(bytes memory p, bytes memory q, bytes memory s) internal pure returns (bytes[] memory r) {
        r = new bytes[](3);
        (r[0], r[1], r[2]) = (p, q, s);
    }

    function _d(bytes memory p, bytes memory q, bytes memory s, bytes memory t)
        internal
        pure
        returns (bytes[] memory r)
    {
        r = new bytes[](4);
        (r[0], r[1], r[2], r[3]) = (p, q, s, t);
    }

    function _sel(bytes memory ret) internal pure returns (bytes4 s) {
        if (ret.length >= 4) s = bytes4(ret);
    }

    /// The reason a `CallFailed(index, reason)` carries, by its selector.
    function _innerSel(bytes memory ret) internal pure returns (bytes4) {
        bytes memory rest = new bytes(ret.length - 4);
        for (uint256 i = 0; i < rest.length; i++) {
            rest[i] = ret[i + 4];
        }
        (, bytes memory reason) = abi.decode(rest, (uint256, bytes));
        return _sel(reason);
    }

    function _expiry(uint256 pid) internal view returns (uint256 e) {
        (,,,, e,,,,,,) = co.proposalOf(pid);
    }

    function _deadline(uint256 pid) internal view returns (uint256 d) {
        (,,, d,,,,,,,) = co.proposalOf(pid);
    }

    /// A proposal of the relay's that does nothing the book reads: it only adds to the count.
    function _countUp() internal pure returns (bytes memory) {
        return abi.encodeCall(
            Chelek.propose, (0, _deadCall(), address(0), 0, new Chelek.Issue[](0), bytes32("count"))
        );
    }

    function _deadCall() internal pure returns (Chelek.Call[] memory c) {
        c = new Chelek.Call[](1);
        c[0] = Chelek.Call(address(0xdead), 0, "");
    }

    function _sell(uint256 id, address to) internal view returns (bytes memory) {
        return abi.encodeCall(ChelekBook.sell, (address(tok), 1, 0, nobody(), one(id), to));
    }

    // ------------------------------------------------------------------
    // 1. two entries, either order, one transaction
    // ------------------------------------------------------------------

    /// A bid with no signers at its last second, sold into and withdrawn in
    /// one transaction by a contract seller: at `until` the sale fills and the
    /// withdrawal is refused; a second later the sale finds nothing and the
    /// withdrawal returns the rest. The money leaves once.
    function test_vulnA4_pair_sellWithdraw_atTheBidsLastSecond_oneTx() public {
        uint256 U = now_() + 1 days;
        uint256 id = bidAs(X, P, 5, U);
        uint256 x0 = bal(X);
        uint256 o0 = bal(OUT);
        bytes[] memory calls = _d(_sell(id, OUT), abi.encodeCall(ChelekBook.withdraw, (id)));
        vm.warp(U);
        (bool[] memory oks, bytes[] memory rets) = relay.run(_a(address(book), address(book)), calls);
        assertTrue(oks[0]);
        assertEq(_sel(rets[1]), ChelekBook.NotWithdrawable.selector);
        vm.warp(U + 1);
        (oks, rets) = relay.run(_a(address(book), address(book)), calls);
        assertEq(_sel(rets[0]), ChelekBook.NothingSold.selector);
        assertTrue(oks[1]);
        assertEq(bal(X), x0 + 4 * P);
        assertEq(bal(OUT), o0 + P);
        assertEq(co.seatsOf(X), 1);
        assertEq(bal(address(book)), 0);
    }

    /// A holder posts a proposal and sells into a bid with no signers in one
    /// transaction. Proposal first: the sale passes the bid over and anyone
    /// withdraws it early. Sale first: the seat moves at the count the buyer
    /// read and the proposal comes after, the buyer then a holder.
    function test_vulnA4_pair_proposeSell_oneTx_bothOrders() public {
        uint256 U = now_() + 1 days;
        uint256 id = bidAs(X, P, 1, U);
        uint256 x0 = bal(X);
        uint256 snap = vm.snapshotState();
        (bool[] memory oks, bytes[] memory rets) =
            relay.run(_a(address(co), address(book)), _d(_countUp(), _sell(id, OUT)));
        assertTrue(oks[0]);
        assertEq(_sel(rets[1]), ChelekBook.NothingSold.selector);
        vm.prank(T);
        book.withdraw(id);
        assertEq(bal(X), x0 + P);
        assertEq(co.seatsOf(X), 0);
        vm.revertToState(snap);
        (oks, rets) = relay.run(_a(address(book), address(co)), _d(_sell(id, OUT), _countUp()));
        assertTrue(oks[0] && oks[1]);
        assertEq(co.seatsOf(X), 1);
        assertEq(bal(X), x0);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        assertEq(bal(address(book)), 0);
    }

    /// A bid with signers taken by three sellers with different terms: at
    /// each hold's last second only the receipt opens; the next second only
    /// the lapse does; a lapsed seat is restored and taken again; at the
    /// bid's last second no sale and no withdrawal; after it the lapse and the
    /// withdrawal return the money once in either order. Seats and money each
    /// move once.
    function test_vulnA4_signedBid_everyBoundary_moneyAndSeatsOnce() public {
        uint256 U = now_() + 1 days;
        uint256 id = bidAcrossAs(X, P, 5, l1(S1), U);
        uint256 x0 = bal(X);
        uint256 o0 = bal(OUT);
        (bytes32 dA, uint256 fA, uint256 lA) = sellAcrossAs(A, id, 2, U);
        (bytes32 dB, uint256 fB, uint256 lB) = sellAcrossAs(B, id, 1, U - 100);
        vm.warp(U - 100);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lB);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.thaw(fB);
        vm.warp(U - 99);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fB, r1(k1, dB));
        book.unlock(lB);
        book.thaw(fB);
        assertEq(bidV(book, id).seats, 3);
        assertEq(held(co, B), 0);
        (bytes32 dC, uint256 fC, uint256 lC) = sellAcrossAs(C, id, 1, U);
        // the bid's last second: A's receipt lands in a transaction that also tries the lapse
        vm.warp(U);
        (bool[] memory oks, bytes[] memory rets) = relay.run(
            _a(address(book), address(book), address(book)),
            _d(
                abi.encodeCall(ChelekBook.release, (fA, r1(k1, dA))),
                abi.encodeCall(ChelekBook.unlock, (lA)),
                abi.encodeCall(ChelekBook.thaw, (fA))
            )
        );
        assertTrue(oks[0]);
        assertEq(_sel(rets[1]), ChelekBook.NotLive.selector);
        assertEq(_sel(rets[2]), ChelekBook.NotLive.selector);
        vm.prank(B);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(id, 1, OUT, U);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        // past the bid: C's deal lapses; the lock and the bid's rest return once, in either order
        vm.warp(U + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fC, r1(k1, dC));
        uint256 snap = vm.snapshotState();
        book.unlock(lC);
        book.withdraw(id);
        uint256 xa = bal(X);
        vm.revertToState(snap);
        book.withdraw(id);
        book.unlock(lC);
        assertEq(bal(X), xa);
        book.thaw(fC);
        assertEq(bal(X), x0 + 3 * P);
        assertEq(bal(OUT), o0 + 2 * P);
        assertEq(co.seatsOf(X), 2);
        assertEq(held(co, A) + held(co, B) + held(co, C), 0);
        assertEq(bal(address(book)), 0);
    }

    /// A subscription with no signers: a proposal, its minting and its
    /// unlocking in one transaction. Proposal first: the minting is refused
    /// and the money is free at once. Minting first: seats and money move
    /// together and the unlocking finds nothing.
    function test_vulnA4_pair_unsignedSubscription_proposeMintUnlock_oneTx() public {
        uint256 U = now_() + 30 days;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, noSigners(), U);
        uint256 M = postMint(X, 2, d, noSigners(), U);
        affirmAB(co, M);
        warpPast(co, M);
        address wallet = co.wallet();
        uint256 w0 = bal(wallet);
        uint256 x0 = bal(X);
        bytes memory mnt = abi.encodeCall(ChelekBook.mint, (M, noSigs()));
        bytes memory unl = abi.encodeCall(ChelekBook.unlock, (L));
        uint256 snap = vm.snapshotState();
        (bool[] memory oks, bytes[] memory rets) =
            relay.run(_a(address(co), address(book), address(book)), _d(_countUp(), mnt, unl));
        assertTrue(oks[0]);
        assertEq(_sel(rets[1]), ChelekBook.BadNote.selector);
        assertTrue(oks[2]);
        assertEq(bal(X), x0 + 2 * P);
        assertEq(co.seatsOf(X), 0);
        assertEq(bal(wallet), w0);
        vm.revertToState(snap);
        (oks, rets) = relay.run(_a(address(book), address(co), address(book)), _d(mnt, _countUp(), unl));
        assertTrue(oks[0] && oks[1]);
        assertEq(_sel(rets[2]), ChelekBook.NotLive.selector);
        assertEq(co.seatsOf(X), 2);
        assertEq(bal(wallet), w0 + 2 * P);
        assertEq(bal(X), x0);
        assertEq(bal(address(book)), 0);
    }

    /// A subscription with signers and its minting passed: finalize, collect,
    /// mint and unlock in one transaction, in two orders. Finalize first:
    /// collect is held, the minting pays and mints, nothing returns. Collect
    /// first (a receipt out before the issue stands, outside the course of
    /// the document's §9): paid once, and the minting then mints without a
    /// second payment. Either way the wallet takes the price exactly once.
    function test_vulnA4_pair_signedSubscription_finalizeCollectMintUnlock_oneTx() public {
        uint256 U = now_() + 30 days;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), U);
        uint256 M = postMint(X, 2, d, l1(S1), U);
        affirmAB(co, M);
        warpPast(co, M);
        bytes[] memory rc = r1(k1, d);
        address wallet = co.wallet();
        uint256 w0 = bal(wallet);
        bytes memory fin = abi.encodeCall(Chelek.finalize, (M));
        bytes memory col = abi.encodeCall(ChelekBook.collect, (L, rc));
        bytes memory mnt = abi.encodeCall(ChelekBook.mint, (M, rc));
        bytes memory unl = abi.encodeCall(ChelekBook.unlock, (L));
        address[] memory to4 = _a(address(co), address(book), address(book), address(book));
        uint256 snap = vm.snapshotState();
        (bool[] memory oks, bytes[] memory rets) = relay.run(to4, _d(fin, col, mnt, unl));
        assertTrue(oks[0]);
        assertEq(_sel(rets[1]), ChelekBook.TooEarly.selector);
        assertTrue(oks[2]);
        assertEq(_sel(rets[3]), ChelekBook.NotLive.selector);
        assertEq(bal(wallet), w0 + 2 * P);
        assertEq(co.seatsOf(X), 2);
        vm.revertToState(snap);
        (oks, rets) = relay.run(_a(address(book), address(co), address(book), address(book)), _d(col, fin, mnt, unl));
        assertTrue(oks[0] && oks[1] && oks[2]);
        assertEq(_sel(rets[3]), ChelekBook.NotLive.selector);
        assertEq(bal(wallet), w0 + 2 * P);
        assertEq(co.seatsOf(X), 2);
        assertEq(bal(address(book)), 0);
    }

    // ------------------------------------------------------------------
    // 2. keys handed on between the steps of a sale
    // ------------------------------------------------------------------

    /// Bidder and seller hand their records on (each in office) after two
    /// sales across: the receipt still sends the former seller's seats to the
    /// former bidder's address and pays the seller's `to`; the current keys
    /// gather what stands under the former ones; the lapse returns seats to
    /// the former seller's address and the price to the bid; the bid's rest
    /// goes to the payer's current key. No former key is paid or acts.
    function test_vulnA4_keys_handOnBetweenTheSteps_ofTwoSalesAcross() public {
        address X2 = address(0x2001);
        address A2 = address(0x2A2A);
        uint256 U = now_() + 1 days;
        uint256 id = bidAcrossAs(X, P, 3, l1(S1), U);
        (bytes32 d1, uint256 f1,) = sellAcrossAs(A, id, 1, U);
        (, uint256 f2, uint256 lk2) = sellAcrossAs(A, id, 1, U - 10);
        handOn(X, X2);
        handOn(A, A2);
        uint256 o0 = bal(OUT);
        uint256 x0 = bal(X);
        book.release(f1, r1(k1, d1));
        assertEq(co.seatsOf(X), 1);
        assertEq(bal(OUT), o0 + P);
        vm.prank(X);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeats(Y, 1);
        vm.prank(X2);
        co.transferSeatsFrom(X, X2, 1);
        assertEq(co.seatsOf(X2), 1);
        vm.warp(U - 9);
        book.unlock(lk2);
        book.thaw(f2);
        assertEq(bidV(book, id).seats, 2);
        uint256 a = co.seatsOf(A);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, a);
        assertEq(co.seatsOf(A2), a);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.sellAcross(id, 1, OUT, U);
        vm.warp(U + 1);
        uint256 x2b = bal(X2);
        book.withdraw(id);
        assertEq(bal(X2), x2b + 2 * P);
        assertEq(bal(X), x0);
        assertEq(bal(address(book)), 0);
    }

    /// Two subscriptions with signers; both subscribers hand their records on
    /// in office. The one collected pays the company's wallet as written; the
    /// one that lapses returns to the payer's current key; the former keys
    /// take nothing.
    function test_vulnA4_keys_handOn_subscriptionPaidAndReturned() public {
        address Y2 = address(0x2002);
        address Z2 = address(0x2003);
        uint256 U = now_() + 30 days;
        (bytes32 dy, uint256 Ly) = subscribeAs(Y, P, 1, l1(S1), U);
        (, uint256 Lz) = subscribeAs(Z, P, 2, l1(S2), U);
        handOn(Y, Y2);
        handOn(Z, Z2);
        uint256 w0 = bal(co.wallet());
        uint256 y0 = bal(Y);
        uint256 z0 = bal(Z);
        book.collect(Ly, r1(k1, dy));
        assertEq(bal(co.wallet()), w0 + P);
        vm.warp(U + 1);
        book.unlock(Lz);
        assertEq(bal(Z2), 2 * P);
        assertEq(bal(Z), z0);
        assertEq(bal(Y), y0);
        assertEq(bal(Y2), 0);
        assertEq(bal(address(book)), 0);
    }

    // ------------------------------------------------------------------
    // 3. the subscription's last second against the minting's expiry
    // ------------------------------------------------------------------

    /// The subscription's `until` is the minting's expiry, to the second. At
    /// that second the issue stands: `collect` and `unlock` are refused and
    /// the minting pays and mints. The next second the issue is gone:
    /// `collect` and the minting are too late and `unlock` returns the money.
    function test_vulnA4_time_untilEqualsExpiry() public {
        (, uint256 E) = co.walk(now_(), WINDOW);
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), E);
        uint256 M = postMint(X, 2, d, l1(S1), E);
        assertEq(_expiry(M), E);
        passAndFinalize(co, M);
        bytes[] memory rc = r1(k1, d);
        vm.warp(E);
        assertEq(co.standing(), M + 1);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(L, rc);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(L);
        uint256 snap = vm.snapshotState();
        uint256 w0 = bal(co.wallet());
        book.mint(M, rc);
        assertEq(bal(co.wallet()), w0 + 2 * P);
        assertEq(co.seatsOf(X), 2);
        vm.revertToState(snap);
        vm.warp(E + 1);
        assertEq(co.standing(), 0);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(L, rc);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.mint(M, rc);
        uint256 x0 = bal(X);
        book.unlock(L);
        assertEq(bal(X), x0 + 2 * P);
        assertEq(co.seatsOf(X), 0);
        assertEq(bal(address(book)), 0);
    }

    /// The minting expires before the subscription: from the next second the
    /// company's fallback (`collect` on the receipt) pays the wallet and the
    /// expired minting fires nowhere; the money leaves once.
    function test_vulnA4_time_expiryBeforeUntil_fallbackOnce() public {
        (, uint256 E) = co.walk(now_(), WINDOW);
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), E + 100);
        uint256 M = postMint(X, 2, d, l1(S1), E + 100);
        passAndFinalize(co, M);
        bytes[] memory rc = r1(k1, d);
        vm.warp(E + 1);
        assertEq(co.standing(), 0);
        vm.expectRevert(Chelek.AfterExpiry.selector);
        book.mint(M, rc);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(L);
        uint256 w0 = bal(co.wallet());
        book.collect(L, rc);
        assertEq(bal(co.wallet()), w0 + 2 * P);
        vm.expectRevert(Chelek.AfterExpiry.selector);
        book.mint(M, rc);
        vm.warp(E + 101);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(L);
        assertEq(co.seatsOf(X), 0);
        assertEq(bal(address(book)), 0);
    }

    /// The minting's expiry and its note's `until` run past the subscription
    /// (the company's own error, §7): from the subscription's next second the
    /// minting meets the live lock and is too late, `collect` is too late,
    /// `unlock` returns the money, and the minting then meets a lock that
    /// returned. No second pays twice and none leaves the money stuck.
    function test_vulnA4_time_expiryAfterUntil_noDoublePath() public {
        (, uint256 E) = co.walk(now_(), WINDOW);
        uint256 U = E - 100;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), U);
        uint256 M = postMint(X, 2, d, l1(S1), E);
        passAndFinalize(co, M);
        bytes[] memory rc = r1(k1, d);
        vm.warp(U + 1);
        assertEq(co.standing(), M + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.mint(M, rc);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(L, rc);
        uint256 x0 = bal(X);
        book.unlock(L);
        assertEq(bal(X), x0 + 2 * P);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.mint(M, rc);
        assertEq(co.seatsOf(X), 0);
        assertEq(bal(address(book)), 0);
    }

    /// The note's `until` falls before the minting's expiry (the company's
    /// own drafting, §8 asks the note to last as long as the proposal
    /// stands): at the note's last second the minting pays and mints; from
    /// the next, while the minting still stands, neither the minting nor
    /// `collect` pays; once it expires `collect` pays, and after the
    /// subscription's `until` the money returns. Every path reopens or ends;
    /// none pays twice.
    function test_vulnA4_time_noteUntilBeforeExpiry() public {
        (uint256 dl, uint256 E) = co.walk(now_(), WINDOW);
        uint256 T = dl + 600;
        uint256 U = E + 600;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), U);
        uint256 M = postMint(X, 2, d, l1(S1), T);
        passAndFinalize(co, M);
        bytes[] memory rc = r1(k1, d);
        vm.warp(T);
        uint256 snap = vm.snapshotState();
        book.mint(M, rc);
        assertEq(co.seatsOf(X), 2);
        vm.revertToState(snap);
        vm.warp(T + 1);
        assertEq(co.standing(), M + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.mint(M, rc);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(L, rc);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(L);
        vm.warp(E + 1);
        snap = vm.snapshotState();
        uint256 w0 = bal(co.wallet());
        book.collect(L, rc);
        assertEq(bal(co.wallet()), w0 + 2 * P);
        vm.revertToState(snap);
        vm.warp(U + 1);
        uint256 x0 = bal(X);
        book.unlock(L);
        assertEq(bal(X), x0 + 2 * P);
        assertEq(co.seatsOf(X), 0);
        assertEq(bal(address(book)), 0);
    }

    /// No signers, at the subscription's last second and the next (the
    /// minting passed and inside its execution window at both).
    function test_vulnA4_time_unsignedSubscription_lastSecond() public {
        (uint256 dl, uint256 E) = co.walk(now_(), WINDOW);
        uint256 U = dl + 1000;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, noSigners(), U);
        uint256 M = postMint(X, 2, d, noSigners(), E);
        affirmAB(co, M);
        vm.warp(U);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(L);
        uint256 snap = vm.snapshotState();
        book.mint(M, noSigs());
        assertEq(co.seatsOf(X), 2);
        vm.revertToState(snap);
        vm.warp(U + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.mint(M, noSigs());
        book.unlock(L);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.mint(M, noSigs());
        assertEq(co.seatsOf(X), 0);
        assertEq(bal(address(book)), 0);
    }

    // ------------------------------------------------------------------
    // 4. contracts as parties
    // ------------------------------------------------------------------

    /// A contract seller names the book as `to`: the plain sale reverts whole;
    /// the sale across makes its hold and lock but no receipt can release it
    /// (the book cannot pay itself), and the lapse returns the seats to the
    /// seller and the price to the bid. Nobody's money or seat is stuck; a
    /// hold naming the book, the company, its wallet or its ledger as `to` is
    /// refused at the start.
    function test_vulnA4_party_theBookAsTo_revertsOrLapsesBack() public {
        uint256 U = now_() + 1 days;
        uint256 idU = bidAs(X, P, 1, U);
        (bool ok, bytes memory ret) = _run1(address(book), _sell(idU, address(book)));
        assertFalse(ok);
        assertEq(_sel(ret), ChelekBook.TransferFailed.selector);
        uint256 idS = bidAcrossAs(Y, P, 1, l1(S1), U);
        (ok, ret) = _run1(address(book), abi.encodeCall(ChelekBook.sellAcross, (idS, 1, address(book), U - 1)));
        assertTrue(ok);
        (bytes32 d, uint256 f, uint256 l) = abi.decode(ret, (bytes32, uint256, uint256));
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(f, r1(k1, d));
        vm.warp(U);
        book.unlock(l);
        book.thaw(f);
        assertEq(bidV(book, idS).seats, 1);
        assertEq(co.seatsOf(address(relay)), 2);
        vm.warp(U + 1);
        book.withdraw(idS);
        book.withdraw(idU);
        assertEq(bal(address(book)), 0);
        address[4] memory organs = [address(book), address(co), co.wallet(), co.ledger()];
        uint256 later = now_() + 1 days;
        address[] memory s1 = l1(S1);
        for (uint256 i = 0; i < 4; i++) {
            vm.prank(A);
            vm.expectRevert(ChelekBook.NotAdmitted.selector);
            book.freeze(bytes32("d"), organs[i], 1, s1, later);
        }
    }

    /// Another holder freezes its own seats on the deal of a sale across at
    /// the same book, naming the bid's signers: one receipt releases both
    /// holds; the sale's lock is paid once, and the other holder moves only
    /// its own seat, to the address it chose.
    function test_vulnA4_party_aSecondHoldOnASalesDeal_payOnce() public {
        uint256 U = now_() + 1 days;
        uint256 id = bidAcrossAs(X, P, 1, l1(S1), U);
        (bytes32 d, uint256 f, uint256 lk) = sellAcrossAs(A, id, 1, U);
        vm.prank(B);
        uint256 g = book.freeze(d, Y, 1, l1(S1), U);
        uint256 o0 = bal(OUT);
        bytes[] memory rc = r1(k1, d);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk, rc);
        book.release(g, rc);
        assertEq(bal(OUT), o0);
        assertEq(co.seatsOf(Y), 1);
        book.release(f, rc);
        assertEq(bal(OUT), o0 + P);
        assertEq(co.seatsOf(X), 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.release(f, rc);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lk, rc);
        assertEq(bal(address(book)), 0);
    }

    // ------------------------------------------------------------------
    // 5. numeric edges
    // ------------------------------------------------------------------

    /// `price × seats` at exactly 2^256 − 1 in a token of that supply: one
    /// seat more overflows at the bid; a sale across restores and the
    /// withdrawal returns the whole; a plain bid sells whole to the last wei.
    function test_vulnA4_bounds_amountAtTheTopOfUint256() public {
        uint256 price = type(uint256).max / 3;
        assertEq(price * 3, type(uint256).max);
        MockERC20 big = new MockERC20();
        big.mint(Z, type(uint256).max);
        vm.prank(Z);
        big.approve(address(book), type(uint256).max);
        uint256 U = now_() + 1 days;
        vm.prank(Z);
        vm.expectRevert();
        book.bidAcross(address(big), price, 4, Z, l1(S1), U);
        vm.prank(Z);
        uint256 id = book.bidAcross(address(big), price, 3, Z, l1(S1), U);
        (, uint256 f, uint256 l) = sellAcrossAs(A, id, 2, U - 1);
        vm.warp(U);
        book.unlock(l);
        book.thaw(f);
        assertEq(bidV(book, id).seats, 3);
        vm.warp(U + 1);
        book.withdraw(id);
        assertEq(big.balanceOf(Z), type(uint256).max);
        vm.prank(Z);
        big.approve(address(book), type(uint256).max);
        uint256 later = now_() + 1 days;
        uint256 count = co.proposalCount();
        vm.prank(Z);
        uint256 idU = book.bid(address(big), price, 3, Z, later, count);
        vm.prank(A);
        (uint256 sold, uint256 proceeds) = book.sell(address(big), 3, 0, nobody(), one(idU), OUT);
        assertEq(sold, 3);
        assertEq(proceeds, type(uint256).max);
        assertEq(big.balanceOf(OUT), type(uint256).max);
        assertEq(big.balanceOf(address(book)), 0);
    }

    /// A subscription for more seats than the company can ever hold: the
    /// minting is refused by the company, nothing moves, and the money
    /// returns from the next second after `until`.
    function test_vulnA4_bounds_pastTheSeatCap_refused_backAtUntil() public {
        uint256 U = now_() + 30 days;
        uint256 seats = (1 << 64) - 1;
        (bytes32 d, uint256 L) = subscribeAs(X, 1, seats, noSigners(), U);
        uint256 M = postMint(X, seats, d, noSigners(), U);
        affirmAB(co, M);
        warpPast(co, M);
        vm.expectRevert(Chelek.BadSeats.selector);
        book.mint(M, noSigs());
        vm.warp(U + 1);
        uint256 x0 = bal(X);
        book.unlock(L);
        assertEq(bal(X), x0 + seats);
        assertEq(bal(address(book)), 0);
    }

    /// `posted` at zero and at its maximum; eight signers and nine; thirty-two
    /// candidates and thirty-three.
    function test_vulnA4_bounds_postedSignersCandidates() public {
        uint256 U = now_() + 1 days;
        uint256 id0 = bidAsP(X, P, 1, U, 0);
        uint256 idMax = bidAsP(Y, P, 1, U, type(uint256).max);
        vm.prank(A);
        co.propose(0, _deadCall(), address(0), 0, noIssue(), bytes32("one"));
        vm.prank(Z);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.bid(address(tok), P, 1, Z, U, 0);
        book.withdraw(id0);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(idMax);
        (uint256 sold,) = sellAs(A, 1, two(id0, idMax));
        assertEq(sold, 1);
        assertEq(co.seatsOf(Y), 1);
        address[] memory eight = new address[](8);
        address[] memory nine = new address[](9);
        for (uint256 i = 0; i < 9; i++) {
            if (i < 8) eight[i] = address(uint160(0x5000 + i));
            nine[i] = address(uint160(0x5000 + i));
        }
        bidAcrossAs(X, P, 1, eight, U);
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadList.selector);
        book.bidAcross(address(tok), P, 1, X, nine, U);
        uint256[] memory ids32 = new uint256[](32);
        uint256[] memory ids33 = new uint256[](33);
        for (uint256 i = 0; i < 33; i++) {
            if (i < 32) ids32[i] = 999;
            ids33[i] = 999;
        }
        vm.prank(A);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 1, 0, nobody(), ids32, OUT);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sell(address(tok), 1, 0, nobody(), ids33, OUT);
    }

    /// The first proposal the company ever posts is the minting, so
    /// `standing()` is 1 and the gate reads proposal 0: `collect` is held and
    /// the minting pays. A proposal number at or past the count fires nothing.
    function test_vulnA4_bounds_standingIsOne_andIdsPastTheCount() public {
        assertEq(co.proposalCount(), 0);
        uint256 U = now_() + 30 days;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), U);
        uint256 M = postMint(X, 2, d, l1(S1), U);
        assertEq(M, 0);
        passAndFinalize(co, M);
        assertEq(co.standing(), 1);
        bytes[] memory rc = r1(k1, d);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(L, rc);
        vm.expectRevert();
        book.mint(1, rc);
        vm.expectRevert();
        book.mint(type(uint256).max, rc);
        book.mint(0, rc);
        assertEq(co.seatsOf(X), 2);
        assertTrue(lockV(book, L).paid);
    }

    // ------------------------------------------------------------------
    // 6. two books side by side, the logic, one book per company
    // ------------------------------------------------------------------

    /// One buyer, one signer and one token at two companies' books, with the
    /// same lock number at each: the deals differ, each receipt pays only its
    /// own book's lock; an issue of the first company naming the second
    /// book's deal holds nothing there; a proposal whose first call is the
    /// other book's note fires at neither book.
    function test_vulnA4_cross_twoBooks_eachPaysItsOwn() public {
        uint256 U = now_() + 30 days;
        (bytes32 d1, uint256 L1) = subscribeAt(book, X, P, 2, l1(S1), U);
        (bytes32 d2, uint256 L2) = subscribeAt(book2, X, P, 3, l1(S1), U);
        assertEq(L1, L2);
        assertTrue(d1 != d2);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book2.collect(L2, r1(k1, d1));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(L1, r1(k1, d2));
        // the first company stands an issue whose first call names the second book's deal at its own book
        uint256 M = postRaw(co, oneCall(address(book), noteData(d2, l1(S1), U)), 0, oneIssue(X, address(book), 3, 0));
        passAndFinalize(co, M);
        uint256 w2 = bal(co2.wallet());
        book2.collect(L2, r1(k1, d2));
        assertEq(bal(co2.wallet()), w2 + 3 * P);
        // a proposal of the first company whose first call is the second book's note
        uint256 Q = post(co, A, oneCall(address(book2), noteData(d1, l1(S1), U)));
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(Q, r1(k1, d1));
        vm.expectRevert();
        book2.mint(Q, r1(k1, d1));
        assertTrue(lockV(book, L1).live);
    }

    /// The logic answers no write; a book opens nothing and is bound once; the
    /// canonical logic gives a company one book. A copy of the logic deployed
    /// elsewhere derives another address for the company's book, which no
    /// holder's allowance and no proposal of the company's reaches.
    function test_vulnA4_cross_logicAndOneBookPerCompany() public {
        vm.expectRevert(ChelekBook.NotBook.selector);
        bookLogic.collect(1, noSigs());
        vm.expectRevert(ChelekBook.NotBook.selector);
        bookLogic.mint(0, noSigs());
        vm.expectRevert(ChelekBook.NotBook.selector);
        bookLogic.withdraw(1);
        vm.expectRevert(ChelekBook.NotLogic.selector);
        book.open(address(co));
        vm.expectRevert(ChelekBook.NotLogic.selector);
        book.init(address(co));
        assertEq(bookLogic.open(address(co)), address(book));
        assertEq(bookLogic.bookOf(address(co)), address(book));
        ChelekBook other = new ChelekBook();
        ChelekBook stray = ChelekBook(other.open(address(co)));
        assertTrue(address(stray) != address(book));
        uint256 later = now_() + 1 days;
        address[] memory s1 = l1(S1);
        vm.prank(A);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        stray.freeze(bytes32("d"), X, 1, s1, later);
        uint256 U = now_() + 30 days;
        (bytes32 d,) = subscribeAs(X, P, 2, noSigners(), U);
        uint256 M = postMint(X, 2, d, noSigners(), U);
        affirmAB(co, M);
        warpPast(co, M);
        vm.expectRevert(ChelekBook.BadNote.selector);
        stray.mint(M, noSigs());
    }

    // ------------------------------------------------------------------
    // 7. the company calls its own book
    // ------------------------------------------------------------------

    /// A company proposal that calls the book's `mint` is refused at the
    /// company's own lock (the book's call to fire meets it) and pays
    /// nothing; one that bids at its own book is refused; the book then fires
    /// the minting itself; one that calls `unlock` after the term returns the
    /// money to the payer, not to the company.
    function test_vulnA4_company_proposalsThatCallItsOwnBook() public {
        uint256 U = now_() + 30 days;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), U);
        (, uint256 L2) = subscribeAs(Y, P, 1, l1(S2), U);
        bytes[] memory rc = r1(k1, d);
        uint256 Q = postMint(X, 2, d, l1(S1), U);
        affirmAB(co, Q);
        uint256 Pm = post(co, A, oneCall(address(book), abi.encodeCall(ChelekBook.mint, (Q, rc))));
        uint256 Pb = post(
            co,
            A,
            oneCall(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), P, 1, address(co), U, 99)))
        );
        warpPast(co, Pb);
        (bool ok, bytes memory ret) = address(co).call(abi.encodeCall(Chelek.executeProposal, (Pm)));
        assertFalse(ok);
        assertEq(_sel(ret), Chelek.CallFailed.selector);
        assertEq(_innerSel(ret), Chelek.Reentered.selector);
        assertTrue(lockV(book, L).live);
        (ok, ret) = address(co).call(abi.encodeCall(Chelek.executeProposal, (Pb)));
        assertFalse(ok);
        assertEq(_innerSel(ret), ChelekBook.NotAdmitted.selector);
        uint256 w0 = bal(co.wallet());
        book.mint(Q, rc);
        assertEq(co.seatsOf(X), 2);
        assertEq(bal(co.wallet()), w0 + 2 * P);
        // the company unlocks after the term: the money goes to the payer
        vm.warp(U - 1800);
        uint256 Pu = post(co, A, oneCall(address(book), abi.encodeCall(ChelekBook.unlock, (L2))));
        vm.warp(_deadline(Pu));
        assertGt(now_(), U);
        uint256 y0 = bal(Y);
        co.executeProposal(Pu);
        assertEq(bal(Y), y0 + P);
        assertEq(bal(address(co)), 0);
        assertEq(bal(address(book)), 0);
    }

    /// An issue not gated to the book (holder pays itself, no price) whose
    /// calls are the note and `collect`: executed directly by anyone, the
    /// company clears the standing issue and mints before its calls run, so
    /// the same transaction mints the seats first and the gate then lets the
    /// receipt pay. The same calls in an issue gated to the book cannot run
    /// (the book is locked while it fires), so that issue never fires and
    /// the fallback pays after it expires; nothing is stuck.
    function test_vulnA4_company_issueCarryingCollect_bothShapes() public {
        uint256 U = now_() + 30 days;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), U);
        bytes[] memory rc = r1(k1, d);
        Chelek.Call[] memory cs = new Chelek.Call[](2);
        cs[0] = Chelek.Call(address(book), 0, noteData(d, l1(S1), U));
        cs[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.collect, (L, rc)));
        uint256 snap = vm.snapshotState();
        uint256 M = postRaw(co, cs, 0, oneIssue(X, X, 2, 0));
        passAndFinalize(co, M);
        uint256 w0 = bal(co.wallet());
        vm.prank(T);
        co.executeProposal(M);
        assertEq(co.seatsOf(X), 2);
        assertEq(bal(co.wallet()), w0 + 2 * P);
        assertTrue(lockV(book, L).paid);
        vm.revertToState(snap);
        uint256 G = postRaw(co, cs, 0, oneIssue(X, address(book), 2, 0));
        passAndFinalize(co, G);
        vm.expectRevert();
        book.mint(G, rc);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(L, rc);
        vm.warp(_expiry(G) + 1);
        book.collect(L, rc);
        assertTrue(lockV(book, L).paid);
        assertEq(co.seatsOf(X), 0);
    }

    // ------------------------------------------------------------------
    // 8. the gate under new shapes of the standing issue
    // ------------------------------------------------------------------

    /// The standing issue's first call is the deal's note sent with value, so
    /// it can never run: the gate holds the deal's money while it stands and
    /// lets the fallback pay once it expires. A first call to the book that
    /// carries the note's selector and only 31 bytes of the deal, or another
    /// selector followed by the deal, holds nothing back.
    function test_vulnA4_gate_newShapesOfTheFirstCall() public {
        uint256 U = now_() + 30 days;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), U);
        bytes[] memory rc = r1(k1, d);
        // (a) the note with value
        uint256 snap = vm.snapshotState();
        Chelek.Call[] memory cv = new Chelek.Call[](1);
        cv[0] = Chelek.Call(address(book), 1, noteData(d, l1(S1), U));
        uint256 M = postRaw(co, cv, 0, oneIssue(X, address(book), 2, 0));
        passAndFinalize(co, M);
        vm.expectRevert();
        book.mint(M, rc);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(L, rc);
        vm.warp(_expiry(M) + 1);
        book.collect(L, rc);
        assertTrue(lockV(book, L).paid);
        vm.revertToState(snap);
        // (b) the note's selector and 31 bytes of the deal
        bytes memory short_ = abi.encodePacked(ChelekBook.note.selector, bytes31(d));
        assertEq(short_.length, 35);
        snap = vm.snapshotState();
        M = postRaw(co, oneCall(address(book), short_), 0, oneIssue(X, address(book), 2, 0));
        passAndFinalize(co, M);
        book.collect(L, rc);
        assertTrue(lockV(book, L).paid);
        vm.revertToState(snap);
        // (c) another selector, then the deal
        M = postRaw(
            co, oneCall(address(book), abi.encodeCall(ChelekBook.subscriptionOf, (d))), 0, oneIssue(X, X, 2, 0)
        );
        passAndFinalize(co, M);
        book.collect(L, rc);
        assertTrue(lockV(book, L).paid);
    }

    // ------------------------------------------------------------------
    // 9. the current key's read starved of gas at a bid's withdrawal
    // ------------------------------------------------------------------

    function _reaches(bytes memory data, uint256 g) internal returns (bool hit) {
        uint256 snap = vm.snapshotState();
        vm.startStateDiffRecording();
        (bool ok,) = address(book).call{gas: g}(data);
        ok;
        Vm.AccountAccess[] memory acc = vm.stopAndReturnStateDiff();
        for (uint256 i = 0; i < acc.length; i++) {
            if (acc[i].account == SUCCESSION) {
                hit = true;
                break;
            }
        }
        vm.revertToState(snap);
    }

    /// The bid's payer hands its record on; anyone withdraws after the term
    /// with every gas limit from the first that reaches the succession book
    /// on, for 12,000: no limit pays the former key.
    function test_vulnA4_keys_withdraw_starvedRead_neverPaysTheFormerKey() public {
        address X2 = address(0x2001);
        uint256 U = now_() + 1 days;
        uint256 id = bidAcrossAs(X, P, 3, l1(S1), U);
        handOn(X, X2);
        vm.warp(U + 1);
        bytes memory data = abi.encodeCall(ChelekBook.withdraw, (id));
        uint256 lo;
        uint256 hi = 2_000_000;
        require(_reaches(data, hi), "never reaches");
        while (lo < hi) {
            uint256 mid = (lo + hi) / 2;
            if (_reaches(data, mid)) hi = mid;
            else lo = mid + 1;
        }
        uint256 x0 = bal(X);
        uint256 wins;
        for (uint256 g = lo; g <= lo + 12_000; g++) {
            uint256 snap = vm.snapshotState();
            (bool ok,) = address(book).call{gas: g}(data);
            if (ok) {
                wins++;
                assertEq(bal(X), x0, "the former key was paid");
            }
            vm.revertToState(snap);
        }
        emit log_named_uint("withdraw: first reach of the succession book", lo);
        emit log_named_uint("withdraw: limits in the sweep that succeeded", wins);
        uint256 x2 = bal(X2);
        book.withdraw(id);
        assertEq(bal(X2), x2 + 3 * P);
        assertEq(bal(X), x0);
    }
}
