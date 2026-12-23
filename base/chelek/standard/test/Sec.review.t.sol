// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekLedger} from "../src/ChelekLedger.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {IChelekWallet} from "../src/interfaces.sol";
import {MockERC20} from "./MockERC20.sol";

/// A token whose `transfer`, `transferFrom` and `approve` each call out with
/// whatever it was armed with, at the n-th invocation of that function or at
/// every one, and keep every answer.
contract SecHook {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    bytes[] internal _onTransfer;
    bytes[] internal _onFrom;
    bytes[] internal _onApprove;
    address public target;
    uint256 public fireAt; // 0: every invocation; k: only the k-th of each function
    uint256 public nTransfer;
    uint256 public nFrom;
    uint256 public nApprove;
    bool[] public oks;
    bytes4[] public sels;

    function mint(address to, uint256 v) external {
        balanceOf[to] += v;
    }

    function arm(address t, bytes[] calldata onTransfer, bytes[] calldata onFrom, bytes[] calldata onApprove, uint256 k)
        external
    {
        target = t;
        delete _onTransfer;
        delete _onFrom;
        delete _onApprove;
        for (uint256 i = 0; i < onTransfer.length; i++) _onTransfer.push(onTransfer[i]);
        for (uint256 i = 0; i < onFrom.length; i++) _onFrom.push(onFrom[i]);
        for (uint256 i = 0; i < onApprove.length; i++) _onApprove.push(onApprove[i]);
        fireAt = k;
        nTransfer = 0;
        nFrom = 0;
        nApprove = 0;
        delete oks;
        delete sels;
    }

    function disarm() external {
        target = address(0);
    }

    function answers() external view returns (bool[] memory, bytes4[] memory) {
        return (oks, sels);
    }

    function exec(address t, bytes calldata d) external returns (bool ok, bytes memory ret) {
        (ok, ret) = t.call(d);
    }

    function _fire(bytes[] storage list, uint256 n) internal {
        if (target == address(0)) return;
        if (fireAt != 0 && n != fireAt) return;
        for (uint256 i = 0; i < list.length; i++) {
            (bool ok, bytes memory ret) = target.call(list[i]);
            oks.push(ok);
            sels.push(ret.length >= 4 ? bytes4(ret) : bytes4(0));
        }
    }

    function approve(address s, uint256 v) external returns (bool) {
        nApprove++;
        _fire(_onApprove, nApprove);
        allowance[msg.sender][s] = v;
        return true;
    }

    function transfer(address to, uint256 v) external returns (bool) {
        nTransfer++;
        _fire(_onTransfer, nTransfer);
        balanceOf[msg.sender] -= v;
        balanceOf[to] += v;
        return true;
    }

    function transferFrom(address from, address to, uint256 v) external returns (bool) {
        nFrom++;
        _fire(_onFrom, nFrom);
        uint256 a = allowance[from][msg.sender];
        require(a >= v, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - v;
        balanceOf[from] -= v;
        balanceOf[to] += v;
        return true;
    }
}

/// SEC seat, round 1: the line-by-line review's tests over the book and the
/// company's seat allowance (docs/chelek-standard-v1.md s5; docs/chelek-book-v1.md).
contract SecReview is BookBase {
    bytes4 internal constant REENTERED = bytes4(keccak256("Reentered()"));

    function setUp() public {
        setUpBook();
        vm.prank(A);
        co.approveSeats(address(book), 10);
    }

    // ================================================================ selectors

    /// The nine structural selectors are the values the standard document
    /// prints; `transferSeatsFrom` and every entry of the book are none of
    /// them; the book answers none of the selectors the company's organs and
    /// the company itself send out; and the company's functions the book
    /// calls exist under the selectors the book's interface spells.
    function test_sec_selectors() public pure {
        bytes4[9] memory nine = [
            Chelek.setSchedule.selector,
            Chelek.setSuccessor.selector,
            Chelek.appoint.selector,
            Chelek.setRetention.selector,
            Chelek.affirm.selector,
            Chelek.transferSeats.selector,
            Chelek.approveSeats.selector,
            Chelek.bindWallet.selector,
            IChelekWallet.allow.selector
        ];
        bytes4[9] memory printed = [
            bytes4(0x9ea9a718),
            0x10e5bff8,
            0x61eb4be8,
            0x4c358e55,
            0x77e54302,
            0xbcefb5a7,
            0x953155dc,
            0xfe67c6d7,
            0xa79fafa4
        ];
        for (uint256 i = 0; i < 9; i++) {
            assertEq(nine[i], printed[i]);
        }
        bytes4[17] memory bookEntries = [
            ChelekBook.open.selector,
            ChelekBook.init.selector,
            ChelekBook.bid.selector,
            ChelekBook.bidAcross.selector,
            ChelekBook.sell.selector,
            ChelekBook.sellAcross.selector,
            ChelekBook.withdraw.selector,
            ChelekBook.subscribe.selector,
            ChelekBook.collect.selector,
            ChelekBook.unlock.selector,
            ChelekBook.freeze.selector,
            ChelekBook.release.selector,
            ChelekBook.thaw.selector,
            ChelekBook.mint.selector,
            ChelekBook.note.selector,
            ChelekBook.receiptDigest.selector,
            Chelek.transferSeatsFrom.selector
        ];
        // what the company, the wallet and the ledger send to an address other than themselves
        bytes4[12] memory organCalls = [
            bytes4(keccak256("transfer(address,uint256)")),
            bytes4(keccak256("transferFrom(address,address,uint256)")),
            bytes4(keccak256("approve(address,uint256)")),
            bytes4(keccak256("balanceOf(address)")),
            bytes4(keccak256("acceptFunding(address)")),
            bytes4(keccak256("object(uint256)")),
            bytes4(keccak256("holds(address)")),
            bytes4(keccak256("init()")),
            bytes4(keccak256("pull(address,address,uint256)")),
            bytes4(keccak256("pay(address,address,uint256)")),
            bytes4(keccak256("company()")),
            bytes4(keccak256("book(address)"))
        ];
        for (uint256 i = 0; i < bookEntries.length; i++) {
            for (uint256 j = 0; j < 9; j++) {
                assertTrue(bookEntries[i] != nine[j]);
            }
            // `company()` is a book view too, and a view moves nothing; the writes answer none
            for (uint256 j = 0; j < organCalls.length; j++) {
                assertTrue(bookEntries[i] != organCalls[j]);
            }
        }
        assertEq(Chelek.transferSeatsFrom.selector, bytes4(0xcb98eab6));
    }

    /// A company's act carrying `transferSeatsFrom` reads silent; one carrying
    /// `approveSeats` reads structural, whatever the target.
    function test_sec_structuralReading_ofTheSeatAllowance() public {
        uint256 id = post(co, A, oneCall(address(0xBEEF), abi.encodeCall(Chelek.transferSeatsFrom, (A, X, 1))));
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertFalse(structural);
        id = post(co, A, oneCall(address(0xBEEF), abi.encodeCall(Chelek.approveSeats, (X, 1))));
        (,, structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural);
    }

    // ================================================================ logic and instance

    /// Immutables under delegatecall are the logic's; the book's storage and
    /// the logic's are apart; the logic's lock and binding stay zero.
    function test_sec_immutablesAndStorage() public {
        assertEq(book.LOGIC(), address(bookLogic));
        assertEq(book.BOOK_CODEHASH(), bookLogic.BOOK_CODEHASH());
        assertEq(address(book).codehash, bookLogic.BOOK_CODEHASH());
        assertEq(book.bookOf(address(co)), address(book));
        assertEq(book.COMPANY_LOGIC(), address(logic));
        assertEq(co.LOGIC(), address(logic));
        assertEq(co.PROXY_CODEHASH(), address(co).codehash);
        assertEq(co.WALLET_CODEHASH(), co.wallet().codehash);
        assertEq(co.LEDGER_CODEHASH(), co.ledger().codehash);
        Chelek c2 = foundCompany(allWeekCharter(keccak256("another")));
        bookLogic.open(address(c2));
        for (uint256 s = 0; s < 8; s++) {
            assertEq(vm.load(address(bookLogic), bytes32(s)), bytes32(0)); // the logic writes nothing of its own
        }
        assertEq(address(uint160(uint256(vm.load(address(book), bytes32(uint256(1)))))), address(co));
        assertEq(uint256(vm.load(address(book), bytes32(0))), 0); // the lock is down between calls
    }

    /// The wallet's and the ledger's logics answer `init` to anyone, once:
    /// whoever binds one reaches only what stands at the logic's own address.
    /// No company's organ is that address, and no organ is reachable by it.
    function test_sec_organLogics_initByAnyone_reachNothingOfAnyone() public {
        address eve = address(0xE7E);
        vm.prank(eve);
        walletLogic.init();
        assertEq(walletLogic.company(), eve);
        vm.expectRevert(ChelekWallet.Bound.selector);
        walletLogic.init();
        vm.prank(eve);
        ledgerLogic.init();
        assertEq(ledgerLogic.company(), eve);
        // what sits at the logic's own address is the binder's to move; nothing else is
        tok.mint(address(walletLogic), 7);
        vm.prank(eve);
        walletLogic.pay(address(tok), eve, 7);
        assertEq(tok.balanceOf(eve), 7);
        ChelekWallet w = ChelekWallet(co.wallet());
        vm.prank(eve);
        vm.expectRevert(ChelekWallet.NotCompany.selector);
        w.pay(address(tok), eve, 1);
        vm.expectRevert(ChelekWallet.Bound.selector);
        w.init();
        ChelekLedger l = ChelekLedger(co.ledger());
        vm.expectRevert(ChelekLedger.Bound.selector);
        l.init();
        // a company founded after the logics were bound is founded as before
        Chelek c3 = foundCompany(allWeekCharter(keccak256("after the logics were bound")));
        assertEq(ChelekWallet(c3.wallet()).company(), address(c3));
        assertEq(ChelekLedger(c3.ledger()).company(), address(c3));
        // the book's logic and the company's logic answer no binding
        vm.expectRevert(ChelekBook.NotLogic.selector);
        bookLogic.init(address(co));
    }

    // ================================================================ re-entry, every entry, every path

    function _bookEntries(address h) internal view returns (bytes[] memory t) {
        address[] memory none = new address[](0);
        uint256 u = vm.getBlockTimestamp() + 100;
        t = new bytes[](12);
        t[0] = abi.encodeCall(ChelekBook.bid, (h, 1, 1, h, u, postedOf(book)));
        t[1] = abi.encodeCall(ChelekBook.bidAcross, (h, 1, 1, h, none, u));
        t[2] = abi.encodeCall(ChelekBook.sell, (h, 1, 0, nobody(), one(1), h));
        t[3] = abi.encodeCall(ChelekBook.sellAcross, (1, 1, h, u));
        t[4] = abi.encodeCall(ChelekBook.withdraw, (1));
        t[5] = abi.encodeCall(ChelekBook.subscribe, (h, 1, 1, h, u, postedOf(book) + 1));
        t[6] = abi.encodeCall(ChelekBook.collect, (1, new bytes[](0)));
        t[7] = abi.encodeCall(ChelekBook.unlock, (1));
        t[8] = abi.encodeCall(ChelekBook.freeze, (bytes32(0), X, 1, none, u));
        t[9] = abi.encodeCall(ChelekBook.release, (1, new bytes[](0)));
        t[10] = abi.encodeCall(ChelekBook.thaw, (1));
        t[11] = abi.encodeCall(ChelekBook.mint, (1, new bytes[](0)));
    }

    function _companyEntries(uint256 pid) internal view returns (bytes[] memory t) {
        t = new bytes[](10);
        t[0] = abi.encodeCall(Chelek.transferSeatsFrom, (A, X, 1));
        t[1] = abi.encodeCall(Chelek.approveSeats, (X, 1));
        t[2] = abi.encodeCall(Chelek.consentIssue, (pid));
        t[3] = abi.encodeCall(Chelek.executeProposal, (pid));
        t[4] = abi.encodeCall(Chelek.transferSeats, (X, 1));
        t[5] = abi.encodeCall(Chelek.affirm, (pid));
        t[6] = abi.encodeCall(Chelek.object, (pid));
        t[7] = abi.encodeCall(Chelek.book, (address(tok)));
        t[8] = abi.encodeCall(Chelek.withdrawFor, (A, address(tok)));
        t[9] = abi.encodeCall(Chelek.propose, (0, noCalls(), address(tok), 1, noIssue(), bytes32(0)));
    }

    function _none() internal pure returns (bytes[] memory t) {
        t = new bytes[](0);
    }

    function _allRefused(SecHook h, uint256 atLeast) internal view {
        (bool[] memory oks, bytes4[] memory sels) = h.answers();
        assertGe(oks.length, atLeast, "the hook fired");
        for (uint256 i = 0; i < oks.length; i++) {
            assertFalse(oks[i], "an entry answered inside a call");
            assertEq(sels[i], REENTERED, "refused by the lock");
        }
    }

    function _hookToken(address[] memory who) internal returns (SecHook h) {
        h = new SecHook();
        for (uint256 i = 0; i < who.length; i++) {
            h.mint(who[i], 1e24);
            vm.prank(who[i]);
            h.approve(address(book), type(uint256).max);
        }
    }

    /// Standing bids: the pull of `bid`, the payment of `sell`, the payment of
    /// `withdraw`: inside each, every write of the book answers `Reentered`.
    function test_sec_reentry_standingBids_everyEntryEveryPath() public {
        address[] memory who = new address[](2);
        who[0] = X;
        who[1] = Y;
        SecHook h = _hookToken(who);
        bytes[] memory t = _bookEntries(address(h));
        // the pull of a bid
        h.arm(address(book), _none(), t, _none(), 0);
        vm.prank(X);
        uint256 id = book.bid(address(h), 100, 4, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        _allRefused(h, 12);
        // the payment of a sale
        h.arm(address(book), t, _none(), _none(), 0);
        vm.prank(A);
        book.sell(address(h), 1, 0, nobody(), one(id), OUT);
        _allRefused(h, 12);
        assertEq(h.balanceOf(OUT), 100);
        // the payment of a withdrawal
        vm.warp(untilOfBid(book, id) + 1);
        h.arm(address(book), t, _none(), _none(), 0);
        book.withdraw(id);
        _allRefused(h, 12);
        assertEq(h.balanceOf(address(book)), 0);
    }

    // ================================================================ the sale against a model

    struct BidRow {
        address bidder;
        address token;
        uint256 price;
        uint256 seats;
        uint256 until;
        bool signed;
    }

    function _bidders() internal view returns (address[5] memory r) {
        r = [X, Y, Z, W, A];
    }

    /// Ten bids by five bidders (the seller among them) in two tokens, some
    /// naming signers, some lapsing and some of those withdrawn, the clock
    /// moved; then a
    /// sale with a random least price, a random named list (or none) and a
    /// random candidate list (unknown ids and repeats included). The sale's
    /// result, every bid after it, every bidder's seats and the money all
    /// equal a model of the rule of docs/chelek-book-v1.md §3; the sale reverts only where the model
    /// sells nothing, and then with `NothingSold`.
    function testFuzz_sec_sell_againstTheModel(uint256 seed) public {
        _sellPlay(seed);
    }

    /// The witness that the plays reach every branch of the rule: over
    /// sixty-four fixed seeds, sales that fill and sales that sell nothing,
    /// and each of the seven reasons a candidate is passed over.
    function test_sec_sell_coverageWitness() public {
        uint256 mask;
        uint256 filled;
        uint256 none;
        for (uint256 seed = 0; seed < 64; seed++) {
            uint256 snap = vm.snapshotState();
            (uint256 sold, uint256 skips) = _sellPlay(seed);
            vm.revertToState(snap);
            mask |= skips;
            if (sold == 0) none++;
            else filled++;
        }
        assertEq(mask, 127);
        assertGt(filled, 0);
        assertGt(none, 0);
        emit log_named_uint("sales that filled", filled);
        emit log_named_uint("sales that sold nothing", none);
    }

    function _sellPlay(uint256 seed) internal returns (uint256, uint256 skips) {
        MockERC20 tok2 = new MockERC20();
        address[5] memory bs = _bidders();
        give(tok, A, address(book), 1e30);
        for (uint256 i = 0; i < 5; i++) {
            give(tok2, bs[i], address(book), 1e30);
        }
        for (uint256 i = 0; i < 10; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, "bid", i)));
            address bidder = bs[r % 5];
            address t = (r >> 8) % 5 == 0 ? address(tok2) : address(tok);
            uint256 until = (r >> 32) % 3 == 0 ? vm.getBlockTimestamp() + 1 + (r >> 44) % 5 : vm.getBlockTimestamp() + LIFE;
            vm.prank(bidder);
            if ((r >> 48) % 6 == 0) {
                address[] memory sg = new address[](1);
                sg[0] = address(0x5161);
                book.bidAcross(t, 1 + (r >> 16) % 50, 1 + (r >> 24) % 4, bidder, sg, until);
            } else {
                book.bid(t, 1 + (r >> 16) % 50, 1 + (r >> 24) % 4, bidder, until, postedOf(book));
            }
            vm.warp(vm.getBlockTimestamp() + (r >> 40) % 4);
        }
        for (uint256 i = 1; i <= 10; i++) {
            if (
                vm.getBlockTimestamp() > untilOfBid(book, i)
                    && uint256(keccak256(abi.encode(seed, "w", i))) % 2 == 0
            ) {
                book.withdraw(i);
            }
        }
        uint256 r0 = uint256(keccak256(abi.encode(seed, "sale")));
        uint256 n = 1 + r0 % 10;
        uint256 minPrice = (r0 >> 8) % 50;
        address[] memory buyers;
        if ((r0 >> 16) % 2 == 0) {
            buyers = new address[](0);
        } else {
            buyers = new address[](1 + (r0 >> 20) % 4);
            for (uint256 j = 0; j < buyers.length; j++) {
                uint256 q = uint256(keccak256(abi.encode(seed, "buyer", j))) % 6;
                buyers[j] = q == 5 ? address(0xDEAD) : bs[q];
            }
        }
        uint256[] memory ids = new uint256[]((r0 >> 24) % 13);
        for (uint256 j = 0; j < ids.length; j++) {
            ids[j] = uint256(keccak256(abi.encode(seed, "id", j))) % 13; // 0, 11, 12: never placed
        }
        // the model
        BidRow[13] memory rows;
        for (uint256 i = 1; i <= 12; i++) {
            (rows[i].bidder,, rows[i].token, rows[i].price, rows[i].seats, rows[i].until,) = book.bidOf(i);
            rows[i].signed = book.signersOf(i).length != 0;
        }
        uint256[5] memory gain;
        uint256 sold;
        uint256 proceeds;
        for (uint256 j = 0; j < ids.length && sold < n; j++) {
            BidRow memory b = rows[ids[j]];
            if (b.bidder == address(0)) {
                skips |= 1;
                continue;
            }
            if (b.bidder == A) {
                skips |= 2;
                continue;
            }
            if (b.token != address(tok)) {
                skips |= 4;
                continue;
            }
            if (b.price < minPrice) {
                skips |= 8;
                continue;
            }
            if (vm.getBlockTimestamp() > b.until) {
                skips |= 16;
                continue;
            }
            if (b.signed) {
                skips |= 64;
                continue;
            }
            if (buyers.length != 0) {
                bool named;
                for (uint256 k = 0; k < buyers.length; k++) {
                    if (buyers[k] == b.bidder) named = true;
                }
                if (!named) {
                    skips |= 32;
                    continue;
                }
            }
            address bidder = b.bidder; // `b` is the row itself in memory: read before the row changes
            uint256 k = n - sold < b.seats ? n - sold : b.seats;
            sold += k;
            proceeds += k * b.price;
            rows[ids[j]].seats -= k;
            if (rows[ids[j]].seats == 0) rows[ids[j]].bidder = address(0);
            for (uint256 q = 0; q < 4; q++) {
                if (bs[q] == bidder) gain[q] += k;
            }
        }
        uint256[5] memory seatsBefore;
        for (uint256 q = 0; q < 5; q++) {
            seatsBefore[q] = co.seatsOf(bs[q]);
        }
        uint256 held = tok.balanceOf(address(book));
        uint256 out = tok.balanceOf(OUT);
        vm.prank(A);
        try book.sell(address(tok), n, minPrice, buyers, ids, OUT) returns (uint256 s, uint256 p) {
            assertEq(s, sold);
            assertEq(p, proceeds);
        } catch (bytes memory err) {
            assertEq(sold, 0, "a sale the model fills reverted");
            assertEq(bytes4(err), ChelekBook.NothingSold.selector);
            return (0, skips);
        }
        assertGt(sold, 0);
        for (uint256 i = 1; i <= 12; i++) {
            (address bidder,,,, uint256 left,,) = book.bidOf(i);
            assertEq(bidder, rows[i].bidder);
            if (bidder != address(0)) assertEq(left, rows[i].seats);
        }
        for (uint256 q = 0; q < 4; q++) {
            assertEq(co.seatsOf(bs[q]), seatsBefore[q] + gain[q]);
        }
        assertEq(co.seatsOf(A), seatsBefore[4] - sold);
        assertEq(co.seatAllowance(A, address(book)), 10 - sold);
        assertEq(tok.balanceOf(address(book)), held - proceeds);
        assertEq(tok.balanceOf(OUT), out + proceeds);
        return (sold, skips);
    }

    // ================================================================ the two bounds, fuzzed

    /// A third party T, admitted and funded on its own, makes any of the
    /// book's writes with fuzzed arguments naming the others as `from`,
    /// `payer` or `bidder`, thirty times over. A's seats and its seat
    /// allowance to the book never fall; X's and Y's balances and their
    /// token allowances to the book never fall; the book's balance never
    /// falls below what its views say it owes.
    function testFuzz_sec_bounds_aThirdPartyWithFuzzedArguments(uint256 seed) public {
        address T = address(0x7E1F);
        admit(co, T);
        give(tok, T, address(book), 1e30);
        vm.prank(X);
        tok.approve(address(book), 1e27);
        vm.prank(Y);
        tok.approve(address(book), 1e27);
        uint256 idX = placeBid(X, 500, 3);
        vm.prank(Y);
        book.subscribe(address(tok), 300, 4, Y, vm.getBlockTimestamp() + 2000, postedOf(book) + 1);
        address[] memory one_ = new address[](1);
        one_[0] = address(0x5161);
        address[5] memory names = [A, X, Y, T, address(book)];
        uint256 seatsA = co.seatsOf(A);
        uint256 allowA = co.seatAllowance(A, address(book));
        uint256 balX = tok.balanceOf(X);
        uint256 balY = tok.balanceOf(Y);
        uint256 allowX = tok.allowance(X, address(book));
        uint256 allowY = tok.allowance(Y, address(book));
        for (uint256 k = 0; k < 30; k++) {
            uint256 r = uint256(keccak256(abi.encode(seed, k)));
            address v = names[(r >> 8) % 5];
            uint256 a1 = (r >> 16) % 4;
            uint256 a2 = 1 + (r >> 24) % 900;
            uint256 a3 = 1 + (r >> 40) % 12;
            uint256 which = r % 11;
            uint256 u = vm.getBlockTimestamp() + a2;
            bytes memory data;
            if (which == 0) data = abi.encodeCall(ChelekBook.bid, (address(tok), a2, a3, v, u, postedOf(book)));
            else if (which == 1) data = abi.encodeCall(ChelekBook.sell, (address(tok), a3, 0, nobody(), two(idX, a1), v));
            else if (which == 2) data = abi.encodeCall(ChelekBook.bidAcross, (address(tok), a2, a3, v, one_, u));
            else if (which == 3) data = abi.encodeCall(ChelekBook.withdraw, (a1));
            else if (which == 4) data = abi.encodeCall(ChelekBook.sellAcross, (a1, a3, v, u));
            else if (which == 5) data = abi.encodeCall(ChelekBook.subscribe, (address(tok), a2, a3, v, u, postedOf(book) + 1));
            else if (which == 6) data = abi.encodeCall(ChelekBook.subscribeAcross, (address(tok), a2, a3, v, one_, u));
            else if (which == 7) data = abi.encodeCall(ChelekBook.freeze, (bytes32(a1), v, a3, one_, u));
            else if (which == 8) data = abi.encodeCall(ChelekBook.unlock, (a1));
            else if (which == 9) data = abi.encodeCall(ChelekBook.collect, (a1, new bytes[](0)));
            else data = abi.encodeCall(ChelekBook.thaw, (a1));
            vm.prank(T);
            (bool ok,) = address(book).call(data);
            ok;
            if ((r >> 56) % 5 == 0) vm.roll(vm.getBlockNumber() + 3);
            if ((r >> 60) % 7 == 0) vm.warp(vm.getBlockTimestamp() + 900);
            assertGe(co.seatsOf(A), seatsA);
            assertGe(co.seatAllowance(A, address(book)), allowA);
            assertGe(tok.balanceOf(X), balX); // what comes back to X is its own; nothing leaves it
            assertGe(tok.balanceOf(Y), balY);
            assertEq(tok.allowance(X, address(book)), allowX);
            assertEq(tok.allowance(Y, address(book)), allowY);
            assertGe(tok.balanceOf(address(book)), owed());
        }
    }

    // ================================================================ the seat allowance

    /// The allowance is a count, not a flag: the largest value is spent down
    /// like any other; a refused move spends none, whichever refusal.
    function test_sec_seatAllowance_noInfiniteValue_andRefusalsSpendNothing() public {
        vm.prank(A);
        co.approveSeats(X, type(uint256).max);
        vm.prank(X);
        co.transferSeatsFrom(A, Y, 2);
        assertEq(co.seatAllowance(A, X), type(uint256).max - 2);
        bytes[5] memory refused = [
            abi.encodeCall(Chelek.transferSeatsFrom, (A, address(0), 1)),
            abi.encodeCall(Chelek.transferSeatsFrom, (A, A, 1)),
            abi.encodeCall(Chelek.transferSeatsFrom, (A, co.wallet(), 1)),
            abi.encodeCall(Chelek.transferSeatsFrom, (A, Y, 0)),
            abi.encodeCall(Chelek.transferSeatsFrom, (A, Y, 9))
        ];
        for (uint256 i = 0; i < refused.length; i++) {
            vm.prank(X);
            (bool ok,) = address(co).call(refused[i]);
            assertFalse(ok);
            assertEq(co.seatAllowance(A, X), type(uint256).max - 2);
        }
        assertEq(co.seatsOf(A), 8);
    }
}
