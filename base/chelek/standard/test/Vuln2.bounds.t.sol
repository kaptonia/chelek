// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// VULN round 2, the two bounds: every `payer` and every `from` the seat
/// could construct against the standing allowances others leave a book.
contract Vuln2Bounds is VulnBase {
    bytes internal constant PROXY_PREFIX = hex"3d602d80600a3d3981f3363d3d373d3d3d363d73";
    bytes internal constant PROXY_SUFFIX = hex"5af43d82803e903d91602b57fd5bf3";

    function setUp() public {
        setUpVuln();
        // standing allowances to the book: X, Y, Z, W, S without limit (fixture);
        // P's wallet by a structural act; A's ten seats and P's seats at `co`
        passAtP(oneCall(address(pw), abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 1e22))));
        vm.prank(A);
        co.approveSeats(address(book), 10);
    }

    function _walletOf(address a) internal view returns (address) {
        return create2Address(a, bytes32(0), keccak256(abi.encodePacked(PROXY_PREFIX, address(walletLogic), PROXY_SUFFIX)));
    }

    /// An outsider names any address but its own and the one derived from
    /// its own: refused at every entry that pulls.
    function testFuzz_v2b_anOutsidersPayer(address payer, uint256 price, uint256 seats) public {
        vm.assume(payer != S && payer != _walletOf(S));
        price = bound(price, 1, 1e9);
        seats = bound(seats, 1, 10);
        address[] memory signers = new address[](1);
        signers[0] = address(0x5161);
        uint256 until = vm.getBlockTimestamp() + LIFE;
        vm.prank(S);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.bid(address(tok), price, seats, payer, until, postedOf(book));
        vm.prank(S);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.bidAcross(address(tok), price, seats, payer, signers, until);
        vm.prank(S);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.subscribe(address(tok), price, seats, payer, until, postedOf(book) + 1);
        vm.prank(S);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.subscribeAcross(address(tok), price, seats, payer, signers, until);
    }

    /// A company, through an act of its own, likewise: anything but itself and its wallet.
    function testFuzz_v2b_aCompanysPayer(address payer) public {
        vm.assume(payer != address(P) && payer != address(pw));
        Chelek.Call[] memory calls = oneCall(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, payer, vm.getBlockTimestamp() + LIFE, postedOf(book))));
        uint256 id = post(P, P1, calls);
        vm.prank(P1);
        P.affirm(id);
        vm.prank(P2);
        P.affirm(id);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekBook.BadPayer.selector))
        );
        P.executeProposal(id);
    }

    /// The seats side: every sale moves the caller's seats and none other's.
    /// A stranger with no seats, a holder with seats and no allowance, a
    /// holder selling more than its allowance: each reverts whole, and A's
    /// and P's standing allowances are untouched.
    function test_v2b_theSellerIsTheCallerAlone() public {
        // P holds two seats at `co` and leaves the book an allowance of two
        vm.prank(A);
        co.transferSeats(address(P), 2);
        passAtP(oneCall(address(co), abi.encodeCall(Chelek.approveSeats, (address(book), 2))));
        uint256 xb = placeBid(X, 1000, 5);
        uint256 aSeats = co.seatsOf(A);
        address[3] memory sellers = [S, B, C];
        for (uint256 i = 0; i < sellers.length; i++) {
            vm.prank(sellers[i]);
            vm.expectRevert(Chelek.SeatsNotApproved.selector);
            book.sell(address(tok), 1, 0, nobody(), one(xb), OUT);
        }
        // A sells within its allowance: A's seats move, nobody else's
        vm.prank(A);
        book.sell(address(tok), 3, 0, nobody(), one(xb), OUT);
        assertEq(co.seatsOf(A), aSeats - 3);
        assertEq(co.seatsOf(address(P)), 2);
        assertEq(co.seatAllowance(address(P), address(book)), 2);
        assertEq(co.seatAllowance(A, address(book)), 7);
        assertEq(co.seatsOf(X), 3);
        // A past its allowance reverts whole
        vm.prank(A);
        co.approveSeats(address(book), 1);
        vm.prank(A);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sell(address(tok), 2, 0, nobody(), one(xb), OUT);
        assertEq(co.seatsOf(A), aSeats - 3);
    }

    /// Fuzzed sales by fuzzed holders with fuzzed allowances: after each the
    /// only seats that fell are the caller's, the only seats that rose are
    /// bidders', and every allowance but the caller's to the book stands.
    function testFuzz_v2b_salesMoveTheCallersSeatsAlone(uint256 seed) public {
        address[3] memory hs = [A, B, C];
        for (uint256 i = 0; i < 3; i++) {
            vm.prank(hs[i]);
            co.approveSeats(address(book), uint256(keccak256(abi.encode(seed, i))) % 8);
        }
        address[4] memory bs = [X, Y, Z, W];
        uint256[] memory ids = new uint256[](4);
        for (uint256 i = 0; i < 4; i++) {
            ids[i] = placeBid(bs[i], 1 + uint256(keccak256(abi.encode(seed, "p", i))) % 50, 1 + i);
        }
        for (uint256 step = 0; step < 6; step++) {
            uint256 r = uint256(keccak256(abi.encode(seed, "s", step)));
            address seller = hs[r % 3];
            uint256 n = 1 + (r >> 8) % 6;
            uint256[3] memory before;
            uint256[3] memory allow0;
            for (uint256 i = 0; i < 3; i++) {
                before[i] = co.seatsOf(hs[i]);
                allow0[i] = co.seatAllowance(hs[i], address(book));
            }
            vm.prank(seller);
            try book.sell(address(tok), n, 0, nobody(), ids, OUT) returns (uint256 sold, uint256) {
                for (uint256 i = 0; i < 3; i++) {
                    if (hs[i] == seller) {
                        assertEq(co.seatsOf(hs[i]), before[i] - sold);
                        assertEq(co.seatAllowance(hs[i], address(book)), allow0[i] - sold);
                    } else {
                        assertEq(co.seatsOf(hs[i]), before[i]);
                        assertEq(co.seatAllowance(hs[i], address(book)), allow0[i]);
                    }
                }
            } catch {
                for (uint256 i = 0; i < 3; i++) {
                    assertEq(co.seatsOf(hs[i]), before[i]);
                    assertEq(co.seatAllowance(hs[i], address(book)), allow0[i]);
                }
            }
        }
    }
}
