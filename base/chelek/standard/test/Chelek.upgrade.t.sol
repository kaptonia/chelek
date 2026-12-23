// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// The road from one vessel to the next, walked whole against the family's
/// succession book: the old vessel's last act (its allowances withdrawn,
/// its retention zeroed, its record handed on, its pointer aimed), the new
/// vessel taking the record up and taking over what the old one held
/// elsewhere, and the old vessel closed from then on: nothing posted,
/// nothing performed, what arrives still its holders' to claim.
contract ChelekUpgrade is ChelekBase {
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;

    Chelek internal co; // the old vessel: A 10, B 6, C 4
    Chelek internal nu; // its successor, the same table
    Chelek internal up; // a table at which the old vessel holds five seats
    GaleedSuccessionBook internal book;
    address internal D = address(0xD);
    address internal OP = address(0x0909);

    function setUp() public {
        setUpBase();
        vm.etch(SUCCESSION, address(new GaleedSuccessionBook()).code);
        book = GaleedSuccessionBook(SUCCESSION);
        co = foundDefault();
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("the successor");
        nu = foundCompany(c);
        CharterValues memory u = defaultCharter();
        u.charterHash = keccak256("an upper table");
        u.seats = 10;
        u.holders = new Chelek.Holder[](2);
        u.holders[0] = Chelek.Holder(address(co), 5);
        u.holders[1] = Chelek.Holder(D, 5);
        up = foundCompany(u);
    }

    function _pass(Chelek c, Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(c, A, calls);
        vm.prank(A);
        c.affirm(id);
        vm.prank(B);
        c.affirm(id);
        warpPast(c, id);
        c.executeProposal(id);
    }

    /// The old vessel's standing state before the move: a wallet with
    /// capital, an allowance given away, a retention rule.
    function _furnish() internal {
        address w = co.wallet();
        tok.mint(w, 5000);
        _pass(co, oneCall(w, abi.encodeCall(ChelekWallet.allow, (address(tok), OP, 700))));
        _pass(co, oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), 2500, 0, 0))));
        assertEq(tok.allowance(w, OP), 700);
    }

    function _lastAct() internal returns (uint256 id) {
        Chelek.Call[] memory calls = new Chelek.Call[](4);
        calls[0] = Chelek.Call(co.wallet(), 0, abi.encodeCall(ChelekWallet.allow, (address(tok), OP, 0)));
        calls[1] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setRetention, (address(tok), 0, 0, 0)));
        calls[2] = Chelek.Call(SUCCESSION, 0, abi.encodeCall(GaleedSuccessionBook.declare, (address(nu))));
        calls[3] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setSuccessor, (address(nu))));
        id = _pass(co, calls);
    }

    function test_upgrade_theWholeRoad() public {
        _furnish();
        uint256 stray = post(co, C, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", C)));
        // 1. the old vessel's last act
        _lastAct();
        assertEq(co.successor(), address(nu));
        assertEq(tok.allowance(co.wallet(), OP), 0);
        (uint16 bps,,,,) = co.retention(address(tok));
        assertEq(bps, 0);
        assertEq(book.pending(address(co)), address(nu));
        // 2. the new vessel takes the record up, by a majority of its own
        _pass(nu, oneCall(SUCCESSION, abi.encodeCall(GaleedSuccessionBook.accede, (address(co)))));
        assertEq(book.current(address(co)), address(nu));
        // 3. and takes into its own name what the old one held elsewhere, on silence
        uint256 id = post(nu, A, oneCall(address(up), abi.encodeCall(Chelek.transferSeatsFrom, (address(co), address(nu), 5))));
        warpPast(nu, id);
        nu.executeProposal(id);
        assertEq(up.seatsOf(address(nu)), 5);
        assertEq(up.seatsOf(address(co)), 0);
        // the old vessel is closed: nothing posted, nothing performed
        vm.prank(A);
        vm.expectRevert(Chelek.Closed.selector);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, noIssue(), bytes32(0));
        vm.expectRevert(Chelek.Closed.selector);
        co.executeProposal(stray); // posted before the move, never performed after it
        // what arrives there afterwards is its holders' to claim, by anyone's call
        tok.mint(co.ledger(), 2000);
        vm.prank(OP);
        co.withdrawFor(A, address(tok));
        assertEq(tok.balanceOf(FA), 1000); // A's share, paid as A had bound
        // and the capital left in its wallet goes home by any holder's sweep
        ChelekWallet w = ChelekWallet(co.wallet());
        vm.prank(B);
        w.sweep(address(tok));
        assertEq(tok.balanceOf(address(w)), 0);
        co.withdrawFor(B, address(tok));
        assertEq(tok.balanceOf(FB), (2000 + 5000) * 6 / 20);
        // seats at the closed vessel still pass from hand to hand: they are claims on what arrives
        vm.prank(C);
        co.transferSeats(D, 1);
        assertEq(co.seatsOf(D), 1);
    }

    /// The last act needs nothing but the proposal's own road: a vessel
    /// whose token misbehaves, whose retention is full and whose wallet is
    /// empty still hands its record on and aims its pointer.
    function test_upgrade_theBareLastAct_touchesNoMoney() public {
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(SUCCESSION, 0, abi.encodeCall(GaleedSuccessionBook.declare, (address(nu))));
        calls[1] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setSuccessor, (address(nu))));
        // every seat present: the move is made on the spot
        uint256 id = post(co, A, calls);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        vm.prank(C);
        co.affirm(id);
        co.executeProposal(id);
        assertEq(co.successor(), address(nu));
        assertEq(book.pending(address(co)), address(nu));
    }

    function test_upgrade_closedForGood() public {
        _lastAct();
        // no second aiming, no reopening: the entries that could do either are closed with the rest
        vm.prank(A);
        vm.expectRevert(Chelek.Closed.selector);
        co.propose(
            0, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0x6)))), address(0), 0, noIssue(), bytes32(0)
        );
        // the views, the booking and the registry answer as before
        assertEq(co.seatCount(), 20);
        assertEq(co.calendarBound(), 241200);
        co.book(address(tok));
        vm.prank(A);
        co.bindWallet(FA, address(0xBA7));
    }
}
