// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {BookBase, ProposalsRead} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// Random plays over one book: bids with and without signers lapsing at
/// random seconds, sales and sales across chains for a term the seller
/// picks, subscriptions, holds, releases and thaws with good and bad
/// receipts, collections and unlocks, mintings on a receipt, a minting
/// finalized that stands (while it stands `collect` of its own subscription
/// answers `TooEarly`, that subscription's price leaves the book only in
/// its minting, and every other lock's receipt is read as if nothing
/// stood), a table that grows, and tokens sent past every entry. The account is kept at every
/// step: the book's balance is the standing bids' escrow, the live locks,
/// and what was sent past every entry. A sale across chains ends one of
/// two ways: its release pays its lock and moves its seats in one call, or
/// past its `until` its hold thaws and its price goes back into its bid
/// (or to the payer once the bid's time is over); `collect` never pays
/// such a lock and moves nothing. At the end everything is drained and the
/// book holds what was sent to it past its entries and nothing else.
contract AcrossHandler is Test, ProposalsRead {
    uint256 internal constant ORDER = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;

    Chelek public co;
    ChelekBook public book;
    MockERC20 public tok;
    address[] public actors;
    address[3] public signer;
    uint256[3] internal pk;

    uint256 public donated;
    uint256 public paidIn;
    uint256 public paidOut;
    uint256 public nSellAcross;
    uint256 public nRelease;
    uint256 public nReleasePaid; // releases that paid their sale's lock in the same call
    mapping(uint256 => uint256) public tiedLock; // a hold `sellAcross` made -> the lock its release pays
    mapping(uint256 => uint256) public holdOfLock; // the lock of a sale across chains -> its hold
    uint256[] public saleLocks;
    mapping(uint256 => uint8) public lockEnd; // a sale's lock: 0 standing, 1 paid by its release, 2 returned
    mapping(uint256 => uint8) public holdEnd; // a sale's hold: 0 standing, 1 released, 2 thawed
    uint256 public nSaleCollectRefused;
    uint256 public nThaw;
    uint256 public nCollect;
    uint256 public nUnlock;
    uint256 public nRestored;
    uint256 public nMintPaid;
    uint256 public nMint;
    uint256 public nBadReceipt;
    uint256 public nNotes;
    uint256 public standPid1; // id + 1 of the minting `stand` finalized, until it fires or lapses
    uint256 public standLock; // the subscription that minting names
    uint256 public nStood; // mintings finalized by `stand`
    uint256 public nCollectWaited; // collects on a whole receipt in time, refused while the lock's own minting stands
    uint256 public nCollectPastStanding; // collects paid while the finalized minting of another deal stands
    uint256 public nStandMinted; // finalized mintings fired, paying their subscription with their seat

    constructor(Chelek co_, ChelekBook book_, MockERC20 tok_, address[] memory actors_) {
        co = co_;
        book = book_;
        tok = tok_;
        actors = actors_;
        for (uint256 i = 0; i < 3; i++) {
            (signer[i], pk[i]) = makeAddrAndKey(string(abi.encodePacked("stateful signer ", vm.toString(i))));
        }
    }

    function actorCount() external view returns (uint256) {
        return actors.length;
    }

    function _a(uint256 i) internal view returns (address) {
        return actors[i % actors.length];
    }

    function _held() internal view returns (uint256) {
        return tok.balanceOf(address(book));
    }

    function _now() internal view returns (uint256) {
        return vm.getBlockTimestamp();
    }

    function _holder(uint256 i) internal view returns (address) {
        address[] memory hs = co.holders();
        return hs[i % hs.length];
    }

    // ---- signers and receipts ----

    function _list(uint256 seed) internal view returns (address[] memory r) {
        uint256 k = seed % 4;
        if (k == 0) {
            r = new address[](1);
            r[0] = signer[0];
        } else if (k == 1) {
            r = new address[](1);
            r[0] = signer[1];
        } else if (k == 2) {
            r = new address[](2);
            r[0] = signer[0];
            r[1] = signer[2];
        } else {
            r = new address[](3);
            r[0] = signer[2];
            r[1] = signer[1];
            r[2] = signer[0];
        }
    }

    function _keyOf(address s) internal view returns (uint256) {
        for (uint256 i = 0; i < 3; i++) {
            if (signer[i] == s) return pk[i];
        }
        revert("no key");
    }

    function _digest(bytes32 deal) internal pure returns (bytes32) {
        bytes32 dom = keccak256(
            abi.encode(keccak256("EIP712Domain(string name,string version)"), keccak256("chelek.book"), keccak256("1"))
        );
        return keccak256(abi.encodePacked(hex"1901", dom, keccak256(abi.encode(keccak256("Receipt(bytes32 deal)"), deal))));
    }

    function receipt(address[] memory signers, bytes32 deal) public view returns (bytes[] memory s) {
        s = new bytes[](signers.length);
        for (uint256 i = 0; i < signers.length; i++) {
            (uint8 v, bytes32 r, bytes32 ss) = vm.sign(_keyOf(signers[i]), _digest(deal));
            if (uint256(ss) > ORDER / 2) {
                ss = bytes32(ORDER - uint256(ss));
                v = v == 27 ? 28 : 27;
            }
            s[i] = abi.encodePacked(r, ss, v);
        }
    }

    // ---- standing bids, plain and across chains ----

    function bid(uint256 who, uint256 price, uint256 seats) external {
        address w = _a(who);
        price = bound(price, 1, 1000);
        seats = bound(seats, 1, 6);
        uint256 before = _held();
        vm.prank(w);
        try book.bid(address(tok), price, seats, w, vm.getBlockTimestamp() + 1 + (who >> 8) % 3000, postedOf(book)) {
            assertEq(_held(), before + price * seats);
            paidIn += price * seats;
        } catch {}
    }

    function bidAcross(uint256 who, uint256 price, uint256 seats, uint256 sig, uint256 hold) external {
        address w = _a(who);
        price = bound(price, 1, 1000);
        seats = bound(seats, 1, 6);
        hold = bound(hold, 1, 3000);
        uint256 before = _held();
        vm.prank(w);
        try book.bidAcross(address(tok), price, seats, w, _list(sig), vm.getBlockTimestamp() + hold) {
            assertEq(_held(), before + price * seats);
            paidIn += price * seats;
        } catch {}
    }

    function sell(uint256 who, uint256 n, uint256 seed) external {
        address seller = _holder(who);
        uint256 nb = book.bidCount();
        if (nb == 0) return;
        n = bound(n, 1, 4);
        uint256[] memory ids = new uint256[](4);
        for (uint256 i = 0; i < 4; i++) {
            ids[i] = 1 + (uint256(keccak256(abi.encode(seed, i))) % nb);
        }
        vm.prank(seller);
        co.approveSeats(address(book), n);
        uint256 before = _held();
        address to = address(uint160(0xC0000 + who % 3));
        vm.prank(seller);
        try book.sell(address(tok), n, 0, new address[](0), ids, to) returns (uint256, uint256 proceeds) {
            assertEq(_held(), before - proceeds);
            paidOut += proceeds;
        } catch {}
        vm.prank(seller);
        co.approveSeats(address(book), 0);
    }

    function sellAcross(uint256 who, uint256 n, uint256 seed) external {
        address seller = _holder(who);
        uint256 nb = book.bidCount();
        if (nb == 0) return;
        uint256 id = 1 + (seed % nb);
        n = bound(n, 1, 4);
        vm.prank(seller);
        co.approveSeats(address(book), n);
        uint256 before = _held();
        (, address payer,, uint256 price,, uint256 bidUntil,) = book.bidOf(id);
        // the seller's term: any second from the next to the bid's own last
        // (now and then the bid's own last second; most often within the first half of what is left)
        uint256 until = bidUntil;
        if (bidUntil > _now() + 1 && (seed >> 60) % 4 != 0) until = _now() + 1 + (seed >> 64) % ((bidUntil - _now()) / 2);
        vm.prank(seller);
        try book.sellAcross(id, n, address(uint160(0xD0000 + who % 3)), until) returns (bytes32 deal, uint256 f, uint256 lk) {
            assertEq(_held(), before, "a sale across chains moves no money");
            (address p,, uint256 amount,, bytes32 d2,,,,) = book.lockOf(lk);
            assertEq(p, payer);
            assertEq(amount, price * n);
            assertEq(d2, deal);
            (address s,, uint256 seats,,,,) = book.freezeOf(f);
            assertEq(s, seller);
            assertEq(seats, n);
            tiedLock[f] = lk;
            holdOfLock[lk] = f;
            saleLocks.push(lk);
            nSellAcross++;
        } catch {}
        vm.prank(seller);
        co.approveSeats(address(book), 0);
    }

    function withdraw(uint256 seed) external {
        uint256 nb = book.bidCount();
        if (nb == 0) return;
        uint256 id = 1 + (seed % nb);
        (,,, uint256 price, uint256 seats,,) = book.bidOf(id);
        uint256 before = _held();
        try book.withdraw(id) {
            assertEq(_held(), before - price * seats);
            paidOut += price * seats;
        } catch {}
    }

    // ---- subscriptions, holds, locks ----

    function subscribe(uint256 who, uint256 amount, uint256 sig, uint256 span) external {
        address w = _a(who);
        amount = bound(amount, 1, 5000);
        span = bound(span, 1, 4000);
        uint256 before = _held();
        vm.prank(w);
        try book.subscribeAcross(address(tok), amount, 1, w, _list(sig), _now() + span) {
            assertEq(_held(), before + amount);
            paidIn += amount;
        } catch {}
    }

    function freeze(uint256 who, uint256 to, uint256 n, uint256 sig, uint256 span, uint256 dealSeed) external {
        address seller = _holder(who);
        address dest = _a(to);
        n = bound(n, 1, 3);
        span = bound(span, 1, 4000);
        bytes32 deal = keccak256(abi.encode("hold", dealSeed % 5));
        vm.prank(seller);
        co.approveSeats(address(book), n);
        vm.prank(seller);
        try book.freeze(deal, dest, n, _list(sig), _now() + span) {} catch {}
        vm.prank(seller);
        co.approveSeats(address(book), 0);
    }

    function release(uint256 seed, bool good) external {
        uint256 nf = book.freezeCount();
        if (nf == 0) return;
        uint256 f = 1 + (seed % nf);
        (address s, address to, uint256 seats, bytes32 deal, address[] memory signers,,) = book.freezeOf(f);
        uint256 sb = co.seatsOf(s);
        uint256 tb = co.seatsOf(to);
        bytes[] memory rc = receipt(signers.length == 0 ? _list(0) : signers, good ? deal : ~deal);
        // a hold `sellAcross` made pays its lock in the release, where the lock still stands
        uint256 lk = tiedLock[f];
        uint256 amount;
        address payee;
        bool lockLive;
        if (lk != 0) (,, amount, payee,,,, lockLive,) = book.lockOf(lk);
        uint256 before = _held();
        uint256 pb = tok.balanceOf(payee);
        try book.release(f, rc) {
            assertTrue(good);
            if (to == s) {
                assertEq(co.seatsOf(s), sb, "a hold for the seller itself releases in place");
            } else {
                assertEq(co.seatsOf(s), sb - seats, "the seller gives the held seats");
                assertEq(co.seatsOf(to), tb + seats, "to `to`");
            }
            if (lk != 0) {
                assertTrue(lockLive, "a sale's hold releases only while its lock stands");
                assertEq(_held(), before - amount, "the release pays its sale's lock");
                assertEq(tok.balanceOf(payee), pb + amount, "to the lock's payee");
                (,,,,,,, bool still,) = book.lockOf(lk);
                assertFalse(still, "the lock it paid is ended");
                paidOut += amount;
                nReleasePaid++;
                lockEnd[lk] = 1;
                holdEnd[f] = 1;
            } else {
                assertEq(_held(), before, "a release with no standing lock pays nothing");
            }
            nRelease++;
        } catch {
            if (!good) nBadReceipt++;
            assertEq(co.seatsOf(s), sb);
            assertEq(_held(), before);
        }
    }

    function thaw(uint256 seed) external {
        uint256 nf = book.freezeCount();
        if (nf == 0) return;
        uint256 f = 1 + (seed % nf);
        (address s,,,,,,) = book.freezeOf(f);
        uint256 sb = co.seatsOf(s);
        try book.thaw(f) {
            assertEq(co.seatsOf(s), sb);
            if (tiedLock[f] != 0) holdEnd[f] = 2;
            nThaw++;
        } catch {}
    }

    function collect(uint256 seed, bool good) external {
        uint256 nl = book.lockCount();
        if (nl == 0) return;
        uint256 lk = 1 + (seed % nl);
        if (holdOfLock[lk] != 0) {
            _collectSale(lk, good);
            return;
        }
        (,, uint256 amount, address payee, bytes32 deal, address[] memory signers, uint256 until, bool live,) =
            book.lockOf(lk);
        uint256 before = _held();
        uint256 pb = tok.balanceOf(payee);
        bytes[] memory rc = receipt(signers.length == 0 ? _list(0) : signers, good ? deal : ~deal);
        bool waits = _waits(lk);
        bool stands = co.standing() != 0;
        bool inTime = live && _now() <= until;
        bool want = good && inTime && signers.length != 0 && !waits;
        try book.collect(lk, rc) {
            assertTrue(want, "collect paid against the model");
            assertFalse(waits, "collect paid while its own minting stands");
            assertEq(_held(), before - amount);
            assertEq(tok.balanceOf(payee), pb + amount);
            assertTrue(signers.length != 0, "a lock with no signers collected");
            paidOut += amount;
            nCollect++;
            if (stands) nCollectPastStanding++;
        } catch (bytes memory err) {
            assertFalse(want, "collect refused against the model");
            if (inTime && waits) {
                assertEq(bytes4(err), ChelekBook.TooEarly.selector, "its own minting stands");
                if (good) nCollectWaited++;
            } else if (!good) {
                nBadReceipt++;
            }
            assertEq(_held(), before);
        }
    }

    /// Whether `collect` of lock `lk` meets its own standing minting. The
    /// only issues this play finalizes are `stand`'s, each a minting whose
    /// note names its own subscription; any other finalized issue would
    /// name another deal and hold nothing back.
    function _waits(uint256 lk) internal view returns (bool) {
        uint256 s = co.standing();
        if (s == 0) return false;
        assertEq(s, standPid1, "the only finalized issue is stand's minting");
        return lk == standLock;
    }

    /// `collect` on the lock of a sale across chains, with its hold's
    /// receipt (whole or spoilt): refused, and nothing moves.
    function _collectSale(uint256 lk, bool good) internal {
        uint256 f = holdOfLock[lk];
        (,, uint256 amount, address payee, bytes32 deal, address[] memory none, uint256 until, bool live,) =
            book.lockOf(lk);
        assertEq(none.length, 0, "a sale's lock names no signers");
        (,,,, address[] memory signers,, bool holdLive) = book.freezeOf(f);
        bytes[] memory rc = receipt(signers, good ? deal : ~deal);
        uint256 before = _held();
        uint256 pb = tok.balanceOf(payee);
        bytes4 want = !live ? ChelekBook.NotLive.selector
            : _now() > until
                ? ChelekBook.TooLate.selector
                : (_waits(lk) ? ChelekBook.TooEarly.selector : ChelekBook.BadReceipt.selector);
        try book.collect(lk, rc) {
            assertTrue(false, "collect paid a sale's lock");
        } catch (bytes memory err) {
            assertEq(bytes4(err), want, "the refusal");
            assertEq(_held(), before, "collect moved no money");
            assertEq(tok.balanceOf(payee), pb);
            (,,,,,,, bool still,) = book.lockOf(lk);
            assertEq(still, live);
            (,,,,,, bool holdStill) = book.freezeOf(f);
            assertEq(holdStill, holdLive);
            assertTrue(amount > 0);
            nSaleCollectRefused++;
        }
    }

    function saleLockCount() external view returns (uint256) {
        return saleLocks.length;
    }

    function unlock(uint256 seed) external {
        uint256 nl = book.lockCount();
        if (nl == 0) return;
        uint256 lk = 1 + (seed % nl);
        // most often a lock that stands past its last second, where there is one: first a sale's
        // whose bid still stands, then any
        if (seed % 4 != 0) {
            uint256 any;
            for (uint256 i = 0; i < nl; i++) {
                uint256 c = 1 + (seed % nl + i) % nl;
                (,,,,,, uint256 u, bool live,) = book.lockOf(c);
                if (!live || _now() <= u) continue;
                if (any == 0) any = c;
                (,, uint256 b_,) = book.termsOf(c);
                if (b_ != 0 && _now() <= _bidUntil(b_)) {
                    any = c;
                    break;
                }
            }
            if (any != 0) lk = any;
        }
        (,, uint256 amount,,,,,,) = book.lockOf(lk);
        (uint256 seats,, uint256 bidId,) = book.termsOf(lk);
        (,,,, uint256 left0, uint256 bidUntil,) = book.bidOf(bidId);
        uint256 before = _held();
        try book.unlock(lk) {
            if (bidId != 0 && _now() <= bidUntil) {
                assertEq(_held(), before, "a sale's price back into its bid moves no money");
                (,,,, uint256 left1,,) = book.bidOf(bidId);
                assertEq(left1, left0 + seats, "the bid stands again for those seats");
                nRestored++;
            } else {
                assertEq(_held(), before - amount);
                paidOut += amount;
            }
            nUnlock++;
            if (holdOfLock[lk] != 0) lockEnd[lk] = 2;
        } catch {}
    }

    function warp(uint16 secs) external {
        vm.warp(_now() + 1 + secs);
    }

    // ---- the table moves ----

    /// A minting on a receipt: every holder affirms a proposal the book alone fires.
    function mintNote(uint256 who, uint256 sig, bool good) external {
        address holder = _a(who);
        bytes32 deal = keccak256(abi.encode("note", nNotes++));
        address[] memory signers = _list(sig);
        // now and then the minting of a live subscription of this book, which it pays in the same call
        uint256 sub;
        uint256 amount;
        uint256 nl = book.lockCount();
        if (nl != 0 && sig % 2 == 0) {
            uint256 k = 1 + (who >> 16) % nl;
            (,, uint256 a_,, bytes32 d_, address[] memory s_,, bool live_,) = book.lockOf(k);
            (,, uint256 bidId_,) = book.termsOf(k);
            if (live_ && bidId_ == 0 && s_.length != 0 && _now() + 1000 <= _lockUntil(k)) {
                (sub, amount, deal, signers) = (k, a_, d_, s_);
            }
        }
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(holder, address(book), 1, 0);
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.note, (deal, signers, _now() + 1000)));
        address[] memory hs = co.holders();
        vm.prank(hs[0]);
        uint256 pid = co.propose(0, calls, address(tok), 0, issue, deal);
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            co.affirm(pid);
        }
        uint256 count = co.seatCount();
        uint256 before = _held();
        try book.mint(pid, receipt(signers, good ? deal : ~deal)) {
            assertTrue(good);
            assertEq(co.seatCount(), count + 1);
            nMint++;
            if (sub != 0) {
                assertEq(_held(), before - amount, "the minting paid its subscription");
                paidOut += amount;
                nMintPaid++;
            } else {
                assertEq(_held(), before);
            }
        } catch {
            assertEq(co.seatCount(), count);
            assertEq(_held(), before);
        }
    }

    function _bidUntil(uint256 id) internal view returns (uint256 u) {
        (,,,,, u,) = book.bidOf(id);
    }

    function _lockUntil(uint256 k) internal view returns (uint256 u) {
        (,,,,,, u,,) = book.lockOf(k);
    }

    /// A subscription with signers and its minting, passed by every holder
    /// and finalized: while it stands its price leaves the book only in its
    /// minting, a `collect` on its whole receipt answers `TooEarly`, and a
    /// `collect` of another live subscription on its whole receipt pays.
    function stand(uint256 who, uint256 sig) external {
        if (co.standing() != 0) return;
        address w = _a(who);
        address[] memory signers = _list(sig);
        uint256 amount = 1 + who % 5000;
        uint256 until = _now() + 30_000;
        vm.prank(w);
        try book.subscribeAcross(address(tok), amount, 1, w, signers, until) returns (bytes32 deal, uint256 lk) {
            paidIn += amount;
            Chelek.Issue[] memory issue = new Chelek.Issue[](1);
            issue[0] = Chelek.Issue(w, address(book), 1, 0);
            Chelek.Call[] memory calls = new Chelek.Call[](1);
            calls[0] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.note, (deal, signers, until)));
            address[] memory hs = co.holders();
            vm.prank(hs[0]);
            uint256 pid = co.propose(0, calls, address(tok), 0, issue, deal);
            for (uint256 i = 0; i < hs.length; i++) {
                vm.prank(hs[i]);
                co.affirm(pid);
            }
            (,,, uint256 deadline,,,,,,,) = co.proposalOf(pid);
            vm.warp(deadline);
            co.finalize(pid);
            assertEq(co.standing(), pid + 1);
            (standPid1, standLock) = (pid + 1, lk);
            nStood++;
            uint256 before = _held();
            try book.collect(lk, receipt(signers, deal)) {
                assertTrue(false, "collect paid while its own minting stands");
            } catch (bytes memory e) {
                assertEq(bytes4(e), ChelekBook.TooEarly.selector);
                assertEq(_held(), before);
                nCollectWaited++;
            }
            if (who % 2 == 0) _collectAnother(lk);
        } catch {}
    }

    /// The first other subscription with signers that is live and in time
    /// is collected on its whole receipt while `stand`'s minting stands: it pays.
    function _collectAnother(uint256 lk) internal {
        uint256 nl = book.lockCount();
        for (uint256 k = 1; k <= nl; k++) {
            if (k == lk || holdOfLock[k] != 0) continue;
            (,, uint256 amount, address payee, bytes32 deal, address[] memory signers, uint256 until, bool live,) =
                book.lockOf(k);
            if (!live || signers.length == 0 || _now() > until) continue;
            uint256 before = _held();
            uint256 pb = tok.balanceOf(payee);
            book.collect(k, receipt(signers, deal));
            assertEq(_held(), before - amount, "another deal's minting stands: the receipt pays");
            assertEq(tok.balanceOf(payee), pb + amount);
            paidOut += amount;
            nCollect++;
            nCollectPastStanding++;
            return;
        }
    }

    /// The minting `stand` finalized fires on its receipt, whole or spoilt:
    /// whole and in time, its subscription is paid with its seat.
    function fireStand(bool good) external {
        if (standPid1 == 0) return;
        uint256 pid = standPid1 - 1;
        (,, uint256 amount,, bytes32 deal, address[] memory signers,, bool live,) = book.lockOf(standLock);
        uint256 before = _held();
        uint256 count = co.seatCount();
        try book.mint(pid, receipt(signers, good ? deal : ~deal)) {
            assertTrue(good && live);
            assertEq(_held(), before - amount, "the price with the seat");
            assertEq(co.seatCount(), count + 1);
            paidOut += amount;
            nMint++;
            nStandMinted++;
            standPid1 = 0;
        } catch {
            assertEq(_held(), before);
            assertEq(co.seatCount(), count);
            if (co.standing() == 0) standPid1 = 0;
        }
    }

    function grow(uint256 who) external {
        if (co.standing() != 0) return; // every act waits out its window under a standing issue
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(_a(who), _a(who), 1, 0);
        address[] memory hs = co.holders();
        vm.prank(hs[0]);
        uint256 pid = co.propose(0, new Chelek.Call[](0), address(tok), 0, issue, 0);
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            co.affirm(pid);
        }
        co.executeProposal(pid);
    }

    function donate(uint64 amount) external {
        tok.mint(address(book), amount);
        donated += amount;
    }

    // ---- the end: everything drained ----

    function drain() external {
        vm.warp(_now() + 100 days);
        uint256 nl = book.lockCount();
        for (uint256 k = 1; k <= nl; k++) {
            (,,,,,,, bool live,) = book.lockOf(k);
            if (live) this.unlock(k - 1);
        }
        uint256 nf = book.freezeCount();
        for (uint256 f = 1; f <= nf; f++) {
            (,,,,,, bool live) = book.freezeOf(f);
            if (live) this.thaw(f - 1);
        }
        uint256 nb = book.bidCount();
        for (uint256 i = 1; i <= nb; i++) {
            (address bidder,,,,,,) = book.bidOf(i);
            if (bidder != address(0)) this.withdraw(i - 1);
        }
    }
}

contract BookStatefulAcross is BookBase {
    AcrossHandler internal h;
    address[] internal actors;

    function setUp() public {
        setUpBook();
        actors.push(A);
        actors.push(B);
        actors.push(C);
        actors.push(X);
        actors.push(Y);
        actors.push(Z);
        actors.push(W);
        actors.push(address(0x1005));
        actors.push(address(0x1006));
        for (uint256 i = 0; i < actors.length; i++) {
            admit(co, actors[i]);
            if (tok.balanceOf(actors[i]) == 0) give(tok, actors[i], address(book), 1e30);
        }
        h = new AcrossHandler(co, book, tok, actors);
        targetContract(address(h));
        bytes4[] memory sel = new bytes4[](18);
        sel[0] = h.bid.selector;
        sel[1] = h.bidAcross.selector;
        sel[2] = h.sell.selector;
        sel[3] = h.sellAcross.selector;
        sel[4] = h.withdraw.selector;
        sel[5] = h.subscribe.selector;
        sel[6] = h.freeze.selector;
        sel[7] = h.release.selector;
        sel[8] = h.thaw.selector;
        sel[9] = h.collect.selector;
        sel[10] = h.unlock.selector;
        sel[11] = h.warp.selector;
        sel[12] = h.mintNote.selector;
        sel[13] = h.grow.selector;
        sel[14] = h.donate.selector;
        sel[15] = h.bidAcross.selector;
        sel[16] = h.stand.selector;
        sel[17] = h.fireStand.selector;
        targetSelector(FuzzSelector({addr: address(h), selectors: sel}));
    }

    /// The account: the standing bids' escrow, the live locks, and what was
    /// sent past every entry; and the same by the handler's own count.
    function invariant_account() public view {
        assertEq(tok.balanceOf(address(book)), owed() + h.donated(), "the account");
        assertEq(tok.balanceOf(address(book)), h.paidIn() + h.donated() - h.paidOut(), "in less out");
    }

    /// The book holds no seat, and every seat on its hold is a live hold of its own.
    function invariant_holds() public view {
        assertEq(co.seatsOf(address(book)), 0);
        uint256 nf = book.freezeCount();
        for (uint256 i = 0; i < actors.length; i++) {
            uint256 sum;
            for (uint256 f = 1; f <= nf; f++) {
                (address s,, uint256 seats,,,, bool live) = book.freezeOf(f);
                if (live && s == actors[i]) sum += seats;
            }
            (uint256 mine, uint256 all) = co.heldSeats(actors[i], address(book));
            assertEq(mine, sum, "held by the book");
            assertEq(all, sum, "held in all: the book is the only operator here");
            assertLe(all, co.seatsOf(actors[i]));
        }
    }

    /// Every sale across chains: its lock is paid exactly when its hold is
    /// released (money and seats move together or not at all), it is
    /// returned only where its hold did not release, and the book's own
    /// views agree with the handler's record of each end.
    function invariant_salesWholeOrNothing() public view {
        uint256 n = h.saleLockCount();
        for (uint256 i = 0; i < n; i++) {
            uint256 lk = h.saleLocks(i);
            uint256 f = h.holdOfLock(lk);
            uint8 le = h.lockEnd(lk);
            uint8 he = h.holdEnd(f);
            assertEq(le == 1, he == 1, "paid exactly when released");
            if (le == 2) assertTrue(he != 1, "returned only where the seats stayed");
            (,,,,,,, bool live,) = book.lockOf(lk);
            assertEq(live, le == 0);
            (,,,,,, bool holdLive) = book.freezeOf(f);
            assertEq(holdLive, he == 0);
        }
    }

    function invariant_seats() public view {
        address[] memory hs = co.holders();
        uint256 sum;
        for (uint256 i = 0; i < hs.length; i++) {
            sum += co.seatsOf(hs[i]);
        }
        assertEq(sum, co.seatCount());
    }

    function _check() internal view {
        invariant_account();
        invariant_holds();
        invariant_salesWholeOrNothing();
        invariant_seats();
    }

    function _play(uint256 seed, uint256 steps) internal {
        for (uint256 i = 0; i < steps; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, i)));
            uint256 r2 = uint256(keccak256(abi.encode(r)));
            uint256 a = r % 40;
            if (a < 4) h.bid(r2, r2 >> 8, r2 >> 16);
            else if (a < 9) h.bidAcross(r2, r2 >> 8, r2 >> 16, r2 >> 24, r2 >> 32);
            else if (a < 12) h.sell(r2, r2 >> 8, r2 >> 16);
            else if (a < 16) h.sellAcross(r2, r2 >> 8, r2 >> 16);
            else if (a < 18) h.withdraw(r2);
            else if (a < 21) h.subscribe(r2, r2 >> 8, r2 >> 16, r2 >> 24);
            else if (a < 23) h.freeze(r2, r2 >> 8, r2 >> 16, r2 >> 24, r2 >> 32, r2 >> 40);
            else if (a < 26) h.release(r2, (r2 >> 8) % 5 != 0);
            else if (a < 27) h.thaw(r2);
            else if (a < 29) h.collect(r2, (r2 >> 8) % 5 != 0);
            else if (a < 31) h.unlock(r2);
            else if (a < 35) h.warp(uint16(r2 % 700));
            else if (a < 38) {
                if (r2 % 3 == 0) h.mintNote(r2 >> 8, r2 >> 16, (r2 >> 24) % 4 != 0);
                else if (r2 % 7 == 0) h.grow(r2 >> 8);
                else if (r2 % 11 == 0) h.stand(r2 >> 8, r2 >> 16);
                else if (r2 % 5 == 1) h.fireStand((r2 >> 8) % 4 != 0);
            } else h.donate(uint64(r2 % 1e6));
            if (i % 50 == 49) _check();
        }
        _check();
    }

    function _drained() internal {
        h.drain();
        _check();
        assertEq(tok.balanceOf(address(book)), h.donated(), "drained: what was sent past the entries alone");
        uint256 nl = book.lockCount();
        for (uint256 k = 1; k <= nl; k++) {
            (,,,,,,, bool live,) = book.lockOf(k);
            assertFalse(live);
        }
        for (uint256 i = 0; i < actors.length; i++) {
            (, uint256 all) = co.heldSeats(actors[i], address(book));
            assertEq(all, 0);
        }
        // each sale across chains ended whole one way or the other
        uint256 n = h.saleLockCount();
        for (uint256 i = 0; i < n; i++) {
            uint256 lk = h.saleLocks(i);
            uint8 le = h.lockEnd(lk);
            uint8 he = h.holdEnd(h.holdOfLock(lk));
            assertTrue((le == 1 && he == 1) || (le == 2 && he == 2), "paid and moved, or returned and thawed");
        }
    }

    function _coverage() internal {
        emit log_named_uint("sale prices back into their bids", h.nRestored());
        emit log_named_uint("releases that paid their sale's lock", h.nReleasePaid());
        emit log_named_uint("collects of a sale's lock, refused", h.nSaleCollectRefused());
        assertGt(h.nSellAcross(), 0, "no sale across chains");
        assertGt(h.nRelease(), 0, "no release");
        assertGt(h.nThaw(), 0, "no thaw");
        assertGt(h.nCollect(), 0, "no collect");
        assertGt(h.nUnlock(), 0, "no unlock");
        assertGt(h.nRestored(), 0, "no sale's price back into its bid");
        assertGt(h.nMint(), 0, "no minting on a receipt");
        emit log_named_uint("mintings that paid their subscription", h.nMintPaid());
        assertGt(h.nBadReceipt(), 0, "no bad receipt tried");
        emit log_named_uint("finalized mintings fired with their price", h.nStandMinted());
        assertGt(h.nStood(), 0, "no finalized minting standing");
        assertGt(h.nCollectWaited(), 0, "no collect refused under its own standing minting");
        assertGt(h.nCollectPastStanding(), 0, "no collect paid under another deal's standing minting");
    }

    function test_acrossPlay_seed1() public {
        _play(1, 1500);
        _drained();
        _coverage();
    }

    function test_acrossPlay_seed2() public {
        _play(2, 1500);
        _drained();
        _coverage();
    }

    function test_acrossPlay_seed3() public {
        _play(3, 1500);
        _drained();
        _coverage();
    }

    function testFuzz_acrossPlay(uint256 seed) public {
        _play(seed, 100);
        _drained();
    }
}
