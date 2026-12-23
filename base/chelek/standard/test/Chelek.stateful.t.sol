// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekLedger} from "../src/ChelekLedger.sol";
import {MockERC20} from "./MockERC20.sol";
import {Test, console2} from "forge-std/Test.sol";

/// One company under random play by six naturals, a manager, a spender the
/// majority allowed, two tokens and the clock: arrivals, bookings, strays and
/// rescues, transfers, claims whole and in slices, sweeps, spends,
/// contributions, gifts, gated and priced issues, the five structural acts
/// (the last one the vessel's last act: its record handed on and its
/// pointer aimed), affirmations, objections inside the window and refused
/// from the deadline on, consents, dismissals, finalizations and executions
/// at every edge of the gate. Every action asserts what money may move in it
/// and nothing else moves; the ghosts add up the four exits and the
/// invariants read them against the balances.
contract StatefulHandler is Test {
    Chelek public co;
    ChelekWallet public w;
    address public ledger;
    MockERC20[2] public toks;
    address[] public actors;
    mapping(address => address) public fundingOf;
    address public constant MANAGER = address(0x11A);
    address public constant SPENDER = address(0x5E);
    address public constant PAYEE = address(0xCAFE);
    address public constant STRANGER = address(0xF1);
    address public constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;
    address public constant NEXT = address(0x5C0C);
    uint256 internal constant SCALE = 1 << 40;

    struct P {
        uint8 kind; // 0 spend, 1 contribution, 2 issue, 3 structural, 4 plain call
        uint8 t;
        uint256 amt;
        uint256 share;
        address holder;
        uint256 seats;
        address payer;
        bool byManager;
        uint32 epoch; // the manager's epoch at the posting, where posted by the manager
    }

    P[] public props;

    // ghosts, per token index
    uint256[2] public gArrived; // paid to the ledger by venues, sweeps and rescues
    uint256[2] public gWithdrawn; // paid out of the ledger by claims
    uint256[2] public gRetained; // crossed from the ledger to the wallet at bookings
    uint256[2] public gWalletIn; // pulled by contributions and issues, or given
    uint256[2] public gWalletOut; // paid by spends, swept, or drawn by the spender
    uint256[2] public gStray;
    uint256[2] public gBookings;
    uint256[2] public gClaims;
    uint256 public gMinted;
    mapping(uint256 => uint8) public gState; // 0 pending, 1 executed, 2 objected, 3 finalized
    mapping(uint256 => bool) public everFinal;
    /// The vessel's last act may be posted from here on (the long play opens it late).
    bool public closeAllowed;
    address[] public everHeld;
    mapping(address => bool) internal seen;
    mapping(address => mapping(uint256 => uint256)) internal lastAttr;

    // coverage counters
    uint256 public nExecuted;
    uint256 public nExecutedByKind0;
    uint256 public nExecutedByKind1;
    uint256 public nExecutedByKind2;
    uint256 public nExecutedByKind3;
    uint256 public nRefused;
    uint256 public nObjected;
    uint256 public nSlices;
    mapping(bytes4 => uint256) public reasons;
    // the revised rules, each road counted
    uint256 public nObjectAfterDeadline; // an objection refused from the deadline second on
    uint256 public nFinalized;
    uint256 public nFinalizeRefused;
    uint256 public nExecutedFinal; // executions of a finalized act
    uint256 public nFinalLapsed; // a finalized act refused past its expiry
    uint256 public nHeldIssue; // another issue refused while one stands (finalize or execute)
    uint256 public nHeldUnanimity; // a unanimous act refused before its deadline while an issue stands
    uint256 public nGatedExecuted;
    uint256 public nUngatedExecuted;
    uint256 public nNotPayer;
    uint256 public nClosedRefusals;
    uint256 public nAfterClosure; // books, claims and sweeps that landed at the closed vessel
    uint256 public nFinalUnmoved; // an objection and an affirmation refused at a finalized act

    constructor(Chelek co_, MockERC20 t0, MockERC20 t1, address[] memory actors_) {
        co = co_;
        w = ChelekWallet(co_.wallet());
        ledger = co_.ledger();
        toks[0] = t0;
        toks[1] = t1;
        actors = actors_;
        for (uint256 i = 0; i < actors_.length; i++) {
            (address f,,) = co_.bindingOf(actors_[i]);
            fundingOf[actors_[i]] = f != address(0) ? f : address(uint160(actors_[i]) + 0xF000);
        }
        _noteHolders();
    }

    // ---- helpers ----

    function _actor(uint256 i) internal view returns (address) {
        return actors[i % actors.length];
    }

    function _tok(uint8 t) internal view returns (MockERC20) {
        return toks[t % 2];
    }

    function _bps(uint8 t) internal view returns (uint256 bps) {
        (bps,,,,) = co.retention(address(_tok(t)));
    }

    function _noteHolders() internal {
        address[] memory hs = co.holders();
        for (uint256 i = 0; i < hs.length; i++) {
            if (!seen[hs[i]]) {
                seen[hs[i]] = true;
                everHeld.push(hs[i]);
            }
        }
    }

    function everHeldCount() external view returns (uint256) {
        return everHeld.length;
    }

    function propCount() external view returns (uint256) {
        return props.length;
    }

    struct Snap {
        uint256[2] l;
        uint256[2] wb;
        uint256[2] c;
    }

    function _snap() internal view returns (Snap memory s) {
        for (uint256 i = 0; i < 2; i++) {
            s.l[i] = toks[i].balanceOf(ledger);
            s.wb[i] = toks[i].balanceOf(address(w));
            s.c[i] = toks[i].balanceOf(address(co));
        }
    }

    /// Nothing moved at the organs or the company in either token.
    function _still(Snap memory s) internal view {
        Snap memory n = _snap();
        for (uint256 i = 0; i < 2; i++) {
            assertEq(n.l[i], s.l[i], "ledger moved");
            assertEq(n.wb[i], s.wb[i], "wallet moved");
            assertEq(n.c[i], s.c[i], "company moved");
        }
    }

    /// A booking of token `t` inside some act: the wallet gained what the
    /// ledger lost, at most bps of the arrival; ghosts follow.
    function _bookedDelta(uint8 t, Snap memory s, uint256 arrivalCap) internal {
        uint256 i = t % 2;
        Snap memory n = _snap();
        uint256 r = n.wb[i] - s.wb[i];
        assertEq(s.l[i] - n.l[i], r, "retention mismatch");
        assertLe(r, arrivalCap * _bps(t) / 10000, "retention over bps");
        gRetained[i] += r;
    }

    function _attrMonotone() internal {
        for (uint256 i = 0; i < everHeld.length; i++) {
            for (uint256 t = 0; t < 2; t++) {
                uint256 a = co.attributed(everHeld[i], address(toks[t]));
                assertGe(a, lastAttr[everHeld[i]][t], "attributed fell");
                lastAttr[everHeld[i]][t] = a;
            }
        }
    }

    function _pending(uint256 seed) internal view returns (bool found, uint256 id) {
        uint256 n = co.proposalCount();
        if (n == 0) return (false, 0);
        for (uint256 k = 0; k < n; k++) {
            uint256 c = (seed % n + k) % n;
            (, Chelek.State st,,,,,,,,,) = co.proposalOf(c);
            if (st == Chelek.State.Pending) return (true, c);
        }
        return (false, 0);
    }

    /// A pending act not yet expired where there is one, else any pending act.
    function _pendingLive(uint256 seed) internal view returns (bool found, uint256 id) {
        uint256 n = co.proposalCount();
        if (n == 0) return (false, 0);
        uint256 now_ = vm.getBlockTimestamp();
        for (uint256 k = 0; k < n; k++) {
            uint256 c = (seed % n + k) % n;
            (, Chelek.State st,,, uint256 expiry,,,,,,) = co.proposalOf(c);
            if (st == Chelek.State.Pending && expiry >= now_) return (true, c);
        }
        return _pending(seed);
    }

    /// A pending or finalized act not yet expired where there is one, else any pending or finalized act.
    function _openLive(uint256 seed) internal view returns (bool found, uint256 id) {
        uint256 n = co.proposalCount();
        if (n == 0) return (false, 0);
        uint256 now_ = vm.getBlockTimestamp();
        bool any;
        uint256 anyId;
        for (uint256 k = 0; k < n; k++) {
            uint256 c = (seed % n + k) % n;
            (, Chelek.State st,,, uint256 expiry,,,,,,) = co.proposalOf(c);
            if (st != Chelek.State.Pending && st != Chelek.State.Final) continue;
            if (expiry >= now_) return (true, c);
            if (!any) {
                any = true;
                anyId = c;
            }
        }
        return (any, anyId);
    }

    /// A pending issue not yet expired, other than `except`, where there is one.
    function _pendingIssueBut(uint256 seed, uint256 except) internal view returns (bool, uint256) {
        uint256 n = co.proposalCount();
        uint256 now_ = vm.getBlockTimestamp();
        for (uint256 k = 0; k < n; k++) {
            uint256 c = (seed % n + k) % n;
            if (c == except || props[c].kind != 2) continue;
            (, Chelek.State st,,, uint256 expiry,,,,,,) = co.proposalOf(c);
            if (st == Chelek.State.Pending && expiry >= now_) return (true, c);
        }
        return (false, 0);
    }

    function _pendingIssue(uint256 seed) internal view returns (bool, uint256) {
        return _pendingIssueBut(seed, type(uint256).max);
    }

    /// While a finalized issue stands the rest of the table presses on:
    /// another issue is put to finalization and execution, and an act every
    /// seat affirms is fired ahead of its window. Each is refused while the
    /// stand lasts (`Held`, `BeforeDeadline`), and the refusal moves nothing.
    function pressStanding(uint256 seed) external {
        if (_closed()) return;
        uint256 st = co.standing();
        if (st == 0) {
            // no stand yet: every seat affirms a pending issue, and it is finalized at its deadline
            (bool okx, uint256 x) = _pendingIssue(seed >> 32);
            if (!okx) return;
            _affirmAllSeats(x);
            _finalizeId(x, 2, STRANGER);
            st = co.standing();
            if (st == 0) return;
        }
        {
            // the stand takes no objection and no affirmation, and a gated one fires for its payer alone
            address[] memory hs = co.holders();
            Snap memory s0 = _snap();
            vm.prank(hs[seed % hs.length]);
            vm.expectRevert(Chelek.NotPending.selector);
            co.object(st - 1);
            vm.prank(hs[seed % hs.length]);
            vm.expectRevert(Chelek.NotPending.selector);
            co.affirm(st - 1);
            nFinalUnmoved++;
            if (_gated(props[st - 1])) {
                vm.prank(STRANGER);
                vm.expectRevert(Chelek.NotPayer.selector);
                co.executeProposal(st - 1);
                nNotPayer++;
            }
            _still(s0);
        }
        // an act every seat affirms, fired at once: it waits out its window
        uint256 w = type(uint256).max;
        (bool ok2, uint256 w0) = _pendingLive(seed >> 64);
        if (ok2 && props[w0].kind != 2) {
            (,,, uint256 dl0,,,,,,,) = co.proposalOf(w0);
            if (vm.getBlockTimestamp() < dl0) w = w0;
        }
        if (w == type(uint256).max) {
            uint256 n0 = props.length;
            this.postSpend(seed, 0, 0);
            if (props.length == n0 + 1) w = n0;
        }
        if (w != type(uint256).max) {
            _affirmAllSeats(w);
            (,,,,,,,,,, uint256 aff) = co.proposalOf(w);
            assertEq(aff, co.seatCount());
            Snap memory s2 = _snap();
            vm.prank(STRANGER);
            vm.expectRevert(Chelek.BeforeDeadline.selector);
            co.executeProposal(w);
            _still(s2);
            nHeldUnanimity++;
        }
        // another issue, affirmed by every seat and pressed to its deadline inside the stand
        (bool ok, uint256 id) = _pendingIssueBut(seed, st - 1);
        if (!ok) return;
        (,,, uint256 deadline,,,,,,,) = co.proposalOf(id);
        (,,,, uint256 standsTo,,,,,,) = co.proposalOf(st - 1);
        _affirmAllSeats(id);
        if (vm.getBlockTimestamp() < deadline && deadline <= standsTo) vm.warp(deadline);
        Snap memory s = _snap();
        uint256 count = co.seatCount();
        if (vm.getBlockTimestamp() >= deadline) {
            try co.finalize(id) {
                revert("an issue finalized beside a standing one");
            } catch (bytes memory err) {
                if (bytes4(err) == Chelek.Held.selector) nHeldIssue++;
            }
        }
        vm.prank(props[id].payer);
        try co.executeProposal(id) {
            revert("an issue minted beside a standing one");
        } catch (bytes memory err) {
            bytes4 e = bytes4(err);
            if (e == Chelek.Held.selector) nHeldIssue++;
            reasons[e]++;
        }
        _still(s);
        assertEq(co.seatCount(), count);
    }

    function _affirmAllSeats(uint256 id) internal {
        address[] memory hs = co.holders();
        for (uint256 i = 0; i < hs.length; i++) {
            if (!co.hasAffirmed(id, hs[i])) {
                vm.prank(hs[i]);
                co.affirm(id);
            }
        }
    }

    function _closed() internal view returns (bool) {
        return co.successor() != address(0);
    }

    function _gated(P memory p) internal pure returns (bool) {
        return p.kind == 2 && (p.amt != 0 || p.payer != p.holder);
    }

    function allowClose() external {
        closeAllowed = true;
    }

    function _pendingCount() internal view returns (uint256 c) {
        uint256 n = co.proposalCount();
        uint256 now_ = vm.getBlockTimestamp();
        for (uint256 k = 0; k < n; k++) {
            (, Chelek.State st,,, uint256 expiry,,,,,,) = co.proposalOf(k);
            if (st == Chelek.State.Pending && expiry >= now_) c++;
        }
    }

    function _epoch() internal view returns (uint32 e) {
        (, e,) = co.managerOf(MANAGER);
    }

    function _poster(uint256 who) internal returns (address p, bool byManager) {
        if (_closed()) {
            // the closed vessel takes no posting, from a holder or anyone
            vm.prank(_actor(who));
            vm.expectRevert(Chelek.Closed.selector);
            co.propose(0, new Chelek.Call[](0), address(_tok(0)), 1, new Chelek.Issue[](0), 0);
            nClosedRefusals++;
            return (address(0), false);
        }
        if (_pendingCount() >= 6) return (address(0), false); // the table keeps a short docket
        p = _actor(who);
        if (co.holds(p)) return (p, false);
        (bool active,,) = co.managerOf(MANAGER);
        if (active) return (MANAGER, true);
        return (address(0), false);
    }

    // ---- money arriving and lying about ----

    function arrive(uint8 t, uint96 amt) external {
        Snap memory s = _snap();
        _tok(t).mint(ledger, amt);
        gArrived[t % 2] += amt;
        Snap memory n = _snap();
        assertEq(n.wb[t % 2], s.wb[t % 2]);
        _attrMonotone();
    }

    function book(uint8 t) external {
        Snap memory s = _snap();
        uint256 owedBefore = co.owed(address(_tok(t)));
        uint256 have = s.l[t % 2];
        uint256 arrival = have > owedBefore ? have - owedBefore : 0;
        uint256 bookings = co.bookingCount(address(_tok(t)));
        co.book(address(_tok(t)));
        if (_closed()) nAfterClosure++;
        _bookedDelta(t, s, arrival);
        if (arrival != 0) {
            assertEq(co.bookingCount(address(_tok(t))), bookings + 1);
            gBookings[t % 2] += 1;
        } else {
            assertEq(co.bookingCount(address(_tok(t))), bookings);
        }
        _attrMonotone();
    }

    function inject(uint8 t, uint96 amt) external {
        _tok(t).mint(address(w), amt);
        gWalletIn[t % 2] += amt;
    }

    function stray(uint8 t, uint96 amt) external {
        _tok(t).mint(address(co), amt);
        gStray[t % 2] += amt;
    }

    function rescue(uint8 t) external {
        Snap memory s = _snap();
        uint256 bal = s.c[t % 2];
        co.rescue(address(_tok(t)));
        Snap memory n = _snap();
        assertEq(n.c[t % 2], 0);
        assertEq(n.l[t % 2], s.l[t % 2] + bal);
        assertEq(n.wb[t % 2], s.wb[t % 2]);
        gStray[t % 2] -= bal;
        gArrived[t % 2] += bal;
    }

    function warp(uint32 secs) external {
        vm.warp(vm.getBlockTimestamp() + bound(secs, 0, 8 hours));
    }

    // ---- seats ----

    function transfer(uint256 from, uint256 to, uint256 n) external {
        address f = _actor(from);
        address t = _actor(to);
        uint256 have = co.seatsOf(f);
        if (have == 0 || f == t) return;
        n = bound(n, 1, have);
        Snap memory s = _snap();
        uint256 count = co.seatCount();
        vm.prank(f);
        co.transferSeats(t, n);
        _still(s);
        assertEq(co.seatCount(), count);
        _noteHolders();
        _attrMonotone();
    }

    // ---- claims ----

    /// The same move by an operator: the holder approves, the operator moves
    /// within the allowance under every refusal of `transferSeats`, and what
    /// is left of the allowance is what was approved less what moved.
    function transferFrom(uint256 from, uint256 to, uint256 n, uint256 over) external {
        address f = _actor(from);
        address t = _actor(to);
        uint256 have = co.seatsOf(f);
        if (have == 0 || f == t) return;
        n = bound(n, 1, have);
        over = over % 3;
        Snap memory s = _snap();
        uint256 count = co.seatCount();
        address op = address(0x0909);
        vm.prank(f);
        co.approveSeats(op, n + over);
        vm.prank(op);
        co.transferSeatsFrom(f, t, n);
        assertEq(co.seatAllowance(f, op), over);
        _still(s);
        assertEq(co.seatCount(), count);
        _noteHolders();
        _attrMonotone();
        nMovedByOperator++;
    }

    uint256 public nMovedByOperator;

    function withdraw(uint256 who, uint8 t, uint8 slice) external {
        address h = _actor(who);
        MockERC20 tk = _tok(t);
        uint256 i = t % 2;
        // settle the token first, in as many parts of 2^96 as the arrival needs,
        // so the view and the claim read the same bookings
        for (uint256 part = 0; part < 4; part++) {
            Snap memory s0 = _snap();
            uint256 owedBefore = co.owed(address(tk));
            uint256 arrival = s0.l[i] > owedBefore ? s0.l[i] - owedBefore : 0;
            if (arrival == 0) break;
            co.book(address(tk));
            _bookedDelta(t, s0, arrival);
            gBookings[i] += 1;
        }
        (address funding, address payout,) = co.bindingOf(h);
        address to = payout != address(0) ? payout : funding != address(0) ? funding : h;
        uint256 whole = co.attributed(h, address(tk));
        uint256 toBefore = tk.balanceOf(to);
        Snap memory s = _snap();
        uint256 paid;
        if (slice == 0) {
            co.withdrawFor(h, address(tk));
            paid = tk.balanceOf(to) - toBefore;
            assertEq(paid, whole, "claim whole");
            assertEq(co.attributed(h, address(tk)), 0, "claim leaves nothing");
            lastAttr[h][i] = 0;
        } else {
            co.withdrawUpTo(h, address(tk), 1 + slice % 3);
            paid = tk.balanceOf(to) - toBefore;
            uint256 rest = co.attributed(h, address(tk));
            assertLe(paid + rest, whole, "slice over");
            assertGe(paid + rest + 1, whole, "slice short");
            lastAttr[h][i] = rest;
            nSlices++;
        }
        Snap memory n = _snap();
        if (_closed()) nAfterClosure++;
        assertEq(s.l[i] - n.l[i], paid, "ledger paid the claim");
        assertEq(n.wb[i], s.wb[i], "wallet still at a claim");
        gWithdrawn[i] += paid;
        gClaims[i] += 1;
        _attrMonotone();
    }

    function sweep(uint256 who, uint8 t) external {
        address h = _actor(who);
        if (!co.holds(h)) return;
        uint256 i = t % 2;
        Snap memory s = _snap();
        uint256 bal = s.wb[i];
        vm.prank(h);
        w.sweep(address(_tok(t)));
        if (_closed()) nAfterClosure++;
        Snap memory n = _snap();
        assertEq(n.wb[i], 0, "swept whole");
        assertEq(n.l[i], s.l[i] + bal, "swept to the ledger");
        gWalletOut[i] += bal;
        gArrived[i] += bal;
        gBookings[i] += 1; // a sweep books, even an empty one, unless nothing has arrived
        if (n.l[i] <= co.owed(address(_tok(t))) && bal == 0) gBookings[i] -= 1;
        _attrMonotone();
    }

    /// The spender the majority allowed draws on the wallet, as the allowance permits.
    function spendAllowance(uint8 t, uint96 amt) external {
        MockERC20 tk = _tok(t);
        uint256 room = tk.allowance(address(w), SPENDER);
        uint256 bal = tk.balanceOf(address(w));
        uint256 v = bound(amt, 0, room < bal ? room : bal);
        if (v == 0) return;
        vm.prank(SPENDER);
        tk.transferFrom(address(w), SPENDER, v);
        gWalletOut[t % 2] += v;
    }

    // ---- posting ----

    function postSpend(uint256 who, uint8 t, uint96 amt) external {
        (address p, bool byManager) = _poster(who);
        if (p == address(0)) return;
        // mostly within the capital, sometimes beyond it
        uint256 bal = _tok(t).balanceOf(address(w));
        amt = uint96(amt % (bal + bal / 4 + 1));
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(address(w), 0, abi.encodeCall(ChelekWallet.pay, (address(_tok(t)), PAYEE, amt)));
        Snap memory s = _snap();
        vm.prank(p);
        uint256 id = co.propose(0, calls, address(0), 0, new Chelek.Issue[](0), 0);
        _still(s);
        assertEq(id, props.length);
        props.push(P(0, t, amt, 0, address(0), 0, address(0), byManager, _epoch()));
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertFalse(structural);
    }

    function postContribution(uint256 who, uint8 t, uint64 share) external {
        (address p, bool byManager) = _poster(who);
        if (p == address(0)) return;
        share = uint64(bound(share, 1, 1e12));
        Snap memory s = _snap();
        vm.prank(p);
        uint256 id = co.propose(0, new Chelek.Call[](0), address(_tok(t)), share, new Chelek.Issue[](0), 0);
        _still(s);
        assertEq(id, props.length);
        props.push(P(1, t, 0, share, address(0), 0, address(0), byManager, _epoch()));
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertFalse(structural);
    }

    function postIssue(uint256 who, uint256 newIdx, uint8 seats, bool priced, uint96 amount, uint8 t) external {
        (address p, bool byManager) = _poster(who);
        if (p == address(0)) return;
        if (byManager) {
            // a manager may not post a structural act: witnessed and refused
            Chelek.Issue[] memory is_ = new Chelek.Issue[](1);
            is_[0] = Chelek.Issue(_actor(newIdx), fundingOf[_actor(newIdx)], 1, 0);
            vm.prank(p);
            vm.expectRevert(Chelek.ManagerStructural.selector);
            co.propose(0, new Chelek.Call[](0), address(_tok(t)), 0, is_, 0);
            return;
        }
        address h = _actor(newIdx);
        // a gift writes its holder as its payer and anyone fires it; any other issue is gated
        address payer = !priced && amount & 3 != 0 ? h : fundingOf[h];
        uint256 n = 1 + seats % 5;
        uint256 amt = priced ? bound(amount, 1, 1e18) : 0;
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(h, payer, n, amt);
        Snap memory s = _snap();
        vm.prank(p);
        uint256 id = co.propose(0, new Chelek.Call[](0), address(_tok(t)), 0, issue, 0);
        _still(s);
        assertEq(id, props.length);
        props.push(P(2, t, amt, 0, h, n, payer, false, _epoch()));
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural);
        assertEq(co.seatsAtPosting(id), co.seatCount());
    }

    function postStructural(uint256 who, uint8 kind, uint8 t, uint16 bps, uint96 cap, uint32 period, uint96 amt)
        external
    {
        (address p, bool byManager) = _poster(who);
        if (p == address(0) || byManager) return;
        kind = kind % 5;
        if (kind == 4 && !closeAllowed) kind = 1;
        Chelek.Call[] memory calls = new Chelek.Call[](kind == 4 ? 2 : 1);
        if (kind == 0) {
            bps = uint16(bound(bps, 0, 10000));
            period = uint32(bound(period, 1, 30 days));
            calls[0] = Chelek.Call(
                address(co), 0, abi.encodeCall(Chelek.setRetention, (address(_tok(t)), bps, uint256(cap), period))
            );
        } else if (kind == 1) {
            calls[0] = Chelek.Call(address(w), 0, abi.encodeCall(ChelekWallet.allow, (address(_tok(t)), SPENDER, amt)));
        } else if (kind == 2) {
            string[] memory tags = new string[](1);
            tags[0] = "ops";
            calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.appoint, (MANAGER, tags)));
        } else if (kind == 3) {
            uint256[40] memory mask = _mask(t % 2 == 0);
            uint256 window_ = 3600 + (uint256(period) % 86400);
            calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setSchedule, (window_, uint256(bps) % 10080, mask)));
        } else {
            // the vessel's last act: its record handed on at the succession book (no code here:
            // the call lands on nothing) and the pointer aimed
            calls[0] = Chelek.Call(SUCCESSION, 0, abi.encodeWithSignature("declare(address)", NEXT));
            calls[1] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setSuccessor, (NEXT)));
        }
        Snap memory s = _snap();
        vm.prank(p);
        uint256 id = co.propose(0, calls, address(0), 0, new Chelek.Issue[](0), 0);
        _still(s);
        assertEq(id, props.length);
        props.push(P(3, t, amt, 0, address(0), kind, address(0), false, _epoch()));
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural);
    }

    function _mask(bool office) internal pure returns (uint256[40] memory m) {
        if (office) {
            for (uint256 d = 0; d < 5; d++) {
                for (uint256 i = d * 1440 + 9 * 60; i < d * 1440 + 17 * 60; i++) {
                    m[i / 256] |= uint256(1) << (i % 256);
                }
            }
        } else {
            for (uint256 k = 0; k < 39; k++) {
                m[k] = type(uint256).max;
            }
            m[39] = (uint256(1) << 96) - 1;
        }
    }

    // ---- speaking ----

    function affirm(uint256 seed, uint256 who) external {
        (bool ok, uint256 id) = _pendingLive(seed);
        if (!ok) return;
        address h = _actor(who);
        if (!co.holds(h) || co.hasAffirmed(id, h)) return;
        Snap memory s = _snap();
        vm.prank(h);
        co.affirm(id);
        _still(s);
        assertTrue(co.hasAffirmed(id, h));
    }

    /// One objection kills inside the window; from the deadline second on
    /// none is admitted, and a finalized act takes neither an objection nor
    /// an affirmation.
    function object(uint256 seed, uint256 who) external {
        // now and then a finalized act is picked as well; otherwise a pending one, as ever
        (bool ok, uint256 id) = seed >> 200 & 3 == 0 ? _openLive(seed) : _pendingLive(seed);
        if (!ok) return;
        address h = _actor(who);
        if (!co.holds(h)) return;
        (, Chelek.State st0,,,,,,,,,) = co.proposalOf(id);
        if (st0 == Chelek.State.Final) {
            Snap memory s0 = _snap();
            vm.prank(h);
            vm.expectRevert(Chelek.NotPending.selector);
            co.object(id);
            if (!co.hasAffirmed(id, h)) {
                vm.prank(h);
                vm.expectRevert(Chelek.NotPending.selector);
                co.affirm(id);
            }
            _still(s0);
            nFinalUnmoved++;
            return;
        }
        (,,, uint256 deadline,,,,,,,) = co.proposalOf(id);
        bool late = vm.getBlockTimestamp() >= deadline;
        Snap memory s = _snap();
        vm.prank(h);
        if (late) {
            vm.expectRevert(Chelek.AfterDeadline.selector);
            co.object(id);
            _still(s);
            (, Chelek.State st,,,,,,,,,) = co.proposalOf(id);
            assertTrue(st == Chelek.State.Pending, "a refused objection changed the state");
            nObjectAfterDeadline++;
            return;
        }
        co.object(id);
        _still(s);
        gState[id] = 2;
        nObjected++;
    }

    /// Passage without execution, at one of the gate's moments: a success
    /// met every condition of passage and stands an issue alone; a refusal
    /// changed nothing.
    function finalize(uint256 seed, uint8 when) external {
        (bool ok, uint256 id) = seed >> 128 & 1 == 1 ? _pendingIssue(seed) : (false, 0);
        if (!ok) (ok, id) = _pendingLive(seed);
        if (!ok) return;
        _finalizeId(id, when, _actor(seed >> 8));
    }

    function _finalizeId(uint256 id, uint8 when, address by) internal {
        P memory p = props[id];
        (,, bool structural, uint256 deadline, uint256 expiry,,,,,,) = co.proposalOf(id);
        uint256 now_ = vm.getBlockTimestamp();
        uint256 target = now_;
        when = when % 8; // now 2, deadline 3, mid 1, expiry 1, after 1
        if (when < 2) target = now_;
        else if (when < 5) target = deadline;
        else if (when == 5) target = (deadline + expiry) / 2;
        else if (when == 6) target = expiry;
        else target = expiry + 1;
        if (target > now_) {
            vm.warp(target);
            now_ = target;
        }
        (,,,,,,,,,, uint256 aff) = co.proposalOf(id);
        uint256 seatCount = co.seatCount();
        (bool mActive, uint32 mEpoch,) = co.managerOf(MANAGER);
        uint256 standingBefore = co.standing();
        Snap memory s = _snap();
        vm.prank(by); // anyone
        try co.finalize(id) {
            assertGe(now_, deadline, "finalized before the deadline");
            assertLe(now_, expiry, "finalized after the expiry");
            if (structural) assertGt(2 * aff, seatCount, "finalized without a majority");
            if (p.byManager) assertTrue(mActive && mEpoch == p.epoch, "finalized under a gone manager");
            if (p.kind == 2) {
                assertEq(co.seatsAtPosting(id), seatCount, "an issue finalized against another table");
                assertEq(standingBefore, 0, "two issues standing");
                assertEq(co.standing(), id + 1, "the finalized issue does not stand");
            } else {
                assertEq(co.standing(), standingBefore, "an act without an issue moved the stand");
            }
            (, Chelek.State st,,,,,,,,,) = co.proposalOf(id);
            assertTrue(st == Chelek.State.Final);
            _still(s);
            gState[id] = 3;
            everFinal[id] = true;
            nFinalized++;
        } catch (bytes memory err) {
            (, Chelek.State st,,,,,,,,,) = co.proposalOf(id);
            assertTrue(st == Chelek.State.Pending, "a refused finalization changed the state");
            assertEq(co.standing(), standingBefore, "a refused finalization moved the stand");
            _still(s);
            nFinalizeRefused++;
            reasons[bytes4(err)]++;
            if (bytes4(err) == Chelek.Held.selector) nHeldIssue++;
        }
    }

    function consent(uint256 seed, uint256 who) external {
        (bool ok, uint256 id) = _openLive(seed); // a payer speaks to a pending act or a finalized one
        if (!ok) return;
        address payer = who % 2 == 0 ? props[id].payer : _actor(who);
        if (payer == address(0)) return;
        vm.prank(payer);
        co.consentIssue(id);
        assertTrue(co.issueConsented(id, payer));
    }

    function dismiss(uint256 who) external {
        address h = _actor(who);
        if (!co.holds(h)) return;
        vm.prank(h);
        co.dismiss(MANAGER);
        (bool active,,) = co.managerOf(MANAGER);
        assertFalse(active);
    }

    // ---- executing ----

    /// Executes a pending act at one of the gate's moments; asserts that a
    /// success satisfied every condition of the gate and moved exactly what
    /// the act said, and that a refusal moved nothing.
    function execute(uint256 seed, uint8 when, bool prepare) external {
        if (_closed()) {
            // the closed vessel performs no act, whatever its state
            uint256 n = co.proposalCount();
            vm.prank(STRANGER);
            vm.expectRevert(Chelek.Closed.selector);
            co.executeProposal(n == 0 ? 0 : seed % n);
            nClosedRefusals++;
            return;
        }
        (bool ok, uint256 id) = _openLive(seed);
        if (!ok) return;
        P memory p = props[id];
        (, Chelek.State stBefore, bool structural, uint256 deadline, uint256 expiry,,,,,, uint256 aff) =
            co.proposalOf(id);
        uint256 now_ = vm.getBlockTimestamp();
        uint256 target = now_;
        when = when % 10; // now 2, deadline 3, mid 3, expiry 1, after 1
        if (when < 2) target = now_;
        else if (when < 5) target = deadline;
        else if (when < 8) target = (deadline + expiry) / 2;
        else if (when == 8) target = expiry;
        else target = expiry + 1;
        if (target > now_) {
            vm.warp(target);
            now_ = target;
        }
        if (prepare) _prepare(id, p);
        (,,,,,,,,,, aff) = co.proposalOf(id);
        uint256 seatCount = co.seatCount();
        (bool mActive, uint32 mEpoch,) = co.managerOf(MANAGER);
        // a gated issue is fired by its payer most of the time, by a stranger now and then
        address firer = _gated(p) && seed >> 200 & 3 != 0 ? p.payer : STRANGER;
        uint256 standingBefore = co.standing();
        Snap memory s = _snap();
        uint256 owedBefore = co.owed(address(_tok(p.t)));
        vm.prank(firer);
        try co.executeProposal(id) {
            // the gate
            assertLe(now_, expiry, "after expiry");
            if (stBefore == Chelek.State.Pending) {
                if (now_ < deadline) {
                    assertEq(aff, seatCount, "before deadline without unanimity");
                    assertEq(standingBefore, 0, "ahead of its window while an issue stands");
                }
                if (structural) assertGt(2 * aff, seatCount, "structural without majority");
                if (p.byManager) assertTrue(mActive && mEpoch == p.epoch, "manager gone");
            } else {
                nExecutedFinal++;
            }
            if (p.kind == 2) {
                assertTrue(standingBefore == 0 || standingBefore == id + 1, "an issue minted beside a standing one");
                if (_gated(p)) {
                    assertEq(firer, p.payer, "a gated issue fired by another");
                    assertEq(co.seatsAtPosting(id), seatCount, "a gated issue against another table");
                    nGatedExecuted++;
                } else {
                    nUngatedExecuted++;
                }
                assertEq(co.standing(), 0, "the stand outlived its issue");
            }
            (, Chelek.State st,,,,,,,,,) = co.proposalOf(id);
            assertTrue(st == Chelek.State.Executed);
            gState[id] = 1;
            nExecuted++;
            _settle(p, s, owedBefore, seatCount);
        } catch (bytes memory err) {
            (, Chelek.State st,,,,,,,,,) = co.proposalOf(id);
            assertTrue(st == stBefore, "a refusal changed the state");
            assertEq(co.standing(), standingBefore, "a refusal moved the stand");
            _still(s);
            nRefused++;
            bytes4 e = bytes4(err);
            reasons[e]++;
            if (e == Chelek.Held.selector) nHeldIssue++;
            if (e == Chelek.BeforeDeadline.selector && aff == seatCount && standingBefore != 0) nHeldUnanimity++;
            if (e == Chelek.AfterExpiry.selector && stBefore == Chelek.State.Final) nFinalLapsed++;
            if (e == Chelek.NotPayer.selector) {
                assertTrue(_gated(p) && firer != p.payer, "NotPayer on an ungated act or its payer");
                nNotPayer++;
            }
        }
        _noteHolders();
        _attrMonotone();
    }

    /// Funds what the act needs: every holder's wallet for a contribution,
    /// the payer's wallet and word for a priced issue.
    function _prepare(uint256 id, P memory p) internal {
        MockERC20 tk = _tok(p.t);
        if (p.kind == 1) {
            address[] memory hs = co.holders();
            for (uint256 i = 0; i < hs.length; i++) {
                address f = fundingOf[hs[i]];
                if (f == address(0)) {
                    f = address(uint160(hs[i]) + 0xF000);
                    fundingOf[hs[i]] = f;
                }
                (,, bool acc) = co.bindingOf(hs[i]);
                if (!acc) {
                    vm.prank(hs[i]);
                    co.bindWallet(f, address(0));
                    vm.prank(f);
                    co.acceptFunding(hs[i]);
                }
                uint256 need = p.share * co.seatsOf(hs[i]);
                tk.mint(f, need);
                vm.prank(f);
                tk.approve(address(w), type(uint256).max);
            }
        } else if (p.kind == 2 && p.amt != 0) {
            tk.mint(p.payer, p.amt);
            vm.prank(p.payer);
            tk.approve(address(w), type(uint256).max);
            if (!co.issueConsented(id, p.payer)) {
                vm.prank(p.payer);
                co.consentIssue(id);
            }
        }
    }

    /// What an executed act moved, exactly.
    function _settle(P memory p, Snap memory s, uint256 owedBefore, uint256 seatsBefore) internal {
        uint256 i = p.t % 2;
        Snap memory n = _snap();
        uint256 j = 1 - i;
        assertEq(n.l[j], s.l[j], "other token's ledger");
        assertEq(n.wb[j], s.wb[j], "other token's wallet");
        if (p.kind == 0) {
            // the pre-booking crossed the retention, then the wallet paid
            uint256 arrival = s.l[i] > owedBefore ? s.l[i] - owedBefore : 0;
            uint256 r = s.l[i] - n.l[i];
            assertLe(r, arrival * _bps(p.t) / 10000, "retention over bps");
            assertEq(n.wb[i] + p.amt, s.wb[i] + r, "spend paid exactly");
            assertEq(toks[i].balanceOf(PAYEE) >= p.amt, true);
            if (arrival != 0) gBookings[i] += 1;
            gRetained[i] += r;
            gWalletOut[i] += p.amt;
            nExecutedByKind0++;
        } else if (p.kind == 1) {
            uint256 pulled = p.share * seatsBefore;
            assertEq(n.wb[i], s.wb[i] + pulled, "contribution pulled share x seats");
            assertEq(n.l[i], s.l[i], "ledger still at a contribution");
            gWalletIn[i] += pulled;
            nExecutedByKind1++;
        } else if (p.kind == 2) {
            assertEq(n.wb[i], s.wb[i] + p.amt, "issue pulled the price");
            assertEq(n.l[i], s.l[i], "ledger still at an issue");
            assertEq(co.seatCount(), seatsBefore + p.seats, "issue minted");
            gWalletIn[i] += p.amt;
            gMinted += p.seats;
            nExecutedByKind2++;
        } else {
            assertEq(n.wb[i], s.wb[i], "wallet still at a structural act");
            assertEq(n.l[i], s.l[i], "ledger still at a structural act");
            if (p.seats == 4) assertEq(co.successor(), NEXT, "the last act aimed no pointer");
            nExecutedByKind3++;
        }
        assertEq(n.c[i], s.c[i], "company moved");
    }
}

contract ChelekStateful is ChelekBase {
    Chelek internal co;
    StatefulHandler internal h;
    MockERC20 internal tok2;
    address[] internal actors;

    function setUp() public {
        setUpBase();
        vm.chainId(1);
        co = foundDefault();
        tok2 = new MockERC20();
        actors.push(A);
        actors.push(B);
        actors.push(C);
        actors.push(address(0xD1));
        actors.push(address(0xD2));
        actors.push(address(0xD3));
        h = new StatefulHandler(co, tok, tok2, actors);
        targetContract(address(h));
        bytes4[] memory sel = new bytes4[](23);
        sel[0] = h.arrive.selector;
        sel[1] = h.book.selector;
        sel[2] = h.inject.selector;
        sel[3] = h.stray.selector;
        sel[4] = h.rescue.selector;
        sel[5] = h.warp.selector;
        sel[6] = h.transfer.selector;
        sel[7] = h.withdraw.selector;
        sel[8] = h.sweep.selector;
        sel[9] = h.spendAllowance.selector;
        sel[10] = h.postSpend.selector;
        sel[11] = h.postContribution.selector;
        sel[12] = h.postIssue.selector;
        sel[13] = h.postStructural.selector;
        sel[14] = h.affirm.selector;
        sel[15] = h.object.selector;
        sel[16] = h.consent.selector;
        sel[17] = h.dismiss.selector;
        sel[18] = h.execute.selector;
        sel[19] = h.transferFrom.selector;
        sel[20] = h.finalize.selector;
        sel[21] = h.allowClose.selector;
        sel[22] = h.pressStanding.selector;
        targetSelector(FuzzSelector({addr: address(h), selectors: sel}));
    }

    function _toks(uint256 i) internal view returns (MockERC20) {
        return i == 0 ? tok : tok2;
    }

    /// The registry: seats sum to the count, the list has no duplicates and
    /// every listed address holds, nobody off the list holds, and the count
    /// is the founding's plus what issues minted.
    function invariant_registry() public view {
        address[] memory hs = co.holders();
        uint256 sum;
        for (uint256 i = 0; i < hs.length; i++) {
            assertTrue(co.holds(hs[i]));
            sum += co.seatsOf(hs[i]);
            for (uint256 j = 0; j < i; j++) {
                assertTrue(hs[i] != hs[j]);
            }
        }
        assertEq(sum, co.seatCount());
        assertEq(co.seatCount(), 20 + h.gMinted());
        uint256 n = h.everHeldCount();
        for (uint256 i = 0; i < n; i++) {
            address e = h.everHeld(i);
            bool listed;
            for (uint256 j = 0; j < hs.length; j++) {
                if (hs[j] == e) listed = true;
            }
            assertEq(listed, co.seatsOf(e) != 0);
        }
    }

    /// Owed never exceeds the ledger; the claims of everyone who ever held
    /// never exceed owed, and fall short of it only by the floored dust.
    function invariant_owedCoveredAndAttributed() public view {
        uint256 n = h.everHeldCount();
        for (uint256 t = 0; t < 2; t++) {
            MockERC20 tk = _toks(t);
            uint256 owed = co.owed(address(tk));
            assertLe(owed, tk.balanceOf(co.ledger()));
            uint256 sum;
            for (uint256 i = 0; i < n; i++) {
                sum += co.attributed(h.everHeld(i), address(tk));
            }
            assertLe(sum, owed);
            assertLe(owed - sum, h.gBookings(t) + h.gClaims(t) + n + 2);
        }
    }

    /// The four exits and no fifth: the ledger holds what arrived less what
    /// claims and the retention took out; the wallet holds what was pulled,
    /// given and retained less what spends, sweeps and the spender took out;
    /// the company's own address holds strays alone.
    function invariant_exits() public view {
        for (uint256 t = 0; t < 2; t++) {
            MockERC20 tk = _toks(t);
            assertEq(tk.balanceOf(co.ledger()), h.gArrived(t) - h.gWithdrawn(t) - h.gRetained(t));
            assertEq(tk.balanceOf(co.wallet()), h.gWalletIn(t) + h.gRetained(t) - h.gWalletOut(t));
            assertEq(tk.balanceOf(address(co)), h.gStray(t));
        }
    }

    /// No phase is left raised between transactions.
    function invariant_phasesDown() public view {
        assertFalse(co.pulling());
        assertFalse(co.paying());
    }

    /// The organs stay bound to the company and carry the standard's code.
    function invariant_organs() public view {
        assertEq(ChelekWallet(co.wallet()).company(), address(co));
        assertEq(ChelekLedger(co.ledger()).company(), address(co));
        assertEq(co.wallet().codehash, logic.WALLET_CODEHASH());
        assertEq(co.ledger().codehash, logic.LEDGER_CODEHASH());
    }

    /// Every act is in the state the play left it: executed once, or
    /// objected, or finalized, or pending; and an act once finalized is
    /// never objected to afterwards.
    function invariant_proposalStates() public view {
        uint256 n = co.proposalCount();
        assertEq(n, h.propCount());
        for (uint256 id = 0; id < n; id++) {
            (, Chelek.State st,, uint256 deadline, uint256 expiry,,,,,,) = co.proposalOf(id);
            assertLt(deadline, expiry);
            uint8 g = h.gState(id);
            if (g == 1) assertTrue(st == Chelek.State.Executed);
            else if (g == 2) assertTrue(st == Chelek.State.Objected);
            else if (g == 3) assertTrue(st == Chelek.State.Final);
            else assertTrue(st == Chelek.State.Pending);
            if (h.everFinal(id)) assertTrue(st == Chelek.State.Final || st == Chelek.State.Executed, "a finalized act unmade");
        }
    }

    /// While a finalized issue stands, the seat count is the one it was
    /// posted and finalized against, and no other issue is finalized.
    function invariant_standingHoldsTheCount() public view {
        uint256 s = co.standing();
        if (s == 0) return;
        (, Chelek.State st,,, uint256 expiry,,,,,,) = co.proposalOf(s - 1);
        assertTrue(st == Chelek.State.Final, "a standing act not finalized");
        assertLe(vm.getBlockTimestamp(), expiry);
        assertEq(co.seatCount(), co.seatsAtPosting(s - 1), "the seat count moved under a standing issue");
        assertEq(co.issueOf(s - 1).length, 1);
    }

    /// A zero-price issue once finalized fires inside its expiry: by its
    /// payer where it is gated, by anyone where it is a gift (tried on a
    /// copy of the state, which is then put back). The closed vessel is the
    /// exception the closure makes: it performs no act at all.
    function invariant_zeroPriceFinalIssueFires() public {
        uint256 s = co.standing();
        if (s == 0 || co.successor() != address(0)) return;
        Chelek.Issue[] memory is_ = co.issueOf(s - 1);
        if (is_[0].amount != 0) return;
        uint256 snap = vm.snapshotState();
        address firer = is_[0].payer != is_[0].holder ? is_[0].payer : address(0xF2);
        uint256 count = co.seatCount();
        vm.prank(firer);
        co.executeProposal(s - 1);
        assertEq(co.seatCount(), count + is_[0].seats);
        assertEq(co.standing(), 0);
        vm.revertToState(snap);
    }

    /// The vessel's last act (the record handed on, the pointer aimed) from
    /// any state the play reached: posted by a holder, affirmed by every
    /// seat, it executes once its window is out; and from then on nothing is
    /// posted or performed while booking, claims and the sweep go on. Tried
    /// on a copy of the state, which is then put back.
    function invariant_lastActAlwaysPasses() public {
        if (co.successor() != address(0)) return;
        uint256 snap = vm.snapshotState();
        uint256 t0 = vm.getBlockTimestamp();
        address[] memory hs = co.holders();
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(h.SUCCESSION(), 0, abi.encodeWithSignature("declare(address)", h.NEXT()));
        calls[1] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setSuccessor, (h.NEXT())));
        vm.prank(hs[0]);
        uint256 id = co.propose(0, calls, address(0), 0, new Chelek.Issue[](0), 0);
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            co.affirm(id);
        }
        (,,, uint256 deadline,,,,,,,) = co.proposalOf(id);
        if (vm.getBlockTimestamp() < deadline) vm.warp(deadline);
        co.executeProposal(id);
        assertEq(co.successor(), h.NEXT());
        vm.prank(hs[0]);
        vm.expectRevert(Chelek.Closed.selector);
        co.propose(0, calls, address(0), 0, new Chelek.Issue[](0), 0);
        vm.expectRevert(Chelek.Closed.selector);
        co.executeProposal(id);
        tok.mint(co.ledger(), 1e18);
        co.book(address(tok));
        co.withdrawFor(hs[0], address(tok));
        ChelekWallet cw = ChelekWallet(co.wallet());
        vm.prank(hs[0]);
        cw.sweep(address(tok));
        vm.revertToState(snap);
        vm.warp(t0);
    }

    /// The retention never holds more than its cap in a period.
    function invariant_retentionUnderCap() public view {
        for (uint256 t = 0; t < 2; t++) {
            (, uint256 cap,,, uint256 retained) = co.retention(address(_toks(t)));
            if (cap != 0) assertLe(retained, cap);
        }
    }

    /// The schedule stays a schedule.
    function invariant_schedule() public view {
        assertGe(co.window(), 1);
        (,, uint256 watched) = co.schedule();
        assertGt(watched, 0);
    }

    /// A long play from one seed, the invariants read every twenty steps and
    /// the coverage asserted at the end: every kind of act executed, some
    /// refused, some objected, claims taken in slices.
    function _longPlay(uint256 seed, uint256 steps) internal {
        for (uint256 i = 0; i < steps; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, i)));
            uint256 r2 = uint256(keccak256(abi.encode(r)));
            // weighted: executions and affirmations outnumber postings
            if (i == steps * 3 / 4) h.allowClose();
            uint8[40] memory slots = [
                0, 0, 1, 1, 2, 3, 4, 5, 5, 6, 6, 7, 7, 7, 8, 9, 10, 11, 12, 12, 12, 13, 14, 14, 14, 14, 15, 15, 16, 17, 18,
                18, 18, 18, 18, 18, 19, 19, 19, 20
            ];
            uint256 a = slots[r % 40];
            if (a == 0) h.arrive(uint8(r2), uint96(r2 >> 8) % 1e21);
            else if (a == 1) h.book(uint8(r2));
            else if (a == 2) h.inject(uint8(r2), uint96(r2 >> 8) % 1e21);
            else if (a == 3) h.stray(uint8(r2), uint96(r2 >> 8) % 1e18);
            else if (a == 4) h.rescue(uint8(r2));
            else if (a == 5) h.warp(uint32(r2));
            else if (a == 6) {
                // the holder's own move and the operator's, the same seats either way
                if (r2 >> 250 & 1 == 1) h.transferFrom(r2, r2 >> 8, r2 >> 16, r2 >> 24);
                else h.transfer(r2, r2 >> 8, r2 >> 16);
            }
            else if (a == 7) h.withdraw(r2, uint8(r2 >> 8), uint8(r2 >> 16));
            else if (a == 8) h.sweep(r2, uint8(r2 >> 8));
            else if (a == 9) h.spendAllowance(uint8(r2), uint96(r2 >> 8));
            else if (a == 10) h.postSpend(r2, uint8(r2 >> 8), uint96(r2 >> 16) % 1e20);
            else if (a == 11) h.postContribution(r2, uint8(r2 >> 8), uint64(r2 >> 16));
            else if (a == 12) h.postIssue(r2, r2 >> 8, uint8(r2 >> 16), r2 >> 24 & 1 == 1, uint96(r2 >> 32), uint8(r2 >> 40));
            else if (a == 13) {
                h.postStructural(
                    r2, uint8(r2 >> 8), uint8(r2 >> 16), uint16(r2 >> 24), uint96(r2 >> 40) % 1e20, uint32(r2 >> 136), uint96(r2 >> 168) % 1e20
                );
            } else if (a == 14) {
                // affirmations come in bunches, so that majorities and unanimities are reached
                if (r2 & 1 == 1) {
                    for (uint256 k = 0; k < 6; k++) {
                        h.affirm(r2, k);
                    }
                } else {
                    h.affirm(r2, r2 >> 8);
                    h.affirm(r2, r2 >> 16);
                    h.affirm(r2, r2 >> 24);
                }
            } else if (a == 15) {
                if (r2 & 3 == 0) h.object(r2, r2 >> 8);
            } else if (a == 16) h.consent(r2, r2 >> 8);
            else if (a == 17) h.dismiss(r2);
            else if (a == 19) h.finalize(r2, uint8(r2 >> 8));
            else if (a == 20) h.pressStanding(r2);
            else h.execute(r2, uint8(r2 >> 8), r2 >> 16 & 3 != 0);
            if (i % 50 == 49) {
                invariant_registry();
                invariant_owedCoveredAndAttributed();
                invariant_exits();
                invariant_phasesDown();
                invariant_organs();
                invariant_proposalStates();
                invariant_retentionUnderCap();
                invariant_schedule();
                invariant_standingHoldsTheCount();
                invariant_zeroPriceFinalIssueFires();
                invariant_lastActAlwaysPasses();
            }
        }
    }

    /// The play's close: the vessel's last act passes for real where the
    /// play has not passed one, then a tail of play at the closed vessel,
    /// where every posting and execution is refused and the money still
    /// arrives, books, is claimed and swept.
    function _closeAndPlayOn(uint256 seed, uint256 steps) internal {
        if (co.successor() == address(0)) {
            address[] memory hs = co.holders();
            Chelek.Call[] memory calls = new Chelek.Call[](2);
            calls[0] = Chelek.Call(h.SUCCESSION(), 0, abi.encodeWithSignature("declare(address)", h.NEXT()));
            calls[1] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setSuccessor, (h.NEXT())));
            vm.prank(hs[0]);
            uint256 id = co.propose(0, calls, address(0), 0, new Chelek.Issue[](0), 0);
            for (uint256 i = 0; i < hs.length; i++) {
                vm.prank(hs[i]);
                co.affirm(id);
            }
            (,,, uint256 deadline,,,,,,,) = co.proposalOf(id);
            if (vm.getBlockTimestamp() < deadline) vm.warp(deadline);
            co.executeProposal(id);
        }
        assertEq(co.successor(), h.NEXT());
        for (uint256 i = 0; i < steps; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, "closed", i)));
            uint256 r2 = uint256(keccak256(abi.encode(r)));
            uint256 a = r % 9;
            if (a == 0) h.arrive(uint8(r2), uint96(r2 >> 8) % 1e21);
            else if (a == 1) h.book(uint8(r2));
            else if (a == 2) h.withdraw(r2, uint8(r2 >> 8), uint8(r2 >> 16));
            else if (a == 3) h.sweep(r2, uint8(r2 >> 8));
            else if (a == 4) h.transfer(r2, r2 >> 8, r2 >> 16);
            else if (a == 5) h.postSpend(r2, uint8(r2 >> 8), uint96(r2 >> 16) % 1e20);
            else if (a == 6) h.execute(r2, uint8(r2 >> 8), true);
            else if (a == 7) h.inject(uint8(r2), uint96(r2 >> 8) % 1e21);
            else h.warp(uint32(r2));
        }
        invariant_registry();
        invariant_owedCoveredAndAttributed();
        invariant_exits();
        invariant_phasesDown();
    }

    function _assertCoverage() internal view {
        console2.log("executed/refused/objected", h.nExecuted(), h.nRefused(), h.nObjected());
        console2.log("spend/contribution/issue", h.nExecutedByKind0(), h.nExecutedByKind1(), h.nExecutedByKind2());
        console2.log("structural/slices/everHeld", h.nExecutedByKind3(), h.nSlices(), h.everHeldCount());
        console2.log("BeforeDeadline/AfterExpiry/NoMajority", h.reasons(Chelek.BeforeDeadline.selector), h.reasons(Chelek.AfterExpiry.selector), h.reasons(Chelek.NoMajority.selector));
        console2.log("NotPayer/PullFailed/CallFailed", h.reasons(Chelek.NotPayer.selector), h.reasons(Chelek.PullFailed.selector), h.reasons(Chelek.CallFailed.selector));
        console2.log("ManagerGone/SeatsChanged/wPull", h.reasons(Chelek.ManagerGone.selector), h.reasons(Chelek.SeatsChanged.selector), h.reasons(ChelekWallet.PullFailed.selector));
        assertGt(h.nExecutedByKind0(), 0, "no spend executed");
        assertGt(h.nExecutedByKind1(), 0, "no contribution executed");
        assertGt(h.nExecutedByKind2(), 0, "no issue executed");
        assertGt(h.nExecutedByKind3(), 0, "no structural act executed");
        assertGt(h.nRefused(), 0, "nothing refused");
        assertGt(h.nObjected(), 0, "nothing objected");
        assertGt(h.nSlices(), 0, "no slice");
        assertGt(h.everHeldCount(), 3, "no new holder");
        assertGt(h.nMovedByOperator(), 0, "no seat moved by an operator");
        console2.log("objectAfterDeadline/finalized/finalizeRefused", h.nObjectAfterDeadline(), h.nFinalized(), h.nFinalizeRefused());
        console2.log("executedFinal/finalLapsed/heldIssue", h.nExecutedFinal(), h.nFinalLapsed(), h.nHeldIssue());
        console2.log("heldUnanimity/gated/ungated", h.nHeldUnanimity(), h.nGatedExecuted(), h.nUngatedExecuted());
        console2.log("notPayer/closedRefusals/afterClosure", h.nNotPayer(), h.nClosedRefusals(), h.nAfterClosure());
        console2.log("finalUnmoved", h.nFinalUnmoved());
        assertGt(h.nObjectAfterDeadline(), 0, "no objection refused after the deadline");
        assertGt(h.nFinalized(), 0, "nothing finalized");
        assertGt(h.nExecutedFinal(), 0, "no finalized act executed");
        assertGt(h.nFinalLapsed(), 0, "no finalized act lapsed");
        assertGt(h.nHeldIssue(), 0, "no issue held by a standing one");
        assertGt(h.nHeldUnanimity(), 0, "no unanimity held by a standing issue");
        assertGt(h.nGatedExecuted(), 0, "no gated issue executed");
        assertGt(h.nUngatedExecuted(), 0, "no gift executed");
        assertGt(h.nNotPayer(), 0, "no gated issue refused to a stranger");
        assertGt(h.nClosedRefusals(), 0, "nothing refused at the closed vessel");
        assertGt(h.nAfterClosure(), 0, "no money moved at the closed vessel");
        assertGt(h.nFinalUnmoved(), 0, "no objection put to a finalized act");
    }

    function test_longPlay_seed1() public {
        _longPlay(1, 700);
        _closeAndPlayOn(1, 80);
        _assertCoverage();
    }

    function test_longPlay_seed2() public {
        _longPlay(2, 700);
        _closeAndPlayOn(2, 80);
        _assertCoverage();
    }

    function test_longPlay_seed3() public {
        _longPlay(3, 700);
        _closeAndPlayOn(3, 80);
        _assertCoverage();
    }

    /// Any seed, a shorter play: the invariants alone.
    function testFuzz_play(uint256 seed) public {
        _longPlay(seed, 200);
    }

    /// Coverage: what the play reached, printed after each run for the record.
    function afterInvariant() public view {
        console2.log(
            "executed/refused/objected/slices", h.nExecuted(), h.nRefused(), h.nObjected()
        );
        console2.log("spend/contribution/issue", h.nExecutedByKind0(), h.nExecutedByKind1(), h.nExecutedByKind2());
        console2.log("structural", h.nExecutedByKind3());
        console2.log("proposals/slices/everHeld", h.propCount(), h.nSlices(), h.everHeldCount());
    }
}
