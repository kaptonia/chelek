// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test, console2} from "forge-std/Test.sol";
import {BookBase, ProposalsRead} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {MockERC20} from "./MockERC20.sol";

/// A foreign contract that answers every call.
contract F3Sink {
    fallback() external payable {}
}

/// FUZZ seat, round 3: a play centred on seats moving while proposals live.
/// The handler keeps a full model of the registry (seats, the seat count,
/// every allowance, every operator's hold), of the proposals (state,
/// affirmers, the gate's clock, the finalized issue standing alone), of the
/// money (the wallet, the ledger, what is owed, every holder's attribution
/// in units of 2^-40) and predicts every call exactly: whether it lands and,
/// where it is refused, by which error. Seats move by the holder's own
/// `transferSeats`, by an operator's `transferSeatsFrom` within an allowance
/// (two plain operators and the holders themselves), by an operator's
/// release of what it holds, and through the book's `sell` into standing
/// bids; proposals are posted, affirmed, objected to (inside the window
/// alone), consented to, finalized and fired at random moments of their
/// windows; late in the play the vessel's last act may close it, after
/// which nothing is posted or performed and the money goes on. A mismatch
/// is counted, never reverted, so that the invariant runner sees it
/// whatever its revert setting.
contract F3Handler is Test, ProposalsRead {
    uint256 internal constant SCALE = 1 << 40;
    uint256 internal constant W = 3600;

    Chelek public co;
    ChelekBook public book;
    MockERC20 public tok;
    address public wallet;
    address public ledger;
    F3Sink public sink;

    address[] public actors;
    address[] public ops; // operators that call transferSeatsFrom directly
    address public constant MANAGER = address(0x11A);
    address public constant PAYEE = address(0xCAFE);
    address public constant OUTP = address(0x7777); // where sales are paid
    address public constant STRANGER = address(0xF1);
    address public constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;

    // ---- the model ----
    mapping(address => uint256) public mSeats;
    uint256 public mCount;
    mapping(address => mapping(address => uint256)) public mAllow;
    mapping(address => bool) public mBound;
    mapping(address => address) public fundingOf; // the funding named (accepted or not)
    mapping(address => address) public origFunding; // the funding that accepted the actor
    mapping(address => uint256) public mAcc; // booked attribution since the last claim, in 2^-40 units
    uint256 public mOwed;
    uint256 public mWallet;
    uint256 public mLedger;
    uint256 public mBps;
    bool public mSuccessor;
    uint256 public mStanding; // id + 1 of the finalized issue standing, as the company keeps it
    bool public closeAllowed;
    mapping(address => mapping(address => uint256)) public mHeldBy; // holder, operator -> seats on hold
    mapping(address => uint256) public mHeld;
    mapping(uint256 => bool) public everFinal;
    bool public mgrActive;
    uint32 public mgrEpoch;
    uint256 public gPaid; // wallet -> PAYEE by executed spends
    uint256 public gOut; // proceeds of sales to OUTP
    uint256 internal freshNonce;

    struct Prop {
        uint8 kind; // 0 spend, 1 contribution, 2 unpriced issue, 3 priced issue, 4 retention, 5 appoint, 6 the last act, 7 foreign approveSeats, 8 plain foreign call
        uint256 amt;
        address holder;
        uint256 seats;
        address payer;
        bool byManager;
        uint32 epoch;
        bool structural;
        uint256 deadline;
        uint256 expiry;
        uint256 postedCount;
        uint8 state; // 0 pending, 1 executed, 2 objected, 3 finalized
    }

    Prop[] public props;
    mapping(uint256 => address[]) internal affirmers;
    mapping(uint256 => mapping(address => bool)) internal affirmedBy;
    mapping(uint256 => mapping(address => bool)) internal consented;

    struct MBid {
        address bidder;
        uint256 price;
        uint256 left;
        uint256 posted; // the proposals its bidder read: it fills only while the company has posted no more
    }

    mapping(uint256 => MBid) public mBids;
    uint256 public mBidCount;

    // ---- the record ----
    uint256 public bad;
    string public firstBad;
    uint256[9] public nExec;
    uint256 public nRefused;
    uint256 public nObjected;
    uint256 public nOpMoves;
    uint256 public nOwnMoves;
    uint256 public nSales;
    uint256 public nSaleRefused;
    uint256 public nClaims;
    uint256 public nAffirmMoved; // affirmations whose seats moved away while pending
    uint256 public nMoveRefused;
    uint256 public nUnanimous; // executions before the deadline on unanimity
    mapping(bytes4 => uint256) public reasons;
    // the revised rules, each road counted
    uint256 public nObjectInWindow; // objections that landed (trials included)
    uint256 public nObjectAfterDeadline; // objections refused from the deadline second on
    uint256 public nFinalized;
    uint256 public nFinalizeRefused;
    uint256 public nExecFinal; // executions of a finalized act
    uint256 public nFinalLapsed; // a finalized act refused past its expiry
    uint256 public nHeldIssue; // another issue refused while one stands
    uint256 public nHeldUnanimity; // a unanimous act refused before its deadline while an issue stands
    uint256 public nGated; // gated issues executed (by their payer)
    uint256 public nUngated; // gifts executed (by anyone)
    uint256 public nHolds;
    uint256 public nReleasesAway;
    uint256 public nReleasesBack;
    uint256 public nHoldRefused;
    uint256 public nMovesBlockedByHold; // own, operator, takeover or sale refused because the seats are held
    uint256 public nSweeps;
    uint256 public nClosedRefusals;
    uint256 public nAfterClosure;
    uint256 public nStandingProbes;
    uint256 public nLastActProbes;

    constructor(Chelek co_, ChelekBook book_, MockERC20 tok_, address[] memory actors_, address[] memory fundings_) {
        co = co_;
        book = book_;
        tok = tok_;
        wallet = co_.wallet();
        ledger = co_.ledger();
        sink = new F3Sink();
        actors = actors_;
        for (uint256 i = 0; i < actors_.length; i++) {
            address a = actors_[i];
            mSeats[a] = co_.seatsOf(a);
            mCount += mSeats[a];
            mBound[a] = true;
            fundingOf[a] = fundings_[i];
            origFunding[a] = fundings_[i];
        }
        ops.push(address(0x0909));
        ops.push(address(0x0A0A));
        mWallet = tok_.balanceOf(wallet);
        mLedger = tok_.balanceOf(ledger);
    }

    // ---- helpers ----

    function _bad(string memory why) internal {
        if (bad == 0) firstBad = why;
        bad++;
        console2.log("F3 violation:", why);
    }

    function _check(bool ok, string memory why) internal {
        if (!ok) _bad(why);
    }

    function _actor(uint256 i) internal view returns (address) {
        return actors[i % actors.length];
    }

    function _sel(bytes memory err) internal pure returns (bytes4 s) {
        if (err.length >= 4) s = bytes4(err);
    }

    function _now() internal view returns (uint256) {
        return vm.getBlockTimestamp();
    }

    function actorCount() external view returns (uint256) {
        return actors.length;
    }

    function opCount() external view returns (uint256) {
        return ops.length;
    }

    function propCount() external view returns (uint256) {
        return props.length;
    }

    function propState(uint256 id) external view returns (uint8) {
        return props[id].state;
    }

    function affirmersOf(uint256 id) external view returns (address[] memory) {
        return affirmers[id];
    }

    function modelAff(uint256 id) public view returns (uint256 n) {
        address[] storage as_ = affirmers[id];
        for (uint256 i = 0; i < as_.length; i++) {
            n += mSeats[as_[i]];
        }
    }

    /// The model's booking at the ledger balance `have` read before the act: what the company's _book(tok, false) does.
    function _mBook(uint256 have) internal {
        _mBookAt(have, true);
    }

    function _mBookAt(uint256 have, bool retain) internal {
        if (have <= mOwed) return;
        uint256 arrival = have - mOwed;
        uint256 r = retain ? arrival * mBps / 10000 : 0;
        uint256 rest = arrival - r;
        uint256 inc = rest * SCALE / mCount;
        for (uint256 i = 0; i < actors.length; i++) {
            address a = actors[i];
            mAcc[a] += mSeats[a] * inc;
        }
        mOwed += rest;
        mWallet += r;
        mLedger -= r;
    }

    function _retainedAt(uint256 have) internal view returns (uint256) {
        if (have <= mOwed) return 0;
        return (have - mOwed) * mBps / 10000;
    }

    function _seatsSnapshot() internal view returns (uint256[] memory s) {
        s = new uint256[](actors.length);
        for (uint256 i = 0; i < actors.length; i++) {
            s[i] = co.seatsOf(actors[i]);
        }
    }

    function _seatsUnchanged(uint256[] memory s, string memory why) internal {
        for (uint256 i = 0; i < actors.length; i++) {
            if (co.seatsOf(actors[i]) != s[i]) {
                _bad(why);
                return;
            }
        }
    }

    function _waitingM() internal view returns (bool) {
        return mStanding != 0 && _now() <= props[mStanding - 1].expiry;
    }

    function _gatedP(Prop memory p) internal pure returns (bool) {
        return p.kind == 3 || (p.kind == 2 && p.payer != p.holder);
    }

    function _free(address a) internal view returns (uint256) {
        return mSeats[a] - mHeld[a];
    }

    function _op(uint256 opi) internal view returns (address) {
        uint256 k = opi % (ops.length + actors.length);
        return k < ops.length ? ops[k] : actors[k - ops.length];
    }

    function allowClose() external {
        closeAllowed = true;
    }

    function _validTo(address from, address to) internal view returns (bool) {
        return to != address(0) && to != from && to != address(co) && to != wallet && to != ledger;
    }

    function _target(uint256 r, address from) internal view returns (address) {
        uint256 k = r % 12;
        if (k == 8) return address(0);
        if (k == 9) return address(co);
        if (k == 10) return r & 0x100 == 0 ? wallet : ledger;
        if (k == 11) return from;
        return _actor(r >> 16);
    }

    function _noteMovedAffirmations(address from) internal {
        for (uint256 id = 0; id < props.length; id++) {
            if (props[id].state == 0 && affirmedBy[id][from]) nAffirmMoved++;
        }
    }

    // ---- time and money ----

    function warp(uint32 secs) external {
        vm.warp(_now() + bound(secs, 0, W / 2));
    }

    function arrive(uint96 amt) external {
        amt = uint96(bound(amt, 0, 1e24));
        tok.mint(ledger, amt);
        mLedger += amt;
    }

    function inject(uint96 amt) external {
        amt = uint96(bound(amt, 0, 1e24));
        tok.mint(wallet, amt);
        mWallet += amt;
    }

    function bookNow(uint256 who) external {
        uint256 have = tok.balanceOf(ledger);
        vm.prank(_actor(who));
        try co.book(address(tok)) {
            _mBook(have);
            if (mSuccessor) nAfterClosure++;
        } catch {
            _bad("book refused");
        }
    }

    /// A holder's sweep: the wallet's whole balance to the ledger, booked
    /// without the retention; open to any holder, at the closed vessel too.
    function sweepNow(uint256 who) external {
        address a = _actor(who);
        uint256 bal = tok.balanceOf(wallet);
        vm.prank(a);
        try ChelekWallet(wallet).sweep(address(tok)) {
            if (mSeats[a] == 0) _bad("a sweep by a non-holder");
            mLedger += bal;
            mWallet -= bal;
            _mBookAt(mLedger, false);
            nSweeps++;
            if (mSuccessor) nAfterClosure++;
        } catch {
            if (mSeats[a] != 0) _bad("a holder's sweep refused");
        }
    }

    function claim(uint256 who, uint256 caller) external {
        address h = _actor(who);
        address dest = fundingOf[h];
        uint256 have = tok.balanceOf(ledger);
        uint256 destBefore = tok.balanceOf(dest);
        vm.prank(_actor(caller));
        try co.withdrawFor(h, address(tok)) {
            _mBook(have);
            uint256 paid = mAcc[h] / SCALE;
            mAcc[h] = 0;
            mOwed -= paid;
            mLedger -= paid;
            uint256 got = tok.balanceOf(dest) - destBefore;
            // the destination may be the wallet itself (never here) or an actor's own address that also paid nothing else
            _check(got == paid, "claim paid other than the model");
            nClaims++;
            if (mSuccessor) nAfterClosure++;
        } catch {
            _bad("claim refused");
        }
    }

    // ---- bindings ----

    function unbind(uint256 who) external {
        address a = _actor(who);
        address fresh = address(uint160(0xBEEF0000) + uint160(++freshNonce));
        vm.prank(a);
        co.bindWallet(fresh, address(0));
        mBound[a] = false;
        fundingOf[a] = fresh;
    }

    function rebind(uint256 who) external {
        address a = _actor(who);
        vm.prank(a);
        co.bindWallet(origFunding[a], address(0));
        mBound[a] = true;
        fundingOf[a] = origFunding[a];
    }

    // ---- seats ----

    function transferOwn(uint256 from, uint256 to, uint256 n) external {
        address f = _actor(from);
        address t = _target(to, f);
        uint256 have = mSeats[f];
        n = bound(n, 0, have + 1);
        bytes4 want;
        if (!_validTo(f, t)) want = Chelek.ZeroAddress.selector;
        else if (n == 0 || n > _free(f)) want = Chelek.BadSeats.selector;
        if (want == Chelek.BadSeats.selector && n != 0 && n <= have) nMovesBlockedByHold++;
        uint256[] memory s = _seatsSnapshot();
        vm.prank(f);
        try co.transferSeats(t, n) {
            if (want != bytes4(0)) _bad("transferSeats landed against the model");
            _noteMovedAffirmations(f);
            mSeats[f] -= n;
            mSeats[t] += n;
            nOwnMoves++;
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("transferSeats refused against the model");
            else _check(_sel(err) == want, "transferSeats refused by another error");
            _seatsUnchanged(s, "a refused transferSeats moved seats");
            nMoveRefused++;
        }
    }

    function approve(uint256 who, uint256 opi, uint256 n) external {
        address h = _actor(who);
        uint256 k = opi % (ops.length + actors.length + 2);
        address op;
        if (k < ops.length) op = ops[k];
        else if (k < ops.length + actors.length) op = actors[k - ops.length];
        else if (k == ops.length + actors.length) op = address(book);
        else op = address(0);
        n = n % 4 == 0 ? type(uint256).max : bound(n, 0, 30);
        vm.prank(h);
        try co.approveSeats(op, n) {
            if (op == address(0)) _bad("a zero operator approved");
            mAllow[h][op] = n;
        } catch (bytes memory err) {
            if (op != address(0)) _bad("approveSeats refused");
            else _check(_sel(err) == Chelek.ZeroAddress.selector, "zero operator: another error");
        }
    }

    function transferFrom(uint256 opi, uint256 from, uint256 to, uint256 n) external {
        address op = _op(opi);
        address f = _actor(from);
        address t = _target(to, f);
        uint256 have = mSeats[f];
        uint256 a = mAllow[f][op];
        n = bound(n, 0, have + 2);
        bytes4 want;
        if (a < n) want = Chelek.SeatsNotApproved.selector;
        else if (!_validTo(f, t)) want = Chelek.ZeroAddress.selector;
        else if (n == 0 || n > _free(f)) want = Chelek.BadSeats.selector;
        if (want == Chelek.BadSeats.selector && n != 0 && n <= have) nMovesBlockedByHold++;
        uint256[] memory s = _seatsSnapshot();
        vm.prank(op);
        try co.transferSeatsFrom(f, t, n) {
            if (want != bytes4(0)) _bad("transferSeatsFrom landed against the model");
            _noteMovedAffirmations(f);
            mAllow[f][op] = a - n;
            mSeats[f] -= n;
            mSeats[t] += n;
            nOpMoves++;
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("transferSeatsFrom refused against the model");
            else _check(_sel(err) == want, "transferSeatsFrom refused by another error");
            _check(co.seatAllowance(f, op) == a, "a refused move spent allowance");
            _seatsUnchanged(s, "a refused transferSeatsFrom moved seats");
            nMoveRefused++;
        }
    }

    // ---- holds ----

    /// An operator holds `n` of a holder's seats out of its allowance.
    function hold(uint256 opi, uint256 who, uint256 n) external {
        address op = _op(opi);
        address f = _actor(who);
        uint256 a = mAllow[f][op];
        uint256 room = a < _free(f) ? a : _free(f);
        n = n % 5 == 0 ? bound(n, 0, _free(f) + 2) : bound(n, 0, room + 1);
        bytes4 want;
        if (a < n) want = Chelek.SeatsNotApproved.selector;
        else if (n == 0 || n > _free(f)) want = Chelek.BadSeats.selector;
        uint256[] memory s = _seatsSnapshot();
        vm.prank(op);
        try co.holdSeats(f, n) {
            if (want != bytes4(0)) _bad("a hold landed against the model");
            mAllow[f][op] = a - n;
            mHeld[f] += n;
            mHeldBy[f][op] += n;
            nHolds++;
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("a hold refused against the model");
            else _check(_sel(err) == want, "hold refused by another error");
            _check(co.seatAllowance(f, op) == a, "a refused hold spent allowance");
            nHoldRefused++;
        }
        _seatsUnchanged(s, "a hold moved seats");
    }

    /// The holding operator lets `n` go: back to the holder, or to another.
    function release(uint256 opi, uint256 who, uint256 to, uint256 n) external {
        address op = _op(opi);
        address f = _actor(who);
        if (who >> 128 & 1 == 1) {
            // most of the time, an operator that holds something
            for (uint256 j = 0; j < (ops.length + actors.length) * actors.length; j++) {
                address o = _op(opi + j);
                address g = _actor(who + j / (ops.length + actors.length));
                if (mHeldBy[g][o] != 0) {
                    op = o;
                    f = g;
                    break;
                }
            }
        }
        address t = to & 0x10000 == 0 ? f : _target(to, f);
        uint256 hb = mHeldBy[f][op];
        n = bound(n, 0, hb + 1);
        bytes4 want;
        if (n == 0 || n > hb) want = Chelek.BadSeats.selector;
        else if (t != f && !_validTo(f, t)) want = Chelek.ZeroAddress.selector;
        uint256[] memory s = _seatsSnapshot();
        vm.prank(op);
        try co.releaseSeats(f, t, n) {
            if (want != bytes4(0)) {
                _bad("a release landed against the model");
                return;
            }
            mHeldBy[f][op] = hb - n;
            mHeld[f] -= n;
            if (t != f) {
                _noteMovedAffirmations(f);
                mSeats[f] -= n;
                mSeats[t] += n;
                nReleasesAway++;
            } else {
                _seatsUnchanged(s, "a release back moved seats");
                nReleasesBack++;
            }
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("a release refused against the model");
            else _check(_sel(err) == want, "release refused by another error");
            _seatsUnchanged(s, "a refused release moved seats");
            nHoldRefused++;
        }
    }

    // ---- the book ----

    function placeBid(uint256 who, uint256 price, uint256 seats) external {
        address b = _actor(who);
        price = bound(price, 1, 1000);
        seats = bound(seats, 1, 6);
        // the count its bidder read; now and then a bidder that stands past one or two more
        uint256 posted = postedOf(book) + (who >> 32) % 3;
        vm.prank(b);
        try book.bid(address(tok), price, seats, b, vm.getBlockTimestamp() + 400 days, posted) returns (uint256 id) {
            if (!mBound[b]) _bad("an unbound bidder placed a bid");
            mBidCount++;
            _check(id == mBidCount, "bid id");
            mBids[id] = MBid(b, price, seats, posted);
        } catch (bytes memory err) {
            if (mBound[b]) _bad("a bound bidder was refused");
            else _check(_sel(err) == ChelekBook.NotAdmitted.selector, "unbound bidder: another error");
        }
    }

    function sell(uint256 who, uint256 n, uint256 extra, uint256 idSeed, bool approveFirst) external {
        address s = _actor(who);
        n = bound(n, 1, mSeats[s] + 2);
        if (approveFirst) {
            uint256 grant = n + bound(extra, 0, 3);
            if (extra % 7 == 0 && n > 0) grant = n - 1; // short now and then
            vm.prank(s);
            co.approveSeats(address(book), grant);
            mAllow[s][address(book)] = grant;
        }
        if (mBidCount == 0) return;
        uint256 len = 1 + idSeed % 4;
        uint256[] memory ids = new uint256[](len);
        for (uint256 i = 0; i < len; i++) {
            ids[i] = 1 + uint256(keccak256(abi.encode(idSeed, i))) % mBidCount;
        }
        // now and then the newest bid first: a bid stands only until the company posts past it
        if (idSeed % 3 == 0) ids[0] = mBidCount;
        // the model of the sale
        uint256[] memory left = new uint256[](len);
        uint256[] memory ks = new uint256[](len);
        uint256 sold;
        uint256 proceeds;
        uint256 allow = mAllow[s][address(book)];
        uint256 have = _free(s);
        bytes4 want;
        for (uint256 i = 0; i < len && sold < n; i++) {
            // what an earlier fill in this sale left of the same bid
            uint256 l = mBids[ids[i]].left;
            for (uint256 j = 0; j < i; j++) {
                if (ids[j] == ids[i]) l -= ks[j];
            }
            left[i] = l;
            if (l == 0 || mBids[ids[i]].bidder == s || co.proposalCount() > mBids[ids[i]].posted) continue;
            uint256 kk = n - sold < l ? n - sold : l;
            if (allow < kk) {
                want = Chelek.SeatsNotApproved.selector;
                break;
            }
            if (kk > have) {
                want = Chelek.BadSeats.selector;
                break;
            }
            allow -= kk;
            have -= kk;
            ks[i] = kk;
            sold += kk;
            proceeds += kk * mBids[ids[i]].price;
        }
        if (want == bytes4(0) && sold == 0) want = ChelekBook.NothingSold.selector;
        uint256 outBefore = tok.balanceOf(OUTP);
        vm.prank(s);
        try book.sell(address(tok), n, 0, new address[](0), ids, OUTP) returns (uint256 sold_, uint256 proceeds_) {
            if (want != bytes4(0)) {
                _bad("a sale landed against the model");
                return;
            }
            _check(sold_ == sold && proceeds_ == proceeds, "sale's totals");
            _check(tok.balanceOf(OUTP) - outBefore == proceeds, "sale paid other than the proceeds");
            _noteMovedAffirmations(s);
            for (uint256 i = 0; i < len; i++) {
                if (ks[i] == 0) continue;
                MBid storage b = mBids[ids[i]];
                b.left -= ks[i];
                mSeats[s] -= ks[i];
                mSeats[b.bidder] += ks[i];
                mAllow[s][address(book)] -= ks[i];
            }
            gOut += proceeds;
            nSales++;
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("a sale refused against the model");
            else _check(_sel(err) == want, "sale refused by another error");
            nSaleRefused++;
        }
    }

    // ---- proposals ----

    function _calls(uint8 kind, uint256 amt, uint256 r) internal view returns (Chelek.Call[] memory c) {
        if (kind == 1 || kind == 2 || kind == 3) return new Chelek.Call[](0);
        c = new Chelek.Call[](1);
        if (kind == 0) {
            c[0] = Chelek.Call(wallet, 0, abi.encodeWithSignature("pay(address,address,uint256)", address(tok), PAYEE, amt));
        } else if (kind == 4) {
            c[0] = Chelek.Call(
                address(co), 0, abi.encodeWithSelector(Chelek.setRetention.selector, address(tok), uint16(amt), 0, 0)
            );
        } else if (kind == 5) {
            string[] memory tags = new string[](1);
            tags[0] = "ops";
            c[0] = Chelek.Call(address(co), 0, abi.encodeWithSelector(Chelek.appoint.selector, MANAGER, tags));
        } else if (kind == 6) {
            // the vessel's last act: its record handed on (no book stands here: the call lands on nothing), the pointer aimed
            c = new Chelek.Call[](2);
            c[0] = Chelek.Call(SUCCESSION, 0, abi.encodeWithSignature("declare(address)", address(uint160(r | 1))));
            c[1] = Chelek.Call(address(co), 0, abi.encodeWithSelector(Chelek.setSuccessor.selector, address(uint160(r | 1))));
        } else if (kind == 7) {
            c[0] = Chelek.Call(address(sink), 0, abi.encodeWithSelector(Chelek.approveSeats.selector, address(this), r % 9));
        } else {
            c[0] = Chelek.Call(address(sink), 0, abi.encodeWithSelector(bytes4(0xdeadbeef), r));
        }
    }

    function post(uint256 who, uint8 kind, uint256 amt, uint256 r, bool longer) external {
        kind = kind % 9;
        if (kind == 6 && !closeAllowed) kind = 8; // the last act only late in the play
        bool byMgr = r % 5 == 0;
        address poster = byMgr ? MANAGER : _actor(who);
        Prop memory p;
        p.kind = kind;
        p.structural = kind >= 2 && kind <= 7;
        if (kind == 0) p.amt = bound(amt, 0, 5e21);
        else if (kind == 1) p.amt = bound(amt, 1, 1e18);
        else if (kind == 2 || kind == 3) {
            p.holder = _actor(r >> 8);
            // half the unpriced ones are gifts (the payer writes the holder): anyone fires them
            p.payer = kind == 2 && (r >> 48) & 1 == 1 ? p.holder : _actor(r >> 16);
            p.seats = bound(amt, 1, 7);
            p.amt = kind == 3 ? 1 + (r >> 24) % 1e21 : 0;
        } else if (kind == 4) p.amt = bound(amt, 0, 3000);
        Chelek.Issue[] memory issue = new Chelek.Issue[](kind == 2 || kind == 3 ? 1 : 0);
        if (issue.length == 1) issue[0] = Chelek.Issue(p.holder, p.payer, p.seats, p.amt);
        address token = kind == 1 || kind == 2 || kind == 3 ? address(tok) : address(0);
        uint256 share = kind == 1 ? p.amt : 0;
        uint256 window_ = longer ? W + W / 2 : (r & 0x200 == 0 ? 0 : W);
        uint256 eff = window_ == 0 ? W : window_;
        bytes4 want;
        bool isHolder = mSeats[poster] != 0;
        if (mSuccessor) want = Chelek.Closed.selector;
        else if (!isHolder && !(poster == MANAGER && mgrActive)) want = Chelek.NotPoster.selector;
        else if (!isHolder && p.structural) want = Chelek.ManagerStructural.selector;
        Chelek.Call[] memory calls = _calls(kind, p.amt, r);
        vm.prank(poster);
        try co.propose(window_, calls, token, share, issue, keccak256(abi.encode(r))) returns (uint256 id) {
            if (want != bytes4(0)) {
                _bad("a posting landed against the model");
                return;
            }
            _check(id == props.length, "proposal id");
            (,, bool structural, uint256 dl, uint256 ex,,,,,,) = co.proposalOf(id);
            _check(structural == p.structural, "structural reading");
            _check(dl == _now() + eff && ex == _now() + 2 * eff, "the walk under an all-week mask");
            _check(co.seatsAtPosting(id) == mCount, "seatsAtPosting");
            p.byManager = !isHolder;
            p.epoch = p.byManager ? mgrEpoch : 0;
            p.deadline = dl;
            p.expiry = ex;
            p.postedCount = mCount;
            props.push(p);
            if (kind == 3 && (r >> 40) & 1 == 1) {
                // the payer gives its word at once, half the time
                vm.prank(p.payer);
                co.consentIssue(id);
                consented[id][p.payer] = true;
            }
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("a posting refused against the model");
            else _check(_sel(err) == want, "posting refused by another error");
            if (want == Chelek.Closed.selector) nClosedRefusals++;
        }
    }

    function _pick(uint256 seed) internal view returns (bool, uint256) {
        uint256 n = props.length;
        if (n == 0) return (false, 0);
        if (seed % 5 != 0) {
            // a live one, most recent first, so that windows are still open
            uint256 skip = (seed >> 8) % 3;
            for (uint256 k = n; k > 0 && k + 40 > n; k--) {
                Prop storage p = props[k - 1];
                if ((p.state == 0 || p.state == 3) && _now() <= p.expiry) {
                    if (skip == 0) return (true, k - 1);
                    skip--;
                }
            }
        }
        // anything: dead ones too, for the refusals
        uint256 id = seed % 2 == 0 ? (seed >> 16) % n : n - 1 - (seed >> 16) % (n < 6 ? n : 6);
        return (true, id);
    }

    /// The latest pending issue still inside its expiry, where there is one.
    function _pickIssue() internal view returns (bool, uint256) {
        for (uint256 k = props.length; k > 0 && k + 40 > props.length; k--) {
            Prop storage p = props[k - 1];
            if ((p.kind == 2 || p.kind == 3) && p.state == 0 && _now() <= p.expiry) return (true, k - 1);
        }
        return (false, 0);
    }

    function affirm(uint256 seed, uint256 who) external {
        (bool ok, uint256 id) = _pick(seed);
        if (!ok) return;
        address a = _actor(who);
        bytes4 want;
        if (mSeats[a] == 0) want = Chelek.NotHolder.selector;
        else if (props[id].state != 0) want = Chelek.NotPending.selector;
        else if (affirmedBy[id][a]) want = Chelek.AlreadyAffirmed.selector;
        vm.prank(a);
        try co.affirm(id) {
            if (want != bytes4(0)) _bad("an affirmation landed against the model");
            affirmedBy[id][a] = true;
            affirmers[id].push(a);
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("an affirmation refused against the model");
            else _check(_sel(err) == want, "affirmation refused by another error");
        }
    }

    /// Everyone with seats affirms the picked proposal, so that unanimity and majorities occur.
    function affirmAll(uint256 seed, uint256 skip) external {
        (bool ok, uint256 id) = _pick(seed);
        if (!ok) return;
        _affirmAllId(id, skip);
    }

    function _affirmAllId(uint256 id, uint256 skip) internal {
        if (props[id].state != 0) return;
        for (uint256 i = 0; i < actors.length; i++) {
            address a = actors[i];
            if (mSeats[a] == 0 || affirmedBy[id][a] || (skip % 3 == 1 && i == skip % actors.length)) continue;
            vm.prank(a);
            try co.affirm(id) {
                affirmedBy[id][a] = true;
                affirmers[id].push(a);
            } catch {
                _bad("an affirmation by a holder refused");
            }
        }
    }

    function object(uint256 seed, uint256 who, bool trial) external {
        (bool ok, uint256 id) = _pick(seed);
        if (!ok) return;
        address a = _actor(who);
        bytes4 want;
        if (mSeats[a] == 0) want = Chelek.NotHolder.selector;
        else if (props[id].state != 0) want = Chelek.NotPending.selector;
        else if (_now() >= props[id].deadline) want = Chelek.AfterDeadline.selector;
        bool landed;
        bytes4 got;
        uint256 snap = vm.snapshotState();
        vm.prank(a);
        try co.object(id) {
            landed = true;
        } catch (bytes memory err) {
            got = _sel(err);
        }
        if (landed && trial) vm.revertToStateAndDelete(snap);
        else vm.deleteStateSnapshot(snap);
        if (!landed && want == Chelek.AfterDeadline.selector && got == want) nObjectAfterDeadline++;
        if (landed) {
            if (want != bytes4(0)) _bad("an objection landed against the model");
            nObjectInWindow++;
            if (!trial) {
                props[id].state = 2;
                nObjected++;
            } else {
                nTrials++;
            }
        } else {
            if (want == bytes4(0)) _bad("an objection refused against the model: a holder lost the veto");
            else _check(got == want, "objection refused by another error");
        }
    }

    uint256 public nTrials;

    function consent(uint256 seed, uint256 who, bool asPayer) external {
        (bool ok, uint256 id) = _pick(seed);
        if (!ok) return;
        address a = asPayer && props[id].payer != address(0) ? props[id].payer : _actor(who);
        vm.prank(a);
        bool open = props[id].state == 0 || props[id].state == 3;
        try co.consentIssue(id) {
            if (!open) _bad("a consent landed on a dead proposal");
            consented[id][a] = true;
        } catch (bytes memory err) {
            if (open) _bad("a consent refused");
            else _check(_sel(err) == Chelek.NotPending.selector, "consent refused by another error");
        }
    }

    function dismiss(uint256 who) external {
        address a = _actor(who);
        vm.prank(a);
        try co.dismiss(MANAGER) {
            if (mSeats[a] == 0) _bad("a dismissal by a non-holder");
            mgrActive = false;
            mgrEpoch += 1;
        } catch (bytes memory err) {
            if (mSeats[a] != 0) _bad("a dismissal refused");
            else _check(_sel(err) == Chelek.NotHolder.selector, "dismissal refused by another error");
        }
    }

    struct Pre {
        uint256 ledgerBal;
        uint256 walletBal;
        uint256 payee;
        uint256 count;
    }

    /// The gate and the act, predicted from the model.
    function _predict(uint256 id, address firer) internal view returns (bytes4 want) {
        Prop memory p = props[id];
        uint256 t = _now();
        if (mSuccessor) return Chelek.Closed.selector;
        if (p.state != 0 && p.state != 3) return Chelek.NotPending.selector;
        if (t > p.expiry) return Chelek.AfterExpiry.selector;
        bool waiting = _waitingM();
        if (p.state == 0) {
            // passage is read now; a finalized act was read once at its finalization
            uint256 aff = modelAff(id);
            if (t < p.deadline && (waiting || aff != mCount)) return Chelek.BeforeDeadline.selector;
            if (p.structural && 2 * aff <= mCount) return Chelek.NoMajority.selector;
            if (p.byManager && !(mgrActive && mgrEpoch == p.epoch)) return Chelek.ManagerGone.selector;
        }
        if ((p.kind == 2 || p.kind == 3) && mStanding != id + 1 && waiting) return Chelek.Held.selector;
        if (p.kind == 1) {
            for (uint256 i = 0; i < actors.length; i++) {
                if (mSeats[actors[i]] != 0 && !mBound[actors[i]]) return Chelek.PullFailed.selector;
            }
        }
        if (_gatedP(p)) {
            if (mCount != p.postedCount) return Chelek.SeatsChanged.selector;
            if (firer != p.payer) return Chelek.NotPayer.selector;
        }
        if (p.kind == 3 && !consented[id][p.payer]) return Chelek.PullFailed.selector;
        if (p.kind == 0 && mWallet + _retainedAt(tok.balanceOf(ledger)) < p.amt) return Chelek.CallFailed.selector;
        return bytes4(0);
    }

    /// Passage without execution, predicted: by anyone, from the deadline
    /// second to the expiry; an issue stands alone once finalized.
    function finalize(uint256 seed, uint8 when, uint256 who) external {
        (bool ok, uint256 id) = seed >> 100 & 1 == 1 ? _pickIssue() : (false, 0);
        if (!ok) (ok, id) = _pick(seed);
        if (!ok) return;
        _finalizeAt(id, when, who);
    }

    function _finalizeAt(uint256 id, uint8 when, uint256 who) internal {
        Prop memory p = props[id];
        uint256 t = _now();
        uint256 target = t;
        when = when % 9;
        if (when < 2) target = t;
        else if (when < 3) target = p.deadline > 0 ? p.deadline - 1 : 0;
        else if (when < 6) target = p.deadline;
        else if (when < 7) target = (p.deadline + p.expiry) / 2;
        else if (when < 8) target = p.expiry;
        else target = p.expiry + 1;
        if (target > t) vm.warp(target);
        t = _now();
        bytes4 want;
        bool issue = p.kind == 2 || p.kind == 3;
        if (p.state != 0) want = Chelek.NotPending.selector;
        else if (t < p.deadline) want = Chelek.BeforeDeadline.selector;
        else if (t > p.expiry) want = Chelek.AfterExpiry.selector;
        else if (p.structural && 2 * modelAff(id) <= mCount) want = Chelek.NoMajority.selector;
        else if (p.byManager && !(mgrActive && mgrEpoch == p.epoch)) want = Chelek.ManagerGone.selector;
        else if (issue && mCount != p.postedCount) want = Chelek.SeatsChanged.selector;
        else if (issue && _waitingM()) want = Chelek.Held.selector;
        Pre memory pre = Pre(tok.balanceOf(ledger), tok.balanceOf(wallet), tok.balanceOf(PAYEE), co.seatCount());
        uint256[] memory s = _seatsSnapshot();
        vm.prank(who % 3 == 0 ? STRANGER : _actor(who >> 8));
        try co.finalize(id) {
            if (want != bytes4(0)) {
                _bad("a finalization landed against the model");
                return;
            }
            props[id].state = 3;
            everFinal[id] = true;
            if (issue) mStanding = id + 1;
            nFinalized++;
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("a finalization refused against the model");
            else _check(_sel(err) == want, "finalization refused by another error");
            if (want == Chelek.Held.selector) nHeldIssue++;
            nFinalizeRefused++;
            reasons[_sel(err)]++;
        }
        _check(tok.balanceOf(ledger) == pre.ledgerBal && tok.balanceOf(wallet) == pre.walletBal, "a finalization moved money");
        _check(co.seatCount() == pre.count, "a finalization minted");
        _seatsUnchanged(s, "a finalization moved seats");
    }

    function execute(uint256 seed, uint8 when, uint256 firerSeed) external {
        (bool ok, uint256 id) = _pick(seed);
        if (!ok) return;
        _executeAt(id, when, firerSeed);
    }

    /// Two issues in flight and an act every seat affirms, pressed while
    /// the first issue stands: the second is finalized and fired (`Held`,
    /// where nothing else refuses it first), the act is fired ahead of its
    /// window (`BeforeDeadline`), all predicted by the model.
    function raceIssues(uint256 seed) external {
        if (mSuccessor) return;
        if (!_waitingM()) {
            (bool ok, uint256 x) = _pickIssue();
            if (!ok) (ok, x) = _postIssueNow(seed);
            if (!ok) return;
            _affirmAllId(x, 0);
            _finalizeAt(x, 3, seed);
            if (!_waitingM()) return;
        }
        uint256 st = mStanding - 1;
        // an act every seat affirms, fired at once while the issue stands
        (bool ok3, uint256 z) = _pickEarlyAct();
        if (ok3) {
            _affirmAllId(z, 0);
            _executeAt(z, 0, seed >> 16);
        }
        // a second issue, posted now if none is in flight, pressed to its deadline inside the stand
        (bool ok2, uint256 y) = _pickIssueBut(st);
        if (!ok2) (ok2, y) = _postIssueNow(seed >> 24);
        if (ok2 && _waitingM()) {
            _affirmAllId(y, 0);
            if (_now() < props[y].deadline && props[y].deadline <= props[st].expiry) vm.warp(props[y].deadline);
            _finalizeAt(y, 0, seed);
            _executeAt(y, 0, seed >> 8);
        }
        // the standing issue itself, fired by a stranger (refused where it is gated), then by its payer
        if (_waitingM()) _executeAt(st, 0, 0);
        this.probeStanding(); // the promise, at the moment the stand is pressed
        if (_waitingM()) {
            Prop memory sp = props[st];
            if (sp.kind == 3 && !consented[st][sp.payer]) {
                vm.prank(sp.payer);
                co.consentIssue(st);
                consented[st][sp.payer] = true;
            }
            _executeAt(st, 0, 1);
        }
    }

    /// A holder posts an unpriced issue now, through the model.
    function _postIssueNow(uint256 seed) internal returns (bool, uint256) {
        uint256 who = type(uint256).max;
        for (uint256 i = 0; i < actors.length; i++) {
            uint256 k = (seed + i) % actors.length;
            if (mSeats[actors[k]] != 0) {
                who = k;
                break;
            }
        }
        if (who == type(uint256).max) return (false, 0);
        uint256 n = props.length;
        // r % 5 != 0 (a holder's pen), bit 0x200 clear (the table's window)
        uint256 r = ((seed >> 32) << 12) | 1;
        if (r % 5 == 0) r += 1 << 12;
        this.post(who, 2, seed, r, false);
        if (props.length != n + 1) return (false, 0);
        return (true, n);
    }

    function _pickIssueBut(uint256 except) internal view returns (bool, uint256) {
        for (uint256 k = props.length; k > 0 && k + 40 > props.length; k--) {
            Prop storage p = props[k - 1];
            if (k - 1 != except && (p.kind == 2 || p.kind == 3) && p.state == 0 && _now() <= p.expiry) return (true, k - 1);
        }
        return (false, 0);
    }

    /// The latest pending act without an issue still before its deadline.
    function _pickEarlyAct() internal view returns (bool, uint256) {
        for (uint256 k = props.length; k > 0 && k + 40 > props.length; k--) {
            Prop storage p = props[k - 1];
            if (p.kind != 2 && p.kind != 3 && p.state == 0 && _now() < p.deadline) return (true, k - 1);
        }
        return (false, 0);
    }

    function _executeAt(uint256 id, uint8 when, uint256 firerSeed) internal {
        Prop memory p = props[id];
        uint256 t = _now();
        uint256 target = t;
        when = when % 10;
        if (when < 3) target = t;
        else if (when < 4) target = p.deadline > 0 ? p.deadline - 1 : 0;
        else if (when < 7) target = p.deadline;
        else if (when < 8) target = (p.deadline + p.expiry) / 2;
        else if (when < 9) target = p.expiry;
        else target = p.expiry + 1;
        if (target > t) vm.warp(target);
        address firer = _gatedP(p) && firerSeed % 3 != 0 ? p.payer : (firerSeed % 3 == 0 ? STRANGER : _actor(firerSeed >> 8));
        bytes4 want = _predict(id, firer);
        bool early = _now() < p.deadline;
        bool waitingBefore = _waitingM();
        Pre memory pre = Pre(tok.balanceOf(ledger), tok.balanceOf(wallet), tok.balanceOf(PAYEE), co.seatCount());
        uint256[] memory s = _seatsSnapshot();
        uint256[] memory fund = new uint256[](actors.length);
        for (uint256 i = 0; i < actors.length; i++) {
            fund[i] = tok.balanceOf(fundingOf[actors[i]]);
        }
        uint256 payerBefore = p.payer == address(0) ? 0 : tok.balanceOf(p.payer);
        vm.prank(firer);
        try co.executeProposal(id) {
            if (want != bytes4(0)) {
                _bad("an execution landed against the model");
                return;
            }
            (, Chelek.State st,,,,,,,,,) = co.proposalOf(id);
            _check(st == Chelek.State.Executed, "executed yet not marked");
            props[id].state = 1;
            nExec[p.kind]++;
            if (early && p.state == 0) nUnanimous++;
            if (p.state == 3) nExecFinal++;
            if (p.kind == 2 || p.kind == 3) {
                if (mStanding == id + 1) mStanding = 0;
                if (_gatedP(p)) nGated++;
                else nUngated++;
            }
            _applyExecuted(id, p, pre, fund, payerBefore);
        } catch (bytes memory err) {
            if (want == bytes4(0)) {
                _bad("an execution refused against the model");
            } else {
                _check(_sel(err) == want, "execution refused by another error");
            }
            if (want == Chelek.Held.selector) nHeldIssue++;
            if (want == Chelek.BeforeDeadline.selector && waitingBefore && modelAff(id) == mCount) nHeldUnanimity++;
            if (want == Chelek.AfterExpiry.selector && p.state == 3) nFinalLapsed++;
            if (want == Chelek.Closed.selector) nClosedRefusals++;
            (, Chelek.State st,,,,,,,,,) = co.proposalOf(id);
            _check(st == Chelek.State(props[id].state), "a refusal changed the state");
            _check(tok.balanceOf(ledger) == pre.ledgerBal && tok.balanceOf(wallet) == pre.walletBal, "a refusal moved money");
            _check(co.seatCount() == pre.count, "a refusal minted");
            _seatsUnchanged(s, "a refusal moved seats");
            nRefused++;
            reasons[_sel(err)]++;
        }
    }

    function _applyExecuted(uint256 id, Prop memory p, Pre memory pre, uint256[] memory fund, uint256 payerBefore)
        internal
    {
        if (p.kind == 0) {
            uint256 r = _retainedAt(pre.ledgerBal);
            _mBook(pre.ledgerBal);
            mWallet -= p.amt;
            gPaid += p.amt;
            _check(tok.balanceOf(PAYEE) - pre.payee == p.amt, "a spend paid other than its amount");
            _check(tok.balanceOf(wallet) + p.amt == pre.walletBal + r, "the wallet moved other than the spend");
        } else if (p.kind == 1) {
            uint256 pulled;
            for (uint256 i = 0; i < actors.length; i++) {
                address a = actors[i];
                uint256 want = p.amt * mSeats[a];
                pulled += want;
                _check(fund[i] - tok.balanceOf(fundingOf[a]) == want, "a contribution pulled other than share x seats");
            }
            mWallet += pulled;
            _check(tok.balanceOf(wallet) == pre.walletBal + pulled, "the wallet's contribution");
        } else if (p.kind == 2 || p.kind == 3) {
            mSeats[p.holder] += p.seats;
            mCount += p.seats;
            if (p.kind == 3) {
                mWallet += p.amt;
                _check(payerBefore - tok.balanceOf(p.payer) == p.amt, "a priced issue pulled other than its price");
            }
            _check(tok.balanceOf(wallet) == pre.walletBal + (p.kind == 3 ? p.amt : 0), "the wallet at an issue");
        } else if (p.kind == 4) {
            mBps = p.amt;
            (uint16 bps,,,,) = co.retention(address(tok));
            _check(bps == p.amt, "retention");
        } else if (p.kind == 5) {
            mgrActive = true;
            mgrEpoch += 1;
            (bool act, uint32 ep,) = co.managerOf(MANAGER);
            _check(act && ep == mgrEpoch, "appointment");
        } else if (p.kind == 6) {
            mSuccessor = true;
            _check(co.successor() != address(0), "successor");
        } else {
            _check(tok.balanceOf(wallet) == pre.walletBal, "a foreign call moved the wallet");
        }
        id;
    }

    // ---- the revised rules' standing promises, tried on a copy of the state ----

    /// A finalized zero-price issue standing inside its expiry fires: by its
    /// payer where gated, by a stranger where it is a gift.
    function probeStanding() external {
        if (mSuccessor || !_waitingM()) return;
        uint256 id = mStanding - 1;
        Prop memory p = props[id];
        if (p.kind != 2) return;
        uint256 snap = vm.snapshotState();
        vm.prank(_gatedP(p) ? p.payer : STRANGER);
        bool fired;
        try co.executeProposal(id) {
            fired = co.seatsOf(p.holder) == mSeats[p.holder] + p.seats && co.standing() == 0;
        } catch {}
        vm.revertToStateAndDelete(snap);
        if (!fired) _bad("a finalized zero-price issue did not fire");
        else nStandingProbes++;
    }

    /// The vessel's last act, from wherever the play stands: posted by a
    /// holder, affirmed by a bare majority, nobody objecting, it executes once
    /// the window is out; then nothing is posted or performed, and booking,
    /// a claim and a sweep go on.
    function probeLastAct() external {
        if (mSuccessor) return;
        uint256 t0 = _now();
        uint256 snap = vm.snapshotState();
        bool ok = _lastActRuns();
        vm.revertToStateAndDelete(snap);
        vm.warp(t0);
        if (!ok) _bad("the last act did not pass");
        else nLastActProbes++;
    }

    function _lastActRuns() internal returns (bool) {
        address poster;
        for (uint256 i = 0; i < actors.length; i++) {
            if (mSeats[actors[i]] != 0) {
                poster = actors[i];
                break;
            }
        }
        address nextVessel = address(0x5C0C);
        Chelek.Call[] memory c = new Chelek.Call[](2);
        c[0] = Chelek.Call(SUCCESSION, 0, abi.encodeWithSignature("declare(address)", nextVessel));
        c[1] = Chelek.Call(address(co), 0, abi.encodeWithSelector(Chelek.setSuccessor.selector, nextVessel));
        vm.prank(poster);
        try co.propose(0, c, address(0), 0, new Chelek.Issue[](0), 0) returns (uint256 id) {
            uint256 aff;
            for (uint256 i = 0; i < actors.length && 2 * aff <= mCount; i++) {
                address a = actors[i];
                if (mSeats[a] == 0) continue;
                vm.prank(a);
                co.affirm(id);
                aff += mSeats[a];
            }
            (,,, uint256 dl,,,,,,,) = co.proposalOf(id);
            vm.warp(dl);
            vm.prank(STRANGER);
            co.executeProposal(id);
            if (co.successor() != nextVessel) return false;
            vm.prank(poster);
            try co.propose(0, c, address(0), 0, new Chelek.Issue[](0), 0) {
                return false;
            } catch (bytes memory err) {
                if (_sel(err) != Chelek.Closed.selector) return false;
            }
            try co.executeProposal(id) {
                return false;
            } catch (bytes memory err) {
                if (_sel(err) != Chelek.Closed.selector) return false;
            }
            tok.mint(ledger, 1e18);
            co.book(address(tok));
            co.withdrawFor(poster, address(tok));
            vm.prank(poster);
            ChelekWallet(wallet).sweep(address(tok));
            return true;
        } catch {
            return false;
        }
    }

    // ---- the checks every step ----

    function checkAll(bool full) external {
        string memory d = diff(full);
        if (bytes(d).length != 0) _bad(d);
    }

    /// The first difference between the chain and the model, or nothing.
    function diff(bool full) public view returns (string memory) {
        uint256 sum;
        for (uint256 i = 0; i < actors.length; i++) {
            address a = actors[i];
            uint256 got = co.seatsOf(a);
            if (got != mSeats[a]) return "seats differ from the model";
            if (co.holds(a) != (mSeats[a] != 0)) return "holds differs: an objection right lost or gained";
            sum += got;
            if (co.attributed(a, address(tok)) != mAcc[a] / SCALE) return "attribution differs from the model";
            for (uint256 j = 0; j < ops.length; j++) {
                if (co.seatAllowance(a, ops[j]) != mAllow[a][ops[j]]) return "allowance differs (operator)";
            }
            for (uint256 j = 0; j < actors.length; j++) {
                if (co.seatAllowance(a, actors[j]) != mAllow[a][actors[j]]) return "allowance differs (actor)";
            }
            if (co.seatAllowance(a, address(book)) != mAllow[a][address(book)]) return "allowance differs (book)";
        }
        if (sum != mCount || co.seatCount() != mCount) return "seat sum or count differs";
        address[] memory hs = co.holders();
        uint256 nh;
        for (uint256 i = 0; i < actors.length; i++) {
            if (mSeats[actors[i]] != 0) nh++;
        }
        if (hs.length != nh) return "holder list length";
        for (uint256 i = 0; i < hs.length; i++) {
            if (mSeats[hs[i]] == 0) return "a listed holder holds nothing";
            for (uint256 j = 0; j < i; j++) {
                if (hs[j] == hs[i]) return "a holder listed twice";
            }
        }
        uint256 from = full || props.length < 16 ? 0 : props.length - 16;
        for (uint256 id = from; id < props.length; id++) {
            (, Chelek.State st,,,,,,,,, uint256 aff) = co.proposalOf(id);
            if (uint8(st) != props[id].state) return "proposal state differs";
            if (aff != modelAff(id)) return "affirmed seats differ: one seat counted twice or lost";
            if (aff > co.seatCount()) return "affirmed seats above the count";
        }
        if (co.owed(address(tok)) != mOwed) return "owed differs";
        if (tok.balanceOf(ledger) != mLedger) return "ledger differs";
        if (tok.balanceOf(wallet) != mWallet) return "wallet differs: a payment without its act";
        if (tok.balanceOf(PAYEE) != gPaid) return "the payee holds other than the executed spends";
        if (tok.balanceOf(OUTP) != gOut) return "the seller's account differs";
        if (co.pulling() || co.paying()) return "a phase left raised";
        // holds: every holder's seats on hold are under its seats and are the operators' holds summed
        for (uint256 i = 0; i < actors.length; i++) {
            address a = actors[i];
            (uint256 bb, uint256 all) = co.heldSeats(a, address(book));
            if (all != mHeld[a]) return "seats on hold differ from the model";
            if (all > co.seatsOf(a)) return "more seats on hold than held";
            uint256 sum = bb;
            for (uint256 j = 0; j < ops.length + actors.length; j++) {
                address op = _op(j);
                (uint256 byOp,) = co.heldSeats(a, op);
                if (byOp != mHeldBy[a][op]) return "an operator's hold differs from the model";
                sum += byOp;
            }
            if (sum != all) return "the holds do not sum to the seats on hold";
        }
        // the stand
        uint256 st = co.standing();
        if (st != (_waitingM() ? mStanding : 0)) return "standing differs from the model";
        if (st != 0 && co.seatCount() != props[st - 1].postedCount) return "the seat count moved under a standing issue";
        for (uint256 id = from; id < props.length; id++) {
            if (everFinal[id] && props[id].state != 3 && props[id].state != 1) return "a finalized act unmade";
        }
        for (uint256 b = 1; b <= mBidCount; b++) {
            (address bidder,,,, uint256 seats,,) = book.bidOf(b);
            if (seats != mBids[b].left || (seats != 0 && bidder != mBids[b].bidder)) return "a bid differs";
        }
        return "";
    }
}

contract F3Seats is BookBase {
    F3Handler internal h;

    function setUp() public {
        setUpBook(); // A 10, B 6, C 4 bound to FA, FB, FC; X, Y, Z, W bound to themselves and funded at the book
        address[] memory as_ = new address[](7);
        address[] memory fs = new address[](7);
        as_[0] = A;
        as_[1] = B;
        as_[2] = C;
        as_[3] = X;
        as_[4] = Y;
        as_[5] = Z;
        as_[6] = W;
        fs[0] = FA;
        fs[1] = FB;
        fs[2] = FC;
        fs[3] = X;
        fs[4] = Y;
        fs[5] = Z;
        fs[6] = W;
        address w = co.wallet();
        for (uint256 i = 0; i < 7; i++) {
            tok.mint(fs[i], 1e30);
            vm.prank(fs[i]);
            tok.approve(w, type(uint256).max);
            if (i < 3) give(tok, as_[i], address(book), 1e30); // the holders bid too
            tok.mint(as_[i], 1e30);
            vm.prank(as_[i]);
            tok.approve(w, type(uint256).max);
        }
        // a holder bids only where admitted: A, B, C are bound to their funding wallets, which accepted them
        h = new F3Handler(co, book, tok, as_, fs);
        targetContract(address(h));
        bytes4[] memory sel = new bytes4[](25);
        sel[0] = F3Handler.warp.selector;
        sel[1] = F3Handler.arrive.selector;
        sel[2] = F3Handler.inject.selector;
        sel[3] = F3Handler.bookNow.selector;
        sel[4] = F3Handler.claim.selector;
        sel[5] = F3Handler.unbind.selector;
        sel[6] = F3Handler.rebind.selector;
        sel[7] = F3Handler.transferOwn.selector;
        sel[8] = F3Handler.approve.selector;
        sel[9] = F3Handler.transferFrom.selector;
        sel[10] = F3Handler.placeBid.selector;
        sel[11] = F3Handler.sell.selector;
        sel[12] = F3Handler.post.selector;
        sel[13] = F3Handler.affirm.selector;
        sel[14] = F3Handler.affirmAll.selector;
        sel[15] = F3Handler.object.selector;
        sel[16] = F3Handler.consent.selector;
        sel[17] = F3Handler.dismiss.selector;
        sel[18] = F3Handler.execute.selector;
        sel[19] = F3Handler.finalize.selector;
        sel[20] = F3Handler.hold.selector;
        sel[21] = F3Handler.release.selector;
        sel[22] = F3Handler.sweepNow.selector;
        sel[23] = F3Handler.allowClose.selector;
        sel[24] = F3Handler.raceIssues.selector;
        targetSelector(FuzzSelector({addr: address(h), selectors: sel}));
    }

    function _step(uint256 r, uint256 r2) internal {
        uint256 a = r % 63;
        if (a < 2) h.warp(uint32(r2));
        else if (a < 4) h.arrive(uint96(r2));
        else if (a < 5) h.inject(uint96(r2));
        else if (a < 6) h.bookNow(r2);
        else if (a < 8) h.claim(r2, r2 >> 8);
        else if (a < 9) {
            if (r2 & 3 == 0) h.unbind(r2 >> 8);
            else h.rebind(r2 >> 8);
        } else if (a < 12) h.transferOwn(r2, r2 >> 8, r2 >> 16);
        else if (a < 15) h.approve(r2, r2 >> 8, r2 >> 16);
        else if (a < 19) h.transferFrom(r2, r2 >> 8, r2 >> 16, r2 >> 24);
        else if (a < 21) h.placeBid(r2, r2 >> 8, r2 >> 16);
        else if (a < 23) h.sell(r2, r2 >> 8, r2 >> 16, r2 >> 24, r2 >> 32 & 3 != 0);
        else if (a < 27) h.post(r2, uint8(r2 >> 8), r2 >> 16, r2 >> 80, r2 >> 160 & 7 == 0);
        else if (a < 29) h.affirm(r2, r2 >> 8);
        else if (a < 33) h.affirmAll(r2, r2 >> 8);
        else if (a < 35) h.object(r2, r2 >> 8, r2 >> 16 & 3 != 0);
        else if (a < 38) h.consent(r2, r2 >> 8, r2 >> 16 & 3 != 0);
        else if (a < 39) h.dismiss(r2);
        else if (a < 42) h.finalize(r2, uint8(r2 >> 8), r2 >> 16);
        else if (a < 44) h.hold(r2, r2 >> 8, r2 >> 16);
        else if (a < 45) h.release(r2, r2 >> 8, r2 >> 16, r2 >> 24);
        else if (a < 46) h.sweepNow(r2);
        else if (a < 47) h.raceIssues(r2);
        else if (a < 48) {
            // every seat affirms the picked act and it is fired at once: unanimity, or a stand holding it
            h.affirmAll(r2, 0);
            h.execute(r2, 0, r2 >> 16);
        } else h.execute(r2, uint8(r2 >> 8), r2 >> 16);
    }

    function _play(uint256 seed, uint256 steps) internal {
        vm.pauseGasMetering(); // the model and its checks are not what is measured
        for (uint256 i = 0; i < steps; i++) {
            if (i == steps * 7 / 8) h.allowClose();
            uint256 r = uint256(keccak256(abi.encode(seed, i)));
            _step(r, uint256(keccak256(abi.encode(r))));
            h.checkAll(i % 50 == 49);
            if (i % 50 == 49) {
                h.probeStanding();
                h.probeLastAct();
            }
            if (h.bad() != 0) {
                console2.log("step", i, h.firstBad());
                break;
            }
        }
        string memory d = h.diff(true);
        assertEq(bytes(d).length, 0, d);
        assertEq(h.bad(), 0, h.firstBad());
    }

    /// The play's close: where the play passed no last act, one is passed
    /// now through the model (posted by a holder, every seat affirming,
    /// fired at its deadline), and the play goes on at the closed vessel.
    function _closeAndPlayOn(uint256 seed, uint256 steps) internal {
        if (!h.mSuccessor()) {
            uint256 who;
            for (uint256 i = 0; i < h.actorCount(); i++) {
                if (h.mSeats(h.actors(i)) != 0) {
                    who = i;
                    break;
                }
            }
            uint256 n = h.propCount();
            h.post(who, 6, 0, 1 << 8, false); // r % 5 != 0: a holder's pen, not the manager's
            assertEq(h.propCount(), n + 1, "the last act was not posted");
            // the latest live act: seed % 5 != 0, skip 0
            h.affirmAll(1, 0);
            h.execute(1, 5, 0); // at its deadline
            assertTrue(h.mSuccessor(), "the last act did not pass");
        }
        for (uint256 i = 0; i < steps; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, "closed", i)));
            _step(r, uint256(keccak256(abi.encode(r))));
            h.checkAll(i % 50 == 49);
            if (h.bad() != 0) {
                console2.log("closed step", i, h.firstBad());
                break;
            }
        }
        string memory d = h.diff(true);
        assertEq(bytes(d).length, 0, d);
        assertEq(h.bad(), 0, h.firstBad());
    }

    function _coverage() internal view {
        console2.log("exec spend/contrib/unpriced", h.nExec(0), h.nExec(1), h.nExec(2));
        console2.log("exec priced/retention/appoint", h.nExec(3), h.nExec(4), h.nExec(5));
        console2.log("exec successor/foreign-approve/plain", h.nExec(6), h.nExec(7), h.nExec(8));
        console2.log("refused/objected/unanimous-early", h.nRefused(), h.nObjected(), h.nUnanimous());
        console2.log("own/operator/sales", h.nOwnMoves(), h.nOpMoves(), h.nSales());
        console2.log("moveRefused/saleRefused/claims", h.nMoveRefused(), h.nSaleRefused(), h.nClaims());
        console2.log("affirmations whose seats moved / objection trials", h.nAffirmMoved(), h.nTrials());
        console2.log("objectInWindow/objectAfterDeadline/finalized", h.nObjectInWindow(), h.nObjectAfterDeadline(), h.nFinalized());
        console2.log("finalizeRefused/execFinal/finalLapsed", h.nFinalizeRefused(), h.nExecFinal(), h.nFinalLapsed());
        console2.log("heldIssue/heldUnanimity/gated", h.nHeldIssue(), h.nHeldUnanimity(), h.nGated());
        console2.log("ungated/holds/releasesAway", h.nUngated(), h.nHolds(), h.nReleasesAway());
        console2.log("releasesBack/holdRefused/blockedByHold", h.nReleasesBack(), h.nHoldRefused(), h.nMovesBlockedByHold());
        console2.log("sweeps/closedRefusals/afterClosure", h.nSweeps(), h.nClosedRefusals(), h.nAfterClosure());
        console2.log("standingProbes/lastActProbes/Held", h.nStandingProbes(), h.nLastActProbes(), h.reasons(Chelek.Held.selector));
        console2.log("BeforeDeadline/AfterExpiry/NoMajority", h.reasons(Chelek.BeforeDeadline.selector), h.reasons(Chelek.AfterExpiry.selector), h.reasons(Chelek.NoMajority.selector));
        console2.log("NotPending/ManagerGone/SeatsChanged", h.reasons(Chelek.NotPending.selector), h.reasons(Chelek.ManagerGone.selector), h.reasons(Chelek.SeatsChanged.selector));
        console2.log("NotPayer/PullFailed/CallFailed", h.reasons(Chelek.NotPayer.selector), h.reasons(Chelek.PullFailed.selector), h.reasons(Chelek.CallFailed.selector));
    }

    function _assertCoverage() internal view {
        _coverage();
        for (uint256 k = 0; k < 9; k++) {
            assertGt(h.nExec(k), 0, "a kind never executed");
        }
        assertGt(h.nOpMoves(), 0);
        assertGt(h.nSales(), 0);
        assertGt(h.nAffirmMoved(), 0);
        assertGt(h.nUnanimous(), 0);
        assertGt(h.reasons(Chelek.BeforeDeadline.selector), 0);
        assertGt(h.reasons(Chelek.AfterExpiry.selector), 0);
        assertGt(h.reasons(Chelek.NoMajority.selector), 0);
        assertGt(h.reasons(Chelek.SeatsChanged.selector) + h.reasons(Chelek.NotPayer.selector), 0);
        assertGt(h.nObjectInWindow(), 0, "no objection inside the window");
        assertGt(h.nObjectAfterDeadline(), 0, "no objection refused after the deadline");
        assertGt(h.nFinalized(), 0, "nothing finalized");
        assertGt(h.nExecFinal(), 0, "no finalized act executed");
        assertGt(h.nFinalLapsed(), 0, "no finalized act lapsed");
        assertGt(h.nHeldIssue(), 0, "no issue held by a standing one");
        assertGt(h.nHeldUnanimity(), 0, "no unanimity held by a standing issue");
        assertGt(h.nGated(), 0, "no gated issue executed");
        assertGt(h.nUngated(), 0, "no gift executed");
        assertGt(h.reasons(Chelek.NotPayer.selector), 0, "no gated issue refused to another");
        assertGt(h.nHolds(), 0, "no hold");
        assertGt(h.nReleasesAway(), 0, "no release to another");
        assertGt(h.nReleasesBack(), 0, "no release back");
        assertGt(h.nMovesBlockedByHold(), 0, "no move stopped by a hold");
        assertGt(h.nSweeps(), 0, "no sweep");
        assertGt(h.nClosedRefusals(), 0, "nothing refused at the closed vessel");
        assertGt(h.nAfterClosure(), 0, "no money moved at the closed vessel");
        assertGt(h.nStandingProbes(), 0, "no standing issue probed");
        assertGt(h.nLastActProbes(), 0, "no last act probed");
    }

    function test_f3_longPlay_seed31() public {
        _play(31, 4000);
        _closeAndPlayOn(31, 300);
        _assertCoverage();
    }

    function test_f3_longPlay_seed32() public {
        _play(32, 4000);
        _closeAndPlayOn(32, 300);
        _assertCoverage();
    }

    function test_f3_longPlay_seed33() public {
        _play(33, 4000);
        _closeAndPlayOn(33, 300);
        _assertCoverage();
    }

    function testFuzz_f3_play(uint256 seed) public {
        _play(seed, 120);
    }

    function invariant_f3_model() public view {
        string memory d = h.diff(true);
        assertEq(bytes(d).length, 0, d);
        assertEq(h.bad(), 0, h.firstBad());
    }

    /// The finalized zero-price issue standing fires, and the last act
    /// passes, from wherever the random play stands (each tried on a copy).
    function invariant_f3_promises() public {
        h.probeStanding();
        h.probeLastAct();
        assertEq(h.bad(), 0, h.firstBad());
    }

    function afterInvariant() public view {
        _coverage();
    }
}
