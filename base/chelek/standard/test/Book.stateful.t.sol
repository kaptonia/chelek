// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {BookBase, ProposalsRead} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// Random plays over one book: bids with no signers lapsing at random
/// seconds, sales, withdrawals, subscriptions with no signers and their
/// return, objections, proposals posted under standing orders (freeing
/// those that name fewer at once), a table that grows by one of them, and
/// tokens sent to the book past every entry. It keeps
/// the ghosts the invariants read.
contract BookHandler is Test, ProposalsRead {
    Chelek public co;
    ChelekBook public book;
    MockERC20 public tok;
    address[] public actors; // the first three hold the company's seats

    uint256 public donated; // sent to the book past every entry
    uint256 public paidIn; // pulled by the book, by its own events' arithmetic
    uint256 public paidOut; // sent by the book to payers and sellers
    mapping(address => uint256) public inOf; // by payer
    mapping(address => uint256) public backOf; // withdrawals and returned subscriptions, by payer
    uint256 public nFilled;
    uint256 public nWithdrawn;
    uint256 public nWithdrawnEarly; // before the bid's last second, past the proposals it names
    uint256 public nUnlocked;
    uint256 public nUnlockedEarly; // before the subscription's last second, past the proposals it names
    uint256 public nPosted; // proposals posted that move no seat
    uint256 public nVoidPassed; // void bids among a sale's candidates, passed over

    constructor(Chelek co_, ChelekBook book_, MockERC20 tok_, address[] memory actors_) {
        co = co_;
        book = book_;
        tok = tok_;
        actors = actors_;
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

    // ---- standing bids ----

    function bid(uint256 who, uint256 price, uint256 seats) external {
        address w = _a(who);
        price = bound(price, 1, 1000);
        seats = bound(seats, 1, 6);
        uint256 before = _held();
        // the count its bidder read, now and then one above it
        uint256 posted = postedOf(book) + ((who >> 40) % 4 == 0 ? 1 : 0);
        vm.prank(w);
        try book.bid(address(tok), price, seats, w, block.timestamp + 1 + (who >> 8) % 3000, posted) {
            assertEq(_held(), before + price * seats);
            paidIn += price * seats;
            inOf[w] += price * seats;
        } catch {}
    }

    function sell(uint256 who, uint256 n, uint256 minPrice, uint256 seed, bool directed) external {
        address seller = actors[who % 3];
        uint256 nb = book.bidCount();
        if (nb == 0) return;
        n = bound(n, 1, 4);
        uint256[] memory ids = new uint256[](5);
        for (uint256 i = 0; i < 5; i++) {
            ids[i] = 1 + (uint256(keccak256(abi.encode(seed, i))) % nb);
        }
        address[] memory buyers = new address[](directed ? 2 : 0);
        if (directed) {
            buyers[0] = _a(seed >> 8);
            buyers[1] = _a(seed >> 16);
        }
        vm.prank(seller);
        co.approveSeats(address(book), n);
        uint256[] memory left = new uint256[](5);
        bool[] memory void = new bool[](5);
        uint256 count = co.proposalCount();
        for (uint256 i = 0; i < 5; i++) {
            uint256 posted;
            (,,,, left[i],, posted) = book.bidOf(ids[i]);
            void[i] = count > posted;
        }
        uint256 before = _held();
        uint256 seatsBefore = co.seatsOf(seller);
        address to = address(uint160(0xC0000 + who % 3));
        uint256 toBefore = tok.balanceOf(to);
        vm.prank(seller);
        try book.sell(address(tok), n, minPrice % 600, buyers, ids, to) returns (uint256 sold, uint256 proceeds) {
            assertGt(sold, 0);
            assertLe(sold, n);
            assertEq(co.seatsOf(seller), seatsBefore - sold);
            assertEq(_held(), before - proceeds);
            assertEq(tok.balanceOf(to), toBefore + proceeds);
            assertGe(proceeds, sold * (minPrice % 600));
            for (uint256 i = 0; i < 5; i++) {
                (,,,, uint256 left1,,) = book.bidOf(ids[i]);
                if (void[i] && left[i] != 0) {
                    assertEq(left1, left[i], "a bid past the proposals it names sold into");
                    nVoidPassed++;
                }
            }
            paidOut += proceeds;
            nFilled++;
        } catch {
            assertEq(co.seatsOf(seller), seatsBefore);
        }
        vm.prank(seller);
        co.approveSeats(address(book), 0);
    }

    function withdraw(uint256 seed) external {
        uint256 nb = book.bidCount();
        if (nb == 0) return;
        uint256 id = 1 + (seed % nb);
        (, address payer,, uint256 price, uint256 seats, uint256 until, uint256 posted) = book.bidOf(id);
        uint256 before = _held();
        try book.withdraw(id) {
            bool early = block.timestamp <= until;
            if (early) assertGt(co.proposalCount(), posted, "early only past the proposals it names");
            assertEq(_held(), before - price * seats);
            paidOut += price * seats;
            backOf[payer] += price * seats;
            nWithdrawn++;
            if (early) nWithdrawnEarly++;
        } catch {}
    }

    // ---- subscriptions with no signers ----

    function subscribe(uint256 who, uint256 price, uint256 seats) external {
        address w = _a(who);
        price = bound(price, 1, 1000);
        seats = bound(seats, 1, 4);
        uint256 before = _held();
        vm.prank(w);
        try book.subscribe(address(tok), price, seats, w, block.timestamp + 1 + (who >> 8) % 3000, postedOf(book) + 1) {
            assertEq(_held(), before + price * seats);
            paidIn += price * seats;
            inOf[w] += price * seats;
        } catch {}
    }

    function unlock(uint256 seed) external {
        uint256 nl = book.lockCount();
        if (nl == 0) return;
        uint256 id = 1 + (seed % nl);
        (address payer,, uint256 amount,,,, uint256 until,,) = book.lockOf(id);
        (,,, uint256 posted) = book.termsOf(id);
        uint256 before = _held();
        try book.unlock(id) {
            bool early = block.timestamp <= until;
            if (early) assertGt(co.proposalCount(), posted, "early only past the proposals it names");
            assertEq(_held(), before - amount);
            paidOut += amount;
            backOf[payer] += amount;
            nUnlocked++;
            if (early) nUnlockedEarly++;
        } catch {}
    }

    function warp(uint16 secs) external {
        vm.warp(block.timestamp + secs);
    }

    function object(uint256 seed) external {
        uint256 n = co.proposalCount();
        if (n == 0) return;
        address h0 = co.holders()[0];
        vm.prank(h0);
        try co.object(seed % n) {} catch {}
    }

    /// A holder posts a proposal that moves no seat: every order with no
    /// signers that names fewer proposals is void and its money free.
    function post(uint256 who) external {
        address h0 = co.holders()[who % co.holders().length];
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(address(tok), 0, abi.encodeWithSignature("balanceOf(address)", h0));
        vm.prank(h0);
        co.propose(0, calls, address(0), 0, new Chelek.Issue[](0), 0);
        nPosted++;
    }

    /// The table grows by one seat, by a gift every holder affirms: a
    /// proposal posted, so every order with no signers that names fewer is
    /// void and its money free.
    function grow(uint256 who) external {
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
}

contract BookStateful is BookBase {
    BookHandler internal h;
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
            admit(co, actors[i]); // the three holders bid too, each funding itself
            if (tok.balanceOf(actors[i]) == 0) give(tok, actors[i], address(book), 1e30);
        }
        h = new BookHandler(co, book, tok, actors);
        targetContract(address(h));
        bytes4[] memory sel = new bytes4[](10);
        sel[0] = h.bid.selector;
        sel[1] = h.sell.selector;
        sel[2] = h.withdraw.selector;
        sel[3] = h.subscribe.selector;
        sel[4] = h.unlock.selector;
        sel[5] = h.warp.selector;
        sel[6] = h.object.selector;
        sel[7] = h.grow.selector;
        sel[8] = h.donate.selector;
        sel[9] = h.post.selector;
        targetSelector(FuzzSelector({addr: address(h), selectors: sel}));
    }

    /// The account: the book holds exactly what its standing bids escrow,
    /// what its live locks hold, and what was sent to it past every entry.
    function invariant_account() public view {
        assertEq(tok.balanceOf(address(book)), owed() + h.donated());
        assertEq(tok.balanceOf(address(book)), h.paidIn() + h.donated() - h.paidOut());
    }

    /// Nothing goes back twice, and nothing goes back to anyone but the payer it came from.
    function invariant_backToThePayerAtMostWhatCameIn() public view {
        for (uint256 i = 0; i < actors.length; i++) {
            assertLe(h.backOf(actors[i]), h.inOf(actors[i]));
        }
    }

    /// The registry: the seats the company counts are the seats its holders hold.
    function invariant_seats() public view {
        address[] memory hs = co.holders();
        uint256 sum;
        for (uint256 i = 0; i < hs.length; i++) {
            sum += co.seatsOf(hs[i]);
        }
        assertEq(sum, co.seatCount());
    }

    function _play(uint256 seed, uint256 steps) internal {
        vm.pauseGasMetering(); // a long play's reads outrun one block's gas; the gas is not what is measured here
        for (uint256 i = 0; i < steps; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, i)));
            uint256 r2 = uint256(keccak256(abi.encode(r)));
            uint8[20] memory slots = [0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 5, 6, 8, 8];
            uint256 a = slots[r % 20];
            if (r % 97 == 0) a = 7;
            if (a == 0) h.bid(r2, r2 >> 8, r2 >> 16);
            else if (a == 1) h.sell(r2, r2 >> 8, r2 >> 16, r2 >> 32, r2 >> 100 & 3 == 0);
            else if (a == 2) h.withdraw(r2);
            else if (a == 3) h.subscribe(r2, r2 >> 8, r2 >> 16);
            else if (a == 4) h.unlock(r2);
            else if (a == 5) h.warp(uint16(r2 % 350));
            else if (a == 6) {
                if (r2 & 7 == 0) h.object(r2 >> 8);
                else if (r2 & 7 == 1) h.post(r2 >> 8);
            } else if (a == 7) h.grow(r2);
            else h.donate(uint64(r2 % 1e12));
            if (i % 40 == 39) {
                invariant_account();
                invariant_backToThePayerAtMostWhatCameIn();
                invariant_seats();
            }
        }
        invariant_account();
        invariant_backToThePayerAtMostWhatCameIn();
        invariant_seats();
    }

    function test_longPlay_seed1() public {
        _play(1, 2500);
        _coverage();
    }

    function test_longPlay_seed2() public {
        _play(2, 2500);
        _coverage();
    }

    function test_longPlay_seed3() public {
        _play(3, 2500);
        _coverage();
    }

    function testFuzz_play(uint256 seed) public {
        _play(seed, 120);
    }

    function _coverage() internal view {
        assertGt(h.nFilled(), 0, "no sale");
        assertGt(h.nWithdrawn(), 0, "no withdrawal");
        assertGt(h.nWithdrawnEarly(), 0, "no withdrawal past the proposals a bid names");
        assertGt(h.nUnlocked(), 0, "no subscription back");
        assertGt(h.nUnlockedEarly(), 0, "no subscription back past the proposals it names");
        assertGt(h.nPosted(), 0, "no proposal that moves no seat");
        assertGt(h.nVoidPassed(), 0, "no void bid passed over by a sale");
    }
}
