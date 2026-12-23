// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Vm} from "forge-std/Vm.sol";
import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {MockERC20} from "./MockERC20.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// A token whose administrator can stop every transfer to an address it names.
contract E4StopTok is MockERC20 {
    address internal immutable admin;
    mapping(address => bool) public stopped;

    constructor(address admin_) {
        admin = admin_;
    }

    function stop(address who, bool on) external {
        require(msg.sender == admin, "admin");
        stopped[who] = on;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        require(!stopped[to], "stopped");
        _move(msg.sender, to, value);
        return true;
    }
}

/// Reader E, round 4: sentences of docs/chelek-book-v1.md on the lock of a
/// sale across chains, run against the book on one chain.
contract E4ReaderOneChain is AcrossBase {
    bytes32 internal constant LOCKED_T = keccak256("Locked(uint256,bytes32,address,address,uint256,address,uint256)");
    bytes32 internal constant FROZEN_T = keccak256("Frozen(uint256,bytes32,address,address,uint256,uint256)");
    bytes32 internal constant COLLECTED_T = keccak256("Collected(uint256,bytes32)");

    function setUp() public {
        setUpAcross();
    }

    function _sale(uint256 n, uint256 hold) internal returns (bytes32 deal, uint256 fid, uint256 lid, uint256 until) {
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), hold);
        approveBook(co, book, A, n);
        until = now_() + hold;
        (deal, fid, lid) = sellAcrossAs(A, bidId, n, OUT);
    }

    /// s11: "`Locked` and then `Frozen` under one deal"; s7: the hold that
    /// pays the lock is the `freezeId` `sellAcross` returned, carried by the
    /// `Frozen` event of that transaction. Another hold and another lock
    /// stand first, so that the two numbers differ from each other's kind.
    function test_e4_sellAcross_logsLockedThenFrozen_andThatHoldAlonePaysTheLock() public {
        approveBook(co, book, B, 1);
        vm.prank(B);
        book.freeze(bytes32(uint256(7)), X, 1, l1(S2), now_() + 100);
        subscribeAs(Y, 50, l1(S2), now_() + 100);
        approveBook(co, book, C, 1);
        vm.prank(C);
        book.freeze(bytes32(uint256(8)), X, 1, l1(S2), now_() + 100);
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), WINDOW);
        approveBook(co, book, A, 2);
        vm.recordLogs();
        vm.prank(A);
        (bytes32 deal, uint256 fid, uint256 lid) = book.sellAcross(bidId, 2, OUT, untilOfBid(book, bidId));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        uint256 iL = type(uint256).max;
        uint256 iF = type(uint256).max;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].emitter != address(book)) continue;
            if (logs[i].topics[0] == LOCKED_T) iL = i;
            if (logs[i].topics[0] == FROZEN_T) iF = i;
        }
        assertLt(iL, iF, "Locked, then Frozen");
        assertEq(uint256(logs[iL].topics[1]), lid);
        assertEq(logs[iL].topics[2], deal);
        assertEq(uint256(logs[iF].topics[1]), fid);
        assertEq(logs[iF].topics[2], deal);
        assertEq(lid, 2, "the subscription took lock 1");
        assertEq(fid, 3, "two holds of freeze came first");
        assertEq(lockV(book, lid).signers.length, 0, "the sale's lock names no signers");
        assertEq(freezeV(book, fid).signers.length, 1, "its hold names the bid's");
        // the release of exactly that hold pays exactly that lock
        vm.recordLogs();
        book.release(fid, r1(k1, deal));
        logs = vm.getRecordedLogs();
        uint256 paid;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].emitter == address(book) && logs[i].topics[0] == COLLECTED_T) {
                assertEq(uint256(logs[i].topics[1]), lid);
                paid++;
            }
        }
        assertEq(paid, 1);
        assertEq(tok.balanceOf(OUT), 200);
        assertTrue(lockV(book, 1).live, "the subscription's lock untouched");
    }

    /// s6, s7, s13 items 10 to 12: the hold's and the lock's one `until`,
    /// at that second and at the next, and every exit once ended.
    function test_e4_theLastSecondAndTheNext() public {
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(3, WINDOW);
        bytes[] memory rc = r1(k1, deal);
        vm.warp(until);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.thaw(fid);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lid);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, rc);
        uint256 snap = vm.snapshotState();
        book.release(fid, rc);
        assertEq(tok.balanceOf(OUT), 300, "the last second pays");
        assertEq(co.seatsOf(X), 3);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, rc);
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lid);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.thaw(fid);
        vm.revertToState(snap);
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fid, rc);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(lid, rc);
        book.thaw(fid);
        book.unlock(lid);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, rc);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.release(fid, rc);
        assertEq(co.seatsOf(A), 10);
        assertEq(co.seatsOf(X), 0);
        assertEq(tok.balanceOf(OUT), 0);
    }

    /// s13 item 12: "the release of a hold that `freeze` made pays nothing",
    /// even a hold made on the chain of the money under the sale's own
    /// deal and signers; the sale's lock waits for its own hold.
    function test_e4_aFreezeUnderTheSalesDeal_paysNothing_andTheSalesHoldStillPays() public {
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(2, WINDOW);
        approveBook(co, book, A, 1);
        uint256 f2 = freezeAs(A, deal, X, 1, l1(S1), until);
        bytes[] memory rc = r1(k1, deal);
        book.release(f2, rc);
        assertEq(co.seatsOf(X), 1);
        assertEq(tok.balanceOf(OUT), 0, "that release pays nothing");
        assertTrue(lockV(book, lid).live);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, rc);
        book.release(fid, rc);
        assertEq(co.seatsOf(X), 3);
        assertEq(tok.balanceOf(OUT), 200);
    }
}

/// Reader E, round 4: the two courses of s9 on two chains, each step as
/// written and then each step with a side that does not cooperate.
contract E4ReaderTwoChains is AcrossBase {
    uint256 internal constant CH_A = 1;
    uint256 internal constant CH_B = 10;

    Chelek internal coA;
    Chelek internal coB;
    ChelekBook internal bookA;
    ChelekBook internal bookB;
    ChelekCopies internal copies;
    E4StopTok internal xt; // the buyer administers it
    E4StopTok internal yt; // the subscriber administers it

    function setUp() public {
        setUpAcross();
        copies = ChelekCopies(deployThrough(keccak256("chelek/1/copies"), type(ChelekCopies).creationCode));
        vm.chainId(CH_A);
        coA = foundCompany(allWeekCharter(keccak256("e4, chain 1")));
        vm.chainId(CH_B);
        coB = foundCompany(allWeekCharter(keccak256("e4, chain 10")));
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
            admit(both[i], Y);
        }
        vm.chainId(CH_A);
        _unanimous(coA, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (CH_B, address(coB)))));
        vm.chainId(CH_B);
        _unanimous(coB, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (CH_A, address(coA)))));
        vm.chainId(CH_A);
        give(tok, X, address(bookA), 1e24);
        xt = new E4StopTok(X);
        xt.mint(X, 1e24);
        vm.prank(X);
        xt.approve(address(bookA), type(uint256).max);
        yt = new E4StopTok(Y);
        yt.mint(Y, 1e24);
        vm.prank(Y);
        yt.approve(address(bookA), type(uint256).max);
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

    /// s9, a transfer, steps 1 and 2: three seats of A for X; chain 10's
    /// hold ends 600 seconds before the hold and the lock on chain 1.
    function _sellCourse(address token)
        internal
        returns (bytes32 deal, uint256 fA, uint256 lA, uint256 fB, uint256 untilA, uint256 untilB)
    {
        vm.chainId(CH_A);
        vm.prank(X);
        uint256 bidId = bookA.bidAcross(token, 100, 3, X, l1(S1), vm.getBlockTimestamp() + 2 * WINDOW);
        approveBook(coA, bookA, A, 3);
        untilA = now_() + 2 * WINDOW;
        vm.prank(A);
        (deal, fA, lA) = bookA.sellAcross(bidId, 3, OUT, untilOfBid(bookA, bidId));
        vm.chainId(CH_B);
        approveBook(coB, bookB, A, 3);
        untilB = untilA - 600;
        vm.prank(A);
        fB = bookB.freeze(deal, X, 3, l1(S1), untilB);
    }

    /// s9 a transfer, steps 1 to 4 as written, and what step 3 reads.
    function test_e4_theTransferCourse_asWritten() public {
        uint256 x0 = tok.balanceOf(X);
        (bytes32 deal, uint256 fA, uint256 lA, uint256 fB, uint256 untilA, uint256 untilB) =
            _sellCourse(address(tok));
        // step 3, chain 1
        vm.chainId(CH_A);
        assertEq(copies.copyOf(address(coA), CH_B), address(coB));
        FreezeV memory a = freezeV(bookA, fA);
        assertEq(a.seller, A);
        assertEq(a.to, X);
        assertEq(a.seats, 3);
        assertEq(a.deal, deal);
        assertEq(a.signers.length, 1);
        assertEq(a.signers[0], S1);
        assertEq(a.until, untilA);
        assertTrue(a.live);
        LockV memory k = lockV(bookA, lA);
        assertEq(k.payer, X);
        assertEq(k.amount, 300);
        assertEq(k.payee, OUT);
        assertEq(k.deal, deal);
        assertEq(k.signers.length, 0, "the lock of a sale names none");
        assertEq(k.until, untilA, "one until");
        assertTrue(k.live);
        (uint256 mine,) = heldBy(coA, A, address(bookA));
        assertEq(mine, 3);
        assertEq(coA.successor(), address(0));
        // step 3, chain 10
        vm.chainId(CH_B);
        assertEq(copies.copyOf(address(coB), CH_A), address(coA));
        FreezeV memory b = freezeV(bookB, fB);
        assertEq(b.to, X);
        assertEq(b.seats, 3);
        assertEq(b.deal, deal);
        assertEq(b.until, untilB);
        assertLt(b.until, a.until);
        assertEq(coB.successor(), address(0));
        // the buyer signs; step 4: chain 10, then chain 1
        bytes[] memory rc = r1(k1, deal);
        bookB.release(fB, rc);
        vm.chainId(CH_A);
        bookA.release(fA, rc);
        assertEq(coA.seatsOf(X), 3);
        assertEq(coB.seatsOf(X), 3);
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(x0 - tok.balanceOf(X), 300);
        assertFalse(lockV(bookA, lA).live);
    }

    /// s12: "whoever can stop the token's transfers there, the buying side
    /// or the selling, stops the whole release ... a token whose transfers
    /// the buying or subscribing side can stop lets that side keep those
    /// seats and take its money back at `until`".
    function test_e4_aBuyerThatStopsTheToken_keepsChainTensSeats_andHasItsPriceBack() public {
        uint256 x0 = xt.balanceOf(X);
        (bytes32 deal, uint256 fA, uint256 lA, uint256 fB, uint256 untilA,) = _sellCourse(address(xt));
        bytes[] memory rc = r1(k1, deal);
        vm.chainId(CH_B);
        bookB.release(fB, rc);
        vm.chainId(CH_A);
        vm.prank(X);
        xt.stop(OUT, true);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        bookA.release(fA, rc);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        bookA.collect(lA, rc);
        vm.warp(untilA + 1);
        bookA.thaw(fA);
        bookA.unlock(lA);
        assertEq(xt.balanceOf(X), x0, "the buyer has its price back");
        assertEq(coA.seatsOf(X), 0);
        assertEq(coA.seatsOf(A), 10);
        vm.chainId(CH_B);
        assertEq(coB.seatsOf(X), 3, "and keeps chain 10's seats");
        assertEq(coB.seatsOf(A), 7);
    }

    /// s12: "where nobody does, the money returns while the seats have
    /// changed hands ... on the other chains by the same receipt".
    function test_e4_aReceiptCarriedToChainTenAlone_theMoneyReturns() public {
        uint256 x0 = tok.balanceOf(X);
        (bytes32 deal, uint256 fA, uint256 lA, uint256 fB, uint256 untilA,) = _sellCourse(address(tok));
        vm.chainId(CH_B);
        bookB.release(fB, r1(k1, deal));
        vm.chainId(CH_A);
        vm.warp(untilA + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        bookA.release(fA, r1(k1, deal));
        bookA.thaw(fA);
        bookA.unlock(lA);
        assertEq(tok.balanceOf(X), x0);
        assertEq(tok.balanceOf(OUT), 0);
        assertEq(coA.seatsOf(X), 0);
        vm.chainId(CH_B);
        assertEq(coB.seatsOf(X), 3);
    }

    /// s8: "A buyer ... that shows its receipt late risks its own seats
    /// alone: those of every chain whose last second passes before the
    /// receipt reaches it." First shown on chain 1 after chain 10's last second.
    function test_e4_aReceiptFirstShownAfterChainTensLastSecond_paysForChainOneAlone() public {
        uint256 x0 = tok.balanceOf(X);
        (bytes32 deal, uint256 fA,, uint256 fB,, uint256 untilB) = _sellCourse(address(tok));
        bytes[] memory rc = r1(k1, deal);
        vm.warp(untilB + 1);
        vm.chainId(CH_A);
        bookA.release(fA, rc);
        assertEq(coA.seatsOf(X), 3);
        assertEq(tok.balanceOf(OUT), 300, "the seller is paid");
        vm.chainId(CH_B);
        vm.expectRevert(ChelekBook.TooLate.selector);
        bookB.release(fB, rc);
        bookB.thaw(fB);
        assertEq(coB.seatsOf(X), 0, "chain 10's seats are the buyer's loss");
        assertEq(coB.seatsOf(A), 10);
        assertEq(x0 - tok.balanceOf(X), 300);
    }

    function _minting(Chelek c, ChelekBook b, address token, bytes32 deal, uint256 until)
        internal
        returns (uint256 pid)
    {
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(Y, address(b), 5, 0);
        vm.prank(A);
        pid = c.propose(0, oneCall(address(b), noteData(deal, l1(S1), until)), token, 0, issue, keccak256("e4 m"));
        vm.prank(A);
        c.affirm(pid);
        vm.prank(B);
        c.affirm(pid);
    }

    /// s9 a minting as written, the subscriber stopping the token's
    /// transfers to the wallet before its receipt lands: on the chain of the
    /// money the minting cannot pay and so mints nothing; the other chain,
    /// which holds no money, mints on the receipt; the money returns at the
    /// lock's `until`.
    function test_e4_aSubscriberThatStopsTheToken_mintsNothingOnTheChainOfTheMoney_andHasItsMoneyBack() public {
        uint256 y0 = yt.balanceOf(Y);
        vm.chainId(CH_A);
        uint256 e = expiryOf(coA, post(coA, A, oneCall(address(0x1), hex"")));
        uint256 lockUntil = e + 3600;
        vm.prank(Y);
        (bytes32 deal, uint256 lid) = bookA.subscribeAcross(address(yt), 500, 1, Y, l1(S1), lockUntil);
        uint256 pidA = _minting(coA, bookA, address(yt), deal, e - 600);
        vm.chainId(CH_B);
        uint256 pidB = _minting(coB, bookB, address(yt), deal, e - 1200);
        warpPast(coB, pidB);
        coB.finalize(pidB);
        vm.chainId(CH_A);
        coA.finalize(pidA);
        assertEq(coA.standing(), pidA + 1, "standing() answers the id plus one");
        bytes[] memory rc = r1(k1, deal);
        address walletA = coA.wallet();
        vm.prank(Y);
        yt.stop(walletA, true);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        bookA.mint(pidA, rc);
        vm.chainId(CH_B);
        bookB.mint(pidB, rc);
        vm.chainId(CH_A);
        // while the minting stands the price leaves the book only with its seats
        vm.expectRevert(ChelekBook.TooEarly.selector);
        bookA.collect(lid, rc);
        // past the minting's window collect may pay, and cannot either
        vm.warp(expiryOf(coA, pidA) + 1);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        bookA.collect(lid, rc);
        vm.warp(lockUntil + 1);
        bookA.unlock(lid);
        assertEq(yt.balanceOf(Y), y0, "the subscriber has its money back");
        assertEq(yt.balanceOf(coA.wallet()), 0);
        assertEq(coA.seatsOf(Y), 0, "no seat where the money did not move");
        vm.chainId(CH_B);
        assertEq(coB.seatsOf(Y), 5);
    }

    /// s9 a minting as written, every step cooperating, on two chains.
    function test_e4_theMintingCourse_asWritten() public {
        uint256 y0 = tok.balanceOf(Y);
        vm.chainId(CH_A);
        give(tok, Y, address(bookA), 1e24);
        y0 = tok.balanceOf(Y);
        uint256 e = expiryOf(coA, post(coA, A, oneCall(address(0x1), hex"")));
        uint256 lockUntil = e + 3600;
        vm.prank(Y);
        (bytes32 deal, uint256 lid) = bookA.subscribeAcross(address(tok), 500, 1, Y, l1(S1), lockUntil);
        uint256 pidA = _minting(coA, bookA, address(tok), deal, e - 600);
        vm.chainId(CH_B);
        uint256 pidB = _minting(coB, bookB, address(tok), deal, e - 1200);
        warpPast(coB, pidB);
        coB.finalize(pidB);
        vm.chainId(CH_A);
        coA.finalize(pidA);
        LockV memory k = lockV(bookA, lid);
        assertEq(k.signers.length, 1);
        assertEq(k.signers[0], S1);
        assertEq(k.payee, coA.wallet());
        bytes[] memory rc = r1(k1, deal);
        bookA.mint(pidA, rc); // pays the subscription in the same call
        vm.chainId(CH_B);
        bookB.mint(pidB, rc);
        vm.chainId(CH_A);
        assertFalse(lockV(bookA, lid).live);
        assertEq(tok.balanceOf(coA.wallet()), 500);
        assertEq(y0 - tok.balanceOf(Y), 500);
        assertEq(coA.seatsOf(Y), 5);
        vm.chainId(CH_B);
        assertEq(coB.seatsOf(Y), 5);
    }
}

/// Reader E, round 4: the standard's document s8 Keys on a company's own
/// record, one hand-on and three, read at a table where the company holds seats.
contract E4ReaderKeys is AcrossBase {
    function setUp() public {
        setUpAcross();
    }

    function test_e4_aCompanysRecord_oneHopThenThree_actsAtATableItHoldsSeatsAt() public {
        putFamily();
        GaleedSuccessionBook sb = GaleedSuccessionBook(SUCCESSION);
        Chelek t2 = foundCompany(allWeekCharter(keccak256("e4, a table the company holds seats at")));
        vm.prank(A);
        t2.transferSeats(address(co), 2);
        address K1 = address(0xE41);
        address K2 = address(0xE42);
        address K3 = address(0xE43);
        uint256 id = post(co, A, oneCall(SUCCESSION, abi.encodeWithSelector(bytes4(0xa8788022), K1)));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        vm.prank(C);
        co.affirm(id);
        co.executeProposal(id);
        assertEq(sb.current(address(co)), address(co), "a declaration alone hands nothing on");
        vm.prank(K1);
        sb.accede(address(co));
        assertEq(sb.current(address(co)), K1, "one hop: the acceding address");
        uint256 snap = vm.snapshotState();
        vm.prank(K1);
        t2.transferSeatsFrom(address(co), K1, 1);
        assertEq(t2.seatsOf(K1), 1, "K1 gathers at the other table");
        vm.revertToState(snap);
        handOnFamily(K1, K2);
        handOnFamily(K2, K3);
        assertEq(sb.current(address(co)), K3, "three hops: the end of the hand-ons");
        assertEq(sb.root(K3), address(co));
        vm.prank(K1);
        vm.expectRevert(Chelek.NotCurrent.selector);
        t2.transferSeatsFrom(address(co), K1, 1);
        vm.prank(K2);
        vm.expectRevert(Chelek.NotCurrent.selector);
        t2.transferSeatsFrom(address(co), K2, 1);
        vm.prank(K3);
        t2.transferSeatsFrom(address(co), K3, 2);
        assertEq(t2.seatsOf(K3), 2);
        assertEq(t2.seatsOf(address(co)), 0);
    }
}

// rerun after the list step
