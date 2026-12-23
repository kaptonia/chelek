// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {VulnBase} from "./VulnBase.sol";
import {ProposalsRead} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";
import {OwnWallet} from "./Vuln2.identity.t.sol";

/// The attackers' hands: three accounts and a contract with a wallet proxy
/// of its own, one account holding a seat at `co` and able to post, all
/// admitted; every entry of the book and the seat allowance, with every
/// payer the seat could name, every bid id, every lock, every proposal
/// shape that tries to reach a victim. A and B, honest, affirm only the
/// minting a subscription with no signers asks for, exactly.
contract VictimHandler is Test, ProposalsRead {
    ChelekBook public book;
    Chelek public co;
    MockERC20 public tok;
    address public V;
    address public pw;
    OwnWallet public mc;
    address public mcw;
    address[4] public actors;
    address internal A;
    address internal B;
    address internal C;
    uint256[] public pids;
    mapping(uint256 => uint256) public mintingOf; // a subscription's lock id => the honest minting proposed for it, plus one
    uint256 public minted;
    uint256 public sold;
    uint256 public subscriptions;

    constructor(ChelekBook b, Chelek c, MockERC20 t, address v, address pw_, address a, address bb, address cc, OwnWallet m, address mw) {
        book = b;
        co = c;
        tok = t;
        V = v;
        pw = pw_;
        A = a;
        B = bb;
        C = cc;
        mc = m;
        mcw = mw;
        actors = [address(0xE1), address(0xE2), address(0xE3), address(m)];
    }

    function _who(uint256 i) internal view returns (address) {
        return actors[i % 4];
    }

    function _payer(address who, uint256 k) internal view returns (address) {
        if (k % 2 == 0) return who == address(mc) && k % 4 == 0 ? mcw : who;
        k = (k >> 1) % 7;
        if (k == 0) return who;
        if (k == 1) return who == address(mc) ? mcw : address(uint160(uint256(keccak256(abi.encode(who)))));
        if (k == 2) return V;
        if (k == 3) return pw;
        if (k == 4) return co.wallet();
        if (k == 5) return mcw;
        return address(book);
    }

    function _call(address who, address to, bytes memory data) internal returns (bool ok) {
        if (who == address(mc)) {
            (ok,) = address(mc).call(abi.encodeCall(OwnWallet.callAny, (to, data)));
        } else {
            vm.prank(who);
            (ok,) = to.call(data);
        }
    }

    function bid(uint256 a, uint256 k, uint256 price, uint256 seats, uint256 life) external {
        address who = _who(a);
        _call(
            who,
            address(book),
            abi.encodeCall(
                ChelekBook.bid,
                (address(tok), bound(price, 1, 50), bound(seats, 1, 4), _payer(who, k), block.timestamp + bound(life, 1, 20_000), postedOf(book) + (life >> 16) % 3)
            )
        );
    }

    function bidAcross(uint256 a, uint256 k, uint256 price, uint256 seats, uint256 life) external {
        address who = _who(a);
        address[] memory one = new address[](1);
        one[0] = address(0x5161);
        _call(
            who,
            address(book),
            abi.encodeCall(
                ChelekBook.bidAcross,
                (address(tok), bound(price, 1, 50), bound(seats, 1, 4), _payer(who, k), one, block.timestamp + bound(life, 1, 20_000))
            )
        );
    }

    function subscribe(uint256 a, uint256 k, uint256 price, uint256 seats, uint256 life) external {
        address who = _who(a);
        address[] memory signers = new address[](life % 3 == 0 ? 1 : 0);
        if (signers.length == 1) signers[0] = address(0x5161);
        if (
            _call(
                who,
                address(book),
                signers.length == 0
                    ? abi.encodeCall(
                        ChelekBook.subscribe,
                        (address(tok), bound(price, 1, 50), bound(seats, 1, 3), _payer(who, k), block.timestamp + bound(life, 1, 20_000), postedOf(book) + 1)
                    )
                    : abi.encodeCall(
                        ChelekBook.subscribeAcross,
                        (address(tok), bound(price, 1, 50), bound(seats, 1, 3), _payer(who, k), signers, block.timestamp + bound(life, 1, 20_000))
                    )
            )
        ) subscriptions++;
    }

    function sell(uint256 a, uint256 n, uint256 seed) external {
        uint256 c = book.bidCount();
        if (c == 0) return;
        uint256[] memory ids = new uint256[](3);
        for (uint256 i = 0; i < 3; i++) {
            ids[i] = 1 + uint256(keccak256(abi.encode(seed, i))) % c;
        }
        // now and then the newest bid first: a bid stands only until the company posts past it
        if (seed % 3 == 0) ids[0] = c;
        address who = _who(a);
        _call(who, address(co), abi.encodeCall(Chelek.approveSeats, (address(book), type(uint256).max)));
        address[] memory none = new address[](0);
        uint256 before = co.seatsOf(who);
        bool done = _call(who, address(book), abi.encodeCall(ChelekBook.sell, (address(tok), bound(n, 1, 3), 0, none, ids, who)));
        if (done) sold += before - co.seatsOf(who);
    }

    function sellAcross(uint256 a, uint256 id, uint256 n) external {
        uint256 c = book.bidCount();
        if (c == 0) return;
        address who = _who(a);
        _call(who, address(co), abi.encodeCall(Chelek.approveSeats, (address(book), type(uint256).max)));
        uint256 bidId = 1 + id % c;
        (,,,,, uint256 until,) = book.bidOf(bidId);
        _call(who, address(book), abi.encodeCall(ChelekBook.sellAcross, (bidId, bound(n, 1, 2), who, until)));
    }

    function withdraw(uint256 id) external {
        uint256 c = book.bidCount();
        if (c == 0) return;
        try book.withdraw(1 + id % c) {} catch {}
    }

    function unlock(uint256 id) external {
        uint256 c = book.lockCount();
        if (c == 0) return;
        try book.unlock(1 + id % c) {} catch {}
    }

    function thaw(uint256 id) external {
        uint256 c = book.freezeCount();
        if (c == 0) return;
        try book.thaw(1 + id % c) {} catch {}
    }

    function silent(uint256 mode) external {
        mode %= 4;
        bytes memory data;
        address to = address(book);
        if (mode == 0) {
            to = address(tok);
            data = abi.encodeCall(MockERC20.transferFrom, (V, actors[0], 1));
        } else if (mode == 1) {
            data = abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, V, vm.getBlockTimestamp() + 400 days, postedOf(book)));
        } else if (mode == 2) {
            to = address(co);
            data = abi.encodeCall(Chelek.transferSeatsFrom, (V, actors[0], 1));
        } else {
            address[] memory none = new address[](0);
            uint256[] memory ids = new uint256[](1);
            ids[0] = 1;
            data = abi.encodeCall(ChelekBook.sell, (address(tok), 1, 0, none, ids, actors[0]));
        }
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(to, 0, data);
        vm.prank(actors[0]);
        try co.propose(0, calls, address(0), 0, new Chelek.Issue[](0), 0) returns (uint256 id) {
            pids.push(id);
        } catch {}
    }

    function execute(uint256 pi) external {
        if (pids.length == 0) return;
        try co.executeProposal(pids[pi % pids.length]) {} catch {}
    }

    /// The operator's move straight at the company, a victim as `from`.
    function direct(uint256 a, uint256 n) external {
        _call(_who(a), address(co), abi.encodeCall(Chelek.transferSeatsFrom, (V, _who(a), bound(n, 1, 2))));
    }

    function passSeat(uint256 a, uint256 b) external {
        address from = _who(a);
        address to = _who(b);
        if (from == to || co.seatsOf(from) == 0) return;
        _call(from, address(co), abi.encodeCall(Chelek.transferSeats, (to, 1)));
    }

    function warp(uint256 dt) external {
        vm.warp(block.timestamp + bound(dt, 1, 4000));
        vm.roll(block.number + bound(dt, 1, 10));
    }

    /// The honest flow, interleaved: a live subscription with no signers gets
    /// A's proposal of exactly the minting it asks for, as the next proposal
    /// posted after it, A's and B's affirmations, and, while that minting is
    /// still the last proposal posted and once it may fire, the book's
    /// `mint`. The newest subscriptions are served in that order first; else
    /// a subscription at random gets its minting or its `mint`, which the
    /// book may refuse.
    function cycle(uint256 li) external {
        uint256 c = book.lockCount();
        if (c == 0) return;
        uint256 n = co.proposalCount();
        for (uint256 lid = c; lid != 0 && lid + 8 > c; lid--) {
            (,,,,, address[] memory s_,, bool live_,) = book.lockOf(lid);
            (,, uint256 b_, uint256 posted) = book.termsOf(lid);
            if (!live_ || b_ != 0 || s_.length != 0) continue;
            if (mintingOf[lid] == 0 && posted == n + 1) return _cycle(lid);
            if (mintingOf[lid] == n) {
                uint256 d = _deadlineOf(n - 1);
                if (block.timestamp <= d) vm.warp(d + 1);
                return _cycle(lid);
            }
        }
        _cycle(1 + li % c);
    }

    function _deadlineOf(uint256 pid) internal view returns (uint256 d) {
        (,,, d,,,,,,,) = co.proposalOf(pid);
    }

    function _cycle(uint256 lid) internal {
        (,,,, bytes32 deal, address[] memory signers,, bool live,) = book.lockOf(lid);
        (uint256 seats, address buyer, uint256 bidId,) = book.termsOf(lid);
        if (!live || bidId != 0 || signers.length != 0) return;
        uint256 pid1 = mintingOf[lid];
        if (pid1 == 0) {
            Chelek.Issue[] memory issue = new Chelek.Issue[](1);
            issue[0] = Chelek.Issue(buyer, address(book), seats, 0);
            Chelek.Call[] memory calls = new Chelek.Call[](1);
            calls[0] = Chelek.Call(
                address(book), 0, abi.encodeCall(ChelekBook.note, (deal, new address[](0), block.timestamp + 30_000))
            );
            vm.prank(A);
            try co.propose(0, calls, address(tok), 0, issue, 0) returns (uint256 id) {
                pids.push(id);
                mintingOf[lid] = id + 1;
                vm.prank(A);
                co.affirm(id);
                vm.prank(B);
                co.affirm(id);
            } catch (bytes memory e) {
                lastErr = e;
            }
            return;
        }
        try book.mint(pid1 - 1, new bytes[](0)) {
            minted++;
        } catch (bytes memory e) {
            lastErr = e;
        }
    }

    bytes public lastErr;
}

/// VULN round 2, the victims' invariant: whatever the attackers' hands do,
/// an account that approved the book for its tokens without limit and for
/// its seats without limit, and a company whose wallet left the book a
/// standing allowance, lose nothing; and the book holds exactly what its
/// views owe.
contract Vuln2Victims is VulnBase {
    VictimHandler internal h;
    address internal V = address(0x7171);
    uint256 internal v0;
    uint256 internal pw0;
    uint256 internal pwAllow;

    function setUp() public {
        setUpVuln();
        // V: two seats, every token and every seat approved to the book, no bid of its own
        vm.prank(A);
        co.transferSeats(V, 2);
        admit(co, V);
        give(tok, V, address(book), 1e24);
        vm.prank(V);
        co.approveSeats(address(book), type(uint256).max);
        // P: two seats at `co`, its wallet's allowance to the book left standing
        vm.prank(A);
        co.transferSeats(address(P), 2);
        passAtP(oneCall(address(pw), abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 1e21))));
        // the attackers: E1 a holder of one seat, E2, E3, and a contract with a wallet of its own
        OwnWallet m = new OwnWallet();
        address mw = m.make(address(walletLogic));
        m.admit(co);
        tok.mint(mw, 1e24);
        m.allow(mw, address(tok), address(book), type(uint256).max);
        tok.mint(address(m), 1e24);
        m.callAny(address(tok), abi.encodeCall(MockERC20.approve, (address(book), type(uint256).max)));
        address[3] memory es = [address(0xE1), address(0xE2), address(0xE3)];
        for (uint256 i = 0; i < 3; i++) {
            admit(co, es[i]);
            give(tok, es[i], address(book), 1e24);
        }
        vm.prank(A);
        co.transferSeats(es[0], 1);
        h = new VictimHandler(book, co, tok, V, address(pw), A, B, C, m, mw);
        v0 = tok.balanceOf(V);
        pw0 = tok.balanceOf(address(pw));
        pwAllow = tok.allowance(address(pw), address(book));
        targetContract(address(h));
    }

    function invariant_v2v_theVictimsLoseNothing() public view {
        assertEq(tok.balanceOf(V), v0, "V's tokens");
        assertEq(co.seatsOf(V), 2, "V's seats");
        assertEq(co.seatAllowance(V, address(book)), type(uint256).max, "V's seat allowance");
        assertEq(tok.balanceOf(address(pw)), pw0, "P's wallet");
        assertEq(tok.allowance(address(pw), address(book)), pwAllow, "P's wallet's allowance");
        assertEq(co.seatsOf(address(P)), 2, "P's seats");
    }

    function invariant_v2v_theBookHoldsWhatItOwes() public view {
        assertEq(tok.balanceOf(address(book)), owed(), "escrow");
    }

    /// A pinned long play, with the counts it reached.
    function test_v2v_aLongPlay() public {
        uint256 s = 7;
        for (uint256 i = 0; i < 1500; i++) {
            uint256 r = uint256(keccak256(abi.encode(s, i)));
            uint256 k = r % 20;
            uint256 x = r >> 8;
            uint256 y = r >> 72;
            if (k == 0 || k == 1) h.bid(x, y, x >> 3, y >> 3, x >> 40);
            else if (k == 2) h.bidAcross(x, y, x >> 3, y >> 3, x >> 40);
            else if (k == 3 || k == 4) h.subscribe(x, y, x >> 5, x >> 11, y >> 7);
            else if (k == 5) h.sell(x, y, x >> 9);
            else if (k == 6) h.sellAcross(x, y, x >> 9);
            else if (k == 7) h.withdraw(x);
            else if (k == 8) h.unlock(x);
            else if (k == 9) h.thaw(x);
            else if (k == 10) h.silent(x);
            else if (k == 11) h.execute(x);
            else if (k == 12) h.direct(x, y);
            else if (k == 13) h.passSeat(x, y);
            else if (k >= 14 && k <= 17) h.cycle(x);
            else h.warp(x);
            if (i % 50 == 49) {
                invariant_v2v_theVictimsLoseNothing();
                invariant_v2v_theBookHoldsWhatItOwes();
            }
        }
        invariant_v2v_theVictimsLoseNothing();
        invariant_v2v_theBookHoldsWhatItOwes();
        emit log_named_uint("subscriptions", h.subscriptions());
        emit log_named_bytes("last error", h.lastErr());
        emit log_named_uint("minted", h.minted());
        assertGt(h.minted(), 0, "no minting reached");
        assertGt(h.sold(), 0, "no sale reached");
        emit log_named_uint("seats sold", h.sold());
    }
}
