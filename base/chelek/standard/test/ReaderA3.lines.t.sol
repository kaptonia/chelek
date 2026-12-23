// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// A contract that calls the succession book's `declare` in its own name:
/// what a company's non-structural call to a foreign contract can reach.
contract Forwarder {
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;

    function go(address to) external {
        GaleedSuccessionBook(SUCCESSION).declare(to);
    }
}

/// Reader A, round 3: proposal/1 s7's sentence «a key other than the holder
/// only once the holder has handed its record on through declare(address)»
/// against the family's book (the reference source, byte for byte) and the
/// company's `transferSeatsFrom`.
contract ReaderA3Lines is ChelekBase {
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;

    Chelek internal co;
    GaleedSuccessionBook internal book;
    address internal K1 = address(0x1001);
    address internal K2 = address(0x1002);
    address internal K3 = address(0x1003);
    address internal X = address(0x1999);

    function setUp() public {
        setUpBase();
        co = foundDefault(); // A 10, B 6, C 4
        vm.etch(SUCCESSION, address(new GaleedSuccessionBook()).code);
        book = GaleedSuccessionBook(SUCCESSION);
    }

    /// A declares K1, K1 accedes, K1 declares K2, K2 accedes: K2, a key A never
    /// named, is the current key of A's record and takes A's seats.
    function test_twoHops_unnamedKeyTakesTheSeats() public {
        vm.prank(A);
        book.declare(K1);
        vm.prank(K1);
        book.accede(A);
        vm.prank(K1);
        book.declare(K2);
        // K2 declared by K1 and not yet acceded: K1 is the current key
        assertEq(book.current(A), K1);
        vm.prank(K2);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(A, K2, 1);
        vm.prank(K2);
        book.accede(K1);
        assertEq(book.current(A), K2);
        assertEq(book.current(K1), K2);
        assertEq(book.root(K2), A);
        // the middle key is no longer current: refused at the gate
        vm.prank(K1);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeatsFrom(A, K1, 1);
        // the unnamed key takes them
        vm.prank(K2);
        co.transferSeatsFrom(A, K2, 10);
        assertEq(co.seatsOf(K2), 10);
        assertEq(co.seatsOf(A), 0);
    }

    /// Three hops; the last key reaches the seats under every former key.
    function test_threeHops_lastKeyReachesEveryFormerKey() public {
        vm.prank(A);
        book.declare(K1);
        vm.prank(K1);
        book.accede(A);
        vm.prank(B);
        co.transferSeats(K1, 2); // seats under the middle key, in its own name
        vm.prank(K1);
        book.declare(K2);
        vm.prank(K2);
        book.accede(K1);
        vm.prank(C);
        co.transferSeats(K2, 1);
        vm.prank(K2);
        book.declare(K3);
        vm.prank(K3);
        book.accede(K2);
        vm.startPrank(K3);
        co.transferSeatsFrom(A, K3, 10);
        co.transferSeatsFrom(K1, K3, 2);
        co.transferSeatsFrom(K2, K3, 1);
        vm.stopPrank();
        assertEq(co.seatsOf(K3), 13);
    }

    /// The holder's declare is the only way in: a key that took a record up
    /// cannot be skipped, an undeclared key accedes to nothing, a former key
    /// declares nothing, and a holder that never declared keeps its seats.
    function test_noLineWithoutTheHoldersDeclare() public {
        // nobody declared B: X accedes to nothing and takes nothing
        vm.prank(X);
        vm.expectRevert();
        book.accede(B);
        vm.prank(X);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(B, X, 1);
        // A declares K1, K1 accedes; K2 cannot accede A directly
        vm.prank(A);
        book.declare(K1);
        vm.prank(K1);
        book.accede(A);
        vm.prank(A);
        vm.expectRevert(); // A is a former key: it declares nothing
        book.declare(K2);
        vm.prank(K2);
        vm.expectRevert(); // pending of A was cleared and A is not current
        book.accede(A);
        // a key cannot be handed back to a former one
        vm.prank(K1);
        vm.expectRevert();
        book.declare(A);
        // K1 accedes nowhere else either: it has entered
        assertEq(book.current(B), B);
    }

    /// A redeclaration before the accession: the holder's last declare names
    /// the key; the first named key accedes to nothing.
    function test_redeclareBeforeAccession() public {
        vm.startPrank(A);
        book.declare(K1);
        book.declare(K2);
        vm.stopPrank();
        vm.prank(K1);
        vm.expectRevert();
        book.accede(A);
        vm.prank(K2);
        book.accede(A);
        assertEq(book.current(A), K2);
        // K1, named once and never acceded, has not entered the book
        assertFalse(book.entered(K1));
        vm.prank(K2);
        co.transferSeatsFrom(A, K2, 10);
        assertEq(co.seatsOf(K2), 10);
    }

    /// The holder is a company: its seats at an upper table move into another
    /// key's name only after its own structural `declare`; a foreign contract
    /// it calls without a structural selector declares in its own name alone.
    function test_companyHolder_firstStepIsStructural() public {
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("upper");
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(address(0xD), 10);
        c.holders[1] = Chelek.Holder(address(co), 10);
        Chelek upper = foundCompany(c);

        // a non-structural call to a forwarder that declares at the book
        Forwarder f = new Forwarder();
        uint256 id0 = post(co, A, oneCall(address(f), abi.encodeCall(Forwarder.go, (K1))));
        (,, bool s0,,,,,,,,) = co.proposalOf(id0);
        assertFalse(s0);
        vm.prank(A);
        co.affirm(id0);
        vm.prank(B);
        co.affirm(id0);
        vm.prank(C);
        co.affirm(id0);
        co.executeProposal(id0);
        assertEq(book.pending(address(f)), K1); // the forwarder declared for itself
        assertEq(book.pending(address(co)), address(0));
        vm.prank(K1);
        vm.expectRevert();
        book.accede(address(co));
        vm.prank(K1);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        upper.transferSeatsFrom(address(co), K1, 1);

        // the company's own declare: structural
        uint256 id1 = post(co, A, oneCall(SUCCESSION, abi.encodeWithSignature("declare(address)", K2)));
        (,, bool s1,,,,,,,,) = co.proposalOf(id1);
        assertTrue(s1);
        vm.prank(A);
        co.affirm(id1);
        vm.prank(B);
        co.affirm(id1);
        vm.prank(C);
        co.affirm(id1);
        co.executeProposal(id1);
        vm.prank(K2);
        book.accede(address(co));
        assertEq(book.current(address(co)), K2);
        vm.prank(K2);
        upper.transferSeatsFrom(address(co), K2, 10);
        assertEq(upper.seatsOf(K2), 10);
        // the line goes on from K2 by K2's own declare, which the company no longer gives
        vm.prank(K2);
        book.declare(K3);
        vm.prank(K3);
        book.accede(K2);
        assertEq(book.current(address(co)), K3);
    }
}
