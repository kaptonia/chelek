// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// SEC, audit round four of the book without bidding: the book read by its
/// state. The handler drives every write entry of the book (both forms of
/// both orders, sales of both kinds, holds, releases, thaws, collects,
/// unlocks, mintings with and without signers) against a company that posts,
/// affirms, finalizes and executes; after every step the check reads the
/// book's raw storage, slot by slot, and holds each field of each record to
/// what the entries that write it allow:
///
/// - the lock word is zero at rest and the company word never moves; each
///   counter is the number of records made, and nothing stands at number 0
///   or past the counter (`_tied` included);
/// - a bid that is gone is zero in all eight words; a bid with no signers
///   that stands has seats left; a bid with signers names no count;
/// - no lock is both live and paid; only `unlock` leaves a lock neither; a
///   lock's deal is its number's; a subscription is the one its deal indexes
///   and pays the wallet; the price of a sale names no signers and no count,
///   is indexed by no deal, and is tied to exactly one hold whose deal,
///   seats, last second and receiver it shares; that hold released is that
///   lock paid, and the other way round;
/// - every hold names a list; the seats on the book's hold at the company
///   are, holder by holder, the seats of the live holds;
/// - every list has one to eight distinct nonzero signers;
/// - the book's balance is what its standing bids and live locks hold;
/// - an end (withdraw, release, thaw, collect, unlock) taken once is refused
///   a second time.
///
/// At the end of a play every record still standing is ended by a stranger
/// once its time is over, and the book holds nothing: no money, no seat on
/// hold.
contract SecA4Handler is Test {
    uint256 internal constant ORDER = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
    uint256 internal constant U = 1e18;

    // storage slots of ChelekBook (forge inspect ChelekBook storage-layout)
    uint256 internal constant S_ENTERED = 0;
    uint256 internal constant S_COMPANY = 1;
    uint256 internal constant S_BIDCOUNT = 2;
    uint256 internal constant S_BIDS = 3;
    uint256 internal constant S_LOCKCOUNT = 4;
    uint256 internal constant S_FREEZECOUNT = 5;
    uint256 internal constant S_SETCOUNT = 6;
    uint256 internal constant S_LOCKS = 7;
    uint256 internal constant S_FREEZES = 8;
    uint256 internal constant S_SETS = 9;
    uint256 internal constant S_TIED = 10;
    uint256 internal constant S_SUBSCRIBED = 11;

    Chelek internal co;
    ChelekBook internal book;
    MockERC20 internal tok;
    address internal wallet;
    address[7] internal people; // three founders, then four outsiders
    address internal stranger = address(0x5757);

    uint256 internal pk1 = 0xA11CE5;
    uint256 internal pk2 = 0xB0B5;
    address internal s1;
    address internal s2;

    // ghosts
    uint256 public bids;
    uint256 public locks;
    uint256 public freezes;
    uint256 public sets;
    uint256 public maxUntil;
    mapping(uint256 => uint256) public lockPrice;
    mapping(uint256 => address) public saleTo;
    mapping(uint256 => bool) public released;
    mapping(uint256 => bool) public thawed;
    mapping(uint256 => bool) public unlocked;
    uint256[] internal pids;
    uint256[24] public hits;
    uint256 public doubles;

    constructor(Chelek co_, ChelekBook book_, MockERC20 tok_, address[7] memory people_) {
        co = co_;
        book = book_;
        tok = tok_;
        wallet = co_.wallet();
        people = people_;
        s1 = vm.addr(pk1);
        s2 = vm.addr(pk2);
    }

    // ---- helpers ----

    function _now() internal view returns (uint256) {
        return vm.getBlockTimestamp();
    }

    function _b(uint256 x, uint256 lo, uint256 hi) internal pure returns (uint256) {
        return lo + x % (hi - lo + 1);
    }

    function _until(uint256 t) internal returns (uint256) {
        if (t > maxUntil) maxUntil = t;
        return t;
    }

    function _list(bool two) internal view returns (address[] memory r) {
        r = new address[](two ? 2 : 1);
        r[0] = s1;
        if (two) r[1] = s2;
    }

    function _sigs(bytes32 deal, address[] memory signers) internal view returns (bytes[] memory s, bool ok) {
        s = new bytes[](signers.length);
        for (uint256 i = 0; i < signers.length; i++) {
            uint256 pk;
            if (signers[i] == s1) pk = pk1;
            else if (signers[i] == s2) pk = pk2;
            else return (s, false);
            (uint8 v, bytes32 r, bytes32 ss) = vm.sign(pk, _digest(deal));
            if (uint256(ss) > ORDER / 2) {
                ss = bytes32(ORDER - uint256(ss));
                v = v == 27 ? 28 : 27;
            }
            s[i] = abi.encodePacked(r, ss, v);
        }
        ok = true;
    }

    function _digest(bytes32 deal) internal pure returns (bytes32) {
        bytes32 domain = keccak256(
            abi.encode(keccak256("EIP712Domain(string name,string version)"), keccak256("chelek.book"), keccak256("1"))
        );
        return keccak256(
            abi.encodePacked(bytes2(0x1901), domain, keccak256(abi.encode(keccak256("Receipt(bytes32 deal)"), deal)))
        );
    }

    function _holder() internal view returns (address) {
        address[] memory hs = co.holders();
        return hs[0];
    }

    function _pid(uint256 x) internal view returns (bool any, uint256 pid) {
        if (pids.length == 0) return (false, 0);
        return (true, pids[x % pids.length]);
    }

    // ---- the book's entries ----

    function bid(uint256 w, uint256 price, uint256 seats, uint256 life, bool over) public {
        address who = people[3 + w % 4];
        uint256 posted = co.proposalCount() + (over ? 1 : 0);
        uint256 until = _until(_now() + _b(life, 1, 2 days));
        price = _b(price, 1, 5) * U;
        seats = _b(seats, 1, 4);
        vm.prank(who);
        try book.bid(address(tok), price, seats, who, until, posted) {
            bids++;
            hits[0]++;
        } catch {}
    }

    function bidAcross(uint256 w, uint256 price, uint256 seats, uint256 life, bool two) public {
        address who = people[3 + w % 4];
        uint256 until = _until(_now() + _b(life, 1, 2 days));
        address[] memory l = _list(two);
        price = _b(price, 1, 5) * U;
        seats = _b(seats, 1, 4);
        vm.prank(who);
        try book.bidAcross(address(tok), price, seats, who, l, until) {
            bids++;
            sets++;
            hits[1]++;
        } catch {}
    }

    function sell(uint256 w, uint256 n, uint256 pick) public {
        if (bids == 0) return;
        address who = people[w % 7];
        uint256[] memory ids = new uint256[](3);
        for (uint256 i = 0; i < 3; i++) {
            ids[i] = 1 + (pick >> (i * 8)) % bids;
        }
        n = _b(n, 1, 4);
        vm.prank(who);
        try book.sell(address(tok), n, 0, new address[](0), ids, address(0x7777)) {
            hits[2]++;
        } catch {}
    }

    function withdraw(uint256 x) public {
        if (bids == 0) return;
        uint256 id = 1 + x % bids;
        vm.prank(stranger);
        try book.withdraw(id) {
            hits[3]++;
            vm.prank(stranger);
            try book.withdraw(id) {
                doubles++;
            } catch {}
        } catch {}
    }

    function sellAcross(uint256 w, uint256 x, uint256 n, uint256 life) public {
        if (bids == 0) return;
        address who = people[w % 7];
        uint256 id = 1 + x % bids;
        (,,, uint256 price,, uint256 bu,) = book.bidOf(id);
        if (bu <= _now()) return;
        uint256 until = _now() + _b(life, 1, bu - _now());
        address to = address(uint160(0x9000 + w % 7));
        n = _b(n, 1, 3);
        vm.prank(who);
        try book.sellAcross(id, n, to, until) returns (bytes32, uint256, uint256 lid) {
            locks++;
            freezes++;
            lockPrice[lid] = price;
            saleTo[lid] = to;
            hits[4]++;
        } catch {}
    }

    function freeze(uint256 w, uint256 t, uint256 n, uint256 life, uint256 d, bool two) public {
        address who = people[w % 7];
        address to = people[3 + t % 4];
        bytes32 deal = keccak256(abi.encode(d));
        if (locks != 0 && d % 2 == 0) (,,,, deal,,,,) = book.lockOf(1 + d % locks);
        uint256 until = _until(_now() + _b(life, 1, 2 days));
        address[] memory l = _list(two);
        n = _b(n, 1, 3);
        vm.prank(who);
        try book.freeze(deal, to, n, l, until) {
            freezes++;
            sets++;
            hits[5]++;
        } catch {}
    }

    function release(uint256 x) public {
        if (freezes == 0) return;
        uint256 id = 1 + x % freezes;
        (,,, bytes32 deal, address[] memory signers,, bool live) = book.freezeOf(id);
        if (!live) return;
        (bytes[] memory s, bool ok) = _sigs(deal, signers);
        if (!ok) return;
        vm.prank(stranger);
        try book.release(id, s) {
            released[id] = true;
            hits[6]++;
            vm.prank(stranger);
            try book.release(id, s) {
                doubles++;
            } catch {}
        } catch {}
    }

    function thaw(uint256 x) public {
        if (freezes == 0) return;
        uint256 id = 1 + x % freezes;
        vm.prank(stranger);
        try book.thaw(id) {
            thawed[id] = true;
            hits[7]++;
            vm.prank(stranger);
            try book.thaw(id) {
                doubles++;
            } catch {}
        } catch {}
    }

    function subscribe(uint256 w, uint256 price, uint256 seats, uint256 life, uint256 delta) public {
        address who = people[3 + w % 4];
        uint256 posted = co.proposalCount() + delta % 3;
        uint256 until = _until(_now() + _b(life, 1, 2 days));
        price = _b(price, 1, 5) * U;
        seats = _b(seats, 1, 3);
        vm.prank(who);
        try book.subscribe(address(tok), price, seats, who, until, posted) returns (bytes32, uint256 lid) {
            locks++;
            lockPrice[lid] = price;
            hits[8]++;
        } catch {}
    }

    function subscribeAcross(uint256 w, uint256 price, uint256 seats, uint256 life, bool two) public {
        address who = people[3 + w % 4];
        uint256 until = _until(_now() + _b(life, 1, 2 days));
        address[] memory l = _list(two);
        price = _b(price, 1, 5) * U;
        seats = _b(seats, 1, 3);
        vm.prank(who);
        try book.subscribeAcross(address(tok), price, seats, who, l, until) returns (bytes32, uint256 lid) {
            locks++;
            sets++;
            lockPrice[lid] = price;
            hits[9]++;
        } catch {}
    }

    function collect(uint256 x) public {
        if (locks == 0) return;
        uint256 id = 1 + x % locks;
        (,,,, bytes32 deal, address[] memory signers,, bool live,) = book.lockOf(id);
        if (!live) return;
        (bytes[] memory s, bool ok) = _sigs(deal, signers);
        if (!ok) return;
        vm.prank(stranger);
        try book.collect(id, s) {
            hits[10]++;
            vm.prank(stranger);
            try book.collect(id, s) {
                doubles++;
            } catch {}
        } catch {}
    }

    function unlock(uint256 x) public {
        if (locks == 0) return;
        uint256 id = 1 + x % locks;
        vm.prank(stranger);
        try book.unlock(id) {
            unlocked[id] = true;
            hits[11]++;
            vm.prank(stranger);
            try book.unlock(id) {
                doubles++;
            } catch {}
        } catch {}
    }

    function mint(uint256 x) public {
        (bool any, uint256 pid) = _pid(x);
        if (!any) return;
        Chelek.Call[] memory calls = co.callsOf(pid);
        if (calls.length == 0 || calls[0].to != address(book) || calls[0].data.length < 100) return;
        bytes memory d = calls[0].data;
        bytes memory tail = new bytes(d.length - 4);
        for (uint256 i = 0; i < tail.length; i++) {
            tail[i] = d[i + 4];
        }
        (bytes32 deal, address[] memory signers,) = abi.decode(tail, (bytes32, address[], uint256));
        (bytes[] memory s, bool ok) = _sigs(deal, signers);
        if (!ok) return;
        vm.prank(stranger);
        try book.mint(pid, s) {
            hits[12]++;
        } catch {}
    }

    // ---- the company ----

    /// The minting of a subscription as the specification shapes it.
    function postMint(uint256 x) public {
        if (locks == 0) return;
        uint256 id = 1 + x % locks;
        (,,,, bytes32 deal, address[] memory signers, uint256 until,,) = book.lockOf(id);
        (uint256 seats, address buyer, uint256 bidId,) = book.termsOf(id);
        if (bidId != 0) return;
        _postMint(deal, signers, until, buyer, seats);
    }

    function _postMint(bytes32 deal, address[] memory signers, uint256 until, address buyer, uint256 seats)
        internal
        returns (bool ok, uint256 pid)
    {
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.note, (deal, signers, until)));
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(buyer, address(book), seats, 0);
        address h = _holder();
        vm.prank(h);
        try co.propose(0, calls, address(tok), 0, issue, keccak256("mint")) returns (uint256 p) {
            pids.push(p);
            hits[13]++;
            return (true, p);
        } catch {}
    }

    /// A bare act: one call to an empty address.
    function postBare() public {
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(address(0xDEAD), 0, "");
        address h = _holder();
        vm.prank(h);
        try co.propose(0, calls, address(0), 0, new Chelek.Issue[](0), keccak256("bare")) returns (uint256 p) {
            pids.push(p);
            hits[14]++;
        } catch {}
    }

    function affirm(uint256 x) public {
        (bool any, uint256 pid) = _pid(x);
        if (!any) return;
        _affirmAll(pid);
    }

    function _affirmAll(uint256 pid) internal {
        address[] memory hs = co.holders();
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            try co.affirm(pid) {} catch {}
        }
        hits[15]++;
    }

    function finalize(uint256 x) public {
        (bool any, uint256 pid) = _pid(x);
        if (!any) return;
        try co.finalize(pid) {
            hits[16]++;
        } catch {}
    }

    function execute(uint256 x) public {
        (bool any, uint256 pid) = _pid(x);
        if (!any) return;
        vm.prank(stranger);
        try co.executeProposal(pid) {
            hits[17]++;
        } catch {}
    }

    function warp(uint256 dt) public {
        vm.warp(_now() + _b(dt, 1, 6 hours));
    }

    /// A whole course in one step: a subscription, its minting posted,
    /// affirmed by every seat, the window out, finalized where nothing else
    /// stands, and fired by the book.
    function courseMint(uint256 w, uint256 seats, bool signed, bool two) public {
        address who = people[3 + w % 4];
        uint256 until = _until(_now() + 3 days);
        seats = _b(seats, 1, 2);
        address[] memory l = signed ? _list(two) : new address[](0);
        uint256 lid;
        bytes32 deal;
        uint256 posted = co.proposalCount() + 1;
        vm.prank(who);
        if (signed) {
            try book.subscribeAcross(address(tok), U, seats, who, l, until) returns (bytes32 d_, uint256 l_) {
                (deal, lid) = (d_, l_);
                sets++;
            } catch {
                return;
            }
        } else {
            try book.subscribe(address(tok), U, seats, who, until, posted) returns (bytes32 d_, uint256 l_) {
                (deal, lid) = (d_, l_);
            } catch {
                return;
            }
        }
        locks++;
        lockPrice[lid] = U;
        (bool ok, uint256 pid) = _postMint(deal, l, until, who, seats);
        if (!ok) return;
        _affirmAll(pid);
        (,,, uint256 dl,,,,,,,) = co.proposalOf(pid);
        vm.warp(dl);
        try co.finalize(pid) {} catch {}
        (bytes[] memory s,) = _sigs(deal, l);
        vm.prank(stranger);
        try book.mint(pid, s) {
            hits[18]++;
        } catch {}
    }

    /// A sale across in one step: a bid with signers, a sale into it, and the release on the receipt.
    function courseAcross(uint256 w, uint256 v, uint256 n, bool two) public {
        address buyer = people[3 + w % 4];
        address seller = people[v % 7];
        if (seller == buyer) return;
        uint256 until = _until(_now() + 2 days);
        address[] memory l = _list(two);
        vm.prank(buyer);
        uint256 id;
        try book.bidAcross(address(tok), 2 * U, 3, buyer, l, until) returns (uint256 i_) {
            id = i_;
            bids++;
            sets++;
        } catch {
            return;
        }
        n = _b(n, 1, 3);
        address to = address(uint160(0x9000 + v % 7));
        vm.prank(seller);
        try book.sellAcross(id, n, to, until - 1 hours) returns (bytes32 deal, uint256 fid, uint256 lid) {
            locks++;
            freezes++;
            lockPrice[lid] = 2 * U;
            saleTo[lid] = to;
            (bytes[] memory s,) = _sigs(deal, l);
            vm.prank(stranger);
            try book.release(fid, s) {
                released[fid] = true;
                hits[19]++;
            } catch {}
        } catch {}
    }

    /// A sale in one step: a bid with no signers on the count just read, and a holder's sale into it.
    function courseSell(uint256 w, uint256 v, uint256 n) public {
        address buyer = people[3 + w % 4];
        address seller = people[v % 7];
        if (seller == buyer) return;
        uint256 posted = co.proposalCount();
        uint256 until = _until(_now() + 1 days);
        vm.prank(buyer);
        uint256 id;
        try book.bid(address(tok), U, 4, buyer, until, posted) returns (uint256 i_) {
            id = i_;
            bids++;
        } catch {
            return;
        }
        uint256[] memory ids = new uint256[](1);
        ids[0] = id;
        n = _b(n, 1, 6);
        vm.prank(seller);
        try book.sell(address(tok), n, 0, new address[](0), ids, address(0x7777)) {
            hits[20]++;
        } catch {}
    }

    /// The company's backhand in one step: a subscription with signers, its receipt, and `collect`.
    function courseCollect(uint256 w, bool two) public {
        address who = people[3 + w % 4];
        uint256 until = _until(_now() + 1 days);
        address[] memory l = _list(two);
        vm.prank(who);
        try book.subscribeAcross(address(tok), U, 1, who, l, until) returns (bytes32 deal, uint256 lid) {
            locks++;
            sets++;
            lockPrice[lid] = U;
            (bytes[] memory s,) = _sigs(deal, l);
            vm.prank(stranger);
            try book.collect(lid, s) {
                hits[21]++;
            } catch {}
        } catch {}
    }

    // ---- the check, from raw storage ----

    function _w(uint256 slot) internal view returns (uint256) {
        return uint256(vm.load(address(book), bytes32(slot)));
    }

    function _base(uint256 key, uint256 slot) internal pure returns (uint256) {
        return uint256(keccak256(abi.encode(key, slot)));
    }

    struct L {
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

    struct F {
        address seller;
        address to;
        bool live;
        uint256 seats;
        bytes32 deal;
        uint256 set;
        uint256 until;
    }

    function _lock(uint256 id) internal view returns (L memory k) {
        uint256 b = _base(id, S_LOCKS);
        k.payer = address(uint160(_w(b)));
        k.token = address(uint160(_w(b + 1)));
        uint256 w2 = _w(b + 2);
        k.payee = address(uint160(w2));
        k.live = (w2 >> 160) & 0xff != 0;
        k.paid = (w2 >> 168) & 0xff != 0;
        require(w2 >> 176 == 0, "lock word 2: no bits past paid");
        require((w2 >> 160) & 0xff <= 1 && (w2 >> 168) & 0xff <= 1, "clean bools");
        k.amount = _w(b + 3);
        k.deal = bytes32(_w(b + 4));
        k.set = _w(b + 5);
        k.until = _w(b + 6);
        k.seats = _w(b + 7);
        k.bidId = _w(b + 8);
        k.buyer = address(uint160(_w(b + 9)));
        k.posted = _w(b + 10);
    }

    function _freeze(uint256 id) internal view returns (F memory f) {
        uint256 b = _base(id, S_FREEZES);
        f.seller = address(uint160(_w(b)));
        uint256 w1 = _w(b + 1);
        f.to = address(uint160(w1));
        f.live = (w1 >> 160) & 0xff != 0;
        require(w1 >> 168 == 0, "freeze word 1: no bits past live");
        f.seats = _w(b + 2);
        f.deal = bytes32(_w(b + 3));
        f.set = _w(b + 4);
        f.until = _w(b + 5);
    }

    function check() external view {
        require(_w(S_ENTERED) == 0, "lock word at rest");
        require(_w(S_COMPANY) == uint256(uint160(address(co))), "company word");
        require(_w(S_BIDCOUNT) == bids, "bid count");
        require(_w(S_LOCKCOUNT) == locks, "lock count");
        require(_w(S_FREEZECOUNT) == freezes, "freeze count");
        require(_w(S_SETCOUNT) == sets, "set count");
        uint256 owed;
        // bids, 0 and one past the count included
        for (uint256 id = 0; id <= bids + 1; id++) {
            uint256 b = _base(id, S_BIDS);
            uint256 bidder = _w(b);
            if (bidder == 0) {
                for (uint256 j = 0; j < 8; j++) {
                    require(_w(b + j) == 0, "a gone bid is zero in every word");
                }
                continue;
            }
            require(id >= 1 && id <= bids, "a bid stands only under a number made");
            uint256 price = _w(b + 3);
            uint256 seats = _w(b + 4);
            uint256 set = _w(b + 6);
            require(price != 0 && _w(b + 5) != 0, "price and until");
            require(set <= sets, "list made");
            if (set == 0) require(seats != 0, "a bid with no signers that stands has seats left");
            else require(_w(b + 7) == 0, "a bid with signers names no count");
            owed += price * seats;
        }
        uint256[] memory ties = new uint256[](locks + 2);
        // holds
        require(_w(_base(0, S_TIED)) == 0 && _w(_base(freezes + 1, S_TIED)) == 0, "no tie at 0 or ahead");
        uint256[7] memory heldBy;
        for (uint256 id = 1; id <= freezes; id++) {
            F memory f = _freeze(id);
            require(f.set >= 1 && f.set <= sets, "every hold names a list");
            require(f.seats != 0 && f.until != 0 && f.seller != address(0), "a hold made");
            if (f.live) {
                require(!released[id] && !thawed[id], "a live hold has not ended");
                for (uint256 p = 0; p < 7; p++) {
                    if (people[p] == f.seller) heldBy[p] += f.seats;
                }
            } else {
                require(released[id] != thawed[id], "an ended hold ended once, one way");
            }
            uint256 t = _w(_base(id, S_TIED));
            if (t != 0) {
                require(t <= locks, "a tie names a lock made");
                ties[t]++;
                L memory k = _lock(t);
                require(k.bidId != 0, "a tie names the price of a sale");
                require(f.deal == k.deal && f.seats == k.seats && f.until == k.until, "hold and lock agree");
                require(f.to == k.buyer, "the hold's receiver is the bidder");
                require(released[id] == k.paid, "the hold released is the lock paid");
            }
        }
        for (uint256 p = 0; p < 7; p++) {
            (uint256 h,) = co.heldSeats(people[p], address(book));
            require(h == heldBy[p], "the company's hold for the book is the live holds' seats");
        }
        // locks
        for (uint256 id = 0; id <= locks + 1; id++) {
            L memory k = _lock(id);
            if (id == 0 || id > locks) {
                require(k.payer == address(0) && k.amount == 0 && !k.live && !k.paid && k.deal == 0, "no lock there");
                continue;
            }
            require(!(k.live && k.paid), "never live and paid");
            require((!k.live && !k.paid) == unlocked[id], "only unlock leaves a lock neither live nor paid");
            require(k.deal == keccak256(abi.encode(block.chainid, address(book), id)), "the deal is its number's");
            require(k.amount == lockPrice[id] * k.seats && k.amount != 0, "amount is price times seats");
            uint256 indexed_ = _w(_base(uint256(k.deal), S_SUBSCRIBED));
            if (k.bidId == 0) {
                require(ties[id] == 0, "no hold is tied to a subscription");
                require(indexed_ == id, "a subscription is the one its deal indexes");
                require(k.payee == wallet, "a subscription pays the wallet");
                require(k.payer == k.buyer, "the handler's subscriber pays for itself");
                if (k.set != 0) require(k.posted == 0 && k.set <= sets, "with signers: no count");
            } else {
                require(indexed_ == 0, "the price of a sale is indexed by no deal");
                require(k.set == 0 && k.posted == 0, "the price of a sale names no signers and no count");
                require(k.bidId <= bids, "it left a bid that was made");
                require(k.payee == saleTo[id], "it pays the seller's to");
                require(ties[id] == 1, "one hold for each price of a sale");
            }
            if (k.live) owed += k.amount;
        }
        // lists
        require(_w(_base(0, S_SETS)) == 0, "no list 0");
        for (uint256 id = 1; id <= sets; id++) {
            uint256 b = _base(id, S_SETS);
            uint256 n = _w(b);
            require(n >= 1 && n <= 8, "one to eight signers");
            uint256 e = uint256(keccak256(abi.encode(b)));
            for (uint256 i = 0; i < n; i++) {
                uint256 a = _w(e + i);
                require(a != 0 && a >> 160 == 0, "a signer");
                for (uint256 j = 0; j < i; j++) {
                    require(_w(e + j) != a, "no two alike");
                }
            }
        }
        // money
        require(tok.balanceOf(address(book)) == owed, "the book holds what it owes");
        require(doubles == 0, "no end taken twice");
    }

    /// Past every last second a stranger ends everything still standing.
    function drain() external {
        vm.warp(maxUntil + 1 + 3 days);
        for (uint256 id = 1; id <= freezes; id++) {
            if (_freeze(id).live) {
                vm.prank(stranger);
                book.thaw(id);
                thawed[id] = true;
            }
        }
        for (uint256 id = 1; id <= locks; id++) {
            if (_lock(id).live) {
                vm.prank(stranger);
                book.unlock(id);
                unlocked[id] = true;
            }
        }
        for (uint256 id = 1; id <= bids; id++) {
            if (_w(_base(id, S_BIDS)) != 0) {
                vm.prank(stranger);
                book.withdraw(id);
            }
        }
        require(tok.balanceOf(address(book)) == 0, "drained: no money");
        for (uint256 p = 0; p < 7; p++) {
            (uint256 h,) = co.heldSeats(people[p], address(book));
            require(h == 0, "drained: no seat on hold");
        }
    }

    function hitsOf() external view returns (uint256[24] memory) {
        return hits;
    }
}

contract SecA4State is R0Base {
    SecA4Handler internal h;

    function setUp() public {
        setUpR0();
        address[7] memory people = [A, B, C, X, Y, Z, W];
        for (uint256 i = 3; i < 7; i++) {
            approveBook(co, book, people[i], type(uint256).max);
        }
        h = new SecA4Handler(co, book, tok, people);
        targetContract(address(h));
        bytes4[] memory sels = new bytes4[](23);
        sels[0] = SecA4Handler.bid.selector;
        sels[1] = SecA4Handler.bidAcross.selector;
        sels[2] = SecA4Handler.sell.selector;
        sels[3] = SecA4Handler.withdraw.selector;
        sels[4] = SecA4Handler.sellAcross.selector;
        sels[5] = SecA4Handler.freeze.selector;
        sels[6] = SecA4Handler.release.selector;
        sels[7] = SecA4Handler.thaw.selector;
        sels[8] = SecA4Handler.subscribe.selector;
        sels[9] = SecA4Handler.subscribeAcross.selector;
        sels[10] = SecA4Handler.collect.selector;
        sels[11] = SecA4Handler.unlock.selector;
        sels[12] = SecA4Handler.mint.selector;
        sels[13] = SecA4Handler.postMint.selector;
        sels[14] = SecA4Handler.postBare.selector;
        sels[15] = SecA4Handler.affirm.selector;
        sels[16] = SecA4Handler.finalize.selector;
        sels[17] = SecA4Handler.execute.selector;
        sels[18] = SecA4Handler.warp.selector;
        sels[19] = SecA4Handler.courseMint.selector;
        sels[20] = SecA4Handler.courseAcross.selector;
        sels[21] = SecA4Handler.courseSell.selector;
        sels[22] = SecA4Handler.courseCollect.selector;
        targetSelector(FuzzSelector(address(h), sels));
    }

    function invariant_storage() public view {
        h.check();
    }

    function afterInvariant() public {
        h.drain();
    }

    // ---- fixed plays: a step, the check, and at the end the drain ----

    function _step(uint256 seed) internal {
        uint256 a = uint256(keccak256(abi.encode(seed, 1)));
        uint256 b = uint256(keccak256(abi.encode(seed, 2)));
        uint256 c = uint256(keccak256(abi.encode(seed, 3)));
        uint256 d = uint256(keccak256(abi.encode(seed, 4)));
        uint256 e = uint256(keccak256(abi.encode(seed, 5)));
        bool f = (seed >> 7) & 1 == 1;
        uint256 op = seed % 25;
        if (op == 0) h.bid(a, b, c, d, f);
        else if (op == 1) h.bidAcross(a, b, c, d, f);
        else if (op == 2) h.sell(a, b, c);
        else if (op == 3) h.withdraw(a);
        else if (op == 4) h.sellAcross(a, b, c, d);
        else if (op == 5) h.freeze(a, b, c, d, e, f);
        else if (op == 6) h.release(a);
        else if (op == 7) h.thaw(a);
        else if (op == 8) h.subscribe(a, b, c, d, e);
        else if (op == 9) h.subscribeAcross(a, b, c, d, f);
        else if (op == 10) h.collect(a);
        else if (op == 11) h.unlock(a);
        else if (op == 12) h.mint(a);
        else if (op == 13) h.postMint(a);
        else if (op == 14) h.postBare();
        else if (op == 15) h.affirm(a);
        else if (op == 16) h.finalize(a);
        else if (op == 17) h.execute(a);
        else if (op == 18) h.courseMint(a, b, f, (seed >> 9) & 1 == 1);
        else if (op == 19) h.courseAcross(a, b, c, f);
        else if (op == 20) h.courseSell(a, b, c);
        else if (op == 21) h.courseCollect(a, f);
        else h.warp(a);
    }

    function _play(uint256 seed, uint256 steps) internal returns (uint256[24] memory hits) {
        for (uint256 i = 0; i < steps; i++) {
            _step(uint256(keccak256(abi.encode(seed, i))));
            h.check();
        }
        hits = h.hitsOf();
        for (uint256 i = 0; i < 22; i++) {
            emit log_named_uint(vm.toString(i), hits[i]);
        }
        h.drain();
        h.check();
    }

    function _covered(uint256[24] memory hits) internal pure {
        // every entry of the book went through at least once
        for (uint256 i = 0; i <= 21; i++) {
            if (i == 2 || i == 10 || i == 12 || i == 14 || i == 15 || i == 16 || i == 17) continue;
            require(hits[i] != 0, string.concat("step never went through: ", vm.toString(i)));
        }
    }

    function test_statePlay_seed1() public {
        _covered(_play(1, 450));
    }

    function test_statePlay_seed2() public {
        _covered(_play(2, 450));
    }

    function test_statePlay_seed3() public {
        _covered(_play(3, 450));
    }

    /// The check is no empty measure: one word written where no entry
    /// writes it, and the check refuses the state.
    function test_check_refusesWordsNoEntryWrites() public {
        h.courseMint(1, 2, true, false); // a subscription paid by its minting
        h.courseAcross(2, 0, 2, false); // a sale across, released
        h.bidAcross(3, 1, 3, 1 days, false); // a bid with signers
        h.check();
        uint256 snap = vm.snapshotState();
        // a paid lock written live again
        uint256 lw = uint256(keccak256(abi.encode(uint256(1), uint256(7)))) + 2;
        bytes32 w2 = vm.load(address(book), bytes32(lw));
        vm.store(address(book), bytes32(lw), bytes32(uint256(w2) | (uint256(1) << 160)));
        vm.expectRevert(bytes("never live and paid"));
        h.check();
        vm.revertToState(snap);
        // a tie written ahead of the next hold
        vm.store(address(book), keccak256(abi.encode(book.freezeCount() + 1, uint256(10))), bytes32(uint256(1)));
        vm.expectRevert(bytes("no tie at 0 or ahead"));
        h.check();
        vm.revertToState(snap);
        // a bid's seats raised without the money
        uint256 bw = uint256(keccak256(abi.encode(book.bidCount(), uint256(3)))) + 4;
        vm.store(address(book), bytes32(bw), bytes32(uint256(vm.load(address(book), bytes32(bw))) + 1));
        vm.expectRevert(bytes("the book holds what it owes"));
        h.check();
        vm.revertToState(snap);
        // the lock word left set
        vm.store(address(book), bytes32(uint256(0)), bytes32(uint256(1)));
        vm.expectRevert(bytes("lock word at rest"));
        h.check();
    }

    function testFuzz_statePlay(uint256 seed) public {
        _play(seed, 60);
    }
}
