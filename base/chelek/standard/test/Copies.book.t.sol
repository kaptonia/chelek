// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";

/// The copies book (revision s1.3): its address through the public deployer
/// under keccak256("chelek/1/copies") on any chain id; every refusal and the
/// event of `record` and of `strike`; records that stand under their caller
/// alone (read by anyone, moved by their caller only); a struck chain that
/// takes a new record; a replacement as a strike and then a record; `copyOf`
/// answering zero where there is no record; and no value taken in any form.
contract CopiesBook is ChelekBase {
    bytes32 internal constant SALT = keccak256("chelek/1/copies");

    ChelekCopies internal copies;

    address internal X = address(0x1001);
    address internal Y = address(0x1002);
    address internal Y2 = address(0x1003);

    event Recorded(address indexed company, uint256 indexed chain, address copy);
    event Struck(address indexed company, uint256 indexed chain, address copy);

    function setUp() public {
        setUpBase();
        vm.chainId(1);
        copies = ChelekCopies(deployThrough(SALT, type(ChelekCopies).creationCode));
    }

    function _has(uint256[] memory list, uint256 c) internal pure returns (bool) {
        for (uint256 i = 0; i < list.length; i++) {
            if (list[i] == c) return true;
        }
        return false;
    }

    // ---- the address ----

    function test_theAddress_isTheDeployersUnderTheSalt_onEveryChainId() public {
        bytes memory initcode = type(ChelekCopies).creationCode;
        address want = create2Address(DEPLOYER, SALT, keccak256(initcode));
        assertEq(address(copies), want, "the CREATE2 address of the salt and the creation code");
        assertEq(address(copies).code, vm.getDeployedCode("ChelekCopies.sol:ChelekCopies"), "the runtime code");
        emit log_named_bytes32("copies creation code hash", keccak256(initcode));
        emit log_named_address("copies address", address(copies));
        emit log_named_bytes32("copies code hash", address(copies).codehash);
        emit log_named_uint("copies runtime size", address(copies).code.length);
        // under the same salt the deployer makes nothing a second time (a collision burns what it is given)
        (bool ok,) = DEPLOYER.call{gas: 1_000_000}(abi.encodePacked(SALT, initcode));
        assertFalse(ok, "a second deployment under the salt");
        // the same bytes on another chain id land at the same address
        uint256[3] memory ids = [uint256(10), 8453, 11155111];
        for (uint256 i = 0; i < ids.length; i++) {
            uint256 snap = vm.snapshotState();
            vm.etch(address(copies), ""); // the address as it is on a chain the book is not yet deployed on
            vm.setNonceUnsafe(address(copies), 0);
            vm.chainId(ids[i]);
            assertEq(deployThrough(SALT, initcode), want, "the address on another chain id");
            vm.revertToStateAndDelete(snap);
        }
    }

    // ---- record ----

    function test_record_refusesThisChainsId() public {
        vm.prank(X);
        vm.expectRevert(ChelekCopies.OwnChain.selector);
        copies.record(1, Y);
        vm.chainId(10);
        vm.prank(X);
        vm.expectRevert(ChelekCopies.OwnChain.selector);
        copies.record(10, Y);
        vm.prank(X);
        copies.record(1, Y); // chain 1 is another chain now
        assertEq(copies.copyOf(X, 1), Y);
    }

    function test_record_refusesTheZeroCopy() public {
        vm.prank(X);
        vm.expectRevert(ChelekCopies.ZeroCopy.selector);
        copies.record(10, address(0));
        assertEq(copies.chainsOf(X).length, 0);
    }

    function test_record_refusesAChainTheCallerHasARecordFor() public {
        vm.prank(X);
        copies.record(10, Y);
        vm.prank(X);
        vm.expectRevert(ChelekCopies.AlreadyRecorded.selector);
        copies.record(10, Y2);
        vm.prank(X);
        vm.expectRevert(ChelekCopies.AlreadyRecorded.selector);
        copies.record(10, Y); // the same copy again is no exception
        assertEq(copies.copyOf(X, 10), Y);
        assertEq(copies.chainsOf(X).length, 1);
        // another caller's record for that chain is its own
        vm.prank(Y2);
        copies.record(10, Y);
        assertEq(copies.copyOf(Y2, 10), Y);
    }

    function test_record_writesAndSaysSo() public {
        vm.expectEmit(true, true, false, true, address(copies));
        emit Recorded(X, 10, Y);
        vm.prank(X);
        copies.record(10, Y);
        assertEq(copies.copyOf(X, 10), Y);
        uint256[] memory cs = copies.chainsOf(X);
        assertEq(cs.length, 1);
        assertEq(cs[0], 10);
    }

    function testFuzz_record_anyOtherChainAndAnyNonzeroCopy(uint256 chain, address copy) public {
        vm.assume(chain != 1 && copy != address(0));
        vm.prank(X);
        copies.record(chain, copy);
        assertEq(copies.copyOf(X, chain), copy);
        assertTrue(_has(copies.chainsOf(X), chain));
    }

    // ---- strike ----

    function test_strike_refusesWhereTheCallerHasNoRecord() public {
        vm.prank(X);
        vm.expectRevert(ChelekCopies.NotRecorded.selector);
        copies.strike(10);
        // another's record for that chain is not the caller's
        vm.prank(Y);
        copies.record(10, X);
        vm.prank(X);
        vm.expectRevert(ChelekCopies.NotRecorded.selector);
        copies.strike(10);
        // nor is this chain's id ever recorded
        vm.prank(X);
        vm.expectRevert(ChelekCopies.NotRecorded.selector);
        copies.strike(1);
        // a struck record is gone
        vm.prank(X);
        copies.record(10, Y);
        vm.prank(X);
        copies.strike(10);
        vm.prank(X);
        vm.expectRevert(ChelekCopies.NotRecorded.selector);
        copies.strike(10);
    }

    function test_strike_deletesAndSaysSoWithTheCopy() public {
        vm.prank(X);
        copies.record(10, Y);
        vm.prank(X);
        copies.record(8453, Y2);
        vm.expectEmit(true, true, false, true, address(copies));
        emit Struck(X, 10, Y);
        vm.prank(X);
        copies.strike(10);
        assertEq(copies.copyOf(X, 10), address(0));
        uint256[] memory cs = copies.chainsOf(X);
        assertEq(cs.length, 1);
        assertEq(cs[0], 8453);
        assertEq(copies.copyOf(X, 8453), Y2);
    }

    // ---- under the caller alone ----

    function test_aRecordStandsUnderItsCallerAlone_readByAnyone_movedByNoOneElse() public {
        vm.prank(X);
        copies.record(10, Y);
        // anyone reads it
        vm.prank(address(0xBAD));
        assertEq(copies.copyOf(X, 10), Y);
        // no one else strikes it
        vm.prank(address(0xBAD));
        vm.expectRevert(ChelekCopies.NotRecorded.selector);
        copies.strike(10);
        // no one else's record replaces it
        vm.prank(address(0xBAD));
        copies.record(10, Y2);
        assertEq(copies.copyOf(X, 10), Y);
        assertEq(copies.copyOf(address(0xBAD), 10), Y2);
        // the copy it names, recording here, records under itself and changes nothing of X's
        vm.prank(Y);
        copies.record(10, X);
        assertEq(copies.copyOf(Y, 10), X);
        assertEq(copies.copyOf(X, 10), Y);
        // the other's strike touches only the other's record
        vm.prank(address(0xBAD));
        copies.strike(10);
        assertEq(copies.copyOf(X, 10), Y);
        assertEq(copies.chainsOf(X).length, 1);
    }

    function test_aStruckChain_takesANewRecord() public {
        vm.startPrank(X);
        copies.record(10, Y);
        copies.strike(10);
        copies.record(10, Y);
        assertEq(copies.copyOf(X, 10), Y);
        assertEq(copies.chainsOf(X).length, 1);
        copies.strike(10);
        copies.record(10, Y2);
        vm.stopPrank();
        assertEq(copies.copyOf(X, 10), Y2);
        assertEq(copies.chainsOf(X).length, 1);
    }

    function test_replacingTheCopyOnAChain_isAStrikeThenARecord() public {
        vm.prank(X);
        copies.record(10, Y);
        // a record over a record is refused
        vm.prank(X);
        vm.expectRevert(ChelekCopies.AlreadyRecorded.selector);
        copies.record(10, Y2);
        // the strike, then the record
        vm.expectEmit(true, true, false, true, address(copies));
        emit Struck(X, 10, Y);
        vm.prank(X);
        copies.strike(10);
        vm.expectEmit(true, true, false, true, address(copies));
        emit Recorded(X, 10, Y2);
        vm.prank(X);
        copies.record(10, Y2);
        assertEq(copies.copyOf(X, 10), Y2);
        assertEq(copies.chainsOf(X).length, 1);
    }

    function testFuzz_copyOf_answersZeroWhereThereIsNoRecord(address company, uint256 chain) public view {
        assertEq(copies.copyOf(company, chain), address(0));
        assertEq(copies.chainsOf(company).length, 0);
    }

    function test_copyOf_answersZeroForAChainNotRecorded_besideOnesThatAre() public {
        vm.prank(X);
        copies.record(10, Y);
        assertEq(copies.copyOf(X, 8453), address(0));
        assertEq(copies.copyOf(X, 1), address(0));
        assertEq(copies.copyOf(Y, 10), address(0)); // the copy named is no company of the book's
    }

    // ---- no value ----

    function test_noValue_noReceive_noFallback() public {
        vm.deal(X, 10 ether);
        vm.startPrank(X);
        (bool ok,) = address(copies).call{value: 1}(abi.encodeCall(ChelekCopies.record, (10, Y)));
        assertFalse(ok, "record with value");
        assertEq(copies.copyOf(X, 10), address(0));
        copies.record(10, Y);
        (ok,) = address(copies).call{value: 1}(abi.encodeCall(ChelekCopies.strike, (10)));
        assertFalse(ok, "strike with value");
        assertEq(copies.copyOf(X, 10), Y);
        (ok,) = address(copies).call{value: 1}(abi.encodeCall(ChelekCopies.copyOf, (X, 10)));
        assertFalse(ok, "a view with value");
        (ok,) = address(copies).call{value: 1}(abi.encodeCall(ChelekCopies.chainsOf, (X)));
        assertFalse(ok, "a view with value");
        (ok,) = address(copies).call{value: 1}("");
        assertFalse(ok, "plain value: no receive");
        (ok,) = address(copies).call("");
        assertFalse(ok, "empty calldata: no fallback");
        (ok,) = address(copies).call(hex"deadbeef");
        assertFalse(ok, "an unknown selector: no fallback");
        (ok,) = address(copies).call(hex"4674dc");
        assertFalse(ok, "three bytes of a selector");
        vm.stopPrank();
        assertEq(address(copies).balance, 0);
    }

    /// The book's whole face: the four entries and nothing else.
    function test_theFace_isFourEntries() public {
        string[] memory sigs = vm.parseJsonKeys(vm.readFile("out/ChelekCopies.sol/ChelekCopies.json"), ".methodIdentifiers");
        assertEq(sigs.length, 4);
        bytes32[4] memory want = [
            keccak256("chainsOf(address)"),
            keccak256("copyOf(address,uint256)"),
            keccak256("record(uint256,address)"),
            keccak256("strike(uint256)")
        ];
        for (uint256 i = 0; i < sigs.length; i++) {
            bool found;
            for (uint256 j = 0; j < 4; j++) {
                if (keccak256(bytes(sigs[i])) == want[j]) found = true;
            }
            assertTrue(found, sigs[i]);
        }
        assertEq(ChelekCopies.record.selector, bytes4(0x83ac0c57));
        assertEq(ChelekCopies.strike.selector, bytes4(0x4674dce3));
    }
}
