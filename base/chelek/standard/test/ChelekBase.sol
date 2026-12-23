// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekLedger} from "../src/ChelekLedger.sol";
import {ChelekClock} from "../src/ChelekClock.sol";
import {MockERC20} from "./MockERC20.sol";

/// Shared fixture: the public deployer etched at its mainnet address, the two
/// logics deployed through it under keccak256("chelek/1") and
/// keccak256("chelek/1/wallet"), a charter's values, the founding salt and
/// the company proxy deployed and founded at the address the charter
/// determines (charter/1 s6).
abstract contract ChelekBase is Test {
    address internal constant DEPLOYER = 0x4e59b44847b379578588920cA78FbF26c0B4956C;
    bytes internal constant DEPLOYER_CODE =
        hex"7fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffe03601600081602082378035828234f58015156039578182fd5b8082525050506014600cf3";
    bytes32 internal constant TH_HOLDER = keccak256("Holder(address holder,uint256 seats)");
    bytes32 internal constant TH_FOUNDING = keccak256(
        "Founding(uint256 chain,bytes32 charterHash,uint256 seats,uint256 window,uint256 offset,uint256[40] mask,Holder[] holders)Holder(address holder,uint256 seats)"
    );
    uint256 internal constant MONDAY = 345600; // 1970-01-05 00:00 UTC
    uint256 internal constant WEEK = 10080;

    Chelek internal logic;
    ChelekWallet internal walletLogic;
    ChelekLedger internal ledgerLogic;
    MockERC20 internal tok;

    address internal A = address(0xA11CE);
    address internal B = address(0xB0B);
    address internal C = address(0xCA11);
    address internal FA = address(0xFA11CE); // A's funding wallet
    address internal FB = address(0xFB0B);
    address internal FC = address(0xFCA11);

    function setUpBase() internal {
        vm.warp(MONDAY + 52 * WEEK * 60 + 9 * 3600 - 480 * 60); // Monday 09:00 at UTC+8
        vm.etch(DEPLOYER, DEPLOYER_CODE);
        walletLogic = ChelekWallet(deployThrough(keccak256("chelek/1/wallet"), type(ChelekWallet).creationCode));
        ledgerLogic = ChelekLedger(deployThrough(keccak256("chelek/1/ledger"), type(ChelekLedger).creationCode));
        deployThrough(keccak256("chelek/1/clock"), type(ChelekClock).creationCode);
        logic = Chelek(deployThrough(keccak256("chelek/1"), type(Chelek).creationCode));
        tok = new MockERC20();
        vm.label(A, "A");
        vm.label(B, "B");
        vm.label(C, "C");
    }

    function deployThrough(bytes32 salt, bytes memory initcode) internal returns (address a) {
        (bool ok, bytes memory ret) = DEPLOYER.call(abi.encodePacked(salt, initcode));
        require(ok && ret.length == 20, "deployer");
        a = address(bytes20(ret));
        require(a.code.length != 0, "no code");
    }

    function proxyInitcode(address impl) internal pure returns (bytes memory) {
        return
            abi.encodePacked(hex"3d602d80600a3d3981f3363d3d373d3d3d363d73", impl, hex"5af43d82803e903d91602b57fd5bf3");
    }

    function create2Address(address deployer, bytes32 salt, bytes32 initHash) internal pure returns (address) {
        return address(uint160(uint256(keccak256(abi.encodePacked(hex"ff", deployer, salt, initHash)))));
    }

    // ---- masks ----

    /// Office hours 9 to 17, Monday to Friday.
    function officeMask() internal pure returns (uint256[40] memory m) {
        for (uint256 d = 0; d < 5; d++) {
            for (uint256 i = d * 1440 + 9 * 60; i < d * 1440 + 17 * 60; i++) {
                m[i / 256] |= uint256(1) << (i % 256);
            }
        }
    }

    function allWeekMask() internal pure returns (uint256[40] memory m) {
        for (uint256 k = 0; k < 39; k++) {
            m[k] = type(uint256).max;
        }
        m[39] = (uint256(1) << 96) - 1;
    }

    function oneMinuteMask(uint256 i) internal pure returns (uint256[40] memory m) {
        m[i / 256] |= uint256(1) << (i % 256);
    }

    /// The Unix second of day/hour:minute:second in a UTC+`offset` clock, 52 weeks after the first Monday.
    function local(uint256 offset, uint256 day, uint256 hour, uint256 minute, uint256 second)
        internal
        pure
        returns (uint256)
    {
        return MONDAY + 52 * WEEK * 60 + ((day * 1440 + hour * 60 + minute) - offset) * 60 + second;
    }

    // ---- founding ----

    struct CharterValues {
        bytes32 charterHash;
        uint256 seats;
        uint256 window;
        uint256 offset;
        uint256[40] mask;
        Chelek.Holder[] holders;
    }

    function threeHolders() internal view returns (Chelek.Holder[] memory hs) {
        hs = new Chelek.Holder[](3);
        hs[0] = Chelek.Holder(A, 10);
        hs[1] = Chelek.Holder(B, 6);
        hs[2] = Chelek.Holder(C, 4);
    }

    function defaultCharter() internal view returns (CharterValues memory c) {
        c.charterHash = keccak256("a charter");
        c.seats = 20;
        c.window = 10800;
        c.offset = 480;
        c.mask = officeMask();
        c.holders = threeHolders();
    }

    function foundingSalt(CharterValues memory c) internal view returns (bytes32) {
        bytes memory hb;
        for (uint256 i = 0; i < c.holders.length; i++) {
            hb = abi.encodePacked(
                hb, keccak256(abi.encodePacked(TH_HOLDER, uint256(uint160(c.holders[i].holder)), c.holders[i].seats))
            );
        }
        return keccak256(
            abi.encodePacked(
                TH_FOUNDING,
                block.chainid,
                c.charterHash,
                c.seats,
                c.window,
                c.offset,
                keccak256(abi.encodePacked(c.mask)),
                keccak256(hb)
            )
        );
    }

    function companyAddress(CharterValues memory c) internal view returns (address) {
        return create2Address(DEPLOYER, foundingSalt(c), keccak256(proxyInitcode(address(logic))));
    }

    /// Deploys the proxy at the charter's address and founds it.
    function foundCompany(CharterValues memory c) internal returns (Chelek co) {
        address a = deployThrough(foundingSalt(c), proxyInitcode(address(logic)));
        co = Chelek(a);
        co.found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
    }

    function foundDefault() internal returns (Chelek co) {
        co = foundCompany(defaultCharter());
        bind(co, A, FA);
        bind(co, B, FB);
        bind(co, C, FC);
    }

    /// A holder names its funding wallet and the wallet accepts: both halves of a binding.
    function bind(Chelek co, address holder, address funding) internal {
        vm.prank(holder);
        co.bindWallet(funding, address(0));
        vm.prank(funding);
        co.acceptFunding(holder);
    }

    // ---- proposals ----

    function noCalls() internal pure returns (Chelek.Call[] memory c) {
        c = new Chelek.Call[](0);
    }

    function noIssue() internal pure returns (Chelek.Issue[] memory i) {
        i = new Chelek.Issue[](0);
    }

    function oneCall(address to, bytes memory data) internal pure returns (Chelek.Call[] memory c) {
        c = new Chelek.Call[](1);
        c[0] = Chelek.Call(to, 0, data);
    }

    /// A costless proposal of one call, posted by `who`.
    function post(Chelek co, address who, Chelek.Call[] memory calls) internal returns (uint256 id) {
        vm.prank(who);
        id = co.propose(0, calls, address(0), 0, noIssue(), keccak256("file"));
    }

    /// Mints to a funding wallet and grants the company's wallet (the puller) the allowance.
    function fund(address who, uint256 amount, address company_) internal {
        address w = Chelek(company_).wallet();
        tok.mint(who, amount);
        vm.prank(who);
        tok.approve(w, amount);
    }

    function warpPast(Chelek co, uint256 id) internal {
        (,,, uint256 deadline,,,,,,,) = co.proposalOf(id);
        vm.warp(deadline);
    }
}
