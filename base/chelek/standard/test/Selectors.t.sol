// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {ChelekClock} from "../src/ChelekClock.sol";
import {IERC20, IChelek, IChelekWallet} from "../src/interfaces.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// Selectors (proposal/1 s4.2, revision s1.1 seventh item): the thirteen
/// structural selectors are the keccak256 of their strings and the source's
/// own; any call carrying one, to any address, makes the proposal
/// structural, and none of the near neighbours does; across the book, the
/// copies book, the calculator, the company, the wallet, the ledger and the
/// family's succession book no two distinct signatures share a selector,
/// read from the compiled artifacts in out/; the book answers no selector
/// an organ speaks and none of an ERC-20.
contract Selectors is BookBase {
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;

    ChelekCopies internal copies;

    function setUp() public {
        setUpBook();
        copies = ChelekCopies(deployThrough(keccak256("chelek/1/copies"), type(ChelekCopies).creationCode));
    }

    function _thirteen() internal pure returns (string[13] memory s) {
        s = [
            "setSchedule(uint256,uint256,uint256[40])",
            "setSuccessor(address)",
            "appoint(address,string[])",
            "setRetention(address,uint16,uint256,uint32)",
            "affirm(uint256)",
            "transferSeats(address,uint256)",
            "approveSeats(address,uint256)",
            "bindWallet(address,address)",
            "allow(address,address,uint256)",
            "declare(address)",
            "accede(address)",
            "record(uint256,address)",
            "strike(uint256)"
        ];
    }

    function _values() internal pure returns (bytes4[13] memory v) {
        v = [
            bytes4(0x9ea9a718),
            0x10e5bff8,
            0x61eb4be8,
            0x4c358e55,
            0x77e54302,
            0xbcefb5a7,
            0x953155dc,
            0xfe67c6d7,
            0xa79fafa4,
            0xa8788022,
            0x2e3eadf8,
            0x83ac0c57,
            0x4674dce3
        ];
    }

    function _structural(uint256 id) internal view returns (bool s) {
        (,, s,,,,,,,,) = co.proposalOf(id);
    }

    function test_theThirteen_areTheirStringsHashes_andTheSourcesOwn() public pure {
        string[13] memory s = _thirteen();
        bytes4[13] memory v = _values();
        for (uint256 i = 0; i < 13; i++) {
            assertEq(bytes4(keccak256(bytes(s[i]))), v[i], s[i]);
        }
        bytes4[13] memory src = [
            Chelek.setSchedule.selector,
            Chelek.setSuccessor.selector,
            Chelek.appoint.selector,
            Chelek.setRetention.selector,
            Chelek.affirm.selector,
            Chelek.transferSeats.selector,
            Chelek.approveSeats.selector,
            Chelek.bindWallet.selector,
            IChelekWallet.allow.selector,
            GaleedSuccessionBook.declare.selector,
            GaleedSuccessionBook.accede.selector,
            ChelekCopies.record.selector,
            ChelekCopies.strike.selector
        ];
        for (uint256 i = 0; i < 13; i++) {
            assertEq(src[i], v[i], s[i]);
        }
        // the two the company and the book read of the succession book, and finalize
        assertEq(bytes4(keccak256("current(address)")), bytes4(0xdc9d067b));
        assertEq(bytes4(keccak256("root(address)")), bytes4(0x6e5ac882));
        assertEq(GaleedSuccessionBook.current.selector, bytes4(0xdc9d067b));
        assertEq(GaleedSuccessionBook.root.selector, bytes4(0x6e5ac882));
        assertEq(Chelek.finalize.selector, bytes4(0x05261aea));
    }

    /// Each of the thirteen, sent to any address, makes the whole proposal structural, and no manager's.
    function test_eachOfTheThirteen_toAnyAddress_makesTheProposalStructural() public {
        string[] memory tags = new string[](0);
        uint256 ap = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.appoint, (address(0x11A), tags))));
        affirmMajority(ap);
        warpPast(co, ap);
        co.executeProposal(ap);
        bytes4[13] memory v = _values();
        address[7] memory targets =
            [address(0xBEEF), address(co), co.wallet(), address(copies), SUCCESSION, address(book), address(tok)];
        for (uint256 i = 0; i < 13; i++) {
            for (uint256 t = 0; t < targets.length; t++) {
                bytes memory data = abi.encodePacked(v[i], bytes32(uint256(1)), bytes32(uint256(2)), bytes32(uint256(3)));
                uint256 id = post(co, A, oneCall(targets[t], data));
                assertTrue(_structural(id), "one of the thirteen reads structural");
                // the selector alone, with no argument, reads the same
                id = post(co, A, oneCall(targets[t], abi.encodePacked(v[i])));
                assertTrue(_structural(id), "the four bytes alone");
                // behind a silent call, still the whole proposal
                Chelek.Call[] memory two = new Chelek.Call[](2);
                two[0] = Chelek.Call(address(tok), 0, abi.encodeCall(IERC20.balanceOf, (A)));
                two[1] = Chelek.Call(targets[t], 0, data);
                id = post(co, A, two);
                assertTrue(_structural(id), "the second call");
                vm.prank(address(0x11A));
                vm.expectRevert(Chelek.ManagerStructural.selector);
                co.propose(0, oneCall(targets[t], data), address(0), 0, noIssue(), 0);
            }
        }
    }

    function _neighbours() internal pure returns (string[14] memory s) {
        s = [
            "bid(address,uint256,uint256,address,uint256,uint256)",
            "current(address)",
            "record(address,uint256)",
            "strike(uint256,address)",
            "finalize(uint256)",
            "transferSeatsFrom(address,address,uint256)",
            "holdSeats(address,uint256)",
            "releaseSeats(address,address,uint256)",
            "root(address)",
            "bidAcross(address,uint256,uint256,address,address[],uint256)",
            "freeze(bytes32,address,uint256,address[],uint256)",
            "sellAcross(uint256,uint256,address,uint256)",
            "note(bytes32,address[],uint256)",
            "consentIssue(uint256)"
        ];
    }

    /// The near neighbours read silent, and a manager posts them.
    function test_theNeighbours_areNotStructural() public {
        string[] memory tags = new string[](0);
        uint256 ap = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.appoint, (address(0x11A), tags))));
        affirmMajority(ap);
        warpPast(co, ap);
        co.executeProposal(ap);
        string[14] memory s = _neighbours();
        bytes4[13] memory v = _values();
        for (uint256 i = 0; i < s.length; i++) {
            bytes4 sel = bytes4(keccak256(bytes(s[i])));
            for (uint256 j = 0; j < 13; j++) {
                assertTrue(sel != v[j], s[i]);
            }
            bytes memory data = abi.encodePacked(sel, bytes32(uint256(1)), bytes32(uint256(2)));
            address[4] memory targets = [address(0xBEEF), address(co), address(copies), address(book)];
            for (uint256 t = 0; t < targets.length; t++) {
                uint256 id = post(co, A, oneCall(targets[t], data));
                assertFalse(_structural(id), s[i]);
                vm.prank(address(0x11A));
                co.propose(0, oneCall(targets[t], data), address(0), 0, noIssue(), 0);
            }
        }
    }

    // ---- the faces, from the compiled artifacts ----

    struct Face {
        string name;
        string[] sigs;
    }

    function _face(string memory path, string memory name) internal view returns (Face memory f) {
        f.name = name;
        f.sigs = vm.parseJsonKeys(vm.readFile(path), ".methodIdentifiers");
    }

    function _faces() internal view returns (Face[7] memory f) {
        f[0] = _face("out/ChelekBook.sol/ChelekBook.json", "book");
        f[1] = _face("out/ChelekCopies.sol/ChelekCopies.json", "copies");
        f[2] = _face("out/ChelekClock.sol/ChelekClock.json", "clock");
        f[3] = _face("out/Chelek.sol/Chelek.json", "company");
        f[4] = _face("out/ChelekWallet.sol/ChelekWallet.json", "wallet");
        f[5] = _face("out/ChelekLedger.sol/ChelekLedger.json", "ledger");
        f[6] = _face("out/Chelek.finality.t.sol/GaleedSuccessionBook.json", "succession book");
    }

    /// No two distinct signatures anywhere among the seven faces share a
    /// selector; a signature two faces both carry is listed, not counted.
    function test_noTwoSignaturesShareASelector_acrossTheSevenFaces() public {
        Face[7] memory f = _faces();
        uint256 total;
        for (uint256 a = 0; a < 7; a++) {
            total += f[a].sigs.length;
            emit log_named_uint(string.concat(f[a].name, ": entries"), f[a].sigs.length);
        }
        assertGt(f[0].sigs.length, 30, "the book's face is read");
        assertEq(f[1].sigs.length, 4, "the copies book's face is read");
        assertEq(f[2].sigs.length, 3, "the calculator's face is read");
        for (uint256 a = 0; a < 7; a++) {
            for (uint256 i = 0; i < f[a].sigs.length; i++) {
                bytes32 hi = keccak256(bytes(f[a].sigs[i]));
                bytes4 si = bytes4(hi);
                for (uint256 b = a; b < 7; b++) {
                    for (uint256 j = (b == a ? i + 1 : 0); j < f[b].sigs.length; j++) {
                        bytes32 hj = keccak256(bytes(f[b].sigs[j]));
                        if (bytes4(hj) != si) continue;
                        if (hi == hj) {
                            emit log_string(string.concat("shared: ", f[a].sigs[i], " (", f[a].name, ", ", f[b].name, ")"));
                        } else {
                            emit log_string(string.concat("CLASH: ", f[a].sigs[i], " / ", f[b].sigs[j]));
                            fail();
                        }
                    }
                }
            }
        }
    }

    /// Of the book, the copies book and the calculator, only `record` and
    /// `strike` of the copies book are among the thirteen; none of the
    /// thirteen is the book's or the calculator's.
    function test_theNewFaces_meetTheThirteenOnlyAtRecordAndStrike() public view {
        Face[7] memory f = _faces();
        bytes4[13] memory v = _values();
        for (uint256 a = 0; a < 3; a++) {
            for (uint256 i = 0; i < f[a].sigs.length; i++) {
                bytes4 s = bytes4(keccak256(bytes(f[a].sigs[i])));
                bool among;
                for (uint256 j = 0; j < 13; j++) {
                    if (s == v[j]) among = true;
                }
                bool expected = a == 1
                    && (keccak256(bytes(f[a].sigs[i])) == keccak256("record(uint256,address)")
                        || keccak256(bytes(f[a].sigs[i])) == keccak256("strike(uint256)"));
                assertEq(among, expected, f[a].sigs[i]);
            }
        }
    }

    // ---- the book answers neither a token's nor an organ's selector ----

    /// What an organ sends: to a token, and to its company (interfaces.sol, ChelekWallet, ChelekLedger).
    function _organSpeech() internal pure returns (string[10] memory s) {
        s = [
            "transfer(address,uint256)",
            "transferFrom(address,address,uint256)",
            "approve(address,uint256)",
            "balanceOf(address)",
            "acceptFunding(address)",
            "holds(address)",
            "book(address)",
            "ledger()",
            "pulling()",
            "paying()"
        ];
    }

    function _erc20Face() internal pure returns (string[9] memory s) {
        s = [
            "transfer(address,uint256)",
            "transferFrom(address,address,uint256)",
            "approve(address,uint256)",
            "balanceOf(address)",
            "allowance(address,address)",
            "totalSupply()",
            "name()",
            "symbol()",
            "decimals()"
        ];
    }

    function test_theBookAnswersNoTokenSelectorAndNothingAnOrganSpeaks() public {
        Face[7] memory f = _faces();
        string[10] memory o = _organSpeech();
        string[9] memory e = _erc20Face();
        string[] memory all = new string[](19);
        for (uint256 i = 0; i < 10; i++) {
            all[i] = o[i];
        }
        for (uint256 i = 0; i < 9; i++) {
            all[10 + i] = e[i];
        }
        for (uint256 k = 0; k < all.length; k++) {
            bytes4 s = bytes4(keccak256(bytes(all[k])));
            // not in the book's compiled face
            for (uint256 i = 0; i < f[0].sigs.length; i++) {
                assertTrue(bytes4(keccak256(bytes(f[0].sigs[i]))) != s, all[k]);
            }
            // and no answer from the instance or the logic, whoever calls
            bytes memory data = abi.encodePacked(s, bytes32(uint256(uint160(X))), bytes32(uint256(uint160(Y))), bytes32(uint256(1)));
            address[3] memory callers = [address(co), co.wallet(), co.ledger()];
            for (uint256 c = 0; c < callers.length; c++) {
                vm.prank(callers[c]);
                (bool ok,) = address(book).call(data);
                assertFalse(ok, all[k]);
                vm.prank(callers[c]);
                (ok,) = address(bookLogic).call(data);
                assertFalse(ok, all[k]);
            }
        }
        // the copies book and the calculator answer none of them either
        for (uint256 k = 0; k < all.length; k++) {
            bytes4 s = bytes4(keccak256(bytes(all[k])));
            for (uint256 a = 1; a < 3; a++) {
                for (uint256 i = 0; i < f[a].sigs.length; i++) {
                    assertTrue(bytes4(keccak256(bytes(f[a].sigs[i]))) != s, all[k]);
                }
            }
        }
    }

    /// The organs' own entries (ChelekWallet, ChelekLedger): the book answers
    /// none of their writes; the one entry the book shares with them is the
    /// view `company()`.
    function test_theBookAnswersNoOrganEntry_butTheViewCompany() public {
        Face[7] memory f = _faces();
        for (uint256 a = 4; a < 6; a++) {
            for (uint256 i = 0; i < f[a].sigs.length; i++) {
                bytes32 h = keccak256(bytes(f[a].sigs[i]));
                bool inBook;
                for (uint256 j = 0; j < f[0].sigs.length; j++) {
                    if (bytes4(keccak256(bytes(f[0].sigs[j]))) == bytes4(h)) inBook = true;
                }
                assertEq(inBook, h == keccak256("company()"), f[a].sigs[i]);
                if (h == keccak256("company()")) continue;
                bytes memory data = abi.encodePacked(bytes4(h), new bytes(32 * 4));
                vm.prank(address(co));
                (bool ok,) = address(book).call(data);
                assertFalse(ok, f[a].sigs[i]);
            }
        }
    }

    /// Every entry of the book's compiled face, called on the logic with zero
    /// arguments: a view answers; every other entry is refused there, `open`
    /// for want of a company, `init` as no logic's call, the rest as no book's.
    function test_everyWriteOnTheLogic_isRefused_readFromTheABI() public {
        Face[7] memory f = _faces();
        uint256 writes;
        for (uint256 i = 0; i < f[0].sigs.length; i++) {
            bytes32 h = keccak256(bytes(f[0].sigs[i]));
            bytes memory data = abi.encodePacked(bytes4(h), new bytes(32 * 12));
            // a write under a static call halts and burns what it is given: give it little
            (bool viewOk,) = address(bookLogic).staticcall{gas: 2_000_000}(data);
            if (viewOk) continue; // a view, or the pure `note`
            writes++;
            vm.prank(X);
            (bool ok, bytes memory ret) = address(bookLogic).call(data);
            assertFalse(ok, f[0].sigs[i]);
            bytes4 e = bytes4(ret);
            if (h == keccak256("open(address)")) assertEq(e, ChelekBook.NotCompany.selector, f[0].sigs[i]);
            else if (h == keccak256("init(address)")) assertEq(e, ChelekBook.NotLogic.selector, f[0].sigs[i]);
            else assertEq(e, ChelekBook.NotBook.selector, f[0].sigs[i]);
        }
        emit log_named_uint("the book's entries refused on its logic", writes);
        assertEq(writes, 15, "every write of the book");
    }

    /// No entry of the book, the copies book or the calculator takes value, views included.
    function test_noEntryTakesValue_readFromTheABI() public {
        Face[7] memory f = _faces();
        address clock = create2Address(DEPLOYER, keccak256("chelek/1/clock"), keccak256(type(ChelekClock).creationCode));
        address[4] memory at = [address(book), address(bookLogic), address(copies), clock];
        uint256[4] memory face = [uint256(0), 0, 1, 2];
        vm.deal(address(this), 1 ether);
        for (uint256 t = 0; t < 4; t++) {
            Face memory g = f[face[t]];
            for (uint256 i = 0; i < g.sigs.length; i++) {
                bytes memory data = abi.encodePacked(bytes4(keccak256(bytes(g.sigs[i]))), new bytes(32 * 48));
                (bool ok,) = at[t].call{value: 1}(data);
                assertFalse(ok, g.sigs[i]);
            }
        }
        assertEq(address(book).balance + address(bookLogic).balance + address(copies).balance + clock.balance, 0);
    }

    /// The calculator takes no value and has no fallback; its three answers are pure.
    function test_theCalculator_noValue_noFallback() public {
        address clock = create2Address(DEPLOYER, keccak256("chelek/1/clock"), keccak256(type(ChelekClock).creationCode));
        assertTrue(clock.code.length != 0);
        vm.deal(address(this), 1 ether);
        (bool ok,) = clock.call{value: 1}("");
        assertFalse(ok);
        (ok,) = clock.call("");
        assertFalse(ok);
        (ok,) = clock.call(hex"deadbeef");
        assertFalse(ok);
        uint256[40] memory m = allWeekMask();
        (ok,) = clock.call{value: 1}(abi.encodeCall(ChelekClock.count, (m)));
        assertFalse(ok);
        assertEq(ChelekClock(clock).count(m), WEEK);
    }
}
