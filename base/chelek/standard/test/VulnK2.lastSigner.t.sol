// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";

/// VULN, round 2: who carries the receipt of a subscription that names
/// signers, and when. The receipt is one, every signer of the subscriber
/// signing it, and whoever holds it whole first decides where and when it
/// lands. The subscription runs to the `until` its subscriber wrote, which
/// may be later than every minting's last second, so there is a stretch in
/// which `collect` pays the sum to the wallet and no `mint` can fire
/// anywhere. A signer that carries the receipt to `collect` inside that
/// stretch pays the subscriber's price to the wallet with no seat minted
/// on any chain. `collect` stands as the company's later move; the
/// subscriber's client keeps its `until` inside the minting's time. These
/// tests record the behaviour.
contract VulnK2LastSigner is AcrossBase {
    address internal Y2; // the holder A's own second address, admitted and named

    function setUp() public {
        setUpAcross();
        Y2 = address(0xA11CE2);
        admit(co, Y2);
        give(tok, Y2, address(book), 1e30);
    }

    struct Run {
        uint256 lk;
        bytes32 deal;
        uint256 lockUntil;
        uint256 pid;
        uint256 noteUntil;
        uint256 expiry;
    }

    /// A subscription by X for six seats at 10, its signers S1 and S2, and
    /// the minting that names its deal, finalized: five seats to X, one to Y2.
    function _run(uint256 noteGap) internal returns (Run memory r) {
        (r.deal, r.lk) = subscribeAs(X, 10, 6, l2(S1, S2), now_() + 1000 + 10 * WINDOW);
        LockV memory kv = lockV(book, r.lk);
        r.lockUntil = kv.until;
        assertEq(kv.amount, 60);
        assertEq(kv.payee, co.wallet());
        assertEq(kv.signers.length, 2);
        r.noteUntil = kv.until - noteGap;
        Chelek.Issue[] memory issue = new Chelek.Issue[](2);
        issue[0] = Chelek.Issue(X, address(book), 5, 0);
        issue[1] = Chelek.Issue(Y2, address(book), 1, 0);
        vm.prank(A);
        r.pid = co.propose(
            0, oneCall(address(book), noteData(r.deal, kv.signers, r.noteUntil)), address(tok), 0, issue, keccak256("m")
        );
        passAndFinalize(co, r.pid);
        assertTrue(stateOf(co, r.pid) == Chelek.State.Final);
        r.expiry = expiryOf(co, r.pid);
        assertTrue(r.expiry < r.lockUntil && r.noteUntil <= r.lockUntil);
    }

    /// The course as meant: the receipt lands at once, the minting fires and
    /// pays the subscription in the same call; X holds five seats for its 60.
    function test_k2_1_contrast_theReceiptLandsInTime() public {
        Run memory r = _run(600);
        bytes[] memory receipt = r2(k1, k2, r.deal);
        book.mint(r.pid, receipt);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(r.lk, receipt);
        assertEq(co.seatsOf(X), 5);
        assertEq(co.seatsOf(Y2), 1);
        assertEq(tok.balanceOf(co.wallet()), 60);
    }

    /// The same where the note runs to the subscription's last second: the
    /// minting's own expiry closes it first, and from there to `until` the
    /// receipt pays the wallet by `collect` and mints nothing.
    function test_k2_1_aSubscription_isPaidAndMintsNothing_pastTheProposalsExpiry_whenTheNoteRunsLonger() public {
        Run memory r = _run(0);
        assertEq(r.noteUntil, r.lockUntil);
        bytes[] memory receipt = r2(k1, k2, r.deal);
        vm.warp(r.expiry + 1);
        vm.expectRevert(Chelek.AfterExpiry.selector);
        book.mint(r.pid, receipt);
        book.collect(r.lk, receipt);
        assertEq(tok.balanceOf(co.wallet()), 60);
        assertEq(co.seatsOf(X), 0);
    }

}
