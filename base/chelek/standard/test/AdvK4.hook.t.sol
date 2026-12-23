// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

interface IAdvK4Hook {
    function onTokens(address from, uint256 amount) external;
}

/// A token that calls the receiver's hook after every transfer to a contract.
contract AdvK4HookTok is MockERC20 {
    function transfer(address to, uint256 value) external override returns (bool) {
        _move(msg.sender, to, value);
        if (to.code.length != 0) IAdvK4Hook(to).onTokens(msg.sender, value);
        return true;
    }
}

/// A seller that is a contract and names itself as payee: inside the
/// payment of its own sale it tries every move left to it, at the book and
/// at the company, and records each answer; or it refuses the payment.
contract AdvK4SellerGate is IAdvK4Hook {
    Chelek public co;
    ChelekBook public b;
    bool public refuse;
    uint256 public fid;
    uint256 public lid;
    bytes[] internal sigs;
    bytes4[] public answers;

    constructor(Chelek co_, ChelekBook b_) {
        co = co_;
        b = b_;
    }

    function setRefuse(bool r) external {
        refuse = r;
    }

    function sell(uint256 bidId, uint256 n) external returns (bytes32 deal, uint256 freezeId, uint256 lockId) {
        co.approveSeats(address(b), n);
        (,,,,, uint256 until,) = b.bidOf(bidId);
        (deal, freezeId, lockId) = b.sellAcross(bidId, n, address(this), until);
        fid = freezeId;
        lid = lockId;
    }

    function arm(bytes[] memory s) external {
        delete sigs;
        for (uint256 i = 0; i < s.length; i++) {
            sigs.push(s[i]);
        }
    }

    function answersLength() external view returns (uint256) {
        return answers.length;
    }

    function _try(address to, bytes memory data) internal {
        (bool ok, bytes memory ret) = to.call(data);
        answers.push(ok ? bytes4(0xffffffff) : bytes4(ret));
    }

    function onTokens(address, uint256) external {
        if (refuse) revert("gate");
        _try(address(b), abi.encodeCall(ChelekBook.release, (fid, sigs)));
        _try(address(b), abi.encodeCall(ChelekBook.collect, (lid, sigs)));
        _try(address(b), abi.encodeCall(ChelekBook.thaw, (fid)));
        _try(address(co), abi.encodeCall(Chelek.transferSeats, (address(0x7E7E), 1)));
        _try(address(co), abi.encodeCall(Chelek.releaseSeats, (address(this), address(0x7E7E), 1)));
    }
}

/// ADV, round 4: the head target «on the chain of the money a transfer's
/// seats and their price move together or not at all» under a token that
/// calls its receiver, the seller a contract that is its own payee.
contract AdvK4Hook is AcrossBase {
    AdvK4HookTok internal ht;
    AdvK4SellerGate internal g;

    function setUp() public {
        setUpAcross();
        ht = new AdvK4HookTok();
        ht.mint(X, 1e24);
        vm.prank(X);
        ht.approve(address(book), type(uint256).max);
        g = new AdvK4SellerGate(co, book);
        vm.prank(A);
        co.transferSeats(address(g), 3);
    }

    /// Inside the payment the seller reaches nothing: the book answers
    /// `Reentered` to every entry and the company `BadSeats` to every move
    /// of the held seats; the call ends with the price at the seller and
    /// the seats at the buyer.
    function test_advk4_aSellerOnAHookToken_reachesNothingInsideThePayment_andBothMove() public {
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(ht), 100, 3, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        (bytes32 deal, uint256 fid, uint256 lid) = g.sell(bidId, 3);
        bytes[] memory rc = r1(k1, deal);
        g.arm(rc);
        vm.prank(T);
        book.release(fid, rc);
        assertEq(g.answersLength(), 5);
        assertEq(g.answers(0), ChelekBook.Reentered.selector);
        assertEq(g.answers(1), ChelekBook.Reentered.selector);
        assertEq(g.answers(2), ChelekBook.Reentered.selector);
        assertEq(g.answers(3), Chelek.BadSeats.selector);
        assertEq(g.answers(4), Chelek.BadSeats.selector);
        assertEq(ht.balanceOf(address(g)), 300);
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatsOf(address(g)), 0);
        assertFalse(lockV(book, lid).live);
        assertEq(ht.balanceOf(address(book)), 0);
    }

    /// The seller's payee refuses the payment: no release goes, collect
    /// pays nothing, and after `until` the seats go back to the seller and
    /// the money to the buyer; neither moves alone at any second.
    function test_advk4_aSellerThatRefusesThePayment_neitherMovesAlone() public {
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(ht), 100, 3, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        uint256 until = now_() + WINDOW;
        (bytes32 deal, uint256 fid, uint256 lid) = g.sell(bidId, 3);
        bytes[] memory rc = r1(k1, deal);
        g.setRefuse(true);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, rc);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, rc);
        vm.warp(until);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, rc);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.thaw(fid);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lid);
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fid, rc);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(co.seatsOf(address(g)), 3);
        assertEq(co.seatsOf(X), 0);
        assertEq(ht.balanceOf(X), 1e24);
        assertEq(ht.balanceOf(address(g)), 0);
    }
}
