// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {MockERC20} from "./MockERC20.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

interface IFA4Bal {
    function balanceOf(address) external view returns (uint256);
}

interface IFA4Hook {
    function onMove(address from, address to, uint256 amount) external;
}

/// A token with four faults, each switchable: no return value on either
/// transfer, a pause that makes every move revert, a fee of one in a hundred
/// taken from what the recipient is credited, and a callback after every move.
contract FA4Token {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    bool public paused;
    bool public feeOn;
    address public hook;

    function setPaused(bool p) external {
        paused = p;
    }

    function setFee(bool f) external {
        feeOn = f;
    }

    function setHook(address h) external {
        hook = h;
    }

    function mint(address to, uint256 a) external {
        balanceOf[to] += a;
    }

    function approve(address s, uint256 a) external returns (bool) {
        allowance[msg.sender][s] = a;
        return true;
    }

    function transfer(address to, uint256 a) external {
        _move(msg.sender, to, a);
    }

    function transferFrom(address f, address to, uint256 a) external {
        uint256 al = allowance[f][msg.sender];
        require(al >= a, "allowance");
        if (al != type(uint256).max) allowance[f][msg.sender] = al - a;
        _move(f, to, a);
    }

    function _move(address f, address to, uint256 a) internal {
        require(!paused, "paused");
        require(balanceOf[f] >= a, "balance");
        balanceOf[f] -= a;
        balanceOf[to] += feeOn ? a - a / 100 : a;
        if (hook != address(0)) IFA4Hook(hook).onMove(f, to, a);
    }
}

/// Called by the token in the middle of a book's transfer, when armed: it
/// tries a write of the book (the lock must refuse it) and reads the record
/// the book was to write before its call.
contract FA4Hook {
    ChelekBook public book;
    uint8 public kind;
    uint256 public id;
    uint256 public id2;
    bytes32 public deal;
    address public who;
    uint256 public n;
    uint256 public seen;
    uint256 public bad;
    string public why;

    constructor(ChelekBook b) {
        book = b;
    }

    function arm(uint8 k, uint256 i, uint256 i2, bytes32 d, address w, uint256 nn) external {
        kind = k;
        id = i;
        id2 = i2;
        deal = d;
        who = w;
        n = nn;
    }

    function disarm() external {
        kind = 0;
    }

    function onMove(address, address, uint256) external {
        uint8 k = kind;
        if (k == 0) return;
        seen++;
        try book.withdraw(id) {
            _bad("a write of the book ran inside its own transfer");
        } catch (bytes memory r) {
            if (bytes4(r) != ChelekBook.Reentered.selector) _bad("the reentry was refused other than by the lock");
        }
        if (k == 1) {
            (address bidder,,,, uint256 s,,) = book.bidOf(id);
            if (bidder != who || s != n) _bad("the bid was not written before its money was pulled");
        } else if (k == 2) {
            (,,,,,,, bool live,) = book.lockOf(id);
            if (!live || book.subscriptionOf(deal) != id) _bad("the subscription was not written before its money was pulled");
        } else if (k == 3) {
            (address bidder,,,, uint256 s,,) = book.bidOf(id);
            if (n == 0 ? bidder != address(0) : s != n) _bad("the bid was not updated before the money left");
        } else if (k == 4) {
            (,,,,,,, bool live, bool paid) = book.lockOf(id);
            if (live || !paid) _bad("the lock was not ended before it paid");
            if (id2 != 0) {
                (,,,,,, bool flive) = book.freezeOf(id2);
                if (flive) _bad("the hold was not ended before its lock paid");
            }
        } else if (k == 5) {
            (,,,,,,, bool live, bool paid) = book.lockOf(id);
            if (live || paid) _bad("the lock was not ended before it returned");
        }
    }

    function _bad(string memory w) internal {
        if (bad == 0) why = w;
        bad++;
    }
}

/// The FA4 model: an exact shadow of the book. Every entry is predicted
/// before it is called (admitted or the error it answers), and every unit of
/// money and every seat it moves is predicted and compared after the call.
/// The company's side is driven at random and read through its views.
contract FA4Handler is Test {
    bytes4 internal constant OK = 0x00000000;
    bytes4 internal constant ANY = 0xffffffff;
    uint256 internal constant ORDER = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
    uint256 internal constant WIN = 3600;
    uint256 internal constant CAP = 300;
    address internal constant SUCC = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;
    address internal constant COPIES_ = 0x7a6d7d7404ff3b9A0B87A152abd1fA9567DeB000;

    struct MBid {
        address bidder;
        address payer;
        address token;
        uint256 price;
        uint256 seats;
        uint256 until;
        uint256 set;
        uint256 posted;
    }

    struct MLock {
        address payer;
        address token;
        address payee;
        bool live;
        bool paid;
        uint256 amount;
        bytes32 deal;
        uint256 set;
        uint256 until;
        uint256 seats;
        uint256 bidId;
        address buyer;
        uint256 posted;
    }

    struct MFreeze {
        address seller;
        address to;
        bool live;
        uint256 seats;
        bytes32 deal;
        uint256 set;
        uint256 until;
        uint256 tied;
    }

    struct MProp {
        bool firstToBook;
        bool firstIsNote;
        uint256 firstLen;
        bytes32 firstWord;
        bool decodable;
        bytes32 noteDeal;
        uint256 noteUntil;
        uint256 nCalls;
        uint256 nIssue;
        address holder;
        address payer;
        uint256 seats;
        uint256 amount;
    }

    Chelek internal co;
    ChelekBook internal book;
    FA4Hook internal hook;
    FA4Token internal wt;
    address[2] internal tks;
    address internal A;
    address internal B;
    address internal C;
    address internal X;
    address internal Y;
    address internal Z;
    address internal X2 = address(0x2001);
    address internal Y2 = address(0x2002);
    address internal OUT1 = address(0x7777);
    address internal OUT2 = address(0x7778);
    address internal T = address(0x7E7E);
    address internal wallet;
    address[12] internal trk;
    address[5] internal sg;
    uint256[5] internal sk;

    mapping(uint256 => MBid) internal mb;
    uint256 internal nB;
    mapping(uint256 => MLock) internal ml;
    uint256 internal nL;
    mapping(uint256 => MFreeze) internal mf;
    uint256 internal nF;
    address[][] internal sets;
    mapping(bytes32 => uint256) internal msub;
    mapping(uint256 => MProp) internal mp;
    mapping(uint256 => address[]) internal noteSg;
    uint256[2] internal escrow;
    uint256[2] internal locked;
    uint256[2] internal stray;
    mapping(address => address) internal cur;
    mapping(address => uint256) internal seats;
    mapping(address => uint256) internal held;
    uint256[12][2] internal pre;
    int256[12][2] internal expd;
    uint256 internal maxUntil;
    uint256 public bad;
    string public why;
    mapping(bytes32 => uint256) internal cov;
    mapping(address => bool) internal adm;

    constructor(
        Chelek co_,
        ChelekBook book_,
        address tok_,
        FA4Token wt_,
        FA4Hook hook_,
        address[6] memory people,
        address[5] memory signers,
        uint256[5] memory keys
    ) {
        co = co_;
        book = book_;
        wt = wt_;
        hook = hook_;
        tks = [tok_, address(wt_)];
        (A, B, C, X, Y, Z) = (people[0], people[1], people[2], people[3], people[4], people[5]);
        sg = signers;
        sk = keys;
        wallet = co.wallet();
        trk = [address(book), X, Y, Z, X2, Y2, OUT1, OUT2, wallet, A, B, C];
        sets.push();
        (adm[A], adm[B], adm[C], adm[X], adm[Y], adm[Z]) = (true, true, true, true, true, true);
        _syncSeats();
    }

    // ------------------------------------------------------------------
    // reading
    // ------------------------------------------------------------------

    function covOf(string memory s) external view returns (uint256) {
        return cov[keccak256(bytes(s))];
    }

    function _c(string memory s) internal {
        cov[keccak256(bytes(s))]++;
    }

    function _now() internal view returns (uint256) {
        return vm.getBlockTimestamp();
    }

    function _fail(string memory s) internal {
        if (bad == 0) why = s;
        bad++;
    }

    function _cur(address a) internal view returns (address) {
        address c = cur[a];
        return c == address(0) ? a : c;
    }

    function _isCur(address a) internal view returns (bool) {
        return _cur(a) == a;
    }

    function _admitted(address a) internal view returns (bool) {
        return adm[a];
    }

    function _copies() internal view returns (bool) {
        return ChelekCopies(COPIES_).chainsOf(address(co)).length != 0;
    }

    function _ti(address token) internal view returns (uint256) {
        return token == tks[1] ? 1 : 0;
    }

    function _ai(address a) internal view returns (uint256) {
        for (uint256 i = 0; i < 12; i++) {
            if (trk[i] == a) return i;
        }
        return 99;
    }

    function _bal(uint256 t, address a) internal view returns (uint256) {
        return IFA4Bal(tks[t]).balanceOf(a);
    }

    function _net(uint256 t, uint256 a) internal view returns (uint256) {
        return t == 1 && wt.feeOn() ? a - a / 100 : a;
    }

    function _refusesPull(uint256 t, uint256 a) internal view returns (bool) {
        return t == 1 && (wt.paused() || (wt.feeOn() && a / 100 != 0));
    }

    function _refusesSend(uint256 t) internal view returns (bool) {
        return t == 1 && wt.paused();
    }

    function _exp(uint256 t, address a, int256 d) internal {
        uint256 i = _ai(a);
        if (i == 99) {
            _fail(string.concat("money to an address the model does not track: ", vm.toString(a)));
            return;
        }
        expd[t][i] += d;
    }

    function _snap() internal {
        for (uint256 t = 0; t < 2; t++) {
            for (uint256 i = 0; i < 12; i++) {
                pre[t][i] = _bal(t, trk[i]);
                expd[t][i] = 0;
            }
        }
        hook.disarm();
    }

    function _call(address who, bytes memory data) internal returns (bool ok, bytes memory ret) {
        vm.prank(who);
        (ok, ret) = address(book).call(data);
    }

    function _expect(bool ok, bytes memory ret, bytes4 want, string memory what) internal returns (bool) {
        if (want == OK) {
            if (!ok) _fail(string.concat(what, " refused against the model: ", vm.toString(ret)));
            return ok;
        }
        if (ok) {
            _fail(string.concat(what, " admitted against the model, which wants ", vm.toString(abi.encodePacked(want))));
            return false;
        }
        if (want != ANY && bytes4(ret) != want) {
            _fail(string.concat(what, " refused with ", vm.toString(ret), ", the model wants ", vm.toString(abi.encodePacked(want))));
        }
        return false;
    }

    function _syncSeats() internal {
        address[8] memory hs = [A, B, C, X, Y, Z, X2, Y2];
        for (uint256 i = 0; i < 8; i++) {
            seats[hs[i]] = co.seatsOf(hs[i]);
        }
    }

    function _after(string memory what) internal {
        hook.disarm();
        for (uint256 t = 0; t < 2; t++) {
            for (uint256 i = 0; i < 12; i++) {
                int256 d = int256(_bal(t, trk[i])) - int256(pre[t][i]);
                if (d != expd[t][i]) {
                    _fail(
                        string.concat(
                            what, ": money at ", vm.toString(trk[i]), " moved ", vm.toString(d), ", the model ", vm.toString(expd[t][i])
                        )
                    );
                }
            }
            if (_bal(t, address(book)) != escrow[t] + locked[t] + stray[t]) {
                _fail(string.concat(what, ": the book holds other than its bids, its locks and what was sent to it"));
            }
        }
        address[8] memory hs = [A, B, C, X, Y, Z, X2, Y2];
        uint256 sumHeld;
        for (uint256 i = 0; i < 8; i++) {
            (uint256 hb,) = co.heldSeats(hs[i], address(book));
            if (hb != held[hs[i]]) _fail(string.concat(what, ": seats held at the company for ", vm.toString(hs[i])));
            if (co.seatsOf(hs[i]) != seats[hs[i]]) _fail(string.concat(what, ": seats of ", vm.toString(hs[i])));
            sumHeld += held[hs[i]];
        }
        uint256 live;
        for (uint256 f = 1; f <= nF; f++) {
            if (mf[f].live) live += mf[f].seats;
        }
        if (sumHeld != live) _fail(string.concat(what, ": the company's holds are not the book's live holds"));
        if (hook.bad() != 0) _fail(string.concat(what, ": ", hook.why()));
        if (book.bidCount() != nB || book.lockCount() != nL || book.freezeCount() != nF) _fail(string.concat(what, ": counts"));
    }

    function _cmpBid(uint256 id) internal {
        MBid storage b = mb[id];
        (address bidder, address payer, address token, uint256 price, uint256 s, uint256 until, uint256 posted) = book.bidOf(id);
        if (bidder != b.bidder || payer != b.payer || token != b.token || price != b.price || s != b.seats || until != b.until || posted != b.posted) {
            _fail(string.concat("bidOf ", vm.toString(id), " is not the model's"));
        }
        if (keccak256(abi.encode(book.signersOf(id))) != keccak256(abi.encode(sets[b.set]))) _fail("signersOf");
    }

    function _cmpLock(uint256 id) internal {
        MLock storage k = ml[id];
        (address payer, address token, uint256 amount, address payee, bytes32 deal, address[] memory signers, uint256 until, bool live, bool paid) =
            book.lockOf(id);
        if (
            payer != k.payer || token != k.token || amount != k.amount || payee != k.payee || deal != k.deal || until != k.until
                || live != k.live || paid != k.paid || keccak256(abi.encode(signers)) != keccak256(abi.encode(sets[k.set]))
        ) _fail(string.concat("lockOf ", vm.toString(id), " is not the model's"));
        (uint256 s, address buyer, uint256 bidId, uint256 posted) = book.termsOf(id);
        if (s != k.seats || buyer != k.buyer || bidId != k.bidId || posted != k.posted) {
            _fail(string.concat("termsOf ", vm.toString(id), " is not the model's"));
        }
        if (k.bidId == 0 && k.deal != bytes32(0) && book.subscriptionOf(k.deal) != id) _fail("subscriptionOf");
    }

    function _cmpFreeze(uint256 id) internal {
        MFreeze storage f = mf[id];
        (address seller, address to, uint256 s, bytes32 deal, address[] memory signers, uint256 until, bool live) = book.freezeOf(id);
        if (
            seller != f.seller || to != f.to || s != f.seats || deal != f.deal || until != f.until || live != f.live
                || keccak256(abi.encode(signers)) != keccak256(abi.encode(sets[f.set]))
        ) _fail(string.concat("freezeOf ", vm.toString(id), " is not the model's"));
    }

    function _deal(uint256 lockId) internal view returns (bytes32) {
        return keccak256(abi.encode(block.chainid, address(book), lockId));
    }

    function _until(uint256 u) internal {
        if (u > maxUntil) maxUntil = u;
    }

    // ------------------------------------------------------------------
    // receipts, written and judged by the specification's formula
    // ------------------------------------------------------------------

    function _digest(bytes32 deal) internal pure returns (bytes32) {
        bytes32 domain = keccak256(
            abi.encode(keccak256("EIP712Domain(string name,string version)"), keccak256("chelek.book"), keccak256("1"))
        );
        return keccak256(abi.encodePacked(bytes2(0x1901), domain, keccak256(abi.encode(keccak256("Receipt(bytes32 deal)"), deal))));
    }

    function _rcptOK(bytes32 deal, address[] memory list, bytes[] memory sigs) internal pure returns (bool) {
        uint256 n = list.length;
        if (n == 0 || sigs.length != n) return false;
        bytes32 d = _digest(deal);
        for (uint256 i = 0; i < n; i++) {
            bytes memory s = sigs[i];
            if (s.length != 65) return false;
            bytes32 r;
            bytes32 ss;
            uint8 v;
            assembly ("memory-safe") {
                r := mload(add(s, 32))
                ss := mload(add(s, 64))
                v := byte(0, mload(add(s, 96)))
            }
            if (uint256(ss) > ORDER / 2 || (v != 27 && v != 28)) return false;
            address got = ecrecover(d, v, r, ss);
            if (got == address(0) || got != list[i]) return false;
        }
        return true;
    }

    function _pk(address a) internal view returns (uint256) {
        for (uint256 i = 0; i < 4; i++) {
            if (sg[i] == a) return sk[i];
        }
        return sk[4];
    }

    function _sig(uint256 pk, bytes32 deal) internal pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, _digest(deal));
        if (uint256(s) > ORDER / 2) {
            s = bytes32(ORDER - uint256(s));
            v = v == 27 ? 28 : 27;
        }
        return abi.encodePacked(r, s, v);
    }

    function _twin(bytes memory sig) internal pure returns (bytes memory) {
        bytes32 r;
        bytes32 s;
        uint8 v;
        assembly ("memory-safe") {
            r := mload(add(sig, 32))
            s := mload(add(sig, 64))
            v := byte(0, mload(add(sig, 96)))
        }
        return abi.encodePacked(r, bytes32(ORDER - uint256(s)), v == 27 ? uint8(28) : uint8(27));
    }

    /// A receipt for `list`: whole and in order two times in eight, else with
    /// an outsider's last signature, missing its last signature, reversed,
    /// over another deal, with an outsider's first signature, or with the
    /// first signature's high-s twin.
    function _sigs(bytes32 deal, address[] memory list, uint256 mode) internal view returns (bytes[] memory s) {
        uint256 m = mode % 8;
        uint256 n = list.length;
        if (n == 0) {
            s = new bytes[](1);
            s[0] = _sig(sk[0], deal);
            return s;
        }
        if (m == 3) {
            s = new bytes[](n - 1);
            for (uint256 i = 0; i + 1 < n; i++) {
                s[i] = _sig(_pk(list[i]), deal);
            }
            return s;
        }
        s = new bytes[](n);
        for (uint256 i = 0; i < n; i++) {
            s[i] = _sig(_pk(list[m == 4 ? n - 1 - i : i]), m == 5 ? keccak256(abi.encode(deal)) : deal);
        }
        if (m == 2) s[n - 1] = _sig(sk[4], deal);
        if (m == 6) s[0] = _sig(sk[4], deal);
        if (m == 7) s[0] = _twin(s[0]);
    }

    /// A list of signers: empty, nine, a repeat, a zero, eight that no key
    /// signs for, or one to three of the four keys in some order.
    function _list(uint256 m) internal view returns (address[] memory l) {
        uint256 kind = m % 16;
        if (kind == 0) return new address[](0);
        if (kind == 1 || kind == 4) {
            l = new address[](kind == 1 ? 9 : 8);
            for (uint256 i = 0; i < l.length; i++) {
                l[i] = address(uint160(0x5000 + i));
            }
            return l;
        }
        if (kind == 2) {
            l = new address[](2);
            (l[0], l[1]) = (sg[0], sg[0]);
            return l;
        }
        if (kind == 3) {
            l = new address[](2);
            (l[0], l[1]) = (sg[1], address(0));
            return l;
        }
        uint256 n = 1 + (m >> 8) % 3;
        uint256 off = (m >> 16) % 4;
        bool rev = (m >> 24) % 2 == 1;
        l = new address[](n);
        for (uint256 i = 0; i < n; i++) {
            l[i] = sg[(off + (rev ? n - 1 - i : i)) % 4];
        }
    }

    function _goodList(uint256 m) internal view returns (address[] memory) {
        return _list((m & ~uint256(15)) | (5 + m % 11));
    }

    function _listOK(address[] memory l) internal pure returns (bool) {
        uint256 n = l.length;
        if (n == 0 || n > 8) return false;
        for (uint256 i = 0; i < n; i++) {
            if (l[i] == address(0)) return false;
            for (uint256 j = 0; j < i; j++) {
                if (l[j] == l[i]) return false;
            }
        }
        return true;
    }

    // ------------------------------------------------------------------
    // the gate and the company's execution, read off the company's state
    // ------------------------------------------------------------------

    /// Whether a payment of `deal`'s subscription is held back: a finalized
    /// issue stands whose first call is this book's note of `deal`, and the
    /// payment is not the firing of that issue.
    function _gate(bytes32 deal, uint256 firing) internal view returns (bool) {
        uint256 h = co.standing();
        if (h == 0 || h == firing) return false;
        MProp storage p = mp[h - 1];
        return p.firstToBook && p.firstIsNote && p.firstLen >= 36 && p.firstWord == deal;
    }

    /// The company's answer to the book's `executeProposal(pid)`, by the rules
    /// of the company's documentation over its views.
    function _execErr(uint256 pid) internal view returns (bytes4) {
        if (co.successor() != address(0)) return Chelek.Closed.selector;
        (, Chelek.State st, bool structural, uint256 dl, uint256 ex,,,,,, uint256 aff) = co.proposalOf(pid);
        if (st != Chelek.State.Pending && st != Chelek.State.Final) return Chelek.NotPending.selector;
        uint256 t = _now();
        if (t > ex) return Chelek.AfterExpiry.selector;
        uint256 sc = co.seatCount();
        uint256 standing = co.standing();
        if (st == Chelek.State.Pending) {
            bool early = t < dl;
            if (early && (standing != 0 || aff != sc)) return Chelek.BeforeDeadline.selector;
            if (structural && 2 * aff <= sc) return Chelek.NoMajority.selector;
        }
        MProp storage p = mp[pid];
        if (p.nIssue != 0) {
            if (standing != pid + 1 && standing != 0) return Chelek.Held.selector;
            if (p.amount != 0 || p.payer != p.holder) {
                if (sc != co.seatsAtPosting(pid)) return Chelek.SeatsChanged.selector;
                if (p.payer != address(book)) return Chelek.NotPayer.selector;
            }
            if (p.amount != 0) return Chelek.PullFailed.selector;
        }
        return OK;
    }

    // ------------------------------------------------------------------
    // the book's entries
    // ------------------------------------------------------------------

    function _doBid(address who, uint256 t, uint256 price, uint256 n, uint256 until, uint256 posted, address payer, bool across, address[] memory list)
        internal
    {
        if (nB >= CAP) return;
        uint256 count = co.proposalCount();
        bytes4 want = OK;
        if (across && !_listOK(list)) want = ChelekBook.BadList.selector;
        else if (!_isCur(who)) want = ChelekBook.NotCurrent.selector;
        else if (!_admitted(who)) want = ChelekBook.NotAdmitted.selector;
        else if (payer != who) want = ChelekBook.BadPayer.selector;
        else if (price == 0 || n == 0 || until <= _now() || (!across && count > posted)) want = ChelekBook.BadBid.selector;
        else if (_refusesPull(t, price * n)) want = ChelekBook.PullFailed.selector;
        _snap();
        uint256 id = nB + 1;
        if (want == OK && t == 1) hook.arm(1, id, 0, bytes32(0), who, n);
        bytes memory data = across
            ? abi.encodeCall(ChelekBook.bidAcross, (tks[t], price, n, payer, list, until))
            : abi.encodeCall(ChelekBook.bid, (tks[t], price, n, payer, until, posted));
        (bool ok, bytes memory ret) = _call(who, data);
        string memory what = across ? "bidAcross" : "bid";
        if (_expect(ok, ret, want, what)) {
            if (abi.decode(ret, (uint256)) != id) _fail("bid id");
            uint256 set_;
            if (across) {
                sets.push(list);
                set_ = sets.length - 1;
            }
            mb[id] = MBid(who, payer, tks[t], price, n, until, set_, across ? 0 : posted);
            nB = id;
            escrow[t] += price * n;
            _exp(t, address(book), int256(price * n));
            _exp(t, payer, -int256(price * n));
            _until(until);
            _c(what);
            _cmpBid(id);
        } else if (want == ChelekBook.BadBid.selector && !across && count > posted && price != 0 && n != 0 && until > _now()) {
            _c("an order below the count refused");
        } else if (want == ChelekBook.PullFailed.selector) {
            _c("a token refused");
        }
        _after(what);
    }

    function _doSell(address who, uint256 t, uint256 n, uint256 minPrice, uint256[] memory ids, address[] memory buyers, address to)
        internal
    {
        bytes4 want = OK;
        uint256[] memory fill = new uint256[](ids.length);
        uint256 sold;
        uint256 proceeds;
        if (!_isCur(who)) {
            want = ChelekBook.NotCurrent.selector;
        } else if (_copies()) {
            want = ChelekBook.NotAlone.selector;
        } else if (n == 0 || to == address(0)) {
            want = ChelekBook.BadSale.selector;
        } else {
            uint256 count = co.proposalCount();
            uint256 free = seats[who] - held[who];
            for (uint256 i = 0; i < ids.length && sold < n; i++) {
                MBid storage b = mb[ids[i]];
                uint256 left = b.seats;
                bool gone = b.bidder == address(0);
                for (uint256 j = 0; j < i; j++) {
                    if (ids[j] == ids[i] && fill[j] != 0) {
                        left -= fill[j];
                        if (left == 0) gone = true;
                    }
                }
                if (
                    gone || b.bidder == who || b.token != tks[t] || b.price < minPrice || b.set != 0 || _now() > b.until
                        || count > b.posted
                ) continue;
                if (buyers.length != 0) {
                    bool named;
                    for (uint256 j = 0; j < buyers.length; j++) {
                        if (buyers[j] == b.bidder) named = true;
                    }
                    if (!named) continue;
                }
                uint256 k = n - sold;
                if (k > left) k = left;
                if (sold + k > free) {
                    want = Chelek.BadSeats.selector;
                    break;
                }
                fill[i] = k;
                sold += k;
                proceeds += b.price * k;
            }
            if (want == OK) {
                if (sold == 0) want = ChelekBook.NothingSold.selector;
                else if (_refusesSend(t)) want = ChelekBook.TransferFailed.selector;
            }
        }
        _c(string.concat("sell want ", vm.toString(abi.encodePacked(want))));
        _snap();
        if (want == OK && t == 1) {
            for (uint256 i = 0; i < ids.length; i++) {
                if (fill[i] != 0) {
                    uint256 after_ = mb[ids[i]].seats;
                    for (uint256 j = 0; j <= i; j++) {
                        if (ids[j] == ids[i]) after_ -= fill[j];
                    }
                    hook.arm(3, ids[i], 0, bytes32(0), address(0), after_);
                    break;
                }
            }
        }
        (bool ok, bytes memory ret) = _call(who, abi.encodeCall(ChelekBook.sell, (tks[t], n, minPrice, buyers, ids, to)));
        if (_expect(ok, ret, want, "sell")) {
            (uint256 s_, uint256 p_) = abi.decode(ret, (uint256, uint256));
            if (s_ != sold || p_ != proceeds) _fail("sell answered other than the model");
            uint256 count = co.proposalCount();
            for (uint256 i = 0; i < ids.length; i++) {
                uint256 k = fill[i];
                if (k == 0) continue;
                MBid storage b = mb[ids[i]];
                if (count > b.posted) _fail("a bid with no signers filled past the count it names");
                address bidder = b.bidder;
                escrow[t] -= b.price * k;
                seats[who] -= k;
                seats[bidder] += k;
                if (b.seats == k) delete mb[ids[i]];
                else b.seats -= k;
                _cmpBid(ids[i]);
            }
            _exp(t, address(book), -int256(proceeds));
            _exp(t, to, int256(_net(t, proceeds)));
            _c("sell");
        } else if (want == ChelekBook.NotAlone.selector) {
            _c("NotAlone");
        }
        _after("sell");
    }

    function _doWithdraw(uint256 id, address caller) internal {
        MBid storage b = mb[id];
        uint256 t = _ti(b.token);
        bool early = _now() <= b.until;
        uint256 amount = b.price * b.seats;
        bytes4 want = OK;
        if (b.bidder == address(0) || (early && (b.set != 0 || co.proposalCount() <= b.posted))) {
            want = ChelekBook.NotWithdrawable.selector;
        } else if (amount != 0 && _refusesSend(t)) {
            want = ChelekBook.TransferFailed.selector;
        }
        _snap();
        if (want == OK && t == 1 && amount != 0) hook.arm(3, id, 0, bytes32(0), address(0), 0);
        address payer = b.payer;
        (bool ok, bytes memory ret) = _call(caller, abi.encodeCall(ChelekBook.withdraw, (id)));
        if (_expect(ok, ret, want, "withdraw")) {
            delete mb[id];
            escrow[t] -= amount;
            if (amount != 0) {
                _exp(t, address(book), -int256(amount));
                _exp(t, _cur(payer), int256(_net(t, amount)));
            }
            _c(early ? "withdraw early" : "withdraw");
            _cmpBid(id);
        }
        _after("withdraw");
    }

    function _doSellAcross(address who, uint256 id, uint256 n, uint256 until, address to) internal {
        if (nL >= CAP || nF >= CAP) return;
        MBid storage b = mb[id];
        bytes4 want = OK;
        if (!_isCur(who)) {
            want = ChelekBook.NotCurrent.selector;
        } else if (
            b.bidder == address(0) || b.bidder == who || b.set == 0 || to == address(0) || n == 0 || n > b.seats || until <= _now()
                || until > b.until
        ) {
            want = ChelekBook.BadSale.selector;
        } else if (n > seats[who] - held[who]) {
            want = Chelek.BadSeats.selector;
        }
        _c(string.concat("sellAcross want ", vm.toString(abi.encodePacked(want))));
        _snap();
        (bool ok, bytes memory ret) = _call(who, abi.encodeCall(ChelekBook.sellAcross, (id, n, to, until)));
        if (_expect(ok, ret, want, "sellAcross")) {
            uint256 lk = nL + 1;
            uint256 fz = nF + 1;
            bytes32 deal = _deal(lk);
            (bytes32 d_, uint256 f_, uint256 l_) = abi.decode(ret, (bytes32, uint256, uint256));
            if (d_ != deal || f_ != fz || l_ != lk) _fail("sellAcross answered other than the model");
            uint256 t = _ti(b.token);
            ml[lk] = MLock(b.payer, b.token, to, true, false, b.price * n, deal, 0, until, n, id, b.bidder, 0);
            mf[fz] = MFreeze(who, b.bidder, true, n, deal, b.set, until, lk);
            (nL, nF) = (lk, fz);
            b.seats -= n;
            escrow[t] -= b.price * n;
            locked[t] += b.price * n;
            held[who] += n;
            _until(until);
            _c("sellAcross");
            _cmpBid(id);
            _cmpLock(lk);
            _cmpFreeze(fz);
        }
        _after("sellAcross");
    }

    function _doFreeze(address who, address to, uint256 n, address[] memory list, uint256 until, bytes32 deal) internal {
        if (nF >= CAP) return;
        bytes4 want = OK;
        if (!_isCur(who)) want = ChelekBook.NotCurrent.selector;
        else if (!_admitted(to)) want = ChelekBook.NotAdmitted.selector;
        else if (until <= _now()) want = ChelekBook.TooLate.selector;
        else if (!_listOK(list)) want = ChelekBook.BadList.selector;
        else if (n == 0 || n > seats[who] - held[who]) want = Chelek.BadSeats.selector;
        _snap();
        (bool ok, bytes memory ret) = _call(who, abi.encodeCall(ChelekBook.freeze, (deal, to, n, list, until)));
        if (_expect(ok, ret, want, "freeze")) {
            uint256 fz = nF + 1;
            if (abi.decode(ret, (uint256)) != fz) _fail("freeze id");
            sets.push(list);
            mf[fz] = MFreeze(who, to, true, n, deal, sets.length - 1, until, 0);
            nF = fz;
            held[who] += n;
            _until(until);
            _c("freeze");
            _cmpFreeze(fz);
        }
        _after("freeze");
    }

    function _payLock(uint256 lk) internal {
        MLock storage k = ml[lk];
        uint256 t = _ti(k.token);
        k.live = false;
        k.paid = true;
        locked[t] -= k.amount;
        _exp(t, address(book), -int256(k.amount));
        _exp(t, k.payee, int256(_net(t, k.amount)));
    }

    function _doRelease(uint256 id, uint256 mode, address caller) internal {
        MFreeze storage f = mf[id];
        address[] memory list = sets[f.set];
        bytes[] memory sigs = _sigs(f.deal, list.length == 0 ? _goodList(mode) : list, mode);
        uint256 lk = f.tied;
        bool pays = lk != 0 && ml[lk].live;
        bytes4 want = OK;
        if (!f.live) want = ChelekBook.NotLive.selector;
        else if (_now() > f.until) want = ChelekBook.TooLate.selector;
        else if (!_rcptOK(f.deal, list, sigs)) want = ChelekBook.BadReceipt.selector;
        else if (pays && _refusesSend(_ti(ml[lk].token))) want = ChelekBook.TransferFailed.selector;
        _snap();
        if (want == OK && pays && _ti(ml[lk].token) == 1) hook.arm(4, lk, id, bytes32(0), address(0), 0);
        (bool ok, bytes memory ret) = _call(caller, abi.encodeCall(ChelekBook.release, (id, sigs)));
        if (_expect(ok, ret, want, "release")) {
            f.live = false;
            held[f.seller] -= f.seats;
            if (f.to != f.seller) {
                seats[f.seller] -= f.seats;
                seats[f.to] += f.seats;
            }
            if (pays) {
                if (ml[lk].bidId == 0) _fail("a release paid a subscription");
                _payLock(lk);
                _cmpLock(lk);
                _c("release paid a sale");
            } else {
                _c("release");
            }
            _cmpFreeze(id);
        }
        _after("release");
    }

    function _doThaw(uint256 id, address caller) internal {
        MFreeze storage f = mf[id];
        bytes4 want = OK;
        if (!f.live) want = ChelekBook.NotLive.selector;
        else if (_now() <= f.until) want = ChelekBook.TooEarly.selector;
        _snap();
        (bool ok, bytes memory ret) = _call(caller, abi.encodeCall(ChelekBook.thaw, (id)));
        if (_expect(ok, ret, want, "thaw")) {
            f.live = false;
            held[f.seller] -= f.seats;
            _c("thaw");
            _cmpFreeze(id);
        }
        _after("thaw");
    }

    function _doSubscribe(address who, uint256 t, uint256 price, uint256 n, uint256 until, uint256 posted, address payer, bool across, address[] memory list)
        internal
    {
        if (nL >= CAP) return;
        uint256 count = co.proposalCount();
        bytes4 want = OK;
        if (across && !_listOK(list)) want = ChelekBook.BadList.selector;
        else if (!_isCur(who)) want = ChelekBook.NotCurrent.selector;
        else if (!_admitted(who)) want = ChelekBook.NotAdmitted.selector;
        else if (payer != who) want = ChelekBook.BadPayer.selector;
        else if (price == 0 || n == 0 || until <= _now() || (!across && count > posted)) want = ChelekBook.BadBid.selector;
        else if (_refusesPull(t, price * n)) want = ChelekBook.PullFailed.selector;
        uint256 lk = nL + 1;
        bytes32 deal = _deal(lk);
        _snap();
        if (want == OK && t == 1) hook.arm(2, lk, 0, deal, address(0), 0);
        bytes memory data = across
            ? abi.encodeCall(ChelekBook.subscribeAcross, (tks[t], price, n, payer, list, until))
            : abi.encodeCall(ChelekBook.subscribe, (tks[t], price, n, payer, until, posted));
        (bool ok, bytes memory ret) = _call(who, data);
        string memory what = across ? "subscribeAcross" : "subscribe";
        if (_expect(ok, ret, want, what)) {
            (bytes32 d_, uint256 l_) = abi.decode(ret, (bytes32, uint256));
            if (d_ != deal || l_ != lk) _fail("subscribe answered other than the model");
            uint256 set_;
            if (across) {
                sets.push(list);
                set_ = sets.length - 1;
            }
            ml[lk] = MLock(payer, tks[t], wallet, true, false, price * n, deal, set_, until, n, 0, who, across ? 0 : posted);
            nL = lk;
            msub[deal] = lk;
            locked[t] += price * n;
            _exp(t, address(book), int256(price * n));
            _exp(t, payer, -int256(price * n));
            _until(until);
            _c(what);
            _cmpLock(lk);
        } else if (want == ChelekBook.BadBid.selector && !across && count > posted && price != 0 && n != 0 && until > _now()) {
            _c("an order below the count refused");
        }
        _after(what);
    }

    function _doCollect(uint256 id, uint256 mode, address caller) internal {
        MLock storage k = ml[id];
        address[] memory list = sets[k.set];
        bytes[] memory sigs = _sigs(k.deal, list.length == 0 ? _goodList(mode) : list, mode);
        uint256 t = _ti(k.token);
        bool beside = co.standing() != 0;
        bytes4 want = OK;
        if (!k.live) want = ChelekBook.NotLive.selector;
        else if (_now() > k.until) want = ChelekBook.TooLate.selector;
        else if (_gate(k.deal, 0)) want = ChelekBook.TooEarly.selector;
        else if (!_rcptOK(k.deal, list, sigs)) want = ChelekBook.BadReceipt.selector;
        else if (_refusesSend(t)) want = ChelekBook.TransferFailed.selector;
        _snap();
        if (want == OK && t == 1) hook.arm(4, id, 0, bytes32(0), address(0), 0);
        (bool ok, bytes memory ret) = _call(caller, abi.encodeCall(ChelekBook.collect, (id, sigs)));
        if (_expect(ok, ret, want, "collect")) {
            if (k.bidId != 0) _fail("collect paid the price of a sale");
            if (_gate(k.deal, 0)) _fail("collect paid while the deal's own minting stands");
            _payLock(id);
            _cmpLock(id);
            _c(beside ? "a payment made while an issue naming another deal stands" : "collect");
        } else if (want == ChelekBook.TooEarly.selector) {
            _c("a payment refused while the deal's own minting stands");
        }
        _after("collect");
    }

    function _doUnlock(uint256 id, address caller) internal {
        MLock storage k = ml[id];
        uint256 t = _ti(k.token);
        bool early = _now() <= k.until;
        bool restore = k.bidId != 0 && _now() <= mb[k.bidId].until;
        bytes4 want = OK;
        if (!k.live) want = ChelekBook.NotLive.selector;
        else if (early && (k.bidId != 0 || k.set != 0 || co.proposalCount() <= k.posted)) want = ChelekBook.TooEarly.selector;
        else if (!restore && _refusesSend(t)) want = ChelekBook.TransferFailed.selector;
        _snap();
        if (want == OK && !restore && t == 1) hook.arm(5, id, 0, bytes32(0), address(0), 0);
        (bool ok, bytes memory ret) = _call(caller, abi.encodeCall(ChelekBook.unlock, (id)));
        if (_expect(ok, ret, want, "unlock")) {
            k.live = false;
            locked[t] -= k.amount;
            if (restore) {
                mb[k.bidId].seats += k.seats;
                escrow[t] += k.amount;
                _cmpBid(k.bidId);
                _c("restore");
            } else {
                _exp(t, address(book), -int256(k.amount));
                _exp(t, _cur(k.payer), int256(_net(t, k.amount)));
                _c(early ? "unlock early" : "unlock");
            }
            _cmpLock(id);
        }
        _after("unlock");
    }

    function _doMint(uint256 pid, uint256 mode, address caller) internal {
        bool exists = pid < co.proposalCount();
        MProp storage p = mp[pid];
        address[] memory nsg = noteSg[pid];
        uint256 lk = msub[p.noteDeal];
        address[] memory target = nsg.length != 0 ? nsg : (lk != 0 ? sets[ml[lk].set] : new address[](0));
        bytes[] memory sigs = mode % 9 == 8 ? new bytes[](0) : _sigs(p.noteDeal, target, mode);
        bool pays;
        bytes4 want = OK;
        if (!exists) {
            want = ANY;
        } else if (!p.firstToBook || p.firstLen < 4 || !p.firstIsNote) {
            want = ChelekBook.BadNote.selector;
        } else if (!p.decodable) {
            want = ANY;
        } else if (_now() > p.noteUntil) {
            want = ChelekBook.TooLate.selector;
        } else if (nsg.length == 0) {
            if (_copies()) {
                want = ChelekBook.NotAlone.selector;
            } else if (lk == 0 || p.nCalls != 1) {
                want = ChelekBook.BadNote.selector;
            } else {
                MLock storage q = ml[lk];
                uint256 count = co.proposalCount();
                if (p.nIssue != 1 || count != pid + 1 || count > q.posted) want = ChelekBook.BadNote.selector;
                else if (p.holder != q.buyer || p.payer != address(book) || p.seats != q.seats || p.amount != 0) want = ChelekBook.BadNote.selector;
            }
        } else if (!_rcptOK(p.noteDeal, nsg, sigs)) {
            want = ChelekBook.BadReceipt.selector;
        }
        if (want == OK && lk != 0) {
            MLock storage k = ml[lk];
            if (k.live) {
                if (_now() > k.until) want = ChelekBook.TooLate.selector;
                else if (k.set == 0 ? nsg.length != 0 : !_rcptOK(p.noteDeal, sets[k.set], sigs)) want = ChelekBook.BadReceipt.selector;
                else if (_gate(p.noteDeal, pid + 1)) want = ChelekBook.TooEarly.selector;
                else if (_refusesSend(_ti(k.token))) want = ChelekBook.TransferFailed.selector;
                else pays = true;
            } else if (!k.paid) {
                want = ChelekBook.NotLive.selector;
            }
        }
        if (want == OK) want = _execErr(pid);
        bool ownStands = exists && co.standing() == pid + 1;
        _snap();
        if (want == OK && pays && _ti(ml[lk].token) == 1) hook.arm(4, lk, 0, bytes32(0), address(0), 0);
        (bool ok, bytes memory ret) = _call(caller, abi.encodeCall(ChelekBook.mint, (pid, sigs)));
        if (!ok && bytes4(ret) == ChelekBook.NotAlone.selector && want != ChelekBook.NotAlone.selector) {
            _fail(string.concat("mint NotAlone; copies of the company: ", vm.toString(ChelekCopies(COPIES_).chainsOf(address(co)).length)));
        }
        if (_expect(ok, ret, want, "mint")) {
            if (pays) {
                if (ml[lk].bidId != 0) _fail("mint paid the price of a sale");
                _payLock(lk);
                _cmpLock(lk);
                if (nsg.length == 0) {
                    uint256 count = co.proposalCount();
                    if (count != pid + 1 || count > ml[lk].posted) _fail("an unsigned minting fired past the count it names");
                    _c("mint unsigned");
                } else {
                    _c(ownStands ? "a payment made with the firing of its own standing minting" : "mint signed");
                }
            } else {
                _c("mint paying nothing");
            }
            if (p.nIssue == 1 && _ai(p.holder) != 99) seats[p.holder] += p.seats;
        } else if (want == ChelekBook.TooEarly.selector) {
            _c("a payment refused while the deal's own minting stands");
        } else if (want == ChelekBook.BadNote.selector && nsg.length == 0 && p.decodable && lk != 0) {
            _c("an unsigned minting refused");
        }
        _after("mint");
        _syncSeats();
    }

    // ------------------------------------------------------------------
    // the company's side (out of scope: driven, never predicted)
    // ------------------------------------------------------------------

    function _record(uint256 pid, Chelek.Call[] memory calls, Chelek.Issue[] memory issue, bool decodable, bytes32 noteDeal, address[] memory nsg, uint256 noteUntil)
        internal
    {
        MProp storage p = mp[pid];
        p.nCalls = calls.length;
        if (calls.length != 0) {
            bytes memory d = calls[0].data;
            p.firstToBook = calls[0].to == address(book);
            p.firstLen = d.length;
            p.firstIsNote = d.length >= 4 && bytes4(d) == ChelekBook.note.selector;
            if (d.length >= 36) {
                bytes32 w;
                assembly ("memory-safe") {
                    w := mload(add(d, 36))
                }
                p.firstWord = w;
            }
        }
        p.decodable = decodable;
        p.noteDeal = noteDeal;
        p.noteUntil = noteUntil;
        noteSg[pid] = nsg;
        p.nIssue = issue.length;
        if (issue.length != 0) {
            (p.holder, p.payer, p.seats, p.amount) = (issue[0].holder, issue[0].payer, issue[0].seats, issue[0].amount);
        }
    }

    function _propose(Chelek.Call[] memory calls, address token, Chelek.Issue[] memory issue) internal returns (bool, uint256) {
        vm.prank(A);
        try co.propose(0, calls, token, 0, issue, keccak256("fa4")) returns (uint256 id) {
            return (true, id);
        } catch {
            return (false, 0);
        }
    }

    function _one(address to, bytes memory data) internal pure returns (Chelek.Call[] memory c) {
        c = new Chelek.Call[](1);
        c[0] = Chelek.Call(to, 0, data);
    }

    function _issue(address holder, address payer, uint256 n, uint256 amount) internal pure returns (Chelek.Issue[] memory i) {
        i = new Chelek.Issue[](1);
        i[0] = Chelek.Issue(holder, payer, n, amount);
    }

    /// A proposal for the lock `lk` in one of thirteen shapes; answers its id
    /// and whether it was posted.
    function _postFor(uint256 lk, uint256 shape, uint256 noteUntil, uint256 seed) internal returns (bool posted, uint256 pid) {
        MLock storage k = ml[lk];
        bytes32 deal = k.deal;
        address[] memory nsg = sets[k.set];
        uint256 s = shape % 13;
        if (s == 1) nsg = _goodList(seed);
        if (s == 8) deal = keccak256(abi.encode(deal, seed));
        address buyer = k.buyer == address(0) ? X : k.buyer;
        uint256 n = k.seats == 0 ? 1 : k.seats;
        bytes memory note = abi.encodeCall(ChelekBook.note, (deal, nsg, noteUntil));
        Chelek.Call[] memory calls = _one(address(book), note);
        Chelek.Issue[] memory issue = _issue(buyer, address(book), n, 0);
        bool decodable = true;
        if (s == 2) {
            issue = new Chelek.Issue[](0);
        } else if (s == 3) {
            calls = new Chelek.Call[](2);
            calls[0] = Chelek.Call(address(book), 0, note);
            calls[1] = Chelek.Call(tks[0], 0, abi.encodeCall(IFA4Bal.balanceOf, (address(book))));
        } else if (s == 4) {
            issue[0].holder = buyer == X ? Y : X;
        } else if (s == 5) {
            issue[0].seats = n + 1;
        } else if (s == 6) {
            issue[0].payer = buyer;
        } else if (s == 7) {
            issue[0].amount = 1;
        } else if (s == 9) {
            calls[0].data = abi.encodePacked(ChelekBook.note.selector, deal, bytes3(0xabcdef));
            decodable = false;
        } else if (s == 10) {
            calls[0].data = abi.encodePacked(ChelekBook.note.selector, bytes31(deal));
            decodable = false;
        } else if (s == 11) {
            calls[0].to = tks[0];
        } else if (s == 12) {
            calls = new Chelek.Call[](2);
            calls[0] = Chelek.Call(tks[0], 0, abi.encodeCall(IFA4Bal.balanceOf, (address(book))));
            calls[1] = Chelek.Call(address(book), 0, note);
        }
        (posted, pid) = _propose(calls, issue.length == 0 ? address(0) : tks[0], issue);
        if (posted) {
            _record(pid, calls, issue, decodable, deal, nsg, noteUntil);
            _c("post a minting");
        }
    }

    function _postOther(uint256 kind, uint256 seed) internal returns (bool posted, uint256 pid) {
        uint256 s = kind % 5;
        bytes32 od;
        uint256 ou;
        Chelek.Call[] memory calls = _one(tks[0], abi.encodeCall(IFA4Bal.balanceOf, (A)));
        Chelek.Issue[] memory issue = new Chelek.Issue[](0);
        if (s == 1) {
            calls = new Chelek.Call[](0);
            issue = _issue(A, A, 1, 0);
        } else if (s == 2) {
            od = keccak256(abi.encode("another", seed));
            ou = _now() + WIN;
            calls = _one(address(book), abi.encodeCall(ChelekBook.note, (od, new address[](0), ou)));
            issue = _issue(A, A, 1, 0);
        } else if (s == 3) {
            bytes32 d = nL == 0 ? bytes32(seed) : ml[1 + seed % nL].deal;
            calls = _one(address(book), abi.encodeCall(ChelekBook.subscriptionOf, (d)));
            issue = _issue(B, B, 1, 0);
        } else if (s == 4) {
            calls = _one(wallet, abi.encodeWithSignature("pay(address,address,uint256)", tks[0], A, 1));
        }
        (posted, pid) = _propose(calls, issue.length == 0 ? address(0) : tks[0], issue);
        if (posted) {
            _record(pid, calls, issue, true, od, new address[](0), ou);
            _c("post another proposal");
        }
    }

    function _affirmAll(uint256 pid, bool all) internal {
        address[] memory hs = co.holders();
        for (uint256 i = 0; i < hs.length; i++) {
            if (!all && hs[i] != A && hs[i] != B) continue;
            if (!_isCur(hs[i])) continue;
            vm.prank(hs[i]);
            try co.affirm(pid) {} catch {}
        }
    }

    function _toDeadline(uint256 pid) internal {
        (,,, uint256 dl,,,,,,,) = co.proposalOf(pid);
        if (dl > _now()) vm.warp(dl);
    }

    function _finalize(uint256 pid) internal returns (bool) {
        vm.prank(T);
        try co.finalize(pid) {
            _c("finalize");
            return true;
        } catch {
            return false;
        }
    }

    function _act(Chelek.Call[] memory calls) internal {
        (bool posted, uint256 pid) = _propose(calls, address(0), new Chelek.Issue[](0));
        if (!posted) return;
        _record(pid, calls, new Chelek.Issue[](0), true, bytes32(0), new address[](0), 0);
        _affirmAll(pid, true);
        _toDeadline(pid);
        vm.prank(T);
        try co.executeProposal(pid) {} catch {}
        _syncSeats();
    }

    // ------------------------------------------------------------------
    // the fuzzer's actions: three words each
    // ------------------------------------------------------------------

    /// The latest bid of the kind asked that still stands, three times in four; else any number.
    function _pickBid(uint256 w, bool signed) internal view returns (uint256) {
        if (w % 4 != 0) {
            for (uint256 i = nB; i >= 1; i--) {
                MBid storage b = mb[i];
                if (
                    b.bidder != address(0) && (b.set != 0) == signed && b.until > _now() && b.seats != 0
                        && (signed || co.proposalCount() <= b.posted)
                ) return i;
            }
        }
        return (w >> 4) % (nB + 2);
    }

    /// The latest live lock, a subscription with signers where `signed`, three times in four.
    function _pickLock(uint256 w, bool signed) internal view returns (uint256) {
        if (w % 4 != 0) {
            for (uint256 i = nL; i >= 1; i--) {
                MLock storage k = ml[i];
                if (k.live && (!signed || (k.bidId == 0 && k.set != 0))) return i;
            }
        }
        return (w >> 4) % (nL + 2);
    }

    function _pickFreeze(uint256 w) internal view returns (uint256) {
        if (w % 4 != 0) {
            for (uint256 i = nF; i >= 1; i--) {
                if (mf[i].live) return i;
            }
        }
        return (w >> 4) % (nF + 2);
    }

    function _buyer(uint256 w) internal view returns (address) {
        uint256 i = w % 8;
        return i < 2 ? _cur(X) : i < 4 ? _cur(Y) : i < 6 ? Z : i == 6 ? X : Y2;
    }

    function _seller(uint256 w) internal view returns (address) {
        uint256 i = w % 8;
        return i < 2 ? A : i < 4 ? B : i == 4 ? C : i == 5 ? _cur(X) : i == 6 ? _cur(Y) : Z;
    }

    function _deadline(uint256 w) internal view returns (uint256) {
        if (w % 9 == 0) return _now();
        return _now() + 1 + w % (12 * WIN);
    }

    function _posted(uint256 w) internal view returns (uint256 c) {
        c = co.proposalCount();
        uint256 m = w % 6;
        if (m == 0 || m == 5) return c + 1 + (w >> 8) % 4;
        if (m == 1 && c != 0) return c - 1;
    }

    function aBid(uint256 a, uint256 b, uint256 c) external {
        address who = _buyer(a);
        address payer = (a >> 8) % 11 == 0 ? (who == X ? Y : X) : who;
        uint256 price = (b % 13 == 0) ? 0 : 1 + (b >> 8) % 900;
        uint256 n = (b >> 20) % 7 == 0 ? 0 : 1 + (b >> 24) % 4;
        _doBid(who, (a >> 16) % 2, price, n, _deadline(c), _posted(c >> 32), payer, false, new address[](0));
    }

    function aBidAcross(uint256 a, uint256 b, uint256 c) external {
        address who = _buyer(a);
        uint256 price = (b % 13 == 0) ? 0 : 1 + (b >> 8) % 900;
        uint256 n = 1 + (b >> 24) % 4;
        address[] memory l = (c >> 40) % 5 == 0 ? _list(c >> 48) : _goodList(c >> 48);
        _doBid(who, (a >> 16) % 2, price, n, _deadline(c), 0, who, true, l);
    }

    function aSell(uint256 a, uint256 b, uint256 c) external {
        address who = _seller(a);
        uint256 len = 1 + (b >> 4) % 3;
        uint256[] memory ids = new uint256[](len);
        for (uint256 i = 0; i < len; i++) {
            uint256 w = b >> (16 * (i + 1));
            uint256 back = (w >> 8) % 4;
            ids[i] = i == 0 ? _pickBid(w, false) : w % 5 == 0 ? w % (nB + 2) : (nB > back ? nB - back : 0);
        }
        address[] memory buyers = new address[]((c >> 8) % 4 == 0 ? 1 + (c >> 12) % 2 : 0);
        for (uint256 i = 0; i < buyers.length; i++) {
            buyers[i] = _buyer(c >> (20 + 8 * i));
        }
        address to = (c >> 40) % 17 == 0 ? address(0) : (c >> 44) % 2 == 0 ? OUT1 : OUT2;
        uint256 n = (a >> 8) % 11 == 0 ? 0 : 1 + (a >> 12) % 5;
        uint256 minPrice = (c >> 50) % 3 == 0 ? (c >> 52) % 600 : 0;
        uint256 t = (a >> 16) % 2;
        if ((a >> 20) % 4 != 0 && mb[ids[0]].token != address(0)) t = _ti(mb[ids[0]].token);
        _doSell(who, t, n, minPrice, ids, buyers, to);
    }

    function aWithdraw(uint256 a, uint256, uint256) external {
        _doWithdraw(a % 3 == 0 ? a % (nB + 2) : (nB > (a >> 8) % 3 ? nB - (a >> 8) % 3 : 0), T);
    }

    function aSellAcross(uint256 a, uint256 b, uint256 c) external {
        uint256 id = _pickBid(b, true);
        uint256 bu = mb[id].until;
        uint256 m = c % 7;
        uint256 until = m == 0 ? bu + 1 : m == 1 ? _now() : _now() + 1 + (c >> 8) % (2 * WIN);
        if (m > 1 && until > bu && bu > _now()) until = bu;
        address to = (c >> 40) % 19 == 0 ? address(0) : (c >> 44) % 2 == 0 ? OUT1 : OUT2;
        uint256 left = mb[id].seats;
        uint256 n = (a >> 8) % 13 == 0 ? 0 : 1 + (a >> 12) % (left == 0 ? 3 : left < 3 ? left : 3);
        _doSellAcross(_seller(a % 8 < 6 ? a % 5 : a), id, n, until, to);
    }

    function aFreeze(uint256 a, uint256 b, uint256 c) external {
        address who = _seller(a);
        address to = (b % 7 == 0) ? T : _seller(b >> 4);
        uint256 n = (a >> 8) % 13 == 0 ? 0 : 1 + (a >> 12) % 3;
        bytes32 deal = nL != 0 && (b >> 8) % 2 == 0 ? ml[1 + (b >> 12) % nL].deal : keccak256(abi.encode("free deal", b));
        address[] memory l = (c >> 40) % 5 == 0 ? _list(c >> 48) : _goodList(c >> 48);
        _doFreeze(who, to, n, l, _deadline(c), deal);
    }

    function aRelease(uint256 a, uint256 b, uint256) external {
        _doRelease(_pickFreeze(a), b, T);
    }

    function aThaw(uint256 a, uint256, uint256) external {
        _doThaw(_pickFreeze(a), T);
    }

    function aSubscribe(uint256 a, uint256 b, uint256 c) external {
        address who = _buyer(a);
        address payer = (a >> 8) % 11 == 0 ? (who == X ? Y : X) : who;
        uint256 price = (b % 13 == 0) ? 0 : 1 + (b >> 8) % 900;
        uint256 n = 1 + (b >> 24) % 3;
        uint256 posted = (c >> 32) % 3 == 0 ? _posted(c >> 36) : co.proposalCount() + 1;
        _doSubscribe(who, (a >> 16) % 2, price, n, _deadline(c), posted, payer, false, new address[](0));
    }

    function aSubscribeAcross(uint256 a, uint256 b, uint256 c) external {
        address who = _buyer(a);
        uint256 price = (b % 13 == 0) ? 0 : 1 + (b >> 8) % 900;
        uint256 n = 1 + (b >> 24) % 3;
        address[] memory l = (c >> 40) % 5 == 0 ? _list(c >> 48) : _goodList(c >> 48);
        _doSubscribe(who, (a >> 16) % 2, price, n, _deadline(c), 0, who, true, l);
    }

    function aCollect(uint256 a, uint256 b, uint256) external {
        _doCollect(_pickLock(a, true), b, T);
    }

    function aUnlock(uint256 a, uint256, uint256) external {
        _doUnlock(_pickLock(a, false), T);
    }

    function aMint(uint256 a, uint256 b, uint256) external {
        uint256 pc = co.proposalCount();
        _doMint(pc == 0 ? 0 : (a % 4 == 0 ? pc - 1 : a % (pc + 1)), b, T);
    }

    function aPost(uint256 a, uint256 b, uint256 c) external {
        if (nL == 0) return;
        _postFor(1 + a % nL, b, _now() + 1 + c % (5 * WIN), c >> 64);
    }

    function aPostOther(uint256 a, uint256 b, uint256) external {
        _postOther(a, b);
    }

    function aAffirm(uint256 a, uint256 b, uint256) external {
        uint256 pc = co.proposalCount();
        if (pc == 0) return;
        _affirmAll(pc - 1 - a % (pc < 4 ? pc : 4), b % 3 == 0);
    }

    function aObject(uint256 a, uint256, uint256) external {
        uint256 pc = co.proposalCount();
        if (pc == 0) return;
        vm.prank(C);
        try co.object(pc - 1 - a % (pc < 4 ? pc : 4)) {} catch {}
    }

    function aFinalize(uint256 a, uint256, uint256) external {
        uint256 pc = co.proposalCount();
        if (pc == 0) return;
        _finalize(pc - 1 - a % (pc < 6 ? pc : 6));
    }

    function aExecute(uint256 a, uint256, uint256) external {
        uint256 pc = co.proposalCount();
        if (pc == 0) return;
        vm.prank(T);
        try co.executeProposal(pc - 1 - a % (pc < 6 ? pc : 6)) {
            _c("the company executes");
        } catch {}
        _syncSeats();
    }

    function aWarp(uint256 a, uint256, uint256) external {
        vm.warp(_now() + 1 + a % (2 * WIN));
    }

    function aSweep(uint256 a, uint256, uint256) external {
        vm.prank(A);
        (bool ok,) = wallet.call(abi.encodeWithSignature("sweep(address)", tks[a % 2]));
        if (ok) _c("sweep");
    }

    function aCopies(uint256 a, uint256, uint256) external {
        bool on = !_copies();
        if (on && a % 5 != 0) return;
        _act(_one(COPIES_, on ? abi.encodeCall(ChelekCopies.record, (10, address(0xC0B1))) : abi.encodeCall(ChelekCopies.strike, (10))));
        _c(on ? "record a copy" : "strike a copy");
    }

    function aRotate(uint256 a, uint256, uint256) external {
        address from = a % 2 == 0 ? X : Y;
        address to = a % 2 == 0 ? X2 : Y2;
        if (cur[from] != address(0) || (a >> 8) % 4 != 0) return;
        vm.prank(from);
        GaleedSuccessionBook(SUCC).declare(to);
        vm.prank(to);
        GaleedSuccessionBook(SUCC).accede(from);
        cur[from] = to;
        // the new key binds at the company and is funded as a buyer
        vm.startPrank(to);
        co.bindWallet(to, address(0));
        co.acceptFunding(to);
        MockERC20(tks[0]).approve(address(book), type(uint256).max);
        wt.approve(address(book), type(uint256).max);
        vm.stopPrank();
        MockERC20(tks[0]).mint(to, 1e30);
        wt.mint(to, 1e30);
        adm[to] = true;
        _c("rotate");
    }

    function aToken(uint256 a, uint256, uint256) external {
        uint256 m = a % 4;
        if (m == 0) wt.setPaused(!wt.paused());
        else if (m == 1) wt.setFee(!wt.feeOn());
        else {
            wt.setPaused(false);
            wt.setFee(false);
        }
    }

    function aDonate(uint256 a, uint256 b, uint256) external {
        uint256 t = a % 2;
        uint256 amt = 1 + b % 1000;
        if (t == 0) MockERC20(tks[0]).mint(address(book), amt);
        else wt.mint(address(book), amt);
        stray[t] += amt;
    }

    function aClose(uint256 a, uint256, uint256) external {
        // late in a run only: a closed company posts and performs nothing more
        if (a % 17 != 0 || co.successor() != address(0) || nL < 120) return;
        _act(_one(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0xDEAD)))));
        if (co.successor() != address(0)) _c("close");
    }

    /// A subscription's minting carried through: posted, affirmed by every
    /// holder or by A and B, fired at once or at its deadline, maybe finalized first.
    function aFlowMint(uint256 a, uint256 b, uint256 c) external {
        if ((b >> 20) % 2 == 0 && nL < CAP) {
            address who = _buyer(a % 6);
            uint256 until = _now() + 3 * WIN + c % (3 * WIN);
            if ((b >> 24) % 2 == 0) _doSubscribe(who, (a >> 16) % 2, 1 + c % 500, 1 + (c >> 8) % 3, until, co.proposalCount() + 1, who, false, new address[](0));
            else _doSubscribe(who, (a >> 16) % 2, 1 + c % 500, 1 + (c >> 8) % 3, until, 0, who, true, _goodList(c >> 16));
            if (nL != 0) a = nL - 1;
        }
        if (nL == 0) return;
        uint256 lk = 1 + a % nL;
        for (uint256 i = 0; i < nL && (!ml[lk].live || ml[lk].bidId != 0); i++) {
            lk = lk % nL + 1;
        }
        MLock storage k = ml[lk];
        if (!k.live || k.bidId != 0) return;
        uint256 u = k.until;
        (bool posted, uint256 pid) = _postFor(lk, b % 4 == 0 ? 2 : b % 4 == 1 && (b >> 28) % 2 == 0 ? 8 : 0, u > _now() ? u : _now() + WIN, c);
        if (!posted) return;
        bool all = (b >> 8) % 2 == 0;
        _affirmAll(pid, all);
        if (!all || (b >> 12) % 3 == 0) {
            _toDeadline(pid);
            if ((b >> 16) % 2 == 0) _finalize(pid);
        }
        _doMint(pid, c % 5 == 0 ? c : 0, T);
    }

    /// A bid placed and taken at once: a bid with no signers sold into by a
    /// holder, or a bid with signers taken by `sellAcross` and then released
    /// on its receipt, or left to run out and restored into the bid, or left.
    function aFlowTrade(uint256 a, uint256 b, uint256 c) external {
        address who = _buyer(a % 6);
        address seller = a % 3 == 0 ? A : a % 3 == 1 ? B : C;
        uint256 t = (a >> 16) % 2;
        uint256 price = 1 + (c % 700);
        uint256 n = 1 + (c >> 8) % 4;
        if (b % 3 == 0) {
            uint256 before = nB;
            _doBid(who, t, price, n, _now() + 2 * WIN + (c >> 16) % (6 * WIN), co.proposalCount(), who, false, new address[](0));
            if (nB == before) return;
            _doSell(seller, t, 1 + (c >> 24) % n, 0, _ids1(nB), new address[](0), (b >> 4) % 2 == 0 ? OUT1 : OUT2);
            return;
        }
        uint256 bu = _now() + 4 * WIN + (c >> 16) % (6 * WIN);
        uint256 b0 = nB;
        _doBid(who, t, price, n, bu, 0, who, true, _goodList(c >> 32));
        if (nB == b0) return;
        uint256 lu = _now() + WIN + (c >> 40) % (2 * WIN);
        uint256 f0 = nF;
        _doSellAcross(seller, nB, 1 + (c >> 24) % n, lu, (b >> 4) % 2 == 0 ? OUT1 : OUT2);
        if (nF == f0) return;
        uint256 m = (b >> 8) % 3;
        if (m == 0) {
            _doRelease(nF, (b >> 12) % 4 == 0 ? b >> 16 : 0, T);
        } else if (m == 1) {
            vm.warp(lu + 1);
            _doUnlock(nL, T);
            _doThaw(nF, T);
        }
    }

    function _ids1(uint256 id) internal pure returns (uint256[] memory ids) {
        ids = new uint256[](1);
        ids[0] = id;
    }

    /// A payment of a subscription with signers beside a finalized issue: the
    /// deal's own minting or an issue that names another deal or none; paid by
    /// `collect` or by firing a proposal that only notes the deal.
    function aPayBeside(uint256 a, uint256 b, uint256 c) external {
        if (co.standing() != 0) return;
        if ((b >> 20) % 2 == 0 && nL < CAP) {
            address who = _buyer(a % 6);
            _doSubscribe(who, (a >> 16) % 2, 1 + c % 500, 1 + (c >> 8) % 3, _now() + 6 * WIN, 0, who, true, _goodList(c >> 16));
            if (nL != 0) a = nL - 1;
        }
        if (nL == 0) return;
        uint256 lk = 1 + a % nL;
        for (uint256 i = 0; i < nL && (!ml[lk].live || ml[lk].set == 0); i++) {
            lk = lk % nL + 1;
        }
        MLock storage k = ml[lk];
        if (!k.live || k.set == 0) return;
        uint256 u = k.until;
        if (u <= _now() + 2 * WIN) return;
        (bool p1, uint256 noteOnly) = _postFor(lk, 2, u, c);
        if (!p1) return;
        uint256 kind = b % 3;
        bool p2;
        uint256 issueId;
        if (kind == 0) (p2, issueId) = _postFor(lk, 0, u, c);
        else (p2, issueId) = _postOther(kind == 1 ? 1 : 2, c);
        if (!p2) return;
        _affirmAll(noteOnly, true);
        _affirmAll(issueId, true);
        _toDeadline(issueId);
        if (!_finalize(issueId)) return;
        if ((b >> 8) % 2 == 0) _doCollect(lk, 0, T);
        else _doMint(noteOnly, 0, T);
        if (kind == 0) _doMint(issueId, 0, T);
    }

    // ------------------------------------------------------------------
    // the end: everything past every last second, by a stranger
    // ------------------------------------------------------------------

    function finish() external {
        wt.setPaused(false);
        wt.setFee(false);
        vm.warp((maxUntil > _now() ? maxUntil : _now()) + 3 * WIN + 1);
        for (uint256 f = 1; f <= nF; f++) {
            if (mf[f].live) _doThaw(f, T);
        }
        for (uint256 l = 1; l <= nL; l++) {
            if (ml[l].live) _doUnlock(l, T);
        }
        for (uint256 i = 1; i <= nB; i++) {
            if (mb[i].bidder != address(0)) _doWithdraw(i, T);
        }
        for (uint256 t = 0; t < 2; t++) {
            if (escrow[t] != 0 || locked[t] != 0) _fail("the model still owes after the end");
            if (_bal(t, address(book)) != stray[t]) _fail("the book holds more than was sent to it after the end");
        }
        address[8] memory hs = [A, B, C, X, Y, Z, X2, Y2];
        for (uint256 i = 0; i < 8; i++) {
            (uint256 hb,) = co.heldSeats(hs[i], address(book));
            if (hb != 0) _fail("seats still held after the end");
        }
        for (uint256 i = 1; i <= nB; i++) {
            _cmpBid(i);
        }
        for (uint256 i = 1; i <= nL; i++) {
            _cmpLock(i);
        }
        for (uint256 i = 1; i <= nF; i++) {
            _cmpFreeze(i);
        }
    }
}

contract FA4Model is R0Base {
    FA4Handler internal h;
    FA4Token internal wt;
    FA4Hook internal hk;

    function setUp() public {
        setUpR0();
        wt = new FA4Token();
        hk = new FA4Hook(book);
        wt.setHook(address(hk));
        address[3] memory bs = [X, Y, Z];
        for (uint256 i = 0; i < 3; i++) {
            wt.mint(bs[i], 1e30);
            vm.prank(bs[i]);
            wt.approve(address(book), type(uint256).max);
        }
        address[5] memory all = [X, Y, Z, address(0x2001), address(0x2002)];
        for (uint256 i = 0; i < 5; i++) {
            approveBook(co, book, all[i], type(uint256).max);
        }
        (address s4, uint256 k4) = makeAddrAndKey("signer four");
        (address o, uint256 ko) = makeAddrAndKey("outsider");
        h = new FA4Handler(co, book, address(tok), wt, hk, [A, B, C, X, Y, Z], [S1, S2, S3, s4, o], [k1, k2, k3, k4, ko]);
        bytes4[] memory sel = new bytes4[](29);
        sel[28] = FA4Handler.aFlowTrade.selector;
        sel[0] = FA4Handler.aBid.selector;
        sel[1] = FA4Handler.aBidAcross.selector;
        sel[2] = FA4Handler.aSell.selector;
        sel[3] = FA4Handler.aWithdraw.selector;
        sel[4] = FA4Handler.aSellAcross.selector;
        sel[5] = FA4Handler.aFreeze.selector;
        sel[6] = FA4Handler.aRelease.selector;
        sel[7] = FA4Handler.aThaw.selector;
        sel[8] = FA4Handler.aSubscribe.selector;
        sel[9] = FA4Handler.aSubscribeAcross.selector;
        sel[10] = FA4Handler.aCollect.selector;
        sel[11] = FA4Handler.aUnlock.selector;
        sel[12] = FA4Handler.aMint.selector;
        sel[13] = FA4Handler.aPost.selector;
        sel[14] = FA4Handler.aPostOther.selector;
        sel[15] = FA4Handler.aAffirm.selector;
        sel[16] = FA4Handler.aObject.selector;
        sel[17] = FA4Handler.aFinalize.selector;
        sel[18] = FA4Handler.aExecute.selector;
        sel[19] = FA4Handler.aWarp.selector;
        sel[20] = FA4Handler.aSweep.selector;
        sel[21] = FA4Handler.aCopies.selector;
        sel[22] = FA4Handler.aRotate.selector;
        sel[23] = FA4Handler.aToken.selector;
        sel[24] = FA4Handler.aDonate.selector;
        sel[25] = FA4Handler.aClose.selector;
        sel[26] = FA4Handler.aFlowMint.selector;
        sel[27] = FA4Handler.aPayBeside.selector;
        targetSelector(FuzzSelector(address(h), sel));
        targetContract(address(h));
    }

    function invariant_FA4_theBookIsItsModel() public view {
        assertEq(h.bad(), 0, h.why());
    }

    function afterInvariant() public {
        h.finish();
        assertEq(h.bad(), 0, h.why());
    }

    /// A fixed run of FA4_STEPS steps (default 400) from FA4_SEED (default 0xa4):
    /// every step one action of the 28, its words from the seed.
    function test_FA4_fixedRun() public {
        uint256 steps = vm.envOr("FA4_STEPS", uint256(400));
        uint256 seed = vm.envOr("FA4_SEED", uint256(0xa4));
        for (uint256 i = 0; i < steps; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, i)));
            uint256 a = uint256(keccak256(abi.encode(r, 1)));
            uint256 b = uint256(keccak256(abi.encode(r, 2)));
            uint256 c = uint256(keccak256(abi.encode(r, 3)));
            _step(r % 64, a, b, c);
            if (h.bad() != 0) break;
        }
        assertEq(h.bad(), 0, h.why());
        h.finish();
        assertEq(h.bad(), 0, h.why());
        _report();
        if (vm.envOr("FA4_COVER", true)) {
            string[13] memory must = [
                "bid",
                "bidAcross",
                "sell",
                "sellAcross",
                "release paid a sale",
                "restore",
                "subscribe",
                "subscribeAcross",
                "mint signed",
                "collect",
                "withdraw early",
                "a token refused",
                "a payment made while an issue naming another deal stands"
            ];
            for (uint256 i = 0; i < must.length; i++) {
                assertGt(h.covOf(must[i]), 0, must[i]);
            }
        }
        if (vm.envOr("FA4_COVER_ALL", false)) {
            string[7] memory more = [
                "mint unsigned",
                "a payment refused while the deal's own minting stands",
                "a payment made with the firing of its own standing minting",
                "an order below the count refused",
                "an unsigned minting refused",
                "unlock early",
                "NotAlone"
            ];
            for (uint256 i = 0; i < more.length; i++) {
                assertGt(h.covOf(more[i]), 0, more[i]);
            }
        }
    }

    function _report() internal view {
        string[32] memory names = [
            "bid", "bidAcross", "sell", "sellAcross", "release", "release paid a sale", "restore", "thaw", "freeze",
            "subscribe", "subscribeAcross", "mint unsigned", "mint signed", "mint paying nothing", "collect",
            "a payment refused while the deal's own minting stands", "a payment made while an issue naming another deal stands",
            "a payment made with the firing of its own standing minting", "an order below the count refused",
            "an unsigned minting refused", "withdraw", "withdraw early", "unlock", "unlock early", "a token refused",
            "NotAlone", "post a minting", "post another proposal", "finalize", "the company executes", "rotate", "close"
        ];
        for (uint256 i = 0; i < names.length; i++) {
            console.log(names[i], h.covOf(names[i]));
        }
        bytes4[7] memory w = [bytes4(0), ChelekBook.NotCurrent.selector, ChelekBook.NotAlone.selector, ChelekBook.BadSale.selector, ChelekBook.NothingSold.selector, Chelek.BadSeats.selector, ChelekBook.TransferFailed.selector];
        for (uint256 i = 0; i < 7; i++) {
            console.log("sell want", vm.toString(abi.encodePacked(w[i])), h.covOf(string.concat("sell want ", vm.toString(abi.encodePacked(w[i])))));
        }
        bytes4[4] memory v = [bytes4(0), ChelekBook.NotCurrent.selector, ChelekBook.BadSale.selector, Chelek.BadSeats.selector];
        for (uint256 i = 0; i < 4; i++) {
            console.log("sellAcross want", vm.toString(abi.encodePacked(v[i])), h.covOf(string.concat("sellAcross want ", vm.toString(abi.encodePacked(v[i])))));
        }
    }

    function coverage(string memory s) external view returns (uint256) {
        return h.covOf(s);
    }

    /// Weights: the book's entries most, the flows next, the company's side and the faults least.
    function _step(uint256 r, uint256 a, uint256 b, uint256 c) internal {
        if (r < 4) h.aBid(a, b, c);
        else if (r < 8) h.aBidAcross(a, b, c);
        else if (r < 12 || r == 39) h.aSell(a, b, c);
        else if (r < 14) h.aWithdraw(a, b, c);
        else if (r < 18) h.aSellAcross(a, b, c);
        else if (r < 20) h.aFreeze(a, b, c);
        else if (r < 24) h.aRelease(a, b, c);
        else if (r < 25) h.aThaw(a, b, c);
        else if (r < 28) h.aSubscribe(a, b, c);
        else if (r < 31) h.aSubscribeAcross(a, b, c);
        else if (r < 34) h.aCollect(a, b, c);
        else if (r < 36) h.aUnlock(a, b, c);
        else if (r < 38) h.aMint(a, b, c);
        else if (r < 39) h.aPost(a, b, c);
        else if (r < 41) h.aPostOther(a, b, c);
        else if (r < 42) h.aAffirm(a, b, c);
        else if (r < 43) h.aObject(a, b, c);
        else if (r < 44) h.aFinalize(a, b, c);
        else if (r < 45) h.aExecute(a, b, c);
        else if (r < 47) h.aWarp(a, b, c);
        else if (r < 49) h.aFlowTrade(a, b, c);
        else if (r < 50) h.aSweep(a, b, c);
        else if (r < 51) h.aCopies(a, b, c);
        else if (r < 52) h.aRotate(a, b, c);
        else if (r < 54) h.aToken(a, b, c);
        else if (r < 55) h.aDonate(a, b, c);
        else if (r < 56) h.aClose(a, b, c);
        else if (r < 59) h.aFlowMint(a, b, c);
        else if (r < 61) h.aFlowTrade(a, b, c);
        else h.aPayBeside(a, b, c);
    }
}
