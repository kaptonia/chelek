// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekLedger} from "../src/ChelekLedger.sol";
import {MockERC20} from "./MockERC20.sol";

/// On its first armed transfer, tries every target/payload in turn and records each outcome.
contract MultiReentrant is MockERC20 {
    address[] public targets;
    bytes[] public payloads;
    bool[] public results;
    bool public armed;
    bool public sawPaying;
    Chelek public co;

    function arm(Chelek co_, address[] calldata t, bytes[] calldata p) external {
        co = co_;
        delete targets;
        delete payloads;
        delete results;
        for (uint256 i = 0; i < t.length; i++) {
            targets.push(t[i]);
            payloads.push(p[i]);
        }
        armed = true;
    }

    function resultCount() external view returns (uint256) {
        return results.length;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        _move(msg.sender, to, value);
        if (armed) {
            armed = false;
            sawPaying = co.paying();
            for (uint256 i = 0; i < targets.length; i++) {
                (bool ok,) = targets[i].call(payloads[i]);
                results.push(ok);
            }
        }
        return true;
    }
}

/// A token whose issuer can freeze an address both ways (USDC-style blacklist).
contract BlockToken is MockERC20 {
    mapping(address => bool) public blocked;

    function setBlocked(address a, bool b) external {
        blocked[a] = b;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        require(!blocked[msg.sender] && !blocked[to], "blocked");
        _move(msg.sender, to, value);
        return true;
    }
}

/// Fee taken from the recipient: the sender is debited exactly `value`.
contract RecipientFeeToken is MockERC20 {
    function transfer(address to, uint256 value) external override returns (bool) {
        _move(msg.sender, to, value);
        if (value != 0) _move(to, address(0xFEE), 1);
        return true;
    }
}

contract Sink {
    fallback() external payable {}
}

/// The sixth review seat's attack tests on the 2026-09-25 batch (booking folded into
/// withdrawals and spends, the retention structural): re-entry from inside a
/// booking, calls of an executing proposal, the `pay` decoding edges, the
/// pre-mint seat count, slices after a booking, and the one finding, a
/// frozen wallet holding a token's withdrawals while a retention rule stands.
contract ChelekReview6 is ChelekBase {
    Chelek internal co;
    ChelekWallet internal w;
    address internal L;
    address internal D = address(0xD0D);

    function setUp() public {
        setUpBase();
        vm.chainId(1);
        co = foundDefault();
        w = ChelekWallet(co.wallet());
        L = co.ledger();
    }

    function _passMajority(Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(co, A, calls);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
    }

    function _setRetention(address token, uint16 bps, uint256 cap, uint32 period) internal {
        _passMajority(oneCall(address(co), abi.encodeCall(Chelek.setRetention, (token, bps, cap, period))));
    }

    function _payCall(address token, address to, uint256 amt) internal view returns (Chelek.Call[] memory) {
        return oneCall(address(w), abi.encodeCall(ChelekWallet.pay, (token, to, amt)));
    }

    function _reentryBattery(MultiReentrant rt) internal view returns (address[] memory t, bytes[] memory p) {
        t = new address[](10);
        p = new bytes[](10);
        t[0] = address(co);
        p[0] = abi.encodeCall(Chelek.book, (address(rt)));
        t[1] = address(co);
        p[1] = abi.encodeCall(Chelek.book, (address(tok)));
        t[2] = address(co);
        p[2] = abi.encodeCall(Chelek.withdrawFor, (A, address(tok)));
        t[3] = address(co);
        p[3] = abi.encodeCall(Chelek.rescue, (address(tok)));
        t[4] = address(co);
        p[4] = abi.encodeCall(Chelek.executeProposal, (0));
        t[5] = L;
        p[5] = abi.encodeCall(ChelekLedger.pay, (address(tok), address(0xBAD), 1));
        t[6] = address(w);
        p[6] = abi.encodeCall(ChelekWallet.pay, (address(tok), address(0xBAD), 1));
        t[7] = address(w);
        p[7] = abi.encodeCall(ChelekWallet.pull, (address(tok), FA, 1));
        t[8] = address(w);
        p[8] = abi.encodeCall(ChelekWallet.sweep, (address(tok)));
        t[9] = address(co);
        p[9] = abi.encodeCall(Chelek.transferSeats, (address(0xBAD), 1));
    }

    function _assertAllRefused(MultiReentrant rt) internal view {
        assertEq(rt.resultCount(), 10);
        for (uint256 i = 0; i < 10; i++) {
            assertFalse(rt.results(i));
        }
    }

    // (1) re-entry from the only CALL _book makes: the retention transfer, while _paying == 1
    function test_R01_reentry_duringRetentionPay_viaWithdraw_allRefused() public {
        MultiReentrant rt = new MultiReentrant();
        _setRetention(address(rt), 2500, 0, 0);
        tok.mint(L, 2000);
        co.book(address(tok)); // booked tok money at stake
        tok.mint(address(w), 777); // capital at stake
        rt.mint(L, 1000);
        // A holds seats: make the token itself a holder so that sweep passes `holds`
        vm.prank(A);
        co.transferSeats(address(rt), 1);
        (address[] memory t, bytes[] memory p) = _reentryBattery(rt);
        rt.arm(co, t, p);
        vm.prank(B);
        co.withdraw(address(rt));
        assertTrue(rt.sawPaying()); // the window was open, and nothing got through it
        _assertAllRefused(rt);
        assertEq(tok.balanceOf(L), 2000);
        assertEq(co.owed(address(tok)), 2000);
        assertEq(tok.balanceOf(address(w)), 777);
        assertEq(rt.balanceOf(address(w)), 250);
        assertEq(co.owed(address(rt)), 750 - 225); // B took 6/20 of 750
        assertEq(rt.balanceOf(L), co.owed(address(rt)));
    }

    function test_R02_reentry_duringRetentionPay_viaSpendPrebook_allRefused() public {
        MultiReentrant rt = new MultiReentrant();
        _setRetention(address(rt), 2500, 0, 0);
        tok.mint(L, 2000);
        co.book(address(tok));
        rt.mint(L, 1000);
        vm.prank(A);
        co.transferSeats(address(rt), 1);
        uint256 id = post(co, A, _payCall(address(rt), address(0x77), 250));
        warpPast(co, id);
        (address[] memory t, bytes[] memory p) = _reentryBattery(rt);
        rt.arm(co, t, p);
        co.executeProposal(id);
        _assertAllRefused(rt);
        assertEq(rt.balanceOf(address(0x77)), 250);
        assertEq(co.owed(address(rt)), 750);
        assertEq(rt.balanceOf(L), 750);
        assertEq(tok.balanceOf(L), co.owed(address(tok)));
    }

    // (2) proposal calls run after the pre-booking, under the lock and with _paying == 0
    function test_R03_proposalCalls_cannotReachLedgerOrBooking() public {
        tok.mint(L, 2000);
        co.book(address(tok));
        bytes memory reent = abi.encodeWithSelector(Chelek.Reentered.selector);
        bytes[4] memory data = [
            abi.encodeCall(Chelek.book, (address(tok))),
            abi.encodeCall(Chelek.withdrawFor, (A, address(tok))),
            abi.encodeCall(Chelek.rescue, (address(tok))),
            abi.encodeCall(Chelek.withdrawUpTo, (A, address(tok), 1))
        ];
        for (uint256 i = 0; i < 4; i++) {
            uint256 id = post(co, A, oneCall(address(co), data[i]));
            warpPast(co, id);
            vm.expectRevert(abi.encodeWithSelector(Chelek.CallFailed.selector, 0, reent));
            co.executeProposal(id);
        }
        uint256 id2 = post(co, A, oneCall(L, abi.encodeCall(ChelekLedger.pay, (address(tok), address(0xBAD), 1))));
        warpPast(co, id2);
        vm.expectRevert(
            abi.encodeWithSelector(
                Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekLedger.NotPaying.selector)
            )
        );
        co.executeProposal(id2);
        uint256 id3 = post(co, A, oneCall(address(w), abi.encodeCall(ChelekWallet.sweep, (address(tok)))));
        warpPast(co, id3);
        vm.expectRevert(
            abi.encodeWithSelector(
                Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekWallet.NotHolder.selector)
            )
        );
        co.executeProposal(id3);
        assertEq(tok.balanceOf(L), 2000);
    }

    // (3) decoding edges
    function test_R04_decode_exactly36Bytes_bookedThenRolledBack() public {
        _setRetention(address(tok), 2500, 0, 0);
        tok.mint(L, 2000);
        uint256 id = post(
            co, A, oneCall(address(w), abi.encodePacked(ChelekWallet.pay.selector, uint256(uint160(address(tok)))))
        );
        warpPast(co, id);
        vm.expectRevert(); // the wallet refuses 36 bytes of calldata; the booking goes with it
        co.executeProposal(id);
        assertEq(co.bookingCount(address(tok)), 0);
        assertEq(tok.balanceOf(address(w)), 0);
    }

    function test_R05_decode_dirtyHighBits_rolledBack() public {
        tok.mint(address(w), 100);
        tok.mint(L, 2000);
        bytes memory d = abi.encodePacked(
            ChelekWallet.pay.selector,
            (uint256(1) << 200) | uint256(uint160(address(tok))),
            uint256(uint160(address(0x77))),
            uint256(50)
        );
        uint256 id = post(co, A, oneCall(address(w), d));
        warpPast(co, id);
        vm.expectRevert(); // the pre-booking reads the truncated address, the wallet's decoder refuses the dirty word
        co.executeProposal(id);
        assertEq(co.bookingCount(address(tok)), 0);
        assertEq(tok.balanceOf(address(0x77)), 0);
    }

    function test_R06_decode_duplicateTokens_bookOnce_junkTokenNoRetentionState() public {
        MockERC20 junk = new MockERC20();
        tok.mint(address(w), 100);
        tok.mint(L, 2000);
        junk.mint(L, 5);
        Chelek.Call[] memory c = new Chelek.Call[](4);
        c[0] = Chelek.Call(address(w), 0, abi.encodeCall(ChelekWallet.pay, (address(tok), address(0x77), 10)));
        c[1] = Chelek.Call(address(w), 0, abi.encodeCall(ChelekWallet.pay, (address(tok), address(0x78), 10)));
        c[2] = Chelek.Call(address(w), 0, abi.encodeCall(ChelekWallet.pay, (address(junk), address(0x79), 0)));
        c[3] =
            Chelek.Call(address(new Sink()), 0, abi.encodeCall(ChelekWallet.pay, (address(0xdead), address(0x79), 0)));
        uint256 id = post(co, A, c);
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(co.bookingCount(address(tok)), 1);
        assertEq(co.bookingCount(address(junk)), 1);
        assertEq(co.bookingCount(address(0xdead)), 0);
        (uint16 bps, uint256 cap, uint32 period, uint64 start, uint256 retained) = co.retention(address(junk));
        assertEq(uint256(bps) + cap + period + start + retained, 0);
    }

    // balanceOf(ledger) reverting: the proposal dies; the token is the proposer's choice and the wallet's own
    // _transferOrRevert already calls that token, so no third party can make an honest token revert here
    function test_R07_ledgerBlindToken_killsItsOwnSpend() public {
        BlockToken bt = new BlockToken(); // stand-in: revert on balanceOf is modelled by blocking below
        bt.mint(address(w), 100);
        uint256 id = post(co, A, _payCall(address(bt), address(0x77), 10));
        warpPast(co, id);
        vm.mockCallRevert(address(bt), abi.encodeWithSignature("balanceOf(address)", L), "blind");
        vm.expectRevert();
        co.executeProposal(id);
        vm.clearMockedCalls();
        co.executeProposal(id); // nothing burned: the same act passes once the token answers
        assertEq(bt.balanceOf(address(0x77)), 10);
    }

    // (4) phases: the pre-booking reads the pre-mint table
    function test_R08_prebook_usesPreMintSeats() public {
        tok.mint(L, 2000);
        tok.mint(address(w), 0);
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(D, D, 20, 0);
        vm.prank(A);
        uint256 id = co.propose(0, _payCall(address(tok), address(0x77), 0), address(tok), 0, issue, 0);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(co.seatCount(), 40);
        assertEq(co.attributed(D, address(tok)), 0);
        assertEq(co.attributed(A, address(tok)), 1000);
        // a second token not named in any pay is left unbooked and is diluted by the mint (informational)
    }

    // (5) withdraw books first
    function test_R09_withdraw_retentionBeforeShare() public {
        _setRetention(address(tok), 2500, 0, 0);
        tok.mint(L, 2000);
        vm.prank(A);
        co.withdraw(address(tok));
        assertEq(tok.balanceOf(address(w)), 500);
        assertEq(tok.balanceOf(FA), 750);
        assertEq(co.owed(address(tok)), 750);
        assertEq(tok.balanceOf(L), 750);
    }

    function test_R10_withdrawUpTo_sliceAfterBooking_conserves() public {
        vm.startPrank(A);
        co.transferSeats(D, 2); // A 8
        vm.stopPrank();
        tok.mint(L, 1000);
        co.book(address(tok)); // A 8/20 of 1000 = 400
        vm.prank(A);
        co.transferSeats(D, 3); // A 5
        tok.mint(L, 2000); // unbooked; the withdraw books it at A 5/20 = 500
        co.withdrawUpTo(A, address(tok), 1);
        co.withdrawUpTo(A, address(tok), 1);
        co.withdrawUpTo(A, address(tok), 1);
        co.withdrawUpTo(A, address(tok), 1);
        assertEq(tok.balanceOf(FA), 900);
        assertEq(co.attributed(A, address(tok)), 0);
        co.withdrawFor(D, address(tok)); // D: 2/20 of 1000 + 5/20 of 2000
        assertEq(tok.balanceOf(D), 600);
        assertEq(tok.balanceOf(L), co.owed(address(tok)));
        assertEq(co.owed(address(tok)), 3000 - 900 - 600);
    }

    // the arrival goes to the seats of the moment of booking, and a withdraw is now such a moment
    function test_R11_seatsChangedBetweenArrivalAndWithdraw() public {
        tok.mint(L, 2000); // arrives while A holds 10
        vm.prank(A);
        co.transferSeats(D, 10);
        vm.prank(A);
        co.withdraw(address(tok)); // books at the table of now: A has 0
        assertEq(tok.balanceOf(FA), 0);
        assertEq(co.attributed(D, address(tok)), 1000);
    }

    // FINDING: withdrawals of already-booked money now hang on the retention transfer succeeding
    function test_R12_withdrawOfBookedMoney_frozenByDustWhenRetentionTransferFails() public {
        BlockToken bt = new BlockToken();
        _setRetention(address(bt), 2500, 0, 0);
        bt.mint(L, 2000);
        co.book(address(bt)); // 500 to the wallet, 1500 booked; A is owed 750
        assertEq(co.attributed(A, address(bt)), 750);
        bt.setBlocked(address(w), true); // the issuer freezes the wallet (not the ledger, not A)
        bt.mint(address(0xE71), 4);
        vm.prank(address(0xE71));
        bt.transfer(L, 4); // anyone: 4 wei of dust, retention 1 wei
        vm.prank(A);
        vm.expectRevert(ChelekLedger.TransferFailed.selector);
        co.withdraw(address(bt)); // A's booked 750 cannot leave
        vm.expectRevert(ChelekLedger.TransferFailed.selector);
        co.withdrawUpTo(A, address(bt), 1);
        vm.prank(B);
        vm.expectRevert(ChelekWallet.TransferFailed.selector);
        w.sweep(address(bt)); // the sweep cannot clear the arrival: the wallet itself is frozen
        // dust below the retention's grain does not freeze: 3 wei retains 0
        // recovery only by a structural act (majority, a full window)
        _setRetention(address(bt), 0, 0, 0);
        vm.prank(A);
        co.withdraw(address(bt));
        assertEq(bt.balanceOf(FA), 751); // 750 + floor(10/20 of the 4 wei dust)
    }

    function test_R13_recipientFeeToken_retentionAndWithdraw() public {
        RecipientFeeToken ft = new RecipientFeeToken();
        _setRetention(address(ft), 2500, 0, 0);
        ft.mint(L, 2000);
        vm.prank(A);
        co.withdraw(address(ft));
        assertEq(ft.balanceOf(address(w)), 499);
        assertEq(ft.balanceOf(FA), 749);
        assertEq(ft.balanceOf(L), co.owed(address(ft)));
    }

    // (6) setRetention is the eighth structural selector
    function test_R14_setRetention_structural_managerRefused() public {
        string[] memory tags = new string[](0);
        _passMajority(oneCall(address(co), abi.encodeCall(Chelek.appoint, (D, tags))));
        vm.prank(D);
        vm.expectRevert(Chelek.ManagerStructural.selector);
        co.propose(
            0,
            oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), 1, 0, 0))),
            address(0),
            0,
            noIssue(),
            0
        );
        // a manager's spend still books first, under the rule the table set
        _setRetention(address(tok), 2500, 0, 0);
        tok.mint(L, 2000);
        vm.prank(D);
        uint256 id = co.propose(0, _payCall(address(tok), address(0x77), 500), address(0), 0, noIssue(), 0);
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(tok.balanceOf(address(0x77)), 500);
    }

    // INFO: a holder's sweep of an empty wallet books a pending arrival retention-free
    function test_R15_emptySweep_booksPendingArrivalWithoutRetention() public {
        _setRetention(address(tok), 2500, 0, 0);
        tok.mint(L, 2000);
        vm.prank(C);
        w.sweep(address(tok));
        assertEq(tok.balanceOf(address(w)), 0);
        assertEq(co.owed(address(tok)), 2000);
    }

    // INFO: attributed() omits the unbooked arrival that a withdraw now pays
    function test_R16_attributedView_lagsWithdraw() public {
        tok.mint(L, 2000);
        assertEq(co.attributed(A, address(tok)), 0);
        vm.prank(A);
        co.withdraw(address(tok));
        assertEq(tok.balanceOf(FA), 1000);
    }

    // retention cap: pre-booking a spend's token consumes the period cap like any booking, no more
    function test_R17_capAccounting_underPrebook() public {
        _setRetention(address(tok), 10000, 300, 1 days);
        tok.mint(L, 1000);
        uint256 id = post(co, A, _payCall(address(tok), address(0x77), 300));
        warpPast(co, id);
        co.executeProposal(id);
        (,,,, uint256 retained) = co.retention(address(tok));
        assertEq(retained, 300);
        assertEq(co.owed(address(tok)), 700);
        tok.mint(L, 1000);
        co.withdrawFor(A, address(tok));
        assertEq(tok.balanceOf(address(w)), 0);
        assertEq(co.owed(address(tok)) + tok.balanceOf(FA), 1700);
    }
}
