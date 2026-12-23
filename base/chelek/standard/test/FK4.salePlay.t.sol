// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test, console2} from "forge-std/Test.sol";
import {AcrossBase} from "./AcrossBase.sol";
import {ProposalsRead} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";
import {FK3HookedTok, IFK3Recipient} from "./FK3.payeeGate.t.sol";

/// A payee's recipient hook on the hooked token: shut, it refuses what
/// comes; open, it takes it; knocking, it takes it and first tries the
/// book's entries from inside the payment, each of which must be refused.
contract FK4Gate is IFK3Recipient {
    address public immutable owner;
    ChelekBook public immutable book;
    uint8 public mode; // 0 shut, 1 open, 2 open and knocking
    uint256 public knocks;
    uint256 public entered; // book entries that went through from inside a payment

    constructor(address owner_, ChelekBook book_) {
        owner = owner_;
        book = book_;
        mode = 1;
    }

    function setMode(uint8 m) external {
        require(msg.sender == owner, "owner");
        mode = m;
    }

    function tokensReceived(address, address, address, uint256) external {
        require(mode != 0, "shut");
        if (mode == 2) {
            knocks++;
            bytes[] memory none = new bytes[](0);
            uint256 nl = book.lockCount();
            uint256 nf = book.freezeCount();
            try book.collect(nl, none) {
                entered++;
            } catch {}
            try book.unlock(nl) {
                entered++;
            } catch {}
            try book.thaw(nf) {
                entered++;
            } catch {}
            try book.release(nf, none) {
                entered++;
            } catch {}
            try book.withdraw(1) {
                entered++;
            } catch {}
        }
    }
}

/// FUZZ seat, round 4: the sale across chains on the chain of the money.
/// The lock `sellAcross` makes names no signers: `collect` never pays it,
/// and the release of the hold made with it is its one payment. This
/// handler mixes sales across chains, plain holds (some under a sale's
/// deal and signers), subscriptions, standing bids and plain sales, keys
/// handed on at the family's succession book, payees on a hooked token
/// whose gates refuse now and then (and knock on the book from inside the
/// payment), and time running over every `until`, the seller choosing
/// each sale's term. Every step it reads the whole account at the book
/// by its views, every record's standing against its model, every key's
/// seats on the book's hold against its standing holds, and the book's
/// own seats; every release and collect is weighed against the receipt as
/// the specification reads it, every money movement against its one
/// destination. Drained, every sale has ended in one of two ways: paid to
/// its payee with its seats moved to its bidder, or returned to its payer's
/// current key with its seats thawed back to its seller.
contract FK4SaleHandler is Test, ProposalsRead {
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;
    uint256 internal constant NSIGN = 5;
    uint256 internal constant ORDER = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
    uint256 internal constant HALF = 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;
    uint256 internal constant CAP_BIDS = 50;
    uint256 internal constant CAP_SALES = 70;
    uint256 internal constant CAP_HOLDS = 30;
    uint256 internal constant CAP_SUBS = 30;

    ChelekBook public book;
    Chelek public co;
    MockERC20 public tok;
    FK3HookedTok public ht;

    address[] public roots;
    mapping(address => address) public keyOf; // record's root -> its current key (the model)
    address[] public allKeys;
    address[] public retired;
    uint256 internal fresh = 0xF4000;

    address[NSIGN] public sAddr;
    uint256[NSIGN] internal sKey;
    address public stranger;
    uint256 internal strangerKey;

    address[4] public payees;
    FK4Gate[3] public gates;

    mapping(address => uint256) public donated;

    struct Sale {
        uint256 lockId;
        uint256 freezeId;
        address seller;
        address bidder;
        uint256 n;
        address payee;
        address payer;
        address token;
        uint256 amount;
        uint256 until;
        uint8 lockHow; // 0 standing, 1 paid by the release, 2 returned by unlock
        uint8 holdHow; // 0 standing, 1 released to the bidder, 2 thawed to the seller
    }

    struct Hold {
        uint256 freezeId;
        address seller;
        address to;
        uint256 n;
        uint256 until;
        uint8 how; // 0 standing, 1 released, 2 thawed
        bool underSale; // written under a sale's deal and signers
    }

    struct Sub {
        uint256 lockId;
        address payer;
        address token;
        uint256 amount;
        uint256 until;
        uint8 how; // 0 standing, 1 collected, 2 returned
    }

    Sale[] internal sales;
    Hold[] internal holds;
    Sub[] internal subs;
    mapping(uint256 => uint256) public saleOfLock; // index + 1
    mapping(uint256 => uint256) public saleOfHold;
    mapping(uint256 => uint256) public plainOfHold;
    mapping(uint256 => uint256) public subOfLock;
    mapping(uint256 => uint8[]) internal bidList; // bidId -> signer indices
    mapping(uint256 => uint8[]) internal holdList; // freezeId -> signer indices
    mapping(uint256 => uint8[]) internal lockList; // a subscription's lockId -> signer indices
    uint256 public acrossBids;

    uint256 public bad;
    string public firstBad;

    uint256 public nBidAcross;
    uint256 public nSellAcross;
    uint256 public nReleasePaid;
    uint256 public nReleaseGateRefused;
    uint256 public nReleaseSpoiltRefused;
    uint256 public nPlainRelease;
    uint256 public nPlainUnderSaleRelease;
    uint256 public nThawSale;
    uint256 public nUnlockSale;
    uint256 public nCollectSaleRefused;
    uint256 public nSub;
    uint256 public nSubCollected;
    uint256 public nSubSpoiltRefused;
    uint256 public nSubUnlocked;
    uint256 public nRotate;
    uint256 public nFormerRefused;
    uint256 public nEdgeRelease;
    uint256 public nEdgeLate;
    uint256 public nSellSkips;
    uint256 public nWithdraw;
    uint256 public nSteps;

    constructor(Chelek co_, ChelekBook book_, MockERC20 tok_, FK3HookedTok ht_, address[7] memory roots_) {
        co = co_;
        book = book_;
        tok = tok_;
        ht = ht_;
        for (uint256 i = 0; i < 7; i++) {
            address r = roots_[i];
            roots.push(r);
            keyOf[r] = r;
            _newKey(r);
        }
        for (uint256 i = 0; i < NSIGN; i++) {
            (sAddr[i], sKey[i]) = makeAddrAndKey(string(abi.encodePacked("fk4 signer ", vm.toString(i))));
        }
        (stranger, strangerKey) = makeAddrAndKey("fk4 stranger");
        for (uint256 i = 0; i < 3; i++) {
            payees[i] = address(uint160(0x9A40 + i));
            gates[i] = new FK4Gate(address(this), book_);
            vm.prank(payees[i]);
            ht_.setRecipientHook(address(gates[i]));
        }
        payees[3] = address(0x9A43);
    }

    // ------------------------------------------------------------------
    // helpers
    // ------------------------------------------------------------------

    function _bad(string memory why) internal {
        if (bad == 0) firstBad = why;
        bad++;
    }

    function _check(bool ok, string memory why) internal {
        if (!ok) _bad(why);
    }

    function _now() internal view returns (uint256) {
        return vm.getBlockTimestamp();
    }

    function _newKey(address k) internal {
        allKeys.push(k);
        tok.mint(k, 1e30);
        ht.mint(k, 1e30);
        vm.startPrank(k);
        tok.approve(address(book), type(uint256).max);
        ht.approve(address(book), type(uint256).max);
        vm.stopPrank();
    }

    function keyCount() external view returns (uint256) {
        return allKeys.length;
    }

    function saleCount() external view returns (uint256) {
        return sales.length;
    }

    function saleAt(uint256 i) external view returns (Sale memory) {
        return sales[i];
    }

    function holdCount() external view returns (uint256) {
        return holds.length;
    }

    function holdAt(uint256 i) external view returns (Hold memory) {
        return holds[i];
    }

    function subCount() external view returns (uint256) {
        return subs.length;
    }

    function subAt(uint256 i) external view returns (Sub memory) {
        return subs[i];
    }

    function _cur(uint256 r) internal view returns (address) {
        return keyOf[roots[r % roots.length]];
    }

    function _current(address a) internal view returns (address) {
        return GaleedSuccessionBook(SUCCESSION).current(a);
    }

    function _free(address k) internal view returns (uint256) {
        (, uint256 all) = co.heldSeats(k, address(book));
        return co.seatsOf(k) - all;
    }

    function _list(uint256 r) internal pure returns (uint8[] memory idx) {
        uint256 n = 1 + r % 4;
        idx = new uint8[](n);
        uint256 used;
        uint256 x = r >> 8;
        for (uint256 i = 0; i < n; i++) {
            uint8 j = uint8(x % NSIGN);
            x >>= 4;
            while (used & (uint256(1) << j) != 0) {
                j = uint8((j + 1) % NSIGN);
            }
            used |= uint256(1) << j;
            idx[i] = j;
        }
    }

    function _addrs(uint8[] memory idx) internal view returns (address[] memory a) {
        a = new address[](idx.length);
        for (uint256 i = 0; i < idx.length; i++) {
            a[i] = sAddr[idx[i]];
        }
    }

    function _bal(address token, address who) internal view returns (uint256) {
        return MockERC20(token).balanceOf(who);
    }

    // ---- the receipt, as the specification reads it ----

    function _digest(bytes32 deal) internal pure returns (bytes32) {
        bytes32 domain = keccak256(
            abi.encode(keccak256("EIP712Domain(string name,string version)"), keccak256("chelek.book"), keccak256("1"))
        );
        return keccak256(
            abi.encodePacked(bytes2(0x1901), domain, keccak256(abi.encode(keccak256("Receipt(bytes32 deal)"), deal)))
        );
    }

    function _sig(uint256 pk, bytes32 deal) internal pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, _digest(deal));
        if (uint256(s) > HALF) {
            s = bytes32(ORDER - uint256(s));
            v = v == 27 ? 28 : 27;
        }
        return abi.encodePacked(r, s, v);
    }

    function _whole(uint8[] memory idx, bytes32 deal) internal view returns (bytes[] memory s) {
        s = new bytes[](idx.length);
        for (uint256 i = 0; i < idx.length; i++) {
            s[i] = _sig(sKey[idx[i]], deal);
        }
    }

    /// Six in ten whole; else spoilt in one of nine ways.
    function _receipt(uint8[] memory idx, bytes32 deal, uint256 mode) internal view returns (bytes[] memory s) {
        uint256 n = idx.length;
        if (mode % 10 < 7) return _whole(idx, deal);
        uint256 kind = (mode >> 8) % 9;
        uint256 at = n == 0 ? 0 : (mode >> 16) % n;
        if (kind == 0) {
            s = new bytes[](n == 0 ? 0 : n - 1);
            for (uint256 i = 0; i < s.length; i++) {
                s[i] = _sig(sKey[idx[i]], deal);
            }
        } else if (kind == 1) {
            s = new bytes[](n + 1);
            for (uint256 i = 0; i < n; i++) {
                s[i] = _sig(sKey[idx[i]], deal);
            }
            s[n] = _sig(strangerKey, deal);
        } else if (kind == 2) {
            s = _whole(idx, keccak256(abi.encode(deal)));
        } else if (kind == 3) {
            s = _whole(idx, deal);
            if (n != 0) s[at] = _sig(strangerKey, deal);
        } else if (kind == 4) {
            s = _whole(idx, deal);
            if (n != 0) {
                uint256 bit = (mode >> 24) % 520;
                bytes memory g = s[at];
                g[bit / 8] = bytes1(uint8(g[bit / 8]) ^ uint8(uint256(1) << (bit % 8)));
            }
        } else if (kind == 5) {
            s = new bytes[](n);
            for (uint256 i = 0; i < n; i++) {
                s[i] = _sig(sKey[idx[(i + 1) % n]], deal);
            }
            if (n == 1) s[0] = _sig(strangerKey, deal);
        } else if (kind == 6) {
            s = _whole(idx, deal);
            if (n != 0) {
                bytes memory g = s[at];
                bytes32 rr;
                bytes32 ss;
                assembly ("memory-safe") {
                    rr := mload(add(g, 32))
                    ss := mload(add(g, 64))
                }
                uint8 v = uint8(g[64]);
                s[at] = abi.encodePacked(rr, bytes32(ORDER - uint256(ss)), v == 27 ? uint8(28) : uint8(27));
            }
        } else if (kind == 7) {
            s = _whole(idx, deal);
            if (n != 0) s[at][64] = bytes1(uint8((mode >> 32) % 2 == 0 ? 29 : 1));
        } else {
            s = new bytes[](0);
        }
    }

    function _specOk(address[] memory list, bytes32 deal, bytes[] memory sigs) internal pure returns (bool) {
        uint256 n = list.length;
        if (n == 0 || sigs.length != n) return false;
        bytes32 dg = _digest(deal);
        for (uint256 i = 0; i < n; i++) {
            bytes memory g = sigs[i];
            if (g.length != 65) return false;
            bytes32 rr;
            bytes32 ss;
            assembly ("memory-safe") {
                rr := mload(add(g, 32))
                ss := mload(add(g, 64))
            }
            uint8 v = uint8(g[64]);
            if (uint256(ss) > HALF || (v != 27 && v != 28)) return false;
            address got = ecrecover(dg, v, rr, ss);
            if (got == address(0) || got != list[i]) return false;
        }
        return true;
    }

    function _shut(address payee, address token) internal view returns (bool) {
        if (token != address(ht)) return false;
        for (uint256 i = 0; i < 3; i++) {
            if (payees[i] == payee) return gates[i].mode() == 0;
        }
        return false;
    }

    // ------------------------------------------------------------------
    // the walk
    // ------------------------------------------------------------------

    function act(uint256 r, uint256 r2) external {
        uint256 a = r % 100;
        if (a < 10) bidAcross(r2);
        else if (a < 28) sellAcross(r2);
        else if (a < 46) release(r2);
        else if (a < 52) collect(r2);
        else if (a < 56) thaw(r2);
        else if (a < 60) unlock(r2);
        else if (a < 67) warp(r2);
        else if (a < 70) rotate(r2);
        else if (a < 74) freezePlain(r2);
        else if (a < 78) subscribe(r2);
        else if (a < 83) toggleGate(r2);
        else if (a < 84) warp(r2);
        else if (a < 86) withdraw(r2);
        else if (a < 88) plainBid(r2);
        else if (a < 90) sellPlain(r2);
        else if (a < 91) donate(r2);
        else if (a < 94) formerTries(r2);
        else if (a < 97) edge(r2);
        else vm.roll(vm.getBlockNumber() + 1 + r2 % 8);
        nSteps++;
        afterStep();
    }

    function bidAcross(uint256 r2) public {
        if (book.bidCount() >= CAP_BIDS) return;
        address who = _cur(r2);
        address token = (r2 >> 8) % 2 == 0 ? address(tok) : address(ht);
        uint256 price = 1 + (r2 >> 16) % 1e6;
        uint256 seats = 1 + (r2 >> 40) % 5;
        uint8[] memory idx = _list(r2 >> 48);
        uint256 hold = 1 + (r2 >> 96) % 3000;
        uint256 b0 = _bal(token, address(book));
        vm.prank(who);
        try book.bidAcross(token, price, seats, who, _addrs(idx), vm.getBlockTimestamp() + hold) returns (uint256 id) {
            bidList[id] = idx;
            acrossBids++;
            nBidAcross++;
            _check(_bal(token, address(book)) == b0 + price * seats, "bidAcross: the escrow");
        } catch {}
    }

    function _liveAcrossBid(uint256 seed) internal view returns (uint256 id) {
        uint256 nb = book.bidCount();
        if (nb == 0) return 0;
        uint256 start = seed % nb;
        for (uint256 i = 0; i < nb; i++) {
            uint256 c = 1 + (start + i) % nb;
            (address bidder,,,, uint256 left, uint256 until,) = book.bidOf(c);
            if (bidder != address(0) && left != 0 && book.signersOf(c).length != 0 && _now() < until) return c;
        }
    }

    function _sellerWithSeats(uint256 seed, address not_) internal view returns (address) {
        uint256 n = roots.length;
        for (uint256 j = 0; j < n; j++) {
            address k = keyOf[roots[(seed % n + j) % n]];
            if (k != not_ && _free(k) > 0) return k;
        }
        return address(0);
    }

    struct SaleTry {
        uint256 id;
        address bidder;
        address payer;
        address token;
        uint256 price;
        uint256 left;
        uint256 hold;
        address seller;
        uint256 n;
        address payee;
        uint256 b0;
        uint256 seller0;
    }

    function sellAcross(uint256 r2) public {
        if (sales.length >= CAP_SALES) return;
        SaleTry memory t;
        t.id = _liveAcrossBid(r2);
        if (t.id == 0) return;
        (t.bidder, t.payer, t.token, t.price, t.left,,) = book.bidOf(t.id);
        // the seller's term: any number of seconds up to what is left of the bid's time
        (,,,,, uint256 bidUntil,) = book.bidOf(t.id);
        t.hold = 1 + (r2 >> 100) % (bidUntil - _now());
        t.seller = _sellerWithSeats(r2 >> 8, t.bidder);
        if (t.seller == address(0)) return;
        t.n = 1 + (r2 >> 16) % t.left;
        uint256 free = _free(t.seller);
        if (t.n > free) t.n = free;
        t.payee = (r2 >> 24) % 8 == 0 ? t.seller : payees[(r2 >> 28) % 4];
        t.b0 = _bal(t.token, address(book));
        t.seller0 = co.seatsOf(t.seller);
        uint256 nf0 = book.freezeCount();
        uint256 nl0 = book.lockCount();
        vm.prank(t.seller);
        co.approveSeats(address(book), t.n);
        vm.prank(t.seller);
        try book.sellAcross(t.id, t.n, t.payee, _now() + t.hold) returns (bytes32 deal, uint256 fid, uint256 lid) {
            nSellAcross++;
            _check(fid == nf0 + 1 && lid == nl0 + 1, "sellAcross: the numbers");
            _check(deal == keccak256(abi.encode(block.chainid, address(book), lid)), "sellAcross: the deal");
            sales.push(
                Sale(lid, fid, t.seller, t.bidder, t.n, t.payee, t.payer, t.token, t.price * t.n, _now() + t.hold, 0, 0)
            );
            saleOfLock[lid] = sales.length;
            saleOfHold[fid] = sales.length;
            holdList[fid] = bidList[t.id];
            _checkSaleRecords(sales.length - 1, deal);
            _check(_bal(t.token, address(book)) == t.b0, "sellAcross: money moved");
            _check(co.seatsOf(t.seller) == t.seller0, "sellAcross: seats moved");
            (, uint256 left2,,,,) = _bidTail(t.id);
            _check(left2 == t.left - t.n, "sellAcross: the bid's seats");
        } catch {
            _bad("sellAcross refused a good sale");
        }
        vm.prank(t.seller);
        co.approveSeats(address(book), 0);
    }

    function _bidTail(uint256 id) internal view returns (address, uint256, uint256, address, address, uint256) {
        (address bidder, address payer, address token, uint256 price, uint256 seats, uint256 until,) = book.bidOf(id);
        return (bidder, seats, price, payer, token, until);
    }

    function _checkSaleRecords(uint256 i, bytes32 deal) internal {
        Sale storage s = sales[i];
        (address seller, address to, uint256 seats, bytes32 fdeal, address[] memory fsigners, uint256 fu, bool flive) =
            book.freezeOf(s.freezeId);
        _check(seller == s.seller && to == s.bidder && seats == s.n && fdeal == deal, "sale: its hold");
        _check(fu == s.until && flive, "sale: its hold's until");
        _check(keccak256(abi.encode(fsigners)) == keccak256(abi.encode(_addrs(holdList[s.freezeId]))), "sale: the hold's signers");
        (
            address payer,
            address token,
            uint256 amount,
            address payee,
            bytes32 ldeal,
            address[] memory lsigners,
            uint256 lu,
            bool llive,
            bool paid
        ) = book.lockOf(s.lockId);
        _check(payer == s.payer && token == s.token && amount == s.amount && payee == s.payee, "sale: its lock");
        _check(ldeal == deal && lu == s.until && llive && !paid, "sale: its lock's deal and until");
        _check(lsigners.length == 0, "sale: its lock names signers");
    }

    function _pickHold(uint256 seed) internal view returns (uint256) {
        uint256 nf = book.freezeCount();
        if (nf == 0) return 0;
        uint256 start = seed % nf;
        uint256 anyLive;
        for (uint256 i = 0; i < nf; i++) {
            uint256 c = 1 + (start + i) % nf;
            (,,,,, uint256 until, bool live) = book.freezeOf(c);
            if (!live) continue;
            if (anyLive == 0) anyLive = c;
            if (_now() <= until && ((seed >> 200) % 3 != 0 || saleOfHold[c] != 0)) return c;
        }
        return anyLive != 0 ? anyLive : 1 + start;
    }

    struct RelTry {
        uint256 f;
        address seller;
        address to;
        uint256 n;
        bytes32 deal;
        address[] signers;
        uint256 until;
        bool live;
        bool ok;
        uint256 si;
        uint256 pi;
        uint256 bt0;
        uint256 bh0;
        uint256 payee0;
        uint256 seller0;
        uint256 to0;
    }

    function release(uint256 r2) public {
        RelTry memory t;
        t.f = _pickHold(r2);
        if (t.f == 0) return;
        (t.seller, t.to, t.n, t.deal, t.signers, t.until, t.live) = book.freezeOf(t.f);
        bytes[] memory sigs = _receipt(holdList[t.f], t.deal, r2 >> 8);
        _doRelease(t, sigs);
    }

    function _doRelease(RelTry memory t, bytes[] memory sigs) internal returns (bool went) {
        t.ok = _specOk(t.signers, t.deal, sigs);
        t.si = saleOfHold[t.f];
        t.pi = plainOfHold[t.f];
        t.bt0 = _bal(address(tok), address(book));
        t.bh0 = _bal(address(ht), address(book));
        Sale memory s;
        if (t.si != 0) {
            s = sales[t.si - 1];
            t.payee0 = _bal(s.token, s.payee);
        }
        t.seller0 = co.seatsOf(t.seller);
        t.to0 = co.seatsOf(t.to);
        try book.release(t.f, sigs) {
            went = true;
        } catch {}
        uint256 bt1 = _bal(address(tok), address(book));
        uint256 bh1 = _bal(address(ht), address(book));
        if (went) {
            _check(t.live && _now() <= t.until && t.ok, "release went through without a whole receipt in time");
            if (t.to != t.seller) {
                _check(co.seatsOf(t.to) == t.to0 + t.n && co.seatsOf(t.seller) == t.seller0 - t.n, "release: the seats");
            }
            if (t.si != 0) {
                Sale storage sw = sales[t.si - 1];
                _check(sw.holdHow == 0 && sw.lockHow == 0, "release of a sale that had ended");
                sw.holdHow = 1;
                sw.lockHow = 1;
                uint256 outT = s.token == address(tok) ? s.amount : 0;
                uint256 outH = s.token == address(ht) ? s.amount : 0;
                _check(t.bt0 == bt1 + outT && t.bh0 == bh1 + outH, "release: what left the book");
                if (s.payee != address(book)) {
                    _check(_bal(s.token, s.payee) == t.payee0 + s.amount, "release: what the payee got");
                }
                nReleasePaid++;
            } else {
                _check(t.bt0 == bt1 && t.bh0 == bh1, "release of a plain hold moved money");
                if (t.pi != 0) {
                    Hold storage hw = holds[t.pi - 1];
                    _check(hw.how == 0, "release of a plain hold that had ended");
                    hw.how = 1;
                    if (hw.underSale) nPlainUnderSaleRelease++;
                    else nPlainRelease++;
                }
            }
        } else {
            _check(t.bt0 == bt1 && t.bh0 == bh1, "a refused release moved money");
            (,,,,,, bool still) = book.freezeOf(t.f);
            _check(still == t.live, "a refused release ended its hold");
            if (t.live && _now() <= t.until && t.ok) {
                if (t.si != 0 && _shut(s.payee, s.token)) nReleaseGateRefused++;
                else _bad("a whole receipt in time was refused");
            } else {
                nReleaseSpoiltRefused++;
            }
        }
    }

    function _pickLock(uint256 seed) internal view returns (uint256) {
        uint256 nl = book.lockCount();
        if (nl == 0) return 0;
        uint256 start = seed % nl;
        for (uint256 i = 0; i < nl; i++) {
            uint256 c = 1 + (start + i) % nl;
            (,,,,,, uint256 until, bool live,) = book.lockOf(c);
            if (live && _now() <= until) return c;
        }
        return 1 + start;
    }

    /// A sale's lock that stands, where there is one.
    function _pickStandingSale(uint256 seed) internal view returns (uint256) {
        uint256 nl = book.lockCount();
        for (uint256 i = 0; i < nl; i++) {
            uint256 c = 1 + (seed + i) % nl;
            (,,,,,, uint256 until, bool live,) = book.lockOf(c);
            if (live && _now() <= until && saleOfLock[c] != 0) return c;
        }
        return 0;
    }

    function collect(uint256 r2) public {
        uint256 l = (r2 >> 20) % 2 == 0 ? _pickStandingSale(r2) : 0;
        if (l == 0) l = _pickLock(r2);
        if (l == 0) return;
        (, address token, uint256 amount,, bytes32 deal, address[] memory signers, uint256 until, bool live,) =
            book.lockOf(l);
        uint256 si = saleOfLock[l];
        uint256 bt0 = _bal(address(tok), address(book));
        uint256 bh0 = _bal(address(ht), address(book));
        if (si != 0) {
            // the strongest offer: the whole receipt of the hold's signers
            Sale memory s = sales[si - 1];
            bytes[] memory sigs = (r2 >> 8) % 4 == 0 ? new bytes[](0) : _whole(holdList[s.freezeId], deal);
            try book.collect(l, sigs) {
                _bad("collect paid a sale's lock");
            } catch (bytes memory err) {
                bytes4 want = !live
                    ? ChelekBook.NotLive.selector
                    : _now() > until
                        ? ChelekBook.TooLate.selector
                        : co.standing() != 0 ? ChelekBook.TooEarly.selector : ChelekBook.BadReceipt.selector;
                _check(err.length >= 4 && bytes4(err) == want, "collect of a sale's lock: the error");
                if (live && _now() <= until) nCollectSaleRefused++;
            }
            _check(_bal(address(tok), address(book)) == bt0 && _bal(address(ht), address(book)) == bh0, "collect of a sale's lock moved money");
            return;
        }
        uint256 ui = subOfLock[l];
        if (ui == 0) return;
        bytes[] memory sg = _receipt(lockList[l], deal, r2 >> 8);
        // no finalized issue standing at the company is part of collect's word
        bool ok = _specOk(signers, deal, sg) && co.standing() == 0;
        address w = co.wallet();
        uint256 w0 = _bal(token, w);
        bool went;
        try book.collect(l, sg) {
            went = true;
        } catch {}
        if (went) {
            _check(live && _now() <= until && ok, "collect went through without a whole receipt in time, or under a standing issue");
            Sub storage u = subs[ui - 1];
            _check(u.how == 0, "a subscription collected twice");
            u.how = 1;
            _check(_bal(token, w) == w0 + amount, "collect: the wallet");
            _check(
                _bal(address(tok), address(book)) + (token == address(tok) ? amount : 0) == bt0
                    && _bal(address(ht), address(book)) + (token == address(ht) ? amount : 0) == bh0,
                "collect: what left the book"
            );
            nSubCollected++;
        } else {
            _check(_bal(address(tok), address(book)) == bt0 && _bal(address(ht), address(book)) == bh0, "a refused collect moved money");
            if (live && _now() <= until && ok) _bad("collect refused a whole receipt in time");
            else nSubSpoiltRefused++;
        }
    }

    function _thaw(uint256 f, bool must) internal {
        (address seller,,,,, uint256 until, bool live) = book.freezeOf(f);
        uint256 s0 = co.seatsOf(seller);
        bool went;
        try book.thaw(f) {
            went = true;
        } catch {}
        if (went) {
            _check(live && _now() > until, "thaw out of time");
            _check(co.seatsOf(seller) == s0, "thaw moved seats");
            uint256 si = saleOfHold[f];
            if (si != 0) {
                Sale storage s = sales[si - 1];
                _check(s.holdHow == 0, "a sale's hold ended twice");
                s.holdHow = 2;
                nThawSale++;
            }
            uint256 pi = plainOfHold[f];
            if (pi != 0) {
                Hold storage h = holds[pi - 1];
                _check(h.how == 0, "a hold ended twice");
                h.how = 2;
            }
        } else if (must || (live && _now() > until)) {
            _bad("thaw after until was refused");
        }
    }

    function thaw(uint256 r2) public {
        uint256 nf = book.freezeCount();
        if (nf == 0) return;
        uint256 start = r2 % nf;
        for (uint256 i = 0; i < nf; i++) {
            uint256 c = 1 + (start + i) % nf;
            (,,,,, uint256 until, bool live) = book.freezeOf(c);
            if (live && _now() > until) return _thaw(c, true);
        }
        _thaw(1 + start, false);
    }

    function _unlock(uint256 l, bool must) internal {
        (address payer, address token, uint256 amount,,,, uint256 until, bool live,) = book.lockOf(l);
        (,, uint256 bidId,) = book.termsOf(l);
        (,,,,, uint256 bidUntil,) = book.bidOf(bidId);
        bool back = bidId != 0 && _now() <= bidUntil; // a sale's price returns into its standing bid
        address to = _current(payer);
        uint256 to0 = _bal(token, to);
        uint256 b0 = _bal(token, address(book));
        bool went;
        try book.unlock(l) {
            went = true;
        } catch {}
        if (went) {
            _check(live && _now() > until, "unlock out of time");
            if (back) {
                _check(_bal(token, address(book)) == b0, "unlock: a sale's price back into its bid moved money");
            } else {
                _check(_bal(token, to) == to0 + amount && _bal(token, address(book)) + amount == b0, "unlock: the payer's current key");
            }
            uint256 si = saleOfLock[l];
            if (si != 0) {
                Sale storage s = sales[si - 1];
                _check(s.lockHow == 0, "a sale's lock ended twice");
                s.lockHow = 2;
                nUnlockSale++;
            }
            uint256 ui = subOfLock[l];
            if (ui != 0) {
                Sub storage u = subs[ui - 1];
                _check(u.how == 0, "a subscription ended twice");
                u.how = 2;
                nSubUnlocked++;
            }
        } else if (must || (live && _now() > until)) {
            _bad("unlock after until was refused");
        }
    }

    function unlock(uint256 r2) public {
        uint256 nl = book.lockCount();
        if (nl == 0) return;
        uint256 start = r2 % nl;
        for (uint256 i = 0; i < nl; i++) {
            uint256 c = 1 + (start + i) % nl;
            (,,,,,, uint256 until, bool live,) = book.lockOf(c);
            if (live && _now() > until) return _unlock(c, true);
        }
        _unlock(1 + start, false);
    }

    function warp(uint256 r2) public {
        vm.warp(_now() + r2 % 600);
        vm.roll(vm.getBlockNumber() + 1);
    }

    function rotate(uint256 r2) public {
        address root = roots[r2 % roots.length];
        address old = keyOf[root];
        address nk = address(uint160(fresh++));
        vm.prank(old);
        GaleedSuccessionBook(SUCCESSION).declare(nk);
        vm.prank(nk);
        GaleedSuccessionBook(SUCCESSION).accede(old);
        keyOf[root] = nk;
        retired.push(old);
        _newKey(nk);
        nRotate++;
        if ((r2 >> 8) % 4 != 0) {
            vm.startPrank(nk);
            try co.bindWallet(nk, address(0)) {} catch {}
            try co.acceptFunding(nk) {} catch {}
            vm.stopPrank();
        }
        if ((r2 >> 16) % 4 != 0) {
            // the new key gathers what stands free under the old one
            uint256 free = _free(old);
            if (free != 0) {
                vm.prank(nk);
                try co.transferSeatsFrom(old, nk, free) {} catch {
                    _bad("a current key could not gather its record's free seats");
                }
            }
        }
    }

    function freezePlain(uint256 r2) public {
        if (holds.length >= CAP_HOLDS) return;
        address seller = _sellerWithSeats(r2, address(0));
        if (seller == address(0)) return;
        uint256 n = 1 + (r2 >> 8) % 2;
        uint256 free = _free(seller);
        if (n > free) n = free;
        bytes32 deal;
        uint8[] memory idx;
        address to;
        bool underSale;
        if ((r2 >> 16) % 2 == 0 && sales.length != 0) {
            Sale storage s = sales[(r2 >> 24) % sales.length];
            (,,, deal,,,) = book.freezeOf(s.freezeId);
            idx = holdList[s.freezeId];
            to = s.bidder;
            underSale = true;
        } else {
            deal = keccak256(abi.encode("fk4 plain", r2));
            idx = _list(r2 >> 32);
            to = _cur(r2 >> 40);
        }
        uint256 until = _now() + 1 + (r2 >> 48) % 3000;
        uint256 nf0 = book.freezeCount();
        vm.prank(seller);
        co.approveSeats(address(book), n);
        vm.prank(seller);
        try book.freeze(deal, to, n, _addrs(idx), until) returns (uint256 fid) {
            _check(fid == nf0 + 1, "freeze: the number");
            holds.push(Hold(fid, seller, to, n, until, 0, underSale));
            plainOfHold[fid] = holds.length;
            holdList[fid] = idx;
        } catch {}
        vm.prank(seller);
        co.approveSeats(address(book), 0);
    }

    function subscribe(uint256 r2) public {
        if (subs.length >= CAP_SUBS) return;
        address who = _cur(r2);
        address token = (r2 >> 8) % 2 == 0 ? address(tok) : address(ht);
        uint256 amount = 1 + (r2 >> 16) % 1e6;
        uint8[] memory idx = _list(r2 >> 48);
        uint256 until = _now() + 1 + (r2 >> 96) % 3000;
        uint256 b0 = _bal(token, address(book));
        vm.prank(who);
        try book.subscribeAcross(token, amount, 1, who, _addrs(idx), until) returns (bytes32 deal, uint256 lid) {
            subs.push(Sub(lid, who, token, amount, until, 0));
            subOfLock[lid] = subs.length;
            lockList[lid] = idx;
            nSub++;
            (address payer, address t2, uint256 a2, address payee, bytes32 d2, address[] memory signers, uint256 u2, bool live,)
            = book.lockOf(lid);
            _check(
                payer == who && t2 == token && a2 == amount && payee == co.wallet() && d2 == deal && u2 == until && live,
                "subscribe: its lock"
            );
            _check(keccak256(abi.encode(signers)) == keccak256(abi.encode(_addrs(idx))), "subscribe: its signers");
            _check(_bal(token, address(book)) == b0 + amount, "subscribe: the pull");
        } catch {}
    }

    function toggleGate(uint256 r2) public {
        gates[r2 % 3].setMode(uint8((r2 >> 8) % 3));
    }

    function withdraw(uint256 r2) public {
        uint256 nb = book.bidCount();
        if (nb == 0) return;
        uint256 id = 1 + r2 % nb;
        (address bidder, address payer, address token, uint256 price, uint256 seats, uint256 until, uint256 posted) =
            book.bidOf(id);
        bool free = _now() > until || (book.signersOf(id).length == 0 && co.proposalCount() > posted);
        address to = _current(payer);
        uint256 to0 = token == address(0) ? 0 : _bal(token, to);
        bool went;
        try book.withdraw(id) {
            went = true;
        } catch {}
        if (went) {
            _check(free, "withdraw before its time");
            _check(_bal(token, to) == to0 + price * seats, "withdraw: the payer's current key");
            nWithdraw++;
        } else if (bidder != address(0) && free) {
            _bad("withdraw past its time was refused");
        }
    }

    function plainBid(uint256 r2) public {
        if (book.bidCount() >= CAP_BIDS) return;
        address who = _cur(r2);
        address token = (r2 >> 8) % 2 == 0 ? address(tok) : address(ht);
        vm.prank(who);
        try book.bid(token, 1 + (r2 >> 16) % 1e6, 1 + (r2 >> 40) % 3, who, vm.getBlockTimestamp() + 1 + (r2 >> 64) % 3000, postedOf(book)) {} catch {}
    }

    function sellPlain(uint256 r2) public {
        uint256 nb = book.bidCount();
        if (nb == 0) return;
        address seller = _sellerWithSeats(r2, address(0));
        if (seller == address(0)) return;
        uint256[] memory ids = new uint256[](3);
        uint256[3] memory before;
        bool[3] memory acr;
        for (uint256 i = 0; i < 3; i++) {
            ids[i] = 1 + (r2 >> (8 + 16 * i)) % nb;
            (,,,, uint256 seats,,) = book.bidOf(ids[i]);
            acr[i] = book.signersOf(ids[i]).length != 0;
            before[i] = seats;
        }
        address token = (r2 >> 60) % 2 == 0 ? address(tok) : address(ht);
        uint256 n = 1 + (r2 >> 64) % 2;
        uint256 free = _free(seller);
        if (n > free) n = free;
        vm.prank(seller);
        co.approveSeats(address(book), n);
        vm.prank(seller);
        try book.sell(token, n, 0, new address[](0), ids, payees[(r2 >> 70) % 4]) {
            for (uint256 i = 0; i < 3; i++) {
                if (!acr[i]) continue;
                (,,,, uint256 seats,,) = book.bidOf(ids[i]);
                _check(seats == before[i], "sell filled a bid across chains");
                nSellSkips++;
            }
        } catch {}
        vm.prank(seller);
        co.approveSeats(address(book), 0);
    }

    function donate(uint256 r2) public {
        address token = r2 % 2 == 0 ? address(tok) : address(ht);
        uint256 v = 1 + (r2 >> 8) % 1e5;
        MockERC20(token).mint(address(book), v);
        donated[token] += v;
    }

    /// A key its record has handed on tries every entry that reads its caller.
    function formerTries(uint256 r2) public {
        if (retired.length == 0) return;
        address old = retired[r2 % retired.length];
        uint8[] memory idx = _list(r2 >> 8);
        address[] memory list = _addrs(idx);
        vm.prank(old);
        try book.bidAcross(address(tok), 1, 1, old, list, vm.getBlockTimestamp() + 100) {
            _bad("a former key placed a bid across chains");
        } catch {
            nFormerRefused++;
        }
        uint256 posted = postedOf(book) + 1;
        vm.prank(old);
        if (list.length == 0) {
            try book.subscribe(address(tok), 1, 1, old, _now() + 100, posted) {
                _bad("a former key subscribed");
            } catch {
                nFormerRefused++;
            }
        } else {
            try book.subscribeAcross(address(tok), 1, 1, old, list, _now() + 100) {
                _bad("a former key subscribed");
            } catch {
                nFormerRefused++;
            }
        }
        vm.prank(old);
        try book.freeze(bytes32(r2), keyOf[roots[0]], 1, list, _now() + 100) {
            _bad("a former key froze seats");
        } catch {
            nFormerRefused++;
        }
        uint256 id = _liveAcrossBid(r2 >> 16);
        if (id != 0) {
            vm.prank(old);
            try book.sellAcross(id, 1, old, _now() + 1) {
                _bad("a former key sold across chains");
            } catch {
                nFormerRefused++;
            }
        }
    }

    /// A sale's hold at its last second, or one second past it.
    function edge(uint256 r2) public {
        uint256 ns = sales.length;
        if (ns == 0) return;
        uint256 i = ns;
        for (uint256 j = 0; j < ns; j++) {
            uint256 c = (r2 % ns + j) % ns;
            if (sales[c].holdHow == 0 && sales[c].lockHow == 0 && _now() <= sales[c].until) {
                i = c;
                break;
            }
        }
        if (i == ns) {
            // No sale stands: put one up and take it to its edge.
            sellAcross(r2);
            if (sales.length == ns) {
                bidAcross(r2);
                sellAcross(r2);
            }
            if (sales.length == ns) return;
            i = ns;
        }
        Sale memory s = sales[i];
        RelTry memory t;
        t.f = s.freezeId;
        (t.seller, t.to, t.n, t.deal, t.signers, t.until, t.live) = book.freezeOf(t.f);
        bytes[] memory sigs = _whole(holdList[t.f], t.deal);
        if ((r2 >> 8) % 2 == 0) {
            vm.warp(s.until);
            bool went = _doRelease(t, sigs);
            if (went) nEdgeRelease++;
        } else {
            vm.warp(s.until + 1);
            bool went = _doRelease(t, sigs);
            _check(!went, "release one second past until");
            nEdgeLate++;
            _thaw(s.freezeId, true);
            _unlock(s.lockId, true);
        }
    }

    // ------------------------------------------------------------------
    // the checks after every step
    // ------------------------------------------------------------------

    function owed(address token) public view returns (uint256 sum) {
        uint256 nb = book.bidCount();
        for (uint256 i = 1; i <= nb; i++) {
            (,, address t, uint256 price, uint256 seats,,) = book.bidOf(i);
            if (t == token) sum += price * seats;
        }
        uint256 nl = book.lockCount();
        for (uint256 l = 1; l <= nl; l++) {
            (, address t, uint256 amount,,,,, bool live,) = book.lockOf(l);
            if (live && t == token) sum += amount;
        }
    }

    function accountHolds() public view returns (bool) {
        return _bal(address(tok), address(book)) == owed(address(tok)) + donated[address(tok)]
            && _bal(address(ht), address(book)) == owed(address(ht)) + donated[address(ht)];
    }

    function afterStep() public {
        _check(accountHolds(), "the account");
        _check(co.seatsOf(address(book)) == 0, "the book holds seats");
        for (uint256 i = 0; i < sales.length; i++) {
            Sale storage s = sales[i];
            (,,,,,,, bool llive,) = book.lockOf(s.lockId);
            (,,,,,, bool flive) = book.freezeOf(s.freezeId);
            _check(llive == (s.lockHow == 0), "a sale's lock: standing against the model");
            _check(flive == (s.holdHow == 0), "a sale's hold: standing against the model");
            // paid exactly where the seats moved; returned only where they did not
            _check((s.lockHow == 1) == (s.holdHow == 1), "a sale: paid without the seats or the seats without pay");
            if (llive != flive) _check(_now() > s.until, "a sale's lock and hold apart before until");
        }
        for (uint256 i = 0; i < holds.length; i++) {
            (,,,,,, bool flive) = book.freezeOf(holds[i].freezeId);
            _check(flive == (holds[i].how == 0), "a plain hold: standing against the model");
        }
        for (uint256 i = 0; i < subs.length; i++) {
            (,,,,,,, bool llive,) = book.lockOf(subs[i].lockId);
            _check(llive == (subs[i].how == 0), "a subscription: standing against the model");
        }
        uint256 nk = allKeys.length;
        uint256 nf = book.freezeCount();
        for (uint256 k = 0; k < nk; k++) {
            address a = allKeys[k];
            uint256 sum;
            for (uint256 f = 1; f <= nf; f++) {
                (address seller,, uint256 n,,,, bool live) = book.freezeOf(f);
                if (live && seller == a) sum += n;
            }
            (uint256 mine, uint256 all) = co.heldSeats(a, address(book));
            _check(mine == sum && all == mine, "a key's seats on the book's hold");
            _check(all <= co.seatsOf(a), "more on hold than held");
        }
        for (uint256 i = 0; i < 3; i++) {
            _check(gates[i].entered() == 0, "an entry went through from inside a payment");
        }
    }

    // ------------------------------------------------------------------
    // the drain
    // ------------------------------------------------------------------

    function drain() external {
        uint256 last = _now();
        for (uint256 i = 0; i < sales.length; i++) {
            if (sales[i].until > last) last = sales[i].until;
        }
        for (uint256 i = 0; i < holds.length; i++) {
            if (holds[i].until > last) last = holds[i].until;
        }
        for (uint256 i = 0; i < subs.length; i++) {
            if (subs[i].until > last) last = subs[i].until;
        }
        vm.warp(last + 1);
        uint256 nf = book.freezeCount();
        for (uint256 f = 1; f <= nf; f++) {
            (,,,,,, bool live) = book.freezeOf(f);
            if (live) _thaw(f, true);
        }
        uint256 nl = book.lockCount();
        for (uint256 l = 1; l <= nl; l++) {
            (,,,,,,, bool live,) = book.lockOf(l);
            if (live) _unlock(l, true);
        }
        uint256 nb = book.bidCount();
        uint256 lastBid = _now();
        for (uint256 i = 1; i <= nb; i++) {
            (,,,,, uint256 bu,) = book.bidOf(i);
            if (bu > lastBid) lastBid = bu;
        }
        vm.warp(lastBid + 1);
        for (uint256 i = 1; i <= nb; i++) {
            (address bidder,,,,,,) = book.bidOf(i);
            if (bidder != address(0)) withdraw(i - 1);
        }
        afterStep();
        for (uint256 i = 0; i < sales.length; i++) {
            Sale storage s = sales[i];
            _check(
                (s.lockHow == 1 && s.holdHow == 1) || (s.lockHow == 2 && s.holdHow == 2),
                "drained: a sale neither paid and moved nor returned and thawed"
            );
        }
        for (uint256 i = 0; i < holds.length; i++) {
            _check(holds[i].how != 0, "drained: a plain hold stands");
        }
        for (uint256 i = 0; i < subs.length; i++) {
            _check(subs[i].how != 0, "drained: a subscription stands");
        }
        _check(_bal(address(tok), address(book)) == donated[address(tok)], "drained: tok at the book");
        _check(_bal(address(ht), address(book)) == donated[address(ht)], "drained: ht at the book");
        uint256 nk = allKeys.length;
        for (uint256 k = 0; k < nk; k++) {
            (uint256 mine, uint256 all) = co.heldSeats(allKeys[k], address(book));
            _check(mine == 0 && all == 0, "drained: seats on hold");
        }
    }
}

contract FK4SalePlay is AcrossBase {
    FK4SaleHandler internal h;
    FK3HookedTok internal ht;

    function setUp() public {
        setUpAcross();
        putFamily();
        ht = new FK3HookedTok();
        address[7] memory rs = [A, B, C, X, Y, Z, W];
        h = new FK4SaleHandler(co, book, tok, ht, rs);
        targetContract(address(h));
        bytes4[] memory sel = new bytes4[](1);
        sel[0] = h.act.selector;
        targetSelector(FuzzSelector({addr: address(h), selectors: sel}));
    }

    function invariant_fk4_saleAcross() public view {
        assertEq(h.bad(), 0, h.firstBad());
    }

    function afterInvariant() public {
        uint256 snap = vm.snapshotState();
        h.drain();
        assertEq(h.bad(), 0, h.firstBad());
        vm.revertToState(snap);
    }

    function playChunk(uint256 seed, uint256 from, uint256 to) external {
        require(msg.sender == address(this));
        for (uint256 i = from; i < to; i++) {
            uint256 r = uint256(keccak256(abi.encode("fk4", seed, i)));
            h.act(r, uint256(keccak256(abi.encode(r))));
        }
        assertEq(h.bad(), 0, h.firstBad());
    }

    function _play(uint256 seed, uint256 steps) internal {
        vm.pauseGasMetering();
        for (uint256 c = 0; c < steps; c += 50) {
            this.playChunk(seed, c, c + 50 < steps ? c + 50 : steps);
            if ((c / 50) % 3 == 2) {
                uint256 snap = vm.snapshotState();
                h.drain();
                assertEq(h.bad(), 0, h.firstBad());
                vm.revertToState(snap);
            }
        }
        h.drain();
        assertEq(h.bad(), 0, h.firstBad());
    }

    function _coverage(uint256 least) internal view {
        console2.log("steps", h.nSteps());
        console2.log("bids across chains", h.nBidAcross());
        console2.log("sales across chains", h.nSellAcross());
        console2.log("releases that paid", h.nReleasePaid());
        console2.log("releases refused by a shut gate", h.nReleaseGateRefused());
        console2.log("releases refused for the receipt or the time", h.nReleaseSpoiltRefused());
        console2.log("plain releases", h.nPlainRelease());
        console2.log("releases of a plain hold under a sale's deal", h.nPlainUnderSaleRelease());
        console2.log("sales thawed", h.nThawSale());
        console2.log("sales unlocked", h.nUnlockSale());
        console2.log("collects of a standing sale's lock refused", h.nCollectSaleRefused());
        console2.log("subscriptions", h.nSub());
        console2.log("subscriptions collected", h.nSubCollected());
        console2.log("subscriptions unlocked", h.nSubUnlocked());
        console2.log("rotations", h.nRotate());
        console2.log("former keys refused", h.nFormerRefused());
        console2.log("releases at the last second", h.nEdgeRelease());
        console2.log("releases a second late", h.nEdgeLate());
        console2.log("bids across chains passed over by sell", h.nSellSkips());
        console2.log("withdrawals", h.nWithdraw());
        uint256 knocks;
        for (uint256 i = 0; i < 3; i++) {
            knocks += h.gates(i).knocks();
        }
        console2.log("knocks from inside a payment", knocks);
        assertGe(h.nReleasePaid(), least, "too few paying releases");
        assertGt(h.nEdgeRelease() + h.nEdgeLate(), 0, "no release at the edge");
        assertGt(h.nCollectSaleRefused(), 0, "no collect of a standing sale's lock");
        assertGt(h.nUnlockSale() + h.nThawSale(), 0, "no sale returned");
    }

    function test_fk4_sale_seed1() public {
        _play(1, 600);
        _coverage(10);
    }

    function test_fk4_sale_seed2() public {
        _play(2, 600);
        _coverage(10);
    }

    function test_fk4_sale_seed3() public {
        _play(3, 600);
        _coverage(10);
    }

    function test_fk4_sale_seed4() public {
        _play(4, 600);
        _coverage(10);
    }

    function test_fk4_sale_seed5() public {
        _play(5, 600);
        _coverage(10);
    }

    function test_fk4_sale_seed6() public {
        _play(6, 600);
        _coverage(10);
    }

    function testFuzz_fk4_sale(uint256 seed) public {
        _play(seed, 100);
    }
}
