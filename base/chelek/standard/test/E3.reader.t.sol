// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Vm} from "forge-std/Vm.sol";
import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// Reader E, round 3: sentences of docs/chelek-book-v1.md run against the
/// book. Single chain: the release that pays, its log order, a `collect`
/// tried first in the lock's last second and refused, and the minting in
/// the note's last second paying its subscription in the same call.
contract E3ReaderOneChain is AcrossBase {
    bytes32 internal constant RELEASED = keccak256("Released(uint256,bytes32)");
    bytes32 internal constant COLLECTED = keccak256("Collected(uint256,bytes32)");
    bytes32 internal constant TRANSFER = keccak256("Transfer(address,address,uint256)");
    bytes32 internal constant SEATS_HELD = keccak256("SeatsHeld(address,address,uint256)");
    bytes32 internal constant TRANSFERRED = keccak256("Transferred(address,address,uint256)");

    function setUp() public {
        setUpAcross();
    }

    function _sale(uint256 n, uint256 hold) internal returns (bytes32 deal, uint256 fid, uint256 lid, uint256 until) {
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), hold);
        approveBook(co, book, A, n);
        until = now_() + hold;
        (deal, fid, lid) = sellAcrossAs(A, bidId, n, OUT);
    }

    /// s6 `release` row, s11 last paragraph: one call, `Released`, then
    /// `Collected`, then the token's move to the payee, then the company's
    /// release of the hold and the move of the seats.
    function test_e3_theReleaseThatPays_logOrder_withTheTokenAndTheCompany() public {
        (bytes32 deal, uint256 fid, uint256 lid,) = _sale(2, WINDOW);
        vm.recordLogs();
        book.release(fid, r1(k1, deal));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        uint256 iRel = type(uint256).max;
        uint256 iCol = type(uint256).max;
        uint256 iTok = type(uint256).max;
        uint256 iHeld = type(uint256).max;
        uint256 iMove = type(uint256).max;
        for (uint256 i = 0; i < logs.length; i++) {
            bytes32 t0 = logs[i].topics[0];
            if (logs[i].emitter == address(book) && t0 == RELEASED) iRel = i;
            if (logs[i].emitter == address(book) && t0 == COLLECTED) iCol = i;
            if (logs[i].emitter == address(tok) && t0 == TRANSFER) iTok = i;
            if (logs[i].emitter == address(co) && t0 == SEATS_HELD) iHeld = i;
            if (logs[i].emitter == address(co) && t0 == TRANSFERRED) iMove = i;
        }
        assertLt(iRel, iCol, "Released before Collected");
        assertLt(iCol, iTok, "Collected before the token moves");
        assertLt(iTok, iHeld, "the price moves before the company releases the hold");
        assertLt(iHeld, iMove, "and the seats move last");
        assertEq(uint256(logs[iCol].topics[1]), lid);
        assertEq(address(uint160(uint256(logs[iTok].topics[2]))), OUT, "paid to the sale's `to`");
        assertEq(abi.decode(logs[iTok].data, (uint256)), 200);
    }

    /// s7: on the chain of the money the seats and their price move
    /// together or not at all. Where the receipt is first carried to
    /// `collect` in the lock's last second, it is refused and pays nothing;
    /// where nobody releases in that second, the seats come back to the
    /// seller at the thaw and the price to the buyer at the unlock.
    function test_e3_collectInTheLastSecond_isRefused_andWithoutARelease_bothGoBack() public {
        uint256 x0 = tok.balanceOf(X);
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(3, WINDOW);
        vm.warp(until);
        vm.prank(A); // the seller, holding a receipt the buyer showed elsewhere
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 0);
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fid, r1(k1, deal));
        book.thaw(fid);
        book.unlock(lid);
        assertEq(co.seatsOf(A), 10, "the seats stayed the seller's");
        assertEq(co.seatsOf(X), 0);
        assertEq(x0 - tok.balanceOf(X), 200, "the price of three is back; two stay bid");
        assertEq(tok.balanceOf(OUT), 0);
    }

    /// The buyer's release in the same last second, after the seller's
    /// refused collect, pays the price once and moves the seats.
    function test_e3_collectInTheLastSecond_isRefused_thenTheBuyersReleasePaysAndMoves() public {
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(3, WINDOW);
        vm.warp(until);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k1, deal));
        vm.prank(X);
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 300, "paid once");
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatsOf(A), 7);
        assertFalse(lockV(book, lid).live);
    }

    /// s8 and s9 (minting, step 2): a subscriber that fires the minting in
    /// the note's last second, on the chain of the money, pays its
    /// subscription in the same call; nothing is left to collect.
    function test_e3_aMintingInTheNotesLastSecond_paysTheSubscriptionInTheSameCall() public {
        uint256 y0 = tok.balanceOf(Y);
        uint256 lockUntil = expiryOf(co, post(co, A, oneCall(address(0x1), hex"")));
        (bytes32 deal, uint256 lid) = subscribeAs(Y, 500, l1(S1), lockUntil);
        uint256 pid = postMint(Y, 5, deal, l1(S1), lockUntil - 600);
        passAndFinalize(co, pid);
        vm.warp(lockUntil - 600);
        vm.prank(Y);
        book.mint(pid, r1(k1, deal));
        assertEq(co.seatsOf(Y), 5);
        assertEq(tok.balanceOf(co.wallet()), 500, "the wallet is paid");
        vm.warp(lockUntil - 600 + 12);
        vm.prank(A); // any holder's client
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r1(k1, deal));
        assertEq(y0 - tok.balanceOf(Y), 500);
    }

}

/// Reader E, round 3, two chains: s12 "carried in the last seconds of the
/// chain of the money it mints there and on no other chain". A subscription
/// with two signers on chain 1 (the money), its minting posted on chain 1
/// and on chain 10 with the earlier note on chain 10 (s8); the last signer
/// holds the receipt and first shows it at `mint` on chain 1 after chain
/// 10's last second. Chain 1 mints and pays the subscription in the same
/// call; chain 10 mints nothing.
contract E3ReaderTwoChains is AcrossBase {
    uint256 internal constant CH_A = 1;
    uint256 internal constant CH_B = 10;

    Chelek internal coA;
    Chelek internal coB;
    ChelekBook internal bookA;
    ChelekBook internal bookB;

    function setUp() public {
        setUpAcross();
        vm.chainId(CH_A);
        coA = foundCompany(allWeekCharter(keccak256("e3, chain 1")));
        vm.chainId(CH_B);
        coB = foundCompany(allWeekCharter(keccak256("e3, chain 10")));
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
        give(tok, X, address(bookA), 1e24);
        give(tok, Y, address(bookA), 1e24);
    }

    function _mintingAt(Chelek c, ChelekBook b, bytes32 deal, address[] memory signers, uint256 until)
        internal
        returns (uint256 pid)
    {
        Chelek.Issue[] memory issue = new Chelek.Issue[](2);
        issue[0] = Chelek.Issue(X, address(b), 5, 0);
        issue[1] = Chelek.Issue(Y, address(b), 1, 0);
        vm.prank(A);
        pid = c.propose(0, oneCall(address(b), noteData(deal, signers, until)), address(tok), 0, issue, keccak256("m"));
        vm.prank(A);
        c.affirm(pid);
        vm.prank(B);
        c.affirm(pid);
    }

    function test_e3_theLastSigner_inTheLastSecondsOfTheChainOfTheMoney_mintsThereAlone() public {
        uint256 x0 = tok.balanceOf(X);
        uint256 y0 = tok.balanceOf(Y);
        vm.chainId(CH_A);
        // X subscribes on chain 1 for six seats, X's signer and Y's both to sign
        vm.prank(X);
        (, uint256 lk) = bookA.subscribeAcross(address(tok), 10, 6, X, l2(S1, S2), now_() + 40 * WINDOW);
        LockV memory kv = lockV(bookA, lk);
        // a proposal posted this second expires at `e` on either chain (one charter shape)
        uint256 e = expiryOf(coA, post(coA, A, oneCall(address(0x1), hex"")));
        assertLt(e, kv.until, "the lock outlives both mintings");
        uint256 pidA = _mintingAt(coA, bookA, kv.deal, kv.signers, e);
        vm.chainId(CH_B);
        uint256 pidB = _mintingAt(coB, bookB, kv.deal, kv.signers, e - 600); // earlier, as s8 asks
        assertEq(expiryOf(coB, pidB), e);
        warpPast(coB, pidB);
        coB.finalize(pidB);
        vm.chainId(CH_A);
        coA.finalize(pidA);
        uint256 countA = coA.seatCount();
        uint256 countB = coB.seatCount();
        // X signed and handed its signature over; Y signs last and waits past chain 10's last second
        bytes[] memory receipt = r2(k1, k2, kv.deal);
        vm.warp(e - 300);
        vm.chainId(CH_A);
        vm.prank(Y);
        bookA.mint(pidA, receipt);
        assertEq(coA.seatCount(), countA + 6, "chain 1 mints");
        assertEq(coA.seatsOf(X), 5);
        assertEq(tok.balanceOf(coA.wallet()), 60, "the sum due is paid in the minting");
        vm.expectRevert(ChelekBook.NotLive.selector);
        bookA.collect(lk, receipt);
        vm.chainId(CH_B);
        vm.expectRevert(ChelekBook.TooLate.selector);
        bookB.mint(pidB, receipt);
        assertEq(coB.seatCount(), countB, "chain 10 mints nothing");
        assertEq(coB.seatsOf(X), 0);
        assertEq(x0 - tok.balanceOf(X), 60);
        assertEq(y0 - tok.balanceOf(Y), 0);
    }
}

/// A token that calls a recipient with code on every `transfer`, and lets
/// it refuse (the shape of ERC-777's `tokensReceived`).
contract E3HookTok is MockERC20 {
    function transfer(address to, uint256 value) external override returns (bool) {
        _move(msg.sender, to, value);
        if (to.code.length != 0) E3Payee(to).onTokenReceived(msg.sender, value);
        return true;
    }
}

/// The seller's payee: once armed it refuses every arrival but the one its
/// own `collectVia` brings.
contract E3Payee {
    address internal immutable seller;
    bool internal armed;
    bool internal inCollect;

    constructor(address seller_) {
        seller = seller_;
    }

    function arm() external {
        require(msg.sender == seller);
        armed = true;
    }

    function onTokenReceived(address, uint256) external view {
        require(!armed || inCollect, "refused");
    }

    function collectVia(ChelekBook b, uint256 lockId, bytes[] calldata sigs) external {
        require(msg.sender == seller);
        inCollect = true;
        b.collect(lockId, sigs);
        inCollect = false;
    }
}

/// Reader E, round 3: on the chain of the money the seller's payee is paid
/// inside the buyer's `release`, and nothing else pays it. A payee that
/// can refuse an arrival lets the seller refuse every release while the
/// lock stands; its own `collect` in the lock's last second is refused; the
/// hold then thaws back to the seller and the lock returns the price to the
/// buyer. No key changes anywhere.
contract E3ReaderPayeeRefusal is AcrossBase {
    uint256 internal constant CH_A = 1;
    uint256 internal constant CH_B = 10;

    Chelek internal coA;
    Chelek internal coB;
    ChelekBook internal bookA;
    ChelekBook internal bookB;
    E3HookTok internal hk;

    function setUp() public {
        setUpAcross();
        vm.chainId(CH_A);
        coA = foundCompany(allWeekCharter(keccak256("e3 payee, chain 1")));
        vm.chainId(CH_B);
        coB = foundCompany(allWeekCharter(keccak256("e3 payee, chain 10")));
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
        hk = new E3HookTok();
        hk.mint(X, 1e24);
        vm.prank(X);
        hk.approve(address(bookA), type(uint256).max);
    }

    /// The course of s9 step by step: the buyer's client reads every chain
    /// (a simulated release on chain 1 goes through), signs, and carries the
    /// receipt to chain 10 first and then to chain 1. The seller arms its
    /// payee once the receipt is public; the buyer's release on chain 1
    /// fails; the seller's collect in the lock's last second is refused, and
    /// the deal on chain 1 lapses whole.
    function test_e3_aRefusingPayee_takesNothing_andTheBuyerHasItsMoneyBackOnTheChainOfTheMoney() public {
        uint256 x0 = hk.balanceOf(X);
        vm.chainId(CH_A);
        vm.prank(X);
        uint256 bidId = bookA.bidAcross(address(hk), 100, 3, X, l1(S1), vm.getBlockTimestamp() + 2 * WINDOW);
        E3Payee payee = new E3Payee(A);
        approveBook(coA, bookA, A, 3);
        uint256 untilA = now_() + 2 * WINDOW;
        vm.prank(A);
        (bytes32 deal, uint256 fA, uint256 lockA) = bookA.sellAcross(bidId, 3, address(payee), untilOfBid(bookA, bidId));
        vm.chainId(CH_B);
        approveBook(coB, bookB, A, 3);
        vm.prank(A);
        uint256 fB = bookB.freeze(deal, X, 3, l1(S1), now_() + WINDOW);
        // step 3: the buyer's client simulates the release on chain 1, which goes through
        bytes[] memory receipt = r1(k1, deal);
        vm.chainId(CH_A);
        uint256 snap = vm.snapshotState();
        bookA.release(fA, receipt);
        assertEq(coA.seatsOf(X), 3, "the simulation moves the seats");
        vm.revertToState(snap);
        // step 4: chain 10 first
        vm.chainId(CH_B);
        bookB.release(fB, receipt);
        assertEq(coB.seatsOf(X), 3);
        // the receipt is public; the seller arms its payee on chain 1
        vm.chainId(CH_A);
        vm.prank(A);
        payee.arm();
        vm.prank(X);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        bookA.release(fA, receipt);
        vm.warp(untilA - 600);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        bookA.release(fA, receipt); // and again, by anyone
        // the lock's last second: the seller's own collection is refused
        vm.warp(untilA);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        payee.collectVia(bookA, lockA, receipt);
        assertEq(hk.balanceOf(address(payee)), 0, "the seller has nothing");
        // the next second the buyer's release is too late; the hold thaws and the lock returns the price
        vm.warp(untilA + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        bookA.release(fA, receipt);
        bookA.thaw(fA);
        bookA.unlock(lockA);
        assertEq(coA.seatsOf(A), 10, "chain 1: the seller kept its seats");
        assertEq(coA.seatsOf(X), 0, "chain 1: the buyer has none");
        assertEq(hk.balanceOf(X), x0, "the buyer has its whole price back");
        vm.chainId(CH_B);
        assertEq(coB.seatsOf(X), 3, "chain 10: the seats the seller let go");
    }

    /// The contrast: with a plain token the payee cannot refuse, and the
    /// buyer's release on chain 1 pays and moves the seats whatever the seller does.
    function test_e3_contrast_aPlainToken_theBuyersReleaseGoesThrough() public {
        vm.chainId(CH_A);
        give(tok, X, address(bookA), 1e24);
        vm.prank(X);
        uint256 bidId = bookA.bidAcross(address(tok), 100, 3, X, l1(S1), vm.getBlockTimestamp() + 2 * WINDOW);
        E3Payee payee = new E3Payee(A);
        approveBook(coA, bookA, A, 3);
        vm.prank(A);
        (bytes32 deal, uint256 fA,) = bookA.sellAcross(bidId, 3, address(payee), untilOfBid(bookA, bidId));
        vm.prank(A);
        payee.arm();
        vm.prank(X);
        bookA.release(fA, r1(k1, deal));
        assertEq(coA.seatsOf(X), 3);
        assertEq(tok.balanceOf(address(payee)), 300);
    }
}

/// Reader E, round 3: two sentences of docs/chelek-standard-v1.md.
contract E3ReaderStandard is AcrossBase {
    uint256 internal constant PROPOSALS_SLOT = 64;
    uint256 internal constant PROPOSAL_SLOTS = 13;
    uint256 internal constant AFFIRMERS_MEMBER = 11;
    uint256 internal constant CAP = 1 << 24;
    uint256 internal constant ROOM = CAP - 21_000 - 36 * 16;

    function setUp() public {
        setUpAcross();
    }

    function _append(uint256 pid, uint256 k) internal {
        uint256 lenSlot = uint256(keccak256(abi.encode(PROPOSALS_SLOT))) + pid * PROPOSAL_SLOTS + AFFIRMERS_MEMBER;
        uint256 len = uint256(vm.load(address(co), bytes32(lenSlot)));
        uint256 data = uint256(keccak256(abi.encode(lenSlot)));
        for (uint256 i = 0; i < k; i++) {
            address a = address(uint160(uint256(keccak256(abi.encode("e3 relay", i)))));
            vm.store(address(co), bytes32(data + len + i), bytes32(uint256(uint160(a))));
        }
        vm.store(address(co), bytes32(lenSlot), bytes32(len + k));
    }

    function _fits(bytes memory call) internal returns (bool ok) {
        vm.cool(address(co));
        vm.cool(address(logic));
        vm.cool(address(tok));
        (ok,) = address(co).call{gas: ROOM}(call);
    }

    function _least(uint256 id, bytes memory call) internal returns (uint256) {
        uint256 lo = 0;
        uint256 hi = 6000;
        while (hi - lo > 8) {
            uint256 mid = (lo + hi) / 2;
            uint256 snap = vm.snapshotState();
            _append(id, mid);
            bool ok = _fits(call);
            vm.revertToState(snap);
            if (ok) lo = mid;
            else hi = mid;
        }
        return hi + 2;
    }

    /// s3: the count of affirmers at which the finalization, and the
    /// execution of the same pending structural proposal, stop fitting.
    function test_e3_relayThresholds_finalizeAndExecute() public {
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0xBEEF)))));
        affirmMajority(id);
        warpPast(co, id);
        uint256 f = _least(id, abi.encodeCall(Chelek.finalize, (id)));
        uint256 x = _least(id, abi.encodeCall(Chelek.executeProposal, (id)));
        emit log_named_uint("finalize stops fitting at (affirmers)", f);
        emit log_named_uint("executeProposal of the pending proposal stops fitting at (affirmers)", x);
    }

    /// s8 Keys: a company's record handed on three times. After the
    /// company's own declaration and two more hand-ons, `current(company)`
    /// is a key neither the company nor the acceding address declared.
    function test_e3_aRecordHandedOnThrice_currentIsTheThirdKey() public {
        putFamily();
        address K1 = address(0xC1);
        address K2 = address(0xC2);
        address K3 = address(0xC3);
        uint256 id = post(co, A, oneCall(SUCCESSION, abi.encodeWithSelector(bytes4(0xa8788022), K1)));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        vm.prank(C);
        co.affirm(id);
        co.executeProposal(id); // every seat: at once
        vm.prank(K1);
        GaleedSuccessionBook(SUCCESSION).accede(address(co));
        assertEq(GaleedSuccessionBook(SUCCESSION).current(address(co)), K1, "the acceding address");
        handOnFamily(K1, K2);
        assertEq(GaleedSuccessionBook(SUCCESSION).current(address(co)), K2, "handed on by the acceding address's own declare");
        handOnFamily(K2, K3);
        assertEq(GaleedSuccessionBook(SUCCESSION).current(address(co)), K3, "handed on by K2's declare");
        assertEq(GaleedSuccessionBook(SUCCESSION).root(K3), address(co));
    }
}
