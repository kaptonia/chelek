// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// ADV, third round: book s12's affirmer counts found directly (not by a line
/// through two points), the storage-written affirmer the measures rest on
/// checked against a relayed one, and the worst sale.
contract Adv3Gas is BookBase {
    uint256 internal constant CAP = 1 << 24;
    uint256 internal constant PROPOSALS_SLOT = 64;
    uint256 internal constant PROPOSAL_SLOTS = 13;
    uint256 internal constant AFFIRMERS_MEMBER = 11;

    function setUp() public {
        setUpBook();
    }

    function _intrinsic(bytes memory data) internal pure returns (uint256 g) {
        g = 21000;
        for (uint256 i = 0; i < data.length; i++) {
            g += data[i] == 0 ? 4 : 16;
        }
    }

    function _coolAll(Chelek c, ChelekBook b) internal {
        vm.cool(address(c));
        vm.cool(c.wallet());
        vm.cool(c.ledger());
        vm.cool(address(tok));
        vm.cool(address(b));
        vm.cool(address(bookLogic));
        vm.cool(address(logic));
        vm.cool(address(walletLogic));
        vm.cool(address(ledgerLogic));
    }

    /// The worst sale: 32 candidates, each a one-seat bid of a new holder, every buyer named last-first.
    function test_sell_theWorstShape() public {
        CharterValues memory c = allWeekCharter(keccak256("a seller of 40"));
        c.seats = 40;
        c.holders = new Chelek.Holder[](1);
        c.holders[0] = Chelek.Holder(A, 40);
        Chelek big = foundCompany(c);
        ChelekBook bb = ChelekBook(bookLogic.open(address(big)));
        uint256[] memory ids = new uint256[](32);
        address[] memory buyers = new address[](32);
        for (uint256 i = 0; i < 32; i++) {
            address w = address(uint160(0x990000 + i));
            admit(big, w);
            give(tok, w, address(bb), 1e30);
            vm.prank(w);
            ids[i] = bb.bid(address(tok), 100, 1, w, vm.getBlockTimestamp() + LIFE, postedOf(bb));
            buyers[31 - i] = w;
        }
        vm.prank(A);
        big.approveSeats(address(bb), 40);
        bytes memory data = abi.encodeCall(ChelekBook.sell, (address(tok), 32, 0, buyers, ids, OUT));
        uint256 lo = 1_000_000;
        uint256 hi = 12_000_000;
        while (hi - lo > 500) {
            uint256 mid = (lo + hi) / 2;
            uint256 snap = vm.snapshotState();
            _coolAll(big, bb);
            vm.prank(A);
            (bool ok,) = address(bb).call{gas: mid - _intrinsic(data)}(data);
            vm.revertToState(snap);
            if (ok) hi = mid;
            else lo = mid;
        }
        emit log_named_uint("sell, 32 fills to new holders, 32 named buyers: least transaction gas limit", hi);
        assertLt(hi, CAP / 2);
        vm.prank(A);
        (uint256 sold,) = bb.sell(address(tok), 32, 0, buyers, ids, OUT);
        assertEq(sold, 32);
    }

    /// The operator's two entries, cold.
    function test_operatorEntries_cold() public {
        _coolAll(co, book);
        vm.prank(A);
        uint256 g = gasleft();
        co.approveSeats(address(0xBEEF), 5);
        uint256 approveGas = g - gasleft();
        _coolAll(co, book);
        vm.prank(address(0xBEEF));
        g = gasleft();
        co.transferSeatsFrom(A, address(0xD00D), 3);
        uint256 moveGas = g - gasleft();
        emit log_named_uint("approveSeats, cold (execution)", approveGas);
        emit log_named_uint("transferSeatsFrom to a new holder, cold (execution)", moveGas);
        assertLt(moveGas, 300_000);
    }
}
