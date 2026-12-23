// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// Answers the true salt to one caller alone.
contract SaltForOne {
    bytes32 internal s;
    address internal who;

    constructor(bytes32 s_, address w) {
        s = s_;
        who = w;
    }

    function foundingSalt() external view returns (bytes32) {
        return msg.sender == who ? s : bytes32(0);
    }
}

/// Answers by the gas it is given.
contract SaltByGas {
    bytes32 internal s;

    constructor(bytes32 s_) {
        s = s_;
    }

    function foundingSalt() external view returns (bytes32) {
        return gasleft() % 2 == 0 ? s : bytes32(uint256(s) ^ 1);
    }
}

/// A factory that CREATE2s whatever it is given.
contract Nest {
    function make(bytes32 salt, bytes memory code) external returns (address a) {
        assembly {
            a := create2(0, add(code, 32), mload(code), salt)
        }
        require(a != address(0));
    }
}

/// VULN round 3, identity from angles the earlier rounds did not take: a
/// salt that answers by its caller or by its gas, a company proxy made by
/// CREATE (`new`), by a nested factory's CREATE2, and through the public
/// deployer by a nested factory; and the real company, which answers its
/// one salt to every caller under every gas.
contract Vuln3Identity is VulnBase {
    function setUp() public {
        setUpVuln();
    }

    function test_v3i_aSaltForTheBookAlone_orByGas_opensNothing() public {
        bytes32 real = co.foundingSalt();
        SaltForOne a = new SaltForOne(real, address(bookLogic));
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(address(a));
        SaltByGas g = new SaltByGas(real);
        for (uint256 gas = 30000; gas < 30010; gas++) {
            (bool ok, bytes memory ret) = address(bookLogic).call{gas: gas * 10}(abi.encodeCall(ChelekBook.open, (address(g))));
            assertFalse(ok);
            ret;
        }
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(address(g));
        // through the public deployer under the real salt: another initcode, another address
        address d1 = deployThrough(real, abi.encodePacked(type(SaltForOne).creationCode, abi.encode(real, address(bookLogic))));
        assertTrue(d1 != address(co));
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(d1);
    }

    function test_v3i_aProxyMadeAnyOtherWay_isNoCompany() public {
        bytes memory init = proxyInitcode(address(logic));
        CharterValues memory c = allWeekCharter(keccak256("a twin"));
        bytes32 salt = foundingSalt(c);
        // by CREATE
        address viaCreate;
        assembly {
            viaCreate := create(0, add(init, 32), mload(init))
        }
        // by a nested factory's CREATE2, under the charter's own salt
        Nest nest = new Nest();
        address viaNest = nest.make(salt, init);
        // by a nested factory that the public deployer itself made
        address nest2 = deployThrough(bytes32(uint256(7)), type(Nest).creationCode);
        address viaNest2 = Nest(nest2).make(salt, init);
        address[3] memory made = [viaCreate, viaNest, viaNest2];
        for (uint256 i = 0; i < 3; i++) {
            assertEq(made[i].codehash, address(co).codehash, "the company's code hash");
            vm.expectRevert(Chelek.WrongAddress.selector);
            Chelek(made[i]).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
            assertEq(Chelek(made[i]).foundingSalt(), bytes32(0));
            vm.expectRevert(ChelekBook.NotCompany.selector);
            bookLogic.open(made[i]);
        }
        // the charter's own address founds and opens
        Chelek real = foundCompany(c);
        assertTrue(address(real) != viaNest && address(real) != viaNest2 && address(real) != viaCreate);
        assertEq(ChelekBook(bookLogic.open(address(real))).company(), address(real));
    }

    function test_v3i_theRealSalt_isOneToEveryCallerAndGas() public {
        bytes32 s = co.foundingSalt();
        address[4] memory callers = [address(this), address(bookLogic), address(book), address(0xBEEF)];
        for (uint256 i = 0; i < 4; i++) {
            for (uint256 g = 0; g < 3; g++) {
                vm.prank(callers[i]);
                (bool ok, bytes memory ret) =
                    address(co).staticcall{gas: 20000 + g * 7777}(abi.encodeWithSignature("foundingSalt()"));
                assertTrue(ok);
                assertEq(abi.decode(ret, (bytes32)), s);
            }
        }
    }
}
