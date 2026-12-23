// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// Approves an operator over its own seats at a table, for whoever calls.
contract Forwarder {
    function approveAt(Chelek table, address operator, uint256 n) external {
        table.approveSeats(operator, n);
    }

    function moveAt(Chelek table, address from, address to, uint256 n) external {
        table.transferSeatsFrom(from, to, n);
    }
}

/// VULN round 2, the company's seat allowance: the operator's move against
/// the holder's own, and every shape of a manager's silent act that might
/// do a structural thing without reading as one.
contract Vuln2Company is VulnBase {
    address internal constant OP = address(0x0909);

    function setUp() public {
        setUpVuln();
        // P holds four seats at `co`
        vm.prank(A);
        co.transferSeats(address(P), 4);
        appointMgrAtP();
    }

    /// The operator's move is the holder's move: for fuzzed holders,
    /// recipients, counts and allowances, `transferSeatsFrom` within the
    /// allowance succeeds or fails exactly as the holder's own
    /// `transferSeats` does, with the same error bytes and the same
    /// registry after; beyond the allowance it is `SeatsNotApproved` and
    /// nothing moves; a refusal spends no allowance.
    function testFuzz_v2c_theOperatorsMove_isTheHoldersMove(uint8 fi, uint8 ti, uint256 nSeed, uint256 aSeed) public {
        address[5] memory froms = [A, B, C, address(P), S];
        address[9] memory tos = [B, C, X, address(0), address(co), co.wallet(), co.ledger(), address(book), OP];
        address from = froms[fi % 5];
        address to = ti % 10 == 9 ? from : tos[ti % 10];
        uint256 have = co.seatsOf(from);
        uint256[5] memory ns = [uint256(0), 1, have, have + 1, type(uint256).max];
        uint256 n = ns[nSeed % 5];
        uint256[4] memory as_ = [uint256(0), n == 0 ? 0 : n - 1, n, type(uint256).max];
        uint256 allowance = as_[aSeed % 4];

        uint256 snap = vm.snapshotState();
        vm.prank(from);
        (bool ok1, bytes memory e1) = address(co).call(abi.encodeCall(Chelek.transferSeats, (to, n)));
        bytes32 reg1 = _registry(from, to);
        vm.revertToState(snap);

        vm.prank(from);
        co.approveSeats(OP, allowance);
        vm.prank(OP);
        (bool ok2, bytes memory e2) = address(co).call(abi.encodeCall(Chelek.transferSeatsFrom, (from, to, n)));
        bytes32 reg2 = _registry(from, to);
        if (allowance >= n) {
            assertEq(ok1, ok2, "outcome");
            assertEq(e1, e2, "error bytes");
            assertEq(reg1, reg2, "registry");
            assertEq(co.seatAllowance(from, OP), ok2 ? allowance - n : allowance);
        } else {
            assertFalse(ok2);
            assertEq(e2, abi.encodeWithSelector(Chelek.SeatsNotApproved.selector));
            assertEq(co.seatAllowance(from, OP), allowance);
            assertEq(co.seatsOf(from), have);
        }
    }

    function _registry(address from, address to) internal view returns (bytes32) {
        return keccak256(abi.encode(co.seatsOf(from), co.seatsOf(to), co.holders(), co.seatCount()));
    }

    /// A manager's silent act at P, its propose attempted and, where it
    /// posts, fired at the deadline; returns whether the propose was
    /// refused and the execution's outcome.
    function _silent(Chelek.Call[] memory calls) internal returns (bool posted, bool ok, bytes memory ret) {
        vm.prank(MGR);
        try P.propose(0, calls, address(0), 0, noIssue(), 0) returns (uint256 id) {
            posted = true;
            warpPast(P, id);
            (ok, ret) = address(P).call(abi.encodeCall(Chelek.executeProposal, (id)));
        } catch (bytes memory err) {
            ret = err;
        }
    }

    /// Every call shape the seat found by which P's manager might move P's
    /// seats at `co`, leave an allowance over them or over P's wallet, or
    /// bid with P's money, on silence: each is refused at the posting as
    /// structural, fails at execution, or does no such thing. P's seats,
    /// P's allowances at `co` and P's wallet are as they were.
    function test_v2c_aManagersEveryShape_movesNothingOfP() public {
        Forwarder fw = new Forwarder();
        uint256 xb = placeBid(X, 1000, 4);
        uint256 pwBal = tok.balanceOf(address(pw));
        bytes[] memory refusedAtPosting = new bytes[](6);
        address[] memory refusedTo = new address[](6);
        (refusedTo[0], refusedAtPosting[0]) = (address(co), abi.encodeCall(Chelek.approveSeats, (address(book), 4)));
        (refusedTo[1], refusedAtPosting[1]) = (address(co), abi.encodeCall(Chelek.transferSeats, (S, 4)));
        (refusedTo[2], refusedAtPosting[2]) =
            (address(pw), abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 1e20)));
        (refusedTo[3], refusedAtPosting[3]) = (address(co), abi.encodeCall(Chelek.bindWallet, (S, S)));
        (refusedTo[4], refusedAtPosting[4]) = (address(co), abi.encodeCall(Chelek.affirm, (0)));
        // the same selector to any target reads structural: an approval through a forwarder's own entry named alike
        (refusedTo[5], refusedAtPosting[5]) = (address(fw), abi.encodeCall(Chelek.approveSeats, (address(book), 4)));
        for (uint256 i = 0; i < refusedTo.length; i++) {
            (bool posted,, bytes memory err) = _silent(oneCall(refusedTo[i], refusedAtPosting[i]));
            assertFalse(posted);
            assertEq(err, abi.encodeWithSelector(Chelek.ManagerStructural.selector));
        }
        // posted on silence and failing at execution, or doing nothing of P's
        Chelek.Call[] memory c;
        bool ok;
        bytes memory ret;
        // the operator's move with no allowance, P its own operator
        (, ok, ret) = _silent(oneCall(address(co), abi.encodeCall(Chelek.transferSeatsFrom, (address(P), S, 1))));
        assertFalse(ok);
        // the book's sale with no allowance
        (, ok,) = _silent(
            oneCall(address(book), abi.encodeCall(ChelekBook.sell, (address(tok), 4, 0, nobody(), one(xb), MGR)))
        );
        assertFalse(ok);
        // a bid paid by P's wallet with no allowance
        (, ok,) = _silent(oneCall(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, address(pw), vm.getBlockTimestamp() + LIFE, postedOf(book)))));
        assertFalse(ok);
        // a forwarder approving: it approves its own seats, P's allowance stays zero
        (, ok,) = _silent(oneCall(address(fw), abi.encodeCall(Forwarder.approveAt, (co, address(book), 4))));
        assertTrue(ok);
        assertEq(co.seatAllowance(address(fw), address(book)), 4);
        // a forwarder moving P's seats as an operator: it holds no allowance of P's
        (, ok,) = _silent(oneCall(address(fw), abi.encodeCall(Forwarder.moveAt, (co, address(P), MGR, 1))));
        assertFalse(ok);
        // the structural selector behind a leading byte: no entry of the table answers it
        (, ok,) = _silent(
            oneCall(address(co), abi.encodePacked(bytes1(0x00), abi.encodeCall(Chelek.approveSeats, (address(book), 4))))
        );
        assertFalse(ok);
        // three bytes of a selector; an empty call to the table
        (, ok,) = _silent(oneCall(address(co), hex"953155"));
        assertFalse(ok);
        (, ok,) = _silent(oneCall(address(co), ""));
        assertFalse(ok);
        // the wallet's pay aimed at the table as a token: the table answers no `transfer`
        (, ok,) = _silent(oneCall(address(pw), abi.encodeCall(ChelekWallet.pay, (address(co), MGR, 4))));
        assertFalse(ok);
        // a nested execution of another of P's proposals
        uint256 other = post(P, P1, oneCall(address(co), abi.encodeCall(Chelek.approveSeats, (address(book), 4))));
        vm.prank(P1);
        P.affirm(other);
        vm.prank(P2);
        P.affirm(other);
        (, ok, ret) = _silent(oneCall(address(P), abi.encodeCall(Chelek.executeProposal, (other))));
        assertFalse(ok);
        // the company's own address approving the book and bidding as its own payer: it holds nothing
        c = new Chelek.Call[](2);
        c[0] = Chelek.Call(address(tok), 0, abi.encodeCall(MockERC20.approve, (address(book), type(uint256).max)));
        c[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, address(P), vm.getBlockTimestamp() + LIFE, postedOf(book))));
        (, ok,) = _silent(c);
        assertFalse(ok);
        // a hold at `co`'s book as P, a holder there, of seats it gave the book no allowance for
        address[] memory sg = new address[](1);
        sg[0] = address(0x5161);
        (, ok,) = _silent(
            oneCall(
                address(book),
                abi.encodeCall(ChelekBook.freeze, (keccak256("a deal"), X, 1, sg, vm.getBlockTimestamp() + 1 days))
            )
        );
        assertFalse(ok);
        // after it all
        assertEq(co.seatsOf(address(P)), 4);
        assertEq(co.seatAllowance(address(P), address(book)), 0);
        assertEq(co.seatAllowance(address(P), address(P)), 0);
        assertEq(co.seatAllowance(address(P), address(fw)), 0);
        assertEq(tok.allowance(address(pw), address(book)), 0);
        assertEq(tok.balanceOf(address(pw)), pwBal);
        (,,,, uint256 left,,) = book.bidOf(xb);
        assertEq(left, 4);
    }
}
