// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// VULN, round one: a key stolen and then retired, a stranger at the
/// family's succession book, the company's passage at the window's close,
/// the minting the book fires, and a closed vessel. Every step of an attack
/// on a retired key is taken after the retirement.
contract VulnK1Keys is AcrossBase {
    GaleedSuccessionBook internal fam;
    address internal A2 = address(0xA2A2); // A's new key
    address internal TH = address(0x7EEF); // the thief, who keeps A's former key
    address internal PA = address(0xFA77); // A's own payout, bound by the former key
    address internal PA2 = address(0xFA22); // the payout A2 binds

    function setUp() public {
        setUpAcross();
        fam = putFamily();
        approveBook(co, book, A, 10);
    }

    // ---------------------------------------------------------------------
    // A key that has been retired: every step below is taken after A's
    // record passed to A2. The thief is modelled by pranking as A.
    // ---------------------------------------------------------------------

    function test_k1_aRetiredKey_cannotActRedirectOrRetakeAnything() public {
        // in office: A bound a payout, bid across chains, and left money at the ledger
        vm.prank(A);
        co.bindWallet(FA, PA);
        uint256 bidId = bidAcrossAs(X, 3, 2, l1(S1), 600); // X's own bid, to be sold into
        tok.mint(co.ledger(), 2000);
        // A retires: its record passes to A2, which binds its own payout
        handOnFamily(A, A2);
        vm.prank(A2);
        co.bindWallet(A2, PA2);
        // after the retirement, every entry that reads its caller refuses the former key
        bytes[] memory tries = new bytes[](13);
        tries[0] = abi.encodeCall(Chelek.propose, (0, oneCall(address(tok), hex"00"), address(0), 0, noIssue(), 0));
        tries[1] = abi.encodeCall(Chelek.object, (0));
        tries[2] = abi.encodeCall(Chelek.objectUpstream, (address(co), 0, new address[](0)));
        tries[3] = abi.encodeCall(Chelek.affirm, (0));
        tries[4] = abi.encodeCall(Chelek.consentIssue, (0));
        tries[5] = abi.encodeCall(Chelek.dismiss, (B));
        tries[6] = abi.encodeCall(Chelek.bindWallet, (TH, TH));
        tries[7] = abi.encodeCall(Chelek.acceptFunding, (TH));
        tries[8] = abi.encodeCall(Chelek.transferSeats, (TH, 1));
        tries[9] = abi.encodeCall(Chelek.approveSeats, (TH, 10));
        tries[10] = abi.encodeCall(Chelek.transferSeatsFrom, (B, TH, 1));
        tries[11] = abi.encodeCall(Chelek.holdSeats, (A, 1));
        tries[12] = abi.encodeCall(Chelek.releaseSeats, (A, TH, 1));
        post(co, B, oneCall(address(tok), hex"00")); // a proposal 0 to aim at
        for (uint256 i = 0; i < tries.length; i++) {
            vm.prank(A);
            (bool ok, bytes memory ret) = address(co).call(tries[i]);
            assertFalse(ok, "a retired key acted at the company");
            assertEq(bytes4(ret), Chelek.NotCurrent.selector);
        }
        // and at the book: it sells nothing, holds nothing, bids nothing, subscribes nothing
        bytes[] memory bt = new bytes[](9);
        bt[0] = abi.encodeCall(ChelekBook.sellAcross, (bidId, 1, TH, untilOfBid(book, bidId)));
        bt[1] = abi.encodeCall(ChelekBook.freeze, (bytes32(0), X, 1, l1(S1), now_() + 10));
        bt[2] = abi.encodeCall(ChelekBook.sell, (address(tok), 1, 0, nobody(), one(bidId), TH));
        bt[3] = abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, A, vm.getBlockTimestamp() + LIFE, postedOf(book)));
        bt[4] = abi.encodeCall(ChelekBook.bidAcross, (address(tok), 1, 1, A, l1(S1), vm.getBlockTimestamp() + 5));
        bt[5] = abi.encodeCall(ChelekBook.subscribeAcross, (address(tok), 1, 1, A, l1(S1), now_() + 5));
        bt[6] = abi.encodeCall(ChelekBook.subscribe, (address(tok), 1, 1, A, now_() + 5, postedOf(book) + 1));
        bt[7] = abi.encodeCall(ChelekBook.sellAcross, (bidId, 1, TH, now_() + 1));
        bt[8] = abi.encodeCall(ChelekBook.bidAcross, (address(tok), 1, 1, A, l1(TH), vm.getBlockTimestamp() + 5));
        for (uint256 i = 0; i < bt.length; i++) {
            vm.prank(A);
            (bool ok, bytes memory ret) = address(book).call(bt[i]);
            assertFalse(ok, "a retired key acted at the book");
            assertEq(bytes4(ret), ChelekBook.NotCurrent.selector);
        }
        // nor can it hand its record on again, or take another's
        vm.prank(A);
        vm.expectRevert();
        fam.declare(TH);
        vm.prank(A);
        vm.expectRevert();
        fam.accede(B);
        // what stands under the former key is paid at the current key's setting, by anyone's claim
        vm.prank(TH);
        co.withdrawFor(A, address(tok));
        assertEq(tok.balanceOf(PA), 0, "the former key's payout receives nothing");
        assertEq(tok.balanceOf(PA2), 1000, "A's half goes to A2's payout");
        // the sweep (a written allowance of the revision) sends nothing to the sweeper
        tok.mint(co.wallet(), 500);
        uint256 th0 = tok.balanceOf(A) + tok.balanceOf(TH);
        ChelekWallet cw = ChelekWallet(co.wallet());
        vm.prank(A);
        cw.sweep(address(tok));
        assertEq(tok.balanceOf(A) + tok.balanceOf(TH), th0);
        co.withdrawFor(A, address(tok));
        assertEq(tok.balanceOf(PA2), 1000 + 250);
        // A2 gathers the seats; the former key's affirmations count for nothing thereafter
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 10);
        assertEq(co.seatsOf(A), 0);
    }

    /// The thief also tries the one move that needs no allowance: a current
    /// key of its own record taking another record's seats.
    function test_k1_noCurrentKeyGathersFromAnotherRecord() public {
        // TH is the current key of its own record, two keys long
        address TH2 = address(0x7EF2);
        handOnFamily(TH, TH2);
        vm.prank(TH2);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(B, TH2, 1);
        vm.prank(TH2);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(TH, B, 0 + 1); // and no gathering moves to a third address
        // B's record passes to B2; TH2 still reaches nothing of B's
        address B2 = address(0xB2B2);
        handOnFamily(B, B2);
        vm.prank(TH2);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(B, TH2, 1);
        // only B2 gathers into its own name, and only into it
        vm.prank(B2);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(B, TH2, 1);
        vm.prank(B2);
        co.transferSeatsFrom(B, B2, 6);
        assertEq(co.seatsOf(B2), 6);
    }

    /// A stranger at the family's book makes nobody's current key its own:
    /// it cannot take up a record not declared to it, cannot jump a pending
    /// declaration, and a declaration of its own toward another address
    /// changes nothing for that address.
    function test_k1_aStrangerAtTheSuccessionBook_takesNoRecord() public {
        vm.prank(TH);
        vm.expectRevert();
        fam.accede(A);
        // A declares A2; the stranger tries to take it up first
        vm.prank(A);
        fam.declare(A2);
        vm.prank(TH);
        vm.expectRevert();
        fam.accede(A);
        // the stranger declares toward A2 and toward B: nothing changes for them
        vm.prank(TH);
        fam.declare(A2);
        assertEq(fam.current(A2), A2);
        assertEq(fam.current(A), A);
        vm.prank(TH);
        fam.declare(B);
        assertEq(fam.current(B), B);
        // A2 still takes up A's record
        vm.prank(A2);
        fam.accede(A);
        assertEq(fam.current(A), A2);
        assertEq(fam.current(TH), TH);
        // and a manager's appointment cannot be reached through the stranger's record
        string[] memory tags = new string[](0);
        uint256 id = post(co, B, oneCall(address(co), abi.encodeCall(Chelek.appoint, (Z, tags))));
        vm.prank(B);
        co.affirm(id);
        vm.prank(C);
        co.affirm(id);
        vm.prank(A2);
        vm.expectRevert(Chelek.NotHolder.selector); // A2 holds nothing until it gathers
        co.affirm(id);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 10);
        vm.prank(A2);
        co.affirm(id);
        co.executeProposal(id);
        vm.prank(TH);
        vm.expectRevert();
        fam.accede(Z);
        vm.prank(TH);
        vm.expectRevert(Chelek.NotPoster.selector);
        co.propose(0, oneCall(address(tok), hex"00"), address(0), 0, noIssue(), 0);
    }

    // ---------------------------------------------------------------------
    // the minting the book fires
    // ---------------------------------------------------------------------

    /// The book fires no proposal but a gated one naming it as payer at no
    /// price: a priced element naming the book wants a word the book never
    /// gives, an element gated to
    /// another payer refuses the book, a note to another book is no note.
    function test_k1_mint_firesOnlyTheBooksZeroPriceGatedIssues() public {
        (bytes32 deal,) = subscribeAs(X, 100, l1(S1), now_() + 100 * WINDOW);
        bytes memory nd = noteData(deal, l1(S1), now_() + 50 * WINDOW);
        // (a) a priced element with the book as payer
        Chelek.Issue[] memory i1 = new Chelek.Issue[](1);
        i1[0] = Chelek.Issue(X, address(book), 1, 100);
        vm.prank(A);
        uint256 p1 = co.propose(0, oneCall(address(book), nd), address(tok), 0, i1, 0);
        passAndFinalize(co, p1);
        vm.expectRevert(Chelek.PullFailed.selector);
        book.mint(p1, r1(k1, deal));
        // its expiry lets the next one stand
        vm.warp(expiryOf(co, p1) + 1);
        // (b) an element gated to another payer
        Chelek.Issue[] memory i2 = new Chelek.Issue[](1);
        i2[0] = Chelek.Issue(X, Y, 1, 0);
        vm.prank(A);
        uint256 p2 = co.propose(0, oneCall(address(book), nd), address(tok), 0, i2, 0);
        passAndFinalize(co, p2);
        vm.expectRevert(Chelek.NotPayer.selector);
        book.mint(p2, r1(k1, deal));
        vm.warp(expiryOf(co, p2) + 1);
        // (c) a note addressed to another company's book
        CharterValues memory cv = allWeekCharter(keccak256("another company"));
        Chelek other = foundCompany(cv);
        ChelekBook ob = ChelekBook(bookLogic.open(address(other)));
        Chelek.Issue[] memory i3 = new Chelek.Issue[](1);
        i3[0] = Chelek.Issue(X, address(book), 1, 0);
        vm.prank(A);
        uint256 p3 = co.propose(0, oneCall(address(ob), nd), address(tok), 0, i3, 0);
        passAndFinalize(co, p3);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(p3, r1(k1, deal));
        // and the other company's book cannot fire it either: it is not the payer
        vm.expectRevert(Chelek.NoProposal.selector);
        ob.mint(p3, r1(k1, deal)); // ob reads its own company, which has no such proposal
        assertEq(co.seatsOf(X), 0);
    }

    /// A note spelled out of the canonical shape (its array placed after
    /// padding, trailing bytes) is read by the book exactly as the company's
    /// call to `note` reads it: the deal and signers the book checks are the
    /// ones the proposal's digest commits to.
    function test_k1_mint_readsANonCanonicalNoteAsTheCallDoes() public {
        (bytes32 deal,) = subscribeAs(X, 100, l1(S1), now_() + 100 * WINDOW);
        uint256 until = now_() + 50 * WINDOW;
        // selector, deal, offset 0x80 (one word of padding), until, padding, length 1, S1, trailing word
        bytes memory nd = abi.encodePacked(
            ChelekBook.note.selector,
            deal,
            uint256(0x80),
            until,
            bytes32(uint256(0xdead)),
            uint256(1),
            uint256(uint160(S1)),
            bytes32(uint256(0xbeef))
        );
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(X, address(book), 3, 0);
        vm.prank(A);
        uint256 pid = co.propose(0, oneCall(address(book), nd), address(tok), 0, issue, 0);
        passAndFinalize(co, pid);
        // a receipt by anyone else is refused; S1's fires it
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, r1(k2, deal));
        book.mint(pid, r1(k1, deal));
        assertEq(co.seatsOf(X), 3);
    }

    // ---------------------------------------------------------------------
    // passage at the window's close
    // ---------------------------------------------------------------------

    /// WRITTEN LIMIT, measured: anyone may finalize an issue the table passed
    /// and left for its payer to fire; it then stands for the rest of its own
    /// window, which the poster chose and which may be far longer than the
    /// shortest, holding every other issue and every unanimous act, and
    /// nobody can withdraw it any more.
    function test_k1_anOutsiderFinalizesALongOffer_andItStandsItsWholeWindow() public {
        Chelek.Issue[] memory i1 = new Chelek.Issue[](1);
        i1[0] = Chelek.Issue(Y, Y, 1, 500); // a priced offer to Y, a 30-window to decide
        vm.prank(A);
        uint256 offer = co.propose(30 * WINDOW, noCalls(), address(tok), 0, i1, 0);
        vm.prank(A);
        co.affirm(offer);
        vm.prank(B);
        co.affirm(offer);
        warpPast(co, offer);
        // Y has not decided; a stranger finalizes the offer
        vm.prank(T);
        co.finalize(offer);
        assertEq(co.standing(), offer + 1);
        // the table now issues nothing else, by window or by unanimity, for ~30 windows
        (bytes32 deal,) = subscribeAs(X, 100, l1(S1), now_() + 100 * WINDOW);
        uint256 pid = postMint(X, 1, deal, l1(S1), now_() + 90 * WINDOW);
        passAndFinalizeExpectHeld(pid);
        uint256 gift = post(co, A, oneCall(address(tok), hex"00"));
        vm.prank(A);
        co.affirm(gift);
        vm.prank(B);
        co.affirm(gift);
        vm.prank(C);
        co.affirm(gift);
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(gift);
        // and nobody may kill the offer: it is final
        vm.prank(C);
        vm.expectRevert(Chelek.NotPending.selector);
        co.object(offer);
        // the stand ends with the offer's own expiry
        vm.warp(expiryOf(co, offer));
        assertEq(co.standing(), offer + 1);
        vm.warp(expiryOf(co, offer) + 1);
        assertEq(co.standing(), 0);
        assertTrue(expiryOf(co, offer) - deadlineOf(co, offer) >= 30 * WINDOW);
    }

    function passAndFinalizeExpectHeld(uint256 pid) internal {
        vm.prank(A);
        co.affirm(pid);
        vm.prank(B);
        co.affirm(pid);
        warpPast(co, pid);
        vm.expectRevert(Chelek.Held.selector);
        co.finalize(pid);
    }

    // ---------------------------------------------------------------------
    // a closed vessel
    // ---------------------------------------------------------------------

    /// INFO: a closed vessel's holders still fire `objectUpstream` at an
    /// upper table in the vessel's name until the successor takes the
    /// record up; the standard document's list of what a closed vessel
    /// still answers does not name it.
    function test_k1_aClosedVessel_stillVetoesUpstream_untilTheAccession() public {
        // an upper table where `co` holds 5 seats
        CharterValues memory u = allWeekCharter(keccak256("an upper table"));
        u.seats = 10;
        u.holders = new Chelek.Holder[](2);
        u.holders[0] = Chelek.Holder(address(co), 5);
        u.holders[1] = Chelek.Holder(W, 5);
        Chelek up = foundCompany(u);
        // co's last act: declare toward a successor, aim the pointer
        address nuAddr = address(0x5EC0);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(SUCCESSION, 0, abi.encodeCall(GaleedSuccessionBook.declare, (nuAddr)));
        calls[1] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setSuccessor, (nuAddr)));
        uint256 last = post(co, A, calls);
        vm.prank(A);
        co.affirm(last);
        vm.prank(B);
        co.affirm(last);
        vm.prank(C);
        co.affirm(last);
        co.executeProposal(last);
        assertEq(co.successor(), nuAddr);
        // W posts at the upper table; a holder of the closed vessel vetoes it there
        uint256 uid = post(up, W, oneCall(address(tok), hex"00"));
        vm.prank(C);
        co.objectUpstream(address(up), uid, new address[](0));
        (, Chelek.State st,,,,,,,,,) = up.proposalOf(uid);
        assertTrue(st == Chelek.State.Objected);
        // once the successor takes the record up, the closed vessel is no current key
        vm.prank(nuAddr);
        fam.accede(address(co));
        uint256 uid2 = post(up, W, oneCall(address(tok), hex"00"));
        vm.prank(C);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.objectUpstream(address(up), uid2, new address[](0));
    }

    /// The upgrade road cannot be blocked by a stranger at the family's
    /// book: declaring toward the successor first marks nothing on it.
    function test_k1_theUpgradeRoad_isNotBlockedByAStrangersDeclaration() public {
        address nuAddr = address(0x5EC0);
        vm.prank(TH);
        fam.declare(nuAddr); // the stranger names the successor first
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(SUCCESSION, 0, abi.encodeCall(GaleedSuccessionBook.declare, (nuAddr)));
        calls[1] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setSuccessor, (nuAddr)));
        uint256 last = post(co, A, calls);
        vm.prank(A);
        co.affirm(last);
        vm.prank(B);
        co.affirm(last);
        vm.prank(C);
        co.affirm(last);
        co.executeProposal(last);
        vm.prank(nuAddr);
        fam.accede(address(co));
        assertEq(fam.current(address(co)), nuAddr);
        // and the stranger's own pending declaration gives it nothing
        assertEq(fam.current(TH), TH);
    }
}
