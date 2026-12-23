// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {GasAcrossBase} from "./Gas.across.t.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {IChelekWallet} from "../src/interfaces.sol";

/// The gate of a subscription's payment. While a finalized issue stands at
/// the company whose first call is this book's `note` of the
/// subscription's deal (read as the first word after the selector, whatever
/// follows it), the price leaves the book only in the `mint` that fires
/// that issue: `collect` and `mint` of any other proposal answer
/// `TooEarly`, and the gate answers before any receipt is read. A standing
/// issue whose first call is anything else (another deal, another address,
/// another selector, fewer than 36 bytes, the note in second place) holds
/// nothing back: `collect` and a passed proposal carrying the note pay on
/// the receipt. A sale's lock is paid by the release of its hold alone.
contract R2Gate is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
    }

    // ---- reading the company ----

    function _expiry(Chelek c, uint256 pid) internal view returns (uint256 e) {
        (,,,, e,,,,,,) = c.proposalOf(pid);
    }

    function _deadline(Chelek c, uint256 pid) internal view returns (uint256 d) {
        (,,, d,,,,,,,) = c.proposalOf(pid);
    }

    function _state(uint256 pid) internal view returns (Chelek.State st) {
        (, st,,,,,,,,,) = co.proposalOf(pid);
    }

    // ---- proposals ----

    /// An issue of one seat to A, paid by A at no price, carrying `calls`.
    function _gift(Chelek.Call[] memory calls) internal returns (uint256 pid) {
        pid = postRaw(co, calls, 0, oneIssue(A, A, 1, 0));
    }

    /// `_gift(calls)` passed by A and B and finalized: it stands.
    function _stand(Chelek.Call[] memory calls) internal returns (uint256 pid) {
        pid = _gift(calls);
        passAndFinalize(co, pid);
        assertEq(co.standing(), pid + 1);
    }

    /// A costless proposal of `calls` with no issue, posted by A.
    function _bare(Chelek.Call[] memory calls) internal returns (uint256) {
        return post(co, A, calls);
    }

    function _noteCall(bytes32 deal, address[] memory signers, uint256 until)
        internal
        view
        returns (Chelek.Call[] memory)
    {
        return oneCall(address(book), noteData(deal, signers, until));
    }

    function _noteAndSpend(bytes32 deal, address[] memory signers, uint256 until, address to, uint256 amount)
        internal
        view
        returns (Chelek.Call[] memory c)
    {
        c = new Chelek.Call[](2);
        c[0] = Chelek.Call(address(book), 0, noteData(deal, signers, until));
        c[1] = Chelek.Call(co.wallet(), 0, abi.encodeCall(IChelekWallet.pay, (address(tok), to, amount)));
    }

    /// A priced issue of one seat to W, paid by W, which W never fires.
    function _priced() internal returns (uint256) {
        return postRaw(co, noCalls(), 0, oneIssue(W, W, 1, 5 * P));
    }

    // ---- bytes ----

    function _cut(bytes memory d, uint256 n) internal pure returns (bytes memory r) {
        r = new bytes(n);
        for (uint256 i = 0; i < n; i++) {
            r[i] = d[i];
        }
    }

    function _firstWord(bytes memory d) internal pure returns (bytes32 w) {
        assembly {
            w := mload(add(d, 36))
        }
    }

    // ---- outcomes ----

    function _collectPays(uint256 lockId, bytes[] memory sigs) internal {
        uint256 amount = lockV(book, lockId).amount;
        uint256 w0 = bal(co.wallet());
        uint256 b0 = bal(address(book));
        book.collect(lockId, sigs);
        assertEq(bal(co.wallet()), w0 + amount, "the wallet has the price");
        assertEq(bal(address(book)), b0 - amount);
        assertTrue(lockV(book, lockId).paid);
    }

    function _collectTooEarly(uint256 lockId, bytes[] memory sigs) internal {
        uint256 w0 = bal(co.wallet());
        uint256 b0 = bal(address(book));
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lockId, sigs);
        assertEq(bal(co.wallet()), w0);
        assertEq(bal(address(book)), b0);
        assertTrue(lockV(book, lockId).live);
    }

    // ------------------------------------------------------------------
    // the deal's own minting stands
    // ------------------------------------------------------------------

    /// X subscribes with signer S1; its minting `m` is finalized, and beside
    /// it two passed proposals carry the same note: the note alone, and the
    /// note with a spend of the price. While `m` stands `collect` answers
    /// `TooEarly` on any receipt, `mint` of either other proposal answers
    /// `TooEarly`, and `mint(m)` pays the price and mints the seats in one call.
    function test_ownMintingStands_collectAndOtherNotesTooEarly_itsMintingPaysWithTheSeats() public {
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 3, l1(S1), until);
        uint256 m = postMint(X, 3, deal, l1(S1), until);
        uint256 alone = _bare(_noteCall(deal, l1(S1), until));
        uint256 spend = _bare(_noteAndSpend(deal, l1(S1), until, T, 3 * P));
        affirmAB(co, alone);
        affirmAB(co, spend);
        passAndFinalize(co, m);
        assertEq(co.standing(), m + 1);
        assertGe(now_(), _deadline(co, alone));
        assertGe(now_(), _deadline(co, spend));
        bytes[] memory rc = r1(k1, deal);
        _collectTooEarly(lockId, rc);
        _collectTooEarly(lockId, noSigs());
        _collectTooEarly(lockId, r1(k2, deal));
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.mint(alone, rc);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.mint(spend, rc);
        assertEq(bal(T), 0);
        assertEq(uint8(_state(alone)), uint8(Chelek.State.Pending));
        assertEq(uint8(_state(spend)), uint8(Chelek.State.Pending));
        uint256 w0 = bal(co.wallet());
        book.mint(m, rc);
        assertEq(co.seatsOf(X), 3);
        assertEq(bal(co.wallet()), w0 + 3 * P);
        assertTrue(lockV(book, lockId).paid);
        assertEq(co.standing(), 0);
        assertEq(bal(address(book)), 0);
    }

    /// At the standing minting's expiry second `collect` is still
    /// `TooEarly`; the second after, the minting stands no longer and the
    /// receipt pays, with no seat minted on this chain.
    function test_ownMintingStands_collectTooEarlyAtItsExpirySecond_paysTheSecondAfter() public {
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 m = postMint(X, 2, deal, l1(S1), until);
        passAndFinalize(co, m);
        uint256 e = _expiry(co, m);
        assertLt(e, until);
        vm.warp(e);
        assertEq(co.standing(), m + 1);
        _collectTooEarly(lockId, r1(k1, deal));
        vm.warp(e + 1);
        assertEq(co.standing(), 0);
        _collectPays(lockId, r1(k1, deal));
        assertEq(co.seatsOf(X), 0);
    }

    // ------------------------------------------------------------------
    // a standing issue that names another deal, or none
    // ------------------------------------------------------------------

    /// X (collected) and Y (paid by a passed proposal carrying its note
    /// alone) subscribe with signers beside a standing issue of `kind`: 0
    /// another subscription's minting, 1 a gift with no note, 2 a priced
    /// issue its payer does not fire. `collect` pays X's price; `mint` of
    /// Y's note pays Y's price and the proposal is executed; the issue still
    /// stands.
    function _unrelatedStands(uint8 kind) internal {
        uint256 until = now_() + 10 days;
        (bytes32 dx, uint256 lx) = subscribeAs(X, P, 2, l1(S1), until);
        (bytes32 dy, uint256 ly) = subscribeAs(Y, P, 3, l1(S2), until);
        uint256 s;
        if (kind == 0) {
            (bytes32 dz,) = subscribeAs(Z, P, 1, l1(S3), until);
            s = postMint(Z, 1, dz, l1(S3), until);
        } else if (kind == 1) {
            s = _gift(noCalls());
        } else {
            s = _priced();
        }
        uint256 n = _bare(_noteCall(dy, l1(S2), until));
        affirmAB(co, n);
        passAndFinalize(co, s);
        assertEq(co.standing(), s + 1);
        _collectPays(lx, r1(k1, dx));
        uint256 w0 = bal(co.wallet());
        book.mint(n, r1(k2, dy));
        assertEq(bal(co.wallet()), w0 + 3 * P);
        assertTrue(lockV(book, ly).paid);
        assertEq(uint8(_state(n)), uint8(Chelek.State.Executed));
        assertEq(co.seatsOf(Y), 0);
        assertEq(co.standing(), s + 1);
    }

    function test_anotherDealsMintingStands_collectAndANotePay() public {
        _unrelatedStands(0);
    }

    function test_aGiftWithNoNoteStands_collectAndANotePay() public {
        _unrelatedStands(1);
    }

    function test_aPricedIssueItsPayerDoesNotFireStands_collectAndANotePay() public {
        _unrelatedStands(2);
    }

    // ------------------------------------------------------------------
    // the standing issue's first call is not the note of the deal
    // ------------------------------------------------------------------

    /// X subscribes with signer S1; a gift stands whose calls are of shape
    /// `v`: 0 the note's own bytes sent to another address, 1 this book with
    /// another selector followed by the deal, 2 this book with the note cut
    /// to 35 bytes, 3 a call elsewhere first and the note second. The
    /// receipt pays.
    function _variantStands(uint8 v) internal {
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, l1(S1), until);
        bytes memory nd = noteData(deal, l1(S1), until);
        Chelek.Call[] memory calls;
        if (v == 0) {
            calls = oneCall(address(0xBEEF), nd);
        } else if (v == 1) {
            calls = oneCall(address(book), abi.encodeCall(ChelekBook.subscriptionOf, (deal)));
        } else if (v == 2) {
            calls = oneCall(address(book), _cut(nd, 35));
        } else {
            calls = new Chelek.Call[](2);
            calls[0] = Chelek.Call(address(0xBEEF), 0, "");
            calls[1] = Chelek.Call(address(book), 0, nd);
        }
        _stand(calls);
        _collectPays(lockId, r1(k1, deal));
    }

    function test_firstCallToAnotherAddress_holdsNothingBack() public {
        _variantStands(0);
    }

    function test_firstCallToThisBookWithAnotherSelector_holdsNothingBack() public {
        _variantStands(1);
    }

    function test_firstCallTheNoteShorterThan36Bytes_holdsNothingBack() public {
        _variantStands(2);
    }

    function test_theNoteSecond_holdsNothingBack() public {
        _variantStands(3);
    }

    // ------------------------------------------------------------------
    // the note of the deal followed by malformed data
    // ------------------------------------------------------------------

    /// The note's selector and `word`, then malformed data of shape `v`: 0
    /// nothing more, 1 cut inside the next word, 2 the list's offset
    /// written wild, 3 the list's length written enormous.
    function _malformed(uint8 v, bytes32 word, uint256 until) internal pure returns (bytes memory) {
        bytes4 sel = ChelekBook.note.selector;
        if (v == 0) return abi.encodePacked(sel, word);
        if (v == 1) return abi.encodePacked(sel, word, uint256(0x60), bytes7(0));
        if (v == 2) return abi.encodePacked(sel, word, type(uint256).max, until, uint256(1));
        return abi.encodePacked(sel, word, uint256(0x60), until, type(uint256).max);
    }

    /// Under the deal's own word the gate answers `TooEarly` and nothing
    /// else, whatever follows; under another deal's word with the same
    /// data the receipt pays.
    function test_malformedNoteOfTheDeal_TooEarly_ofAnotherDeal_pays() public {
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, l1(S1), until);
        bytes32 other = keccak256("another deal");
        for (uint8 v = 0; v < 4; v++) {
            uint256 snap = vm.snapshotState();
            _stand(oneCall(address(book), _malformed(v, deal, until)));
            _collectTooEarly(lockId, r1(k1, deal));
            vm.revertToState(snap);
            snap = vm.snapshotState();
            _stand(oneCall(address(book), _malformed(v, other, until)));
            _collectPays(lockId, r1(k1, deal));
            vm.revertToState(snap);
        }
    }

    // ------------------------------------------------------------------
    // two mintings of one deal
    // ------------------------------------------------------------------

    /// The company passes two mintings of X's deal, the second on a triple
    /// window. While the first stands, `collect` and `mint` of the second
    /// are `TooEarly`; it lapses unfired; the second is finalized and
    /// stands: `collect` and `mint` of the first are `TooEarly`, and `mint`
    /// of the second pays and mints.
    function test_twoMintingsOfOneDeal_eitherStandingHoldsTheMoney_theStandingOneFiresAndPays() public {
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, l1(S1), until);
        bytes[] memory rc = r1(k1, deal);
        uint256 m1 = postMint(X, 2, deal, l1(S1), until);
        vm.prank(A);
        uint256 m2 = co.propose(
            3 * WINDOW, _noteCall(deal, l1(S1), until), address(tok), 0, oneIssue(X, address(book), 2, 0), keccak256("2")
        );
        affirmAB(co, m2);
        passAndFinalize(co, m1);
        assertEq(co.standing(), m1 + 1);
        _collectTooEarly(lockId, rc);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.mint(m2, rc);
        vm.warp(_expiry(co, m1) + 1);
        assertEq(co.standing(), 0);
        assertGe(_deadline(co, m2), now_());
        vm.warp(_deadline(co, m2));
        co.finalize(m2);
        assertEq(co.standing(), m2 + 1);
        _collectTooEarly(lockId, rc);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.mint(m1, rc);
        uint256 w0 = bal(co.wallet());
        book.mint(m2, rc);
        assertEq(co.seatsOf(X), 2);
        assertEq(bal(co.wallet()), w0 + 2 * P);
        assertTrue(lockV(book, lockId).paid);
    }

    // ------------------------------------------------------------------
    // a subscription with no signers beside another standing issue
    // ------------------------------------------------------------------

    /// An issue S (its first call the note of X's deal where `names`, no
    /// call otherwise) is on the table X reads; X subscribes with no signers
    /// at the count and one; its minting M is posted half a window later and
    /// is the last proposal. S is finalized; from M's deadline, while S
    /// stands, `mint(M)` reverts whole: the book's `TooEarly` where S names
    /// the deal, the company's `Held` where it does not. Once S's window is
    /// over, `mint(M)` pays and mints.
    function _unsignedBeside(bool names) internal {
        uint256 t0 = now_();
        uint256 until = t0 + 10 days;
        bytes32 deal = specDeal(block.chainid, address(book), book.lockCount() + 1);
        uint256 s = names ? _gift(_noteCall(deal, noSigners(), until)) : _gift(noCalls());
        (bytes32 got, uint256 lockId) = subscribeAs(X, P, 2, noSigners(), until);
        assertEq(got, deal);
        vm.warp(t0 + WINDOW / 2);
        uint256 m = postMint(X, 2, deal, noSigners(), until);
        assertEq(co.proposalCount(), m + 1);
        assertEq(termsV(book, lockId).posted, m + 1);
        affirmAB(co, s);
        affirmAB(co, m);
        vm.warp(_deadline(co, s));
        co.finalize(s);
        vm.warp(_deadline(co, m));
        assertEq(co.standing(), s + 1);
        uint256 w0 = bal(co.wallet());
        if (names) vm.expectRevert(ChelekBook.TooEarly.selector);
        else vm.expectRevert(Chelek.Held.selector);
        book.mint(m, noSigs());
        assertTrue(lockV(book, lockId).live);
        assertEq(bal(co.wallet()), w0);
        assertEq(co.seatsOf(X), 0);
        vm.warp(_expiry(co, s) + 1);
        assertEq(co.standing(), 0);
        assertLe(now_(), _expiry(co, m));
        book.mint(m, noSigs());
        assertEq(co.seatsOf(X), 2);
        assertEq(bal(co.wallet()), w0 + 2 * P);
        assertTrue(lockV(book, lockId).paid);
    }

    function test_unsigned_anIssueNamingTheDealStands_mintTooEarly_mintsOnceItIsGone() public {
        _unsignedBeside(true);
    }

    function test_unsigned_anUnrelatedIssueStands_companyHeld_mintsOnceItIsGone() public {
        _unsignedBeside(false);
    }

    // ------------------------------------------------------------------
    // the plays of the audits
    // ------------------------------------------------------------------

    /// ADV-A2-I2. X subscribes with signer S1 for three windows. The company
    /// has a priced issue Q to W, passed on a double window and never fired.
    /// The minting on this chain is objected to; the other chain's passes.
    /// At Q's deadline the receipt is first shown on the other chain and a
    /// stranger finalizes Q in the same block: Q names no deal, so the
    /// company's `collect` pays before the subscription's `until`.
    function test_ADV_A2_I2_strangerFinalizesAnUnrelatedPricedIssue_collectPaysBeforeTheUntil() public {
        uint256 t0 = now_();
        vm.prank(A);
        uint256 q = co.propose(2 * WINDOW, noCalls(), address(tok), 0, oneIssue(W, W, 1, 5), keccak256("priced"));
        affirmAB(co, q);
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 1, l1(S1), t0 + 3 * WINDOW);
        uint256 pA = postMint(X, 1, deal, l1(S1), t0 + 2 * WINDOW);
        uint256 pB = postMintAt(co2, book2, X, 1, deal, l1(S1), t0 + 2 * WINDOW);
        vm.prank(C);
        co.object(pA);
        passAndFinalize(co2, pB);
        vm.warp(_deadline(co, q));
        book2.mint(pB, r1(k1, deal));
        assertEq(co2.seatsOf(X), 1);
        vm.prank(T);
        co.finalize(q);
        assertEq(co.standing(), q + 1);
        assertLt(now_(), lockV(book, lockId).until);
        uint256 w0 = bal(co.wallet());
        bytes[] memory rc = r1(k1, deal);
        vm.prank(T);
        book.collect(lockId, rc);
        assertEq(bal(co.wallet()), w0 + P, "the company has the price, the subscriber its seats on the other chain");
        assertTrue(lockV(book, lockId).paid);
        assertEq(co.standing(), q + 1);
    }

    /// ADV-A1-M1. X subscribes with signer S1 for 20 seats; its minting is
    /// finalized and stands. Holder C carries the public receipt to
    /// `collect` ahead of the minting and sweeps the wallet: `TooEarly`, and
    /// the sweep books nothing of the price. The minting pays and mints, and
    /// the next sweep books the price over all 40 seats, X's among them.
    function test_ADV_A1_M1_holderCollectsAheadOfTheSubscribersOwnMinting_TooEarly_sweepFindsNothing() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 20, l1(S1), until);
        uint256 pid = postMint(X, 20, deal, l1(S1), until);
        passAndFinalize(co, pid);
        bytes[] memory rc = r1(k1, deal);
        ChelekWallet w = ChelekWallet(co.wallet());
        vm.prank(C);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lockId, rc);
        vm.prank(C);
        w.sweep(address(tok));
        assertEq(co.attributed(C, address(tok)), 0, "nothing of the price swept ahead");
        book.mint(pid, rc);
        assertEq(co.seatsOf(X), 20);
        vm.prank(C);
        w.sweep(address(tok));
        assertEq(co.attributed(X, address(tok)), 10 * P, "X's 20 of 40 seats share its 20 P");
        assertEq(co.attributed(C, address(tok)), 2 * P);
    }

    // ------------------------------------------------------------------
    // the gate reads the first call's target, selector and first word
    // ------------------------------------------------------------------

    /// A gift stands whose first call is a random target (or this book)
    /// with random data (or the note's selector followed by this deal or a
    /// random word, and random bytes, cut anywhere). `collect` on the whole
    /// receipt has two outcomes only: `TooEarly` exactly where the target is
    /// this book, the data is 36 bytes or more, its selector is `note` and
    /// its first word is the deal; payment everywhere else.
    function testFuzz_gate_readsTheFirstCallsTargetSelectorAndFirstWord(
        bool toBook,
        bool noteSelector,
        bytes4 sel,
        bool sameDeal,
        bytes32 word,
        bytes memory tail,
        bool cut,
        uint256 at,
        address other,
        bool second
    ) public {
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, l1(S1), until);
        if (other == address(0) || other == address(book)) other = address(0xBEEF);
        address to = toBook ? address(book) : other;
        bytes memory d = abi.encodePacked(noteSelector ? ChelekBook.note.selector : sel, sameDeal ? deal : word, tail);
        if (cut) d = _cut(d, bound(at, 0, d.length));
        Chelek.Call[] memory calls = new Chelek.Call[](second ? 2 : 1);
        calls[0] = Chelek.Call(to, 0, d);
        if (second) calls[1] = Chelek.Call(address(book), 0, noteData(deal, l1(S1), until));
        _stand(calls);
        bool held = to == address(book) && d.length >= 36 && bytes4(d) == ChelekBook.note.selector
            && _firstWord(d) == deal;
        uint256 w0 = bal(co.wallet());
        try book.collect(lockId, r1(k1, deal)) {
            assertFalse(held, "paid under its own note");
            assertEq(bal(co.wallet()), w0 + 2 * P);
        } catch (bytes memory err) {
            assertTrue(held, "refused under another first call");
            assertEq(err, abi.encodeWithSelector(ChelekBook.TooEarly.selector), "TooEarly and nothing else");
            assertEq(bal(co.wallet()), w0);
        }
    }

    // ------------------------------------------------------------------
    // a sale's lock
    // ------------------------------------------------------------------

    /// C sells two seats into Y's bid across chains. Beside a standing issue
    /// of `kind` (0 none, 1 a gift, 2 another subscription's minting, 3 a
    /// priced issue) `collect` of the sale's lock answers `BadReceipt` on the
    /// hold's receipt and on none, and the hold's release pays the lock and
    /// moves the seats in one call.
    function _saleBeside(uint8 kind) internal {
        uint256 until = now_() + 10 days;
        uint256 bidId = bidAcrossAs(Y, P, 2, l1(S1), until);
        (bytes32 ds, uint256 f, uint256 ls) = sellAcrossAs(C, bidId, 2, until);
        if (kind == 1) {
            _stand(noCalls());
        } else if (kind == 2) {
            (bytes32 dz,) = subscribeAs(Z, P, 1, l1(S3), until);
            uint256 mz = postMint(Z, 1, dz, l1(S3), until);
            passAndFinalize(co, mz);
            assertEq(co.standing(), mz + 1);
        } else if (kind == 3) {
            uint256 q = _priced();
            passAndFinalize(co, q);
            assertEq(co.standing(), q + 1);
        }
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(ls, r1(k1, ds));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(ls, noSigs());
        uint256 o0 = bal(OUT);
        uint256 y0 = co.seatsOf(Y);
        book.release(f, r1(k1, ds));
        assertEq(bal(OUT), o0 + 2 * P);
        assertEq(co.seatsOf(Y), y0 + 2);
        assertTrue(lockV(book, ls).paid);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(ls, r1(k1, ds));
    }

    function test_saleLock_nothingStands_collectBadReceipt_releasePays() public {
        _saleBeside(0);
    }

    function test_saleLock_aGiftStands_collectBadReceipt_releasePays() public {
        _saleBeside(1);
    }

    function test_saleLock_anotherSubscriptionsMintingStands_collectBadReceipt_releasePays() public {
        _saleBeside(2);
    }

    function test_saleLock_aPricedIssueStands_collectBadReceipt_releasePays() public {
        _saleBeside(3);
    }

    /// The gate reads the deal word alone, of any lock: a finalized issue
    /// whose first call is this book's note of the sale's own deal makes
    /// `collect` of the sale's lock answer `TooEarly` instead of
    /// `BadReceipt`. Nothing is paid either way, and the hold's release pays
    /// the lock as before.
    function test_saleLock_anIssueWhoseNoteNamesTheSalesDeal_collectTooEarly_releasePays() public {
        uint256 until = now_() + 10 days;
        uint256 bidId = bidAcrossAs(Y, P, 2, l1(S1), until);
        (bytes32 ds, uint256 f, uint256 ls) = sellAcrossAs(C, bidId, 2, until);
        _stand(_noteCall(ds, l1(S1), until));
        _collectTooEarly(ls, r1(k1, ds));
        uint256 o0 = bal(OUT);
        book.release(f, r1(k1, ds));
        assertEq(bal(OUT), o0 + 2 * P);
        assertTrue(lockV(book, ls).paid);
    }
}

/// Gas of `collect` while a finalized issue that names another deal, or
/// none, stands at the company, measured as test/Gas.across.t.sol measures
/// (every account cold, the least transaction gas limit within 256), under
/// one signer and under MAX_SIGNERS, beside the same `collect` with
/// nothing standing.
contract R2GateGas is GasAcrossBase {
    function setUp() public {
        setUpGas();
    }

    function _standGift() internal {
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(C, C, 1, 0);
        uint256 g = postIssue(issue);
        affirmMajority(g);
        warpPast(co, g);
        co.finalize(g);
        require(co.standing() == g + 1, "the gift stands");
    }

    function _standAnotherMinting(uint256 until) internal {
        uint256[] memory zk = _keys(1, 99);
        vm.prank(Z);
        (bytes32 dz,) = book.subscribeAcross(address(tok), 1000, 1, Z, _addrs(zk), until);
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(Z, address(book), 1, 0);
        vm.prank(A);
        uint256 m = co.propose(
            0,
            oneCall(address(book), abi.encodeCall(ChelekBook.note, (dz, _addrs(zk), until))),
            address(tok),
            0,
            issue,
            keccak256("mint")
        );
        affirmMajority(m);
        warpPast(co, m);
        co.finalize(m);
        require(co.standing() == m + 1, "the minting stands");
    }

    /// `standing`: 0 nothing, 1 a gift with no calls, 2 another subscription's minting.
    function _collect(uint8 standing, string memory what) internal {
        uint256[2] memory ns = _counts();
        for (uint256 t = 0; t < 2; t++) {
            uint256 s0 = vm.snapshotState();
            uint256[] memory keys = _keys(ns[t], 40 + t);
            uint256 until = vm.getBlockTimestamp() + 30 days;
            vm.prank(X);
            (bytes32 deal, uint256 lid) = book.subscribeAcross(address(tok), 1000, 1, X, _addrs(keys), until);
            if (standing == 1) _standGift();
            else if (standing == 2) _standAnotherMinting(until);
            _measure(_tag(what, ns[t], "signers"), Y, address(book), abi.encodeCall(ChelekBook.collect, (lid, _sigs(keys, deal))));
            vm.revertToStateAndDelete(s0);
        }
    }

    function test_gas_collect_nothingStands() public {
        _collect(0, "collect, nothing standing");
    }

    function test_gas_collect_aGiftWithNoCallsStands() public {
        _collect(1, "collect, a gift with no calls standing");
    }

    function test_gas_collect_anotherSubscriptionsMintingStands() public {
        _collect(2, "collect, another subscription's minting standing");
    }
}
