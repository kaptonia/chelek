// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {ProposalsRead} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// ADV round 2: every write of the book at its worst input, measured on the
/// round's bytes through the book's proxy with every account it touches
/// cold, as the least gas a call needs to go through (within 1,000), the
/// intrinsic cost of a transaction added.
contract Adv2Gas is ChelekBase, ProposalsRead {
    uint256 internal constant CAP = 1 << 24;
    uint256 internal constant INTRINSIC = 21000;

    ChelekBook internal bookLogic;
    Chelek internal co;
    ChelekBook internal book;
    address internal H = address(0x4011); // a holder of 200 seats
    address internal M = address(0x4012); // a manager in office, no seat
    address[] internal outs;

    function setUp() public {
        setUpBase();
        bookLogic = ChelekBook(deployThrough(keccak256("chelek/1/book"), type(ChelekBook).creationCode));
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("gas");
        c.window = 3600;
        c.offset = 0;
        c.mask = allWeekMask();
        c.seats = 203;
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(H, 200);
        c.holders[1] = Chelek.Holder(A, 3);
        co = foundCompany(c);
        string[] memory tags = new string[](0);
        vm.prank(H);
        uint256 id = co.propose(0, oneCall(address(co), abi.encodeCall(Chelek.appoint, (M, tags))), address(0), 0, noIssue(), 0);
        vm.prank(H);
        co.affirm(id);
        vm.prank(A);
        co.affirm(id);
        co.executeProposal(id);
        for (uint256 i = 0; i < 101; i++) {
            address w = address(uint160(0x900000 + i));
            outs.push(w);
            vm.startPrank(w);
            co.bindWallet(w, address(0));
            co.acceptFunding(w);
            vm.stopPrank();
            tok.mint(w, 1e24);
        }
    }

    function _approveAll(address b) internal {
        for (uint256 i = 0; i < outs.length; i++) {
            vm.prank(outs[i]);
            tok.approve(b, type(uint256).max);
        }
    }

    function _cool() internal {
        vm.cool(address(co));
        vm.cool(co.wallet());
        vm.cool(co.ledger());
        vm.cool(address(tok));
        vm.cool(address(bookLogic));
        vm.cool(address(logic));
        vm.cool(address(walletLogic));
        vm.cool(address(ledgerLogic));
        if (address(book) != address(0)) vm.cool(address(book));
    }

    function _least(address from, address to, bytes memory data, uint256 hi) internal returns (uint256) {
        uint256 lo = 0;
        uint256 snap = vm.snapshotState();
        while (hi - lo > 1000) {
            uint256 mid = (lo + hi) / 2;
            _cool();
            vm.prank(from);
            (bool ok,) = to.call{gas: mid}(data);
            if (ok) hi = mid;
            else lo = mid;
            vm.revertToState(snap);
            snap = vm.snapshotState();
        }
        _cool();
        vm.prank(from);
        (bool ok2,) = to.call{gas: hi}(data);
        assertTrue(ok2, "at the least stipend");
        vm.revertToState(snap);
        return hi + INTRINSIC;
    }

    function _open() internal {
        book = ChelekBook(bookLogic.open(address(co)));
        _approveAll(address(book));
    }

    function test_gas_table() public {
        uint256 g;
        g = _least(X(), address(bookLogic), abi.encodeCall(ChelekBook.open, (address(co))), CAP);
        emit log_named_uint("open, the first (creates and binds the book)", g);
        _open();
        address b0 = outs[0];
        g = _least(b0, address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 7, 3, b0, vm.getBlockTimestamp() + 400 days, postedOf(book))), CAP);
        emit log_named_uint("bid, a new standing bid", g);
        // sell at its worst: 32 candidates, 32 named buyers, each fill a new holder
        uint256[] memory ids = new uint256[](32);
        address[] memory buyers = new address[](32);
        for (uint256 i = 0; i < 32; i++) {
            vm.prank(outs[i]);
            ids[i] = book.bid(address(tok), 10, 1, outs[i], vm.getBlockTimestamp() + 400 days, postedOf(book));
            buyers[31 - i] = outs[i];
        }
        vm.prank(H);
        co.approveSeats(address(book), 1000);
        g = _least(H, address(book), abi.encodeCall(ChelekBook.sell, (address(tok), 32, 1, buyers, ids, address(0x7777))), CAP);
        emit log_named_uint("sell, 32 candidates and 32 named buyers, each fill a new holder", g);
        assertLt(g, CAP / 2);
        vm.prank(outs[0]);
        uint256 late = book.bid(address(tok), 10, 1, outs[0], vm.getBlockTimestamp() + 100, postedOf(book));
        vm.warp(vm.getBlockTimestamp() + 101);
        g = _least(address(0x5555), address(book), abi.encodeCall(ChelekBook.withdraw, (late)), CAP);
        emit log_named_uint("withdraw, past the bid's last second", g);
    }

    function X() internal pure returns (address) {
        return address(0x5555);
    }
}
