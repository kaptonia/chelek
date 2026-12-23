// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// ADV, audit round four: a finalized minting that stands and can never be
/// fired. `finalize` asks the seat count the issue was posted against and
/// no other standing issue; it does not ask that the issue fits under the
/// seat cap of 2^64 - 1, which `_mint` asks at execution. The book's gate
/// holds the price back while the minting stands and lets `collect` pay it
/// once the minting no longer stands.
contract AdvA4Cap is R0Base {
    uint256 internal constant MAX = (1 << 64) - 1;
    Chelek internal big;
    ChelekBook internal bigBook;

    function setUp() public {
        setUpR0();
        CharterValues memory c = allWeekCharter(keccak256("ADV4 a company of 2^63 seats"));
        c.seats = 1 << 63;
        Chelek.Holder[] memory hs = new Chelek.Holder[](3);
        hs[0] = Chelek.Holder(A, 1 << 62);
        hs[1] = Chelek.Holder(B, 3 << 60);
        hs[2] = Chelek.Holder(C, 1 << 60);
        c.holders = hs;
        big = foundCompany(c);
        bind(big, A, FA);
        bind(big, B, FB);
        bind(big, C, FC);
        bigBook = ChelekBook(bookLogic.open(address(big)));
        admit(big, X);
        vm.prank(X);
        tok.approve(address(bigBook), type(uint256).max);
    }

    function _expiry(Chelek c, uint256 pid) internal view returns (uint256 e) {
        (,,,, e,,,,,,) = c.proposalOf(pid);
    }

    /// X wants half of the company after the issue: 2^63 new seats at 1e6
    /// a seat, with its own signer S1, the course of a minting with signers
    /// (§9, the course a table that acts often is bought into, §3). The
    /// company posts the minting of exactly the shape of §8, its expiry
    /// before the subscription's `until` with time for `collect` after it
    /// (§7, §8). It passes and is finalized: `finalize` accepts it. X's
    /// client checks everything §9 step 4 lists, every check holds, and X
    /// signs. The minting cannot be fired (the company's `BadSeats`: 2^63 +
    /// 2^63 is past 2^64 - 1); `collect` answers `TooEarly` while it stands;
    /// once its expiry has passed `collect` pays the whole price to the
    /// company's wallet. X has paid and holds no seat.
    function test_mintingPastTheSeatCap_standsUnfireable_companyCollectsThePrice() public {
        uint256 seats = 1 << 63;
        uint256 price = 1e6;
        uint256 until = now_() + 10 * WINDOW;
        vm.prank(X);
        (bytes32 deal, uint256 lockId) = bigBook.subscribeAcross(address(tok), price, seats, X, l1(S1), until);
        uint256 paidIn = price * seats;
        uint256 xBefore = bal(X) + paidIn;

        // the minting, of the shape of §8; its note lasts through the proposal's expiry
        uint256 pid = postMintAt(big, bigBook, X, seats, deal, l1(S1), until - WINDOW);
        assertLt(_expiry(big, pid) + WINDOW, until, "expiry before until with time for collect");
        affirmAB(big, pid);
        warpPast(big, pid);
        big.finalize(pid); // accepted: nothing here reads the seat cap

        // X's client, step 4 of a minting across chains, on the one chain
        assertEq(big.standing(), pid + 1, "final and standing");
        Chelek.Issue[] memory is_ = big.issueOf(pid);
        assertEq(is_.length, 1);
        assertEq(is_[0].holder, X);
        assertEq(is_[0].payer, address(bigBook));
        assertEq(is_[0].seats, seats, "the seats the subscription asks");
        assertEq(is_[0].amount, 0);
        Chelek.Call[] memory cs = big.callsOf(pid);
        assertEq(cs.length, 1);
        assertEq(cs[0].to, address(bigBook));
        assertEq(cs[0].value, 0);
        assertEq(keccak256(cs[0].data), keccak256(noteData(deal, l1(S1), until - WINDOW)), "a canonical note");
        (uint256 tSeats, address tBuyer,,) = bigBook.termsOf(lockId);
        assertEq(tSeats, seats);
        assertEq(tBuyer, X);
        assertEq(big.successor(), address(0), "no successor");
        assertEq(big.proposalCount(), pid + 1, "no other proposal on the table");
        assertGt(until - WINDOW, now_() + WINDOW, "time left");

        // X signs; its client lands mint on the chain of the money first
        bytes[] memory receipt = r1(k1, deal);
        vm.expectRevert(Chelek.BadSeats.selector);
        bigBook.mint(pid, receipt);

        // the receipt is public now; the gate holds collect while the minting stands
        vm.expectRevert(ChelekBook.TooEarly.selector);
        bigBook.collect(lockId, receipt);

        // the minting can never fire; once it no longer stands, collect pays
        vm.warp(_expiry(big, pid) + 1);
        assertEq(big.standing(), 0);
        address wallet = big.wallet();
        uint256 wBefore = tok.balanceOf(wallet);
        bigBook.collect(lockId, receipt);
        assertEq(tok.balanceOf(wallet) - wBefore, paidIn, "the company has the whole price");
        assertEq(bal(X), xBefore - paidIn, "X has paid");
        assertEq(big.seatsOf(X), 0, "and holds no seat");
        assertLe(now_(), until, "inside the subscription's own term");
    }

    /// The same table with a subscription with no signers: the minting
    /// cannot be fired either, and nothing is lost. The subscription is
    /// free once the company posts again, or at its `until`.
    function test_sameTable_noSigners_nothingLost() public {
        uint256 seats = 1 << 63;
        uint256 price = 1e6;
        uint256 until = now_() + 10 * WINDOW;
        uint256 posted = big.proposalCount() + 1;
        uint256 b0 = bal(X);
        vm.prank(X);
        (bytes32 deal, uint256 lockId) = bigBook.subscribe(address(tok), price, seats, X, until, posted);
        uint256 pid = postMintAt(big, bigBook, X, seats, deal, noSigners(), until - WINDOW);
        affirmAB(big, pid);
        warpPast(big, pid);
        big.finalize(pid);
        vm.expectRevert(Chelek.BadSeats.selector);
        bigBook.mint(pid, noSigs());
        vm.warp(until + 1);
        bigBook.unlock(lockId);
        assertEq(bal(X), b0, "the whole price back");
    }

    /// What closes it on the client's side without enumerating causes: a
    /// subscriber that simulates `mint` with its receipt (an `eth_call`,
    /// nothing broadcast) before showing the receipt anywhere sees the
    /// refusal and keeps the receipt to itself; the subscription then comes
    /// back at its `until`. Shown here by a call that reverts and changes
    /// nothing, then the lapse.
    function test_simulatingTheMintFirst_keepsTheReceiptPrivate_moneyBack() public {
        uint256 seats = 1 << 63;
        uint256 until = now_() + 10 * WINDOW;
        uint256 b0 = bal(X);
        vm.prank(X);
        (bytes32 deal, uint256 lockId) = bigBook.subscribeAcross(address(tok), 1e6, seats, X, l1(S1), until);
        uint256 pid = postMintAt(big, bigBook, X, seats, deal, l1(S1), until - WINDOW);
        affirmAB(big, pid);
        warpPast(big, pid);
        big.finalize(pid);
        (bool ok,) = address(bigBook).call(abi.encodeCall(ChelekBook.mint, (pid, r1(k1, deal))));
        assertFalse(ok, "the simulation refuses");
        // the receipt was never shown: collect has nothing to carry
        vm.warp(until + 1);
        bigBook.unlock(lockId);
        assertEq(bal(X), b0);
    }
}
