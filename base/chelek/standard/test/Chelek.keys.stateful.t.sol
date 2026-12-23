// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test, console2} from "forge-std/Test.sol";
import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {MockERC20} from "./MockERC20.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// Keys under random play. Eight people act at one table: four holders, two
/// operators, a manager and an outside payer, each a record at the family's
/// succession book whose keys they hand on (declare, accede) at random once
/// the book stands. Before it stands the book's address holds nothing, or
/// code that answers nothing, reverts, or answers 64 bytes; the book is
/// deployed at a random step and the key rule binds from that step on. The
/// handler keeps a full model (each record's keys, the registry, every
/// allowance and hold, the bindings, the attribution, the manager's
/// appointment, the proposals and the finalized issue standing) and
/// predicts every call exactly: a former key is refused at each of the
/// thirteen entries and at the payer's gate, a current key takes the free
/// seats of its former keys into its own name, a claim is paid as the
/// current key has bound, an appointment follows its record. A mismatch is
/// counted, never reverted, so the invariant runner sees it however it
/// treats reverts.
contract KeysSink {
    fallback() external payable {}
}

contract KeysHandler is Test {
    address public constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;
    address public constant STRANGER = address(0xF1);
    address public constant NEXT = address(0x5C0C);
    uint256 internal constant SCALE = 1 << 40;
    uint256 internal constant W = 3600;
    uint256 internal constant NP = 8; // people: 0-3 holders, 4-5 operators, 6 the manager, 7 an outside payer
    uint256 internal constant MGR = 6;
    uint256 internal constant PAYER = 7;

    Chelek public co;
    MockERC20 public tok;
    address public wallet;
    address public ledger;
    KeysSink public sink;
    uint8 public mode; // before the book: 0 nothing, 1 answers nothing, 2 reverts, 3 answers 64 bytes
    bool public deployed;
    bytes internal bookCode;

    // ---- the records ----
    mapping(uint256 => address[]) internal keysOf; // person -> its keys in order, [0] the root
    uint256[NP] internal cur; // index of the current key
    address[NP] internal pendingTo; // declared, not yet acceded
    mapping(address => uint256) internal personOf; // key -> person + 1
    address[] public allKeys;
    uint256 internal fresh;

    // ---- the model of the table ----
    mapping(address => uint256) public mSeats;
    uint256 public mCount;
    mapping(address => mapping(address => uint256)) public mAllow;
    mapping(address => mapping(address => uint256)) public mHeldBy;
    mapping(address => uint256) public mHeld;
    mapping(address => address) public mFunding;
    mapping(address => address) public mPayout;
    mapping(address => uint256) internal mAcc;
    uint256 public mOwed;
    uint256 public mLedger;
    uint256 public mWallet;
    bool public mgrActive;
    uint32 public mgrEpoch;
    bool public mSuccessor;
    uint256 public mStanding;
    bool public closeAllowed;

    struct Prop {
        uint8 kind; // 0 plain, 1 gated zero-price issue, 2 gift, 3 appointment, 4 a new structural selector, 5 the last act
        address holder;
        address payer;
        uint256 seats;
        bool byManager;
        uint32 epoch;
        bool structural;
        uint256 deadline;
        uint256 expiry;
        uint256 postedCount;
        uint8 state; // 0 pending, 1 executed, 2 objected, 3 finalized
    }

    Prop[] internal props;
    mapping(uint256 => address[]) internal affirmers;
    mapping(uint256 => mapping(address => bool)) internal affirmedBy;
    mapping(uint256 => bool) public everFinal;

    // ---- the record of the play ----
    uint256 public bad;
    string public firstBad;
    uint256[14] public nFormer; // a former key refused, per entry (13 = the payer's gate)
    uint256 public nDeclared;
    uint256 public nAcceded;
    uint256 public nTakeovers;
    uint256 public nTakeoverRefused;
    uint256 public nOperatorOnFormerAllowance;
    uint256 public nClaimsRedirected;
    uint256 public nSelfClaimsRedirected;
    uint256 public nSweepsByFormer;
    uint256 public nMgrPostsByLaterKey;
    uint256 public nDismissByOtherKey;
    uint256 public nAffirmZeroed; // a former key's affirmation whose seats went to the current key
    uint256 public nPreBook; // acts that landed before the book stood
    uint256 public nHolds;
    uint256 public nReleases;
    uint256 public nFinalized;
    uint256 public nExecFinal;
    uint256 public nExecuted;
    uint256 public nGated;
    uint256 public nUngated;
    uint256 public nClosedRefusals;
    uint256 public nAfterClosure;
    uint256 public nStandingProbes;
    uint256 public nStandingProbeSkippedPayerMoved;
    uint256 public nLastActProbes;
    uint256 public nLastActNoMajority;
    mapping(bytes4 => uint256) public reasons;
    bytes4 public lastWant;
    uint256 public lastAff;

    constructor(Chelek co_, MockERC20 tok_, uint8 mode_, bytes memory bookCode_, address[NP] memory roots) {
        co = co_;
        tok = tok_;
        wallet = co_.wallet();
        ledger = co_.ledger();
        sink = new KeysSink();
        mode = mode_;
        bookCode = bookCode_;
        for (uint256 p = 0; p < NP; p++) {
            _addKey(p, roots[p]);
            mSeats[roots[p]] = co_.seatsOf(roots[p]);
            mCount += mSeats[roots[p]];
        }
    }

    // ---- helpers ----

    function _bad(string memory why) internal {
        if (bad == 0) firstBad = why;
        bad++;
        console2.log("keys violation:", why);
    }

    function _check(bool ok, string memory why) internal {
        if (!ok) _bad(why);
    }

    function _sel(bytes memory err) internal pure returns (bytes4 s) {
        if (err.length >= 4) s = bytes4(err);
    }

    function _now() internal view returns (uint256) {
        return vm.getBlockTimestamp();
    }

    function _addKey(uint256 p, address k) internal {
        keysOf[p].push(k);
        cur[p] = keysOf[p].length - 1;
        personOf[k] = p + 1;
        allKeys.push(k);
    }

    function _freshKey() internal returns (address) {
        return address(uint160(uint256(keccak256(abi.encode("key", ++fresh)))));
    }

    /// The current key of `k`'s record, as the table reads it.
    function _cur(address k) internal view returns (address) {
        uint256 p = personOf[k];
        if (!deployed || p == 0) return k;
        return keysOf[p - 1][cur[p - 1]];
    }

    function _isCurrent(address k) internal view returns (bool) {
        return _cur(k) == k;
    }

    function curKey(uint256 p) public view returns (address) {
        return keysOf[p % NP][cur[p % NP]];
    }

    function keyCount() external view returns (uint256) {
        return allKeys.length;
    }

    function propCount() external view returns (uint256) {
        return props.length;
    }

    /// Any key ever made: current ones and former ones alike.
    function _anyKey(uint256 r) internal view returns (address) {
        return allKeys[r % allKeys.length];
    }

    /// Mostly a person's current key, now and then any key ever made.
    function _someKey(uint256 r) internal view returns (address) {
        return r % 4 == 0 ? _anyKey(r >> 2) : curKey(r >> 2);
    }

    /// The current key of person `p` takes the free seats of each of its record's former keys.
    function _takeAll(uint256 p) internal {
        address c = curKey(p);
        for (uint256 i = 0; i < keysOf[p].length; i++) {
            address k = keysOf[p][i];
            uint256 n = _free(k);
            if (k == c || n == 0) continue;
            vm.prank(c);
            try co.transferSeatsFrom(k, c, n) {
                _move(k, c, n);
                nTakeovers++;
            } catch {
                _bad("a takeover of free seats refused");
            }
        }
    }

    /// A holder key that gave `op` an allowance and still has free seats, former keys first.
    function _allowed(uint256 r, address op) internal view returns (bool, address) {
        uint256 n = allKeys.length;
        address found;
        for (uint256 i = 0; i < n; i++) {
            address k = allKeys[(r + i) % n];
            if (mAllow[k][op] == 0 || _free(k) == 0) continue;
            if (!_isCurrent(k)) return (true, k);
            if (found == address(0)) found = k;
        }
        return (found != address(0), found);
    }

    /// A former key, where there is one.
    function _formerKey(uint256 r) internal view returns (bool, address) {
        uint256 n = allKeys.length;
        for (uint256 i = 0; i < n; i++) {
            address k = allKeys[(r + i) % n];
            if (!_isCurrent(k)) return (true, k);
        }
        return (false, address(0));
    }

    function _seatsSnapshot() internal view returns (uint256[] memory s) {
        s = new uint256[](allKeys.length);
        for (uint256 i = 0; i < allKeys.length; i++) {
            s[i] = co.seatsOf(allKeys[i]);
        }
    }

    function _seatsUnchanged(uint256[] memory s, string memory why) internal {
        for (uint256 i = 0; i < s.length; i++) {
            if (co.seatsOf(allKeys[i]) != s[i]) {
                _bad(why);
                return;
            }
        }
    }

    function _validTo(address from, address to) internal view returns (bool) {
        return to != address(0) && to != from && to != address(co) && to != wallet && to != ledger;
    }

    function _target(uint256 r, address from) internal view returns (address) {
        uint256 k = r % 14;
        if (k == 0) return address(0);
        if (k == 1) return address(co);
        if (k == 2) return r & 0x100 == 0 ? wallet : ledger;
        if (k == 3) return from;
        if (k == 4) return STRANGER;
        if (k < 9) return curKey(r >> 8);
        return _anyKey(r >> 8);
    }

    function _free(address a) internal view returns (uint256) {
        return mSeats[a] - mHeld[a];
    }

    function _move(address from, address to, uint256 n) internal {
        mSeats[from] -= n;
        mSeats[to] += n;
        _track(to); // a holder outside every record is tracked for the registry's checks
    }

    mapping(address => bool) internal tracked;
    address[] internal outsiders;

    function _track(address a) internal {
        if (personOf[a] == 0 && !tracked[a]) {
            tracked[a] = true;
            outsiders.push(a);
        }
    }

    function _holderAddrs() internal view returns (address[] memory hs) {
        hs = new address[](allKeys.length + outsiders.length);
        for (uint256 i = 0; i < allKeys.length; i++) {
            hs[i] = allKeys[i];
        }
        for (uint256 i = 0; i < outsiders.length; i++) {
            hs[allKeys.length + i] = outsiders[i];
        }
    }

    function _mBook(uint256 have) internal {
        if (have <= mOwed) return;
        uint256 arrival = have - mOwed;
        uint256 inc = arrival * SCALE / mCount;
        address[] memory hs = _holderAddrs();
        for (uint256 i = 0; i < hs.length; i++) {
            mAcc[hs[i]] += mSeats[hs[i]] * inc;
        }
        mOwed += arrival;
    }

    function _waitingM() internal view returns (bool) {
        return mStanding != 0 && _now() <= props[mStanding - 1].expiry;
    }

    function _gatedP(Prop memory p) internal pure returns (bool) {
        return p.kind == 1;
    }

    function modelAff(uint256 id) public view returns (uint256 n) {
        address[] storage as_ = affirmers[id];
        for (uint256 i = 0; i < as_.length; i++) {
            n += mSeats[as_[i]];
        }
    }

    function _isMgrKey(address k) internal view returns (bool) {
        return personOf[k] == MGR + 1;
    }

    /// Whether `k` holds the manager's pen: the appointment is kept under the record's root.
    function _isManager(address k) internal view returns (bool) {
        if (!mgrActive) return false;
        if (deployed) return _isMgrKey(k);
        return k == keysOf[MGR][0];
    }

    // ---- the book ----

    /// The family's book comes to stand at its address: the key rule binds from here on.
    function deployBook() external {
        if (deployed) return;
        vm.etch(SUCCESSION, bookCode);
        deployed = true;
    }

    function allowClose() external {
        closeAllowed = true;
    }

    /// A person's current key hands the record on to a fresh key (or names another before it accedes).
    function declare(uint256 p) external {
        if (!deployed) return;
        uint256 careful = p >> 128;
        p = p % NP;
        address k = curKey(p);
        // an operator mostly lets its holds go before it hands its key on; now and then it does not,
        // and what it held under its former key stays held for good
        if ((p == 4 || p == 5) && careful % 4 != 0) _releaseHoldsOf(k);
        address to = _freshKey();
        vm.prank(k);
        try GaleedSuccessionBook(SUCCESSION).declare(to) {
            pendingTo[p] = to;
            nDeclared++;
        } catch {
            _bad("a declaration refused");
        }
    }

    function accede(uint256 p) external {
        _accede(p, 2);
    }

    /// `take`: 0 the new key takes nothing yet, 1 it takes its record's free seats at once, 2 either, by the key.
    function _accede(uint256 p, uint8 take) internal {
        if (!deployed) return;
        p = p % NP;
        address to = pendingTo[p];
        if (to == address(0)) return;
        address k = curKey(p);
        vm.prank(to);
        try GaleedSuccessionBook(SUCCESSION).accede(k) {
            pendingTo[p] = address(0);
            _addKey(p, to);
            nAcceded++;
        } catch {
            _bad("an accession refused");
        }
        // half the time the new key takes its record's free seats into its own name at once
        if (take == 1 || (take == 2 && uint256(keccak256(abi.encode(to))) & 1 == 1)) _takeAll(p);
    }

    function _handOn(uint256 p, uint8 take) internal {
        this.declare(p);
        _accede(p, take);
    }

    // ---- scenes: the rule's roads composed from the steps above ----

    /// A gated issue names the outside payer's key; every seat affirms;
    /// the payer hands its record on; its former key is refused at the gate.
    function sceneGate(uint256 seed) external {
        if (!deployed || mSuccessor) return;
        uint256 n = props.length;
        // r: holder a person's current key (bits 8-9 nonzero), payer the outside payer (bit 24 clear)
        uint256 r = ((seed >> 40) << 26) | (1 << 8) | 1;
        for (uint256 q = 0; q < NP; q++) _takeAll(q); // every current key takes its record's free seats
        this.post(seed % 4, 1, r, false);
        if (props.length != n + 1) return;
        _handOn(PAYER, 2);
        _pokeGate(seed);
    }

    /// The table appoints the manager; the manager hands its record on; its
    /// current key posts under the same appointment and its former key is refused.
    function sceneManager(uint256 seed) external {
        if (!deployed || mSuccessor) return;
        uint256 n = props.length;
        uint256 r = ((seed >> 40) << 8) | 1;
        for (uint256 q = 0; q < NP; q++) _takeAll(q); // every current key takes its record's free seats
        this.post(seed % 4, 3, r, false);
        if (props.length != n + 1) return;
        this.affirmAll(1);
        this.execute(1, 5, 1);
        if (props[n].state != 1) return;
        _handOn(MGR, 2);
        uint256 len = keysOf[MGR].length;
        // the record's current key, then its first key
        this.post(seed, 0, len - 1 + len * (seed % 7 + 1) * 4, true);
        this.post(seed, 0, len * 4, true);
    }

    /// A gated issue, every seat affirming, fired at its deadline by its payer.
    function sceneGatedFire(uint256 seed) external {
        if (mSuccessor) return;
        for (uint256 q = 0; q < NP; q++) _takeAll(q); // every current key takes its record's free seats
        uint256 n = props.length;
        uint256 r = ((seed >> 40) << 26) | (1 << 8) | 1;
        this.post(seed % 4, 1, r, false);
        if (props.length != n + 1) return;
        this.affirmAll(1);
        this.execute(1, 5, 1);
    }

    /// A holder hands its record on without taking its seats over; the
    /// former key, still a holder to the wallet, sweeps it.
    function sceneSweep(uint256 seed) external {
        if (!deployed) return;
        uint256 p = seed % 4;
        address k = curKey(p);
        if (mSeats[k] == 0) return;
        this.inject(uint96(seed >> 8));
        _handOn(p, 0);
        _sweepBy(k);
    }

    /// A holder's current key gives an operator an allowance and hands its
    /// record on without taking its seats over; the operator moves the
    /// former key's seats within that allowance.
    function sceneAllowance(uint256 seed) external {
        if (!deployed) return;
        uint256 p = seed % 4;
        address k = curKey(p);
        if (_free(k) == 0) return;
        uint256 x = (seed >> 8) % 2; // which operator
        this.approve(p * 4 + 1, 2 + x * 256, _free(k));
        _handOn(p, 0);
        this.transferFrom(1 + x * 256, 1 << 128, 5, 1, false);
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

    function bookNow() external {
        uint256 have = tok.balanceOf(ledger);
        vm.prank(STRANGER);
        try co.book(address(tok)) {
            _mBook(have);
            if (mSuccessor) nAfterClosure++;
        } catch {
            _bad("book refused");
        }
    }

    /// Where a claim under `h` is paid: as the current key of its record has bound.
    function _dest(address h) internal view returns (address to) {
        address k = _cur(h);
        to = mPayout[k];
        if (to == address(0)) to = mFunding[k];
        if (to == address(0)) to = k;
    }

    /// Anyone claims for any key, present or former; or a key claims for itself.
    function claim(uint256 who, bool self) external {
        address h = _anyKey(who);
        address dest = _dest(h);
        uint256 have = tok.balanceOf(ledger);
        uint256 destBefore = tok.balanceOf(dest);
        try (self ? this.claimAsSelf : this.claimForAnother)(h) {
            _mBook(have);
            uint256 paid = mAcc[h] / SCALE;
            mAcc[h] = 0;
            mOwed -= paid;
            mLedger -= paid;
            if (dest != ledger) _check(tok.balanceOf(dest) - destBefore == paid, "a claim paid other than its key's binding");
            if (paid != 0 && _cur(h) != h) {
                if (self) nSelfClaimsRedirected++;
                else nClaimsRedirected++;
            }
            if (mSuccessor) nAfterClosure++;
        } catch {
            _bad("a claim refused");
        }
    }

    /// The prank lands on the company's call inside these two (they are this handler's own entries).
    function claimAsSelf(address h) external {
        require(msg.sender == address(this));
        vm.prank(h);
        co.withdraw(address(tok));
    }

    function claimForAnother(address h) external {
        require(msg.sender == address(this));
        vm.prank(STRANGER);
        co.withdrawFor(h, address(tok));
    }

    /// Any key that holds seats sweeps the wallet: the wallet asks the table's `holds` and nothing else.
    function sweepNow(uint256 who) external {
        _sweepBy(_anyKey(who));
    }

    function _sweepBy(address k) internal {
        uint256 bal = tok.balanceOf(wallet);
        vm.prank(k);
        try ChelekWallet(wallet).sweep(address(tok)) {
            if (mSeats[k] == 0) _bad("a sweep by a key that holds nothing");
            mLedger += bal;
            mWallet -= bal;
            _mBook(mLedger);
            if (!_isCurrent(k)) nSweepsByFormer++;
            if (mSuccessor) nAfterClosure++;
        } catch {
            if (mSeats[k] != 0) _bad("a holding key's sweep refused");
        }
    }

    // ---- the registry ----

    function bind(uint256 who, uint256 r) external {
        address k = _someKey(who);
        address f = address(uint160(uint256(keccak256(abi.encode("funding", k)))));
        address pay = r % 3 == 0 ? address(0) : address(uint160(uint256(keccak256(abi.encode("payout", k, r % 7)))));
        bytes4 want = _isCurrent(k) ? bytes4(0) : Chelek.NotCurrent.selector;
        vm.prank(k);
        try co.bindWallet(f, pay) {
            if (want != bytes4(0)) _bad("a binding landed against the model");
            mFunding[k] = f;
            mPayout[k] = pay;
            if (!deployed) nPreBook++;
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("a binding refused against the model");
            else _note(want, err, 6);
        }
    }

    function _note(bytes4 want, bytes memory err, uint256 entry) internal {
        _check(_sel(err) == want, "refused by another error");
        if (want == Chelek.NotCurrent.selector) nFormer[entry]++;
        reasons[want]++;
    }

    function transferOwn(uint256 who, uint256 to, uint256 n) external {
        address f = _someKey(who);
        address t = _target(to, f);
        n = bound(n, 0, mSeats[f] + 1);
        bytes4 want;
        if (!_isCurrent(f)) want = Chelek.NotCurrent.selector;
        else if (!_validTo(f, t)) want = Chelek.ZeroAddress.selector;
        else if (n == 0 || n > _free(f)) want = Chelek.BadSeats.selector;
        uint256[] memory s = _seatsSnapshot();
        vm.prank(f);
        try co.transferSeats(t, n) {
            if (want != bytes4(0)) {
                _bad("transferSeats landed against the model");
                return;
            }
            _move(f, t, n);
            if (!deployed) nPreBook++;
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("transferSeats refused against the model");
            else _note(want, err, 8);
            _seatsUnchanged(s, "a refused transferSeats moved seats");
        }
    }

    function approve(uint256 who, uint256 opSeed, uint256 n) external {
        address h = _someKey(who);
        address op = opSeed % 5 == 0 ? address(0) : (opSeed % 5 == 1 ? _anyKey(opSeed >> 8) : curKey(4 + (opSeed >> 8) % 2));
        n = bound(n, 0, 12);
        bytes4 want;
        if (!_isCurrent(h)) want = Chelek.NotCurrent.selector;
        else if (op == address(0)) want = Chelek.ZeroAddress.selector;
        vm.prank(h);
        try co.approveSeats(op, n) {
            if (want != bytes4(0)) _bad("approveSeats landed against the model");
            mAllow[h][op] = n;
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("approveSeats refused against the model");
            else _note(want, err, 9);
        }
    }

    /// An operator's move, or a current key taking its former key's seats into its own name.
    function transferFrom(uint256 opSeed, uint256 from, uint256 to, uint256 n, bool takeover) external {
        address op;
        address f;
        address t;
        if (takeover) {
            // a current key and the former key of its record with the most free seats, now and then
            // another of its record's keys or another record's key
            uint256 p = opSeed % NP;
            op = curKey(p);
            f = keysOf[p][(from >> 8) % keysOf[p].length];
            if (from % 4 != 0) {
                for (uint256 i = 0; i < keysOf[p].length; i++) {
                    if (_free(keysOf[p][i]) > _free(f) && keysOf[p][i] != op) f = keysOf[p][i];
                }
            } else if (from % 8 == 0) {
                f = _anyKey(from >> 8);
            }
            t = to % 5 == 0 ? _target(to >> 8, f) : op;
        } else {
            op = opSeed % 3 == 0 ? _anyKey(opSeed >> 8) : curKey(4 + (opSeed >> 8) % 2);
            f = _someKey(from);
            if (from >> 128 & 1 == 1) {
                (bool okA, address g) = _allowed(from >> 8, op);
                if (okA) f = g;
            }
            t = _target(to, f);
        }
        n = n % 4 == 0 || _free(f) == 0 ? bound(n, 0, mSeats[f] + 1) : bound(n, 1, _free(f));
        bool free = t == op && f != op && _cur(f) == op;
        uint256 a = mAllow[f][op];
        bytes4 want;
        if (!_isCurrent(op)) want = Chelek.NotCurrent.selector;
        else if (!free && a < n) want = Chelek.SeatsNotApproved.selector;
        else if (!_validTo(f, t)) want = Chelek.ZeroAddress.selector;
        else if (n == 0 || n > _free(f)) want = Chelek.BadSeats.selector;
        uint256[] memory s = _seatsSnapshot();
        vm.prank(op);
        try co.transferSeatsFrom(f, t, n) {
            if (want != bytes4(0)) {
                _bad("transferSeatsFrom landed against the model");
                return;
            }
            if (!free) mAllow[f][op] = a - n;
            _move(f, t, n);
            if (free) nTakeovers++;
            else if (!_isCurrent(f)) nOperatorOnFormerAllowance++;
            if (!deployed) nPreBook++;
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("transferSeatsFrom refused against the model");
            else _note(want, err, 10);
            _check(co.seatAllowance(f, op) == a, "a refused move spent allowance");
            _seatsUnchanged(s, "a refused transferSeatsFrom moved seats");
            if (takeover) nTakeoverRefused++;
        }
    }

    function holdSeats(uint256 opSeed, uint256 who, uint256 n) external {
        address op = opSeed % 3 == 0 ? _anyKey(opSeed >> 8) : curKey(4 + (opSeed >> 8) % 2);
        address f = _someKey(who);
        if (who >> 128 & 1 == 1) {
            (bool okA, address g) = _allowed(who >> 8, op);
            if (okA) f = g;
        }
        uint256 a = mAllow[f][op];
        uint256 room = a < _free(f) ? a : _free(f);
        n = n % 4 == 0 ? bound(n, 0, _free(f) + 1) : bound(n, 0, room + 1);
        bytes4 want;
        if (!_isCurrent(op)) want = Chelek.NotCurrent.selector;
        else if (a < n) want = Chelek.SeatsNotApproved.selector;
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
            else _note(want, err, 11);
        }
        _seatsUnchanged(s, "a hold moved seats");
    }

    function releaseSeats(uint256 opSeed, uint256 who, uint256 to, uint256 n) external {
        address op = opSeed % 3 == 0 ? _anyKey(opSeed >> 8) : curKey(4 + (opSeed >> 8) % 2);
        address f = _someKey(who);
        if (who >> 128 & 1 == 1) {
            // most of the time, a hold that stands
            for (uint256 i = 0; i < allKeys.length; i++) {
                address g = allKeys[(who + i) % allKeys.length];
                if (mHeldBy[g][op] != 0) {
                    f = g;
                    break;
                }
            }
        }
        address t = to & 0x10000 == 0 ? f : _target(to, f);
        uint256 hb = mHeldBy[f][op];
        n = bound(n, 0, hb + 1);
        bytes4 want;
        if (!_isCurrent(op)) want = Chelek.NotCurrent.selector;
        else if (n == 0 || n > hb) want = Chelek.BadSeats.selector;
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
            if (t != f) _move(f, t, n);
            nReleases++;
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("a release refused against the model");
            else _note(want, err, 12);
            _seatsUnchanged(s, "a refused release moved seats");
        }
    }

    /// The wallet half of a binding, by any key: a former key is refused like at every entry.
    function acceptFunding(uint256 who, uint256 holderSeed) external {
        address k = _someKey(who);
        address h = _anyKey(holderSeed);
        bytes4 want = _isCurrent(k) ? bytes4(0) : Chelek.NotCurrent.selector;
        vm.prank(k);
        try co.acceptFunding(h) {
            if (want != bytes4(0)) _bad("acceptFunding landed against the model");
            _check(co.fundsFor(k) == h, "acceptFunding wrote another");
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("acceptFunding refused against the model");
            else _note(want, err, 7);
        }
    }

    // ---- proposals ----

    function _calls(uint8 kind, uint256 r) internal view returns (Chelek.Call[] memory c) {
        if (kind == 1 || kind == 2) return new Chelek.Call[](0);
        if (kind == 5) {
            c = new Chelek.Call[](2);
            c[0] = Chelek.Call(SUCCESSION, 0, abi.encodeWithSignature("declare(address)", NEXT));
            c[1] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setSuccessor, (NEXT)));
            return c;
        }
        c = new Chelek.Call[](1);
        if (kind == 0) {
            c[0] = Chelek.Call(address(sink), 0, abi.encodeWithSelector(bytes4(0xdeadbeef), r));
        } else if (kind == 3) {
            string[] memory tags = new string[](1);
            tags[0] = "ops";
            // the table names any key of the manager's record: one appointment, kept under the root
            address m = keysOf[MGR][r % keysOf[MGR].length];
            c[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.appoint, (m, tags)));
        } else {
            bytes4[4] memory sels = [bytes4(0xa8788022), bytes4(0x2e3eadf8), bytes4(0x83ac0c57), bytes4(0x4674dce3)];
            c[0] = Chelek.Call(address(sink), 0, abi.encodePacked(sels[r % 4], r));
        }
    }

    function post(uint256 who, uint8 kind, uint256 r, bool byMgr) external {
        kind = kind % 6;
        if (kind == 5 && !closeAllowed) kind = 0;
        address poster = byMgr ? keysOf[MGR][r % keysOf[MGR].length] : (r % 4 == 0 ? _anyKey(who) : curKey(who % (r % 4 == 1 ? NP : 4)));
        Prop memory p;
        p.kind = kind;
        p.structural = kind != 0;
        if (kind == 1 || kind == 2) {
            p.holder = r >> 8 & 3 == 0 ? STRANGER : curKey(r >> 16);
            p.payer = kind == 2 ? p.holder : (r >> 24 & 1 == 0 ? curKey(PAYER) : curKey(r >> 32));
            if (p.payer == p.holder) p.payer = curKey(PAYER) == p.holder ? STRANGER : curKey(PAYER);
            if (kind == 2) p.payer = p.holder;
            p.seats = 1 + r % 4;
        }
        Chelek.Issue[] memory issue = new Chelek.Issue[](kind == 1 || kind == 2 ? 1 : 0);
        if (issue.length == 1) issue[0] = Chelek.Issue(p.holder, p.payer, p.seats, 0);
        address token = issue.length == 1 ? address(tok) : address(0);
        bool isHolder = mSeats[poster] != 0;
        bytes4 want;
        if (!_isCurrent(poster)) want = Chelek.NotCurrent.selector;
        else if (mSuccessor) want = Chelek.Closed.selector;
        else if (!isHolder && !_isManager(poster)) want = Chelek.NotPoster.selector;
        else if (!isHolder && p.structural) want = Chelek.ManagerStructural.selector;
        Chelek.Call[] memory calls = _calls(kind, r);
        vm.prank(poster);
        try co.propose(0, calls, token, 0, issue, bytes32(r)) returns (uint256 id) {
            if (want != bytes4(0)) {
                _bad("a posting landed against the model");
                return;
            }
            _check(id == props.length, "proposal id");
            (,, bool structural, uint256 dl, uint256 ex,,,,,,) = co.proposalOf(id);
            _check(structural == p.structural, "structural reading");
            _check(dl == _now() + W && ex == _now() + 2 * W, "the walk under an all-week mask");
            p.byManager = !isHolder;
            p.epoch = p.byManager ? mgrEpoch : 0;
            p.deadline = dl;
            p.expiry = ex;
            p.postedCount = mCount;
            props.push(p);
            if (p.byManager && poster != keysOf[MGR][0]) nMgrPostsByLaterKey++;
            if (!deployed) nPreBook++;
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("a posting refused against the model");
            else _note(want, err, 0);
            if (want == Chelek.Closed.selector) nClosedRefusals++;
        }
    }

    function _pick(uint256 seed) internal view returns (bool, uint256) {
        uint256 n = props.length;
        if (n == 0) return (false, 0);
        if (seed % 5 != 0) {
            uint256 skip = (seed >> 8) % 3;
            for (uint256 k = n; k > 0 && k + 30 > n; k--) {
                Prop storage p = props[k - 1];
                if ((p.state == 0 || p.state == 3) && _now() <= p.expiry) {
                    if (skip == 0) return (true, k - 1);
                    skip--;
                }
            }
        }
        return (true, (seed >> 16) % n);
    }

    function affirm(uint256 seed, uint256 who) external {
        (bool ok, uint256 id) = _pick(seed);
        if (!ok) return;
        address a = who % 3 == 0 ? _anyKey(who >> 8) : curKey(who >> 8);
        bytes4 want;
        if (!_isCurrent(a)) want = Chelek.NotCurrent.selector;
        else if (mSeats[a] == 0) want = Chelek.NotHolder.selector;
        else if (props[id].state != 0) want = Chelek.NotPending.selector;
        else if (affirmedBy[id][a]) want = Chelek.AlreadyAffirmed.selector;
        vm.prank(a);
        try co.affirm(id) {
            if (want != bytes4(0)) _bad("an affirmation landed against the model");
            affirmedBy[id][a] = true;
            affirmers[id].push(a);
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("an affirmation refused against the model");
            else _note(want, err, 3);
        }
    }

    /// Every current key that holds affirms the picked act, and so does every holder outside the records.
    function affirmAll(uint256 seed) external {
        (bool ok, uint256 id) = _pick(seed);
        if (!ok || props[id].state != 0) return;
        for (uint256 i = 0; i < NP + outsiders.length; i++) {
            address a = i < NP ? curKey(i) : outsiders[i - NP];
            if (mSeats[a] == 0 || affirmedBy[id][a]) continue;
            vm.prank(a);
            try co.affirm(id) {
                affirmedBy[id][a] = true;
                affirmers[id].push(a);
            } catch {
                _bad("a current holder's affirmation refused");
            }
        }
    }

    /// The play's close: every current key takes its former keys' free
    /// seats into its own name, and a current key that holds posts the
    /// vessel's last act.
    /// Operator `op` (a current key) lets every hold of its go back to its holder.
    function _releaseHoldsOf(address op) internal {
        address[] memory hs = _holderAddrs();
        for (uint256 j = 0; j < hs.length; j++) {
            uint256 hb = mHeldBy[hs[j]][op];
            if (hb == 0) continue;
            vm.prank(op);
            try co.releaseSeats(hs[j], hs[j], hb) {
                mHeldBy[hs[j]][op] = 0;
                mHeld[hs[j]] -= hb;
                nReleases++;
            } catch {
                _bad("a current operator's release refused");
            }
        }
    }

    function postLastAct() external returns (bool) {
        // every operator that is a current key lets its holds go back to their holders
        for (uint256 i = 0; i < allKeys.length; i++) {
            if (_isCurrent(allKeys[i])) _releaseHoldsOf(allKeys[i]);
        }
        for (uint256 i = 0; i < allKeys.length; i++) {
            address k = allKeys[i];
            address c = _cur(k);
            uint256 n = _free(k);
            if (c == k || n == 0) continue;
            vm.prank(c);
            co.transferSeatsFrom(k, c, n);
            _move(k, c, n);
            nTakeovers++;
        }
        for (uint256 p = 0; p < NP; p++) {
            if (mSeats[curKey(p)] == 0) continue;
            uint256 n0 = props.length;
            this.post(p, 5, 1 + 4 * (p >= 4 ? 1 : 0), false);
            if (props.length == n0 + 1) return true;
        }
        return false;
    }

    function object(uint256 seed, uint256 who, bool trial) external {
        (bool ok, uint256 id) = _pick(seed);
        if (!ok) return;
        address a = who % 3 == 0 ? _anyKey(who >> 8) : curKey(who >> 8);
        bytes4 want;
        if (!_isCurrent(a)) want = Chelek.NotCurrent.selector;
        else if (mSeats[a] == 0) want = Chelek.NotHolder.selector;
        else if (props[id].state != 0) want = Chelek.NotPending.selector;
        else if (_now() >= props[id].deadline) want = Chelek.AfterDeadline.selector;
        uint256 snap = vm.snapshotState();
        bool landed;
        bytes memory err;
        vm.prank(a);
        try co.object(id) {
            landed = true;
        } catch (bytes memory e) {
            err = e;
        }
        if (landed && trial) vm.revertToStateAndDelete(snap);
        else vm.deleteStateSnapshot(snap);
        if (landed) {
            if (want != bytes4(0)) _bad("an objection landed against the model");
            if (!trial) props[id].state = 2;
        } else {
            if (want == bytes4(0)) _bad("an objection refused against the model");
            else _note(want, err, 1);
        }
    }

    /// The upstream road at the table itself (an empty path): a former key is refused first.
    function objectUpstream(uint256 seed, uint256 who) external {
        (bool ok, uint256 id) = _pick(seed);
        if (!ok) return;
        (bool f, address a) = _formerKey(who);
        if (!f) return;
        vm.prank(a);
        try co.objectUpstream(address(co), id, new address[](0)) {
            _bad("a former key objected upstream");
        } catch (bytes memory err) {
            _note(Chelek.NotCurrent.selector, err, 2);
        }
    }

    function consent(uint256 seed, uint256 who) external {
        (bool ok, uint256 id) = _pick(seed);
        if (!ok) return;
        address a = who % 2 == 0 ? props[id].payer : _anyKey(who >> 8);
        if (a == address(0)) a = curKey(who >> 8);
        bool open = props[id].state == 0 || props[id].state == 3;
        bytes4 want;
        if (!_isCurrent(a)) want = Chelek.NotCurrent.selector;
        else if (!open) want = Chelek.NotPending.selector;
        vm.prank(a);
        try co.consentIssue(id) {
            if (want != bytes4(0)) _bad("a consent landed against the model");
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("a consent refused against the model");
            else _note(want, err, 4);
        }
    }

    function dismiss(uint256 who, uint256 which) external {
        address a = who % 3 == 0 ? _anyKey(who >> 8) : curKey(who >> 8);
        address m = keysOf[MGR][which % keysOf[MGR].length];
        bytes4 want;
        if (!_isCurrent(a)) want = Chelek.NotCurrent.selector;
        else if (mSeats[a] == 0) want = Chelek.NotHolder.selector;
        vm.prank(a);
        try co.dismiss(m) {
            if (want != bytes4(0)) _bad("a dismissal landed against the model");
            if (!deployed && m != keysOf[MGR][0]) {
                // with no book each address is its own record: another address's appointment ends
            } else {
                if (mgrActive && m != curKey(MGR)) nDismissByOtherKey++;
                mgrActive = false;
                mgrEpoch += 1;
            }
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("a dismissal refused against the model");
            else _note(want, err, 5);
        }
    }

    function _predict(uint256 id, address firer) internal view returns (bytes4) {
        Prop memory p = props[id];
        uint256 t = _now();
        if (mSuccessor) return Chelek.Closed.selector;
        if (p.state != 0 && p.state != 3) return Chelek.NotPending.selector;
        if (t > p.expiry) return Chelek.AfterExpiry.selector;
        bool waiting = _waitingM();
        if (p.state == 0) {
            uint256 aff = modelAff(id);
            if (t < p.deadline && (waiting || aff != mCount)) return Chelek.BeforeDeadline.selector;
            if (p.structural && 2 * aff <= mCount) return Chelek.NoMajority.selector;
            if (p.byManager && !(mgrActive && mgrEpoch == p.epoch)) return Chelek.ManagerGone.selector;
        }
        if ((p.kind == 1 || p.kind == 2) && mStanding != id + 1 && waiting) return Chelek.Held.selector;
        if (_gatedP(p)) {
            if (mCount != p.postedCount) return Chelek.SeatsChanged.selector;
            if (firer != p.payer) return Chelek.NotPayer.selector;
            if (!_isCurrent(firer)) return Chelek.NotCurrent.selector;
        }
        if (p.kind == 5 && !deployed && mode == 2) return Chelek.CallFailed.selector;
        return bytes4(0);
    }

    function execute(uint256 seed, uint8 when, uint256 firerSeed) external {
        (bool ok, uint256 id) = _pick(seed);
        if (!ok) return;
        Prop memory p = props[id];
        uint256 t = _now();
        uint256 target = t;
        when = when % 10;
        if (when < 3) target = t;
        else if (when < 4) target = p.deadline - 1;
        else if (when < 7) target = p.deadline;
        else if (when < 8) target = (p.deadline + p.expiry) / 2;
        else if (when < 9) target = p.expiry;
        else target = p.expiry + 1;
        if (target > t) vm.warp(target);
        address firer = _gatedP(p) && firerSeed % 4 != 0
            ? (firerSeed % 3 == 0 ? _cur(p.payer) : p.payer)
            : (firerSeed % 3 == 0 ? STRANGER : _anyKey(firerSeed >> 8));
        bytes4 want = _predict(id, firer);
        lastWant = want;
        lastAff = modelAff(id);
        uint256[] memory s = _seatsSnapshot();
        uint256 count = co.seatCount();
        vm.prank(firer);
        try co.executeProposal(id) {
            if (want != bytes4(0)) {
                _bad("an execution landed against the model");
                return;
            }
            props[id].state = 1;
            nExecuted++;
            if (p.state == 3) nExecFinal++;
            if (p.kind == 1 || p.kind == 2) {
                if (mStanding == id + 1) mStanding = 0;
                mSeats[p.holder] += p.seats;
                mCount += p.seats;
                _track(p.holder);
                if (p.kind == 1) nGated++;
                else nUngated++;
            } else if (p.kind == 3) {
                mgrActive = true;
                mgrEpoch += 1;
            } else if (p.kind == 5) {
                mSuccessor = true;
                _check(co.successor() == NEXT, "the last act aimed no pointer");
            }
            if (!deployed) nPreBook++;
        } catch (bytes memory err) {
            if (want == bytes4(0)) _bad("an execution refused against the model");
            else if (want == Chelek.NotCurrent.selector) _note(want, err, 13);
            else _note(want, err, 99);
            if (want == Chelek.Closed.selector) nClosedRefusals++;
            _seatsUnchanged(s, "a refused execution moved seats");
            _check(co.seatCount() == count, "a refused execution minted");
        }
    }

    function finalize(uint256 seed, uint8 when) external {
        (bool ok, uint256 id) = _pick(seed);
        if (!ok) return;
        Prop memory p = props[id];
        uint256 t = _now();
        uint256 target = t;
        when = when % 7;
        if (when < 2) target = t;
        else if (when < 5) target = p.deadline;
        else if (when < 6) target = p.expiry;
        else target = p.expiry + 1;
        if (target > t) vm.warp(target);
        t = _now();
        bool issue = p.kind == 1 || p.kind == 2;
        bytes4 want;
        if (p.state != 0) want = Chelek.NotPending.selector;
        else if (t < p.deadline) want = Chelek.BeforeDeadline.selector;
        else if (t > p.expiry) want = Chelek.AfterExpiry.selector;
        else if (p.structural && 2 * modelAff(id) <= mCount) want = Chelek.NoMajority.selector;
        else if (p.byManager && !(mgrActive && mgrEpoch == p.epoch)) want = Chelek.ManagerGone.selector;
        else if (issue && mCount != p.postedCount) want = Chelek.SeatsChanged.selector;
        else if (issue && _waitingM()) want = Chelek.Held.selector;
        vm.prank(_anyKey(seed >> 24)); // anyone, a former key too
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
            else _note(want, err, 99);
        }
    }

    /// A former key at one of the thirteen entries, chosen at random: refused, nothing moves.
    function pokeFormer(uint256 seed, uint8 entry) external {
        entry = entry % 16;
        if (entry >= 13) {
            _pokeGate(seed);
            return;
        }
        (bool f, address k) = _formerKey(seed);
        if (!f) return;
        uint256 id = props.length == 0 ? 0 : (seed >> 8) % props.length;
        uint256[] memory s = _seatsSnapshot();
        vm.prank(k);
        bytes memory err;
        bool landed;
        if (entry == 0) {
            try co.propose(0, _calls(0, seed), address(0), 0, new Chelek.Issue[](0), 0) {
                landed = true;
            } catch (bytes memory e) {
                err = e;
            }
        } else if (entry == 1) {
            try co.object(id) {
                landed = true;
            } catch (bytes memory e) {
                err = e;
            }
        } else if (entry == 2) {
            try co.objectUpstream(address(co), id, new address[](0)) {
                landed = true;
            } catch (bytes memory e) {
                err = e;
            }
        } else if (entry == 3) {
            try co.affirm(id) {
                landed = true;
            } catch (bytes memory e) {
                err = e;
            }
        } else if (entry == 4) {
            try co.consentIssue(id) {
                landed = true;
            } catch (bytes memory e) {
                err = e;
            }
        } else if (entry == 5) {
            try co.dismiss(keysOf[MGR][0]) {
                landed = true;
            } catch (bytes memory e) {
                err = e;
            }
        } else if (entry == 6) {
            try co.bindWallet(k, k) {
                landed = true;
            } catch (bytes memory e) {
                err = e;
            }
        } else if (entry == 7) {
            try co.acceptFunding(k) {
                landed = true;
            } catch (bytes memory e) {
                err = e;
            }
        } else if (entry == 8) {
            try co.transferSeats(STRANGER, 1) {
                landed = true;
            } catch (bytes memory e) {
                err = e;
            }
        } else if (entry == 9) {
            try co.approveSeats(STRANGER, 1) {
                landed = true;
            } catch (bytes memory e) {
                err = e;
            }
        } else if (entry == 10) {
            try co.transferSeatsFrom(_anyKey(seed >> 16), k, 1) {
                landed = true;
            } catch (bytes memory e) {
                err = e;
            }
        } else if (entry == 11) {
            try co.holdSeats(_anyKey(seed >> 16), 1) {
                landed = true;
            } catch (bytes memory e) {
                err = e;
            }
        } else {
            try co.releaseSeats(_anyKey(seed >> 16), k, 1) {
                landed = true;
            } catch (bytes memory e) {
                err = e;
            }
        }
        if (landed) _bad("a former key acted");
        else _note(Chelek.NotCurrent.selector, err, entry);
        _seatsUnchanged(s, "a former key's refusal moved seats");
    }

    /// A gated issue whose payer's key has moved on, every seat affirming
    /// and its window out: its former payer key is refused at the gate.
    function _pokeGate(uint256 seed) internal {
        uint256 n = props.length;
        for (uint256 j = 0; j < n && j < 40; j++) {
            uint256 id = n - 1 - j;
            Prop memory p = props[id];
            if (!_gatedP(p) || _isCurrent(p.payer) || (p.state != 0 && p.state != 3) || _now() > p.expiry) continue;
            if (p.state == 0) {
                for (uint256 i = 0; i < NP + outsiders.length; i++) {
                    address a = i < NP ? curKey(i) : outsiders[i - NP];
                    if (mSeats[a] == 0 || affirmedBy[id][a]) continue;
                    vm.prank(a);
                    co.affirm(id);
                    affirmedBy[id][a] = true;
                    affirmers[id].push(a);
                }
                if (_now() < p.deadline) vm.warp(p.deadline);
            }
            bytes4 want = _predict(id, p.payer);
            uint256[] memory s = _seatsSnapshot();
            vm.prank(p.payer);
            try co.executeProposal(id) {
                _bad("a former payer key fired its issue");
            } catch (bytes memory err) {
                if (want == bytes4(0)) _bad("an execution refused against the model");
                else _note(want, err, want == Chelek.NotCurrent.selector ? 13 : 99);
            }
            _seatsUnchanged(s, "a refused execution moved seats");
            seed;
            return;
        }
    }

    // ---- the promises, tried on a copy of the state ----

    /// A finalized zero-price issue standing inside its expiry fires: by its
    /// payer where gated (its payer still a current key: a payer whose key
    /// moved on stays refused, and the issue waits out its expiry), by a
    /// stranger where it is a gift.
    function probeStanding() external {
        if (mSuccessor || !_waitingM()) return;
        uint256 id = mStanding - 1;
        Prop memory p = props[id];
        if (_gatedP(p) && !_isCurrent(p.payer)) {
            nStandingProbeSkippedPayerMoved++;
            return;
        }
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

    /// The vessel's last act from wherever the play stands: each current
    /// key takes its record's free seats into its own name, current keys
    /// affirm up to a bare majority, nobody objects, and once the window is
    /// out it executes; then nothing is posted or performed, and booking,
    /// claims and the sweep go on. Where the held seats of former keys leave
    /// no majority to the current ones, there is nothing to promise.
    function probeLastAct() external {
        if (mSuccessor || (!deployed && mode == 2)) return;
        uint256 t0 = _now();
        uint256 snap = vm.snapshotState();
        uint8 r = _lastActRuns();
        vm.revertToStateAndDelete(snap);
        vm.warp(t0);
        if (r == 0) _bad("the last act did not pass");
        else if (r == 1) nLastActProbes++;
        else nLastActNoMajority++;
    }

    function _lastActRuns() internal returns (uint8) {
        // the takeovers
        for (uint256 i = 0; i < allKeys.length; i++) {
            address k = allKeys[i];
            address c = _cur(k);
            uint256 n = _free(k);
            if (c != k && n != 0) {
                vm.prank(c);
                co.transferSeatsFrom(k, c, n);
            }
        }
        uint256 count = co.seatCount();
        uint256 aff;
        address poster;
        address[] memory as_ = new address[](NP);
        uint256 na;
        for (uint256 p = 0; p < NP && 2 * aff <= count; p++) {
            address c = curKey(p);
            uint256 sc = co.seatsOf(c);
            if (sc == 0) continue;
            if (poster == address(0)) poster = c;
            as_[na++] = c;
            aff += sc;
        }
        if (2 * aff <= count) return 2;
        Chelek.Call[] memory c5 = _calls(5, 0);
        vm.prank(poster);
        uint256 id = co.propose(0, c5, address(0), 0, new Chelek.Issue[](0), 0);
        for (uint256 i = 0; i < na; i++) {
            vm.prank(as_[i]);
            co.affirm(id);
        }
        (,,, uint256 dl,,,,,,,) = co.proposalOf(id);
        vm.warp(dl);
        vm.prank(STRANGER);
        co.executeProposal(id);
        if (co.successor() != NEXT) return 0;
        vm.prank(poster);
        try co.propose(0, c5, address(0), 0, new Chelek.Issue[](0), 0) {
            return 0;
        } catch (bytes memory err) {
            if (_sel(err) != Chelek.Closed.selector) return 0;
        }
        try co.executeProposal(id) {
            return 0;
        } catch (bytes memory err) {
            if (_sel(err) != Chelek.Closed.selector) return 0;
        }
        tok.mint(ledger, 1e18);
        co.book(address(tok));
        co.withdrawFor(poster, address(tok));
        vm.prank(poster);
        ChelekWallet(wallet).sweep(address(tok));
        return 1;
    }

    // ---- the checks ----

    function checkAll(bool full) external {
        string memory d = diff(full);
        if (bytes(d).length != 0) _bad(d);
    }

    /// The first difference between the chain and the model, or nothing.
    function diff(bool full) public view returns (string memory) {
        address[] memory hs = _holderAddrs();
        uint256 sum;
        uint256 nh;
        for (uint256 i = 0; i < hs.length; i++) {
            address a = hs[i];
            uint256 got = co.seatsOf(a);
            if (got != mSeats[a]) return "seats differ from the model";
            sum += got;
            if (got != 0) nh++;
            (uint256 byOp0, uint256 all) = co.heldSeats(a, address(0));
            byOp0;
            if (all != mHeld[a]) return "seats on hold differ from the model";
            if (all > got) return "more seats on hold than held";
            if (co.attributed(a, address(tok)) != mAcc[a] / SCALE) return "attribution differs from the model";
        }
        if (sum != mCount || co.seatCount() != mCount) return "seat sum or count differs";
        if (co.holders().length != nh) return "holder list length";
        if (full) {
            for (uint256 i = 0; i < hs.length; i++) {
                address a = hs[i];
                uint256 held;
                for (uint256 j = 0; j < allKeys.length; j++) {
                    address op = allKeys[j];
                    if (co.seatAllowance(a, op) != mAllow[a][op]) return "an allowance differs";
                    (uint256 byOp,) = co.heldSeats(a, op);
                    if (byOp != mHeldBy[a][op]) return "an operator's hold differs";
                    held += byOp;
                }
                (, uint256 all) = co.heldSeats(a, address(0));
                if (held != all) return "the holds do not sum to the seats on hold";
            }
            for (uint256 j = 0; j < allKeys.length; j++) {
                (address f, address pay,) = co.bindingOf(allKeys[j]);
                if (f != mFunding[allKeys[j]] || pay != mPayout[allKeys[j]]) return "a binding differs";
            }
            for (uint256 j = 0; j < keysOf[MGR].length; j++) {
                (bool active, uint32 epoch,) = co.managerOf(keysOf[MGR][j]);
                bool want = deployed || j == 0 ? mgrActive : false;
                if (deployed || j == 0) {
                    if (active != want || epoch != mgrEpoch) return "the appointment differs under a key of its record";
                }
            }
            if (deployed) {
                for (uint256 j = 0; j < allKeys.length; j++) {
                    if (GaleedSuccessionBook(SUCCESSION).current(allKeys[j]) != _cur(allKeys[j])) return "a record's key differs";
                }
            }
        }
        uint256 from = full || props.length < 12 ? 0 : props.length - 12;
        for (uint256 id = from; id < props.length; id++) {
            (, Chelek.State st,,,,,,,,, uint256 aff) = co.proposalOf(id);
            if (uint8(st) != props[id].state) return "proposal state differs";
            if (aff != modelAff(id)) return "affirmed seats differ";
            if (everFinal[id] && st != Chelek.State.Final && st != Chelek.State.Executed) return "a finalized act unmade";
        }
        uint256 s = co.standing();
        if (s != (_waitingM() ? mStanding : 0)) return "standing differs from the model";
        if (s != 0 && co.seatCount() != props[s - 1].postedCount) return "the seat count moved under a standing issue";
        if (co.owed(address(tok)) != mOwed) return "owed differs";
        if (tok.balanceOf(ledger) != mLedger) return "ledger differs";
        if (tok.balanceOf(wallet) != mWallet) return "wallet differs";
        if (mSuccessor != (co.successor() != address(0))) return "the closure differs";
        return "";
    }
}

/// The play itself, in four regimes of what stands at the book's address
/// before the family's book is deployed: nothing, code that answers
/// nothing, code that reverts, code that answers 64 bytes.
abstract contract KeysStatefulBase is ChelekBase {
    KeysHandler internal h;
    Chelek internal co;

    function _mode() internal pure virtual returns (uint8);

    function setUp() public {
        setUpBase();
        uint8 m = _mode();
        if (m == 1) vm.etch(0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c, hex"00");
        else if (m == 2) vm.etch(0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c, hex"60006000fd");
        else if (m == 3) vm.etch(0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c, hex"60406000f3");
        bytes memory bookCode = address(new GaleedSuccessionBook()).code;
        address[8] memory roots;
        for (uint256 p = 0; p < 8; p++) {
            roots[p] = address(uint160(0xA000 + p));
        }
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("keys");
        c.window = 3600;
        c.offset = 0;
        c.mask = allWeekMask();
        c.seats = 23;
        c.holders = new Chelek.Holder[](4);
        c.holders[0] = Chelek.Holder(roots[0], 10);
        c.holders[1] = Chelek.Holder(roots[1], 6);
        c.holders[2] = Chelek.Holder(roots[2], 4);
        c.holders[3] = Chelek.Holder(roots[3], 3);
        co = foundCompany(c);
        h = new KeysHandler(co, tok, m, bookCode, roots);
        targetContract(address(h));
        bytes4[] memory sel = new bytes4[](30);
        sel[0] = KeysHandler.deployBook.selector;
        sel[1] = KeysHandler.declare.selector;
        sel[2] = KeysHandler.accede.selector;
        sel[3] = KeysHandler.warp.selector;
        sel[4] = KeysHandler.arrive.selector;
        sel[5] = KeysHandler.inject.selector;
        sel[6] = KeysHandler.bookNow.selector;
        sel[7] = KeysHandler.claim.selector;
        sel[8] = KeysHandler.sweepNow.selector;
        sel[9] = KeysHandler.bind.selector;
        sel[10] = KeysHandler.transferOwn.selector;
        sel[11] = KeysHandler.approve.selector;
        sel[12] = KeysHandler.transferFrom.selector;
        sel[13] = KeysHandler.holdSeats.selector;
        sel[14] = KeysHandler.releaseSeats.selector;
        sel[15] = KeysHandler.acceptFunding.selector;
        sel[16] = KeysHandler.post.selector;
        sel[17] = KeysHandler.affirm.selector;
        sel[18] = KeysHandler.affirmAll.selector;
        sel[19] = KeysHandler.object.selector;
        sel[20] = KeysHandler.consent.selector;
        sel[21] = KeysHandler.dismiss.selector;
        sel[22] = KeysHandler.execute.selector;
        sel[23] = KeysHandler.finalize.selector;
        sel[24] = KeysHandler.pokeFormer.selector;
        sel[25] = KeysHandler.sceneGate.selector;
        sel[26] = KeysHandler.sceneManager.selector;
        sel[27] = KeysHandler.sceneAllowance.selector;
        sel[28] = KeysHandler.sceneSweep.selector;
        sel[29] = KeysHandler.sceneGatedFire.selector;
        targetSelector(FuzzSelector({addr: address(h), selectors: sel}));
    }

    function _step(uint256 r, uint256 r2) internal {
        uint256 a = r % 76;
        if (a < 2) h.declare(r2);
        else if (a < 4) h.accede(r2);
        else if (a < 6) h.warp(uint32(r2));
        else if (a < 7) h.arrive(uint96(r2));
        else if (a < 8) h.inject(uint96(r2));
        else if (a < 9) h.bookNow();
        else if (a < 12) h.claim(r2, r2 >> 8 & 1 == 1);
        else if (a < 13) h.sweepNow(r2);
        else if (a < 15) h.bind(r2, r2 >> 8);
        else if (a < 17) h.transferOwn(r2, r2 >> 8, r2 >> 16);
        else if (a < 20) h.approve(r2, r2 >> 8, r2 >> 16);
        else if (a < 23) h.transferFrom(r2, r2 >> 8, r2 >> 16, r2 >> 24, false);
        else if (a < 25) h.transferFrom(r2, r2 >> 8, r2 >> 16, r2 >> 24, true);
        else if (a < 28) h.holdSeats(r2, r2 >> 8, r2 >> 16);
        else if (a < 30) h.releaseSeats(r2, r2 >> 8, r2 >> 16, r2 >> 24);
        else if (a < 31) h.acceptFunding(r2, r2 >> 8);
        else if (a < 36) h.post(r2, uint8(r2 >> 8), r2 >> 16, r2 >> 96 & 7 == 0);
        else if (a < 37) h.affirm(r2, r2 >> 8);
        else if (a < 40) h.affirmAll(r2);
        else if (a < 41) h.object(r2, r2 >> 8, r2 >> 16 & 3 != 0);
        else if (a < 42) h.objectUpstream(r2, r2 >> 8);
        else if (a < 43) h.consent(r2, r2 >> 8);
        else if (a < 44) h.dismiss(r2, r2 >> 8);
        else if (a < 46) h.finalize(r2, uint8(r2 >> 8));
        else if (a < 48) {
            // every seat speaks for the picked act and it is finalized at its deadline
            h.affirmAll(r2);
            h.finalize(r2, 2);
        } else if (a < 52) h.pokeFormer(r2, uint8(r2 >> 8));
        else if (a < 55) {
            // every seat speaks for the picked act and it is fired at its deadline
            h.affirmAll(r2);
            h.execute(r2, 5, r2 >> 16);
        } else if (a == 72) h.sceneGate(r2);
        else if (a == 73) h.sceneManager(r2);
        else if (a == 74) h.sceneAllowance(r2);
        else if (a == 75) h.sceneSweep(r2);
        else h.execute(r2, uint8(r2 >> 8), r2 >> 16);
    }

    function _play(uint256 seed, uint256 steps, uint256 bookAt) internal {
        vm.pauseGasMetering();
        for (uint256 i = 0; i < steps; i++) {
            if (i == bookAt) h.deployBook();
            if (i == steps * 7 / 8) h.allowClose();
            uint256 r = uint256(keccak256(abi.encode(seed, i)));
            if (i > bookAt && (i - bookAt) % 61 == 0 && i < steps * 7 / 8) {
                // every road of the rule walked at fixed points, the play random around them
                uint256 k = (i - bookAt) / 61 % 5;
                if (k == 0) h.sceneGate(r);
                else if (k == 1) h.sceneManager(r);
                else if (k == 2) h.sceneAllowance(r);
                else if (k == 3) h.sceneSweep(r);
                else h.sceneGatedFire(r);
            }
            _step(r, uint256(keccak256(abi.encode(r))));
            h.checkAll(i % 25 == 24);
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

    /// The vessel's last act passed for real where the play passed none,
    /// then play on at the closed vessel.
    function _closeAndPlayOn(uint256 seed, uint256 steps) internal {
        if (!h.mSuccessor()) {
            assertTrue(h.postLastAct(), "the last act was not posted");
            h.affirmAll(1);
            h.execute(1, 5, 0);
            if (!h.mSuccessor()) {
                // seats a former key holds under the hold of an operator whose own key moved on can
                // never speak again; where they are half the table, no structural act passes, the last
                // act included, and the model predicted exactly that
                console2.log("no majority can speak at the play's close: affirmed of", h.lastAff(), h.mCount());
                assertEq(h.lastWant(), Chelek.NoMajority.selector, "the last act refused other than for want of a majority");
            }
        }
        for (uint256 i = 0; i < steps; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, "closed", i)));
            _step(r, uint256(keccak256(abi.encode(r))));
            h.checkAll(i % 25 == 24);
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
        console2.log("declared/acceded/takeovers", h.nDeclared(), h.nAcceded(), h.nTakeovers());
        console2.log("takeoverRefused/opOnFormerAllowance/preBook", h.nTakeoverRefused(), h.nOperatorOnFormerAllowance(), h.nPreBook());
        console2.log("claimsRedirected/selfClaimsRedirected/sweepsByFormer", h.nClaimsRedirected(), h.nSelfClaimsRedirected(), h.nSweepsByFormer());
        console2.log("mgrPostsByLaterKey/dismissByOtherKey/holds", h.nMgrPostsByLaterKey(), h.nDismissByOtherKey(), h.nHolds());
        console2.log("releases/finalized/execFinal", h.nReleases(), h.nFinalized(), h.nExecFinal());
        console2.log("executed/gated/ungated", h.nExecuted(), h.nGated(), h.nUngated());
        console2.log("closedRefusals/afterClosure/standingProbes", h.nClosedRefusals(), h.nAfterClosure(), h.nStandingProbes());
        console2.log("standingSkippedPayerMoved/lastActProbes/lastActNoMajority", h.nStandingProbeSkippedPayerMoved(), h.nLastActProbes(), h.nLastActNoMajority());
        for (uint256 e = 0; e < 14; e++) {
            console2.log("former key refused at entry", e, h.nFormer(e));
        }
    }

    function _assertCoverage() internal view {
        _coverage();
        for (uint256 e = 0; e < 14; e++) {
            assertGt(h.nFormer(e), 0, "an entry never met a former key");
        }
        assertGt(h.nAcceded(), 0, "no key handed on");
        assertGt(h.nTakeovers(), 0, "no takeover");
        assertGt(h.nOperatorOnFormerAllowance(), 0, "no operator used a former key's allowance");
        assertGt(h.nClaimsRedirected() + h.nSelfClaimsRedirected(), 0, "no claim paid to a current key");
        assertGt(h.nSweepsByFormer(), 0, "no sweep by a former key");
        assertGt(h.nMgrPostsByLaterKey(), 0, "no manager's act under a later key");
        assertGt(h.nPreBook(), 0, "nothing landed before the book stood");
        assertGt(h.nHolds(), 0, "no hold");
        assertGt(h.nReleases(), 0, "no release");
        assertGt(h.nFinalized(), 0, "nothing finalized");
        assertGt(h.nExecFinal(), 0, "no finalized act executed");
        assertGt(h.nGated(), 0, "no gated issue executed");
        if (h.mSuccessor()) {
            assertGt(h.nClosedRefusals(), 0, "nothing refused at the closed vessel");
            assertGt(h.nAfterClosure(), 0, "no money moved at the closed vessel");
        }
        assertGt(h.nLastActProbes(), 0, "no last act probed");
    }

    function test_keys_longPlay_seedA() public {
        _play(uint256(keccak256(abi.encode("A", _mode()))), 1600, 200);
        _closeAndPlayOn(1, 200);
        _assertCoverage();
    }

    function test_keys_longPlay_seedB() public {
        _play(uint256(keccak256(abi.encode("B", _mode()))), 1600, 350);
        _closeAndPlayOn(2, 200);
        _assertCoverage();
    }

    function testFuzz_keys_play(uint256 seed, uint16 bookAt) public {
        _play(seed, 150, bookAt % 150);
    }

    function invariant_keys_model() public view {
        string memory d = h.diff(true);
        assertEq(bytes(d).length, 0, d);
        assertEq(h.bad(), 0, h.firstBad());
    }

    function invariant_keys_promises() public {
        h.probeStanding();
        h.probeLastAct();
        assertEq(h.bad(), 0, h.firstBad());
    }

    function afterInvariant() public view {
        _coverage();
    }
}

contract KeysStatefulNoBook is KeysStatefulBase {
    function _mode() internal pure override returns (uint8) {
        return 0;
    }
}

contract KeysStatefulSilentBook is KeysStatefulBase {
    function _mode() internal pure override returns (uint8) {
        return 1;
    }
}

contract KeysStatefulRevertingBook is KeysStatefulBase {
    function _mode() internal pure override returns (uint8) {
        return 2;
    }
}

contract KeysStatefulWideBook is KeysStatefulBase {
    function _mode() internal pure override returns (uint8) {
        return 3;
    }
}
