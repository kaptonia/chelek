// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {TokCore, PlainTok, MuteTok, HookTok, FeeTok} from "./FuzzTokens.sol";

/// Paused and lying by turns: mode 1 reverts every transfer, mode 2
/// answers false and moves nothing.
contract ModeTok is TokCore {
    uint8 public mode;

    function setMode(uint8 m) external {
        mode = m;
    }

    function approve(address s, uint256 v) external returns (bool) {
        _approveCore(s, v);
        return true;
    }

    function transfer(address to, uint256 v) external returns (bool) {
        require(mode != 1, "paused");
        if (mode == 2) return false;
        _move(msg.sender, to, v);
        return true;
    }

    function transferFrom(address f, address t, uint256 v) external returns (bool) {
        require(mode != 1, "paused");
        if (mode == 2) return false;
        _moveFrom(f, t, v);
        return true;
    }
}

interface ITok {
    function balanceOf(address) external view returns (uint256);
    function flowCount() external view returns (uint256);
    function flowAt(uint256) external view returns (address, address, uint256);
    function mint(address, uint256) external;
    function watch(address) external;
}

/// FUZZ seat, rounds a1 to a3: the book's entries with odd tokens (plain,
/// no return values, a hook that tries to re-enter the book on every
/// transfer, a fee, paused or answering false) while the company acts at
/// random (it posts proposals that move its count, its seat count grows,
/// an issue is finalized and stands until it is fired or its expiry
/// passes, it spends and is swept, it records and strikes a copy, it
/// closes). Orders without signers name a count of proposals: the one read,
/// one more for a subscription, a looser one, or one below the count.
/// Each call is checked against the specification from the book's records
/// read before it: whether it may pass, and where every unit the book pays
/// out goes. Between calls: each token's balance at the book is what its
/// bids and live locks hold plus what was given to it. The payment gate:
/// while a finalized issue whose first call is this book's note of a deal
/// stands, that deal's subscription is paid only in the call that fires
/// that issue; an issue that names another deal, or none, holds nothing
/// back. The handler reads which deal an issue names from its own record
/// of what it posted, never from the company.
contract FA1WeirdHandler is Test {
    address internal constant COPIES = 0x7a6d7d7404ff3b9A0B87A152abd1fA9567DeB000;
    uint256 internal constant ORDER = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
    uint256 internal constant CAP = 40;
    uint8 internal constant NT = 5;
    uint8 internal constant HOOK = 2;
    uint8 internal constant FEE = 3;
    uint8 internal constant MODE = 4;

    Chelek internal co;
    ChelekBook internal book;
    address internal wallet;
    address[5] public toks;
    address[4] internal buyers;
    address[3] internal founders;
    address[4] internal signer;
    uint256[4] internal signerKey;

    uint256[5] public donated;
    bool public recorded;
    bool public closed;
    bool public feeOn;
    uint8 public mode;
    uint256 public maxUntil;
    mapping(uint256 => uint256) public tiedLock;

    uint256 public violations;
    string public lastViolation;

    // outcomes reached
    uint256 public cBid;
    uint256 public cSell;
    uint256 public cSellAcross;
    uint256 public cReleasePaid;
    uint256 public cRestore;
    uint256 public cUnsignedMint;
    uint256 public cSignedMint;
    uint256 public cCollect;
    uint256 public cEarlyWithdraw;
    uint256 public cEarlyUnlock;
    uint256 public cLateRefund;
    uint256 public cTokenRefused;
    uint256 public cThaw;
    uint256 public cNotAlone;
    uint256 public cGrow;
    uint256 public cClosed;
    uint256 public cCopies;
    uint256 public cLateOrder;
    uint256 public cIdle;
    uint256 public cFinalized;
    uint256 public cStandingFired;
    uint256 public cFinalMint;
    uint256 public cHeldOwn;
    uint256 public cPaidBesideOther;
    uint256 public cSpend;
    // the deal each issue this handler posted names in its first call, the book's note
    mapping(uint256 => bool) public noted;
    mapping(uint256 => bytes32) public noteDeal;
    // the count each order was given, as this handler gave it
    mapping(uint256 => uint256) public bidPosted;
    mapping(uint256 => uint256) public lockPosted;

    struct L {
        address payer;
        address token;
        uint256 amount;
        address payee;
        bytes32 deal;
        uint256 nsig;
        address sig0;
        uint256 until;
        bool live;
        bool paid;
        uint256 seats;
        address buyer;
        uint256 bidId;
        uint256 posted;
    }

    struct B {
        address bidder;
        address payer;
        address token;
        uint256 price;
        uint256 seats;
        uint256 until;
        uint256 posted;
        bool named;
    }

    constructor(Chelek co_, ChelekBook book_, address[5] memory toks_, address[4] memory buyers_) {
        co = co_;
        book = book_;
        wallet = co.wallet();
        toks = toks_;
        buyers = buyers_;
        founders = [address(0xA11CE), address(0xB0B), address(0xCA11)];
        for (uint256 i = 0; i < 4; i++) {
            (signer[i], signerKey[i]) = makeAddrAndKey(string(abi.encodePacked("fa1 weird signer ", vm.toString(i))));
        }
    }

    // ------------------------------------------------------------------
    // reading
    // ------------------------------------------------------------------

    function _now() internal view returns (uint256) {
        return vm.getBlockTimestamp();
    }

    /// Whether the payment of `deal` is held back where the call fires
    /// `firing` (a proposal's id and one; zero for none): a finalized issue
    /// stands, it is not the one fired, and its first call is the book's
    /// note of this deal, as this handler posted it.
    function _holds(bytes32 deal, uint256 firing) internal view returns (bool) {
        uint256 st = co.standing();
        return st != 0 && st != firing && noted[st - 1] && noteDeal[st - 1] == deal;
    }

    function _isTooEarly(bytes memory ret) internal pure returns (bool) {
        return ret.length >= 4 && bytes4(ret) == ChelekBook.TooEarly.selector;
    }

    function _flag(string memory why) internal {
        violations++;
        lastViolation = why;
    }

    function _bal(uint8 t, address a) internal view returns (uint256) {
        return ITok(toks[t]).balanceOf(a);
    }

    function _ti(address token) internal view returns (uint8) {
        for (uint8 t = 0; t < NT; t++) {
            if (toks[t] == token) return t;
        }
        return 255;
    }

    function _bidOf(uint256 id) internal view returns (B memory b) {
        (b.bidder, b.payer, b.token, b.price, b.seats, b.until, b.posted) = book.bidOf(id);
        b.named = book.signersOf(id).length != 0;
    }

    function _lockOf(uint256 id) internal view returns (L memory k) {
        address[] memory s;
        (k.payer, k.token, k.amount, k.payee, k.deal, s, k.until, k.live, k.paid) = book.lockOf(id);
        k.nsig = s.length;
        if (s.length != 0) k.sig0 = s[0];
        (k.seats, k.buyer, k.bidId, k.posted) = book.termsOf(id);
    }

    function _free(address a) internal view returns (uint256) {
        (, uint256 h) = co.heldSeats(a, address(book));
        return co.seatsOf(a) - h;
    }

    function _held(address a) internal view returns (uint256 mine) {
        (mine,) = co.heldSeats(a, address(book));
    }

    function _seller(uint256 sel) internal view returns (address, uint256) {
        address[7] memory all = [founders[0], founders[1], founders[2], buyers[0], buyers[1], buyers[2], buyers[3]];
        for (uint256 i = 0; i < 7; i++) {
            uint256 j = (sel % 7 + i) % 7;
            if (_free(all[j]) != 0) return (all[j], j);
        }
        return (address(0), 0);
    }

    function _payee(uint256 j) internal pure returns (address) {
        return address(uint160(0xD000 + j));
    }

    function _refusesPull(uint8 t, uint256 amount) internal view returns (bool) {
        return (t == FEE && feeOn && amount >= 100) || (t == MODE && mode != 0);
    }

    function _refusesSend(uint8 t) internal view returns (bool) {
        return t == MODE && mode != 0;
    }

    /// What left the book in token `t` since flow `from`: the sum, and
    /// whether every unit went to `to`.
    function _out(uint8 t, uint256 from, address to) internal view returns (uint256 sum, bool onlyTo) {
        onlyTo = true;
        uint256 n = ITok(toks[t]).flowCount();
        for (uint256 i = from; i < n; i++) {
            (address a, address b, uint256 v) = ITok(toks[t]).flowAt(i);
            if (a == address(book)) {
                sum += v;
                if (b != to) onlyTo = false;
            }
        }
    }

    function _in(uint8 t, uint256 from) internal view returns (uint256 sum) {
        uint256 n = ITok(toks[t]).flowCount();
        for (uint256 i = from; i < n; i++) {
            (, address b, uint256 v) = ITok(toks[t]).flowAt(i);
            if (b == address(book)) sum += v;
        }
    }

    function _flows(uint8 t) internal view returns (uint256) {
        return ITok(toks[t]).flowCount();
    }

    function _sig(uint256 pk, bytes32 deal) internal pure returns (bytes[] memory s) {
        bytes32 domain = keccak256(
            abi.encode(keccak256("EIP712Domain(string name,string version)"), keccak256("chelek.book"), keccak256("1"))
        );
        bytes32 digest = keccak256(
            abi.encodePacked(bytes2(0x1901), domain, keccak256(abi.encode(keccak256("Receipt(bytes32 deal)"), deal)))
        );
        (uint8 v, bytes32 r, bytes32 ss) = vm.sign(pk, digest);
        if (uint256(ss) > ORDER / 2) {
            ss = bytes32(ORDER - uint256(ss));
            v = v == 27 ? 28 : 27;
        }
        s = new bytes[](1);
        s[0] = abi.encodePacked(r, ss, v);
    }

    function _one(address a) internal pure returns (address[] memory r) {
        r = new address[](1);
        r[0] = a;
    }

    function _as(address who, bytes memory data) internal returns (bool ok, bytes memory ret) {
        vm.prank(who);
        (ok, ret) = address(book).call(data);
    }

    function _signerIndex(address s) internal view returns (uint256) {
        for (uint256 i = 0; i < 4; i++) {
            if (signer[i] == s) return i;
        }
        return 0;
    }

    function _until(uint256 life) internal returns (uint256 u) {
        u = _now() + bound(life, 1, 6 hours);
        if (u > maxUntil) maxUntil = u;
    }

    // ------------------------------------------------------------------
    // orders
    // ------------------------------------------------------------------

    /// The count an order without signers names: the one its maker reads
    /// (one more for a subscription, its minting), a looser one, the count
    /// itself, or one below it.
    function _posted(bool sub, uint256 r) internal view returns (uint256) {
        uint256 pc = co.proposalCount();
        uint256 m = r % 6;
        if (m == 3) return pc + 3;
        if (m == 4) return pc;
        if (m == 5) return pc == 0 ? 0 : pc - 1;
        return sub ? pc + 1 : pc;
    }

    function bid(uint256 who, uint256 t, uint256 price, uint256 seats, uint256 life, bool named) public {
        _bid(who, t, price, seats, life, named, named ? 0 : _posted(false, price >> 100));
    }

    function _bid(uint256 who, uint256 t, uint256 price, uint256 seats, uint256 life, bool named, uint256 posted)
        internal
    {
        if (book.bidCount() >= CAP) return;
        uint256 i = who % 4;
        address b = buyers[i];
        uint8 tt = uint8(t % NT);
        price = bound(price, 1, 1e18);
        seats = bound(seats, 1, 5);
        uint256 until = _until(life);
        bool refuse = _refusesPull(tt, price * seats);
        bool late = !named && co.proposalCount() > posted;
        uint256 b0 = _bal(tt, address(book));
        (bool ok, bytes memory ret) = named
            ? _as(b, abi.encodeCall(ChelekBook.bidAcross, (toks[tt], price, seats, b, _one(signer[i]), until)))
            : _as(b, abi.encodeCall(ChelekBook.bid, (toks[tt], price, seats, b, until, posted)));
        if (ok == (refuse || late)) _flag(ok ? "bid: admitted against the specification" : "bid: refused");
        if (ok) {
            cBid++;
            uint256 id = abi.decode(ret, (uint256));
            bidPosted[id] = posted;
            if (_bal(tt, address(book)) - b0 != price * seats) _flag("bid: escrow");
            if (_bidOf(id).posted != posted) _flag("bid: record");
        } else if (refuse) {
            cTokenRefused++;
        } else if (late) {
            cLateOrder++;
        }
    }

    function subscribe(uint256 who, uint256 t, uint256 price, uint256 seats, uint256 life, bool named) public {
        _subscribe(who, t, price, seats, life, named, named ? 0 : _posted(true, price >> 100));
    }

    function _subscribe(uint256 who, uint256 t, uint256 price, uint256 seats, uint256 life, bool named, uint256 posted)
        internal
    {
        if (book.lockCount() >= CAP) return;
        uint256 i = who % 4;
        address b = buyers[i];
        uint8 tt = uint8(t % NT);
        price = bound(price, 1, 1e18);
        seats = bound(seats, 1, 3);
        uint256 until = _until(life);
        bool refuse = _refusesPull(tt, price * seats);
        uint256 b0 = _bal(tt, address(book));
        bool late = !named && co.proposalCount() > posted;
        (bool ok, bytes memory ret) = named
            ? _as(b, abi.encodeCall(ChelekBook.subscribeAcross, (toks[tt], price, seats, b, _one(signer[i]), until)))
            : _as(b, abi.encodeCall(ChelekBook.subscribe, (toks[tt], price, seats, b, until, posted)));
        if (ok == (refuse || late)) _flag(ok ? "subscribe: admitted against the specification" : "subscribe: refused");
        if (ok) {
            (bytes32 deal, uint256 lockId) = abi.decode(ret, (bytes32, uint256));
            lockPosted[lockId] = posted;
            if (_bal(tt, address(book)) - b0 != price * seats) _flag("subscribe: escrow");
            if (book.subscriptionOf(deal) != lockId) _flag("subscribe: deal");
            L memory k = _lockOf(lockId);
            if (
                k.payee != wallet || k.buyer != b || k.seats != seats || k.posted != posted || k.nsig != (named ? 1 : 0)
                    || k.bidId != 0 || k.payer != b || k.amount != price * seats || k.until != until
            ) {
                _flag("subscribe: record");
            }
        } else if (refuse) {
            cTokenRefused++;
        } else if (late) {
            cLateOrder++;
        }
    }

    /// Sells into up to three distinct bids, read before the call; the
    /// prediction is the specification's list of passes.
    function sell(uint256 who, uint256 t, uint256 n, uint256 pick) public {
        uint256 nb = book.bidCount();
        if (nb == 0) return;
        (address s, uint256 j) = _seller(who);
        if (s == address(0)) return;
        uint256 m = 1 + (pick % 3);
        if (m > nb) m = nb;
        uint256[] memory ids = new uint256[](m);
        uint256 first = (pick >> 8) % nb;
        for (uint256 q = 0; q < m; q++) {
            ids[q] = (first + q) % nb + 1;
        }
        uint8 tt = uint8(t % NT);
        {
            B memory b0 = _bidOf(ids[0]);
            if (b0.bidder != address(0) && t % 5 != 0) tt = _ti(b0.token);
        }
        n = bound(n, 1, _free(s));
        uint256 count = co.proposalCount();
        uint256 sold;
        uint256 proceeds;
        for (uint256 q = 0; q < m && sold < n; q++) {
            B memory b = _bidOf(ids[q]);
            if (
                b.bidder == address(0) || b.bidder == s || b.token != toks[tt] || b.named || _now() > b.until
                    || count > bidPosted[ids[q]]
            ) continue;
            uint256 k = n - sold;
            if (k > b.seats) k = b.seats;
            sold += k;
            proceeds += k * b.price;
        }
        bool want = !recorded && sold != 0 && !(proceeds != 0 && _refusesSend(tt));
        uint256 f0 = _flows(tt);
        uint256 s0 = co.seatsOf(s);
        (bool ok,) = _as(s, abi.encodeCall(ChelekBook.sell, (toks[tt], n, 0, new address[](0), ids, _payee(j))));
        if (ok != want) _flag(ok ? "sell: admitted against the specification" : "sell: refused against the specification");
        if (!ok && recorded && sold != 0) cNotAlone++;
        if (ok) {
            cSell++;
            (uint256 out, bool onlyTo) = _out(tt, f0, _payee(j));
            if (out != proceeds || !onlyTo) _flag("sell: proceeds");
            if (s0 - co.seatsOf(s) != sold) _flag("sell: seats");
        }
    }

    function sellAcross(uint256 who, uint256 which, uint256 n, uint256 life) public {
        uint256 nb = book.bidCount();
        if (nb == 0 || book.lockCount() >= CAP) return;
        (address s, uint256 j) = _seller(who);
        if (s == address(0)) return;
        uint256 id = which % nb + 1;
        B memory b = _bidOf(id);
        uint256 cap = _free(s);
        if (b.seats != 0 && b.seats < cap && n % 7 != 0) cap = b.seats;
        n = bound(n, 1, cap);
        uint256 until = _now() + bound(life, 1, 3 hours);
        if (b.until > _now() && until > b.until && life % 4 != 0) until = b.until;
        bool want = b.bidder != address(0) && b.named && b.bidder != s && n <= b.seats && until <= b.until;
        uint8 tt = _ti(b.token);
        uint256 bb = tt == 255 ? 0 : _bal(tt, address(book));
        uint256 h0 = _held(s);
        (bool ok, bytes memory ret) = _as(s, abi.encodeCall(ChelekBook.sellAcross, (id, n, _payee(j), until)));
        if (ok != want) _flag(ok ? "sellAcross: admitted against the specification" : "sellAcross: refused");
        if (ok) {
            cSellAcross++;
            (bytes32 deal, uint256 fid, uint256 lockId) = abi.decode(ret, (bytes32, uint256, uint256));
            tiedLock[fid] = lockId;
            if (tt == 255 || _bal(tt, address(book)) != bb) _flag("sellAcross: money moved");
            L memory k = _lockOf(lockId);
            if (
                k.amount != b.price * n || k.payee != _payee(j) || k.until != until || k.live != true || k.nsig != 0
                    || k.bidId != id || k.buyer != b.bidder || k.seats != n || k.deal != deal || k.payer != b.payer
            ) _flag("sellAcross: lock");
            if (_bidOf(id).seats != b.seats - n) _flag("sellAcross: bid");
            if (_held(s) - h0 != n) _flag("sellAcross: hold");
        }
    }

    function withdraw(uint256 which) public {
        uint256 nb = book.bidCount();
        if (nb == 0) return;
        uint256 id = which % nb + 1;
        B memory b = _bidOf(id);
        bool early = _now() <= b.until;
        bool moved = co.proposalCount() > bidPosted[id];
        uint256 amount = b.price * b.seats;
        uint8 tt = _ti(b.token);
        bool want = b.bidder != address(0) && (!early || (!b.named && moved)) && !(amount != 0 && _refusesSend(tt));
        uint256 f0 = tt == 255 ? 0 : _flows(tt);
        (bool ok,) = _as(address(this), abi.encodeCall(ChelekBook.withdraw, (id)));
        if (ok != want) _flag(ok ? "withdraw: admitted against the specification" : "withdraw: refused");
        if (ok && tt != 255) {
            if (early) cEarlyWithdraw++;
            else cLateRefund++;
            (uint256 out, bool onlyTo) = _out(tt, f0, b.payer);
            if (out != amount || !onlyTo) _flag("withdraw: refund");
        } else if (b.bidder != address(0) && _refusesSend(tt)) {
            cTokenRefused++;
        }
    }

    // ------------------------------------------------------------------
    // locks and holds
    // ------------------------------------------------------------------

    function collect(uint256 which, bool right) public {
        uint256 nl = book.lockCount();
        if (nl == 0) return;
        uint256 id = which % nl + 1;
        L memory k = _lockOf(id);
        uint8 tt = _ti(k.token);
        uint256 si = k.nsig != 0 ? _signerIndex(k.sig0) : which % 4;
        if (!right) si = (si + 1) % 4;
        bool held = _holds(k.deal, 0);
        bool want = k.live && _now() <= k.until && k.bidId == 0 && k.nsig != 0 && right && !_refusesSend(tt) && !held;
        uint256 f0 = _flows(tt);
        uint256 st = co.standing();
        (bool ok, bytes memory ret) =
            _as(address(this), abi.encodeCall(ChelekBook.collect, (id, _sig(signerKey[si], k.deal))));
        if (ok != want) _flag(ok ? "collect: admitted against the specification" : "collect: refused");
        if (!ok && held && k.live && _now() <= k.until) {
            // the gate is read before the receipt
            if (!_isTooEarly(ret)) _flag("collect: held back, not TooEarly");
            cHeldOwn++;
        }
        if (ok) {
            cCollect++;
            if (st != 0) cPaidBesideOther++;
            (uint256 out, bool onlyTo) = _out(tt, f0, wallet);
            if (out != k.amount || !onlyTo || !_lockOf(id).paid) _flag("collect: payment");
        }
    }

    function unlock(uint256 which) public {
        uint256 nl = book.lockCount();
        if (nl == 0) return;
        uint256 id = which % nl + 1;
        L memory k = _lockOf(id);
        uint8 tt = _ti(k.token);
        bool early = _now() <= k.until;
        bool voidSub = k.bidId == 0 && k.nsig == 0 && co.proposalCount() > lockPosted[id];
        B memory b = _bidOf(k.bidId);
        bool restore = k.bidId != 0 && _now() <= b.until;
        bool want = k.live && (!early || voidSub) && !(!restore && _refusesSend(tt));
        uint256 f0 = _flows(tt);
        uint256 bb = _bal(tt, address(book));
        (bool ok,) = _as(address(this), abi.encodeCall(ChelekBook.unlock, (id)));
        if (ok != want) _flag(ok ? "unlock: admitted against the specification" : "unlock: refused");
        if (ok) {
            if (restore) {
                cRestore++;
                if (_bal(tt, address(book)) != bb) _flag("unlock: a restore moved money");
                if (_bidOf(k.bidId).seats != b.seats + k.seats) _flag("unlock: restore");
            } else {
                if (early) cEarlyUnlock++;
                else cLateRefund++;
                (uint256 out, bool onlyTo) = _out(tt, f0, k.payer);
                if (out != k.amount || !onlyTo) _flag("unlock: refund");
            }
            if (_lockOf(id).live || _lockOf(id).paid) _flag("unlock: state");
        } else if (k.live && _refusesSend(tt)) {
            cTokenRefused++;
        }
    }

    function release(uint256 which, bool right) public {
        uint256 nf = book.freezeCount();
        if (nf == 0) return;
        uint256 fid = which % nf + 1;
        (address seller, address to, uint256 n, bytes32 deal, address[] memory list, uint256 until, bool live) =
            book.freezeOf(fid);
        uint256 si = list.length != 0 ? _signerIndex(list[0]) : 0;
        if (!right) si = (si + 1) % 4;
        uint256 lockId = tiedLock[fid];
        L memory k = _lockOf(lockId);
        uint8 tt = lockId == 0 ? 0 : _ti(k.token);
        bool pays = lockId != 0 && k.live;
        bool want = live && _now() <= until && right && !(pays && _refusesSend(tt));
        uint256 f0 = _flows(tt);
        uint256 t0 = co.seatsOf(to);
        uint256 s0 = co.seatsOf(seller);
        (bool ok,) = _as(address(this), abi.encodeCall(ChelekBook.release, (fid, _sig(signerKey[si], deal))));
        if (ok != want) _flag(ok ? "release: admitted against the specification" : "release: refused");
        if (ok) {
            if (co.seatsOf(to) - t0 != n || s0 - co.seatsOf(seller) != n) _flag("release: seats");
            (uint256 out, bool onlyTo) = _out(tt, f0, k.payee);
            if (pays) {
                cReleasePaid++;
                if (out != k.amount || !onlyTo || !_lockOf(lockId).paid) _flag("release: payment");
            } else if (out != 0) {
                _flag("release: paid without a live lock");
            }
        }
    }

    function thaw(uint256 which) public {
        uint256 nf = book.freezeCount();
        if (nf == 0) return;
        uint256 fid = which % nf + 1;
        (address seller,, uint256 n,,, uint256 until, bool live) = book.freezeOf(fid);
        bool want = live && _now() > until;
        uint256 h0 = _held(seller);
        uint256 s0 = co.seatsOf(seller);
        (bool ok,) = _as(address(this), abi.encodeCall(ChelekBook.thaw, (fid)));
        if (ok != want) _flag(ok ? "thaw: admitted against the specification" : "thaw: refused");
        if (ok) {
            cThaw++;
            if (h0 - _held(seller) != n || co.seatsOf(seller) != s0) _flag("thaw: seats");
        }
    }

    // ------------------------------------------------------------------
    // the company
    // ------------------------------------------------------------------

    function _post(Chelek.Call[] memory calls, address token, Chelek.Issue[] memory issue)
        internal
        returns (bool ok, uint256 pid)
    {
        address[] memory hs = co.holders();
        vm.prank(hs[0]);
        try co.propose(0, calls, token, 0, issue, keccak256("fa1")) returns (uint256 id) {
            pid = id;
            ok = true;
        } catch {}
        if (!ok) return (false, 0);
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            try co.affirm(pid) {} catch {}
        }
    }

    function mint(uint256 which, bool right) public {
        _mint(which, right, false);
    }

    /// The minting finalized at its deadline first: it then stands, and the
    /// subscription is paid in the call that fires it.
    function mintFinal(uint256 which, bool right) public {
        _mint(which, right, true);
    }

    function _mint(uint256 which, bool right, bool fin) internal {
        uint256 nl = book.lockCount();
        if (nl == 0 || closed) return;
        uint256 id = which % nl + 1;
        L memory k = _lockOf(id);
        if (k.bidId != 0) return;
        bool named = k.nsig != 0;
        uint8 tt = _ti(k.token);
        uint256 si = named ? _signerIndex(k.sig0) : 0;
        if (!right) si = (si + 1) % 4;
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(k.buyer, address(book), k.seats, 0);
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(
            address(book), 0, abi.encodeCall(ChelekBook.note, (k.deal, named ? _one(signer[si]) : new address[](0), k.until))
        );
        if (!right && named) {
            // the note names the buyer's signer; the receipt is another's
            calls[0] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.note, (k.deal, _one(k.sig0), k.until)));
        }
        (bool posted, uint256 pid) = _post(calls, toks[tt], issue);
        if (!posted) return;
        noted[pid] = true;
        noteDeal[pid] = k.deal;
        if (fin) {
            (,,, uint256 deadline,,,,,,,) = co.proposalOf(pid);
            if (deadline > _now()) vm.warp(deadline);
            try co.finalize(pid) {
                cFinalized++;
            } catch {
                return;
            }
        }
        bytes[] memory sigs = named ? _sig(signerKey[si], k.deal) : new bytes[](0);
        bool inTime = _now() <= k.until;
        uint256 pc = co.proposalCount();
        uint256 st = co.standing();
        // while a finalized issue stands, the company fires no other issue;
        // the book holds the payment back where the standing one names this deal
        bool gate = st == 0 || st == pid + 1;
        bool held = k.live && _holds(k.deal, pid + 1);
        bool preGate = inTime && k.live && (named ? right : (!recorded && pc == pid + 1 && pc <= lockPosted[id]));
        bool want = named
            ? inTime && right && (k.live || k.paid) && !(k.live && _refusesSend(tt)) && gate
            : inTime && (k.live || k.paid) && !recorded && pc == pid + 1 && pc <= lockPosted[id]
                && !(k.live && _refusesSend(tt)) && gate;
        uint256 f0 = _flows(tt);
        uint256 x0 = co.seatsOf(k.buyer);
        uint256 c0 = co.seatCount();
        (bool ok, bytes memory ret) = _as(address(this), abi.encodeCall(ChelekBook.mint, (pid, sigs)));
        if (ok != want) _flag(ok ? "mint: admitted against the specification" : "mint: refused");
        if (!ok && !named && recorded && k.live && inTime) cNotAlone++;
        if (!ok && held && preGate) {
            if (!_isTooEarly(ret)) _flag("mint: held back, not TooEarly");
            cHeldOwn++;
        }
        if (ok) {
            if (co.seatsOf(k.buyer) - x0 != k.seats || co.seatCount() - c0 != k.seats) _flag("mint: seats");
            if (co.standing() != 0) _flag("mint: an issue still stands after its firing");
            (uint256 out, bool onlyTo) = _out(tt, f0, wallet);
            if (k.live) {
                if (named) cSignedMint++;
                else cUnsignedMint++;
                if (st != 0) cFinalMint++;
                if (out != k.amount || !onlyTo || !_lockOf(id).paid) _flag("mint: payment");
            } else if (out != 0) {
                _flag("mint: paid a lock already ended");
            }
        }
    }

    function grow() public {
        if (closed) return;
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(founders[0], founders[0], 1, 0);
        (bool posted, uint256 pid) = _post(new Chelek.Call[](0), toks[0], issue);
        if (!posted) return;
        try co.executeProposal(pid) {
            cGrow++;
        } catch {}
    }

    /// A proposal that does nothing: the count moves on, and every order
    /// without signers that names a smaller count is void.
    function postIdle() public {
        if (closed) return;
        address[] memory hs = co.holders();
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(address(0xD1E), 0, "");
        vm.prank(hs[0]);
        try co.propose(0, calls, address(0), 0, new Chelek.Issue[](0), keccak256("idle")) {
            cIdle++;
        } catch {}
    }

    /// An issue to a founder, finalized at its deadline: it stands until it
    /// is fired or its expiry passes.
    function finalizeIssue() public {
        if (closed || co.standing() != 0) return;
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(founders[1], founders[1], 1, 0);
        (bool posted, uint256 pid) = _post(new Chelek.Call[](0), toks[0], issue);
        if (!posted) return;
        (,,, uint256 deadline,,,,,,,) = co.proposalOf(pid);
        if (deadline > _now()) vm.warp(deadline);
        try co.finalize(pid) {
            cFinalized++;
        } catch {}
    }

    /// The issue that stands, fired by anyone where its payer is its holder.
    function fireStanding() public {
        uint256 st = co.standing();
        if (st == 0 || closed) return;
        try co.executeProposal(st - 1) {
            cStandingFired++;
            if (co.standing() != 0) _flag("fire: the issue still stands");
        } catch {}
    }

    /// Where an issue stands: fired where anyone may fire it, else time past its expiry.
    function _clearStanding() internal {
        if (co.standing() == 0) return;
        fireStanding();
        if (co.standing() != 0) expireStanding();
    }

    /// Time past the expiry of the issue that stands.
    function expireStanding() public {
        uint256 st = co.standing();
        if (st == 0) return;
        (,,,, uint256 expiry,,,,,,) = co.proposalOf(st - 1);
        if (expiry >= _now()) vm.warp(expiry + 1);
        if (co.standing() != 0) _flag("expire: the issue still stands past its expiry");
    }

    /// The company spends from its wallet, or a holder sweeps it home (not
    /// in the hook token, whose hook would call the book from outside it).
    function spend(uint256 t, uint256 amount, bool sweep_) public {
        if (closed) return;
        uint8 tt = NT;
        for (uint256 q = 0; q < NT; q++) {
            uint8 c = uint8((t % NT + q) % NT);
            if (c != HOOK && _bal(c, wallet) != 0) {
                tt = c;
                break;
            }
        }
        if (tt == NT) return;
        uint256 have = _bal(tt, wallet);
        if (sweep_) {
            vm.prank(founders[0]);
            (bool ok,) = wallet.call(abi.encodeWithSignature("sweep(address)", toks[tt]));
            if (ok) cSpend++;
            return;
        }
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(
            wallet, 0, abi.encodeWithSignature("pay(address,address,uint256)", toks[tt], founders[2], bound(amount, 1, have))
        );
        (bool posted, uint256 pid) = _post(calls, address(0), new Chelek.Issue[](0));
        if (!posted) return;
        try co.executeProposal(pid) {
            cSpend++;
        } catch {}
    }

    function copies(bool strike) public {
        if (closed || strike != recorded) return;
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(
            COPIES,
            0,
            strike
                ? abi.encodeCall(ChelekCopies.strike, (uint256(10)))
                : abi.encodeCall(ChelekCopies.record, (uint256(10), address(0xC0B1)))
        );
        (bool posted, uint256 pid) = _post(calls, address(0), new Chelek.Issue[](0));
        if (!posted) return;
        try co.executeProposal(pid) {
            recorded = !strike;
            cCopies++;
        } catch {}
    }

    /// The company names a successor: it acts no more, and every order at
    /// the book still comes to an end.
    function close(uint256 roll) public {
        if (closed || roll % 4 != 0) return;
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setSuccessor, (address(0xBEEF))));
        (bool posted, uint256 pid) = _post(calls, address(0), new Chelek.Issue[](0));
        if (!posted) return;
        try co.executeProposal(pid) {
            closed = true;
            cClosed++;
        } catch {}
    }

    // ------------------------------------------------------------------
    // tokens, time, gifts
    // ------------------------------------------------------------------

    function setFee(bool on) public {
        feeOn = on;
        FeeTok(toks[FEE]).setFee(on);
    }

    function setMode(uint256 m) public {
        mode = uint8(m % 5 < 3 ? 0 : m % 5 - 2);
        ModeTok(toks[MODE]).setMode(mode);
    }

    function warp(uint256 dt) public {
        vm.warp(_now() + bound(dt, 1, 30 minutes));
    }

    /// Time to the last second of an order, or the one after it.
    function warpToEdge(uint256 which, bool after_) public {
        uint256 u;
        uint256 nb = book.bidCount();
        uint256 nl = book.lockCount();
        if (which % 2 == 0 && nb != 0) (,,,,, u,) = book.bidOf((which >> 1) % nb + 1);
        else if (nl != 0) (,,,,,, u,,) = book.lockOf((which >> 1) % nl + 1);
        if (after_) u += 1;
        if (u > _now()) vm.warp(u);
    }

    function donate(uint256 t, uint256 amount) public {
        uint8 tt = uint8(t % NT);
        amount = bound(amount, 1, 1e18);
        ITok(toks[tt]).mint(address(book), amount);
        donated[tt] += amount;
    }

    // ------------------------------------------------------------------
    // pickers: the same entries, aimed where an outcome waits
    // ------------------------------------------------------------------

    /// An unsigned bid that may be sold into now: sold into, whole.
    function sellLive(uint256 who, uint256 which) public {
        uint256 nb = book.bidCount();
        uint256 count = co.proposalCount();
        for (uint256 q = 0; q < nb; q++) {
            uint256 id = (which % nb + q) % nb + 1;
            B memory b = _bidOf(id);
            if (b.bidder == address(0) || b.named || _now() > b.until || count > bidPosted[id]) continue;
            sell(who, 1, b.seats, (id - 1) << 8);
            return;
        }
    }

    /// A bid with signers in its time: sold into across, for a term inside its own.
    function sellAcrossLive(uint256 who, uint256 which, uint256 life) public {
        uint256 nb = book.bidCount();
        for (uint256 q = 0; q < nb; q++) {
            uint256 id = (which % nb + q) % nb + 1;
            B memory b = _bidOf(id);
            if (b.bidder == address(0) || !b.named || b.seats == 0 || _now() + 1 >= b.until) continue;
            uint256 span = b.until - _now();
            // a term inside the bid's own on odd draws, the bid's own on even ones
            uint256 l = life % 2 == 0 ? (life % 2 hours) * 4 + 1 : (span / 2 == 0 ? 1 : span / 2);
            sellAcross(who, id - 1, b.seats, l);
            return;
        }
    }

    /// A live sale whose term ends before its bid's: past the term, unlocked.
    function restoreDue(uint256 which) public {
        // a sale for a term inside its bid's, then the restore
        sellAcrossLive(which, which, 1);
        uint256 nl = book.lockCount();
        for (uint256 q = 0; q < nl; q++) {
            uint256 id = (which % nl + q) % nl + 1;
            L memory k = _lockOf(id);
            if (!k.live || k.bidId == 0) continue;
            (,,,,, uint256 bu,) = book.bidOf(k.bidId);
            if (k.until >= bu || _now() > bu) continue;
            if (_now() <= k.until) vm.warp(k.until + 1);
            unlock(id - 1);
            return;
        }
    }

    /// A fresh subscription without signers on the count read and one,
    /// minted at once; one time in four the minting is finalized first.
    function subscribeAndMint(uint256 who, uint256 t, uint256 price) public {
        _clearStanding();
        uint256 n0 = book.lockCount();
        _subscribe(who, t, price, 1, 2 hours, false, co.proposalCount() + 1);
        if (book.lockCount() != n0) _mint(n0, true, price % 4 == 0);
    }

    /// A fresh subscription with signers, its minting finalized and fired.
    function subscribeAndMintFinal(uint256 who, uint256 t, uint256 price) public {
        _clearStanding();
        uint256 n0 = book.lockCount();
        _subscribe(who, t, price, 1, 3 hours, true, 0);
        if (book.lockCount() != n0) _mint(n0, true, true);
    }

    /// A live subscription with signers in its time: collected on its receipt.
    function collectLive(uint256 which) public {
        if (which % 3 != 0) _clearStanding();
        uint256 nl = book.lockCount();
        for (uint256 q = 0; q < nl; q++) {
            uint256 id = (which % nl + q) % nl + 1;
            L memory k = _lockOf(id);
            if (!k.live || k.bidId != 0 || k.nsig == 0 || _now() > k.until) continue;
            collect(id - 1, true);
            return;
        }
    }

    /// The count moves; then an unsigned bid or subscription in its time comes back.
    function returnVoid(uint256 which) public {
        postIdle();
        if (which % 2 == 0) {
            uint256 nb = book.bidCount();
            for (uint256 q = 0; q < nb; q++) {
                uint256 id = (which % nb + q) % nb + 1;
                B memory b = _bidOf(id);
                if (b.bidder == address(0) || b.named || _now() > b.until) continue;
                withdraw(id - 1);
                return;
            }
        } else {
            uint256 nl = book.lockCount();
            for (uint256 q = 0; q < nl; q++) {
                uint256 id = (which % nl + q) % nl + 1;
                L memory k = _lockOf(id);
                if (!k.live || k.bidId != 0 || k.nsig != 0 || _now() > k.until) continue;
                unlock(id - 1);
                return;
            }
        }
    }

    /// A payment of a live subscription with signers tried while an issue
    /// stands (one finalized first where none does): `collect`, or a minting
    /// of its own posted beside the standing issue, which the company does
    /// not fire while another issue stands.
    function payWhileStanding(uint256 which, bool viaMint) public {
        if (co.standing() == 0) finalizeIssue();
        if (co.standing() == 0) return;
        uint256 nl = book.lockCount();
        for (uint256 q = 0; q < nl; q++) {
            uint256 id = (which % nl + q) % nl + 1;
            L memory k = _lockOf(id);
            if (!k.live || k.bidId != 0 || k.nsig == 0 || _now() > k.until) continue;
            if (viaMint) _mint(id - 1, true, false);
            else collect(id - 1, true);
            return;
        }
    }

    /// A fresh subscription with signers, a proposal of its note alone, and
    /// an issue posted beside it and finalized at the shared deadline, so
    /// that it stands while the note's proposal is past its deadline: the
    /// deal's own minting (its first call the note of this deal) or an issue
    /// to a founder that names nothing. The payment is then tried by
    /// `collect` or by firing the note's proposal: beside the deal's own
    /// minting it is refused with TooEarly and the minting then fires and
    /// pays with its seats; beside the other issue it is paid at once.
    function payBeside(uint256 who, uint256 t, uint256 r) public {
        if (closed) return;
        _clearStanding();
        if (co.standing() != 0) return;
        uint256 n0 = book.lockCount();
        _subscribe(who, t, r >> 3, 1, 6 hours, true, 0);
        if (book.lockCount() == n0) return;
        uint256 id = n0 + 1;
        L memory k = _lockOf(id);
        uint8 tt = _ti(k.token);
        bool own = r % 2 == 0;
        bool viaNote = (r >> 1) % 2 == 0;
        Chelek.Call[] memory nc = new Chelek.Call[](1);
        nc[0] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.note, (k.deal, _one(k.sig0), k.until)));
        (bool okQ, uint256 q) = _post(nc, address(0), new Chelek.Issue[](0));
        if (!okQ) return;
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        bool okS;
        uint256 s;
        if (own) {
            issue[0] = Chelek.Issue(k.buyer, address(book), k.seats, 0);
            (okS, s) = _post(nc, toks[tt], issue);
            if (okS) {
                noted[s] = true;
                noteDeal[s] = k.deal;
            }
        } else {
            issue[0] = Chelek.Issue(founders[1], founders[1], 1, 0);
            (okS, s) = _post(new Chelek.Call[](0), toks[0], issue);
        }
        if (!okS) return;
        (,,, uint256 deadline,,,,,,,) = co.proposalOf(s);
        if (deadline > _now()) vm.warp(deadline);
        try co.finalize(s) {
            cFinalized++;
        } catch {
            return;
        }
        if (_now() > k.until) return;
        bytes[] memory sigs = _sig(signerKey[_signerIndex(k.sig0)], k.deal);
        bool held = _holds(k.deal, viaNote ? q + 1 : 0);
        if (held != own) _flag("payBeside: the driver");
        bool refuses = _refusesSend(tt);
        uint256 f0 = _flows(tt);
        (bool ok, bytes memory ret) = viaNote
            ? _as(address(this), abi.encodeCall(ChelekBook.mint, (q, sigs)))
            : _as(address(this), abi.encodeCall(ChelekBook.collect, (id, sigs)));
        if (ok != (!held && !refuses)) _flag(ok ? "payBeside: admitted against the specification" : "payBeside: refused");
        if (!ok && held) {
            if (!_isTooEarly(ret)) _flag("payBeside: held back, not TooEarly");
            if (!_lockOf(id).live) _flag("payBeside: held back, yet ended");
            cHeldOwn++;
        } else if (!ok && refuses) {
            cTokenRefused++;
        }
        if (ok) {
            cPaidBesideOther++;
            cCollect++;
            (uint256 out, bool onlyTo) = _out(tt, f0, wallet);
            if (out != k.amount || !onlyTo || !_lockOf(id).paid) _flag("payBeside: payment");
            if (co.standing() != s + 1) _flag("payBeside: the other issue no longer stands");
        }
        if (own && co.standing() == s + 1 && (r >> 2) % 2 == 0) {
            // the deal's own minting fires and pays with its seats
            uint256 x0 = co.seatsOf(k.buyer);
            f0 = _flows(tt);
            (ok,) = _as(address(this), abi.encodeCall(ChelekBook.mint, (s, sigs)));
            if (ok != !refuses) _flag(ok ? "payBeside: minting admitted" : "payBeside: minting refused");
            if (ok) {
                cFinalMint++;
                cSignedMint++;
                (uint256 out, bool onlyTo) = _out(tt, f0, wallet);
                if (out != k.amount || !onlyTo || !_lockOf(id).paid) _flag("payBeside: minting payment");
                if (co.seatsOf(k.buyer) - x0 != k.seats || co.standing() != 0) _flag("payBeside: minting seats");
            }
        }
    }

    /// Directed roads to the outcomes a walk reaches least: a bid without
    /// signers on the count read, sold into at once (a copy recorded at the
    /// copies book struck first); a bid with signers sold
    /// into across for a shorter term, the term let pass and the price
    /// restored to the bid; a subscription without signers on the count read
    /// and one, made void by two proposals and unlocked early; a bid without
    /// signers made void by a proposal and withdrawn early; a payment tried
    /// while an issue stands.
    function road(uint256 who, uint256 r) public {
        uint256 k = r % 5;
        if (k == 0) {
            _clearStanding();
            if (recorded) copies(true);
            uint256 n0 = book.bidCount();
            _bid(who, 0, r >> 8, 2, 3 hours, false, co.proposalCount());
            if (book.bidCount() != n0) sell(0, 1, 2, n0 << 8);
        } else if (k == 1) {
            uint256 n0 = book.bidCount();
            _bid(who, 0, r >> 8, 2, 3 hours, true, 0);
            if (book.bidCount() == n0) return;
            uint256 l0 = book.lockCount();
            sellAcross(0, n0, 1, 600);
            if (book.lockCount() == l0) return;
            // three times in four the receipt comes in time and the sale is paid
            if ((r >> 4) % 4 != 0) {
                release(book.freezeCount() - 1, true);
                return;
            }
            L memory k1 = _lockOf(l0 + 1);
            if (_now() <= k1.until) vm.warp(k1.until + 1);
            unlock(l0);
        } else if (k == 2) {
            uint256 l0 = book.lockCount();
            _subscribe(who, 0, r >> 8, 1, 3 hours, false, co.proposalCount() + 1);
            if (book.lockCount() == l0) return;
            postIdle();
            postIdle();
            unlock(l0);
        } else if (k == 3) {
            // a bid naming fewer proposals than posted is refused
            uint256 pc = co.proposalCount();
            if (pc != 0) _bid(who, 0, r >> 8, 1, 3 hours, false, pc - 1);
            uint256 n0 = book.bidCount();
            _bid(who, 0, r >> 8, 1, 3 hours, false, co.proposalCount());
            if (book.bidCount() == n0) return;
            postIdle();
            withdraw(n0);
        } else {
            payWhileStanding(who, r % 8 < 4);
        }
    }

    /// A live hold past its term: thawed.
    function thawDue(uint256 which) public {
        uint256 nf = book.freezeCount();
        for (uint256 q = 0; q < nf; q++) {
            uint256 fid = (which % nf + q) % nf + 1;
            (,,,,, uint256 until, bool live) = book.freezeOf(fid);
            if (!live) continue;
            if (_now() <= until) vm.warp(until + 1);
            thaw(fid - 1);
            return;
        }
    }

    /// A live hold in its term: released on the right receipt.
    function releaseLive(uint256 which) public {
        uint256 nf = book.freezeCount();
        for (uint256 q = 0; q < nf; q++) {
            uint256 fid = (which % nf + q) % nf + 1;
            (,,,,, uint256 until, bool live) = book.freezeOf(fid);
            if (!live || _now() > until) continue;
            release(fid - 1, true);
            return;
        }
    }

    // ------------------------------------------------------------------
    // the books
    // ------------------------------------------------------------------

    /// What the book owes in token `t`: its bids' unfilled seats at their
    /// prices and its live locks.
    function owed(uint8 t) public view returns (uint256 sum) {
        uint256 nb = book.bidCount();
        for (uint256 i = 1; i <= nb; i++) {
            (address bidder,, address token, uint256 price, uint256 seats,,) = book.bidOf(i);
            if (bidder != address(0) && token == toks[t]) sum += price * seats;
        }
        uint256 nl = book.lockCount();
        for (uint256 i = 1; i <= nl; i++) {
            (, address token, uint256 amount,,,,, bool live,) = book.lockOf(i);
            if (live && token == toks[t]) sum += amount;
        }
    }

    /// What the book owes in every token, in one pass.
    function owedAll() public view returns (uint256[5] memory sum) {
        uint256 nb = book.bidCount();
        for (uint256 i = 1; i <= nb; i++) {
            (address bidder,, address token, uint256 price, uint256 seats,,) = book.bidOf(i);
            if (bidder != address(0)) sum[_ti(token)] += price * seats;
        }
        uint256 nl = book.lockCount();
        for (uint256 i = 1; i <= nl; i++) {
            (, address token, uint256 amount,,,,, bool live,) = book.lockOf(i);
            if (live) sum[_ti(token)] += amount;
        }
    }

    /// Seats on the book's hold, at the company and by the book's live holds.
    function holds() public view returns (uint256 atCompany, uint256 byBook) {
        address[7] memory all = [founders[0], founders[1], founders[2], buyers[0], buyers[1], buyers[2], buyers[3]];
        for (uint256 i = 0; i < 7; i++) {
            atCompany += _held(all[i]);
        }
        uint256 nf = book.freezeCount();
        for (uint256 i = 1; i <= nf; i++) {
            (,, uint256 n,,,, bool live) = book.freezeOf(i);
            if (live) byBook += n;
        }
    }

    /// Every order to its end: tokens behave, time passes every last
    /// second, and anyone withdraws, thaws and unlocks what stands.
    function drain() public {
        setFee(false);
        mode = 0;
        ModeTok(toks[MODE]).setMode(0);
        if (maxUntil >= _now()) vm.warp(maxUntil + 1);
        uint256 nb = book.bidCount();
        for (uint256 i = 1; i <= nb; i++) {
            (address bidder,,,,,,) = book.bidOf(i);
            if (bidder != address(0)) withdraw(i - 1);
        }
        uint256 nf = book.freezeCount();
        for (uint256 i = 1; i <= nf; i++) {
            (,,,,,, bool live) = book.freezeOf(i);
            if (live) thaw(i - 1);
        }
        uint256 nl = book.lockCount();
        for (uint256 i = 1; i <= nl; i++) {
            (,,,,,,, bool live,) = book.lockOf(i);
            if (live) unlock(i - 1);
        }
        nb = book.bidCount();
        for (uint256 i = 1; i <= nb; i++) {
            (address bidder,,,,,,) = book.bidOf(i);
            if (bidder != address(0)) withdraw(i - 1);
        }
    }

    function counters() public view returns (uint256[25] memory c) {
        c = [
            cBid,
            cSell,
            cSellAcross,
            cReleasePaid,
            cRestore,
            cUnsignedMint,
            cSignedMint,
            cCollect,
            cEarlyWithdraw,
            cEarlyUnlock,
            cLateRefund,
            cTokenRefused,
            cThaw,
            cNotAlone,
            cGrow,
            cLateOrder,
            cIdle,
            cFinalized,
            cStandingFired,
            cFinalMint,
            cHeldOwn,
            cSpend,
            cClosed,
            cCopies,
            cPaidBesideOther
        ];
    }
}

contract FA1Weird is R0Base {
    FA1WeirdHandler internal h;
    address[5] internal tk;

    function setUp() public {
        setUpR0();
        tk = [
            address(new PlainTok()),
            address(new MuteTok()),
            address(new HookTok()),
            address(new FeeTok()),
            address(new ModeTok())
        ];
        address[4] memory bs = [X, Y, Z, W];
        h = new FA1WeirdHandler(co, book, tk, bs);
        for (uint256 t = 0; t < 5; t++) {
            ITok(tk[t]).watch(address(book));
            for (uint256 i = 0; i < 4; i++) {
                ITok(tk[t]).mint(bs[i], 1e30);
                vm.prank(bs[i]);
                (bool ok,) = tk[t].call(abi.encodeWithSignature("approve(address,uint256)", address(book), type(uint256).max));
                require(ok, "approve");
            }
        }
        for (uint256 i = 0; i < 4; i++) {
            approveBook(co, book, bs[i], type(uint256).max);
        }
        // every transfer of the hook token tries to re-enter the book
        HookTok(tk[2]).setHook(address(book), abi.encodeCall(ChelekBook.withdraw, (uint256(1))));
        bytes4[] memory sel = new bytes4[](37);
        sel[36] = FA1WeirdHandler.payBeside.selector;
        sel[27] = FA1WeirdHandler.mintFinal.selector;
        sel[28] = FA1WeirdHandler.postIdle.selector;
        sel[29] = FA1WeirdHandler.finalizeIssue.selector;
        sel[30] = FA1WeirdHandler.fireStanding.selector;
        sel[31] = FA1WeirdHandler.expireStanding.selector;
        sel[32] = FA1WeirdHandler.spend.selector;
        sel[33] = FA1WeirdHandler.subscribeAndMintFinal.selector;
        sel[34] = FA1WeirdHandler.payWhileStanding.selector;
        sel[35] = FA1WeirdHandler.road.selector;
        sel[26] = FA1WeirdHandler.subscribeAndMint.selector;
        sel[24] = FA1WeirdHandler.sellLive.selector;
        sel[25] = FA1WeirdHandler.sellAcrossLive.selector;
        sel[19] = FA1WeirdHandler.restoreDue.selector;
        sel[20] = FA1WeirdHandler.collectLive.selector;
        sel[21] = FA1WeirdHandler.returnVoid.selector;
        sel[22] = FA1WeirdHandler.thawDue.selector;
        sel[23] = FA1WeirdHandler.releaseLive.selector;
        sel[0] = FA1WeirdHandler.bid.selector;
        sel[1] = FA1WeirdHandler.subscribe.selector;
        sel[2] = FA1WeirdHandler.sell.selector;
        sel[3] = FA1WeirdHandler.sellAcross.selector;
        sel[4] = FA1WeirdHandler.withdraw.selector;
        sel[5] = FA1WeirdHandler.collect.selector;
        sel[6] = FA1WeirdHandler.unlock.selector;
        sel[7] = FA1WeirdHandler.release.selector;
        sel[8] = FA1WeirdHandler.thaw.selector;
        sel[9] = FA1WeirdHandler.mint.selector;
        sel[10] = FA1WeirdHandler.grow.selector;
        sel[11] = FA1WeirdHandler.copies.selector;
        sel[12] = FA1WeirdHandler.close.selector;
        sel[13] = FA1WeirdHandler.setFee.selector;
        sel[14] = FA1WeirdHandler.setMode.selector;
        sel[15] = FA1WeirdHandler.warp.selector;
        sel[16] = FA1WeirdHandler.warpToEdge.selector;
        sel[17] = FA1WeirdHandler.donate.selector;
        sel[18] = FA1WeirdHandler.release.selector;
        targetSelector(FuzzSelector(address(h), sel));
        targetContract(address(h));
    }

    function _books() internal view {
        assertEq(h.violations(), 0, h.lastViolation());
        uint256[5] memory o = h.owedAll();
        for (uint8 t = 0; t < 5; t++) {
            assertEq(ITok(tk[t]).balanceOf(address(book)), o[t] + h.donated(t), "book = bids + live locks + gifts");
        }
        (uint256 atCompany, uint256 byBook) = h.holds();
        assertEq(atCompany, byBook, "holds at the company = the book's live holds");
        assertEq(co.seatsOf(address(book)), 0, "no seat in the book's name");
        assertFalse(HookTok(tk[2]).landed(), "the hook re-entered the book");
    }

    function invariant_fa1() public view {
        _books();
    }

    function afterInvariant() public {
        h.drain();
        _books();
        for (uint8 t = 0; t < 5; t++) {
            assertEq(ITok(tk[t]).balanceOf(address(book)), h.donated(t), "drained: gifts alone");
        }
        (uint256 atCompany,) = h.holds();
        assertEq(atCompany, 0, "drained: no hold");
    }

    function _step(uint256 seed, bool mayClose) internal {
        uint256 op = seed % 136;
        uint256 a = seed >> 8;
        uint256 b = seed >> 64;
        uint256 c = seed >> 128;
        uint256 d = seed >> 192;
        if (op < 6) h.bid(a, b, c, d, c >> 20, false);
        else if (op < 14) h.bid(a, b, c, d, c >> 20, true);
        else if (op < 16) h.subscribe(a, b, c, d, c >> 20, false);
        else if (op < 18) h.subscribeAndMint(a, b, c);
        else if (op < 22) h.subscribe(a, b, c, d, c >> 20, true);
        else if (op < 26) h.sell(a, b, c, d);
        else if (op < 30) h.sellLive(a, b);
        else if (op < 35) h.sellAcross(a, b, c, d);
        else if (op < 40) h.sellAcrossLive(a, b, c);
        else if (op < 43) h.withdraw(a);
        else if (op < 46) h.collect(a, b % 5 != 0);
        else if (op < 50) h.unlock(a);
        else if (op < 58) h.release(a, b % 5 != 0);
        else if (op < 60) h.thaw(a);
        else if (op < 68) h.mint(a, b % 6 != 0);
        else if (op < 71) h.grow();
        else if (op < 73) h.copies(h.recorded());
        else if (op < 74) {
            if (mayClose) h.close(a);
            else h.sellLive(a, b);
        }
        else if (op < 77) h.setFee(a % 3 == 0);
        else if (op < 81) h.setMode(a);
        else if (op < 86) h.warp(a % 2 hours);
        else if (op < 89) h.warpToEdge(a, b % 2 == 0);
        else if (op < 90) h.donate(a, b);
        else if (op < 92) h.restoreDue(a);
        else if (op < 94) h.collectLive(a);
        else if (op < 96) h.returnVoid(a);
        else if (op < 97) h.thawDue(a);
        else if (op < 100) h.releaseLive(a);
        else if (op < 103) h.postIdle();
        else if (op < 106) h.finalizeIssue();
        else if (op < 108) h.fireStanding();
        else if (op < 109) h.expireStanding();
        else if (op < 112) h.mintFinal(a, b % 6 != 0);
        else if (op < 114) h.subscribeAndMintFinal(a, b, c);
        else if (op < 116) h.spend(a, b, c % 2 == 0);
        else if (op < 118) h.collectLive(a);
        else if (op < 120) h.payWhileStanding(a, b % 2 == 0);
        else if (op < 124) h.subscribeAndMint(a, b, c);
        else if (op < 132) h.road(a, b);
        else h.payBeside(a, b, c);
    }

    /// A fixed walk: every step checked, then everything drained, and the
    /// outcomes the model names reached. FA1_STEPS lengthens it, FA1_SEED moves it.
    function test_fixedWalk_reachesEveryOutcome_andDrains() public {
        uint256 steps = vm.envOr("FA1_STEPS", uint256(300));
        uint256 seed = vm.envOr("FA1_SEED", uint256(0x11));
        for (uint256 i = 0; i < steps; i++) {
            seed = uint256(keccak256(abi.encode(seed, i)));
            _step(seed, i >= (steps * 3) / 4);
            _books();
        }
        afterInvariant();
        uint256[25] memory c = h.counters();
        string[25] memory names = [
            "bid",
            "sell filled",
            "sellAcross",
            "release paid a sale",
            "a sale's price restored",
            "an unsigned subscription minted",
            "a signed subscription minted",
            "collect",
            "an early withdraw after a proposal past the count",
            "an early unlock after a proposal past the count",
            "a refund after until",
            "a token refused",
            "thaw",
            "a NotAlone refusal",
            "the seat count grew",
            "an order refused below the count",
            "an idle proposal",
            "an issue finalized",
            "a standing issue fired by anyone",
            "a subscription paid by the firing of its finalized minting",
            "a payment refused while the deal's own minting stands",
            "a spend or a sweep",
            "the company closed",
            "a copy recorded or struck",
            "a payment made while an issue naming another deal stands"
        ];
        for (uint256 i = 0; i < 25; i++) {
            emit log_named_uint(names[i], c[i]);
        }
        emit log_named_uint("hook tries", HookTok(tk[2]).tries());
        for (uint256 i = 0; i < 22; i++) {
            assertGt(c[i], 0, names[i]);
        }
        assertGt(HookTok(tk[2]).tries(), 0, "hook tries");
        assertGt(c[24], 0, names[24]);
    }
}
