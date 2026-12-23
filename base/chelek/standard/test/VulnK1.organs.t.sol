// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekClock} from "../src/ChelekClock.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekLedger} from "../src/ChelekLedger.sol";

/// VULN, round one: the calculator, the copies book, the wallet and the
/// ledger under the revision's new code, and the book as a holder.
contract VulnK1Organs is AcrossBase {
    ChelekCopies internal copies;

    function setUp() public {
        setUpAcross();
        copies = ChelekCopies(deployThrough(keccak256("chelek/1/copies"), type(ChelekCopies).creationCode));
    }

    function _clock() internal view returns (ChelekClock) {
        return ChelekClock(
            create2Address(DEPLOYER, keccak256("chelek/1/clock"), keccak256(type(ChelekClock).creationCode))
        );
    }

    /// The calculator has nothing to take: no value, no storage, no write;
    /// arguments no company gives revert for their caller alone, and the
    /// company's own answers are unchanged afterwards.
    function test_k1_theCalculator_offersNothingToAttack() public {
        ChelekClock k = _clock();
        assertTrue(address(k).code.length > 0);
        uint256[40] memory m;
        (bool ok,) = address(k).call{value: 1}(abi.encodeCall(ChelekClock.count, (m)));
        assertFalse(ok, "no value");
        // a mask with no watched minute: the walk divides by zero, the bound underflows
        vm.expectRevert();
        k.walk(m, 0, 0, 0, 100);
        vm.expectRevert();
        k.bound(m, 0, 100);
        // nothing it was asked changed the company's answers
        (uint256 d0, uint256 e0) = co.attentionDeadline(0);
        k.count(allWeekMask());
        (uint256 d1, uint256 e1) = co.attentionDeadline(0);
        assertEq(d0, d1);
        assertEq(e0, e1);
        // and it answers no selector of the organs or of the books
        (ok,) = address(k).call(abi.encodeWithSignature("transfer(address,uint256)", address(1), 1));
        assertFalse(ok);
        (ok,) = address(k).call(abi.encodeWithSignature("declare(address)", address(1)));
        assertFalse(ok);
    }

    /// The copies book under several callers in any order: every caller
    /// moves its own records alone, and `chainsOf` is always exactly the
    /// chains `copyOf` answers nonzero for.
    function testFuzz_k1_copies_eachCallerItsOwn(uint256 seed) public {
        address[3] memory who = [address(0xC1), address(0xC2), address(0xC3)];
        uint256[4] memory chains = [uint256(1), 10, 137, 8453];
        for (uint256 step = 0; step < 40; step++) {
            seed = uint256(keccak256(abi.encode(seed, step)));
            address w = who[seed % 3];
            uint256 ch = chains[(seed >> 8) % 4];
            if ((seed >> 16) % 2 == 0) {
                vm.prank(w);
                (bool ok,) = address(copies).call(
                    abi.encodeCall(ChelekCopies.record, (ch, address(uint160(seed >> 96) | 1)))
                );
                ok;
            } else {
                vm.prank(w);
                (bool ok,) = address(copies).call(abi.encodeCall(ChelekCopies.strike, (ch)));
                ok;
            }
            for (uint256 i = 0; i < 3; i++) {
                uint256[] memory cs = copies.chainsOf(who[i]);
                uint256 n;
                for (uint256 j = 0; j < 4; j++) {
                    bool has = copies.copyOf(who[i], chains[j]) != address(0);
                    bool listed;
                    for (uint256 x = 0; x < cs.length; x++) {
                        if (cs[x] == chains[j]) {
                            assertFalse(listed, "listed twice");
                            listed = true;
                        }
                    }
                    assertEq(has, listed);
                    if (has) n++;
                }
                assertEq(cs.length, n);
            }
        }
    }

    /// The wallet's `fund` speaks `acceptFunding`, now gated to a current
    /// key: the wallet, which never declares, always is one; a stranger
    /// that declares toward the wallet changes nothing.
    function test_k1_aWalletsWord_isAlwaysACurrentKeys() public {
        putFamily();
        CharterValues memory u = allWeekCharter(keccak256("an upper table"));
        u.seats = 10;
        u.holders = new Chelek.Holder[](2);
        u.holders[0] = Chelek.Holder(address(co), 5);
        u.holders[1] = Chelek.Holder(W, 5);
        Chelek up = foundCompany(u);
        address w = co.wallet();
        vm.prank(T);
        (bool okd,) = SUCCESSION.call(abi.encodeWithSignature("declare(address)", w));
        assertTrue(okd);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(up), 0, abi.encodeCall(Chelek.bindWallet, (w, co.ledger())));
        calls[1] = Chelek.Call(w, 0, abi.encodeCall(ChelekWallet.fund, (address(up))));
        uint256 id = post(co, A, calls);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        vm.prank(C);
        co.affirm(id);
        co.executeProposal(id);
        (,, bool accepted) = up.bindingOf(address(co));
        assertTrue(accepted);
    }

    /// The ledger pays only inside the company's withdrawal: a former key, a
    /// stranger and the book reach it no other way.
    function test_k1_theLedger_paysNoOneDirectly() public {
        putFamily();
        address l = co.ledger();
        tok.mint(l, 1000);
        address[3] memory who = [A, T, address(book)];
        for (uint256 i = 0; i < 3; i++) {
            vm.prank(who[i]);
            vm.expectRevert(ChelekLedger.NotCompany.selector);
            ChelekLedger(l).pay(address(tok), who[i], 1);
        }
    }

    /// INFO: anyone holding a seat can send it to the book's address; the
    /// book then holds a seat for good (it has no entry that moves one), and
    /// what is withdrawn for it lands at the book past every entry.
    function test_k1_info_aSeatSentToTheBook_staysThere() public {
        vm.prank(C);
        co.transferSeats(address(book), 1);
        assertEq(co.seatsOf(address(book)), 1, "the book holds a seat");
        tok.mint(co.ledger(), 2000);
        co.withdrawFor(address(book), address(tok));
        assertGt(tok.balanceOf(address(book)), 0, "paid to the book, and stuck there");
    }
}
