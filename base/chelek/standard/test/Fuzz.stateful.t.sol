// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {ChelekBase} from "./ChelekBase.sol";
import {ProposalsRead} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {TokCore, PlainTok, MuteTok, HookTok, FeeTok} from "./FuzzTokens.sol";

/// FUZZ seat: two companies, two books, four tokens (plain, mute, hook,
/// toggled fee) at once, natural bidders and sellers beside a third company
/// P that bids and sells through its own proposals, paying from its
/// wallet; bids lapse at random seconds. Every money movement of every step is
/// read from the tokens' own logs and audited: who paid the book, whom the
/// book paid, how much, and that no other book and no other token moved.
/// The attribution of the first company in the plain token is checked
/// exactly against a model fed by the registry's seats at each booking, so
/// a checkpoint missed on either side of a move by `transferSeatsFrom`, a
/// sale or a gift of seats shows.
contract FHandler is Test, ProposalsRead {
    Chelek[2] internal cos;
    ChelekBook[2] internal books;
    address[4] internal toks;
    Chelek public P;
    address public pw;
    address internal P1;
    address internal P2;
    address[] internal people; // natural persons, the first three the founders A, B, C
    string public bad;

    mapping(uint256 => mapping(uint256 => uint256)) public gIn;
    mapping(uint256 => mapping(uint256 => uint256)) public gOut;
    mapping(uint256 => mapping(uint256 => uint256)) public gDon;
    mapping(uint256 => mapping(uint256 => mapping(address => uint256))) public gInOf;
    mapping(uint256 => mapping(uint256 => mapping(address => uint256))) public gBackOf;
    mapping(uint256 => uint256) public gMinted;
    mapping(uint256 => mapping(uint256 => uint256)) public dueAtClose;
    mapping(address => uint256) public sumScaled; // attribution model: company 0, token 0

    uint256 public nBid;
    uint256 public nBidP;
    uint256 public nSell;
    uint256 public nSellP;
    uint256 public nWithdraw;
    uint256 public nGrow;
    uint256 public nRevenue;
    uint256 public nClaim;
    uint256 public nFeeRefused;

    constructor(
        Chelek[2] memory cos_,
        ChelekBook[2] memory books_,
        address[4] memory toks_,
        Chelek P_,
        address P1_,
        address P2_,
        address[] memory people_
    ) {
        cos = cos_;
        books = books_;
        toks = toks_;
        P = P_;
        pw = P_.wallet();
        P1 = P1_;
        P2 = P2_;
        people = people_;
    }

    // ---------------------------------------------------------------- helpers

    function _bad(string memory why) internal {
        if (bytes(bad).length == 0) bad = why;
    }

    function _a(uint256 i) internal view returns (address) {
        return people[i % people.length];
    }

    /// Everyone who can hold or bid: the natural persons and P.
    function everyone() public view returns (address[] memory all) {
        all = new address[](people.length + 1);
        for (uint256 i = 0; i < people.length; i++) {
            all[i] = people[i];
        }
        all[people.length] = address(P);
    }

    function _bal(uint256 ti, address who) internal view returns (uint256) {
        return TokCore(toks[ti]).balanceOf(who);
    }

    function _ti(address t) internal view returns (uint256) {
        for (uint256 i = 0; i < 4; i++) {
            if (toks[i] == t) return i;
        }
        revert("token");
    }

    function _marks() internal view returns (uint256[4] memory mk) {
        for (uint256 i = 0; i < 4; i++) {
            mk[i] = TokCore(toks[i]).flowCount();
        }
    }

    /// Reads the flows since `mk`: into book `bi` only from `payerIn`, out of it only to `outTo`,
    /// in token `ti` only, and nothing at the other book.
    function _audit(uint256 bi, uint256 ti, uint256[4] memory mk, address payerIn, address outTo)
        internal
        returns (uint256 sIn, uint256 sOut)
    {
        address b = address(books[bi]);
        for (uint256 j = 0; j < 4; j++) {
            TokCore t = TokCore(toks[j]);
            uint256 n = t.flowCount();
            for (uint256 i = mk[j]; i < n; i++) {
                (address f, address to, uint256 v) = t.flowAt(i);
                if (f != b && to != b) {
                    if (f == address(books[1 - bi]) || to == address(books[1 - bi])) _bad("the other book moved");
                    continue;
                }
                if (j != ti) _bad("another token moved");
                if (to == b) {
                    if (f != payerIn) _bad("paid in by a stranger");
                    sIn += v;
                } else {
                    if (to != outTo) _bad("paid out to a stranger");
                    sOut += v;
                }
            }
        }
    }

    function _hook(ChelekBook b, uint256 seed) internal {
        bytes memory d;
        uint256 k = seed % 8;
        uint256[] memory one_ = new uint256[](1);
        one_[0] = 1;
        if (k == 0) d = abi.encodeCall(ChelekBook.withdraw, (1));
        else if (k == 1) d = abi.encodeCall(ChelekBook.unlock, (1));
        else if (k == 2) d = abi.encodeCall(ChelekBook.thaw, (1));
        else if (k == 3) d = abi.encodeCall(ChelekBook.mint, (1, new bytes[](0)));
        else if (k == 4) d = abi.encodeCall(ChelekBook.subscribe, (toks[2], 1, 1, toks[2], block.timestamp + 1000, postedOf(b) + 1));
        else if (k == 5) d = abi.encodeCall(ChelekBook.collect, (1, new bytes[](0)));
        else if (k == 6) d = abi.encodeCall(ChelekBook.sell, (toks[2], 1, 0, new address[](0), one_, address(this)));
        else d = abi.encodeCall(ChelekBook.bid, (toks[2], 1, 1, toks[2], block.timestamp + 1000, postedOf(b)));
        HookTok(toks[2]).setHook(address(b), d);
    }

    function _unhook() internal {
        HookTok(toks[2]).setHook(address(0), "");
    }

    /// One proposal at P, every seat of P affirming, fired at once.
    function _runP(Chelek.Call[] memory calls) internal returns (bool ok) {
        vm.prank(P1);
        uint256 id = P.propose(0, calls, address(0), 0, new Chelek.Issue[](0), 0);
        vm.prank(P1);
        P.affirm(id);
        vm.prank(P2);
        P.affirm(id);
        try P.executeProposal(id) {
            ok = true;
        } catch {}
    }

    function _one(address to, bytes memory data) internal pure returns (Chelek.Call[] memory c) {
        c = new Chelek.Call[](1);
        c[0] = Chelek.Call(to, 0, data);
    }

    function _two(address t1, bytes memory d1, address t2, bytes memory d2)
        internal
        pure
        returns (Chelek.Call[] memory c)
    {
        c = new Chelek.Call[](2);
        c[0] = Chelek.Call(t1, 0, d1);
        c[1] = Chelek.Call(t2, 0, d2);
    }

    /// A natural holder of company `ci`, near `seed`; zero where none.
    function _holderOf(uint256 ci, uint256 seed) internal view returns (address) {
        for (uint256 i = 0; i < people.length; i++) {
            address w = people[(seed % people.length + i) % people.length];
            if (cos[ci].seatsOf(w) != 0) return w;
        }
        return address(0);
    }

    /// Every holder of company `ci` affirms proposal `pid`; P through a proposal of its own.
    function _affirmAll(uint256 ci, uint256 pid) internal {
        address[] memory hs = cos[ci].holders();
        for (uint256 i = 0; i < hs.length; i++) {
            if (hs[i] == address(P)) {
                _runP(_one(address(cos[ci]), abi.encodeCall(Chelek.affirm, (pid))));
            } else {
                vm.prank(hs[i]);
                cos[ci].affirm(pid);
            }
        }
    }

    // ---------------------------------------------------------------- standing bids

    /// A bid's call, standing a number of seconds the seed picks.
    function _bidData(ChelekBook b, address t, uint256 price, uint256 seats, address payer, uint256 who)
        internal
        view
        returns (bytes memory)
    {
        return abi.encodeCall(ChelekBook.bid, (t, price, seats, payer, block.timestamp + 1 + (who >> 16) % 4000, postedOf(b)));
    }

    function bid(uint256 bSel, uint256 who, uint256 tSel, uint256 price, uint256 seats) external {
        uint256 bi = bSel % 2;
        uint256 ti = tSel % 4;
        price = bound(price, 1, 1000);
        seats = bound(seats, 1, 6);
        uint256[4] memory mk = _marks();
        uint256 held = _bal(ti, address(books[bi]));
        (address payer, bool ok) = _placeBid(bi, ti, who, price, seats);
        _afterBid(bi, ti, mk, payer, ok, who % 5 == 0, price * seats, held);
    }

    function _placeBid(uint256 bi, uint256 ti, uint256 who, uint256 price, uint256 seats)
        internal
        returns (address payer, bool ok)
    {
        ChelekBook b = books[bi];
        address t = toks[ti];
        _hook(b, who >> 8);
        if (who % 5 == 0) {
            payer = pw;
            ok = _runP(
                _two(pw, abi.encodeCall(ChelekWallet.allow, (t, address(b), price * seats)), address(b), _bidData(b, t, price, seats, pw, who))
            );
        } else {
            payer = _a(who);
            vm.prank(payer);
            (ok,) = address(b).call(_bidData(b, t, price, seats, payer, who));
        }
        _unhook();
    }

    function _afterBid(
        uint256 bi,
        uint256 ti,
        uint256[4] memory mk,
        address payer,
        bool ok,
        bool viaP,
        uint256 amount,
        uint256 held
    ) internal {
        address t = toks[ti];
        (uint256 sIn, uint256 sOut) = _audit(bi, ti, mk, payer, address(0));
        if (ok) {
            if (sIn != amount || sOut != 0) _bad("bid amount");
            if (ti == 3 && FeeTok(t).feeOn() && amount >= 100) _bad("a fee token entered");
            gIn[bi][ti] += sIn;
            gInOf[bi][ti][payer] += sIn;
            nBid++;
            if (viaP) nBidP++;
        } else {
            if (sIn != 0 || sOut != 0) _bad("a refused bid moved money");
            if (ti == 3 && FeeTok(t).feeOn() && amount >= 100) nFeeRefused++;
        }
        if (_bal(ti, address(books[bi])) != held + sIn - sOut) _bad("balance against the log");
    }

    function sell(uint256 bSel, uint256 who, uint256 tSel, uint256 n, uint256 minPrice, uint256 seed, bool directed)
        external
    {
        uint256 bi = bSel % 2;
        uint256 ti = tSel % 4;
        ChelekBook b = books[bi];
        Chelek c = cos[bi];
        address t = toks[ti];
        uint256 nb = b.bidCount();
        if (nb == 0) return;
        n = bound(n, 1, 5);
        minPrice = minPrice % 500;
        uint256[] memory ids = new uint256[](6);
        for (uint256 i = 0; i < 6; i++) {
            ids[i] = 1 + uint256(keccak256(abi.encode(seed, i))) % (nb + 1);
        }
        address[] memory buyers = new address[](directed ? 2 : 0);
        if (directed) {
            address[] memory all = everyone();
            buyers[0] = all[(seed >> 8) % all.length];
            buyers[1] = all[(seed >> 16) % all.length];
        }
        bool viaP = who % 4 == 0 && c.seatsOf(address(P)) != 0;
        address seller = viaP ? address(P) : _holderOf(bi, who);
        if (seller == address(0)) return;
        address to = viaP ? P.ledger() : address(uint160(0xC0000 + who % 3));
        uint256 seatsBefore = c.seatsOf(seller);
        uint256 count = c.seatCount();
        uint256[4] memory mk = _marks();
        bool ok;
        uint256 sold;
        uint256 proceeds;
        _hook(b, seed >> 24);
        if (viaP) {
            Chelek.Call[] memory calls = new Chelek.Call[](3);
            calls[0] = Chelek.Call(address(c), 0, abi.encodeCall(Chelek.approveSeats, (address(b), n)));
            calls[1] = Chelek.Call(address(b), 0, abi.encodeCall(ChelekBook.sell, (t, n, minPrice, buyers, ids, to)));
            calls[2] = Chelek.Call(address(c), 0, abi.encodeCall(Chelek.approveSeats, (address(b), 0)));
            ok = _runP(calls);
        } else {
            vm.prank(seller);
            c.approveSeats(address(b), n);
            vm.prank(seller);
            try b.sell(t, n, minPrice, buyers, ids, to) returns (uint256 s, uint256 p) {
                ok = true;
                sold = s;
                proceeds = p;
            } catch {}
            vm.prank(seller);
            c.approveSeats(address(b), 0);
        }
        _unhook();
        (uint256 sIn, uint256 sOut) = _audit(bi, ti, mk, address(0), to);
        if (sIn != 0) _bad("a sale pulled");
        if (c.seatAllowance(seller, address(b)) != 0) _bad("an allowance outlived the sale");
        if (ok) {
            uint256 moved = seatsBefore - c.seatsOf(seller);
            if (!viaP && (moved != sold || sOut != proceeds)) _bad("the sale's own account");
            if (moved == 0 || moved > n) _bad("the seats sold");
            if (sOut < moved * minPrice) _bad("below the least price");
            gOut[bi][ti] += sOut;
            nSell++;
            if (viaP) nSellP++;
        } else if (sOut != 0 || c.seatsOf(seller) != seatsBefore) {
            _bad("a refused sale moved");
        }
        if (c.seatCount() != count) _bad("a sale changed the count");
    }

    /// Whether a bid's money may leave now: its last second is past, or the
    /// company has posted more proposals than it names.
    function _freeToLeave(uint256 bi, uint256 id) internal view returns (bool) {
        (,,,,, uint256 until, uint256 posted) = books[bi].bidOf(id);
        return block.timestamp > until || cos[bi].proposalCount() > posted;
    }

    function _bidMoney(uint256 bi, uint256 id) internal view returns (address, address, address, uint256) {
        (address bidder, address payer, address t, uint256 price, uint256 seats,,) = books[bi].bidOf(id);
        return (bidder, payer, t, price * seats);
    }

    function _bidderOf(uint256 bi, uint256 id) internal view returns (address bidder) {
        (bidder,,,,,,) = books[bi].bidOf(id);
    }

    function withdraw(uint256 bSel, uint256 seed) external {
        uint256 bi = bSel % 2;
        ChelekBook b = books[bi];
        uint256 nb = b.bidCount();
        if (nb == 0) return;
        uint256 id = 1 + seed % nb;
        (address bidder, address payer, address t, uint256 amount) = _bidMoney(bi, id);
        if (bidder == address(0)) return;
        bool free = _freeToLeave(bi, id);
        uint256 ti = _ti(t);
        uint256[4] memory mk = _marks();
        _hook(b, seed >> 8);
        (bool ok,) = address(b).call(abi.encodeCall(ChelekBook.withdraw, (id)));
        _unhook();
        (uint256 sIn, uint256 sOut) = _audit(bi, ti, mk, address(0), payer);
        if (ok) {
            if (!free || sOut != amount || sIn != 0) _bad("withdraw");
            if (_bidderOf(bi, id) != address(0)) _bad("a withdrawn bid stands");
            gOut[bi][ti] += sOut;
            gBackOf[bi][ti][payer] += sOut;
            nWithdraw++;
        } else if (free) {
            _bad("a withdrawable bid refused");
        }
    }

    // ---------------------------------------------------------------- the tables and time

    function object(uint256 bSel, uint256 seed) external {
        Chelek c = cos[bSel % 2];
        uint256 n = c.proposalCount();
        if (n == 0 || seed % 6 != 0) return;
        address h = _holderOf(bSel % 2, seed >> 8);
        if (h == address(0)) return;
        vm.prank(h);
        try c.object((seed >> 16) % n) {} catch {}
    }

    /// A gift of one seat that every holder affirms: a proposal posted, so every bid that names fewer is free to leave.
    function grow(uint256 bSel, uint256 who) external {
        uint256 ci = bSel % 2;
        Chelek c = cos[ci];
        address to = _a(who);
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(to, to, 1, 0);
        address poster = _holderOf(ci, who >> 8);
        if (poster == address(0)) return;
        vm.prank(poster);
        uint256 pid = c.propose(0, new Chelek.Call[](0), toks[0], 0, issue, 0);
        _affirmAll(ci, pid);
        c.executeProposal(pid);
        gMinted[ci] += 1;
        nGrow++;
    }

    /// Revenue at the first company in the plain token, booked at once; the model credits the registry's seats.
    function revenue(uint256 amount) external {
        Chelek c = cos[0];
        amount = bound(amount, 1, 1e24);
        uint256 inc = amount * (1 << 40) / c.seatCount();
        address[] memory all = everyone();
        for (uint256 i = 0; i < all.length; i++) {
            sumScaled[all[i]] += c.seatsOf(all[i]) * inc;
        }
        PlainTok(toks[0]).mint(c.ledger(), amount);
        c.book(toks[0]);
        nRevenue++;
    }

    function claim(uint256 who) external {
        Chelek c = cos[0];
        address[] memory all = everyone();
        address h = all[who % all.length];
        uint256 expect = sumScaled[h] >> 40;
        uint256 lb = _bal(0, c.ledger());
        c.withdrawFor(h, toks[0]);
        if (lb - _bal(0, c.ledger()) != expect) _bad("a claim's sum");
        sumScaled[h] = 0;
        nClaim++;
    }

    function warp(uint16 secs) external {
        vm.warp(vm.getBlockTimestamp() + 1 + secs);
    }

    function donate(uint256 bSel, uint256 tSel, uint64 amount) external {
        uint256 bi = bSel % 2;
        uint256 ti = tSel % 4;
        TokCore(toks[ti]).mint(address(books[bi]), amount);
        gDon[bi][ti] += amount;
    }

    function toggleFee(bool on) external {
        FeeTok(toks[3]).setFee(on);
    }

    // ---------------------------------------------------------------- the end of a play

    /// Everything that can come back comes back: past every last second every standing bid is withdrawn.
    /// What stays in a book is exactly what was sent to it past every entry.
    function drain() external {
        FeeTok(toks[3]).setFee(false);
        vm.warp(vm.getBlockTimestamp() + 1e7);
        for (uint256 bi = 0; bi < 2; bi++) {
            ChelekBook b = books[bi];
            for (uint256 id = 1; id <= b.bidCount(); id++) {
                (address bidder,,,,,,) = b.bidOf(id);
                if (bidder != address(0)) this.withdraw(bi, id - 1);
                (bidder,,,,,,) = b.bidOf(id);
                if (bidder != address(0)) _bad("a bid that would not leave");
            }
            for (uint256 ti = 0; ti < 4; ti++) {
                if (_bal(ti, address(b)) != gDon[bi][ti]) _bad("a book not drained to what was sent past it");
            }
        }
    }
}

contract FuzzStateful is ChelekBase {
    FHandler internal h;
    Chelek[2] internal cos;
    ChelekBook[2] internal books;
    address[4] internal toks;
    Chelek internal P;
    address internal P1 = address(0xA1);
    address internal P2 = address(0xA2);
    address[] internal people;
    ChelekBook internal bookLogic;

    function _allWeek(bytes32 name) internal view returns (CharterValues memory c) {
        c = defaultCharter();
        c.charterHash = name;
        c.window = 3600;
        c.offset = 0;
        c.mask = allWeekMask();
    }

    function setUp() public {
        setUpBase();
        bookLogic = ChelekBook(deployThrough(keccak256("chelek/1/book"), type(ChelekBook).creationCode));
        cos[0] = foundCompany(_allWeek(keccak256("first")));
        cos[1] = foundCompany(_allWeek(keccak256("second")));
        books[0] = ChelekBook(bookLogic.open(address(cos[0])));
        books[1] = ChelekBook(bookLogic.open(address(cos[1])));
        toks[0] = address(new PlainTok());
        toks[1] = address(new MuteTok());
        toks[2] = address(new HookTok());
        toks[3] = address(new FeeTok());
        CharterValues memory pc = _allWeek(keccak256("the investor"));
        pc.holders = new Chelek.Holder[](2);
        pc.holders[0] = Chelek.Holder(P1, 15);
        pc.holders[1] = Chelek.Holder(P2, 5);
        P = foundCompany(pc);
        people.push(A);
        people.push(B);
        people.push(C);
        for (uint256 i = 0; i < 5; i++) {
            people.push(address(uint160(0x2000 + i)));
        }
        for (uint256 ti = 0; ti < 4; ti++) {
            TokCore t = TokCore(toks[ti]);
            t.watch(address(books[0]));
            t.watch(address(books[1]));
            t.mint(P.wallet(), 1e30);
            for (uint256 i = 0; i < people.length; i++) {
                t.mint(people[i], 1e30);
                vm.startPrank(people[i]);
                (bool ok1,) = address(t).call(abi.encodeWithSignature("approve(address,uint256)", address(books[0]), type(uint256).max));
                (bool ok2,) = address(t).call(abi.encodeWithSignature("approve(address,uint256)", address(books[1]), type(uint256).max));
                vm.stopPrank();
                require(ok1 && ok2, "approve");
            }
        }
        for (uint256 ci = 0; ci < 2; ci++) {
            for (uint256 i = 0; i < people.length; i++) {
                vm.startPrank(people[i]);
                cos[ci].bindWallet(people[i], address(0));
                cos[ci].acceptFunding(people[i]);
                vm.stopPrank();
            }
            // P binds its wallet at both tables, its payout its ledger
            _passAtP(
                address(cos[ci]),
                abi.encodeCall(Chelek.bindWallet, (P.wallet(), P.ledger())),
                P.wallet(),
                abi.encodeCall(ChelekWallet.fund, (address(cos[ci])))
            );
        }
        // P holds three seats at the first table
        vm.prank(A);
        cos[0].transferSeats(address(P), 3);
        h = new FHandler(cos, books, toks, P, P1, P2, people);
        targetContract(address(h));
        bytes4[] memory sel = new bytes4[](12);
        sel[0] = h.bid.selector;
        sel[1] = h.sell.selector;
        sel[2] = h.withdraw.selector;
        sel[3] = h.object.selector;
        sel[4] = h.grow.selector;
        sel[5] = h.revenue.selector;
        sel[6] = h.claim.selector;
        sel[7] = h.warp.selector;
        sel[8] = h.donate.selector;
        sel[9] = h.toggleFee.selector;
        sel[10] = h.bid.selector;
        sel[11] = h.sell.selector;
        targetSelector(FuzzSelector({addr: address(h), selectors: sel}));
    }

    function _passAtP(address t1, bytes memory d1, address t2, bytes memory d2) internal {
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(t1, 0, d1);
        calls[1] = Chelek.Call(t2, 0, d2);
        vm.prank(P1);
        uint256 id = P.propose(0, calls, address(0), 0, new Chelek.Issue[](0), 0);
        vm.prank(P1);
        P.affirm(id);
        vm.prank(P2);
        P.affirm(id);
        P.executeProposal(id);
    }

    // ---------------------------------------------------------------- invariants

    function invariant_nothingBad() public view {
        assertEq(h.bad(), "");
        assertFalse(HookTok(toks[2]).landed(), "a re-entry landed");
    }

    /// Each book, each token: the balance is what came in less what went out plus what was sent past every
    /// entry, and equals what its views say it owes plus that.
    function invariant_account() public view {
        for (uint256 bi = 0; bi < 2; bi++) {
            for (uint256 ti = 0; ti < 4; ti++) {
                uint256 bal = TokCore(toks[ti]).balanceOf(address(books[bi]));
                assertEq(bal, h.gIn(bi, ti) - h.gOut(bi, ti) + h.gDon(bi, ti), "ghost account");
                assertEq(bal, _owedByViews(bi, toks[ti]) + h.gDon(bi, ti), "views account");
            }
        }
    }

    function _owedByViews(uint256 bi, address t) internal view returns (uint256 sum) {
        ChelekBook b = books[bi];
        for (uint256 i = 1; i <= b.bidCount(); i++) {
            (,, address bt, uint256 price, uint256 seats,,) = b.bidOf(i);
            if (bt == t) sum += price * seats;
        }
    }

    function invariant_backAtMostIn() public view {
        address[] memory all = h.everyone();
        for (uint256 bi = 0; bi < 2; bi++) {
            for (uint256 ti = 0; ti < 4; ti++) {
                for (uint256 k = 0; k < all.length; k++) {
                    address payer = all[k] == address(P) ? P.wallet() : all[k];
                    assertLe(h.gBackOf(bi, ti, payer), h.gInOf(bi, ti, payer));
                }
            }
        }
    }

    function invariant_registries() public view {
        address[] memory all = h.everyone();
        for (uint256 ci = 0; ci < 2; ci++) {
            Chelek c = cos[ci];
            address[] memory hs = c.holders();
            uint256 sum;
            for (uint256 i = 0; i < hs.length; i++) {
                assertTrue(c.holds(hs[i]));
                sum += c.seatsOf(hs[i]);
                for (uint256 j = 0; j < i; j++) {
                    assertTrue(hs[i] != hs[j]);
                }
            }
            assertEq(sum, c.seatCount());
            assertEq(c.seatCount(), 20 + h.gMinted(ci));
            uint256 closed;
            for (uint256 k = 0; k < all.length; k++) {
                closed += c.seatsOf(all[k]);
            }
            assertEq(closed, c.seatCount(), "seats only among the players");
        }
    }

    /// No book leaves its company's wallet an allowance, and P's wallet leaves no book one.
    function invariant_noAllowanceStands() public view {
        for (uint256 bi = 0; bi < 2; bi++) {
            for (uint256 ti = 0; ti < 4; ti++) {
                TokCore t = TokCore(toks[ti]);
                assertEq(t.allowance(address(books[bi]), cos[bi].wallet()), 0);
                assertEq(t.allowance(address(books[bi]), cos[1 - bi].wallet()), 0);
                assertEq(t.allowance(P.wallet(), address(books[bi])), 0);
            }
            assertEq(cos[bi].seatAllowance(address(P), address(books[bi])), 0);
        }
    }

    /// The attribution read from the checkpoints is the attribution the registry's seats at each booking give.
    function invariant_attribution() public view {
        address[] memory all = h.everyone();
        for (uint256 k = 0; k < all.length; k++) {
            assertEq(cos[0].attributed(all[k], toks[0]), h.sumScaled(all[k]) >> 40, "attributed");
        }
    }

    // ---------------------------------------------------------------- long plays

    function _step(uint256 r, uint256 r2) internal {
        uint8[24] memory slots = [0, 0, 0, 0, 1, 1, 1, 1, 3, 3, 3, 11, 13, 13, 14, 14, 15, 15, 15, 17, 18, 0, 1, 3];
        uint256 a = slots[r % 24];
        if (r % 151 == 0) a = 12;
        if (a == 0) h.bid(r2, r2 >> 8, r2 >> 16, r2 >> 24, r2 >> 40);
        else if (a == 1) h.sell(r2, r2 >> 8, r2 >> 16, r2 >> 24, r2 >> 32, r2 >> 40, (r2 >> 120) & 3 == 0);
        else if (a == 3) h.withdraw(r2, r2 >> 8);
        else if (a == 11) h.object(r2, r2 >> 8);
        else if (a == 12) h.grow(r2, r2 >> 8);
        else if (a == 13) h.revenue(r2 >> 8);
        else if (a == 14) h.claim(r2 >> 8);
        else if (a == 15) h.warp(uint16(r2 % 400));
        else if (a == 17) h.donate(r2, r2 >> 8, uint64(r2 >> 16));
        else h.toggleFee((r2 >> 8) % 3 == 0);
    }

    function _checkAll() internal view {
        invariant_nothingBad();
        invariant_account();
        invariant_backAtMostIn();
        invariant_registries();
        invariant_noAllowanceStands();
        invariant_attribution();
    }

    function _play(uint256 seed, uint256 steps) internal {
        vm.pauseGasMetering();
        for (uint256 i = 0; i < steps; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, i)));
            _step(r, uint256(keccak256(abi.encode(r))));
            if (i % 50 == 49) _checkAll();
        }
        _checkAll();
        h.drain();
        _checkAll();
    }

    function _coverage() internal view {
        assertGt(h.nBid(), 0, "bid");
        assertGt(h.nBidP(), 0, "P bid");
        assertGt(h.nSell(), 0, "sale");
        assertGt(h.nSellP(), 0, "P sale");
        assertGt(h.nWithdraw(), 0, "withdrawal");
        assertGt(h.nClaim(), 0, "claim");
        assertGt(h.nFeeRefused(), 0, "a fee refused");
        assertGt(HookTok(toks[2]).tries(), 0, "a re-entry tried");
    }

    function test_longPlay_seed11() public {
        _play(11, 3000);
        _coverage();
    }

    function test_longPlay_seed12() public {
        _play(12, 3000);
        _coverage();
    }

    function test_longPlay_seed13() public {
        _play(13, 3000);
        _coverage();
    }

    function testFuzz_play(uint256 seed) public {
        _play(seed, 150);
    }

    function counters() external view returns (uint256[10] memory c) {
        c = [
            h.nBid(),
            h.nBidP(),
            h.nSell(),
            h.nSellP(),
            h.nWithdraw(),
            h.nGrow(),
            h.nRevenue(),
            h.nClaim(),
            h.nFeeRefused(),
            HookTok(toks[2]).tries()
        ];
    }

    function test_longPlay_counts() public {
        _play(14, 3000);
        uint256[10] memory c = this.counters();
        for (uint256 i = 0; i < 10; i++) {
            emit log_named_uint(
                ["bid", "bidP", "sell", "sellP", "withdraw", "grow", "revenue", "claim", "feeRefused", "hook tries"][i], c[i]
            );
        }
    }
}
