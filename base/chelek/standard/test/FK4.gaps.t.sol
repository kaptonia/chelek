// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";
import {FK3HookedTok} from "./FK3.payeeGate.t.sol";

/// The key a seller hands its record to from inside the payment of its own sale.
contract FK4NextKey {
    function accede(address holder) external {
        GaleedSuccessionBook(0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c).accede(holder);
    }

    function take(Chelek co, address from, uint256 n) external {
        co.transferSeatsFrom(from, address(this), n);
    }
}

/// A seller that is its own payee. In the payment of its sale it hands its
/// record on, lets the next key take every seat it can, and then, retired,
/// tries to move a seat and to end the hold and the lock at the book.
contract FK4TurningSeller {
    Chelek public co;
    ChelekBook public book;
    FK4NextKey public next;
    uint256 public fid;
    uint256 public lid;
    bool public turned;
    bool public movedRetired;
    bool public bookReentered;
    uint256 public taken;

    constructor(Chelek c, ChelekBook b) {
        co = c;
        book = b;
        next = new FK4NextKey();
    }

    function exec(address target, bytes calldata data) external returns (bytes memory) {
        (bool ok, bytes memory ret) = target.call(data);
        require(ok, "exec");
        return ret;
    }

    function setIds(uint256 f, uint256 l) external {
        fid = f;
        lid = l;
    }

    function tokensReceived(address, address, address, uint256) external {
        if (turned) return;
        turned = true;
        GaleedSuccessionBook(0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c).declare(address(next));
        next.accede(address(this));
        (, uint256 all) = co.heldSeats(address(this), address(book));
        uint256 free = co.seatsOf(address(this)) - all;
        if (free > 0) {
            next.take(co, address(this), free);
            taken = free;
        }
        try co.transferSeats(address(0x7E7E), 1) {
            movedRetired = true;
        } catch {}
        try book.thaw(fid) {
            bookReentered = true;
        } catch {}
        try book.unlock(lid) {
            bookReentered = true;
        } catch {}
    }
}

/// FUZZ seat, round 4: the faces of the round-3 sale lock that no invariant
/// or mutant of the earlier tables reached.
contract FK4Gaps is AcrossBase {
    FK3HookedTok internal ht;

    function setUp() public {
        setUpAcross();
        putFamily();
        ht = new FK3HookedTok();
        ht.mint(X, 1e12);
        vm.prank(X);
        ht.approve(address(book), type(uint256).max);
    }

    /// The release that pays a sale's lock moves the seats whatever the
    /// seller's key does inside the payment: the seller hands its record
    /// on, its next key takes every free seat, the retired key can move
    /// none, the book refuses to be entered, and the held seats still reach
    /// the bidder from under the retired key in the same call.
    function test_fk4_theRelease_movesTheSeats_whenTheSellerRetiresInsideThePayment() public {
        FK4TurningSeller s = new FK4TurningSeller(co, book);
        vm.prank(A);
        co.transferSeats(address(s), 6);
        s.exec(address(ht), abi.encodeWithSignature("setRecipientHook(address)", address(s)));

        vm.prank(X);
        uint256 bidId = book.bidAcross(address(ht), 100, 5, X, l1(S1), vm.getBlockTimestamp() + 100);
        s.exec(address(co), abi.encodeCall(Chelek.approveSeats, (address(book), 4)));
        bytes memory ret = s.exec(address(book), abi.encodeCall(ChelekBook.sellAcross, (bidId, 4, address(s), untilOfBid(book, bidId))));
        (bytes32 deal, uint256 fid, uint256 lid) = abi.decode(ret, (bytes32, uint256, uint256));
        s.setIds(fid, lid);

        uint256 book0 = ht.balanceOf(address(book));
        book.release(fid, r1(k1, deal));

        assertTrue(s.turned(), "the payment reached the seller");
        assertEq(ht.balanceOf(address(s)), 400, "the price paid to the seller");
        assertEq(ht.balanceOf(address(book)), book0 - 400, "the price left the book");
        assertEq(s.taken(), 2, "the next key took the free seats alone");
        assertFalse(s.movedRetired(), "the retired key moved a seat");
        assertFalse(s.bookReentered(), "the book was entered inside the payment");
        assertEq(co.seatsOf(X), 4, "the held seats reached the bidder");
        assertEq(co.seatsOf(address(s)), 0, "nothing left under the retired key");
        assertEq(co.seatsOf(address(s.next())), 2);
        (, uint256 all) = heldBy(co, address(s), address(book));
        assertEq(all, 0, "no hold left");
        assertFalse(lockV(book, lid).live);
        assertFalse(freezeV(book, fid).live);
    }

    /// The same sale with the seller retired before the release (a step
    /// after its key retired, by anyone): the release still pays the payee
    /// the seller named and moves the seats from under the retired key.
    function test_fk4_theRelease_afterTheSellerRetired_paysAndMoves() public {
        FK4TurningSeller s = new FK4TurningSeller(co, book);
        vm.prank(A);
        co.transferSeats(address(s), 6);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(ht), 100, 5, X, l1(S1), vm.getBlockTimestamp() + 100);
        s.exec(address(co), abi.encodeCall(Chelek.approveSeats, (address(book), 4)));
        bytes memory ret = s.exec(address(book), abi.encodeCall(ChelekBook.sellAcross, (bidId, 4, OUT, untilOfBid(book, bidId))));
        (bytes32 deal, uint256 fid,) = abi.decode(ret, (bytes32, uint256, uint256));

        FK4NextKey nk = s.next();
        s.exec(SUCCESSION, abi.encodeWithSignature("declare(address)", address(nk)));
        nk.accede(address(s));
        nk.take(co, address(s), 2);

        vm.warp(now_() + 100);
        vm.prank(T); // a third party carries the receipt at the last second
        book.release(fid, r1(k1, deal));
        assertEq(ht.balanceOf(OUT), 400, "the named payee is paid");
        assertEq(co.seatsOf(X), 4);
        assertEq(co.seatsOf(address(s)), 0);
        assertEq(co.seatsOf(address(nk)), 2);
    }
}
