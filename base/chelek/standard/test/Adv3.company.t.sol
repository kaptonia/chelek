// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// ADV, third round, group two: the company's, the wallet's and the
/// ledger's claims of s1 to s12 where they meet the book.
contract Adv3Company is BookBase {
    Chelek internal P; // P1 15, P2 5; binds at `co`
    address internal P1 = address(0xA1);
    address internal P2 = address(0xA2);
    ChelekWallet internal pw;

    function setUp() public {
        setUpBook();
        CharterValues memory c = allWeekCharter(keccak256("adv3 investing company"));
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(P1, 15);
        c.holders[1] = Chelek.Holder(P2, 5);
        P = foundCompany(c);
        pw = ChelekWallet(P.wallet());
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.bindWallet, (address(pw), P.ledger())));
        calls[1] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.fund, (address(co))));
        _passAtP(calls);
    }

    function _postAtP(Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(P, P1, calls);
        vm.prank(P1);
        P.affirm(id);
        vm.prank(P2);
        P.affirm(id);
    }

    function _passAtP(Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = _postAtP(calls);
        P.executeProposal(id);
    }

    // ------------------------------------------------------------------
    // s6 "every withdrawal and every spend books its token first (s3), so
    // this entry is a poke ... and never a need": a spend by allowance
    // (book s10's bid from the wallet) books nothing first
    // ------------------------------------------------------------------

    function test_aSpendByAllowance_booksNothingFirst_aPayDoes() public {
        // P retains half of every arrival in tok
        _passAtP(oneCall(address(P), abi.encodeCall(Chelek.setRetention, (address(tok), 5000, 0, 0))));
        // revenue arrives at P's ledger and nobody books it; the wallet holds nothing
        tok.mint(P.ledger(), 1000);
        assertEq(tok.balanceOf(address(pw)), 0);
        // book s10's act: the allowance and the bid from the wallet
        Chelek.Call[] memory bidAct = new Chelek.Call[](2);
        bidAct[0] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 500)));
        bidAct[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.bid, (address(tok), 500, 1, address(pw), vm.getBlockTimestamp() + LIFE, postedOf(book))));
        uint256 id = _postAtP(bidAct);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 1, abi.encodeWithSelector(ChelekBook.PullFailed.selector))
        );
        P.executeProposal(id);
        assertEq(P.bookingCount(address(tok)), 0, "nothing was booked");
        // the same act with a pay of zero in front books tok first: the retention's half crosses, the bid lands
        Chelek.Call[] memory withPay = new Chelek.Call[](3);
        withPay[0] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.pay, (address(tok), address(pw), 0)));
        withPay[1] = bidAct[0];
        withPay[2] = bidAct[1];
        uint256 snap = vm.snapshotState();
        _passAtP(withPay);
        assertEq(book.bidCount(), 1);
        assertEq(tok.balanceOf(address(book)), 500);
        vm.revertToState(snap);
        // or anyone's poke before the first act is fired again
        P.book(address(tok));
        P.executeProposal(id);
        assertEq(book.bidCount(), 1);
    }
}
