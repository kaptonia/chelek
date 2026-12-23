// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// Fake companies, fake books, the race to the derived address, the logic
/// as a book, and a book opened before its company is founded.
contract VulnOpen is VulnBase {
    function setUp() public {
        setUpVuln();
    }

    function _bookInitcode() internal view returns (bytes memory) {
        return proxyInitcode(address(bookLogic));
    }

    /// The derived address is the logic's CREATE2 and nobody else's: the same
    /// initcode under the same salt through the public deployer lands
    /// elsewhere, and so does any other factory's.
    function test_open_theDerivedAddressIsTheLogicsAlone() public {
        CharterValues memory c = allWeekCharter(keccak256("not yet opened"));
        Chelek q = foundCompany(c);
        address derived = bookLogic.bookOf(address(q));
        assertEq(derived.code.length, 0);
        address viaDeployer = deployThrough(bytes32(uint256(uint160(address(q)))), _bookInitcode());
        assertTrue(viaDeployer != derived);
        assertEq(ChelekBook(viaDeployer).company(), address(0)); // unbound: every write NotBook
        vm.expectRevert(ChelekBook.NotLogic.selector);
        ChelekBook(viaDeployer).init(address(q)); // and nobody can bind it
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotBook.selector);
        ChelekBook(viaDeployer).bid(address(tok), 1, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(ChelekBook(viaDeployer)));
        address opened = bookLogic.open(address(q));
        assertEq(opened, derived);
        assertEq(ChelekBook(opened).company(), address(q));
        assertEq(opened.codehash, bookLogic.BOOK_CODEHASH());
        assertEq(viaDeployer.codehash, bookLogic.BOOK_CODEHASH()); // same code hash: a client checks the address, not the hash alone
    }

    /// A book is no company; a wallet, a ledger and the logic are none.
    function test_open_refusesBooksOrgansAndLogics() public {
        address[5] memory not_ = [address(book), co.wallet(), co.ledger(), address(logic), address(bookLogic)];
        for (uint256 i = 0; i < not_.length; i++) {
            vm.expectRevert(ChelekBook.NotCompany.selector);
            bookLogic.open(not_[i]);
        }
    }

    /// A holder that approves the logic, or another company's book, by
    /// mistake gives no one a road to its seats: the logic answers no write,
    /// and another book moves seats only at its own company.
    function test_open_aWrongOperatorMovesNothing() public {
        vm.prank(A);
        co.approveSeats(address(bookLogic), 10);
        ChelekBook pb = ChelekBook(bookLogic.open(address(P)));
        vm.prank(A);
        co.approveSeats(address(pb), 10);
        uint256 id = placeBid(X, 1, 1);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotBook.selector);
        bookLogic.sell(address(tok), 1, 0, nobody(), one(id), A);
        vm.prank(A); // at P's book A sells into P's bids with P's seats, of which A has none
        vm.expectRevert(ChelekBook.NothingSold.selector);
        pb.sell(address(tok), 1, 0, nobody(), one(id), A);
        assertEq(co.seatsOf(A), 10);
    }

    /// A book opened at a company's address before the founding: the proxy
    /// is deployed, the book opened against the shell, and once the charter
    /// founds the company there the book serves it as any other.
    function test_open_onlyAfterTheFounding_thenServesTheCompany() public {
        CharterValues memory c = allWeekCharter(keccak256("opened early"));
        address a = deployThrough(foundingSalt(c), proxyInitcode(address(logic)));
        // the proxy stands at the charter's address and is not founded yet: it reports no salt, and no book opens
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(a);
        Chelek(a).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        ChelekBook early = ChelekBook(bookLogic.open(a));
        admit(Chelek(a), X);
        vm.prank(X);
        tok.approve(address(early), type(uint256).max);
        vm.prank(X);
        uint256 id = early.bid(address(tok), 5, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(early));
        vm.prank(A);
        Chelek(a).approveSeats(address(early), 1);
        vm.prank(A);
        early.sell(address(tok), 1, 0, nobody(), one(id), OUT);
        assertEq(Chelek(a).seatsOf(X), 1);
    }

    /// The logic's own lock and storage: `open` on the logic writes nothing
    /// a book reads, and a book's `open` is refused, so no book can create
    /// another or re-bind itself.
    function test_open_noBookCreatesOrRebinds() public {
        vm.expectRevert(ChelekBook.NotLogic.selector);
        book.open(address(P));
        vm.prank(address(bookLogic));
        vm.expectRevert(ChelekBook.NotLogic.selector);
        book.init(address(P)); // the logic itself, once more: refused
        assertEq(book.company(), address(co));
        assertEq(bookLogic.company(), address(0));
    }
}
