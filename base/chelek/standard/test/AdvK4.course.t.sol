// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";

/// ADV, round 4: the transfer course of book document s9 with a company as
/// seller on two chains, its two acts in turn (s9 «A company as seller acts
/// twice», s10), and the head target «on the chain of the money a
/// transfer's seats and their price move together or not at all» walked
/// with the seller a company whose payee is its own ledger.
contract AdvK4CompanySellerTwoChains is AcrossBase {
    uint256 internal constant CH_A = 1;
    uint256 internal constant CH_B = 10;

    Chelek internal sA; // the selling company, chain 1
    Chelek internal sB; // its copy, chain 10
    Chelek internal tA; // the table, chain 1
    Chelek internal tB; // its copy, chain 10
    ChelekBook internal bookA;
    ChelekBook internal bookB;
    ChelekCopies internal copies;

    function setUp() public {
        setUpAcross();
        copies = ChelekCopies(deployThrough(keccak256("chelek/1/copies"), type(ChelekCopies).creationCode));
        vm.chainId(CH_A);
        sA = foundCompany(allWeekCharter(keccak256("the seller, chain 1")));
        tA = foundCompany(_tableCharter(keccak256("the table, chain 1"), address(sA)));
        vm.chainId(CH_B);
        sB = foundCompany(allWeekCharter(keccak256("the seller, chain 10")));
        tB = foundCompany(_tableCharter(keccak256("the table, chain 10"), address(sB)));
        bookA = ChelekBook(bookLogic.open(address(tA)));
        bookB = ChelekBook(bookLogic.open(address(tB)));
        Chelek[2] memory tables = [tA, tB];
        Chelek[2] memory sellers = [sA, sB];
        uint256[2] memory chains = [CH_A, CH_B];
        for (uint256 i = 0; i < 2; i++) {
            vm.chainId(chains[i]);
            bind(sellers[i], A, FA);
            bind(sellers[i], B, FB);
            bind(sellers[i], C, FC);
            bind(tables[i], A, FA);
            bind(tables[i], B, FB);
            admit(tables[i], X);
            // the selling company binds its wallet at the table, as any holder does
            _unanimous(
                sellers[i],
                _two(
                    address(tables[i]),
                    abi.encodeCall(Chelek.bindWallet, (sellers[i].wallet(), address(0))),
                    sellers[i].wallet(),
                    abi.encodeCall(ChelekWallet.fund, (address(tables[i])))
                )
            );
        }
        vm.chainId(CH_A);
        _byMajority(tA, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (CH_B, address(tB)))));
        _unanimous(sA, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (CH_B, address(sB)))));
        vm.chainId(CH_B);
        _byMajority(tB, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (CH_A, address(tA)))));
        _unanimous(sB, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (CH_A, address(sA)))));
        vm.chainId(CH_A);
        give(tok, X, address(bookA), 1e24);
    }

    function _tableCharter(bytes32 name, address seller) internal view returns (CharterValues memory c) {
        c = allWeekCharter(name);
        Chelek.Holder[] memory hs = new Chelek.Holder[](3);
        hs[0] = Chelek.Holder(A, 10);
        hs[1] = Chelek.Holder(B, 6);
        hs[2] = Chelek.Holder(seller, 4);
        c.holders = hs;
    }

    function _two(address t1, bytes memory d1, address t2, bytes memory d2)
        internal
        pure
        returns (Chelek.Call[] memory c)
    {
        c = new Chelek.Call[](2);
        c[0] = Chelek.Call(t1, 0, d1);
        c[1] = Chelek.Call(t2, 0, d2);
    }

    function _three(Chelek table, ChelekBook b, uint256 n, bytes memory middle)
        internal
        pure
        returns (Chelek.Call[] memory c)
    {
        c = new Chelek.Call[](3);
        c[0] = Chelek.Call(address(table), 0, abi.encodeCall(Chelek.approveSeats, (address(b), n)));
        c[1] = Chelek.Call(address(b), 0, middle);
        c[2] = Chelek.Call(address(table), 0, abi.encodeCall(Chelek.approveSeats, (address(b), 0)));
    }

    function _unanimous(Chelek c, Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(c, A, calls);
        vm.prank(A);
        c.affirm(id);
        vm.prank(B);
        c.affirm(id);
        vm.prank(C);
        c.affirm(id);
        c.executeProposal(id);
    }

    /// A and B (16 of the table's 20) affirm, the window runs out, and it executes.
    function _byMajority(Chelek c, Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(c, A, calls);
        vm.prank(A);
        c.affirm(id);
        vm.prank(B);
        c.affirm(id);
        warpPast(c, id);
        c.executeProposal(id);
    }

    /// The whole course: the seller's act on chain 1 names the deal, its act
    /// on chain 10 puts the seats there on hold under that deal, the buyer
    /// signs, a stranger carries the receipt to chain 10, and the seller's
    /// own client carries it to chain 1 in the last second, where the price
    /// reaches the seller's ledger in the call that moves the seats.
    function test_advk4_aCompanySells_onTwoChains_actingTwice() public {
        vm.chainId(CH_A);
        vm.prank(X);
        uint256 bidId = bookA.bidAcross(address(tok), 100, 2, X, l1(S1), vm.getBlockTimestamp() + 6 * WINDOW);
        uint256 untilA = now_() + 6 * WINDOW;
        _unanimous(sA, _three(tA, bookA, 2, abi.encodeCall(ChelekBook.sellAcross, (bidId, 2, sA.ledger(), untilOfBid(bookA, bidId)))));
        uint256 lockId = bookA.lockCount();
        bytes32 deal = specDeal(CH_A, address(bookA), lockId);
        LockV memory k = lockV(bookA, lockId);
        assertEq(k.deal, deal);
        assertEq(k.payee, sA.ledger());
        assertEq(k.signers.length, 0);
        assertEq(tA.seatAllowance(address(sA), address(bookA)), 0, "the act cleared its approval");
        // only now the act on chain 10, with that deal and an earlier last second
        vm.chainId(CH_B);
        uint256 untilB = now_() + 3 * WINDOW;
        _unanimous(sB, _three(tB, bookB, 2, abi.encodeCall(ChelekBook.freeze, (deal, X, 2, l1(S1), untilB))));
        FreezeV memory fb = freezeV(bookB, 1);
        assertEq(fb.seller, address(sB));
        assertEq(fb.to, X);
        assertEq(fb.deal, deal);
        // the buyer signs; a stranger carries the receipt to chain 10
        bytes[] memory receipt = r1(k1, deal);
        vm.prank(T);
        bookB.release(1, receipt);
        assertEq(tB.seatsOf(X), 2);
        assertEq(tB.seatsOf(address(sB)), 2);
        // on chain 1 collect pays nothing; the release in the last second pays and moves together
        vm.chainId(CH_A);
        vm.warp(untilA);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        bookA.collect(lockId, receipt);
        bookA.release(1, receipt);
        assertEq(tA.seatsOf(X), 2);
        assertEq(tA.seatsOf(address(sA)), 2);
        assertEq(tok.balanceOf(sA.ledger()), 200, "the price at the seller's ledger");
        // booked to the seller's seats: A (10 of 20) withdraws its half
        vm.prank(A);
        sA.withdraw(address(tok));
        assertEq(tok.balanceOf(FA), 100);
        assertEq(tok.balanceOf(address(bookA)), 0);
        assertEq(tA.seatsOf(address(bookA)) + tB.seatsOf(address(bookB)), 0);
    }

    /// The seller's act on chain 10 is objected to inside its window: no
    /// seat stands on hold there, the buyer does not sign, and on chain 1
    /// the seats and the money go back after the last second, with no way
    /// for either to go alone.
    function test_advk4_theSecondActObjected_theBuyerSignsNothing_bothGoBackOnChainOne() public {
        vm.chainId(CH_A);
        uint256 x0 = tok.balanceOf(X);
        vm.prank(X);
        uint256 bidId = bookA.bidAcross(address(tok), 100, 2, X, l1(S1), vm.getBlockTimestamp() + 6 * WINDOW);
        uint256 untilA = now_() + 6 * WINDOW;
        _unanimous(sA, _three(tA, bookA, 2, abi.encodeCall(ChelekBook.sellAcross, (bidId, 2, sA.ledger(), untilOfBid(bookA, bidId)))));
        bytes32 deal = specDeal(CH_A, address(bookA), 1);
        vm.chainId(CH_B);
        uint256 id = post(
            sB, A, _three(tB, bookB, 2, abi.encodeCall(ChelekBook.freeze, (deal, X, 2, l1(S1), now_() + 3 * WINDOW)))
        );
        vm.prank(C);
        sB.object(id);
        assertEq(bookB.freezeCount(), 0);
        // the buyer's client finds no hold on chain 10 and signs nothing; on chain 1 nothing moves alone
        vm.chainId(CH_A);
        vm.warp(untilA);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        bookA.collect(1, new bytes[](0));
        vm.warp(untilA + 1);
        bookA.thaw(1);
        bookA.unlock(1);
        assertEq(tA.seatsOf(address(sA)), 4);
        assertEq(tok.balanceOf(X), x0);
        assertEq(tok.balanceOf(sA.ledger()), 0);
        assertEq(tok.balanceOf(address(bookA)), 0);
    }
}
