// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {MockERC20} from "./MockERC20.sol";

interface IAdvK3Recipient {
    function tokensReceived(address from, address to, uint256 value) external;
}

/// A token that calls whoever answers for a recipient on every transfer to
/// it, as ERC-777 does through ERC-1820 (`tokensReceived`): an address names
/// its implementer itself, and the implementer may refuse by reverting. An
/// address that names none receives as at a plain ERC-20.
contract AdvK3HookTok is MockERC20 {
    mapping(address => address) public implementerOf;

    function setImplementer(address impl) external {
        implementerOf[msg.sender] = impl;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        _move(msg.sender, to, value);
        address h = implementerOf[to];
        if (h != address(0)) IAdvK3Recipient(h).tokensReceived(msg.sender, to, value);
        return true;
    }
}

/// The seller's payee: a contract of the seller's that takes the token only
/// inside the seller's own call (a collect or a release it carries), and
/// refuses it in anyone else's.
contract AdvK3SellerPayee is IAdvK3Recipient {
    address internal immutable owner;
    bool internal armed;

    constructor(address o) {
        owner = o;
    }

    function register(AdvK3HookTok t) external {
        t.setImplementer(address(this));
    }

    function tokensReceived(address, address, uint256) external view {
        require(armed, "refused");
    }

    function collectArmed(ChelekBook b, uint256 lockId, bytes[] calldata sigs) external {
        require(msg.sender == owner, "owner");
        armed = true;
        b.collect(lockId, sigs);
        armed = false;
    }

    function releaseArmed(ChelekBook b, uint256 freezeId, bytes[] calldata sigs) external {
        require(msg.sender == owner, "owner");
        armed = true;
        b.release(freezeId, sigs);
        armed = false;
    }
}

/// A recipient whose implementer, called in the middle of the book's
/// payment, tries every entry of the book and the company's seat moves.
contract AdvK3Reenterer is IAdvK3Recipient {
    ChelekBook internal b;
    Chelek internal c;
    uint256 internal fid;
    uint256 internal lid;
    bytes[] internal sigs;
    address internal seller;
    address internal buyer;
    bytes4[] public answers;

    function arm(ChelekBook b_, Chelek c_, uint256 fid_, uint256 lid_, bytes[] memory sigs_, address s, address y)
        external
    {
        (b, c, fid, lid, seller, buyer) = (b_, c_, fid_, lid_, s, y);
        delete sigs;
        for (uint256 i = 0; i < sigs_.length; i++) {
            sigs.push(sigs_[i]);
        }
    }

    function register(AdvK3HookTok t) external {
        t.setImplementer(address(this));
    }

    function _try(address to, bytes memory data) internal {
        (bool ok, bytes memory ret) = to.call(data);
        answers.push(ok ? bytes4(0xffffffff) : (ret.length >= 4 ? bytes4(ret) : bytes4(0)));
    }

    function tokensReceived(address, address, uint256) external {
        if (address(b) == address(0)) return;
        _try(address(b), abi.encodeCall(ChelekBook.release, (fid, sigs)));
        _try(address(b), abi.encodeCall(ChelekBook.collect, (lid, sigs)));
        _try(address(b), abi.encodeCall(ChelekBook.unlock, (lid)));
        _try(address(b), abi.encodeCall(ChelekBook.thaw, (fid)));
        _try(address(b), abi.encodeCall(ChelekBook.withdraw, (1)));
        _try(address(c), abi.encodeCall(Chelek.releaseSeats, (seller, buyer, 1)));
        _try(address(c), abi.encodeCall(Chelek.transferSeatsFrom, (seller, address(this), 1)));
        _try(address(c), abi.encodeCall(Chelek.holdSeats, (seller, 1)));
    }

    function count() external view returns (uint256) {
        return answers.length;
    }
}

/// ADV, round 3 of the revision of 2026-12-12: the release that pays its
/// lock (book document s6, s7, s8 «The last seconds», s9, s12, s13.10-12).
contract AdvK3Tied is AcrossBase {
    AdvK3HookTok internal hk;

    function setUp() public {
        setUpAcross();
        hk = new AdvK3HookTok();
        hk.mint(X, 1e24);
        vm.prank(X);
        hk.approve(address(book), type(uint256).max);
    }

    /// X bids 100 a seat for three across chains in the hook token, its
    /// signer S1; A sells the three to a payee of its own.
    function _hookSale(address payee) internal returns (bytes32 deal, uint256 fid, uint256 lid, uint256 until) {
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(hk), 100, 3, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        approveBook(co, book, A, 3);
        until = now_() + WINDOW;
        vm.prank(A);
        (deal, fid, lid) = book.sellAcross(bidId, 3, payee, untilOfBid(book, bidId));
    }

    /// The head target: «on the chain of the money the seats and their
    /// price move together or not at all». With a token that lets the payee
    /// refuse, the seller makes every `release` revert (it pays the lock and
    /// the payee refuses); `collect`, by anyone or by the seller's own armed
    /// call in the lock's last second, is refused and moves nothing; after
    /// `until` the seats thaw back and the price returns. No step changes a
    /// key.
    function test_advk3_hookToken_sellerRefusesEveryRelease_collectsNothing_bothGoBack() public {
        AdvK3SellerPayee payee = new AdvK3SellerPayee(A);
        payee.register(hk);
        uint256 x0 = hk.balanceOf(X); // before the bid
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _hookSale(address(payee));
        bytes[] memory receipt = r1(k1, deal);
        // the buyer shows its receipt on the chain of the money first, as early as it likes
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, receipt);
        // and again, at every moment up to the last second
        vm.warp(until - 1);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, receipt);
        vm.warp(until);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, receipt);
        // anyone's collect is refused: the lock of a sale names no signers
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, receipt);
        // the seller, last in the block of the last second: refused as well
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        payee.collectArmed(book, lid, receipt);
        assertEq(hk.balanceOf(address(payee)), 0, "the seller has nothing");
        // and a release after it in that second is still refused by the payee
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, receipt);
        // the next second the release is too late; the seats thaw back and the price returns
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fid, receipt);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(co.seatsOf(A), 10, "the seller keeps every seat");
        assertEq(co.seatsOf(X), 0, "the buyer has none");
        assertEq(hk.balanceOf(X), x0, "the buyer has its whole price back");
        (uint256 held,) = heldBy(co, A, address(book));
        assertEq(held, 0);
        assertEq(hk.balanceOf(address(book)), 0);
    }

    /// The seller's own armed release in the last second: the payee takes
    /// the price and the seats move in the same call. The seller is paid
    /// only by moving the seats.
    function test_advk3_hookToken_theSellersOwnReleaseInTheLastSecond_paysAndMovesTogether() public {
        AdvK3SellerPayee payee = new AdvK3SellerPayee(A);
        payee.register(hk);
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _hookSale(address(payee));
        bytes[] memory receipt = r1(k1, deal);
        vm.warp(until);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        payee.collectArmed(book, lid, receipt);
        vm.prank(A);
        payee.releaseArmed(book, fid, receipt);
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatsOf(A), 7);
        assertEq(hk.balanceOf(address(payee)), 300);
        assertFalse(lockV(book, lid).live);
        assertEq(hk.balanceOf(address(book)), 0);
    }

    /// Every entry of the book is locked while the release pays, and the
    /// company moves no seat for a stranger in the middle of it: the
    /// payee's implementer tries them all and finds each refused.
    function test_advk3_theReleasePays_underTheLock_everyEntryAnswersReentered() public {
        AdvK3Reenterer r = new AdvK3Reenterer();
        r.register(hk);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(hk), 100, 3, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        approveBook(co, book, A, 5);
        vm.prank(A);
        (bytes32 deal, uint256 fid, uint256 lid) = book.sellAcross(bidId, 3, address(r), untilOfBid(book, bidId));
        r.arm(book, co, fid, lid, r1(k1, deal), A, X);
        book.release(fid, r1(k1, deal));
        assertEq(r.count(), 8);
        for (uint256 i = 0; i < 5; i++) {
            assertEq(r.answers(i), ChelekBook.Reentered.selector, "the book is locked");
        }
        assertEq(r.answers(5), Chelek.BadSeats.selector, "no hold of a stranger's");
        assertEq(r.answers(6), Chelek.SeatsNotApproved.selector, "no allowance to a stranger");
        assertEq(r.answers(7), Chelek.SeatsNotApproved.selector);
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatsOf(A), 7);
        assertEq(hk.balanceOf(address(r)), 300);
    }

    /// Where the company refuses the seats' move inside the release (here:
    /// the release fired from inside an execution of the company itself, so
    /// that `releaseSeats` meets the company's lock), the payment already
    /// made in that call comes back with everything else.
    function test_advk3_aReleaseWhoseSeatMoveFails_revertsThePaymentWithIt() public {
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(tok), 100, 3, X, l1(S1), vm.getBlockTimestamp() + 4 * WINDOW);
        approveBook(co, book, A, 3);
        vm.prank(A);
        (bytes32 deal, uint256 fid, uint256 lid) = book.sellAcross(bidId, 3, OUT, untilOfBid(book, bidId));
        uint256 id = post(co, B, oneCall(address(book), abi.encodeCall(ChelekBook.release, (fid, r1(k1, deal)))));
        warpPast(co, id);
        vm.expectRevert(); // CallFailed(0, Reentered at the company)
        co.executeProposal(id);
        assertTrue(freezeV(book, fid).live);
        assertTrue(lockV(book, lid).live);
        assertEq(tok.balanceOf(OUT), 0, "the payment came back");
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(co.seatsOf(X), 3);
    }

    /// Lock 0 never stands, whatever was made: a hold `freeze` made, and
    /// every freeze id never tied, pay nothing on release.
    function test_advk3_lockZero_neverStands() public {
        approveBook(co, book, A, 10);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(tok), 100, 5, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        vm.prank(A);
        (bytes32 deal,,) = book.sellAcross(bidId, 2, OUT, untilOfBid(book, bidId));
        subscribeAs(Y, 50, l1(S2), now_() + WINDOW);
        uint256 f2 = freezeAs(A, deal, X, 1, l1(S1), now_() + WINDOW);
        LockV memory z = lockV(book, 0);
        assertFalse(z.live);
        assertEq(z.amount, 0);
        assertEq(z.payee, address(0));
        uint256 o0 = tok.balanceOf(OUT);
        book.release(f2, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), o0, "a hold freeze made pays nothing");
        assertTrue(lockV(book, 1).live, "the sale's lock stands");
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(0, new bytes[](0));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(0);
    }
}

/// The same course on two chains: the buyer's seats land on the other chain
/// by its receipt (the outcome of the seller's own refusal), and on the
/// chain of the money the seller keeps its seats and the buyer its price.
contract AdvK3TiedTwoChains is AcrossBase {
    uint256 internal constant CH_A = 1;
    uint256 internal constant CH_B = 10;

    Chelek internal coA;
    Chelek internal coB;
    ChelekBook internal bookA;
    ChelekBook internal bookB;
    ChelekCopies internal copies;
    AdvK3HookTok internal hk;

    function setUp() public {
        setUpAcross();
        copies = ChelekCopies(deployThrough(keccak256("chelek/1/copies"), type(ChelekCopies).creationCode));
        vm.chainId(CH_A);
        coA = foundCompany(allWeekCharter(keccak256("the company, chain 1")));
        vm.chainId(CH_B);
        coB = foundCompany(allWeekCharter(keccak256("the company, chain 10")));
        bookA = ChelekBook(bookLogic.open(address(coA)));
        bookB = ChelekBook(bookLogic.open(address(coB)));
        Chelek[2] memory both = [coA, coB];
        uint256[2] memory chains = [CH_A, CH_B];
        for (uint256 i = 0; i < 2; i++) {
            vm.chainId(chains[i]);
            bind(both[i], A, FA);
            bind(both[i], B, FB);
            bind(both[i], C, FC);
            admit(both[i], X);
        }
        vm.chainId(CH_A);
        _unanimous(coA, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (CH_B, address(coB)))));
        vm.chainId(CH_B);
        _unanimous(coB, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (CH_A, address(coA)))));
        vm.chainId(CH_A);
        hk = new AdvK3HookTok();
        hk.mint(X, 1e24);
        vm.prank(X);
        hk.approve(address(bookA), type(uint256).max);
    }

    function _unanimous(Chelek c, Chelek.Call[] memory calls) internal {
        uint256 id = post(c, A, calls);
        vm.prank(A);
        c.affirm(id);
        vm.prank(B);
        c.affirm(id);
        vm.prank(C);
        c.affirm(id);
        c.executeProposal(id);
    }

    function test_advk3_twoChains_hookToken_aRefusingSellerIsPaidNothing_theBuyerKeepsItsMoneyAndTheSeatsOnB() public {
        AdvK3SellerPayee payee = new AdvK3SellerPayee(A);
        payee.register(hk);
        uint256 x0 = hk.balanceOf(X);
        // 1. sellAcross on A
        vm.chainId(CH_A);
        vm.prank(X);
        uint256 bidId = bookA.bidAcross(address(hk), 100, 3, X, l1(S1), vm.getBlockTimestamp() + 2 * WINDOW);
        approveBook(coA, bookA, A, 3);
        vm.prank(A);
        (bytes32 deal, uint256 fA, uint256 lockA) = bookA.sellAcross(bidId, 3, address(payee), untilOfBid(bookA, bidId));
        uint256 untilA = now_() + 2 * WINDOW;
        // 2. freeze on B, earlier
        vm.chainId(CH_B);
        approveBook(coB, bookB, A, 3);
        vm.prank(A);
        uint256 fB = bookB.freeze(deal, X, 3, l1(S1), now_() + WINDOW);
        // 3. the buyer reads both chains and signs; 4. it shows the receipt on A first
        bytes[] memory receipt = r1(k1, deal);
        vm.chainId(CH_A);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        bookA.release(fA, receipt);
        // the receipt is public now; it is carried to B, where the seats move
        vm.chainId(CH_B);
        bookB.release(fB, receipt);
        assertEq(coB.seatsOf(X), 3);
        // on A the seller's own collect in the last second is refused
        vm.chainId(CH_A);
        vm.warp(untilA);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        payee.collectArmed(bookA, lockA, receipt);
        vm.warp(untilA + 1);
        bookA.thaw(fA);
        bookA.unlock(lockA);
        assertEq(coA.seatsOf(A), 10, "the seller keeps its seats on the chain of the money");
        assertEq(coA.seatsOf(X), 0);
        assertEq(hk.balanceOf(address(payee)), 0, "and has no price");
        assertEq(hk.balanceOf(X), x0, "the buyer has its money back");
        assertEq(coB.seatsOf(X), 3, "and the seats of chain 10, where the seller let them go");
    }
}
