// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// A contract whose runtime is, byte for byte, a book
/// proxy of the standard's book logic, and whose own constructor wrote the
/// book's storage: `_company` (slot 1), `_bidCount` (slot 2) and one bid
/// (`_bids`, slot 3) that escrowed nothing.
contract BookForger {
    constructor(address bookLogic, address company_, address fakeBidder, address token, uint256 price, uint256 posted) {
        bytes32 b = keccak256(abi.encode(uint256(1), uint256(3))); // _bids[1]
        assembly {
            sstore(1, company_)
            sstore(2, 1)
            sstore(b, fakeBidder) // bidder
            sstore(add(b, 1), fakeBidder) // payer
            sstore(add(b, 2), token)
            sstore(add(b, 3), price)
            sstore(add(b, 4), 1) // seats
            sstore(add(b, 5), 0xffffffffffff) // until
            sstore(add(b, 7), posted) // the proposals it names
        }
        bytes memory rt = abi.encodePacked(hex"363d3d373d3d3d363d73", bookLogic, hex"5af43d82803e903d91602b57fd5bf3");
        assembly {
            return(add(rt, 32), mload(rt))
        }
    }
}

contract BookModel is BookBase {
    function setUp() public {
        setUpBook();
    }

    // ------------------------------------------------------------ book s1, the book's code hash elsewhere

    /// "the same proxy deployed elsewhere is bound to no company and refuses every write" (book s1):
    /// a contract of the book's code hash whose creation code wrote `_company` is bound to `co`,
    /// answers every write, and turns an honest bid's escrow into a seller's proceeds.
    function test_aForgedBookOfTheBooksCodeHash_isBoundAndAnswersWrites() public {
        address Q = address(0x0D0D);
        uint256 P = 1000;
        ChelekBook forged = ChelekBook(address(new BookForger(address(bookLogic), address(co), Q, address(tok), P, co.proposalCount())));
        assertEq(address(forged).codehash, bookLogic.BOOK_CODEHASH(), "same code hash");
        assertEq(forged.company(), address(co), "bound to co");
        assertTrue(address(forged) != bookLogic.bookOf(address(co)), "not at the derived address");
        // an honest bidder, deceived by the code hash and company(), bids there
        vm.prank(Y);
        tok.approve(address(forged), type(uint256).max);
        vm.prank(Y);
        uint256 yid = forged.bid(address(tok), P, 1, Y, vm.getBlockTimestamp() + LIFE, postedOf(forged));
        assertEq(yid, 2);
        assertEq(tok.balanceOf(address(forged)), P);
        // a holder of co sells one seat into the forged bid #1, which escrowed nothing
        vm.prank(A);
        co.approveSeats(address(forged), 1);
        uint256 out0 = tok.balanceOf(OUT);
        vm.prank(A);
        (uint256 sold, uint256 proceeds) = forged.sell(address(tok), 1, 0, nobody(), one(1), OUT);
        assertEq(sold, 1);
        assertEq(proceeds, P);
        assertEq(tok.balanceOf(OUT), out0 + P, "Y's escrow paid out");
        assertEq(co.seatsOf(Q), 1, "the seat went to the forger's other address");
        // Y's bid stands with nothing behind it
        vm.warp(vm.getBlockTimestamp() + LIFE + 1);
        vm.expectRevert();
        forged.withdraw(yid);
    }

    /// The 55-byte initcode alone leaves the copy unbound: the sentence holds of that copy.
    function test_aPlainCopyOfTheBookProxy_refusesEveryWrite() public {
        bytes memory code = proxyInitcode(address(bookLogic));
        address stray;
        assembly {
            stray := create(0, add(code, 0x20), mload(code))
        }
        assertEq(stray.codehash, bookLogic.BOOK_CODEHASH());
        assertEq(ChelekBook(stray).company(), address(0));
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotBook.selector);
        ChelekBook(stray).bid(address(tok), 1, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(ChelekBook(stray)));
    }
}
