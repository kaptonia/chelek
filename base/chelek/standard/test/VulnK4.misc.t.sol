// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekClock} from "../src/ChelekClock.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// The fourth round's other attempts: the company's one call to an address a
/// caller names (`objectUpstream`) aimed at every organ and book of the
/// standard; the sale's lock against the entries of an auction and of a
/// minting; the copies book's two lists after any order of records and strikes.
contract VulnK4MiscTest is AcrossBase {
    ChelekCopies internal copies;
    GaleedSuccessionBook internal sb;

    function setUp() public {
        setUpAcross();
        copies = ChelekCopies(deployThrough(keccak256("chelek/1/copies"), type(ChelekCopies).creationCode));
        sb = putFamily();
    }

    /// `objectUpstream` makes the company call `object(uint256)` on any
    /// address: aimed at the book, its logic, the wallet, the ledger, the
    /// copies book, the succession book, the calculator and the company
    /// itself, every one refuses, so the selector meets no entry of theirs.
    function test_k4_objectUpstream_atEveryOrgan_refused() public {
        address[] memory path = new address[](0);
        address clock =
            create2Address(DEPLOYER, keccak256("chelek/1/clock"), keccak256(type(ChelekClock).creationCode));
        assertGt(clock.code.length, 0);
        address[9] memory targets = [
            address(book),
            address(bookLogic),
            co.wallet(),
            co.ledger(),
            address(copies),
            SUCCESSION,
            address(co),
            address(walletLogic),
            clock
        ];
        for (uint256 i = 0; i < targets.length; i++) {
            vm.prank(A);
            vm.expectRevert();
            co.objectUpstream(targets[i], 0, path);
        }
        // the selector is none of theirs
        bytes4 obj = Chelek.object.selector;
        assertTrue(obj != ChelekBook.collect.selector && obj != ChelekBook.unlock.selector);
        assertTrue(obj != ChelekBook.thaw.selector && obj != ChelekBook.withdraw.selector);
        assertTrue(obj != ChelekBook.release.selector && obj != ChelekBook.mint.selector);
        assertTrue(obj != ChelekCopies.strike.selector && obj != ChelekWallet.sweep.selector);
        assertTrue(obj != GaleedSuccessionBook.declare.selector && obj != GaleedSuccessionBook.accede.selector);
    }

    /// The copies book: the chains list and the copies agree after any
    /// sequence of records and strikes by three callers, none of whom can
    /// touch another's records.
    function testFuzz_k4_copies_listsAgree(uint256 seed) public {
        address[3] memory who = [address(co), X, Y];
        uint256[4] memory chains = [uint256(5), 10, 137, 8453];
        // model: present[w][c]
        bool[4][3] memory present;
        for (uint256 i = 0; i < 40; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, i)));
            uint256 w = r % 3;
            uint256 c = (r >> 8) % 4;
            vm.prank(who[w]);
            if ((r >> 16) % 2 == 0) {
                try copies.record(chains[c], address(uint160(0xC0 + c + 16 * w))) {
                    assertFalse(present[w][c]);
                    present[w][c] = true;
                } catch {
                    assertTrue(present[w][c]);
                }
            } else {
                try copies.strike(chains[c]) {
                    assertTrue(present[w][c]);
                    present[w][c] = false;
                } catch {
                    assertFalse(present[w][c]);
                }
            }
            for (uint256 u = 0; u < 3; u++) {
                uint256[] memory list = copies.chainsOf(who[u]);
                uint256 n;
                for (uint256 k = 0; k < 4; k++) {
                    address cp = copies.copyOf(who[u], chains[k]);
                    if (present[u][k]) {
                        n++;
                        assertEq(cp, address(uint160(0xC0 + k + 16 * u)));
                        uint256 seen;
                        for (uint256 j = 0; j < list.length; j++) {
                            if (list[j] == chains[k]) seen++;
                        }
                        assertEq(seen, 1);
                    } else {
                        assertEq(cp, address(0));
                    }
                }
                assertEq(list.length, n);
            }
        }
    }
}
