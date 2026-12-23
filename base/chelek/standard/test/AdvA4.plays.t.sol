// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";

/// ADV, audit round four: four adversaries, each a whole game on two
/// companies that record each other as copies (`co` the chain of the
/// money, `co2` the other chain), each with its book.
contract AdvA4Plays is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
        give(tok, C, 1e30);
    }

    function _mutual() internal {
        actAt(co, COPIES, abi.encodeCall(ChelekCopies.record, (OTHER_CHAIN, address(co2))));
        actAt(co2, COPIES, abi.encodeCall(ChelekCopies.record, (OTHER_CHAIN + 1, address(co))));
    }

    function _exp(Chelek c, uint256 pid) internal view returns (uint256 e) {
        (,,,, e,,,,,,) = c.proposalOf(pid);
    }

    function _dl(Chelek c, uint256 pid) internal view returns (uint256 d) {
        (,,, d,,,,,,,) = c.proposalOf(pid);
    }

    // ------------------------------------------------------------------
    // (a) the subscriber that wants seats for nothing
    // ------------------------------------------------------------------

    /// X holds nothing; its accomplice C holds 4 of 20 on both chains.
    /// C first posts, alone, a minting that names X's deal with a window
    /// long enough that, finalized, it would stand past the
    /// subscription's term: it never passes (`NoMajority`), so it never
    /// stands. C then objects to the company's minting on the chain of the
    /// money; the other chain's passes and stands. X signs and shows its
    /// receipt on the other chain alone: its seats there are minted. On the
    /// chain of the money no minting of the deal stands, and the company's
    /// `collect` pays the whole price at once. X has paid the price for the
    /// seats of one chain; C has spent nothing.
    function test_playA_outsiderSubscriber_withAHolderAccomplice_paysInFull() public {
        _mutual();
        uint256 t0 = now_();
        uint256 until = t0 + 12 * WINDOW;
        uint256 x0 = bal(X);
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), until);
        // C's solo minting of X's deal, its expiry past X's term
        vm.prank(C);
        uint256 solo = co.propose(
            7 * WINDOW,
            oneCall(address(book), noteData(d, l1(S1), type(uint64).max)),
            address(tok),
            0,
            oneIssue(X, address(book), 2, 0),
            keccak256("solo")
        );
        uint256 m1 = postMintAt(co, book, X, 2, d, l1(S1), until - 2 * WINDOW);
        uint256 m2 = postMintAt(co2, book2, X, 2, d, l1(S1), until - 3 * WINDOW);
        vm.prank(C);
        co.object(m1);
        affirmAB(co2, m2);
        warpPast(co2, m2);
        co2.finalize(m2);
        assertGt(_exp(co, solo), until, "it would stand past X's term");
        // X signs and shows the receipt on the other chain alone
        vm.warp(_dl(co2, m2) + 1);
        bytes[] memory receipt = r1(k1, d);
        book2.mint(m2, receipt);
        assertEq(co2.seatsOf(X), 2);
        // the company carries the public receipt home
        address wallet = co.wallet();
        uint256 w0 = tok.balanceOf(wallet);
        vm.prank(A);
        book.collect(L, receipt);
        assertEq(tok.balanceOf(wallet) - w0, 2 * P, "the whole price");
        assertEq(bal(X), x0 - 2 * P);
        assertEq(co.seatsOf(X), 0, "the chain of the money waits for a further minting");
        assertEq(bal(C), 1e30, "the accomplice spent nothing");
        // C's solo minting never stands
        vm.warp(_dl(co, solo));
        vm.expectRevert(Chelek.NoMajority.selector);
        co.finalize(solo);
        assertEq(co.standing(), 0);
    }

    // ------------------------------------------------------------------
    // (b) the company that wants the money and not to give the seats
    // ------------------------------------------------------------------

    /// Against a subscriber with no signers, at a company on one chain. The
    /// company's minting carries a spend of the price to itself beside the
    /// note: the book refuses it (`BadNote`) and the company cannot fire it
    /// itself (`NotPayer`). Its next try is a proposal past the count X
    /// wrote, and X takes its money back at once. Nothing reached the wallet.
    function test_playB_companyAgainstAnUnsignedSubscriber_getsNothing() public {
        uint256 until = now_() + 12 * WINDOW;
        uint256 x0 = bal(X);
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, noSigners(), until);
        address wallet = co.wallet();
        uint256 w0 = tok.balanceOf(wallet);
        Chelek.Call[] memory cs = new Chelek.Call[](2);
        cs[0] = Chelek.Call(address(book), 0, noteData(d, noSigners(), until));
        cs[1] = Chelek.Call(wallet, 0, abi.encodeWithSignature("pay(address,address,uint256)", address(tok), A, 2 * P));
        uint256 m = postRaw(co, cs, 0, oneIssue(X, address(book), 2, 0));
        affirmAB(co, m);
        warpPast(co, m);
        co.finalize(m);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(m, noSigs());
        vm.prank(A);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(m);
        // the company tries again: one proposal past what X wrote
        postMint(X, 2, d, noSigners(), until);
        book.unlock(L);
        assertEq(bal(X), x0, "X has its money back before its term");
        assertEq(tok.balanceOf(wallet), w0, "nothing reached the wallet");
        assertEq(co.seatsOf(X), 0);
    }

    /// Against a subscriber with signers, on two chains. Both mintings
    /// stand; X signs. The company, holding the public receipt, tries to put
    /// the price in its wallet without the seats: `collect` answers
    /// `TooEarly` while its minting stands, in every second of it. X's
    /// client lands `mint` on the chain of the money: seats and price in one
    /// call; anyone carries the receipt to the other chain. The one road
    /// the company has past this is a minting that stands and can never be
    /// fired (test/AdvA4.cap.t.sol).
    function test_playB_companyAgainstASignedSubscriber_gateHoldsUntilTheMint() public {
        _mutual();
        uint256 until = now_() + 12 * WINDOW;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 m1 = postMintAt(co, book, X, 2, d, l1(S1), until - 2 * WINDOW);
        uint256 m2 = postMintAt(co2, book2, X, 2, d, l1(S1), until - 3 * WINDOW);
        affirmAB(co, m1);
        affirmAB(co2, m2);
        warpPast(co, m1);
        co.finalize(m1);
        co2.finalize(m2);
        bytes[] memory receipt = r1(k1, d);
        uint256 e1 = _exp(co, m1);
        uint256[3] memory at = [now_(), (now_() + e1) / 2, e1];
        for (uint256 i = 0; i < 3; i++) {
            vm.warp(at[i]);
            vm.prank(A);
            vm.expectRevert(ChelekBook.TooEarly.selector);
            book.collect(L, receipt);
        }
        vm.warp(at[0]);
        address wallet = co.wallet();
        uint256 w0 = tok.balanceOf(wallet);
        book.mint(m1, receipt);
        assertEq(tok.balanceOf(wallet) - w0, 2 * P);
        assertEq(co.seatsOf(X), 2);
        vm.prank(T);
        book2.mint(m2, receipt);
        assertEq(co2.seatsOf(X), 2);
    }

    // ------------------------------------------------------------------
    // (c) the third party that would keep others' money and seats still
    // ------------------------------------------------------------------

    /// T holds no seat and no money. A transfer is under way on two chains.
    /// T calls every entry it can reach, before and at every term, with
    /// garbage and with copies of what is public; nothing it does moves
    /// anything or lengthens any term. X signs; the receipt lands on both
    /// chains in the seconds the parties chose.
    function test_playC_aStrangerWithNothing_cannotHoldAnything() public {
        _mutual();
        uint256 t0 = now_();
        uint256 U = t0 + 12 * WINDOW;
        uint256 u = t0 + 6 * WINDOW;
        uint256 id = bidAcrossAs(X, P, 2, l1(S1), U);
        (bytes32 d, uint256 f, uint256 L) = sellAcrossAs(B, id, 2, u);
        vm.prank(B);
        uint256 f2 = book2.freeze(d, X, 2, l1(S1), u - WINDOW);
        vm.startPrank(T);
        bytes[] memory junk = r1(k2, d); // a receipt by a key that is no signer
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(f, junk);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book2.release(f2, junk);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.thaw(f);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(L);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(L, r1(k1, d));
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(id, 1, T, u); // the bid is taken whole: nothing left to take
        vm.stopPrank();
        // X signs; the receipt lands on the other chain at its last second, on the chain of the money at its own
        bytes[] memory receipt = r1(k1, d);
        vm.warp(u - WINDOW);
        book2.release(f2, receipt);
        vm.warp(u);
        uint256 out0 = bal(OUT);
        book.release(f, receipt);
        assertEq(bal(OUT) - out0, 2 * P);
        assertEq(co.seatsOf(X), 2);
        assertEq(co2.seatsOf(X), 2);
    }

    /// T finalizes, at its first second, a priced issue the company passed
    /// for another payer, ahead of X's minting: X's minting cannot be
    /// finalized while that issue stands (`Held`), and only its payer fires
    /// it. X's minting lapses at its expiry and X's money comes back at its
    /// own `until`, not a second later. What T reached is the company's own
    /// order of issues; X's money and the company's seats waited no longer
    /// than each wrote.
    function test_playC_aStrangersFinalize_holdsNothingPastItsOwnersTerms() public {
        uint256 until = now_() + 12 * WINDOW;
        uint256 x0 = bal(X);
        // a priced issue for W, passed by the table
        vm.prank(A);
        uint256 g = co.propose(0, noCalls(), address(tok), 0, oneIssue(W, W, 1, 5 * P), keccak256("priced"));
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 m = postMint(X, 2, d, l1(S1), until - 2 * WINDOW);
        affirmAB(co, g);
        affirmAB(co, m);
        warpPast(co, g);
        vm.prank(T);
        co.finalize(g);
        vm.warp(_dl(co, m));
        vm.expectRevert(Chelek.Held.selector);
        co.finalize(m);
        vm.warp(_exp(co, m) + 1);
        vm.expectRevert(Chelek.AfterExpiry.selector);
        co.finalize(m);
        vm.warp(until);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(L);
        vm.warp(until + 1);
        book.unlock(L);
        assertEq(bal(X), x0);
    }

    // ------------------------------------------------------------------
    // (d) the holder that would undo an agreed trade and lose nothing
    // ------------------------------------------------------------------

    /// After X has signed a transfer, holder C does what it can alone on
    /// both chains: posts a closing, objects, moves its own seats, and
    /// finalizes another issue. The releases on both chains go through.
    function test_playD_aHolderAfterTheReceipt_cannotUndoATransfer() public {
        _mutual();
        uint256 U = now_() + 12 * WINDOW;
        uint256 u = now_() + 6 * WINDOW;
        uint256 id = bidAcrossAs(X, P, 2, l1(S1), U);
        (bytes32 d, uint256 f, uint256 L) = sellAcrossAs(B, id, 2, u);
        vm.prank(B);
        uint256 f2 = book2.freeze(d, X, 2, l1(S1), u - WINDOW);
        // a gift the table passed earlier, which C will finalize
        vm.prank(A);
        uint256 g = co.propose(0, noCalls(), address(tok), 0, oneIssue(Z, Z, 1, 0), keccak256("gift"));
        affirmAB(co, g);
        bytes[] memory receipt = r1(k1, d);
        vm.warp(_dl(co, g));
        vm.startPrank(C);
        co.propose(0, oneCall(address(co), abi.encodeWithSignature("setSuccessor(address)", C)), address(0), 0, noIssue(), 0);
        co2.propose(0, oneCall(address(co2), abi.encodeWithSignature("setSuccessor(address)", C)), address(0), 0, noIssue(), 0);
        co.finalize(g);
        co.transferSeats(Y, 4);
        vm.stopPrank();
        book2.release(f2, receipt);
        book.release(f, receipt);
        assertEq(co.seatsOf(X), 2);
        assertEq(co2.seatsOf(X), 2);
        assertFalse(lockV(book, L).live);
    }

    /// A subscription with signers whose mintings stand on both chains and
    /// which X has signed: holder C unbinds its funding, tries to finalize
    /// and to execute another issue, and posts a closing. Both mintings fire.
    /// Before the mintings were final, C's objection was the one way, the
    /// veto every seat carries, and it costs the others time alone.
    function test_playD_aHolderAfterTheReceipt_cannotUndoAMinting_itsVetoCameBefore() public {
        _mutual();
        uint256 until = now_() + 12 * WINDOW;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), until);
        vm.prank(A);
        uint256 g = co.propose(0, noCalls(), address(tok), 0, oneIssue(Z, Z, 1, 0), keccak256("gift"));
        uint256 m1 = postMintAt(co, book, X, 2, d, l1(S1), until - 2 * WINDOW);
        uint256 m2 = postMintAt(co2, book2, X, 2, d, l1(S1), until - 3 * WINDOW);
        affirmAB(co, g);
        affirmAB(co, m1);
        affirmAB(co2, m2);
        warpPast(co, m1);
        co.finalize(m1);
        co2.finalize(m2);
        bytes[] memory receipt = r1(k1, d);
        vm.startPrank(C);
        co.bindWallet(C, address(0)); // its old funding no longer accepted
        vm.expectRevert(Chelek.Held.selector);
        co.finalize(g);
        vm.expectRevert(Chelek.Held.selector);
        co.executeProposal(g);
        co.propose(0, oneCall(address(co), abi.encodeWithSignature("setSuccessor(address)", C)), address(0), 0, noIssue(), 0);
        vm.stopPrank();
        book.mint(m1, receipt);
        book2.mint(m2, receipt);
        assertEq(co.seatsOf(X), 2);
        assertEq(co2.seatsOf(X), 2);
        assertTrue(lockV(book, L).paid);
    }
}
