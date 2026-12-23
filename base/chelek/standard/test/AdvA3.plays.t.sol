// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// ADV, audit round three: the payment gate that reads the deal alone,
/// played by the parties the document names and by those it does not.
contract AdvA3Plays is R0Base {
    uint256 internal constant P = 1e18;
    uint256 internal constant CAP = 1 << 24;

    function setUp() public {
        setUpR0();
        give(tok, C, 1e30);
    }

    function _expiry(Chelek c, uint256 pid) internal view returns (uint256 e) {
        (,,,, e,,,,,,) = c.proposalOf(pid);
    }

    function _state(Chelek c, uint256 pid) internal view returns (Chelek.State st) {
        (, st,,,,,,,,,) = c.proposalOf(pid);
    }

    // ------------------------------------------------------------------
    // the unruly subscriber and its accomplice
    // ------------------------------------------------------------------

    /// C, a holder on both chains, subscribes with signer S1 and objects to
    /// the minting on the chain of the money; the other chain's passes. An
    /// accomplice's subscription X has its own minting there, passed, and a
    /// stranger finalizes it, so it stands. C shows its receipt on the other
    /// chain alone and takes its seats there. The company's `collect` pays at
    /// once, nine windows before the subscription's `until`, while the other
    /// minting stands; that minting then fires and pays X's price as well.
    function test_unrulyHolderSubscriber_accompliceStandsAnotherMinting_companyCollectsAtOnce() public {
        uint256 t0 = now_();
        uint256 until = t0 + 10 * WINDOW;
        (bytes32 deal, uint256 lockC) = subscribeAs(C, P, 2, l1(S1), until);
        (bytes32 deal2, uint256 lockX) = subscribeAs(X, P, 1, l1(S2), until);
        uint256 pA = postMint(C, 2, deal, l1(S1), t0 + 5 * WINDOW);
        uint256 pB = postMintAt(co2, book2, C, 2, deal, l1(S1), t0 + 5 * WINDOW);
        uint256 p2 = postMint(X, 1, deal2, l1(S2), t0 + 5 * WINDOW);
        vm.prank(C);
        co.object(pA);
        affirmAB(co, p2);
        passAndFinalize(co2, pB);
        vm.prank(T);
        co.finalize(p2);
        assertEq(co.standing(), p2 + 1, "the accomplice's minting stands");

        uint256 seatsB = co2.seatsOf(C);
        book2.mint(pB, r1(k1, deal));
        assertEq(co2.seatsOf(C), seatsB + 2, "C has its seats on the other chain");

        // a further subscription placed by the accomplice changes nothing
        subscribeAs(Y, P, 3, l1(S3), until);

        uint256 w0 = bal(co.wallet());
        bytes[] memory rc = r1(k1, deal);
        book.collect(lockC, rc);
        assertEq(bal(co.wallet()), w0 + 2 * P, "the company has C's price");
        assertTrue(lockV(book, lockC).paid);
        assertEq(now_() + 9 * WINDOW, until, "nine windows before the subscription's until");
        assertEq(co.standing(), p2 + 1, "the other minting still stands");

        uint256 sx = co.seatsOf(X);
        book.mint(p2, r1(k2, deal2));
        assertTrue(lockV(book, lockX).paid);
        assertEq(co.seatsOf(X), sx + 1);
        assertEq(bal(co.wallet()), w0 + 3 * P);
    }

    /// X, holding nothing, subscribes with signer S1; both chains finalize
    /// the minting. X shows its receipt on the other chain alone. Here
    /// `collect` is `TooEarly` while the minting stands, and a stranger
    /// carries the public receipt to `mint`: X pays and has its seats here
    /// as well. A subscriber that holds no veto cannot dodge its price.
    function test_unrulySubscriberWithoutAVeto_aStrangerCarriesTheReceiptToTheMinting() public {
        uint256 t0 = now_();
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, l1(S1), t0 + 10 * WINDOW);
        uint256 pA = postMint(X, 2, deal, l1(S1), t0 + 5 * WINDOW);
        uint256 pB = postMintAt(co2, book2, X, 2, deal, l1(S1), t0 + 5 * WINDOW);
        passAndFinalize(co, pA);
        passAndFinalize(co2, pB);
        book2.mint(pB, r1(k1, deal));
        bytes[] memory rc = r1(k1, deal);
        vm.prank(T);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lockId, rc);
        uint256 w0 = bal(co.wallet());
        vm.prank(T);
        book.mint(pA, rc);
        assertEq(bal(co.wallet()), w0 + 2 * P);
        assertEq(co.seatsOf(X), 2);
        assertEq(co2.seatsOf(X), 2);
    }

    /// The last seconds of §8 kept as written: the note on the chain of the
    /// money outlasts its proposal, the subscription outlasts that expiry,
    /// and the other chain's note ends between the two. The subscriber
    /// shows its receipt at the other chain's last second, after the
    /// minting here has expired: the company's `collect` pays the second
    /// after that expiry and before the subscription's `until`, with no seat
    /// minted here (the late subscriber's own risk).
    function test_lastSeconds_lateReceipt_companyPaidByCollectBeforeTheUntil() public {
        uint256 t0 = now_();
        uint256 until = t0 + 10 * WINDOW;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 pA = postMint(X, 2, deal, l1(S1), t0 + 9 * WINDOW);
        uint256 tB = t0 + 3 * WINDOW;
        vm.prank(A);
        uint256 pB = co2.propose(
            3 * WINDOW,
            oneCall(address(book2), noteData(deal, l1(S1), tB)),
            address(tok),
            0,
            oneIssue(X, address(book2), 2, 0),
            keccak256("mint")
        );
        passAndFinalize(co, pA);
        passAndFinalize(co2, pB);
        uint256 eA = _expiry(co, pA);
        assertLt(eA, tB, "the minting here expires before the other chain's last second");
        vm.warp(tB);
        book2.mint(pB, r1(k1, deal));
        assertEq(co.standing(), 0);
        uint256 w0 = bal(co.wallet());
        book.collect(lockId, r1(k1, deal));
        assertEq(bal(co.wallet()), w0 + 2 * P);
        assertLt(now_(), until);
        assertEq(co.seatsOf(X), 0, "no seat here");
    }

    // ------------------------------------------------------------------
    // a subscription with no signers placed after its minting
    // ------------------------------------------------------------------

    /// The course §4 allows (a subscriber whose minting is already the last
    /// proposal it read writes the count it read): the company posts the
    /// minting of the deal the book's next lock will be named by, X's two
    /// seats. A stranger Y, bound at the company, subscribes first with one
    /// wei and takes that lock and that deal; X's subscription is named by
    /// the next. The minting fires nothing (`BadNote`); X's money cannot be
    /// unlocked before its `until` until somebody posts again.
    function test_mintingFirst_aStrangerTakesThePredictedLock_subscriberWaitsForAPost() public {
        uint256 t0 = now_();
        uint256 until = t0 + 20 * WINDOW;
        bytes32 predicted = specDeal(block.chainid, address(book), book.lockCount() + 1);
        uint256 m = postMint(X, 2, predicted, noSigners(), t0 + 10 * WINDOW);
        uint256 count = co.proposalCount();
        (bytes32 dealY,) = subscribeAsP(Y, 1, 1, until, count);
        assertEq(dealY, predicted, "the stranger's lock carries the minting's deal");
        (bytes32 dealX, uint256 lockX) = subscribeAsP(X, P, 2, until, count);
        assertTrue(dealX != predicted);
        passAndFinalize(co, m);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(m, noSigs());
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockX);
        post(co, A, oneCall(address(0xBEEF), ""));
        uint256 x0 = bal(X);
        book.unlock(lockX);
        assertEq(bal(X), x0 + 2 * P);
    }

    // ------------------------------------------------------------------
    // what a buyer at a table cannot read there
    // ------------------------------------------------------------------

    /// The company co2 holds a seat at co. A holder of co2 makes co2 object
    /// to a proposal at co by `objectUpstream`: an act in co2's name, with
    /// no proposal at co2. A bid with no signers at co2's book stands on and
    /// is sold into.
    function test_objectUpstream_anActOfTheCompanyWithoutAProposal_bidStands() public {
        growBy(co, address(co2));
        uint256 pid = post(co, A, oneCall(address(0xBEEF), ""));
        uint256 count = co2.proposalCount();
        vm.prank(X);
        uint256 bidId = book2.bid(address(tok), 100, 1, X, now_() + WINDOW, count);
        vm.prank(C);
        co2.objectUpstream(address(co), pid, new address[](0));
        assertEq(uint8(_state(co, pid)), uint8(Chelek.State.Objected), "co2 objected at co");
        assertEq(co2.proposalCount(), count, "and posted nothing");
        vm.prank(B);
        (uint256 sold,) = book2.sell(address(tok), 1, 0, nobody(), one(bidId), OUT);
        assertEq(sold, 1);
    }

    // ------------------------------------------------------------------
    // the gate's reading cost
    // ------------------------------------------------------------------

    /// Another subscription's minting stands carrying a second call of
    /// `n` zero bytes. The gate reads that proposal's calls on every
    /// payment that does not fire it. Measured as execution gas through
    /// low-level calls whose calldata is built before the meter starts;
    /// the transaction's calldata cost is added at 4 gas a zero byte and 16
    /// a nonzero one.
    function _fat(uint256 n) internal returns (uint256 posting, uint256 collecting) {
        uint256 t0 = now_();
        (bytes32 dealY,) = subscribeAs(Y, P, 1, l1(S2), t0 + 10 * WINDOW);
        (bytes32 dealX, uint256 lockX) = subscribeAs(X, P, 1, l1(S1), t0 + 10 * WINDOW);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(book), 0, noteData(dealY, l1(S2), t0 + 5 * WINDOW));
        calls[1] = Chelek.Call(address(0xBEEF), 0, new bytes(n));
        bytes memory post_ = abi.encodeCall(
            Chelek.propose, (0, calls, address(tok), 0, oneIssue(Y, address(book), 1, 0), keccak256("fat"))
        );
        uint256 pid = co.proposalCount();
        _coolAll();
        vm.prank(A);
        uint256 g0 = gasleft();
        (bool ok,) = address(co).call(post_);
        posting = g0 - gasleft() + _calldataGas(post_) + 21000;
        assertTrue(ok);
        passAndFinalize(co, pid);
        bytes memory col = abi.encodeCall(ChelekBook.collect, (lockX, r1(k1, dealX)));
        _coolAll();
        g0 = gasleft();
        (ok,) = address(book).call{gas: 30_000_000}(col);
        collecting = g0 - gasleft() + _calldataGas(col) + 21000;
        assertTrue(ok);
    }

    function _coolAll() internal {
        vm.cool(address(co));
        vm.cool(co.wallet());
        vm.cool(co.ledger());
        vm.cool(address(tok));
        vm.cool(address(book));
        vm.cool(address(bookLogic));
        vm.cool(address(logic));
        vm.cool(SUCCESSION);
        vm.cool(COPIES);
    }

    function _calldataGas(bytes memory d) internal pure returns (uint256 g) {
        for (uint256 i = 0; i < d.length; i++) {
            g += d[i] == 0 ? 4 : 16;
        }
    }

    /// What `collect` costs beside such a minting stays below what posting
    /// it cost (about 2,340 against 2,740 gas a word of calls), so a minting
    /// that could be posted under the cap never puts a payment beside it
    /// past the cap: 150,000 bytes post for about 12.9 M and `collect` then
    /// takes about 11.0 M.
    function test_gateReadsAFatStandingMinting_boundedByItsPosting() public {
        uint256[2] memory sizes = [uint256(20_000), 150_000];
        for (uint256 i = 0; i < 2; i++) {
            uint256 s0 = vm.snapshotState();
            (uint256 posting, uint256 collecting) = _fat(sizes[i]);
            emit log_named_uint("calls bytes", sizes[i]);
            emit log_named_uint("  posting", posting);
            emit log_named_uint("  collect beside it", collecting);
            assertLt(collecting, posting);
            assertLt(collecting, CAP);
            vm.revertToStateAndDelete(s0);
        }
    }
}
