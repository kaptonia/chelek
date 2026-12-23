// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// A token that calls a recipient back on every transfer to it, where the
/// recipient has registered for it (the shape of ERC-777's `tokensReceived`
/// through its registry, and of ERC-223's `tokenReceived`): the recipient
/// can refuse what it is sent. A recipient that registered nothing is sent
/// to as by a plain ERC-20.
contract RecipientHookTok {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(address => bool) public registered;

    function mint(address to, uint256 v) external {
        balanceOf[to] += v;
    }

    function register() external {
        registered[msg.sender] = true;
    }

    function approve(address s, uint256 v) external returns (bool) {
        allowance[msg.sender][s] = v;
        return true;
    }

    function transfer(address to, uint256 v) external returns (bool) {
        _move(msg.sender, to, v);
        return true;
    }

    function transferFrom(address f, address t, uint256 v) external returns (bool) {
        uint256 a = allowance[f][msg.sender];
        require(a >= v, "allowance");
        if (a != type(uint256).max) allowance[f][msg.sender] = a - v;
        _move(f, t, v);
        return true;
    }

    function _move(address from, address to, uint256 v) internal {
        require(balanceOf[from] >= v, "balance");
        balanceOf[from] -= v;
        balanceOf[to] += v;
        if (registered[to]) Received(to).received(from, v);
    }
}

interface Received {
    function received(address from, uint256 v) external;
}

/// The seller's payee: it takes what it is sent only in a transaction its
/// owner started, and refuses in every other.
contract SellerPayee is Received {
    address public immutable owner;

    constructor(address owner_, RecipientHookTok t) {
        owner = owner_;
        t.register();
    }

    function received(address, uint256) external view {
        require(tx.origin == owner, "not now");
    }
}

/// SEC third round. On the chain of the money the release of a hold that
/// `sellAcross` made pays its lock, and nothing else pays that lock: the
/// lock names no signers of its own, so `collect` answers it with
/// `BadReceipt`. A seller whose payee can refuse the payment (a token that
/// calls its recipient back) makes every release the buyer carries revert;
/// its own `collect`, in the last second or any other, is refused; after
/// `until` the hold thaws and the lock returns the price to the buyer. The
/// seller is paid only by a release that moves the seats with the price.
contract SecR3SellerSide is AcrossBase {
    RecipientHookTok internal ht;
    SellerPayee internal pay;

    function setUp() public {
        setUpAcross();
        ht = new RecipientHookTok();
        ht.mint(X, 1e24);
        vm.prank(X);
        ht.approve(address(book), type(uint256).max);
        pay = new SellerPayee(A, ht);
    }

    /// X bids 100 a seat for three across chains in the hook token, S1 its
    /// signer; A sells the three into it, its payee the refusing contract.
    function _sale() internal returns (bytes32 deal, uint256 fid, uint256 lid, uint256 until) {
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(ht), 100, 3, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        approveBook(co, book, A, 3);
        until = now_() + WINDOW;
        (deal, fid, lid) = sellAcrossAs(A, bidId, 3, address(pay));
    }

    function test_sec3_theSellerRefusesEveryRelease_collectsNothing_andBothGoBack() public {
        uint256 x0 = ht.balanceOf(X);
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale();
        assertEq(x0 - ht.balanceOf(X), 300, "the price is locked");
        // the buyer reads the hold, signs, and carries its receipt at once
        bytes[] memory rc = r1(k1, deal);
        vm.prank(X, X);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, rc);
        // and again, by anyone, at any second up to the last
        vm.warp(until - 1);
        vm.prank(T, T);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, rc);
        // `collect` names no receipt for the lock of a sale
        vm.prank(X, X);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, rc);
        // the last second: the seller's own collect, the last call of the block, is refused
        vm.warp(until);
        vm.prank(A, A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, rc);
        assertEq(ht.balanceOf(address(pay)), 0, "the seller's payee has nothing");
        assertTrue(lockV(book, lid).live);
        // the next second the release is too late; the hold thaws and the lock returns the price
        vm.warp(until + 1);
        vm.prank(X, X);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fid, rc);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(co.seatsOf(A), 10, "the seller keeps every seat");
        assertEq(co.seatsOf(X), 0, "the buyer has none");
        assertEq(ht.balanceOf(X), x0, "and has its whole price back");
        assertEq(ht.balanceOf(address(pay)), 0);
        (uint256 held,) = heldBy(co, A, address(book));
        assertEq(held, 0, "the seats are free again");
        assertEq(ht.balanceOf(address(book)), 0);
    }

    /// The seller's own release, a transaction it sends, is taken by its
    /// payee: the price is paid and the seats move in that call. That is
    /// the one way the seller is paid; the collect before it, in the same
    /// second, was refused.
    function test_sec3_theSellersOwnRelease_paysThePriceOnlyWithTheSeats() public {
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale();
        bytes[] memory rc = r1(k1, deal);
        vm.warp(until);
        vm.prank(A, A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, rc);
        vm.prank(X, X);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, rc);
        vm.prank(A, A);
        book.release(fid, rc);
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatsOf(A), 7);
        assertEq(ht.balanceOf(address(pay)), 300);
        assertFalse(lockV(book, lid).live);
        assertEq(ht.balanceOf(address(book)), 0);
    }

    /// The same token on a plain payee: nothing refuses, and the buyer's
    /// first release moves seats and price together.
    function test_sec3_contrast_aPayeeThatRefusesNothing_theFirstReleaseSettles() public {
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(ht), 100, 3, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        approveBook(co, book, A, 3);
        (bytes32 deal, uint256 fid,) = sellAcrossAs(A, bidId, 3, OUT);
        vm.prank(X, X);
        book.release(fid, r1(k1, deal));
        assertEq(co.seatsOf(X), 3);
        assertEq(ht.balanceOf(OUT), 300);
    }
}

/// A holder that is a contract and its own payee: in the callback of its
/// payment it reads the book and the company, and tries every entry that
/// could take the deal another way.
contract ReenteringSeller is Received {
    Chelek internal co;
    ChelekBook internal book;
    address[] internal _targets;
    bytes[] internal _datas;
    bool public armed;
    uint256 public tries;
    uint256 public landed;
    bool public seenFreezeLive;
    bool public seenLockLive;
    uint256 public seenHeld;
    uint256 internal _fid;
    uint256 internal _lid;

    constructor(Chelek c, ChelekBook b, RecipientHookTok t) {
        co = c;
        book = b;
        t.register();
    }

    function sellInto(uint256 bidId, uint256 n) external returns (bytes32 deal, uint256 fid, uint256 lid) {
        co.approveSeats(address(book), n);
        (,,,,, uint256 until,) = book.bidOf(bidId);
        (deal, fid, lid) = book.sellAcross(bidId, n, address(this), until);
        _fid = fid;
        _lid = lid;
    }

    function arm(address[] memory ts, bytes[] memory ds) external {
        for (uint256 i = 0; i < ts.length; i++) {
            _targets.push(ts[i]);
            _datas.push(ds[i]);
        }
        armed = true;
    }

    function received(address, uint256) external {
        if (!armed) return;
        armed = false;
        (,,,,,, seenFreezeLive) = book.freezeOf(_fid);
        (,,,,,,, seenLockLive,) = book.lockOf(_lid);
        (seenHeld,) = co.heldSeats(address(this), address(book));
        for (uint256 i = 0; i < _targets.length; i++) {
            tries++;
            (bool ok,) = _targets[i].call(_datas[i]);
            if (ok) landed++;
        }
    }
}

contract SecR3Reenter is AcrossBase {
    RecipientHookTok internal ht;

    function setUp() public {
        setUpAcross();
        ht = new RecipientHookTok();
        ht.mint(X, 1e24);
        vm.prank(X);
        ht.approve(address(book), type(uint256).max);
    }

    /// The release pays a payee that calls back: every entry of the book
    /// answers `Reentered`, the held seats move for nobody else, and the
    /// release then ends with seats and price where they belong. Mid-call
    /// the book reads hold and lock as ended while the company still holds
    /// the seats: the one moment in which the two disagree.
    function test_sec3_aPayeeThatCallsBack_findsEveryEntryLocked_andTheReleaseCompletes() public {
        ReenteringSeller s = new ReenteringSeller(co, book, ht);
        vm.prank(A);
        co.transferSeats(address(s), 4);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(ht), 100, 5, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        (bytes32 deal, uint256 fid, uint256 lid) = s.sellInto(bidId, 3);
        uint256 until = now_() + WINDOW;
        bytes[] memory rc = r1(k1, deal);
        address[] memory ts = new address[](13);
        bytes[] memory ds = new bytes[](13);
        ts[0] = address(book);
        ds[0] = abi.encodeCall(ChelekBook.release, (fid, rc));
        ts[1] = address(book);
        ds[1] = abi.encodeCall(ChelekBook.collect, (lid, rc));
        ts[2] = address(book);
        ds[2] = abi.encodeCall(ChelekBook.unlock, (lid));
        ts[3] = address(book);
        ds[3] = abi.encodeCall(ChelekBook.thaw, (fid));
        ts[4] = address(book);
        ds[4] = abi.encodeCall(ChelekBook.sellAcross, (bidId, 1, address(s), untilOfBid(book, bidId)));
        ts[5] = address(book);
        ds[5] = abi.encodeCall(ChelekBook.freeze, (deal, X, 1, l1(S1), until));
        ts[6] = address(book);
        ds[6] = abi.encodeCall(ChelekBook.subscribeAcross, (address(tok), 1, 1, address(s), l1(S1), until));
        ts[7] = address(book);
        ds[7] = abi.encodeCall(ChelekBook.withdraw, (bidId));
        ts[8] = address(book);
        ds[8] = abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, address(s), until, postedOf(book)));
        ts[9] = address(book);
        ds[9] = abi.encodeCall(ChelekBook.mint, (0, rc));
        // the held seats, by their holder and as an operator
        ts[10] = address(co);
        ds[10] = abi.encodeCall(Chelek.transferSeats, (Z, 2));
        ts[11] = address(co);
        ds[11] = abi.encodeCall(Chelek.releaseSeats, (address(s), Z, 3));
        ts[12] = address(co);
        ds[12] = abi.encodeCall(Chelek.transferSeatsFrom, (address(s), Z, 3));
        s.arm(ts, ds);
        book.release(fid, rc);
        assertEq(s.tries(), 13);
        assertEq(s.landed(), 0, "no entry landed inside the payment");
        assertFalse(s.seenFreezeLive());
        assertFalse(s.seenLockLive());
        assertEq(s.seenHeld(), 3, "mid-call the company still holds the seats");
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatsOf(address(s)), 1);
        assertEq(ht.balanceOf(address(s)), 300);
        (uint256 held,) = heldBy(co, address(s), address(book));
        assertEq(held, 0);
        assertEq(ht.balanceOf(address(book)), 200, "two seats still bid");
    }

    /// `_tied` sits in the slot after `_sets` (14), and `_locks[0]` never stands.
    function test_sec3_theTieIsReadWhereItIsWritten_andLockZeroNeverStands() public {
        LockV memory z = lockV(book, 0);
        assertFalse(z.live);
        uint256 bidId = bidAcrossAs(X, 100, 4, l1(S1), WINDOW);
        approveBook(co, book, A, 4);
        (, uint256 f1, uint256 l1_) = sellAcrossAs(A, bidId, 1, OUT);
        (bytes32 d2, uint256 f2, uint256 l2_) = sellAcrossAs(A, bidId, 1, OUT);
        uint256 f3 = freezeAs(A, d2, Y, 1, l1(S2), now_() + WINDOW);
        assertEq(uint256(vm.load(address(book), keccak256(abi.encode(f1, uint256(10))))), l1_);
        assertEq(uint256(vm.load(address(book), keccak256(abi.encode(f2, uint256(10))))), l2_);
        assertEq(uint256(vm.load(address(book), keccak256(abi.encode(f3, uint256(10))))), 0, "freeze ties nothing");
        // every entry that makes a lock counts from one
        (, uint256 sl) = subscribeAs(Y, 10, l1(S2), now_() + WINDOW);
        assertEq(sl, 3);
        assertFalse(lockV(book, 0).live, "still no lock zero");
    }
}

/// The release's two calls out, each refused in turn: the whole call
/// reverts, hold and lock stand, no money and no seat has moved, and the
/// same receipt releases once the refusal is gone.
contract SecR3Rollback is AcrossBase {
    function setUp() public {
        setUpAcross();
    }

    function test_sec3_theCompanyRefusingTheRelease_revertsThePaymentWithIt() public {
        uint256 bidId = bidAcrossAs(X, 100, 3, l1(S1), WINDOW);
        approveBook(co, book, A, 3);
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, 3, OUT);
        vm.mockCallRevert(address(co), abi.encodeWithSelector(Chelek.releaseSeats.selector), "refused");
        vm.expectRevert(bytes("refused"));
        book.release(fid, r1(k1, deal));
        assertTrue(freezeV(book, fid).live);
        assertTrue(lockV(book, lid).live);
        assertEq(tok.balanceOf(OUT), 0);
        assertEq(tok.balanceOf(address(book)), 300);
        vm.clearMockedCalls();
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(co.seatsOf(X), 3);
        assertEq(tok.balanceOf(address(book)), 0);
    }
}
