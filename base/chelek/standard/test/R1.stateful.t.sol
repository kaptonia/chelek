// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// Orders of both forms against a company that posts, affirms, objects to,
/// finalizes, executes and lets expire proposals of three kinds: mintings,
/// gifts and bare calls. The ghost keeps every bid and lock and predicts each
/// call. After every call: the book holds exactly what it owes; an order
/// with no signers filled or minted only while the company had posted no
/// more proposals than it names, its minting the last posted; while a
/// subscription's own minting stood finalized, its price reached the wallet
/// only in the call that fired that minting; and a finalized issue that
/// names another deal, or none, held no receipt back.
contract R1Handler is Test {
    uint256 internal constant ORDER = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
    uint256 internal constant CAP = 30;
    uint8 internal constant MINT = 0;
    uint8 internal constant GIFT = 1;
    uint8 internal constant BARE = 2;

    Chelek internal co;
    ChelekBook internal book;
    MockERC20 internal tok;
    address internal wallet;
    address[4] internal buyer;
    uint256[4] internal signerKey;
    address[4] internal signer;
    address[3] internal founders;

    struct GBid {
        bool exists;
        uint8 b;
        uint256 price;
        uint256 seats;
        uint256 until;
        uint256 posted;
    }

    struct GLock {
        bool named;
        uint8 b;
        uint256 amount;
        uint256 seats;
        uint256 until;
        uint256 posted;
        bytes32 deal;
        bool live;
        bool paid;
    }

    struct GProp {
        uint256 pid;
        uint8 kind;
        uint256 lockId;
    }

    mapping(uint256 => GBid) public gb;
    mapping(uint256 => GLock) public gl;
    GProp[] internal props;
    mapping(uint256 => uint256) internal propIx1; // a proposal id -> its index in `props` and one
    uint256 public nBids;
    uint256 public nLocks;
    uint256 public owed;

    uint256 public violations;
    string public lastViolation;

    uint256 public cPlainFill;
    uint256 public cPlainMint;
    uint256 public cNamedMintPaid;
    uint256 public cCollect;
    uint256 public cCollectHeld;
    uint256 public cCollectPast;
    uint256 public cEarlyWithdraw;
    uint256 public cEarlyUnlock;
    uint256 public cMintNotLast;
    uint256 public cMintPastPosted;
    uint256 public cFinalized;
    uint256 public cExpired;
    uint256 public cLateReturn;

    constructor(Chelek co_, ChelekBook book_, MockERC20 tok_, address[4] memory buyers_) {
        co = co_;
        book = book_;
        tok = tok_;
        wallet = co.wallet();
        buyer = buyers_;
        founders = [address(0xA11CE), address(0xB0B), address(0xCA11)];
        for (uint256 i = 0; i < 4; i++) {
            (signer[i], signerKey[i]) = makeAddrAndKey(string(abi.encodePacked("R1 signer ", vm.toString(i))));
        }
    }

    function _now() internal view returns (uint256) {
        return vm.getBlockTimestamp();
    }

    function _flag(string memory why) internal {
        violations++;
        lastViolation = why;
    }

    function _slack(uint256 seed) internal pure returns (uint256) {
        return (seed >> 100) % 4 == 3 ? 1 + (seed >> 102) % 2 : 0;
    }

    function _one(address a) internal pure returns (address[] memory r) {
        r = new address[](1);
        r[0] = a;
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

    /// The book's records and balance against the ghost's.
    function _compare(string memory what) internal {
        if (tok.balanceOf(address(book)) != owed) _flag(string(abi.encodePacked(what, ": the book's balance")));
        for (uint256 i = 1; i <= nBids; i++) {
            (address bidder,,,, uint256 seats,,) = book.bidOf(i);
            if ((bidder != address(0)) != gb[i].exists || (gb[i].exists && seats != gb[i].seats)) {
                _flag(string(abi.encodePacked(what, ": bid ", vm.toString(i))));
            }
        }
        for (uint256 i = 1; i <= nLocks; i++) {
            (,,,,,,, bool live, bool paid) = book.lockOf(i);
            if (live != gl[i].live || paid != gl[i].paid) _flag(string(abi.encodePacked(what, ": lock ", vm.toString(i))));
        }
        if (co.seatsOf(address(book)) != 0) _flag("seats in the book's name");
    }

    // ------------------------------------------------------------------
    // orders
    // ------------------------------------------------------------------

    function bid(uint256 who, uint256 price, uint256 seats, uint256 life) public {
        if (nBids >= CAP) return;
        uint8 i = uint8(who % 4);
        address k = buyer[i];
        uint256 posted = co.proposalCount() + _slack(who);
        price = bound(price, 1, 50) * 1e15;
        seats = bound(seats, 1, 4);
        uint256 until = _now() + bound(life, 30 minutes, 2 days);
        vm.prank(k);
        (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.bid, (address(tok), price, seats, k, until, posted)));
        if (!ok) _flag("bid refused");
        if (ok) {
            gb[++nBids] = GBid(true, i, price, seats, until, posted);
            owed += price * seats;
        }
        _compare("bid");
    }

    function subscribe(uint256 who, uint256 price, uint256 seats, uint256 life, bool named) public {
        if (nLocks >= CAP) return;
        uint8 i = uint8(who % 4);
        address k = buyer[i];
        uint256 posted = named ? 0 : co.proposalCount() + 1 + _slack(who);
        price = bound(price, 1, 50) * 1e15;
        seats = bound(seats, 1, 3);
        uint256 until = _now() + bound(life, 30 minutes, 2 days);
        vm.prank(k);
        (bool ok,) = named
            ? address(book).call(abi.encodeCall(ChelekBook.subscribeAcross, (address(tok), price, seats, k, _one(signer[i]), until)))
            : address(book).call(abi.encodeCall(ChelekBook.subscribe, (address(tok), price, seats, k, until, posted)));
        if (!ok) _flag("subscribe refused");
        if (ok) {
            uint256 id = ++nLocks;
            bytes32 deal = keccak256(abi.encode(block.chainid, address(book), id));
            gl[id] = GLock(named, i, price * seats, seats, until, posted, deal, true, false);
            owed += price * seats;
        }
        _compare("subscribe");
    }

    function sell(uint256 who, uint256 n, uint256 pick) public {
        if (nBids == 0) return;
        address s = founders[who % 3];
        (uint256 free) = co.seatsOf(s);
        (, uint256 heldAll) = co.heldSeats(s, address(book));
        free -= heldAll;
        if (free == 0) return;
        n = bound(n, 1, free);
        uint256 len = pick % 3 + 1;
        uint256[] memory ids = new uint256[](len);
        for (uint256 j = 0; j < len; j++) {
            uint256 id = ((pick >> (8 * (j + 1))) % nBids) + 1;
            for (uint256 q = 0; q < j; q++) {
                if (ids[q] == id) id = 0;
            }
            ids[j] = id;
        }
        uint256 pc = co.proposalCount();
        uint256[] memory ks = new uint256[](len);
        uint256 sold;
        uint256 proceeds;
        for (uint256 j = 0; j < len && sold < n; j++) {
            GBid storage g = gb[ids[j]];
            if (!g.exists || _now() > g.until || pc > g.posted) continue;
            uint256 k = n - sold;
            if (k > g.seats) k = g.seats;
            ks[j] = k;
            sold += k;
            proceeds += k * g.price;
        }
        uint256[] memory before = new uint256[](len);
        for (uint256 j = 0; j < len; j++) {
            (,,,, before[j],,) = book.bidOf(ids[j]);
        }
        vm.prank(s);
        (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.sell, (address(tok), n, 0, new address[](0), ids, s)));
        if (ok != (sold != 0)) _flag(ok ? "sell filled against the model" : "sell refused against the model");
        for (uint256 j = 0; j < len; j++) {
            (,,,, uint256 after_,,) = book.bidOf(ids[j]);
            // independent of the prediction: a bid filled only on a count it names
            if (after_ < before[j] && pc > gb[ids[j]].posted) _flag("a plain bid filled past its count");
        }
        if (ok && sold != 0) {
            for (uint256 j = 0; j < len; j++) {
                if (ks[j] == 0) continue;
                GBid storage g = gb[ids[j]];
                g.seats -= ks[j];
                if (g.seats == 0) g.exists = false;
            }
            owed -= proceeds;
            cPlainFill++;
        }
        _compare("sell");
    }

    function withdraw(uint256 which) public {
        if (nBids == 0) return;
        uint256 id = which % nBids + 1;
        GBid storage g = gb[id];
        bool early = _now() <= g.until;
        bool want = g.exists && (!early || co.proposalCount() > g.posted);
        address to = buyer[g.b];
        uint256 b0 = tok.balanceOf(to);
        (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.withdraw, (id)));
        if (ok != want) _flag("withdraw against the model");
        if (ok && want) {
            uint256 amt = g.price * g.seats;
            if (tok.balanceOf(to) != b0 + amt) _flag("withdraw paid elsewhere");
            owed -= amt;
            g.exists = false;
            if (early) cEarlyWithdraw++;
            else cLateReturn++;
        }
        _compare("withdraw");
    }

    function unlock(uint256 which) public {
        if (nLocks == 0) return;
        uint256 id = which % nLocks + 1;
        GLock storage k = gl[id];
        bool early = _now() <= k.until;
        bool want = k.live && (!early || (!k.named && co.proposalCount() > k.posted));
        address to = buyer[k.b];
        uint256 b0 = tok.balanceOf(to);
        (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.unlock, (id)));
        if (ok != want) _flag("unlock against the model");
        if (ok && want) {
            if (tok.balanceOf(to) != b0 + k.amount) _flag("unlock paid elsewhere");
            owed -= k.amount;
            k.live = false;
            if (early) cEarlyUnlock++;
            else cLateReturn++;
        }
        _compare("unlock");
    }

    /// Whether lock `id`'s own minting stands finalized at the company: the
    /// standing issue is a minting the ghost posted for this very lock.
    function _ownMintingStands(uint256 id) internal returns (bool) {
        uint256 s = co.standing();
        if (s == 0) return false;
        uint256 ix = propIx1[s - 1];
        if (ix == 0) {
            _flag("an issue stands that the ghost never posted");
            return false;
        }
        GProp memory p = props[ix - 1];
        return p.kind == MINT && p.lockId == id;
    }

    function collect(uint256 which) public {
        if (nLocks == 0) return;
        uint256 id = which % nLocks + 1;
        GLock storage k = gl[id];
        bool standing = co.standing() != 0;
        bool held = _ownMintingStands(id);
        bool want = k.named && k.live && _now() <= k.until && !held;
        uint256 w0 = tok.balanceOf(wallet);
        bytes[] memory sigs = _sig(signerKey[k.b], k.deal);
        (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.collect, (id, sigs)));
        if (ok != want) _flag("collect against the model");
        if (held && tok.balanceOf(wallet) != w0) _flag("a price reached the wallet while its own minting stood");
        if (!ok && held && k.named && k.live && _now() <= k.until) cCollectHeld++;
        if (ok && standing) cCollectPast++;
        if (ok && want) {
            if (tok.balanceOf(wallet) != w0 + k.amount) _flag("collect paid another sum");
            owed -= k.amount;
            k.live = false;
            k.paid = true;
            cCollect++;
        }
        _compare("collect");
    }

    /// The collect of the subscription whose own minting stands finalized,
    /// then the collect of another live subscription with signers. Where no
    /// issue stands, a live subscription with signers whose term outlasts a
    /// window gets its minting posted, affirmed by every holder and
    /// finalized at its deadline first.
    function collectHeld(uint256 which) public {
        if (nLocks == 0) return;
        uint256 s = co.standing();
        if (s == 0) {
            for (uint256 j = 0; j < nLocks; j++) {
                uint256 id = (which % nLocks + j) % nLocks + 1;
                GLock storage k = gl[id];
                if (!k.named || !k.live || k.until < _now() + 3 hours) continue;
                uint256 pid = _postMintFor(id);
                affirm(0);
                (,,, uint256 deadline,,,,,,,) = co.proposalOf(pid);
                vm.warp(deadline);
                try co.finalize(pid) {
                    cFinalized++;
                } catch {}
                _compare("finalize");
                break;
            }
            s = co.standing();
            if (s == 0) return;
        }
        uint256 ix = propIx1[s - 1];
        if (ix == 0 || props[ix - 1].kind != MINT) return;
        uint256 own = props[ix - 1].lockId;
        collect(own - 1);
        for (uint256 j = 0; j < nLocks; j++) {
            uint256 id = (which % nLocks + j) % nLocks + 1;
            GLock storage k = gl[id];
            if (id == own || !k.named || !k.live || _now() > k.until) continue;
            collect(id - 1);
            break;
        }
    }

    // ------------------------------------------------------------------
    // the company
    // ------------------------------------------------------------------

    function _poster() internal pure returns (address) {
        return address(0xA11CE);
    }

    function postMint(uint256 which) public {
        if (nLocks == 0) return;
        _postMintFor(which % 2 == 0 ? nLocks : (which >> 1) % nLocks + 1); // the latest one time in two
    }

    function _postMintFor(uint256 id) internal returns (uint256 pid) {
        GLock storage k = gl[id];
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(
            address(book), 0, abi.encodeCall(ChelekBook.note, (k.deal, k.named ? _one(signer[k.b]) : new address[](0), k.until))
        );
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(buyer[k.b], address(book), k.seats, 0);
        vm.prank(_poster());
        pid = co.propose(0, calls, address(tok), 0, issue, keccak256("mint"));
        props.push(GProp(pid, MINT, id));
        propIx1[pid] = props.length;
    }

    function postGift() public {
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(_poster(), _poster(), 1, 0);
        vm.prank(_poster());
        uint256 pid = co.propose(0, new Chelek.Call[](0), address(tok), 0, issue, keccak256("gift"));
        props.push(GProp(pid, GIFT, 0));
        propIx1[pid] = props.length;
    }

    function postBare() public {
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(address(tok), 0, abi.encodeWithSignature("balanceOf(address)", wallet));
        vm.prank(_poster());
        uint256 pid = co.propose(0, calls, address(0), 0, new Chelek.Issue[](0), keccak256("bare"));
        props.push(GProp(pid, BARE, 0));
        propIx1[pid] = props.length;
    }

    function _prop(uint256 sel) internal view returns (GProp memory p, bool any) {
        if (props.length == 0) return (p, false);
        // the latest one time in two
        p = sel % 2 == 0 ? props[props.length - 1] : props[(sel >> 1) % props.length];
        any = true;
    }

    /// Every holder affirms.
    function affirm(uint256 sel) public {
        (GProp memory p, bool any) = _prop(sel);
        if (!any) return;
        address[] memory hs = co.holders();
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            try co.affirm(p.pid) {} catch {}
        }
    }

    function object(uint256 sel) public {
        (GProp memory p, bool any) = _prop(sel);
        if (!any) return;
        vm.prank(address(0xCA11));
        try co.object(p.pid) {} catch {}
    }

    function finalize(uint256 sel) public {
        (GProp memory p, bool any) = _prop(sel);
        if (!any) return;
        (,,, uint256 deadline,,,,,,,) = co.proposalOf(p.pid);
        if (_now() < deadline) vm.warp(deadline);
        try co.finalize(p.pid) {
            cFinalized++;
        } catch {}
        _compare("finalize");
    }

    function expire(uint256 sel) public {
        (GProp memory p, bool any) = _prop(sel);
        if (!any) return;
        (,,,, uint256 expiry,,,,,,) = co.proposalOf(p.pid);
        if (_now() <= expiry) {
            vm.warp(expiry + 1);
            cExpired++;
        }
    }

    function execute(uint256 sel) public {
        (GProp memory p, bool any) = _prop(sel);
        if (!any) return;
        if (p.kind != MINT) {
            uint256 w0 = tok.balanceOf(wallet);
            try co.executeProposal(p.pid) {} catch {}
            if (tok.balanceOf(wallet) != w0) _flag("an act moved the wallet");
            _compare("execute");
            return;
        }
        GLock storage k = gl[p.lockId];
        uint256 pc = co.proposalCount();
        bool wasLive = k.live;
        bool heldByAnother = _ownMintingStands(p.lockId) && co.standing() != p.pid + 1;
        uint256 w0 = tok.balanceOf(wallet);
        uint256 s0 = co.seatsOf(buyer[k.b]);
        bytes[] memory sigs = k.named ? _sig(signerKey[k.b], k.deal) : new bytes[](0);
        (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.mint, (p.pid, sigs)));
        bool bookAdmits = _now() <= k.until && (k.named ? (k.live || k.paid) : (pc == p.pid + 1 && pc <= k.posted && (k.live || k.paid)));
        if (ok && !bookAdmits) _flag("a minting fired against the book's rule");
        if (!ok && !k.named && k.live && _now() <= k.until) {
            if (pc != p.pid + 1 && pc <= k.posted) cMintNotLast++;
            if (pc > k.posted) cMintPastPosted++;
        }
        if (!ok) {
            if (tok.balanceOf(wallet) != w0) _flag("a refused minting moved money");
            _compare("mint refused");
            return;
        }
        if (co.seatsOf(buyer[k.b]) != s0 + k.seats) _flag("a minting gave another number of seats");
        if (wasLive && heldByAnother) _flag("a price left by another proposal while its own minting stood");
        if (wasLive) {
            if (tok.balanceOf(wallet) != w0 + k.amount) _flag("a minting paid another sum");
            owed -= k.amount;
            k.live = false;
            k.paid = true;
            if (k.named) cNamedMintPaid++;
            else cPlainMint++;
        } else if (tok.balanceOf(wallet) != w0) {
            _flag("a paid subscription paid again");
        }
        _compare("mint");
    }

    function warp(uint256 dt) public {
        vm.warp(_now() + bound(dt, 1, 3 hours));
    }

    /// A unanimous company's course for a subscription (the latest one time
    /// in two): its minting posted, affirmed by every holder, and fired at once.
    function course(uint256 which) public {
        if (nLocks == 0) return;
        postMint(which);
        affirm(0);
        execute(0);
    }

    // ------------------------------------------------------------------
    // the end of a play
    // ------------------------------------------------------------------

    function drain() public {
        uint256 u;
        for (uint256 i = 1; i <= nBids; i++) {
            if (gb[i].until > u) u = gb[i].until;
        }
        for (uint256 i = 1; i <= nLocks; i++) {
            if (gl[i].until > u) u = gl[i].until;
        }
        if (u >= _now()) vm.warp(u + 1);
        for (uint256 i = 1; i <= nLocks; i++) {
            if (gl[i].live) unlock(i - 1);
        }
        for (uint256 i = 1; i <= nBids; i++) {
            if (gb[i].exists) withdraw(i - 1);
        }
    }

    function counters() public view returns (uint256[13] memory c) {
        c = [
            cPlainFill,
            cPlainMint,
            cNamedMintPaid,
            cCollect,
            cCollectHeld,
            cCollectPast,
            cEarlyWithdraw,
            cEarlyUnlock,
            cMintNotLast,
            cMintPastPosted,
            cFinalized,
            cExpired,
            cLateReturn
        ];
    }
}

/// The handler's invariants, a fuzzed play, and a fixed long play that must
/// reach every outcome and drain to zero.
contract R1Stateful is R0Base {
    R1Handler internal h;

    function setUp() public {
        setUpR0();
        h = new R1Handler(co, book, tok, [X, Y, Z, W]);
        bytes4[] memory sel = new bytes4[](17);
        sel[16] = R1Handler.collectHeld.selector;
        sel[15] = R1Handler.course.selector;
        sel[0] = R1Handler.bid.selector;
        sel[1] = R1Handler.subscribe.selector;
        sel[2] = R1Handler.sell.selector;
        sel[3] = R1Handler.withdraw.selector;
        sel[4] = R1Handler.unlock.selector;
        sel[5] = R1Handler.collect.selector;
        sel[6] = R1Handler.postMint.selector;
        sel[7] = R1Handler.postGift.selector;
        sel[8] = R1Handler.postBare.selector;
        sel[9] = R1Handler.affirm.selector;
        sel[10] = R1Handler.object.selector;
        sel[11] = R1Handler.finalize.selector;
        sel[12] = R1Handler.expire.selector;
        sel[13] = R1Handler.execute.selector;
        sel[14] = R1Handler.warp.selector;
        targetSelector(FuzzSelector(address(h), sel));
        targetContract(address(h));
    }

    function _books() internal view {
        assertEq(h.violations(), 0, h.lastViolation());
        assertEq(tok.balanceOf(address(book)), h.owed(), "the book holds what it owes");
        assertEq(co.seatsOf(address(book)), 0);
    }

    function invariant_owedAndRules() public view {
        _books();
    }

    function afterInvariant() public {
        h.drain();
        _books();
        assertEq(tok.balanceOf(address(book)), 0, "drained");
    }

    function _step(uint256 seed) internal {
        uint256 op = seed % 34;
        uint256 a = seed >> 8;
        uint256 b = seed >> 64;
        uint256 c = seed >> 128;
        if (op < 3) h.bid(a, b, c, a >> 20);
        else if (op < 5) h.subscribe(a, b, c, a >> 20, false);
        else if (op < 7) h.subscribe(a, b, c, a >> 20, true);
        else if (op < 10) h.sell(a, b, c);
        else if (op < 11) h.withdraw(a);
        else if (op < 13) h.unlock(a);
        else if (op < 15) (b % 3 == 0) ? h.collectHeld(a) : h.collect(a);
        else if (op < 18) h.postMint(a);
        else if (op < 19) h.postGift();
        else if (op < 20) h.postBare();
        else if (op < 23) h.affirm(a);
        else if (op < 24) h.object(a);
        else if (op < 26) h.finalize(a);
        else if (op < 27) h.expire(a);
        else if (op < 30) h.execute(a);
        else if (op < 32) h.course(a);
        else h.warp(a);
    }

    /// R1_STEPS lengthens it, R1_SEED moves it.
    function test_fixedPlay_everyOutcomeReached_andDrainedToZero() public {
        uint256 steps = vm.envOr("R1_STEPS", uint256(400));
        uint256 seed = vm.envOr("R1_SEED", uint256(0x7d1));
        for (uint256 i = 0; i < steps; i++) {
            seed = uint256(keccak256(abi.encode(seed, i)));
            _step(seed);
            _books();
        }
        afterInvariant();
        uint256[13] memory cs = h.counters();
        string[13] memory names = [
            "a plain bid filled",
            "a plain subscription minted",
            "a signed subscription paid by its minting",
            "a collect",
            "a collect held while its own minting stood",
            "a collect paid while another issue stood",
            "an early withdraw past the count",
            "an early unlock past the count",
            "a minting refused as not the last",
            "a minting refused past the count",
            "a finalize",
            "an expiry passed",
            "a return after until"
        ];
        for (uint256 i = 0; i < 13; i++) {
            emit log_named_uint(names[i], cs[i]);
        }
        for (uint256 i = 0; i < 13; i++) {
            assertGt(cs[i], 0, names[i]);
        }
    }
}
