// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// A contract that answers `wallet()` and is no company.
contract FakeCompany {
    address public wallet;

    constructor(address w) {
        wallet = w;
    }

    function run(address target, bytes calldata data) external returns (bool ok, bytes memory ret) {
        (ok, ret) = target.call(data);
    }
}

/// A company at the book as buyer and seller, each by a proposal of its
/// own; and the two bounds on what a book may move.
contract BookCompany is BookBase {
    Chelek internal P; // holders P1 (15) and P2 (5); it binds at `co` and trades at `co`'s book
    address internal P1 = address(0xA1);
    address internal P2 = address(0xA2);
    address internal MGR = address(0x3A3A);
    ChelekWallet internal pw;

    function setUp() public {
        setUpBook();
        CharterValues memory c = allWeekCharter(keccak256("the investing company"));
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(P1, 15);
        c.holders[1] = Chelek.Holder(P2, 5);
        P = foundCompany(c);
        pw = ChelekWallet(P.wallet());
        tok.mint(address(pw), 1e24);
        // P binds its wallet at `co` and the wallet gives its word: one proposal, structural
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.bindWallet, (address(pw), P.ledger())));
        calls[1] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.fund, (address(co))));
        _passAtP(calls);
        (,, bool accepted) = co.bindingOf(address(P));
        assertTrue(accepted);
        vm.prank(A);
        co.approveSeats(address(book), 10);
    }

    /// Every seat of P affirms: the act fires at once.
    function _passAtP(Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(P, P1, calls);
        vm.prank(P1);
        P.affirm(id);
        vm.prank(P2);
        P.affirm(id);
        P.executeProposal(id);
    }

    function _bidAtP(uint256 price, uint256 seats) internal returns (uint256 bidId) {
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), price * seats)));
        calls[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.bid, (address(tok), price, seats, address(pw), vm.getBlockTimestamp() + LIFE, postedOf(book))));
        _passAtP(calls);
        bidId = book.bidCount();
    }

    // ---- buyer ----

    function test_company_buys_fromItsWallet_andTheAllowanceIsSpent() public {
        uint256 before = tok.balanceOf(address(pw));
        uint256 id = _bidAtP(500, 3);
        (address bidder, address payer,,,,,) = book.bidOf(id);
        assertEq(bidder, address(P));
        assertEq(payer, address(pw));
        assertEq(tok.balanceOf(address(pw)), before - 1500);
        assertEq(tok.allowance(address(pw), address(book)), 0);
        sellInto(A, 3, 0, one(id));
        assertEq(co.seatsOf(address(P)), 3);
        // what is left of a bid goes back to the wallet it came from
        uint256 id2 = _bidAtP(100, 2);
        vm.warp(untilOfBid(book, id2) + 1);
        book.withdraw(id2);
        assertEq(tok.balanceOf(address(pw)), before - 1500);
    }

    function test_company_bidIsStructural_aManagerCannotPostIt() public {
        string[] memory tags = new string[](0);
        _passAtP(oneCall(address(P), abi.encodeCall(Chelek.appoint, (MGR, tags))));
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 500)));
        calls[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.bid, (address(tok), 500, 1, address(pw), vm.getBlockTimestamp() + LIFE, postedOf(book))));
        vm.prank(MGR);
        vm.expectRevert(Chelek.ManagerStructural.selector);
        P.propose(0, calls, address(0), 0, noIssue(), 0);
        // without the allowance the manager's silent bid has nothing to pull
        vm.prank(MGR);
        uint256 id = P.propose(0, oneCall(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 500, 1, address(pw), vm.getBlockTimestamp() + LIFE, postedOf(book)))), address(0), 0, noIssue(), 0);
        warpPast(P, id);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekBook.PullFailed.selector))
        );
        P.executeProposal(id);
    }

    // ---- seller ----

    function _sellCalls(uint256 n, uint256[] memory ids, address to) internal view returns (Chelek.Call[] memory calls) {
        calls = new Chelek.Call[](3);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.approveSeats, (address(book), n)));
        calls[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.sell, (address(tok), n, 0, nobody(), ids, to)));
        calls[2] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.approveSeats, (address(book), 0)));
    }

    function test_company_sells_approveSellClear_andNoAllowanceOutlivesTheAct() public {
        vm.prank(A);
        co.transferSeats(address(P), 5);
        uint256 id = placeBid(X, 700, 2); // the company offers five; two are bid for
        uint256 pid = post(P, P1, _sellCalls(5, one(id), P.ledger()));
        (,, bool structural,,,,,,,,) = P.proposalOf(pid);
        assertTrue(structural);
        vm.prank(P1);
        P.affirm(pid);
        vm.prank(P2);
        P.affirm(pid);
        P.executeProposal(pid);
        assertEq(co.seatsOf(address(P)), 3);
        assertEq(co.seatsOf(X), 2);
        assertEq(co.seatAllowance(address(P), address(book)), 0);
        assertEq(tok.balanceOf(P.ledger()), 1400);
        // a manager's silent sale finds no allowance: the seats stay
        string[] memory tags = new string[](0);
        _passAtP(oneCall(address(P), abi.encodeCall(Chelek.appoint, (MGR, tags))));
        uint256 id2 = placeBid(Y, 1, 3);
        vm.prank(MGR);
        uint256 quiet = P.propose(0, oneCall(address(book), abi.encodeCall(ChelekBook.sell, (address(tok), 3, 0, nobody(), one(id2), MGR))), address(0), 0, noIssue(), 0);
        (,, structural,,,,,,,,) = P.proposalOf(quiet);
        assertFalse(structural);
        warpPast(P, quiet);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(Chelek.SeatsNotApproved.selector))
        );
        P.executeProposal(quiet);
        assertEq(co.seatsOf(address(P)), 3);
    }

    function test_company_sale_thatSellsNothing_reverts_andCanBeFiredAgain() public {
        vm.prank(A);
        co.transferSeats(address(P), 5);
        uint256 pid = post(P, P1, _sellCalls(2, one(1), address(pw))); // no bid stands yet
        vm.prank(P1);
        P.affirm(pid);
        warpPast(P, pid);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 1, abi.encodeWithSelector(ChelekBook.NothingSold.selector))
        );
        P.executeProposal(pid);
        assertEq(co.seatAllowance(address(P), address(book)), 0);
        placeBid(X, 700, 2);
        P.executeProposal(pid);
        assertEq(co.seatsOf(address(P)), 3);
        assertEq(tok.balanceOf(address(pw)), 1e24 + 1400);
    }

    // ---- the two bounds ----

    /// With a holder's seat allowance and bidders' token allowances all
    /// standing at the book, a third party's every entry moves no seat and
    /// no money of theirs.
    function test_bound_aThirdPartyMovesNothingOfAnyone() public {
        address T = address(0x7E1F);
        admit(co, T);
        uint256 idX = placeBid(X, 500, 2);
        address[] memory none = new address[](0);
        address[] memory signers = new address[](1);
        signers[0] = address(0x5161);
        uint256 u = vm.getBlockTimestamp() + LIFE;
        vm.prank(Y);
        (, uint256 lidY) = book.subscribe(address(tok), 300, 2, Y, u, postedOf(book) + 1);
        // a standing allowance from the company wallet too
        _passAtP(oneCall(address(pw), abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 5000))));
        uint256 seatsA = co.seatsOf(A);
        uint256 allowA = co.seatAllowance(A, address(book));
        uint256 balX = tok.balanceOf(X);
        uint256 balY = tok.balanceOf(Y);
        uint256 balW = tok.balanceOf(address(pw));
        uint256 held = tok.balanceOf(address(book));
        vm.startPrank(T);
        // T sells: only T's own seats would move, and it has none
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sell(address(tok), 1, 0, nobody(), one(idX), T);
        // T bids with another's money
        address[4] memory victims = [X, A, address(pw), address(P)];
        for (uint256 i = 0; i < victims.length; i++) {
            vm.expectRevert(ChelekBook.BadPayer.selector);
            book.bid(address(tok), 1, 1, victims[i], vm.getBlockTimestamp() + LIFE, postedOf(book));
            vm.expectRevert(ChelekBook.BadPayer.selector);
            book.bidAcross(address(tok), 1, 1, victims[i], signers, u);
            vm.expectRevert(ChelekBook.BadPayer.selector);
            book.subscribe(address(tok), 900, 1, victims[i], u, postedOf(book) + 1);
            vm.expectRevert(ChelekBook.BadPayer.selector);
            book.subscribeAcross(address(tok), 900, 1, victims[i], signers, u);
        }
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(idX);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lidY);
        vm.stopPrank();
        // a contract that answers `wallet()` with the company's wallet is no company
        FakeCompany fake = new FakeCompany(address(pw));
        admit(co, address(fake));
        (bool ok, bytes memory ret) = fake.run(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, address(pw), vm.getBlockTimestamp() + LIFE, postedOf(book))));
        assertFalse(ok);
        assertEq(bytes4(ret), ChelekBook.BadPayer.selector);
        (ok, ret) = fake.run(address(book), abi.encodeCall(ChelekBook.subscribe, (address(tok), 900, 1, address(pw), u, postedOf(book) + 1)));
        assertFalse(ok);
        assertEq(bytes4(ret), ChelekBook.BadPayer.selector);
        // another true company names this company's wallet: its own wallet is another
        assertEq(address(co).codehash, address(P).codehash);
        vm.prank(address(co));
        vm.expectRevert(); // the company is refused at its own book before any payer is read
        book.bid(address(tok), 1, 1, address(pw), vm.getBlockTimestamp() + LIFE, postedOf(book));
        assertEq(co.seatsOf(A), seatsA);
        assertEq(co.seatAllowance(A, address(book)), allowA);
        assertEq(tok.balanceOf(X), balX);
        assertEq(tok.balanceOf(Y), balY);
        assertEq(tok.balanceOf(address(pw)), balW);
        assertEq(tok.balanceOf(address(book)), held);
    }

    function test_bound_aSecondCompanyCannotNameTheFirstCompanysWallet() public {
        CharterValues memory c = allWeekCharter(keccak256("a second investing company"));
        c.holders = new Chelek.Holder[](1);
        c.holders[0] = Chelek.Holder(P1, 20);
        Chelek Q = foundCompany(c);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.bindWallet, (Q.wallet(), address(0))));
        calls[1] = Chelek.Call(Q.wallet(), 0, abi.encodeCall(ChelekWallet.fund, (address(co))));
        uint256 id = post(Q, P1, calls);
        vm.prank(P1);
        Q.affirm(id);
        Q.executeProposal(id);
        _passAtP(oneCall(address(pw), abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 5000))));
        id = post(Q, P1, oneCall(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, address(pw), vm.getBlockTimestamp() + LIFE, postedOf(book)))));
        vm.prank(P1);
        Q.affirm(id);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekBook.BadPayer.selector))
        );
        Q.executeProposal(id);
        assertEq(tok.balanceOf(address(pw)), 1e24);
    }
}
