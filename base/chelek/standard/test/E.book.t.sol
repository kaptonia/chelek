// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// Calls the two books on another's behalf: what it records is its own.
contract Forwarder {
    function fwd(address to, bytes calldata data) external returns (bool ok) {
        (ok,) = to.call(data);
    }
}

/// Reader seat E: the minting across chains against the gate, the books'
/// "record under their caller", and the closed vessel.
contract ELawBook is AcrossBase {
    function setUp() public {
        setUpAcross();
    }

    /// The shape of proposal/1 s4.3's minting across chains: structural, gated, not priced, no contribution;
    /// fired by the book alone, and by the book only on the receipt.
    function test_mintAcross_shape_gate() public {
        bytes32 deal = keccak256("a deal on another chain");
        uint256 until = now_() + 10 * WINDOW;
        uint256 pid = postMint(X, 3, deal, l2(S1, S2), until);
        (,, bool structural,,,,,,, uint256 share,) = co.proposalOf(pid);
        assertTrue(structural);
        assertEq(share, 0);
        Chelek.Issue[] memory iss = co.issueOf(pid);
        assertEq(iss[0].amount, 0); // not priced
        assertTrue(iss[0].payer != iss[0].holder); // gated
        passAndFinalize(co, pid);
        vm.prank(T);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(pid);
        vm.prank(X);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(pid);
        // the book, without the receipt: refused; with one signer missing: refused
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, r1(k1, deal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, r2(k2, k1, deal));
        // the receipt, carried by anyone
        vm.prank(T);
        book.mint(pid, r2(k1, k2, deal));
        assertEq(co.seatsOf(X), 3);
        assertTrue(stateOf(co, pid) == Chelek.State.Executed);
    }

    /// proposal/1 s7: both books record under their caller.
    function test_booksRecordUnderTheirCaller() public {
        ChelekCopies copies = ChelekCopies(
            deployThrough(keccak256("chelek/1/copies"), type(ChelekCopies).creationCode)
        );
        GaleedSuccessionBook sb = putFamily();
        Forwarder f = new Forwarder();
        assertTrue(f.fwd(address(copies), abi.encodeCall(ChelekCopies.record, (999, address(0xC0))) ));
        assertEq(copies.copyOf(address(co), 999), address(0));
        assertEq(copies.copyOf(address(f), 999), address(0xC0));
        assertTrue(f.fwd(address(sb), abi.encodeCall(GaleedSuccessionBook.declare, (address(0xC1)))));
        assertEq(sb.pending(address(co)), address(0));
        assertEq(sb.pending(address(f)), address(0xC1));
        assertEq(sb.current(address(co)), address(co));
        // the company records only by its own call, read structural
        uint256 id = post(co, A, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (999, address(0xC2)))));
        (,, bool s,,,,,,,,) = co.proposalOf(id);
        assertTrue(s);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(copies.copyOf(address(co), 999), address(0xC2));
        // the own chain is refused
        vm.expectRevert(ChelekCopies.OwnChain.selector);
        copies.record(block.chainid, address(0xC3));
    }

    /// An address that takes up another record takes that record's root: an appointment kept under its own
    /// address as root answers for it no longer, and what it posted under it dies at passage.
    function test_accedeMovesTheRoot() public {
        GaleedSuccessionBook sb = putFamily();
        address N = address(0x4E);
        address O = address(0x0E);
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.appoint, (N, new string[](0)))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
        (bool act,,) = co.managerOf(N);
        assertTrue(act);
        uint256 p1 = post(co, N, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", N)));
        vm.prank(O);
        sb.declare(N);
        vm.prank(N);
        sb.accede(O);
        assertEq(sb.current(N), N);
        assertEq(sb.root(N), O);
        (act,,) = co.managerOf(N);
        assertFalse(act);
        warpPast(co, p1);
        vm.expectRevert(Chelek.ManagerGone.selector);
        co.executeProposal(p1);
        vm.prank(N);
        vm.expectRevert(Chelek.NotPoster.selector);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, new Chelek.Issue[](0), bytes32(0));
    }

    /// charter/1 s8 Lineage: a vessel whose pointer is aimed posts and performs no further proposal,
    /// and what arrives afterwards is its holders' to claim.
    function test_closedVessel() public {
        uint256 later = post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0xBEEF)))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        vm.prank(C);
        co.affirm(id);
        co.executeProposal(id); // every seat: at once
        vm.prank(A);
        vm.expectRevert(Chelek.Closed.selector);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, new Chelek.Issue[](0), bytes32(0));
        warpPast(co, later);
        vm.expectRevert(Chelek.Closed.selector);
        co.executeProposal(later);
        tok.mint(co.ledger(), 2000);
        co.withdrawFor(B, address(tok));
        assertEq(tok.balanceOf(FB), 600);
    }
}
