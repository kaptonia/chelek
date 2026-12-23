// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// The VULN seat's fixture: the book's company `co` (A 10, B 6, C 4), a
/// second company P (P1 15, P2 5) bound at `co` and trading at its book,
/// and helpers to raise admitted strangers in bulk.
abstract contract VulnBase is BookBase {
    Chelek internal P;
    ChelekWallet internal pw;
    address internal P1 = address(0xA1);
    address internal P2 = address(0xA2);
    address internal MGR = address(0x3A3A);
    address internal S = address(0x5757); // a stranger, admitted at `co`

    function setUpVuln() internal {
        setUpBook();
        CharterValues memory c = allWeekCharter(keccak256("the investing company"));
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(P1, 15);
        c.holders[1] = Chelek.Holder(P2, 5);
        P = foundCompany(c);
        pw = ChelekWallet(P.wallet());
        tok.mint(address(pw), 1e24);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.bindWallet, (address(pw), P.ledger())));
        calls[1] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.fund, (address(co))));
        passAtP(calls);
        admit(co, S);
        give(tok, S, address(book), 1e30);
    }

    /// Every seat of P affirms: the act fires at once.
    function passAtP(Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(P, P1, calls);
        vm.prank(P1);
        P.affirm(id);
        vm.prank(P2);
        P.affirm(id);
        P.executeProposal(id);
    }

    function appointMgrAtP() internal {
        string[] memory tags = new string[](0);
        passAtP(oneCall(address(P), abi.encodeCall(Chelek.appoint, (MGR, tags))));
    }

    /// A manager's silent act at P, fired at its deadline.
    function silentAtP(Chelek.Call[] memory calls) internal returns (uint256 id, bool ok, bytes memory ret) {
        vm.prank(MGR);
        id = P.propose(0, calls, address(0), 0, noIssue(), 0);
        warpPast(P, id);
        (ok, ret) = address(P).call(abi.encodeCall(Chelek.executeProposal, (id)));
    }

    /// `n` admitted strangers, each funded and with the book approved.
    function sybils(uint256 base, uint256 n) internal returns (address[] memory who) {
        who = new address[](n);
        for (uint256 i = 0; i < n; i++) {
            who[i] = address(uint160(base + i));
            admit(co, who[i]);
            give(tok, who[i], address(book), 1e18);
        }
    }
}
