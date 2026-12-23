// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {MockERC20} from "./MockERC20.sol";

/// A subscription that names no signers is paid by no receipt: the book
/// itself reads, in the call that pays it, that the proposal it fires is the
/// minting its subscriber asked for and nothing else, and the last the
/// company has posted, with no more posted than the subscription names.
contract R0Unsigned is R0Base {
    uint256 internal constant P = 1e18;

    bytes32 internal theDeal;
    uint256 internal lockId;
    uint256 internal until;

    function setUp() public {
        setUpR0();
        until = now_() + 3 days;
        (theDeal, lockId) = subscribeAs(X, P, 3, noSigners(), until);
    }

    struct Snap {
        uint256 wallet;
        uint256 bookBal;
        uint256 seatsX;
        uint256 count;
        bool live;
    }

    function _snap() internal view returns (Snap memory s) {
        s.wallet = bal(co.wallet());
        s.bookBal = bal(address(book));
        s.seatsX = co.seatsOf(X);
        s.count = co.seatCount();
        s.live = lockV(book, lockId).live;
    }

    function _same(Snap memory a, Snap memory b) internal pure {
        assertEq(a.wallet, b.wallet, "wallet");
        assertEq(a.bookBal, b.bookBal, "book");
        assertEq(a.seatsX, b.seatsX, "seats");
        assertEq(a.count, b.count, "count");
        assertEq(a.live, b.live, "live");
    }

    function _note() internal view returns (Chelek.Call[] memory) {
        return oneCall(address(book), noteData(theDeal, noSigners(), until));
    }

    /// Passes `pid` by A and B at its deadline, then asks the book to fire it
    /// with no receipt and expects `err`; nothing moves.
    function _refused(uint256 pid, bytes4 err) internal {
        affirmAB(co, pid);
        warpPast(co, pid);
        Snap memory s = _snap();
        vm.prank(T);
        vm.expectRevert(err);
        book.mint(pid, noSigs());
        _same(s, _snap());
    }

    // ------------------------------------------------------------------
    // the minting that settles it
    // ------------------------------------------------------------------

    function test_anyoneMints_withNoReceipt_seatsAndMoneyInOneCall() public {
        uint256 pid = postMint(X, 3, theDeal, noSigners(), until);
        affirmAB(co, pid);
        warpPast(co, pid);
        address wallet = co.wallet();
        uint256 w = bal(wallet);
        vm.expectEmit(true, true, false, true, address(book));
        emit MintFired(pid, theDeal);
        vm.expectEmit(true, true, false, true, address(book));
        emit Collected(lockId, theDeal);
        vm.prank(T);
        book.mint(pid, noSigs());
        assertEq(bal(wallet), w + 3 * P);
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatCount(), 23);
        assertTrue(lockV(book, lockId).paid);
        assertEq(bal(address(book)), 0);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lockId, noSigs());
    }

    function test_mintBeforePassage_theCompanyRefuses_andNothingMoves() public {
        uint256 pid = postMint(X, 3, theDeal, noSigners(), until);
        Snap memory s = _snap();
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        book.mint(pid, noSigs());
        _same(s, _snap());
    }

    function test_collect_answersBadReceipt_toAnyReceipt() public {
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, noSigs());
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, r1(k1, theDeal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, r2(k1, k2, theDeal));
        bytes[] memory junk = new bytes[](1);
        junk[0] = hex"00";
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, junk);
        assertTrue(lockV(book, lockId).live);
    }

    // ------------------------------------------------------------------
    // every other proposal is refused, one test each
    // ------------------------------------------------------------------

    function test_refused_aSecondCall() public {
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = _note()[0];
        calls[1] = Chelek.Call(address(tok), 0, abi.encodeWithSignature("balanceOf(address)", address(co)));
        _refused(postRaw(co, calls, 0, oneIssue(X, address(book), 3, 0)), ChelekBook.BadNote.selector);
    }

    function test_refused_aShare() public {
        _refused(postRaw(co, _note(), 1, oneIssue(X, address(book), 3, 0)), ChelekBook.BadNote.selector);
    }

    function test_refused_aSecondIssue() public {
        Chelek.Issue[] memory issue = new Chelek.Issue[](2);
        issue[0] = Chelek.Issue(X, address(book), 3, 0);
        issue[1] = Chelek.Issue(A, address(book), 1, 0);
        _refused(postRaw(co, _note(), 0, issue), ChelekBook.BadNote.selector);
    }

    function test_refused_noIssue() public {
        vm.prank(A);
        uint256 pid = co.propose(0, _note(), address(0), 0, noIssue(), keccak256("no issue"));
        _refused(pid, ChelekBook.BadNote.selector);
    }

    function test_refused_anotherHolder() public {
        _refused(postRaw(co, _note(), 0, oneIssue(Y, address(book), 3, 0)), ChelekBook.BadNote.selector);
    }

    function test_refused_anotherPayer() public {
        _refused(postRaw(co, _note(), 0, oneIssue(X, X, 3, 0)), ChelekBook.BadNote.selector);
    }

    function test_refused_anotherBookAsPayer() public {
        _refused(postRaw(co, _note(), 0, oneIssue(X, address(book2), 3, 0)), ChelekBook.BadNote.selector);
    }

    function test_refused_fewerSeats() public {
        _refused(postRaw(co, _note(), 0, oneIssue(X, address(book), 2, 0)), ChelekBook.BadNote.selector);
    }

    function test_refused_moreSeats() public {
        _refused(postRaw(co, _note(), 0, oneIssue(X, address(book), 4, 0)), ChelekBook.BadNote.selector);
    }

    function test_refused_aPrice() public {
        _refused(postRaw(co, _note(), 0, oneIssue(X, address(book), 3, 1)), ChelekBook.BadNote.selector);
    }

    function test_refused_aGiftExecutedAheadOfTheMinting() public {
        growBy(co, A);
        _refused(postMint(X, 3, theDeal, noSigners(), until), ChelekBook.BadNote.selector);
    }

    function test_refused_aProposalPostedAheadOfTheMinting_neverExecuted() public {
        post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", address(co))));
        _refused(postMint(X, 3, theDeal, noSigners(), until), ChelekBook.BadNote.selector);
    }

    function test_refused_aProposalPostedAfterTheMinting() public {
        uint256 pid = postMint(X, 3, theDeal, noSigners(), until);
        post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", address(co))));
        _refused(pid, ChelekBook.BadNote.selector);
    }

    function test_refused_aCopyRecorded() public {
        recordOther(co);
        _refused(postMint(X, 3, theDeal, noSigners(), until), ChelekBook.NotAlone.selector);
    }

    function test_refused_aDealWithNoSubscriptionHere() public {
        (bytes32 deal2,) = subscribeAt(book2, X, P, 3, noSigners(), until);
        _refused(postMint(X, 3, deal2, noSigners(), until), ChelekBook.BadNote.selector);
        _refused(postMint(X, 3, keccak256("no theDeal"), noSigners(), until), ChelekBook.BadNote.selector);
    }

    function test_refused_theCompanysOwnSignersInTheNote() public {
        uint256 pid = postMint(X, 3, theDeal, l1(S2), until);
        affirmAB(co, pid);
        warpPast(co, pid);
        Snap memory s = _snap();
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, r1(k2, theDeal));
        _same(s, _snap());
    }

    function test_refused_aNoteFirstCallElsewhere() public {
        Chelek.Call[] memory calls = oneCall(address(book2), noteData(theDeal, noSigners(), until));
        _refused(postRaw(co, calls, 0, oneIssue(X, address(book), 3, 0)), ChelekBook.BadNote.selector);
        Chelek.Call[] memory other = oneCall(address(book), abi.encodeCall(ChelekBook.unlock, (lockId)));
        _refused(postRaw(co, other, 0, oneIssue(X, address(book), 3, 0)), ChelekBook.BadNote.selector);
    }

    // ------------------------------------------------------------------
    // a subscription with signers, a note with none
    // ------------------------------------------------------------------

    /// A subscription with signers names no proposal count (zero), and a
    /// note with no signers is held to the count: such a minting fires it
    /// on no receipt at all, its subscriber's included.
    function test_signedSubscription_unsignedNote_refusedBadNote_evenOnTheSubscribersReceipt() public {
        (bytes32 d2, uint256 l2_) = subscribeAs(Y, P, 2, l1(S1), until);
        assertEq(termsV(book, l2_).posted, 0);
        uint256 pid = postMint(Y, 2, d2, noSigners(), until);
        affirmAB(co, pid);
        warpPast(co, pid);
        uint256 w = bal(co.wallet());
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, noSigs());
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, r1(k2, d2));
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, r1(k1, d2));
        assertEq(bal(co.wallet()), w);
        assertEq(co.seatsOf(Y), 0);
        assertTrue(lockV(book, l2_).live);
        // the note naming the subscriber's signer mints and pays
        uint256 pid2 = postMint(Y, 2, d2, l1(S1), until);
        affirmAB(co, pid2);
        warpPast(co, pid2);
        book.mint(pid2, r1(k1, d2));
        assertEq(bal(co.wallet()), w + 2 * P);
        assertEq(co.seatsOf(Y), 2);
        assertTrue(lockV(book, l2_).paid);
    }

    // ------------------------------------------------------------------
    // fuzz: any one-issue shape the company may pass
    // ------------------------------------------------------------------

    /// The company passes a proposal built from the note of X's subscription
    /// with up to two of eight changes made to it: the book pays exactly
    /// when it mints exactly X's three seats in the same call (no change),
    /// and otherwise nothing moves.
    function testFuzz_anyShape_paysIffItMintsTheSubscribersSeats(uint8 m1, uint8 m2, uint8 v) public {
        uint256 a = m1 % 9;
        uint256 b = v % 2 == 0 ? m2 % 9 : 0;
        bool[9] memory on;
        on[a] = true;
        on[b] = true;
        address holder = on[1] ? (v % 3 == 0 ? T : Y) : X;
        address payer = on[2] ? (v % 3 == 0 ? X : (v % 3 == 1 ? address(book2) : A)) : address(book);
        uint256 n = on[3] ? (v % 2 == 0 ? 2 : 4 + v % 3) : 3;
        uint256 amt = on[4] ? 1 + uint256(v) : 0;
        bytes32 d = on[8] ? keccak256(abi.encode(v)) : theDeal;
        Chelek.Call[] memory calls = new Chelek.Call[](on[6] ? 2 : 1);
        calls[0] = Chelek.Call(address(book), 0, noteData(d, noSigners(), until));
        if (on[6]) calls[1] = Chelek.Call(address(tok), 0, abi.encodeWithSignature("balanceOf(address)", address(co)));
        Chelek.Issue[] memory issue = new Chelek.Issue[](on[5] ? 2 : 1);
        issue[0] = Chelek.Issue(holder, payer, n, amt);
        if (on[5]) issue[1] = Chelek.Issue(holder == B ? C : B, address(book), 1, 0);
        uint256 sh = on[7] ? 1 + uint256(v % 3) : 0;
        vm.prank(A);
        uint256 pid = co.propose(0, calls, address(tok), sh, issue, keccak256("fuzz"));
        affirmAB(co, pid);
        warpPast(co, pid);
        Snap memory s = _snap();
        vm.prank(T);
        (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.mint, (pid, noSigs())));
        Snap memory e = _snap();
        if (a == 0 && b == 0) {
            assertTrue(ok, "the canonical minting fires");
            assertEq(e.wallet, s.wallet + 3 * P);
            assertEq(e.seatsX, s.seatsX + 3);
            assertEq(e.count, s.count + 3);
        } else {
            assertFalse(ok, "any other shape is refused");
            _same(s, e);
        }
    }
}

/// The company's every move against unsigned subscriptions, at random: it
/// posts and passes proposals of every shape, posts proposals it never
/// executes, gives seats, records and strikes copies, and fires through the
/// book with any receipt; others subscribe, collect, unlock and let time
/// pass. The ghost watches each call.
contract R0UnsignedHandler is Test {
    uint256 internal constant P = 1e15;
    address internal constant COPIES = 0x7a6d7d7404ff3b9A0B87A152abd1fA9567DeB000;

    Chelek internal co;
    ChelekBook internal book;
    ChelekBook internal book2;
    MockERC20 internal tok;
    address[] internal subs;
    uint256 internal kCo; // the company's own key
    address internal sCo;

    uint256[] public lockIds;
    mapping(uint256 => bool) public paidSeen;

    uint256 public violations;
    string public lastViolation;
    uint256 public canonicalMints;
    uint256 public refusedMints;
    uint256 public earlyReturns;
    uint256 public countMoves;
    uint256 public bareProposals;
    uint256 public copyRecords;
    uint256 public lateReturns;

    constructor(Chelek co_, ChelekBook book_, ChelekBook book2_, MockERC20 tok_, address[] memory subs_) {
        co = co_;
        book = book_;
        book2 = book2_;
        tok = tok_;
        subs = subs_;
        (sCo, kCo) = makeAddrAndKey("the company's key");
    }

    function lockCount() external view returns (uint256) {
        return lockIds.length;
    }

    function _now() internal view returns (uint256) {
        return vm.getBlockTimestamp();
    }

    function _flag(string memory why) internal {
        violations++;
        lastViolation = why;
    }

    // ---- subscribers ----

    /// The count read and one, its minting; one subscription in four
    /// stands past one or two proposals more.
    function subscribe(uint256 who, uint256 price, uint256 seats, uint256 life) external {
        address s = subs[who % subs.length];
        uint256 posted = co.proposalCount() + 1 + ((who >> 100) % 4 == 3 ? 1 + (who >> 102) % 2 : 0);
        price = bound(price, 1, 1000) * P;
        seats = bound(seats, 1, 4);
        life = bound(life, 2 hours, 4 days);
        vm.prank(s);
        (, uint256 id) = book.subscribe(address(tok), price, seats, s, _now() + life, posted);
        lockIds.push(id);
    }

    function collect(uint256 which, uint256 how) external {
        if (lockIds.length == 0) return;
        uint256 id = lockIds[which % lockIds.length];
        (,,,, bytes32 d,,,,) = book.lockOf(id);
        bytes[] memory sigs = how % 2 == 0 ? new bytes[](0) : _sigs(kCo, d);
        (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.collect, (id, sigs)));
        if (ok) _flag("collect paid an unsigned subscription");
    }

    function unlock(uint256 which) external {
        if (lockIds.length == 0) return;
        uint256 id = lockIds[which % lockIds.length];
        (address payer,, uint256 amount,,,, uint256 u, bool live,) = book.lockOf(id);
        (,,, uint256 posted) = book.termsOf(id);
        bool past = co.proposalCount() > posted;
        uint256 before = tok.balanceOf(payer);
        (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.unlock, (id)));
        if (!ok) {
            if (live && (_now() > u || past)) _flag("a lock that may end did not");
            return;
        }
        if (!live) _flag("unlocked twice");
        if (_now() <= u && !past) _flag("returned before until with no proposal past its count");
        if (tok.balanceOf(payer) != before + amount) _flag("return went elsewhere");
        if (_now() <= u) earlyReturns++;
        else lateReturns++;
    }

    // ---- the company ----

    /// Posts a proposal of shape `shape` against subscription `which` (the
    /// latest one time in two), passes it by every holder at once, and fires
    /// it through the book.
    function propose(uint256 which, uint256 shape, uint256 how) external {
        if (lockIds.length == 0) return;
        uint256 id = which % 2 == 0 ? lockIds[lockIds.length - 1] : lockIds[(which >> 1) % lockIds.length];
        (,,,, bytes32 d,, uint256 u,,) = book.lockOf(id);
        (uint256 seats, address buyer,,) = book.termsOf(id);
        shape = shape % 14;
        address[] memory none = new address[](0);
        address[] memory coSigners = new address[](1);
        coSigners[0] = sCo;
        bytes memory note = abi.encodeCall(ChelekBook.note, (shape == 11 ? keccak256(abi.encode(how)) : d, shape == 12 ? coSigners : none, u));
        Chelek.Call[] memory calls = new Chelek.Call[](shape == 1 ? 2 : 1);
        calls[0] = Chelek.Call(shape == 13 ? address(book2) : address(book), 0, note);
        if (shape == 1) calls[1] = Chelek.Call(address(tok), 0, abi.encodeWithSignature("balanceOf(address)", address(co)));
        Chelek.Issue[] memory issue = new Chelek.Issue[](shape == 3 ? 2 : (shape == 4 ? 0 : 1));
        if (issue.length != 0) {
            issue[0] = Chelek.Issue(
                shape == 5 ? subs[(how + 1) % subs.length] == buyer ? subs[(how + 2) % subs.length] : subs[(how + 1) % subs.length] : buyer,
                shape == 6 ? buyer : address(book),
                shape == 7 ? seats + 1 : (shape == 8 ? seats + 2 : seats),
                shape == 9 ? 1 : 0
            );
        }
        if (shape == 3) issue[1] = Chelek.Issue(address(0xA11CE) == buyer ? address(0xB0B) : address(0xA11CE), address(book), 1, 0);
        address[] memory hs = co.holders();
        vm.prank(hs[0]);
        uint256 pid;
        try co.propose(0, calls, shape == 4 ? address(0) : address(tok), shape == 2 ? 1 : 0, issue, bytes32(how)) returns (uint256 p_) {
            pid = p_;
        } catch {
            return;
        }
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            co.affirm(pid);
        }
        _fire(pid, shape == 12 ? _sigs(kCo, d) : new bytes[](0), shape == 0);
    }

    function _fire(uint256 pid, bytes[] memory sigs, bool canonical) internal {
        uint256 n = lockIds.length;
        bool[] memory liveBefore = new bool[](n);
        uint256[] memory seatsBefore = new uint256[](subs.length);
        for (uint256 i = 0; i < n; i++) {
            (,,,,,,, liveBefore[i],) = book.lockOf(lockIds[i]);
        }
        for (uint256 i = 0; i < subs.length; i++) {
            seatsBefore[i] = co.seatsOf(subs[i]);
        }
        address wallet = co.wallet();
        uint256 w = tok.balanceOf(wallet);
        uint256 count = co.seatCount();
        uint256 pc = co.proposalCount();
        (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.mint, (pid, sigs)));
        uint256 paidNow;
        uint256 paidLock;
        for (uint256 i = 0; i < n; i++) {
            (,,,,,,, bool live, bool paid) = book.lockOf(lockIds[i]);
            if (liveBefore[i] && !live) {
                if (!paid) _flag("a mint ended a lock unpaid");
                paidNow++;
                paidLock = lockIds[i];
            }
        }
        uint256 dw = tok.balanceOf(wallet) - w;
        if (!ok) {
            if (paidNow != 0 || dw != 0) _flag("a refused mint moved money");
            refusedMints++;
            return;
        }
        if (paidNow > 1) _flag("one mint paid two subscriptions");
        if (paidNow == 0) {
            if (dw != 0) _flag("money to the wallet with no lock paid");
            return;
        }
        (,, uint256 amount,,,,,,) = book.lockOf(paidLock);
        (uint256 seats, address buyer,, uint256 posted) = book.termsOf(paidLock);
        if (pc != pid + 1) _flag("minted by a proposal not the last posted");
        if (pc > posted) _flag("minted with more proposals posted than the subscription names");
        if (dw != amount) _flag("the wallet got another sum than the lock's");
        if (co.seatCount() != count + seats) _flag("the seat count moved by another number");
        for (uint256 i = 0; i < subs.length; i++) {
            uint256 got = co.seatsOf(subs[i]) - seatsBefore[i];
            if (subs[i] == buyer) {
                if (got != seats) _flag("the subscriber got another number of seats");
            } else if (got != 0) {
                _flag("seats to someone else");
            }
        }
        paidSeen[paidLock] = true;
        if (canonical) canonicalMints++;
    }

    /// A proposal posted and never executed: it moves nothing but the count of proposals.
    function postBare(uint256 how) external {
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(address(tok), 0, abi.encodeWithSignature("balanceOf(address)", address(co)));
        address[] memory hs = co.holders();
        vm.prank(hs[0]);
        co.propose(0, calls, address(0), 0, new Chelek.Issue[](0), bytes32(how));
        bareProposals++;
    }

    /// A gift of one seat, posted and executed at once.
    function moveCount(uint256 to) external {
        address[] memory hs = co.holders();
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        address h = hs[to % hs.length];
        issue[0] = Chelek.Issue(h, h, 1, 0);
        vm.prank(hs[0]);
        uint256 id = co.propose(0, new Chelek.Call[](0), address(tok), 0, issue, keccak256("gift"));
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            co.affirm(id);
        }
        co.executeProposal(id);
        countMoves++;
    }

    function copy(bool strike) external {
        bytes memory data = strike
            ? abi.encodeCall(ChelekCopies.strike, (uint256(10)))
            : abi.encodeCall(ChelekCopies.record, (uint256(10), address(0xC0B1)));
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(COPIES, 0, data);
        address[] memory hs = co.holders();
        vm.prank(hs[0]);
        uint256 id = co.propose(0, calls, address(0), 0, new Chelek.Issue[](0), keccak256("copy"));
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            co.affirm(id);
        }
        try co.executeProposal(id) {
            if (!strike) copyRecords++;
        } catch {}
    }

    function warp(uint256 dt) external {
        vm.warp(_now() + bound(dt, 1, 1 days));
    }

    /// Past every lock's last second, every live lock is unlocked.
    function drain() external {
        uint256 u;
        for (uint256 i = 0; i < lockIds.length; i++) {
            (,,,,,, uint256 lu,,) = book.lockOf(lockIds[i]);
            if (lu > u) u = lu;
        }
        if (u >= _now()) vm.warp(u + 1);
        for (uint256 i = 0; i < lockIds.length; i++) {
            this.unlock(i);
        }
    }

    // ---- receipts ----

    function _sigs(uint256 pk, bytes32 d) internal pure returns (bytes[] memory s) {
        bytes32 domain = keccak256(
            abi.encode(keccak256("EIP712Domain(string name,string version)"), keccak256("chelek.book"), keccak256("1"))
        );
        bytes32 digest =
            keccak256(abi.encodePacked(bytes2(0x1901), domain, keccak256(abi.encode(keccak256("Receipt(bytes32 deal)"), d))));
        (uint8 v, bytes32 r, bytes32 ss) = vm.sign(pk, digest);
        uint256 order = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
        if (uint256(ss) > order / 2) {
            ss = bytes32(order - uint256(ss));
            v = v == 27 ? 28 : 27;
        }
        s = new bytes[](1);
        s[0] = abi.encodePacked(r, ss, v);
    }
}

/// The unsigned subscription's invariant under the handler: its money leaves
/// the book for the wallet if and only if, in the same call, the company
/// mints its subscriber exactly its seats.
contract R0UnsignedInvariant is R0Base {
    R0UnsignedHandler internal h;

    function setUp() public {
        setUpR0();
        address[] memory subs = new address[](3);
        subs[0] = X;
        subs[1] = Y;
        subs[2] = Z;
        h = new R0UnsignedHandler(co, book, book2, tok, subs);
        targetContract(address(h));
    }

    function invariant_noViolation() public view {
        assertEq(h.violations(), 0, h.lastViolation());
    }

    function invariant_bookHoldsEveryLiveLock() public view {
        uint256 sum;
        for (uint256 i = 1; i <= book.lockCount(); i++) {
            LockV memory k = lockV(book, i);
            if (k.live) sum += k.amount;
        }
        assertEq(bal(address(book)), sum);
        assertEq(co.seatsOf(address(book)), 0);
    }

    /// A fixed walk through the handler that must reach every outcome.
    function test_fixedWalk_reachesEveryOutcome() public {
        uint256 steps = vm.envOr("R0_UNSIGNED_STEPS", uint256(160));
        uint256 seed = 0x5eed;
        for (uint256 i = 0; i < steps; i++) {
            seed = uint256(keccak256(abi.encode(seed, i)));
            uint256 op = seed % 16;
            uint256 a = seed >> 8;
            uint256 b = seed >> 72;
            if (op < 4) h.subscribe(a, b, b >> 3, a >> 5);
            else if (op == 4 || op == 5) h.propose(a & ~uint256(1), 0, b >> 7); // the canonical minting of the latest
            else if (op < 9) h.propose(a, b, b >> 7);
            else if (op == 9) h.collect(a, b);
            else if (op < 12) h.unlock(a);
            else if (op == 12 && a % 2 == 0) h.moveCount(a);
            else if (op == 12) h.postBare(a);
            else if (op == 13) h.copy(b % 4 != 0); // a strike three times in four: a record stops every unsigned minting
            else h.warp(op == 14 ? a % 2 hours : a);
            assertEq(h.violations(), 0, h.lastViolation());
        }
        h.drain();
        invariant_bookHoldsEveryLiveLock();
        assertEq(bal(address(book)), 0, "drained");
        assertGt(h.canonicalMints(), 0, "a canonical minting paid");
        assertGt(h.refusedMints(), 0, "a minting was refused");
        assertGt(h.earlyReturns(), 0, "a return before until after a proposal past the count");
        assertGt(h.lateReturns(), 0, "a return after until");
        assertGt(h.countMoves(), 0, "a gift executed");
        assertGt(h.bareProposals(), 0, "a proposal posted and never executed");
        assertGt(h.copyRecords(), 0, "a copy was recorded");
    }
}
