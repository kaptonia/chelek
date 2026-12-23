// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// A contract whose runtime is the company proxy's, deployed by plain CREATE
/// at an address no charter determines: the company's code hash, never
/// foundable.
contract ShellMaker {
    function make(address impl) external returns (address a) {
        bytes memory code = abi.encodePacked(
            hex"3d602d80600a3d3981f3363d3d373d3d3d363d73", impl, hex"5af43d82803e903d91602b57fd5bf3"
        );
        assembly {
            a := create(0, add(code, 0x20), mload(code))
        }
    }
}

/// A relay a company may call: whatever it does at a table, it does as itself.
contract Relay {
    function go(address target, bytes calldata data) external returns (bool ok, bytes memory ret) {
        (ok, ret) = target.call(data);
    }
}

/// The book's two bounds under every construction of `payer` and of the
/// seller that the VULN brief lists, against standing allowances of every
/// kind at once.
contract VulnBounds is VulnBase {
    uint256 internal idX;

    function setUp() public {
        setUpVuln();
        vm.prank(A);
        co.approveSeats(address(book), 10); // A's standing seat allowance
        idX = placeBid(X, 500, 2);
        vm.prank(Y);
        book.subscribe(address(tok), 300, 2, Y, vm.getBlockTimestamp() + 100 * WINDOW, postedOf(book) + 1);
        // P's wallet leaves a standing token allowance at the book
        passAtP(oneCall(address(pw), abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 5000))));
        // P holds seats at `co` and leaves a standing seat allowance there too
        vm.prank(A);
        co.transferSeats(address(P), 2);
        passAtP(oneCall(address(co), abi.encodeCall(Chelek.approveSeats, (address(book), 2))));
    }

    struct Snap {
        uint256 seatsA;
        uint256 seatsP;
        uint256 allowA;
        uint256 allowP;
        uint256 balX;
        uint256 balY;
        uint256 balA;
        uint256 balW;
        uint256 balBook;
        uint256 allowW;
    }

    function _snap() internal view returns (Snap memory s) {
        s.seatsA = co.seatsOf(A);
        s.seatsP = co.seatsOf(address(P));
        s.allowA = co.seatAllowance(A, address(book));
        s.allowP = co.seatAllowance(address(P), address(book));
        s.balX = tok.balanceOf(X);
        s.balY = tok.balanceOf(Y);
        s.balA = tok.balanceOf(A);
        s.balW = tok.balanceOf(address(pw));
        s.balBook = tok.balanceOf(address(book));
        s.allowW = tok.allowance(address(pw), address(book));
    }

    function _same(Snap memory a, Snap memory b) internal pure {
        assertEq(a.seatsA, b.seatsA);
        assertEq(a.seatsP, b.seatsP);
        assertEq(a.allowA, b.allowA);
        assertEq(a.allowP, b.allowP);
        assertEq(a.balX, b.balX);
        assertEq(a.balY, b.balY);
        assertEq(a.balA, b.balA);
        assertEq(a.balW, b.balW);
        assertEq(a.balBook, b.balBook);
        assertEq(a.allowW, b.allowW);
    }

    /// Every payer but the caller itself, named by an admitted stranger, at
    /// a standing bid and on a subscription: refused, nothing moves.
    function test_bounds_everyForeignPayer_refused() public {
        tok.mint(A, 1e24);
        vm.prank(A);
        tok.approve(address(book), type(uint256).max); // even a payer that approved the book
        Snap memory s0 = _snap();
        address[11] memory payers = [
            A,
            X,
            Y,
            address(pw),
            P.ledger(),
            address(P),
            co.wallet(),
            co.ledger(),
            address(co),
            address(book),
            address(0)
        ];
        vm.startPrank(S);
        for (uint256 i = 0; i < payers.length; i++) {
            vm.expectRevert(ChelekBook.BadPayer.selector);
            book.bid(address(tok), 1, 1, payers[i], vm.getBlockTimestamp() + LIFE, postedOf(book));
            vm.expectRevert(ChelekBook.BadPayer.selector);
            book.subscribe(address(tok), 900, 1, payers[i], vm.getBlockTimestamp() + LIFE, postedOf(book) + 1);
        }
        vm.stopPrank();
        _same(s0, _snap());
    }

    /// A company names its own ledger, its own address, another company's
    /// wallet: only its own wallet or itself pass `_checkPayer`, and its own
    /// address pulls from nothing it has not approved.
    function test_bounds_aCompanyNamesNothingButItsWalletOrItself() public {
        Snap memory s0 = _snap();
        address[3] memory payers = [P.ledger(), co.wallet(), address(book)];
        for (uint256 i = 0; i < payers.length; i++) {
            uint256 id = post(P, P1, oneCall(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, payers[i], vm.getBlockTimestamp() + LIFE, postedOf(book)))));
            vm.prank(P1);
            P.affirm(id);
            vm.prank(P2);
            P.affirm(id);
            vm.expectRevert(
                abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekBook.BadPayer.selector))
            );
            P.executeProposal(id);
        }
        // itself: the pull is from the company's own address, which approved nothing
        uint256 id2 = post(P, P1, oneCall(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, address(P), vm.getBlockTimestamp() + LIFE, postedOf(book)))));
        vm.prank(P1);
        P.affirm(id2);
        vm.prank(P2);
        P.affirm(id2);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekBook.PullFailed.selector))
        );
        P.executeProposal(id2);
        _same(s0, _snap());
    }

    /// The seller is always the caller: a stranger with its own allowance and
    /// no seats, a holder without an allowance, a relay a company calls, and
    /// a company that calls the book through a relay, each move nothing of
    /// A's or P's.
    function test_bounds_theSellerIsAlwaysTheCaller() public {
        Snap memory s0 = _snap();
        vm.prank(S);
        co.approveSeats(address(book), 100);
        vm.prank(S);
        vm.expectRevert(Chelek.BadSeats.selector);
        book.sell(address(tok), 1, 0, nobody(), one(idX), S);
        vm.prank(B); // a holder that approved nothing
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sell(address(tok), 1, 0, nobody(), one(idX), B);
        // P, by a proposal, has a relay sell: the relay is the seller and holds nothing
        Relay r = new Relay();
        uint256 id = post(
            P,
            P1,
            oneCall(
                address(r),
                abi.encodeCall(
                    Relay.go, (address(book), abi.encodeCall(ChelekBook.sell, (address(tok), 1, 0, nobody(), one(idX), address(r))))
                )
            )
        );
        vm.prank(P1);
        P.affirm(id);
        vm.prank(P2);
        P.affirm(id);
        P.executeProposal(id); // the relay's call failed inside; P's seats untouched
        assertEq(co.seatsOf(address(r)), 0);
        s0.allowP = co.seatAllowance(address(P), address(book));
        _same(s0, _snap());
    }

    /// A contract of the company's code hash at an address no charter
    /// determines: open gives it a book, but it can never be founded and
    /// never speaks, so `wallet()` answers zero and no payer passes through it.
    function test_bounds_aShellByPlainCreate_neverSpeaks() public {
        address shell = new ShellMaker().make(address(logic));
        assertEq(shell.codehash, address(co).codehash);
        assertEq(Chelek(shell).wallet(), address(0));
        Chelek.Holder[] memory hs = new Chelek.Holder[](1);
        hs[0] = Chelek.Holder(S, 1);
        uint256[40] memory m = allWeekMask();
        vm.expectRevert(Chelek.WrongAddress.selector);
        Chelek(shell).found(keccak256("x"), 1, WINDOW, 0, m, hs);
        vm.expectRevert(Chelek.NotFounded.selector);
        Chelek(shell).propose(0, oneCall(address(book), hex"00"), address(0), 0, noIssue(), 0);
        vm.expectRevert(Chelek.NotFounded.selector);
        Chelek(shell).executeProposal(0);
        // and opens no book: its address is no address the deployer derives from a salt it reports
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(shell);
    }

    /// A manager's silent acts at P that try to reach P's seats or P's wallet
    /// through the book and a relay: every one fails or moves the relay's
    /// own nothing, except the standing allowances P's majority left, which
    /// are the proposal's shape (book s10) and are spent here to show the line.
    function test_bounds_aManagerFindsNoRouteButWhatTheMajorityLeft() public {
        appointMgrAtP();
        // clear both standing allowances first, as the shape of book s10 does
        passAtP(oneCall(address(co), abi.encodeCall(Chelek.approveSeats, (address(book), 0))));
        passAtP(oneCall(address(pw), abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 0))));
        Snap memory s0 = _snap();
        Relay r = new Relay();
        bytes[6] memory tries = [
            abi.encodeCall(ChelekBook.sell, (address(tok), 1, 0, nobody(), one(idX), MGR)),
            abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, address(pw), vm.getBlockTimestamp() + LIFE, postedOf(book))),
            abi.encodeCall(ChelekBook.subscribe, (address(tok), 900, 1, address(pw), vm.getBlockTimestamp() + LIFE, postedOf(book) + 1)),
            abi.encodeCall(Chelek.transferSeatsFrom, (address(P), MGR, 1)),
            abi.encodeCall(Relay.go, (address(co), abi.encodeCall(Chelek.transferSeats, (MGR, 1)))),
            abi.encodeCall(Relay.go, (address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, address(pw), vm.getBlockTimestamp() + LIFE, postedOf(book)))))
        ];
        address[6] memory targets = [address(book), address(book), address(book), address(co), address(r), address(r)];
        for (uint256 i = 0; i < tries.length; i++) {
            (uint256 id, bool ok,) = silentAtP(oneCall(targets[i], tries[i]));
            (,, bool structural,,,,,,,,) = P.proposalOf(id);
            assertFalse(structural);
            if (ok) assertTrue(targets[i] == address(r)); // only the relay's own failing call "succeeds"
        }
        _same(s0, _snap());
    }
}
