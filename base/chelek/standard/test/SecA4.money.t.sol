// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VmSafe} from "forge-std/Vm.sol";
import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// A plain token that, once a hook is set, calls it after every move: the
/// hook runs inside the book's `_pull` or `_send`, between the transfer and
/// the book's balance check.
contract HookToken is MockERC20 {
    address public hook;

    function setHook(address h) external {
        hook = h;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        _move(msg.sender, to, value);
        if (hook != address(0)) SecA4Hooked(hook).onMove(msg.sender, to, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - value;
        _move(from, to, value);
        if (hook != address(0)) SecA4Hooked(hook).onMove(from, to, value);
        return true;
    }
}

interface SecA4Hooked {
    function onMove(address from, address to, uint256 value) external;
}

/// SEC, audit round four of the book without bidding: the money, call site
/// by call site, read from inside the token's own transfer.
///
/// For each of the eight places the book moves a token (`_pull` in `bid` and
/// `subscribe`; `_send` in `sell`, `withdraw`, `release`, `collect`,
/// `unlock` and `mint`) the hook reads the book's record as it stands while
/// the token runs, and tries every write entry of the book. Every record
/// already reads its end state (the book writes before it calls), and every
/// write entry answers `Reentered`. Where the call goes on after the token
/// (the release of the seats in `release`, the company's execution in
/// `mint`), the hook reads the state that the rest of the call is about to
/// act on and shows it is the state the book checked.
contract SecA4Money is R0Base, SecA4Hooked {
    uint256 internal constant P = 1e18;
    HookToken internal htok;

    // what the hook saw
    uint8 internal mode; // 0 off
    uint256 internal target;
    uint256 internal reentered; // count of write entries that answered Reentered
    uint256 internal tried;
    bool internal sawEnd;
    uint256 internal seatsAtBidder;
    uint256 internal heldAtSend;
    uint8 internal stateAtSend;

    address[] internal lastSigners;

    function setUp() public {
        setUpR0();
        htok = new HookToken();
        address[4] memory outs = [X, Y, Z, W];
        for (uint256 i = 0; i < outs.length; i++) {
            htok.mint(outs[i], 1e30);
            vm.prank(outs[i]);
            htok.approve(address(book), type(uint256).max);
        }
        htok.setHook(address(this));
    }

    // ---- the hook ----

    function onMove(address, address, uint256) external {
        if (mode == 0) return;
        _tryEveryWrite();
        if (mode == 1) {
            // bid: the whole record stands before the pull
            (address bidder,,, uint256 price, uint256 seats, uint256 until,) = book.bidOf(target);
            sawEnd = bidder == X && price == P && seats == 3 && until != 0;
        } else if (mode == 2) {
            // subscribe: the lock and the deal's index stand before the pull
            (,,,, bytes32 deal,,, bool live, bool paid) = book.lockOf(target);
            sawEnd = live && !paid && book.subscriptionOf(deal) == target;
        } else if (mode == 3) {
            // sell: the bid is gone and the seats are the bidder's before the proceeds leave
            (address bidder,,,,,,) = book.bidOf(target);
            sawEnd = bidder == address(0);
            seatsAtBidder = co.seatsOf(X);
        } else if (mode == 4) {
            // withdraw: the bid is gone before its money leaves
            (address bidder,,,,,,) = book.bidOf(target);
            sawEnd = bidder == address(0);
        } else if (mode == 5) {
            // release: hold ended and lock paid before the price leaves; the seats still on hold
            (,,,,,, bool flive) = book.freezeOf(target);
            (,,,,,,, bool live, bool paid) = book.lockOf(target);
            sawEnd = !flive && !live && paid;
            (heldAtSend,) = co.heldSeats(A, address(book));
        } else if (mode == 6) {
            // collect: the lock is paid before its money leaves
            (,,,,,,, bool live, bool paid) = book.lockOf(target);
            sawEnd = !live && paid;
        } else if (mode == 7) {
            // unlock: the lock is ended unpaid before its money leaves
            (,,,,,,, bool live, bool paid) = book.lockOf(target);
            sawEnd = !live && !paid;
        } else if (mode == 8) {
            // mint: the lock is paid; the proposal not yet executed
            (,,,,,,, bool live, bool paid) = book.lockOf(target);
            sawEnd = !live && paid;
            (, Chelek.State st,,,,,,,,,) = co.proposalOf(target2);
            stateAtSend = uint8(st);
        }
    }

    uint256 internal target2;

    function _expectReentered(bytes memory data) internal {
        tried += 1;
        (bool ok, bytes memory ret) = address(book).call(data);
        if (!ok && ret.length == 4 && bytes4(ret) == ChelekBook.Reentered.selector) reentered += 1;
    }

    /// Every write entry of the book, from inside the token: thirteen behind
    /// the book's lock, and `open`, whose lock comes before its own checks.
    function _tryEveryWrite() internal {
        address[] memory s = new address[](1);
        s[0] = address(this);
        bytes[] memory none = new bytes[](0);
        uint256[] memory ids = new uint256[](1);
        ids[0] = 1;
        _expectReentered(abi.encodeCall(ChelekBook.bid, (address(htok), 1, 1, address(this), type(uint64).max, 99)));
        _expectReentered(abi.encodeCall(ChelekBook.bidAcross, (address(htok), 1, 1, address(this), s, type(uint64).max)));
        _expectReentered(abi.encodeCall(ChelekBook.sell, (address(htok), 1, 0, new address[](0), ids, address(this))));
        _expectReentered(abi.encodeCall(ChelekBook.withdraw, (1)));
        _expectReentered(abi.encodeCall(ChelekBook.freeze, (bytes32(0), X, 1, s, type(uint64).max)));
        _expectReentered(abi.encodeCall(ChelekBook.release, (1, none)));
        _expectReentered(abi.encodeCall(ChelekBook.thaw, (1)));
        _expectReentered(abi.encodeCall(ChelekBook.sellAcross, (1, 1, address(this), type(uint64).max)));
        _expectReentered(abi.encodeCall(ChelekBook.subscribe, (address(htok), 1, 1, address(this), type(uint64).max, 99)));
        _expectReentered(
            abi.encodeCall(ChelekBook.subscribeAcross, (address(htok), 1, 1, address(this), s, type(uint64).max))
        );
        _expectReentered(abi.encodeCall(ChelekBook.collect, (1, none)));
        _expectReentered(abi.encodeCall(ChelekBook.unlock, (1)));
        _expectReentered(abi.encodeCall(ChelekBook.mint, (0, none)));
        _expectReentered(abi.encodeCall(ChelekBook.open, (address(co))));
    }

    function _arm(uint8 m, uint256 t) internal {
        mode = m;
        target = t;
        reentered = 0;
        tried = 0;
        sawEnd = false;
    }

    function _done() internal {
        assertTrue(sawEnd, "the record read its end state inside the token");
        assertEq(tried, 14, "every write entry tried");
        assertEq(reentered, 14, "every write entry answered Reentered");
        mode = 0;
    }

    // ---- the eight call sites ----

    function test_pull_bid_recordStandsBeforeThePull_everyWriteReentered() public {
        uint256 posted = co.proposalCount();
        _arm(1, book.bidCount() + 1);
        vm.prank(X);
        book.bid(address(htok), P, 3, X, now_() + 1 days, posted);
        _done();
    }

    function test_pull_subscribe_lockAndIndexStandBeforeThePull_everyWriteReentered() public {
        uint256 posted = co.proposalCount() + 1;
        _arm(2, book.lockCount() + 1);
        vm.prank(X);
        book.subscribe(address(htok), P, 2, X, now_() + 1 days, posted);
        _done();
    }

    function test_send_sell_bidGoneAndSeatsMovedBeforeTheProceeds_everyWriteReentered() public {
        uint256 posted = co.proposalCount();
        vm.prank(X);
        uint256 id = book.bid(address(htok), P, 3, X, now_() + 1 days, posted);
        _arm(3, id);
        vm.prank(A);
        book.sell(address(htok), 3, 0, nobody(), one(id), OUT);
        _done();
        assertEq(seatsAtBidder, 3, "the seats were the bidder's before the proceeds left");
    }

    function test_send_withdraw_bidGoneBeforeItsMoney_everyWriteReentered() public {
        uint256 posted = co.proposalCount();
        vm.prank(X);
        uint256 id = book.bid(address(htok), P, 3, X, now_() + 1 days, posted);
        vm.warp(now_() + 1 days + 1);
        _arm(4, id);
        book.withdraw(id);
        _done();
    }

    function test_send_release_holdEndedAndLockPaidBeforeThePrice_everyWriteReentered() public {
        vm.prank(X);
        uint256 id = book.bidAcross(address(htok), P, 5, X, l1(S1), now_() + 2 days);
        vm.prank(A);
        (bytes32 deal, uint256 fid, uint256 lid) = book.sellAcross(id, 3, OUT, now_() + 1 days);
        assertEq(fid, lid, "one hold and one lock in a fresh book: the same number");
        _arm(5, fid);
        book.release(fid, r1(k1, deal));
        _done();
        // the rest of the call releases the seats it checked: still on hold while the token ran
        assertEq(heldAtSend, 3, "the seats were on hold while the price moved");
        (uint256 h,) = co.heldSeats(A, address(book));
        assertEq(h, 0);
        assertEq(co.seatsOf(X), 3);
    }

    function test_send_collect_lockPaidBeforeItsMoney_everyWriteReentered() public {
        vm.prank(X);
        (bytes32 deal, uint256 lid) = book.subscribeAcross(address(htok), P, 2, X, l1(S1), now_() + 1 days);
        _arm(6, lid);
        book.collect(lid, r1(k1, deal));
        _done();
    }

    function test_send_unlock_lockEndedBeforeItsMoney_everyWriteReentered() public {
        vm.prank(X);
        (, uint256 lid) = book.subscribeAcross(address(htok), P, 2, X, l1(S1), now_() + 1 days);
        vm.warp(now_() + 1 days + 1);
        _arm(7, lid);
        book.unlock(lid);
        _done();
    }

    /// The minting as the book checked it is the minting the company then
    /// executes: inside the token the proposal is still final and unexecuted,
    /// and the company's execution, the next and last step, mints the seats.
    function test_send_mint_lockPaidBeforeItsMoney_proposalUnexecuted_everyWriteReentered() public {
        uint256 until = now_() + 10 days;
        uint256 posted = co.proposalCount() + 1;
        vm.prank(X);
        (bytes32 deal, uint256 lid) = book.subscribe(address(htok), P, 2, X, until, posted);
        uint256 pid = postRaw(
            co, oneCall(address(book), noteData(deal, noSigners(), until)), 0, oneIssue(X, address(book), 2, 0)
        );
        passAndFinalize(co, pid);
        target2 = pid;
        _arm(8, lid);
        book.mint(pid, noSigs());
        _done();
        assertEq(stateAtSend, uint8(Chelek.State.Final), "the proposal stood final while the price moved");
        assertEq(co.seatsOf(X), 2, "the execution after the payment minted the seats");
        assertEq(htok.balanceOf(co.wallet()), 2 * P);
    }
}

/// SEC, round four: the order of the book's outside calls in one entry,
/// read off the EVM's own record of the call. Every read of the company,
/// the copies book and the precompile is a STATICCALL, all of them come
/// before the one token transfer, and the company's execution comes last:
/// no code but the token's runs between the first read and the payment, so
/// the company cannot change between the reads the book makes.
contract SecA4Order is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
    }

    struct Seen {
        VmSafe.AccountAccessKind kind;
        address account;
        bytes4 sel;
    }

    /// The calls the book's proxy makes (as the accessor), in order, leaving
    /// out the delegatecall into its own logic.
    function _calls(VmSafe.AccountAccess[] memory acc) internal view returns (Seen[] memory out) {
        uint256 n;
        for (uint256 i = 0; i < acc.length; i++) {
            if (_mine(acc[i])) n++;
        }
        out = new Seen[](n);
        n = 0;
        for (uint256 i = 0; i < acc.length; i++) {
            if (!_mine(acc[i])) continue;
            bytes memory d = acc[i].data;
            bytes4 s;
            if (d.length >= 4) s = bytes4(d);
            out[n++] = Seen(acc[i].kind, acc[i].account, s);
        }
    }

    function _mine(VmSafe.AccountAccess memory a) internal view returns (bool) {
        // a delegatecall keeps its frame's sender as the accessor: the book's
        // own step into its logic, and each proxy's step into its logic, are
        // left out; what remains are the calls the book's frame makes
        if (a.accessor != address(book)) return false;
        return a.kind == VmSafe.AccountAccessKind.Call || a.kind == VmSafe.AccountAccessKind.StaticCall
            || a.kind == VmSafe.AccountAccessKind.CallCode || a.kind == VmSafe.AccountAccessKind.Create;
    }

    /// Every call before the token's transfer is static; the transfer is the
    /// one call that may run outside code; after it, only the balance read
    /// and, where `last` is set, that call to the company.
    function _check(Seen[] memory s, bytes4 last) internal view {
        uint256 t = type(uint256).max;
        for (uint256 i = 0; i < s.length; i++) {
            if (s[i].kind != VmSafe.AccountAccessKind.StaticCall) {
                t = i;
                break;
            }
        }
        assertTrue(t != type(uint256).max, "a transfer was made");
        assertEq(s[t].account, address(tok), "the first non-static call is the token");
        assertEq(s[t].sel, bytes4(keccak256("transfer(address,uint256)")), "and it is the transfer");
        assertEq(uint8(s[t + 1].kind), uint8(VmSafe.AccountAccessKind.StaticCall), "then the balance read");
        assertEq(s[t + 1].sel, bytes4(keccak256("balanceOf(address)")));
        if (last == bytes4(0)) {
            assertEq(s.length, t + 2, "nothing after the balance read");
        } else {
            assertEq(s.length, t + 3, "one call after the balance read");
            assertEq(uint8(s[t + 2].kind), uint8(VmSafe.AccountAccessKind.Call));
            assertEq(s[t + 2].account, address(co));
            assertEq(s[t + 2].sel, last);
        }
    }

    function _count(Seen[] memory s, address at, bytes4 sel) internal pure returns (uint256 n) {
        for (uint256 i = 0; i < s.length; i++) {
            if (s[i].account == at && s[i].sel == sel) n++;
        }
    }

    function test_order_mintNoSigners_readsAllStaticThenPayThenExecute() public {
        uint256 until = now_() + 10 days;
        (bytes32 deal,) = subscribeAs(X, P, 2, noSigners(), until);
        uint256 pid = postMint(X, 2, deal, noSigners(), until);
        passAndFinalize(co, pid);
        vm.startStateDiffRecording();
        book.mint(pid, noSigs());
        Seen[] memory s = _calls(vm.stopAndReturnStateDiff());
        _check(s, Chelek.executeProposal.selector);
        assertEq(_count(s, address(co), Chelek.callsOf.selector), 1, "the minting's calls read once");
        assertEq(_count(s, COPIES, bytes4(keccak256("chainsOf(address)"))), 1);
        assertEq(_count(s, address(co), Chelek.proposalOf.selector), 1);
        assertEq(_count(s, address(co), Chelek.issueOf.selector), 1);
        assertEq(_count(s, address(co), Chelek.proposalCount.selector), 1);
        assertEq(_count(s, address(co), Chelek.standing.selector), 1, "the gate reads standing once");
    }

    function test_order_mintWithSigners_underAnotherStandingIssue_readsAllStaticThenPayThenExecute() public {
        uint256 until = now_() + 10 days;
        (bytes32 dealY,) = subscribeAs(Y, P, 1, l1(S2), until);
        (bytes32 dealX,) = subscribeAs(X, P, 2, l1(S1), until);
        // Y's minting stands; X's minting passed alongside fires only after Y's expires,
        // so here X's backhand: a note-only proposal of X's deal, passed and fired
        uint256 py = postMint(Y, 1, dealY, l1(S2), until);
        vm.prank(A);
        uint256 pn = co.propose(0, oneCall(address(book), noteData(dealX, l1(S1), until)), address(0), 0, noIssue(), "");
        affirmAB(co, py);
        affirmAB(co, pn);
        warpPast(co, pn);
        co.finalize(py);
        assertEq(co.standing(), py + 1);
        vm.startStateDiffRecording();
        book.mint(pn, r1(k1, dealX));
        Seen[] memory s = _calls(vm.stopAndReturnStateDiff());
        _check(s, Chelek.executeProposal.selector);
        assertEq(_count(s, address(co), Chelek.standing.selector), 1);
        assertEq(_count(s, address(co), Chelek.callsOf.selector), 2, "its own calls, then the standing one's");
    }

    function test_order_collect_readsAllStaticThenPay() public {
        uint256 until = now_() + 10 days;
        (bytes32 dealY,) = subscribeAs(Y, P, 1, l1(S2), until);
        (bytes32 dealX, uint256 lx) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 py = postMint(Y, 1, dealY, l1(S2), until);
        passAndFinalize(co, py);
        vm.startStateDiffRecording();
        book.collect(lx, r1(k1, dealX));
        Seen[] memory s = _calls(vm.stopAndReturnStateDiff());
        _check(s, bytes4(0));
        assertEq(_count(s, address(co), Chelek.standing.selector), 1);
        assertEq(_count(s, address(co), Chelek.callsOf.selector), 1);
    }

    function test_order_release_payThenReleaseSeats() public {
        uint256 id = bidAcrossAs(X, P, 5, l1(S1), now_() + 2 days);
        (bytes32 deal, uint256 fid,) = sellAcrossAs(A, id, 3, now_() + 1 days);
        vm.startStateDiffRecording();
        book.release(fid, r1(k1, deal));
        Seen[] memory s = _calls(vm.stopAndReturnStateDiff());
        _check(s, Chelek.releaseSeats.selector);
    }
}

/// SEC, round four: the logic and a proxy, entry by entry. The logic binds
/// no company and every entry that moves money or seats answers `NotBook`
/// there; a proxy answers `open` with `NotLogic` and `init` with `NotLogic`
/// for every caller; `note` is pure on both.
contract SecA4Proxy is R0Base {
    function setUp() public {
        setUpR0();
    }

    function _entries() internal view returns (bytes[] memory e) {
        address[] memory s = l1(S1);
        bytes[] memory none = new bytes[](0);
        e = new bytes[](13);
        e[0] = abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, X, type(uint64).max, 99));
        e[1] = abi.encodeCall(ChelekBook.bidAcross, (address(tok), 1, 1, X, s, type(uint64).max));
        e[2] = abi.encodeCall(ChelekBook.sell, (address(tok), 1, 0, new address[](0), one(1), X));
        e[3] = abi.encodeCall(ChelekBook.withdraw, (1));
        e[4] = abi.encodeCall(ChelekBook.freeze, (bytes32(0), X, 1, s, type(uint64).max));
        e[5] = abi.encodeCall(ChelekBook.release, (1, none));
        e[6] = abi.encodeCall(ChelekBook.thaw, (1));
        e[7] = abi.encodeCall(ChelekBook.sellAcross, (1, 1, X, type(uint64).max));
        e[8] = abi.encodeCall(ChelekBook.subscribe, (address(tok), 1, 1, X, type(uint64).max, 99));
        e[9] = abi.encodeCall(ChelekBook.subscribeAcross, (address(tok), 1, 1, X, s, type(uint64).max));
        e[10] = abi.encodeCall(ChelekBook.collect, (1, none));
        e[11] = abi.encodeCall(ChelekBook.unlock, (1));
        e[12] = abi.encodeCall(ChelekBook.mint, (0, none));
    }

    function test_logic_everyWriteNotBook_initNotLogic_noteAndViewsAnswer() public {
        bytes[] memory e = _entries();
        address[3] memory callers = [X, A, address(bookLogic)];
        for (uint256 c = 0; c < callers.length; c++) {
            for (uint256 i = 0; i < e.length; i++) {
                vm.prank(callers[c]);
                (bool ok, bytes memory ret) = address(bookLogic).call(e[i]);
                assertFalse(ok);
                assertEq(bytes4(ret), ChelekBook.NotBook.selector, "NotBook on the logic");
            }
        }
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotLogic.selector);
        bookLogic.init(address(co));
        assertEq(bookLogic.company(), address(0));
        bookLogic.note(bytes32(uint256(1)), l1(S1), 1);
        assertEq(bookLogic.bookOf(address(co)), address(book));
        assertEq(book.bookOf(address(co)), address(book), "the proxy computes the same address");
        assertEq(book.LOGIC(), address(bookLogic));
        assertEq(book.receiptDigest(bytes32(uint256(7))), bookLogic.receiptDigest(bytes32(uint256(7))));
        assertEq(address(book).codehash, book.BOOK_CODEHASH());
    }

    function test_proxy_openAndInitRefusedToEveryone_companyFixed() public {
        address[4] memory callers = [X, A, address(co), address(bookLogic)];
        for (uint256 c = 0; c < callers.length; c++) {
            vm.prank(callers[c]);
            vm.expectRevert(ChelekBook.NotLogic.selector);
            book.open(address(co2));
            vm.prank(callers[c]);
            vm.expectRevert(ChelekBook.NotLogic.selector);
            book.init(address(co2));
        }
        assertEq(book.company(), address(co));
        // the logic opens a book once: a second open answers the same address and changes nothing
        assertEq(bookLogic.open(address(co)), address(book));
        assertEq(book.company(), address(co));
        // a stranger's address and an unfounded company proxy are no company
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(X);
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(address(tok));
    }

    /// The raw words behind the two fixed slots: the lock word is zero at rest
    /// and the company word is the company, from the opening on.
    function test_proxy_slots_lockWordZeroAtRest_companyWord() public view {
        assertEq(uint256(vm.load(address(book), bytes32(uint256(0)))), 0);
        assertEq(address(uint160(uint256(vm.load(address(book), bytes32(uint256(1)))))), address(co));
        assertEq(uint256(vm.load(address(bookLogic), bytes32(uint256(1)))), 0, "no company on the logic");
    }
}
