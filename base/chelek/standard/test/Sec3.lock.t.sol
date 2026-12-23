// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekLedger} from "../src/ChelekLedger.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// A token that is also an actor: on every `transfer` and `transferFrom` it
/// is asked to make, and whenever a company calls its `object`,
/// `acceptFunding` or `poke`, it fires the (target, data) list it was armed
/// with, as itself, and keeps each answer's first four bytes. It fires at
/// every invocation (`fireAt` 0) or at the k-th only, and never inside its
/// own firing.
contract Sec3Hook {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    address[] internal _t;
    bytes[] internal _d;
    bool public armed;
    bool internal _firing;
    uint256 public fireAt;
    uint256 public invocations;
    uint256 public fires;
    bool[] internal _oks;
    bytes4[] internal _sels;

    function mint(address to, uint256 v) external {
        balanceOf[to] += v;
    }

    function arm(address[] calldata t, bytes[] calldata d, uint256 k) external {
        delete _t;
        delete _d;
        for (uint256 i = 0; i < t.length; i++) {
            _t.push(t[i]);
            _d.push(d[i]);
        }
        armed = true;
        fireAt = k;
        invocations = 0;
        fires = 0;
        delete _oks;
        delete _sels;
    }

    function disarm() external {
        armed = false;
    }

    function exec(address t, bytes calldata d) external returns (bytes memory r) {
        bool ok;
        (ok, r) = t.call(d);
        require(ok, "exec");
    }

    function answers() external view returns (bool[] memory, bytes4[] memory) {
        return (_oks, _sels);
    }

    function _fire() internal {
        if (!armed || _firing) return;
        invocations++;
        if (fireAt != 0 && invocations != fireAt) return;
        _firing = true;
        fires++;
        for (uint256 i = 0; i < _t.length; i++) {
            (bool ok, bytes memory r) = _t[i].call(_d[i]);
            _oks.push(ok);
            _sels.push(r.length >= 4 ? bytes4(r) : bytes4(0));
        }
        _firing = false;
    }

    function approve(address s, uint256 v) external returns (bool) {
        allowance[msg.sender][s] = v;
        return true;
    }

    function transfer(address to, uint256 v) external returns (bool) {
        _fire();
        balanceOf[msg.sender] -= v;
        balanceOf[to] += v;
        return true;
    }

    function transferFrom(address from, address to, uint256 v) external returns (bool) {
        _fire();
        uint256 a = allowance[from][msg.sender];
        require(a >= v, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - v;
        balanceOf[from] -= v;
        balanceOf[to] += v;
        return true;
    }

    // the faces a company or a wallet calls out to
    function object(uint256) external {
        _fire();
    }

    function acceptFunding(address) external {
        _fire();
    }

    function poke() external {
        _fire();
    }
}

/// SEC seat, round 3: the company's lock, completed. At every external call a
/// locked entry of the company makes (a contribution's pull, a priced issue's
/// pull, a withdrawal's payment, the retention's payment at a booking and at
/// an execution's booking, a rescue, an executing proposal's call, the upper
/// of `objectUpstream`, and the table of the wallet's `fund`), an actor that holds a seat, holds
/// an operator's allowance over another holder's seats, has approved the
/// book, and faces a live bid it could sell into, tries every write of the
/// company and its organs, and every one that would move a seat is armed to
/// succeed but for the lock. Every one is refused (`Reentered`, the
/// self-only acts `NotSelf`, the organs `NotCompany`), the act at that site
/// lands whole, and the registry, the allowances and the bid are as before.
contract Sec3Lock is BookBase {
    bytes4 internal constant R = bytes4(keccak256("Reentered()"));
    bytes4 internal constant NS = bytes4(keccak256("NotSelf()"));
    bytes4 internal constant NC = bytes4(keccak256("NotCompany()"));

    Sec3Hook internal hk;
    uint256 internal bidX;
    uint256 internal pend;
    address internal PAYER = address(0xBA7E5);

    function setUp() public {
        setUpBook();
        hk = new Sec3Hook();
        vm.label(address(hk), "hook");
        // the actor holds a seat, bound and funding itself
        vm.prank(A);
        co.transferSeats(address(hk), 1);
        hk.exec(address(co), abi.encodeCall(Chelek.bindWallet, (address(hk), address(0))));
        hk.exec(address(co), abi.encodeCall(Chelek.acceptFunding, (address(hk))));
        // A gives the actor an operator's allowance; the actor approves the book for its own seat
        vm.prank(A);
        co.approveSeats(address(hk), 5);
        hk.exec(address(co), abi.encodeCall(Chelek.approveSeats, (address(book), 1)));
        // a live standing bid the actor could sell into; it names type(uint256).max proposals, so it
        // stands past the proposals each test posts to fire the locked calls it is sold into from
        bidX = placeBidPosted(X, 10, 3, vm.getBlockTimestamp() + LIFE, type(uint256).max);
        // a pending proposal to affirm, object to, consent to and fire
        pend = post(co, A, oneCall(address(0x77), ""));
        // hook money for the holders' funding wallets and a payer, allowed to the company's wallet
        address cw = co.wallet();
        address[5] memory f = [FA, FB, FC, address(hk), PAYER];
        for (uint256 i = 0; i < f.length; i++) {
            hk.mint(f[i], 1e24);
            vm.prank(f[i]);
            hk.approve(cw, type(uint256).max);
        }
    }

    // ---------------------------------------------------------------- the matrix

    function _attempts() internal view returns (address[] memory t, bytes[] memory d, bytes4[] memory want) {
        address cw = co.wallet();
        address cl = co.ledger();
        uint256 n = 29;
        t = new address[](n);
        d = new bytes[](n);
        want = new bytes4[](n);
        uint256 k;
        // the three that move or open a seat, each armed to succeed but for the lock
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.transferSeatsFrom, (A, Z, 1)), R);
        k++;
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.transferSeats, (Z, 1)), R);
        k++;
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.approveSeats, (Z, 1)), R);
        k++;
        // the operator the standard ships: the book's sale lands at the company's transferSeatsFrom
        (t[k], d[k], want[k]) =
            (address(book), abi.encodeCall(ChelekBook.sell, (address(tok), 1, 0, nobody(), one(bidX), OUT)), R);
        k++;
        // every other locked entry of the company
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.affirm, (pend)), R);
        k++;
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.object, (pend)), R);
        k++;
        (t[k], d[k], want[k]) =
            (address(co), abi.encodeCall(Chelek.propose, (0, noCalls(), address(tok), 1, noIssue(), bytes32(0))), R);
        k++;
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.executeProposal, (pend)), R);
        k++;
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.bindWallet, (Z, address(0))), R);
        k++;
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.acceptFunding, (Z)), R);
        k++;
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.consentIssue, (pend)), R);
        k++;
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.dismiss, (Z)), R);
        k++;
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.book, (address(tok))), R);
        k++;
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.withdraw, (address(tok))), R);
        k++;
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.withdrawFor, (A, address(tok))), R);
        k++;
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.withdrawUpTo, (A, address(tok), 1)), R);
        k++;
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.rescue, (address(tok))), R);
        k++;
        (t[k], d[k], want[k]) =
            (address(co), abi.encodeCall(Chelek.objectUpstream, (Z, pend, new address[](0))), R);
        k++;
        {
            uint256[40] memory m;
            m[0] = 1;
            Chelek.Holder[] memory hs = new Chelek.Holder[](1);
            hs[0] = Chelek.Holder(Z, 1);
            (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.found, (bytes32(0), 1, 1, 0, m, hs)), R);
            k++;
            // the four self-only acts
            (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.setSchedule, (1, 0, m)), NS);
            k++;
        }
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.setSuccessor, (Z)), NS);
        k++;
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.appoint, (Z, new string[](0))), NS);
        k++;
        (t[k], d[k], want[k]) = (address(co), abi.encodeCall(Chelek.setRetention, (address(tok), 1, 0, 0)), NS);
        k++;
        // the organs: the sweep reaches the locked booking; every other exit answers its company alone
        (t[k], d[k], want[k]) = (cw, abi.encodeCall(ChelekWallet.sweep, (address(tok))), R);
        k++;
        (t[k], d[k], want[k]) = (cw, abi.encodeCall(ChelekWallet.pull, (address(tok), FA, 1)), NC);
        k++;
        (t[k], d[k], want[k]) = (cw, abi.encodeCall(ChelekWallet.pay, (address(tok), Z, 1)), NC);
        k++;
        (t[k], d[k], want[k]) = (cw, abi.encodeCall(ChelekWallet.allow, (address(tok), Z, 1)), NC);
        k++;
        (t[k], d[k], want[k]) = (cw, abi.encodeCall(ChelekWallet.fund, (Z)), NC);
        k++;
        (t[k], d[k], want[k]) = (cl, abi.encodeCall(ChelekLedger.pay, (address(tok), Z, 1)), NC);
        k++;
        assert(k == n);
    }

    function _arm(uint256 k) internal returns (bytes4[] memory want) {
        address[] memory t;
        bytes[] memory d;
        (t, d, want) = _attempts();
        hk.arm(t, d, k);
    }

    struct Registry {
        address[] holders;
        uint256 a;
        uint256 b;
        uint256 c;
        uint256 h;
        uint256 count;
        uint256 allowAH;
        uint256 allowHB;
        uint256 bidSeats;
    }

    function _registry() internal view returns (Registry memory r) {
        r.holders = co.holders();
        r.a = co.seatsOf(A);
        r.b = co.seatsOf(B);
        r.c = co.seatsOf(C);
        r.h = co.seatsOf(address(hk));
        r.count = co.seatCount();
        r.allowAH = co.seatAllowance(A, address(hk));
        r.allowHB = co.seatAllowance(address(hk), address(book));
        (,,,, r.bidSeats,,) = book.bidOf(bidX);
    }

    /// Every attempt of every firing refused with the error expected of it;
    /// and nothing of the registry, the allowances or the bid moved.
    function _check(bytes4[] memory want, uint256 firesAtLeast, Registry memory before, uint256 minted) internal view {
        assertGe(hk.fires(), firesAtLeast, "the hook fired");
        (bool[] memory oks, bytes4[] memory sels) = hk.answers();
        assertEq(oks.length, hk.fires() * want.length);
        for (uint256 i = 0; i < oks.length; i++) {
            assertFalse(oks[i], "an entry answered inside a locked call");
            assertEq(sels[i], want[i % want.length], "refused by the lock (or the self or the company check)");
        }
        Registry memory a = _registry();
        assertEq(a.a, before.a);
        assertEq(a.b, before.b);
        assertEq(a.c, before.c);
        assertEq(a.h, before.h);
        assertEq(co.seatsOf(Z), 0);
        assertEq(a.count, before.count + minted);
        assertEq(a.allowAH, before.allowAH);
        assertEq(a.allowHB, before.allowHB);
        assertEq(a.bidSeats, before.bidSeats);
        for (uint256 i = 0; i < before.holders.length; i++) {
            assertEq(a.holders[i], before.holders[i], "the holder list kept its order");
        }
    }

    function _passStructural(Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(co, A, calls);
        affirmMajority(id);
        warpPast(co, id);
        co.executeProposal(id);
    }

    // ---------------------------------------------------------------- the sites

    /// S1. A contribution's pull: the hook fires at each of the four holders'
    /// pulls, and each holder is pulled exactly its share times its seats.
    function test_sec3_lock_insideAContributionsPull() public {
        Registry memory r0 = _registry();
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(hk), 7, noIssue(), bytes32(0));
        warpPast(co, id);
        bytes4[] memory want = _arm(0);
        co.executeProposal(id);
        _check(want, 4, r0, 0);
        assertEq(hk.balanceOf(co.wallet()), 7 * 20);
        assertEq(hk.balanceOf(FA), 1e24 - 7 * 9);
        assertEq(hk.balanceOf(FB), 1e24 - 7 * 6);
        assertEq(hk.balanceOf(FC), 1e24 - 7 * 4);
        assertEq(hk.balanceOf(address(hk)), 1e24 - 7 * 1);
        assertFalse(co.pulling());
    }

    /// S2. A priced issue's pull (payer PAYER, its word given): the seat lands
    /// and nothing else moves.
    function test_sec3_lock_insideAPricedIssuesPull() public {
        Registry memory r0 = _registry();
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(Y, PAYER, 2, 50);
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(hk), 0, issue, bytes32(0));
        affirmMajority(id);
        vm.prank(PAYER);
        co.consentIssue(id);
        warpPast(co, id);
        bytes4[] memory want = _arm(0);
        vm.prank(PAYER);
        co.executeProposal(id);
        _check(want, 1, r0, 2);
        assertEq(co.seatsOf(Y), 2);
        assertEq(hk.balanceOf(co.wallet()), 50);
    }

    /// S3. A withdrawal's payment out of the ledger.
    function test_sec3_lock_insideAWithdrawalsPayment() public {
        hk.mint(co.ledger(), 2000);
        co.book(address(hk));
        Registry memory r0 = _registry();
        bytes4[] memory want = _arm(0);
        vm.prank(A);
        co.withdraw(address(hk));
        _check(want, 1, r0, 0);
        assertEq(hk.balanceOf(FA), 1e24 + 2000 * 9 / 20);
        assertFalse(co.paying());
    }

    /// S4. The retention's payment at a booking, and S10 the same inside an
    /// execution that books the token of its spend before its calls run, then
    /// the spend's own transfer inside the executing call.
    function test_sec3_lock_insideTheRetentionsPayment_atABookingAndAtAnExecution() public {
        _passStructural(oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(hk), 1000, 0, 0))));
        hk.mint(co.ledger(), 1000);
        Registry memory r0 = _registry();
        bytes4[] memory want = _arm(0);
        co.book(address(hk));
        _check(want, 1, r0, 0);
        assertEq(hk.balanceOf(co.wallet()), 100);
        // inside an execution: the booking of the spend's token, then the spend
        hk.disarm();
        hk.mint(co.ledger(), 1000);
        uint256 id = post(co, A, oneCall(co.wallet(), abi.encodeCall(ChelekWallet.pay, (address(hk), OUT, 150))));
        warpPast(co, id);
        want = _arm(0);
        co.executeProposal(id);
        _check(want, 2, r0, 0);
        assertEq(hk.balanceOf(OUT), 150);
        assertEq(hk.balanceOf(co.wallet()), 100 + 100 - 150);
    }

    /// S5. A rescue's transfer out of the company's own address.
    function test_sec3_lock_insideARescue() public {
        hk.mint(address(co), 333);
        Registry memory r0 = _registry();
        bytes4[] memory want = _arm(0);
        co.rescue(address(hk));
        _check(want, 1, r0, 0);
        assertEq(hk.balanceOf(co.ledger()), 333);
    }

    /// S6. An executing proposal's call to an outside contract.
    function test_sec3_lock_insideAnExecutingCall() public {
        Registry memory r0 = _registry();
        uint256 id = post(co, A, oneCall(address(hk), abi.encodeCall(Sec3Hook.poke, ())));
        warpPast(co, id);
        bytes4[] memory want = _arm(0);
        co.executeProposal(id);
        _check(want, 1, r0, 0);
    }

    /// S7. The upper `objectUpstream` names, called as the company.
    function test_sec3_lock_insideTheUpperOfAnUpstreamObjection() public {
        Registry memory r0 = _registry();
        bytes4[] memory want = _arm(0);
        vm.prank(B);
        co.objectUpstream(address(hk), 0, new address[](0));
        _check(want, 1, r0, 0);
    }

    /// S8. The table the wallet's `fund` names, inside the execution that orders it.
    function test_sec3_lock_insideTheTableOfTheWalletsFund() public {
        Registry memory r0 = _registry();
        uint256 id = post(co, A, oneCall(co.wallet(), abi.encodeCall(ChelekWallet.fund, (address(hk)))));
        warpPast(co, id);
        bytes4[] memory want = _arm(0);
        co.executeProposal(id);
        _check(want, 1, r0, 0);
    }

    /// Control: outside every locked call the same actor's armed moves land,
    /// so each refusal above is the lock's and no other check's.
    function test_sec3_lock_control_theArmedMovesLandOutsideTheLock() public {
        vm.prank(address(hk));
        co.transferSeatsFrom(A, Z, 1);
        assertEq(co.seatsOf(Z), 1);
        vm.prank(address(hk));
        co.approveSeats(Z, 1);
        assertEq(co.seatAllowance(address(hk), Z), 1);
        vm.prank(address(hk));
        (uint256 sold,) = book.sell(address(tok), 1, 0, nobody(), one(bidX), OUT);
        assertEq(sold, 1);
        assertEq(co.seatsOf(X), 1);
        assertEq(co.seatsOf(address(hk)), 0);
    }

    // ---------------------------------------------------------------- mid-state reads

    /// Inside a three-issue priced minting, after the first seat is minted and
    /// before the second, the actor reads the table through the book: it
    /// places a bid and a subscription with no signers on the proposals the
    /// company has posted, and withdraws X's bid, placed before the act was
    /// posted. The count of proposals does not move while an act runs: X's
    /// bid is past it before the act as inside it, and the actor's orders
    /// stand on every proposal posted, the act included, after it as inside
    /// it; a sale fills the bid, and the rest comes back at its time; nothing
    /// is stranded.
    function test_sec3_midState_readsThroughTheBook_strandNothing() public {
        uint256 bidV = placeBid(X, 10, 3);
        tok.mint(address(hk), 1e24);
        hk.exec(address(tok), abi.encodeWithSignature("approve(address,uint256)", address(book), type(uint256).max));
        Chelek.Issue[] memory issue = new Chelek.Issue[](3);
        issue[0] = Chelek.Issue(Y, PAYER, 1, 10);
        issue[1] = Chelek.Issue(Z, PAYER, 2, 20);
        issue[2] = Chelek.Issue(W, PAYER, 3, 30);
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(hk), 0, issue, bytes32(0));
        affirmMajority(id);
        vm.prank(PAYER);
        co.consentIssue(id);
        warpPast(co, id);
        uint256 until = vm.getBlockTimestamp() + 1000;
        address[] memory t = new address[](3);
        bytes[] memory d = new bytes[](3);
        t[0] = address(book);
        d[0] = abi.encodeCall(ChelekBook.bid, (address(tok), 7, 5, address(hk), until, postedOf(book)));
        t[1] = address(book);
        d[1] = abi.encodeCall(ChelekBook.subscribe, (address(tok), 7, 5, address(hk), until, postedOf(book) + 1));
        t[2] = address(book);
        d[2] = abi.encodeCall(ChelekBook.withdraw, (bidV));
        hk.arm(t, d, 2); // the second pull: Y's seat minted, Z's not yet
        uint256 xb = tok.balanceOf(X);
        vm.prank(PAYER);
        co.executeProposal(id);
        (bool[] memory oks,) = hk.answers();
        assertTrue(oks[0] && oks[1] && oks[2], "the three reads answered");
        assertEq(co.seatCount(), 26);
        assertEq(tok.balanceOf(X), xb + 30, "X's bid, past the proposals it names, withdrawn mid-act");
        // the bid and the subscription placed mid-act read every proposal posted, the act included
        uint256 n = co.proposalCount();
        uint256 mid = book.bidCount();
        (,,,,,, uint256 seen) = book.bidOf(mid);
        assertEq(seen, n);
        (,,, uint256 seenSub) = book.termsOf(1);
        assertEq(seenSub, n + 1);
        // both stand after the act: a sale fills the bid, and neither leaves before its time
        vm.prank(B);
        co.approveSeats(address(book), 1);
        vm.prank(B);
        (uint256 sold,) = book.sell(address(tok), 1, 0, nobody(), one(mid), OUT);
        assertEq(sold, 1);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(mid);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(1);
        vm.warp(until + 1);
        uint256 hb = tok.balanceOf(address(hk));
        book.withdraw(mid);
        book.unlock(1);
        assertEq(tok.balanceOf(address(hk)), hb + 28 + 35);
        assertEq(tok.balanceOf(address(book)), 10 * 3, "nothing stranded: X's standing bid alone");
    }

    // ---------------------------------------------------------------- the answer the book's birth test reads

    /// A founded company's `foundingSalt()` answers exactly 32 bytes under any
    /// trailing calldata and any gas it can run on, and otherwise fails with
    /// nothing; an unfounded proxy answers 32 zero bytes. So no answer that
    /// could pass the address equation is a revert or longer than a word (the
    /// two surviving mutants N201 and N202 of round 2).
    function testFuzz_sec3_foundingSalt_isAWordOrAnEmptyFailure(uint256 g, bytes calldata tail) public {
        g = bound(g, 0, 60_000);
        bytes memory data = abi.encodePacked(Chelek.foundingSalt.selector, tail);
        (bool ok, bytes memory ret) = address(co).staticcall{gas: g}(data);
        if (ok) {
            assertEq(ret.length, 32);
            assertEq(bytes32(ret), co.foundingSalt());
        } else {
            assertEq(ret.length, 0);
        }
        address unfounded = deployThrough(keccak256(abi.encode("unfounded", g)), proxyInitcode(address(logic)));
        (ok, ret) = unfounded.staticcall{gas: g}(data);
        if (ok) {
            assertEq(ret.length, 32);
            assertEq(bytes32(ret), bytes32(0));
        } else {
            assertEq(ret.length, 0);
        }
    }

    // ---------------------------------------------------------------- the operator's refusals, in order

    /// `transferSeatsFrom` checks the allowance first: short of it, every move
    /// answers `SeatsNotApproved` whatever else is wrong with it (where
    /// `transferSeats` would name that other refusal), and spends nothing;
    /// within it, it answers exactly as `transferSeats` does.
    function test_sec3_operator_allowanceIsReadFirst() public {
        address op = address(0x0B0B0);
        address cw = co.wallet();
        address[4] memory bad = [address(0), A, address(co), cw];
        for (uint256 i = 0; i < bad.length; i++) {
            vm.prank(op);
            vm.expectRevert(Chelek.SeatsNotApproved.selector);
            co.transferSeatsFrom(A, bad[i], 1);
            vm.prank(A);
            vm.expectRevert(Chelek.ZeroAddress.selector);
            co.transferSeats(bad[i], 1);
        }
        vm.prank(A);
        co.approveSeats(op, 3);
        for (uint256 i = 0; i < bad.length; i++) {
            vm.prank(op);
            vm.expectRevert(Chelek.ZeroAddress.selector);
            co.transferSeatsFrom(A, bad[i], 1);
        }
        vm.prank(op);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(A, Z, 0); // zero seats under any allowance, zero included
        vm.prank(address(0x0C0C0));
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(A, Z, 0);
        assertEq(co.seatAllowance(A, op), 3);
    }
}
