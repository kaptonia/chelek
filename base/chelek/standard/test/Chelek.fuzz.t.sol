// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekClock} from "../src/ChelekClock.sol";
import {MockERC20} from "./MockERC20.sol";

/// The schedule calculator's pure arithmetic, exposed.
contract ChelekMath is ChelekClock {
    function popcount(uint256 x) external pure returns (uint256) {
        return _popcount(x);
    }

    function log2(uint256 x) external pure returns (uint256) {
        return _log2(x);
    }
}

/// Stateless fuzzing of the arithmetic and the gate: the attribution's dust
/// bound at any seat count, the retention's cap per period, the pre-booking's
/// decoding under dirty words and trailing bytes, the walk's order properties
/// under random schedules, the structural detector over all selectors, the
/// founding's proof against every one-field mutation, the exact pull of a
/// contribution, the registry under random transfers, the seat universe's
/// edge, and a claim in slices against the claim whole.
contract ChelekFuzz is ChelekBase {
    uint256 internal constant SCALE = 1 << 40;
    uint256 internal constant MAX_SEATS = (1 << 64) - 1;
    uint256 internal constant MAX_ARRIVAL = 1 << 96;
    uint256 internal nonce;
    ChelekMath internal math;

    function setUp() public {
        setUpBase();
        vm.chainId(1);
        math = new ChelekMath();
    }

    function _charter(uint256 s1, uint256 s2, uint256 s3) internal returns (CharterValues memory c) {
        c = _charterN(nonce++, s1, s2, s3);
    }

    function _charterN(uint256 n, uint256 s1, uint256 s2, uint256 s3) internal view returns (CharterValues memory c) {
        c = defaultCharter();
        c.charterHash = keccak256(abi.encode("fuzz", n));
        c.holders = new Chelek.Holder[](3);
        c.holders[0] = Chelek.Holder(A, s1);
        c.holders[1] = Chelek.Holder(B, s2);
        c.holders[2] = Chelek.Holder(C, s3);
        c.seats = s1 + s2 + s3;
    }

    function _foundThree(uint256 s1, uint256 s2, uint256 s3) internal returns (Chelek co) {
        co = foundCompany(_charter(s1, s2, s3));
        bind(co, A, FA);
        bind(co, B, FB);
        bind(co, C, FC);
    }

    function _affirmAB(Chelek co, uint256 id) internal {
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
    }

    function _randomMask(bytes32 seed, uint256 density) internal pure returns (uint256[40] memory m) {
        for (uint256 k = 0; k < 40; k++) {
            uint256 r = uint256(keccak256(abi.encode(seed, k)));
            uint256 word;
            for (uint256 b = 0; b < 256; b++) {
                if ((uint256(keccak256(abi.encode(r, b))) & 255) < density) word |= uint256(1) << b;
            }
            m[k] = word;
        }
        m[39] &= (uint256(1) << 96) - 1;
        if (m[0] == 0 && m[1] == 0) m[0] = 1;
    }

    // ------------------------------------------------------------------
    // arithmetic
    // ------------------------------------------------------------------

    function testFuzz_popcount(uint256 x) public view {
        uint256 n;
        uint256 y = x;
        while (y != 0) {
            n += y & 1;
            y >>= 1;
        }
        assertEq(math.popcount(x), n);
    }

    function testFuzz_log2(uint256 x) public view {
        x = bound(x, 1, type(uint256).max);
        uint256 r = math.log2(x);
        assertTrue((uint256(1) << r) <= x);
        assertTrue(r == 255 || x < (uint256(1) << (r + 1)));
    }

    /// At any seat count up to the universe and any arrivals up to the part
    /// size, what the claims leave in the ledger is under one unit per holder
    /// plus bookings x seats / 2^40, and each holder's claim is its share to
    /// within that dust.
    function testFuzz_attributionDustBound(uint64 s1, uint64 s2, uint64 s3, uint96[6] memory arrivals) public {
        s1 = uint64(bound(s1, 1, uint64(1) << 62));
        s2 = uint64(bound(s2, 1, uint64(1) << 62));
        s3 = uint64(bound(s3, 1, uint64(1) << 62));
        Chelek co = _foundThree(s1, s2, s3);
        uint256 n = uint256(s1) + s2 + s3;
        uint256 total;
        uint256 bookings;
        for (uint256 i = 0; i < 6; i++) {
            if (arrivals[i] == 0) continue;
            tok.mint(co.ledger(), arrivals[i]);
            co.book(address(tok));
            total += arrivals[i];
            bookings++;
        }
        assertEq(co.owed(address(tok)), total);
        co.withdrawFor(A, address(tok));
        co.withdrawFor(B, address(tok));
        co.withdrawFor(C, address(tok));
        uint256 dust = 3 + 1 + bookings * n / SCALE;
        assertLe(co.owed(address(tok)), dust);
        assertEq(tok.balanceOf(co.ledger()), co.owed(address(tok)));
        uint256[3] memory seats = [uint256(s1), s2, s3];
        address[3] memory to = [FA, FB, FC];
        for (uint256 i = 0; i < 3; i++) {
            uint256 expect = total * seats[i] / n;
            uint256 got = tok.balanceOf(to[i]);
            assertLe(got, expect + 1);
            assertLe(expect - (got > expect ? expect : got), dust);
        }
    }

    /// The retention takes at most bps of every arrival and, capped, at most
    /// the cap in any period; what it takes is what crosses to the wallet.
    function testFuzz_retentionCapPerPeriod(
        uint16 bps,
        uint128 cap,
        uint32 period,
        uint96[5] memory arrivals,
        uint32[5] memory gaps
    ) public {
        bps = uint16(bound(bps, 0, 10000));
        period = uint32(bound(period, 1, 7 days));
        Chelek co = _foundThree(10, 6, 4);
        uint256 id = post(
            co, A, oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), bps, uint256(cap), period)))
        );
        _affirmAB(co, id);
        warpPast(co, id);
        co.executeProposal(id);
        // read through the contract, not `block.timestamp`: under via-ir the
        // compiler may re-read TIMESTAMP after a warp
        (,,, uint64 start,) = co.retention(address(tok));
        address w = co.wallet();
        uint256 totalRetained;
        uint256 seenPeriods;
        uint256 lastPeriod = type(uint256).max;
        for (uint256 i = 0; i < 5; i++) {
            vm.warp(vm.getBlockTimestamp() + bound(gaps[i], 0, 30 days));
            uint256 a = arrivals[i];
            if (a == 0) continue;
            tok.mint(co.ledger(), a);
            uint256 wBefore = tok.balanceOf(w);
            uint256 owedBefore = co.owed(address(tok));
            co.book(address(tok));
            uint256 r = tok.balanceOf(w) - wBefore;
            assertLe(r, a * bps / 10000);
            assertEq(co.owed(address(tok)) - owedBefore, a - r);
            (,,,, uint256 retained) = co.retention(address(tok));
            if (cap != 0) {
                assertLe(r, cap);
                assertLe(retained, cap);
                uint256 p = (vm.getBlockTimestamp() - start) / period;
                if (p != lastPeriod) {
                    seenPeriods++;
                    lastPeriod = p;
                }
            }
            totalRetained += r;
        }
        if (cap != 0) assertLe(totalRetained, uint256(cap) * seenPeriods);
    }

    /// The pre-booking of a spend reads the token from the first word of a
    /// `pay` to the wallet: a clean word books it before the call, a word with
    /// dirty high bits kills the call (the wallet's decoder refuses it) and
    /// nothing of the booking survives, and trailing bytes change nothing.
    function testFuzz_prebookDecoding(uint96 dirty, bool second, uint8 tailLen, bytes32 tailSeed) public {
        Chelek co = _foundThree(10, 6, 4);
        MockERC20 other = new MockERC20();
        MockERC20 t = second ? other : tok;
        MockERC20 u = second ? tok : other;
        t.mint(co.ledger(), 1000);
        u.mint(co.ledger(), 1000);
        bytes memory tail = new bytes(tailLen % 65);
        for (uint256 i = 0; i < tail.length; i++) {
            tail[i] = bytes1(uint8(uint256(keccak256(abi.encode(tailSeed, i)))));
        }
        uint256 word = (uint256(dirty) << 160) | uint256(uint160(address(t)));
        bytes memory data = abi.encodePacked(
            ChelekWallet.pay.selector, word, uint256(uint160(address(0xCAFE))), uint256(0), tail
        );
        uint256 id = post(co, A, oneCall(co.wallet(), data));
        warpPast(co, id);
        if (dirty != 0) {
            vm.expectRevert();
            co.executeProposal(id);
            assertEq(co.bookingCount(address(t)), 0);
            assertEq(co.owed(address(t)), 0);
            return;
        }
        co.executeProposal(id);
        assertEq(co.bookingCount(address(t)), 1);
        assertEq(co.owed(address(t)), 1000);
        assertEq(co.bookingCount(address(u)), 0);
    }

    /// Under a random schedule the walk is strictly forward, lands at the end
    /// of a watched second, is at least the window in calendar time, grows
    /// with the window, and serves `attentionDeadline` from now.
    function testFuzz_walkOrder(bytes32 seed, uint8 density, uint32 t0, uint32 w1, uint32 w2, uint16 offset) public {
        density = uint8(bound(density, 1, 255));
        offset = uint16(bound(offset, 0, 10079));
        w1 = uint32(bound(w1, 1, 1 << 20));
        w2 = uint32(bound(w2, 1, 1 << 20));
        if (w1 > w2) (w1, w2) = (w2, w1);
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256(abi.encode("walk", nonce++));
        c.window = 1;
        c.offset = offset;
        c.mask = _randomMask(seed, density);
        c.holders = new Chelek.Holder[](1);
        c.holders[0] = Chelek.Holder(A, 1);
        c.seats = 1;
        Chelek co = foundCompany(c);
        uint256 from = MONDAY + uint256(t0);
        (uint256 d1, uint256 e1) = co.walk(from, w1);
        (uint256 d2,) = co.walk(from, w2);
        assertGt(d1, from);
        assertGt(e1, d1);
        assertGe(d1 - from, w1);
        assertGe(e1 - d1, w1);
        assertLe(d1, d2);
        uint256 minute = ((d1 - 1) / 60 + offset + 4320) % 10080;
        assertEq((c.mask[minute >> 8] >> (minute & 255)) & 1, 1);
        vm.warp(from);
        (uint256 ad, uint256 ae) = co.attentionDeadline(w1);
        assertEq(ad, d1);
        assertEq(ae, e1);
    }

    /// The structural detector over every selector: a call is structural
    /// exactly when its first four bytes are one of the thirteen (proposal/1
    /// s4.2: the nine of the table and its wallet, and the succession book's
    /// `declare` and `accede` and the copies book's `record` and `strike`),
    /// whatever the target and whatever follows.
    function testFuzz_structuralDetector(bytes4 sel, bytes memory tail, uint160 to) public {
        to = uint160(bound(to, 1, type(uint160).max));
        Chelek co = _foundThree(10, 6, 4);
        bool expect = sel == Chelek.setSchedule.selector || sel == Chelek.setSuccessor.selector
            || sel == Chelek.appoint.selector || sel == Chelek.affirm.selector || sel == Chelek.transferSeats.selector
            || sel == Chelek.approveSeats.selector || sel == Chelek.bindWallet.selector
            || sel == Chelek.setRetention.selector || sel == ChelekWallet.allow.selector
            || sel == bytes4(keccak256("declare(address)")) || sel == bytes4(keccak256("accede(address)"))
            || sel == bytes4(keccak256("record(uint256,address)")) || sel == bytes4(keccak256("strike(uint256)"));
        uint256 id = post(co, A, oneCall(address(to), abi.encodePacked(sel, tail)));
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertEq(structural, expect);
    }

    /// Any one field of the charter's values changed, the founding at the
    /// original address is refused: the address proves every value.
    function testFuzz_foundRefusesAnyMutation(uint8 field, uint256 v, uint8 k) public {
        uint256 n0 = nonce;
        CharterValues memory c = _charter(10, 6, 4);
        address at = companyAddress(c);
        deployThrough(foundingSalt(c), proxyInitcode(address(logic)));
        CharterValues memory m = _charterN(n0, 10, 6, 4); // a second copy, so the mutation leaves `c` whole
        field = field % 6;
        if (field == 0) {
            if (bytes32(v) == c.charterHash) return;
            m.charterHash = bytes32(v);
        } else if (field == 1) {
            uint256 w = bound(v, 1, (1 << 53) - 1);
            if (w == c.window) return;
            m.window = w;
        } else if (field == 2) {
            uint256 o = bound(v, 0, 10079);
            if (o == c.offset) return;
            m.offset = o;
        } else if (field == 3) {
            uint256 kk = k % 40;
            uint256 word = kk == 39 ? v & ((uint256(1) << 96) - 1) : v;
            if (word == c.mask[kk]) return;
            m.mask[kk] = word;
        } else if (field == 4) {
            address h = address(uint160(bound(v, 1, type(uint160).max)));
            if (h == A || h == B || h == C || h == at) return;
            m.holders = new Chelek.Holder[](3);
            m.holders[0] = Chelek.Holder(h, 10);
            m.holders[1] = Chelek.Holder(B, 6);
            m.holders[2] = Chelek.Holder(C, 4);
        } else {
            uint256 s = bound(v, 1, 1 << 40);
            if (s == 10) return;
            m.holders = new Chelek.Holder[](3);
            m.holders[0] = Chelek.Holder(A, s);
            m.holders[1] = Chelek.Holder(B, 6);
            m.holders[2] = Chelek.Holder(C, 4);
            m.seats = s + 10;
        }
        vm.expectRevert(Chelek.WrongAddress.selector);
        Chelek(at).found(m.charterHash, m.seats, m.window, m.offset, m.mask, m.holders);
        Chelek(at).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        assertEq(Chelek(at).seatCount(), 20);
    }

    /// A contribution pulls exactly share x seats from every wallet, whatever the seats and the share.
    function testFuzz_contributionExact(uint32 s1, uint32 s2, uint32 s3, uint64 share) public {
        s1 = uint32(bound(s1, 1, type(uint32).max));
        s2 = uint32(bound(s2, 1, type(uint32).max));
        s3 = uint32(bound(s3, 1, type(uint32).max));
        share = uint64(bound(share, 1, type(uint64).max));
        Chelek co = _foundThree(s1, s2, s3);
        uint256[3] memory seats = [uint256(s1), s2, s3];
        address[3] memory fw = [FA, FB, FC];
        for (uint256 i = 0; i < 3; i++) {
            fund(fw[i], uint256(share) * seats[i], address(co));
        }
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(tok), share, noIssue(), 0);
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(tok.balanceOf(co.wallet()), uint256(share) * (seats[0] + seats[1] + seats[2]));
        for (uint256 i = 0; i < 3; i++) {
            assertEq(tok.balanceOf(fw[i]), 0);
        }
    }

    /// The registry under forty random transfers among six addresses: the sum,
    /// the list without duplicates, and `holds` as the seats say.
    function testFuzz_registryUnderTransfers(uint256 seed) public {
        Chelek co = _foundThree(10, 6, 4);
        address[6] memory who = [A, B, C, address(0xD), address(0xE), address(0xF)];
        for (uint256 step = 0; step < 40; step++) {
            uint256 r = uint256(keccak256(abi.encode(seed, step)));
            address f = who[r % 6];
            address t = who[(r >> 8) % 6];
            uint256 have = co.seatsOf(f);
            if (have == 0 || f == t) continue;
            uint256 n = 1 + (r >> 16) % have;
            vm.prank(f);
            co.transferSeats(t, n);
            address[] memory hs = co.holders();
            uint256 sum;
            for (uint256 i = 0; i < hs.length; i++) {
                assertTrue(co.holds(hs[i]));
                sum += co.seatsOf(hs[i]);
                for (uint256 j = 0; j < i; j++) {
                    assertTrue(hs[i] != hs[j]);
                }
            }
            assertEq(sum, 20);
            assertEq(co.seatCount(), 20);
            for (uint256 i = 0; i < 6; i++) {
                assertEq(co.holds(who[i]), co.seatsOf(who[i]) != 0);
            }
        }
    }

    /// The seat universe: an issue reaching 2^64 - 1 passes, one seat more is refused.
    function testFuzz_seatUniverseEdge(uint64 extra) public {
        Chelek co = _foundThree(10, 6, 4);
        uint256 n = MAX_SEATS - 20 + uint256(extra);
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(address(0xD), address(0xD), n, 0); // a gift: its payer writes its holder
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(tok), 0, issue, 0);
        _affirmAB(co, id);
        warpPast(co, id);
        if (extra != 0) {
            vm.expectRevert(Chelek.BadSeats.selector);
            co.executeProposal(id);
            assertEq(co.seatCount(), 20);
            return;
        }
        co.executeProposal(id);
        assertEq(co.seatCount(), MAX_SEATS);
        // an arrival at the full universe: the dust is under 2^24 units, the rest attributed
        tok.mint(co.ledger(), 1e18);
        co.book(address(tok));
        uint256 sum = co.attributed(address(0xD), address(tok)) + co.attributed(A, address(tok))
            + co.attributed(B, address(tok)) + co.attributed(C, address(tok));
        assertLe(1e18 - sum, (1 << 24) + 4);
    }

    /// A claim taken in slices of any size, across transfers interleaved with
    /// bookings, pays what the claim whole would, short of at most one unit per slice.
    function testFuzz_slicesAgainstWhole(uint8 rounds, uint8 slice, uint96[4] memory arrivals, uint256 seed) public {
        rounds = uint8(bound(rounds, 1, 8));
        slice = uint8(bound(slice, 1, 4));
        Chelek co = _foundThree(10, 6, 4);
        for (uint256 i = 0; i < rounds; i++) {
            uint256 a = arrivals[i % 4];
            if (a != 0) {
                tok.mint(co.ledger(), a);
                co.book(address(tok));
            }
            uint256 r = uint256(keccak256(abi.encode(seed, i)));
            uint256 sa = co.seatsOf(A);
            uint256 sd = co.seatsOf(address(0xD));
            if (r & 1 == 1 && sa > 1) {
                vm.prank(A);
                co.transferSeats(address(0xD), 1 + (r >> 8) % (sa - 1));
            } else if (sd != 0) {
                vm.prank(address(0xD));
                co.transferSeats(A, sd);
            }
        }
        uint256 whole = co.attributed(A, address(tok));
        uint256 slices;
        while (co.attributed(A, address(tok)) != 0 && slices < 64) {
            co.withdrawUpTo(A, address(tok), slice);
            slices++;
        }
        uint256 paid = tok.balanceOf(FA);
        assertLe(paid, whole);
        assertLe(whole - paid, slices);
        assertEq(co.attributed(A, address(tok)), 0);
    }
}
