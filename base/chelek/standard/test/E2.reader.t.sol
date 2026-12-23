// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// Reader seat E, round 2: sentences of the two laws and of the book
/// document run against the contracts.
contract E2Reader is AcrossBase {
    address internal P = address(0x9A7E4);
    address internal Q = address(0x9A7E5);
    address internal O = address(0x0E0E);
    address internal M = address(0x4D4D);

    function setUp() public {
        setUpAcross();
    }

    function _exec(Chelek c, uint256 id, address caller) internal returns (bytes4) {
        vm.prank(caller);
        try c.executeProposal(id) {
            return bytes4(0);
        } catch (bytes memory r) {
            return r.length >= 4 ? bytes4(r) : bytes4(0xffffffff);
        }
    }

    function _postIssue(Chelek.Issue[] memory iss) internal returns (uint256 id) {
        vm.prank(A);
        id = co.propose(0, noCalls(), address(tok), 0, iss, keccak256("e2 issue"));
        affirmMajority(id);
    }

    // ------------------------------------------------------------------
    // proposal/1 s3.5, s4.4: a gated minting is fired only by a caller that
    // is the payer of every gated element; two payers, none fires
    // ------------------------------------------------------------------

    function test_E2_twoGatedPayers_noneFires_pendingOrFinal() public {
        Chelek.Issue[] memory iss = new Chelek.Issue[](2);
        iss[0] = Chelek.Issue(X, P, 1, 0);
        iss[1] = Chelek.Issue(Y, Q, 1, 0);
        uint256 id = _postIssue(iss);
        warpPast(co, id);
        assertEq(_exec(co, id, P), Chelek.NotPayer.selector, "P");
        assertEq(_exec(co, id, Q), Chelek.NotPayer.selector, "Q");
        assertEq(_exec(co, id, T), Chelek.NotPayer.selector, "a stranger");
        assertEq(_exec(co, id, X), Chelek.NotPayer.selector, "a holder named");
        // finalized: the gate is the same, and the minting stands to its expiry fired by none
        co.finalize(id);
        assertEq(co.standing(), id + 1);
        assertEq(_exec(co, id, P), Chelek.NotPayer.selector, "P, final");
        assertEq(_exec(co, id, Q), Chelek.NotPayer.selector, "Q, final");
        vm.warp(expiryOf(co, id) + 1);
        assertEq(co.standing(), 0);
        assertEq(_exec(co, id, P), Chelek.AfterExpiry.selector);
    }

    function test_E2_twoPricedPayers_bothConsenting_noneFires() public {
        Chelek.Issue[] memory iss = new Chelek.Issue[](2);
        iss[0] = Chelek.Issue(X, P, 1, 100);
        iss[1] = Chelek.Issue(Y, Q, 1, 100);
        uint256 id = _postIssue(iss);
        address w = co.wallet();
        tok.mint(P, 100);
        tok.mint(Q, 100);
        vm.prank(P);
        tok.approve(w, 100);
        vm.prank(Q);
        tok.approve(w, 100);
        vm.prank(P);
        co.consentIssue(id);
        vm.prank(Q);
        co.consentIssue(id);
        warpPast(co, id);
        assertEq(_exec(co, id, P), Chelek.NotPayer.selector);
        assertEq(_exec(co, id, Q), Chelek.NotPayer.selector);
    }

    function test_E2_onePayerOfEveryGatedElement_fires_besideAnUngatedOne() public {
        Chelek.Issue[] memory iss = new Chelek.Issue[](3);
        iss[0] = Chelek.Issue(X, P, 1, 0);
        iss[1] = Chelek.Issue(Y, Y, 1, 0); // not gated: its payer is not asked
        iss[2] = Chelek.Issue(Z, P, 2, 0);
        uint256 id = _postIssue(iss);
        warpPast(co, id);
        assertEq(_exec(co, id, Y), Chelek.NotPayer.selector);
        assertEq(_exec(co, id, P), bytes4(0));
        assertEq(co.seatsOf(Z), 2);
    }

    // ------------------------------------------------------------------
    // proposal/1 s4.4, s7; the standard's document s8: a company takes up
    // another's record by a structural act, and only where that record's
    // current key declared it; its own address joins that record, so an
    // appointment kept under its own address elsewhere lapses
    // ------------------------------------------------------------------

    function _pass(Chelek c, uint256 id) internal {
        vm.prank(A);
        c.affirm(id);
        vm.prank(B);
        c.affirm(id);
        warpPast(c, id);
        c.executeProposal(id);
    }

    function test_E2_companyAccedes_appointmentElsewhereLapses_andItGathersTheFormerKeysSeats() public {
        GaleedSuccessionBook sb = putFamily();
        Chelek co2 = foundCompany(allWeekCharter(keccak256("e2 the second company")));
        // co appoints co2 its manager
        _pass(co, post(co, A, oneCall(address(co), abi.encodeCall(Chelek.appoint, (address(co2), new string[](0))))));
        (bool act,,) = co.managerOf(address(co2));
        assertTrue(act);
        // co2, as manager, posts a silent act at co (by a silent act of its own)
        bytes memory silent = abi.encodeWithSignature("balanceOf(address)", A);
        uint256 p2 = post(
            co2,
            A,
            oneCall(
                address(co),
                abi.encodeCall(Chelek.propose, (0, oneCall(address(tok), silent), address(0), 0, noIssue(), keccak256("m")))
            )
        );
        (,, bool s2,,,,,,,,) = co2.proposalOf(p2);
        assertFalse(s2, "posting at another table is silent");
        warpPast(co2, p2);
        co2.executeProposal(p2);
        uint256 mp = co.proposalCount() - 1;
        (address proposer,,,,,,,,,,) = co.proposalOf(mp);
        assertEq(proposer, address(co2));
        // O holds a seat at co
        vm.prank(A);
        co.transferSeats(O, 1);
        // a taking-up no declaration names fails as a call, and the act with it
        uint256 snap = vm.snapshotState();
        vm.prank(O);
        sb.declare(M);
        uint256 bad = post(co2, A, oneCall(SUCCESSION, abi.encodeCall(GaleedSuccessionBook.accede, (O))));
        vm.prank(A);
        co2.affirm(bad);
        vm.prank(B);
        co2.affirm(bad);
        warpPast(co2, bad);
        vm.expectRevert();
        co2.executeProposal(bad);
        assertEq(sb.current(O), O);
        vm.revertToState(snap);
        // O declares co2; co2 takes the record up by a structural act
        vm.prank(O);
        sb.declare(address(co2));
        uint256 up = post(co2, A, oneCall(SUCCESSION, abi.encodeCall(GaleedSuccessionBook.accede, (O))));
        (,, bool s,,,,,,,,) = co2.proposalOf(up);
        assertTrue(s, "accede is structural");
        _pass(co2, up);
        assertEq(sb.current(O), address(co2));
        assertEq(sb.current(address(co2)), address(co2));
        assertEq(sb.root(address(co2)), O);
        // the appointment kept under co2's own address answers no longer, and its act dies at passage
        (act,,) = co.managerOf(address(co2));
        assertFalse(act, "the appointment lapsed");
        warpPast(co, mp);
        assertEq(_exec(co, mp, T), Chelek.ManagerGone.selector);
        // co2 now acts for O: it gathers O's seat at co with no allowance, by a silent act
        uint256 g = post(co2, A, oneCall(address(co), abi.encodeCall(Chelek.transferSeatsFrom, (O, address(co2), 1))));
        (,, bool sg,,,,,,,,) = co2.proposalOf(g);
        assertFalse(sg, "the gathering is none of the thirteen");
        warpPast(co2, g);
        co2.executeProposal(g);
        assertEq(co.seatsOf(address(co2)), 1);
        assertEq(co.seatsOf(O), 0);
        // and O, a former key, acts nowhere that reads its caller
        vm.prank(O);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.bindWallet(O, address(0));
    }

    function test_E2_accede_onlyWhereTheRecordsCurrentKeyDeclaredTheCaller() public {
        GaleedSuccessionBook sb = putFamily();
        address N = address(0x4E4E);
        address N2 = address(0x4E4F);
        vm.prank(T);
        vm.expectRevert();
        sb.accede(O); // nobody declared
        vm.prank(O);
        sb.declare(N);
        vm.prank(T);
        vm.expectRevert();
        sb.accede(O); // declared another
        vm.prank(O);
        sb.declare(M); // declared again, toward another, before any accession
        vm.prank(N);
        vm.expectRevert();
        sb.accede(O);
        vm.prank(M);
        sb.accede(O);
        assertEq(sb.current(O), M);
        // the former key declares nothing more, and nobody takes the record up through it
        vm.prank(O);
        vm.expectRevert();
        sb.declare(N2);
        vm.prank(M);
        sb.declare(N2);
        vm.prank(N2);
        vm.expectRevert();
        sb.accede(O); // O is no current key: the record is M's to hand on
        vm.prank(N2);
        sb.accede(M);
        assertEq(sb.current(O), N2);
        assertEq(sb.root(N2), O);
    }

    // ------------------------------------------------------------------
    // the book document
    // ------------------------------------------------------------------

    /// s3: a bid stays its bidder's after the bidder's record passes on;
    /// `Withdrawn` names that bidder, and the money goes to the payer's current key.
    function test_E2_withdrawn_namesTheBidder_paysTheCurrentKey() public {
        putFamily();
        uint256 id = placeBid(X, 7, 3);
        address X2 = address(0xC2C2);
        handOnFamily(X, X2);
        (address bidder,,,,,,) = book.bidOf(id);
        assertEq(bidder, X, "the bid stays X's");
        vm.warp(untilOfBid(book, id) + 1);
        uint256 before = tok.balanceOf(X2);
        vm.expectEmit(true, true, false, true, address(book));
        emit Withdrawn(id, X, 21);
        book.withdraw(id);
        assertEq(tok.balanceOf(X2), before + 21);
    }

}
