// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {FK3HookedTok, IFK3Recipient} from "./FK3.payeeGate.t.sol";

/// A stand-in at the succession book's address that answers `current` as told:
/// mode 0 the address itself, 1 the zero address, 2 the address it is told,
/// 3 twenty bytes (the address packed), 4 the address it is told with a bit above it.
contract FK5OddBook {
    mapping(address => uint256) public mode;
    mapping(address => address) public toOf;

    function set(address a, uint256 m, address t) external {
        mode[a] = m;
        toOf[a] = t;
    }

    fallback(bytes calldata data) external returns (bytes memory) {
        address a = abi.decode(data[4:], (address));
        uint256 m = mode[a];
        if (m == 1) return abi.encode(address(0));
        if (m == 2) return abi.encode(toOf[a]);
        if (m == 3) return abi.encodePacked(a);
        if (m == 4) return abi.encode(uint256(uint160(toOf[a])) | (uint256(1) << 200));
        return abi.encode(a);
    }
}

/// A recipient hook that reads the book while a payment arrives.
contract FK5Reader is IFK3Recipient {
    ChelekBook public book;
    uint256 public lockId;
    uint256 public freezeId;
    uint256 public calls;
    bool public lockLive;
    bool public freezeLive;

    function aim(ChelekBook b, uint256 l, uint256 f) external {
        book = b;
        lockId = l;
        freezeId = f;
    }

    function tokensReceived(address, address, address, uint256) external {
        if (address(book) == address(0)) return;
        calls++;
        if (lockId != 0) {
            (,,,,,,, bool live,) = book.lockOf(lockId);
            lockLive = live;
        }
        if (freezeId != 0) {
            (,,,,,, bool live) = book.freezeOf(freezeId);
            freezeLive = live;
        }
    }
}

/// FUZZ seat, round 5: tests that tell apart from the source the mutants
/// the round before took for equivalent or that this round's new mutants
/// leave standing, each pinning a rule the documents state.
contract FK5Eq is AcrossBase {
    FK3HookedTok internal tokB;

    function setUp() public {
        setUpAcross();
        tokB = new FK3HookedTok();
        address[4] memory outs = [X, Y, Z, W];
        for (uint256 i = 0; i < 4; i++) {
            tokB.mint(outs[i], 1e30);
            vm.prank(outs[i]);
            tokB.approve(address(book), type(uint256).max);
        }
    }

    // ---- _admit: the company itself ----

    /// The company never stands bound at itself: `bindWallet` takes the
    /// company's own lock, which its executing proposal holds, so a proposal
    /// that has the company call its own `bindWallet` fails whole (Reentered),
    /// and `bindingOf(company)` keeps no funding. `_admit`'s test of the
    /// company's own address therefore refuses nothing the binding test
    /// lets through (the round-4 mutant 5 is equivalent).
    function test_fk5_theCompanyCannotBindAtItself() public {
        address F = address(0xF5F5);
        uint256 pid = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.bindWallet, (F, address(0)))));
        passAndFinalize(co, pid);
        (bool ok, bytes memory err) = address(co).call(abi.encodeCall(Chelek.executeProposal, (pid)));
        assertFalse(ok, "the company bound itself");
        assertEq(err, abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSignature("Reentered()")));
        vm.prank(F);
        co.acceptFunding(address(co));
        (address funding,, bool accepted) = co.bindingOf(address(co));
        assertEq(funding, address(0));
        assertFalse(accepted);
        approveBook(co, book, A, 1);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotAdmitted.selector);
        book.freeze(keccak256("deal"), address(co), 1, l1(S1), now_() + 100);
    }

    // ---- _current: what the book at the succession address answers ----

    function _odd() internal returns (FK5OddBook o) {
        vm.etch(SUCCESSION, address(new FK5OddBook()).code);
        o = FK5OddBook(SUCCESSION);
    }

    /// An answer that is not 32 bytes: the address is its own current key.
    function test_fk5_aTwentyByteAnswer_isNoAnswer() public {
        FK5OddBook o = _odd();
        o.set(X, 3, address(0));
        vm.prank(X);
        uint256 id = book.bid(address(tok), 5, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        assertEq(id, 1);
    }

    /// A 32-byte answer of zero: the caller is not its current key.
    function test_fk5_aZeroAnswer_isNotTheCaller() public {
        FK5OddBook o = _odd();
        o.set(X, 1, address(0));
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bid(address(tok), 5, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
    }

    /// The caller's current key is read once: X answered as Y is refused, whatever Y's own answer.
    function test_fk5_theCurrentKeyIsReadOnce() public {
        FK5OddBook o = _odd();
        o.set(X, 2, Y);
        o.set(Y, 2, X);
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bid(address(tok), 5, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
    }

    // ---- the order inside a payment: what a payee reads while it is paid ----

    function _saleInB(address payee) internal returns (bytes32 deal, uint256 fid, uint256 lid, uint256 until) {
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(tokB), 7, 2, X, l1(S1), vm.getBlockTimestamp() + 1000);
        approveBook(co, book, A, 2);
        (deal, fid, lid) = sellAcrossAs(A, bidId, 2, payee);
        until = now_() + 1000;
    }

    /// The release that pays: the lock and the hold read ended inside the payment.
    function test_fk5_aPaidPayee_readsTheLockAndTheHoldEnded() public {
        FK5Reader rd = new FK5Reader();
        address P = address(0x5151);
        vm.prank(P);
        tokB.setRecipientHook(address(rd));
        (bytes32 deal, uint256 fid, uint256 lid,) = _saleInB(P);
        rd.aim(book, lid, fid);
        book.release(fid, r1(k1, deal));
        assertEq(rd.calls(), 1, "paid once");
        assertFalse(rd.lockLive(), "the lock reads standing inside its payment");
        assertFalse(rd.freezeLive(), "the hold reads standing inside its payment");
        assertEq(tokB.balanceOf(P), 14);
    }

    /// The unlock that returns: the lock reads ended inside the payment back.
    function test_fk5_aReturnedPayer_readsTheLockEnded() public {
        FK5Reader rd = new FK5Reader();
        vm.prank(X);
        tokB.setRecipientHook(address(rd));
        (, uint256 fid, uint256 lid, uint256 until) = _saleInB(OUT);
        rd.aim(book, lid, 0);
        vm.warp(until + 1);
        book.thaw(fid);
        uint256 before = tokB.balanceOf(X);
        book.unlock(lid);
        assertEq(rd.calls(), 1, "returned once");
        assertFalse(rd.lockLive(), "the lock reads standing inside its return");
        assertEq(tokB.balanceOf(X), before + 14);
    }

    /// A subscription's collect: the lock reads ended at the wallet's token hook too (the wallet
    /// names no hook; the payer's reading after the call is the check).
    function test_fk5_aCollectedSubscription_endsOnce() public {
        (bytes32 deal, uint256 lid) = subscribeAs(X, 50, l2(S1, S2), now_() + 100);
        book.collect(lid, r2(k1, k2, deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r2(k1, k2, deal));
        vm.warp(now_() + 101);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lid);
    }

    // ---- mint: a note one byte short of its own encoding is no note ----

    function _keyEndingInZero() internal returns (address s, uint256 k) {
        for (uint256 i = 0; i < 4096; i++) {
            (s, k) = makeAddrAndKey(string(abi.encodePacked("fk5 zero-ended ", vm.toString(i))));
            if (uint160(s) & 0xff == 0) return (s, k);
        }
        revert("no key found");
    }

    /// A proposal whose first call is the book's note with its last byte cut: the
    /// note's list of signers runs past the data, and no receipt fires it. The
    /// signer's address ends in a zero byte, so that a reader running four bytes
    /// past the data would read the list whole.
    function test_fk5_aNoteCutShort_firesNothing() public {
        (address s0, uint256 k0) = _keyEndingInZero();
        bytes32 deal = keccak256("fk5 short note");
        uint256 until = now_() + 40 * WINDOW;
        address[] memory list = new address[](1);
        list[0] = s0;
        bytes memory full = noteData(deal, list, until);
        bytes memory cut = new bytes(full.length - 1);
        for (uint256 i = 0; i < cut.length; i++) {
            cut[i] = full[i];
        }
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(X, address(book), 1, 0);
        bytes[] memory sigs = new bytes[](1);
        sigs[0] = sig(k0, deal);
        // the whole note, same signer, fires
        vm.prank(A);
        uint256 whole = co.propose(0, oneCall(address(book), full), address(tok), 0, issue, keccak256("whole"));
        passAndFinalize(co, whole);
        uint256 count = co.seatCount();
        book.mint(whole, sigs);
        assertEq(co.seatCount(), count + 1);
        // the note cut by its last byte fires nothing
        vm.prank(A);
        uint256 pid = co.propose(0, oneCall(address(book), cut), address(tok), 0, issue, keccak256("cut"));
        passAndFinalize(co, pid);
        (bool ok, bytes memory err) = address(book).call(abi.encodeCall(ChelekBook.mint, (pid, sigs)));
        assertFalse(ok, "a cut note fired");
        // refused by the book's own reading of the note (an ABI decoding failure, no data),
        // before the company is asked: the company's call of `note` would refuse it too
        assertEq(err.length, 0, "the cut note reached the company");
        assertEq(co.seatCount(), count + 1);
    }
}
