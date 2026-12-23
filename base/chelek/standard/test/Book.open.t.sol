// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Vm} from "forge-std/Vm.sol";
import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {IERC20, IChelek} from "../src/interfaces.sol";

/// A contract that is no company, whatever it answers.
contract Pretender {
    address public wallet;

    constructor(address w) {
        wallet = w;
    }
}

/// One book per company: `open`, `bookOf`, `init`, and where each entry answers.
contract BookOpen is BookBase {
    function setUp() public {
        setUpBook();
    }

    function test_identity_theConstantsAreTheStandardsLogics() public view {
        assertEq(bookLogic.COMPANY_LOGIC(), address(logic));
        assertEq(bookLogic.WALLET_LOGIC(), address(walletLogic));
        assertEq(address(co), create2Address(DEPLOYER, co.foundingSalt(), keccak256(proxyInitcode(address(logic)))));
        assertEq(co.wallet(), create2Address(address(co), bytes32(0), keccak256(proxyInitcode(address(walletLogic)))));
        assertEq(address(bookLogic), create2Address(DEPLOYER, keccak256("chelek/1/book"), keccak256(type(ChelekBook).creationCode)));
        assertEq(bookLogic.LOGIC(), address(bookLogic));
        assertEq(address(book).codehash, bookLogic.BOOK_CODEHASH());
        assertEq(address(book).code, abi.encodePacked(hex"363d3d373d3d3d363d73", address(bookLogic), hex"5af43d82803e903d91602b57fd5bf3"));
    }

    function test_bookOf_isTheDerivation_openedOrNot() public view {
        address c2 = address(0xC0FFEE);
        address want = create2Address(address(bookLogic), bytes32(uint256(uint160(c2))), keccak256(proxyInitcode(address(bookLogic))));
        assertEq(bookLogic.bookOf(c2), want);
        assertEq(want.code.length, 0);
        assertEq(bookLogic.bookOf(address(co)), address(book));
        assertEq(book.bookOf(address(co)), address(book)); // the view answers on an instance too
    }

    function test_open_bindsInTheSameCall_andSaysSo() public {
        Chelek c2 = foundCompany(allWeekCharter(keccak256("second")));
        address want = bookLogic.bookOf(address(c2));
        vm.expectEmit(true, false, false, true, address(bookLogic));
        emit Opened(address(c2), want);
        vm.prank(address(0xABCD)); // anyone
        address b2 = bookLogic.open(address(c2));
        assertEq(b2, want);
        assertEq(ChelekBook(b2).company(), address(c2));
        assertEq(b2.codehash, bookLogic.BOOK_CODEHASH());
    }

    function test_open_again_answersTheAddressAndChangesNothing() public {
        vm.record();
        vm.recordLogs();
        address again = bookLogic.open(address(co));
        assertEq(again, address(book));
        assertEq(vm.getRecordedLogs().length, 0);
        (, bytes32[] memory w1) = vm.accesses(address(book));
        assertEq(w1.length, 0);
        assertEq(book.company(), address(co));
    }

    function test_open_refusesWhatIsNoCompany() public {
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(address(0xE0A)); // no code
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(address(tok)); // a contract
        Pretender p = new Pretender(co.wallet());
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(address(p));
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(address(logic)); // the standard's logic is no proxy
        address otherProxy = deployThrough(keccak256("x"), proxyInitcode(address(walletLogic)));
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(otherProxy); // a proxy of another logic
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(address(0));
    }

    function test_open_onAnInstanceIsRefused() public {
        Chelek c2 = foundCompany(allWeekCharter(keccak256("third")));
        vm.expectRevert(ChelekBook.NotLogic.selector);
        book.open(address(c2));
        vm.expectRevert(ChelekBook.NotLogic.selector);
        book.open(address(co));
    }

    function test_init_theLogicAloneAndOnce() public {
        vm.expectRevert(ChelekBook.NotLogic.selector);
        book.init(address(0xBAD));
        vm.prank(address(bookLogic));
        vm.expectRevert(ChelekBook.NotLogic.selector);
        book.init(address(0xBAD)); // bound already
        vm.expectRevert(ChelekBook.NotLogic.selector);
        bookLogic.init(address(co)); // on the logic itself, by anyone
        assertEq(bookLogic.company(), address(0));
        assertEq(book.company(), address(co));
    }

    function test_everyWriteOnTheLogicIsRefused() public {
        ChelekBook L = bookLogic;
        address t = address(tok);
        vm.startPrank(X);
        vm.expectRevert(ChelekBook.NotBook.selector);
        L.bid(t, 1, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(L));
        vm.expectRevert(ChelekBook.NotBook.selector);
        L.sell(t, 1, 0, nobody(), one(1), OUT);
        vm.expectRevert(ChelekBook.NotBook.selector);
        L.withdraw(1);
        address[] memory none = new address[](0);
        vm.expectRevert(ChelekBook.NotBook.selector);
        L.bidAcross(t, 1, 1, X, none, vm.getBlockTimestamp() + LIFE);
        vm.expectRevert(ChelekBook.NotBook.selector);
        L.sellAcross(1, 1, OUT, vm.getBlockTimestamp() + 1);
        vm.expectRevert(ChelekBook.NotBook.selector);
        L.subscribe(t, 1, 1, X, vm.getBlockTimestamp() + 1, postedOf(L) + 1);
        vm.expectRevert(ChelekBook.NotBook.selector);
        L.freeze(bytes32(0), X, 1, none, vm.getBlockTimestamp() + 1);
        vm.expectRevert(ChelekBook.NotBook.selector);
        L.release(1, new bytes[](0));
        vm.expectRevert(ChelekBook.NotBook.selector);
        L.thaw(1);
        vm.expectRevert(ChelekBook.NotBook.selector);
        L.collect(1, new bytes[](0));
        vm.expectRevert(ChelekBook.NotBook.selector);
        L.unlock(1);
        vm.expectRevert(ChelekBook.NotBook.selector);
        L.mint(1, new bytes[](0));
        vm.stopPrank();
    }

    function test_noNativeValue_noFallback() public {
        vm.deal(address(this), 3 ether);
        (bool ok,) = address(book).call{value: 1}("");
        assertFalse(ok);
        (ok,) = address(bookLogic).call{value: 1}("");
        assertFalse(ok);
        (ok,) = address(book).call{value: 1}(abi.encodeCall(ChelekBook.withdraw, (1)));
        assertFalse(ok);
        (ok,) = address(book).call(hex"deadbeef");
        assertFalse(ok);
    }

    /// The company's organs speak a handful of selectors and no other; the
    /// book answers none of them, so neither organ is ever a caller here.
    function test_theOrgansSelectorsAnswerNothingHere() public {
        bytes[5] memory datas = [
            abi.encodeCall(IERC20.transfer, (X, 1)),
            abi.encodeCall(IERC20.transferFrom, (X, Y, 1)),
            abi.encodeCall(IERC20.approve, (X, 1)),
            abi.encodeCall(IERC20.balanceOf, (X)),
            abi.encodeCall(IChelek.acceptFunding, (X))
        ];
        for (uint256 i = 0; i < datas.length; i++) {
            (bool ok,) = address(book).call(datas[i]);
            assertFalse(ok);
        }
    }

    function test_twoCompanies_twoBooks_eachItsOwnEscrow() public {
        Chelek c2 = foundCompany(allWeekCharter(keccak256("second")));
        ChelekBook b2 = ChelekBook(bookLogic.open(address(c2)));
        assertTrue(address(b2) != address(book));
        admit(c2, X);
        vm.prank(X);
        tok.approve(address(b2), type(uint256).max);
        uint256 id1 = placeBid(X, 100, 2);
        vm.prank(X);
        uint256 id2 = b2.bid(address(tok), 70, 3, X, vm.getBlockTimestamp() + LIFE, postedOf(b2));
        assertEq(tok.balanceOf(address(book)), 200);
        assertEq(tok.balanceOf(address(b2)), 210);
        // a seller at the first company fills the first book's bid; the second book's escrow does not move
        vm.prank(A);
        co.approveSeats(address(book), 2);
        sellInto(A, 2, 0, one(id1));
        assertEq(tok.balanceOf(address(book)), 0);
        assertEq(tok.balanceOf(address(b2)), 210);
        // the first company's holder is no holder at the second: nothing of the second book moves for it
        vm.prank(A);
        vm.expectRevert(Chelek.SeatsNotApproved.selector); // A holds at the second company too, and gave its book no seats
        b2.sell(address(tok), 1, 0, nobody(), one(id1), OUT);
        vm.warp(untilOfBid(b2, id2) + 1);
        b2.withdraw(id2);
        assertEq(tok.balanceOf(address(b2)), 0);
        assertEq(tok.balanceOf(address(book)), 0);
    }

    function test_anUnfoundedProxy_opensNoBook() public {
        // a proxy of the standard's logic through the public deployer, the code hash of a company, never
        // founded: it reports no founding salt, so its address proves nothing
        address shell = deployThrough(keccak256("shell"), proxyInitcode(address(logic)));
        assertEq(shell.codehash, address(co).codehash);
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(shell);
        // the same proxy at an address no deployer derives: founded never, opened never
        address stray;
        bytes memory code = proxyInitcode(address(logic));
        assembly {
            stray := create(0, add(code, 0x20), mload(code))
        }
        assertEq(stray.codehash, address(co).codehash);
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(stray);
    }

    /// The one unfounded proxy whose address its own (zero) salt derives is
    /// the proxy deployed under the zero salt. Zero is no founding salt, a
    /// founding digest of zero being a preimage nobody has: it opens no
    /// book, as no other unfounded proxy does.
    function test_theZeroSaltProxy_opensNoBook() public {
        address shell = deployThrough(bytes32(0), proxyInitcode(address(logic)));
        assertEq(shell.codehash, address(co).codehash);
        assertEq(Chelek(shell).foundingSalt(), bytes32(0));
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(shell);
        assertEq(bookLogic.bookOf(shell).code.length, 0);
    }
}
