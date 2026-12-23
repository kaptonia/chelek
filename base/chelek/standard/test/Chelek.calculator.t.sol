// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekClock} from "../src/ChelekClock.sol";

/// The schedule's calculator (ChelekClock): the count of watched minutes,
/// the walk and the calendar bound stand there, a company asks them of it
/// over its own schedule, and no company is founded where it does not stand.
contract ChelekCalculator is ChelekBase {
    function _calculator() internal pure returns (ChelekClock) {
        return ChelekClock(
            create2Address(DEPLOYER, keccak256("chelek/1/clock"), keccak256(type(ChelekClock).creationCode))
        );
    }

    function test_calculator_noCompanyWhereItDoesNotStand() public {
        setUpBase();
        address calc = address(_calculator());
        bytes memory code = calc.code;
        assertGt(code.length, 0);
        vm.etch(calc, ""); // a chain on which nobody has deployed it
        CharterValues memory c = defaultCharter();
        address a = deployThrough(foundingSalt(c), proxyInitcode(address(logic)));
        vm.expectRevert(Chelek.OrganFailed.selector);
        Chelek(a).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        // the calculator deployed, the same proxy founds
        vm.etch(calc, code);
        Chelek(a).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        assertEq(Chelek(a).seatCount(), 20);
    }

    function test_calculator_servesTheCompanyItsOwnSchedule() public {
        setUpBase();
        Chelek co = foundDefault(); // office hours at UTC+8, a window of three hours
        ChelekClock calc = _calculator();
        (uint256 offset, uint256[40] memory mask, uint256 watched) = co.schedule();
        // the count
        assertEq(watched, 5 * 8 * 60);
        assertEq(calc.count(mask), watched);
        // the walk: the company's two views and a posted proposal's clocks are the calculator's answers
        uint256 w = co.window();
        (uint256 deadline, uint256 expiry) = co.attentionDeadline(0);
        assertEq(deadline, calc.walk(mask, offset, watched, block.timestamp, w));
        assertEq(expiry, calc.walk(mask, offset, watched, deadline, w));
        (uint256 d2, uint256 e2) = co.walk(block.timestamp + 12345, 7777);
        assertEq(d2, calc.walk(mask, offset, watched, block.timestamp + 12345, 7777));
        assertEq(e2, calc.walk(mask, offset, watched, d2, 7777));
        uint256 id = post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
        (,,, uint256 pd, uint256 pe,,,,,,) = co.proposalOf(id);
        assertEq(pd, deadline);
        assertEq(pe, expiry);
        // the bound
        uint256 served = co.calendarBound();
        assertEq(served, 241200);
        assertEq(calc.bound(mask, watched, w), served);
        // a table that watches the whole week: the bound is the window itself, whoever is asked
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("all week");
        c.mask = allWeekMask();
        Chelek co2 = foundCompany(c);
        assertEq(co2.calendarBound(), c.window);
        assertEq(calc.bound(c.mask, 10080, c.window), c.window);
        assertEq(calc.count(c.mask), 10080);
    }

    function test_calculator_scheduleChangeCountsThroughIt() public {
        setUpBase();
        Chelek co = foundDefault();
        uint256[40] memory one = oneMinuteMask(77);
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSchedule, (3600, 0, one))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
        (,, uint256 watched) = co.schedule();
        assertEq(watched, 1);
        // a mask that watches nothing is no schedule, as before
        uint256[40] memory none;
        id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSchedule, (3600, 0, none))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        vm.expectRevert(); // CallFailed carrying BadMask
        co.executeProposal(id);
    }
}
