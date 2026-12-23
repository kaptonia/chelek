// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";

/// The contract against the two criteria: every walk, bound, founding salt
/// and proposal digest the seed-1 corpora carry (test/vectors/*.json, made
/// by test/vectors/make.py from the criteria's own answers) is asserted
/// against what the contract computes.
contract ChelekVectors is ChelekBase {
    uint256[40][] internal masks;
    uint256 internal nonce;

    function setUp() public {
        setUpBase();
        vm.chainId(1);
        string memory mj = vm.readFile("test/vectors/masks.json");
        uint256 n = vm.parseJsonUint(mj, ".n");
        for (uint256 i = 0; i < n; i++) {
            bytes32[] memory w = vm.parseJsonBytes32Array(mj, string(abi.encodePacked(".masks[", vm.toString(i), "]")));
            require(w.length == 40, "forty");
            uint256[40] memory m;
            for (uint256 k = 0; k < 40; k++) {
                m[k] = uint256(w[k]);
            }
            masks.push(m);
        }
    }

    function _u(string memory json, string memory path) internal pure returns (uint256) {
        return vm.parseUint(vm.parseJsonString(json, path));
    }

    function _p(string memory root, uint256 i, string memory tail) internal pure returns (string memory) {
        return string(abi.encodePacked(root, "[", vm.toString(i), "]", tail));
    }

    /// A company under the vector's schedule: founded with one holder, a fresh charter hash each time.
    function _company(uint256 offset, uint256 maskIndex, uint256 window) internal returns (Chelek) {
        CharterValues memory c;
        c.charterHash = keccak256(abi.encode("vector", nonce++));
        c.seats = 1;
        c.window = window;
        c.offset = offset;
        c.mask = masks[maskIndex];
        c.holders = new Chelek.Holder[](1);
        c.holders[0] = Chelek.Holder(A, 1);
        return foundCompany(c);
    }

    function test_walks() public {
        string memory j = vm.readFile("test/vectors/walks.json");
        uint256 n = vm.parseJsonUint(j, ".n");
        assertGt(n, 20);
        for (uint256 i = 0; i < n; i++) {
            Chelek co = _company(
                vm.parseJsonUint(j, _p(".walks", i, ".offset")),
                vm.parseJsonUint(j, _p(".walks", i, ".maskIndex")),
                vm.parseJsonUint(j, _p(".walks", i, ".window"))
            );
            (uint256 d, uint256 e) = co.walk(_u(j, _p(".walks", i, ".t")), _u(j, _p(".walks", i, ".w")));
            assertEq(d, _u(j, _p(".walks", i, ".deadline")), "deadline");
            assertEq(e, _u(j, _p(".walks", i, ".expiry")), "expiry");
        }
    }

    function test_bounds() public {
        string memory j = vm.readFile("test/vectors/bounds.json");
        uint256 n = vm.parseJsonUint(j, ".n");
        assertGt(n, 10);
        for (uint256 i = 0; i < n; i++) {
            // the contract serves the bound of the window it was founded with
            Chelek co = _company(
                vm.parseJsonUint(j, _p(".bounds", i, ".offset")),
                vm.parseJsonUint(j, _p(".bounds", i, ".maskIndex")),
                _u(j, _p(".bounds", i, ".w"))
            );
            assertEq(co.calendarBound(), _u(j, _p(".bounds", i, ".bound")), "bound");
        }
    }

    function test_foundingSalts() public {
        string memory j = vm.readFile("test/vectors/checks.json");
        uint256 n = vm.parseJsonUint(j, ".n");
        assertGt(n, 10);
        for (uint256 i = 0; i < n; i++) {
            CharterValues memory c;
            c.charterHash = vm.parseJsonBytes32(j, _p(".checks", i, ".charterHash"));
            c.seats = vm.parseJsonUint(j, _p(".checks", i, ".seats"));
            c.window = vm.parseJsonUint(j, _p(".checks", i, ".window"));
            c.offset = vm.parseJsonUint(j, _p(".checks", i, ".offset"));
            c.mask = masks[vm.parseJsonUint(j, _p(".checks", i, ".maskIndex"))];
            uint256 hn = vm.parseJsonUint(j, _p(".checks", i, ".n_holders"));
            c.holders = new Chelek.Holder[](hn);
            for (uint256 k = 0; k < hn; k++) {
                string memory h = _p(_p(".checks", i, ".holders"), k, "");
                c.holders[k] = Chelek.Holder(
                    vm.parseJsonAddress(j, string(abi.encodePacked(h, ".holder"))),
                    vm.parseJsonUint(j, string(abi.encodePacked(h, ".seats")))
                );
            }
            vm.chainId(vm.parseJsonUint(j, _p(".checks", i, ".chain")));
            assertEq(foundingSalt(c), vm.parseJsonBytes32(j, _p(".checks", i, ".salt")), "salt");
            // the company founds at the address the salt determines, and serves the bound and the count
            Chelek co = foundCompany(c);
            assertEq(address(co), companyAddress(c));
            // the three addresses and the three code hashes are the criterion's `address` answer (charter/1 s6.2)
            assertEq(address(co), vm.parseJsonAddress(j, _p(".checks", i, ".company")), "company");
            assertEq(co.wallet(), vm.parseJsonAddress(j, _p(".checks", i, ".wallet")), "wallet");
            assertEq(co.ledger(), vm.parseJsonAddress(j, _p(".checks", i, ".ledger")), "ledger");
            assertEq(address(co).codehash, vm.parseJsonBytes32(j, _p(".checks", i, ".proxyCodeHash")), "proxyCodeHash");
            assertEq(co.wallet().codehash, vm.parseJsonBytes32(j, _p(".checks", i, ".walletCodeHash")), "walletCodeHash");
            assertEq(co.ledger().codehash, vm.parseJsonBytes32(j, _p(".checks", i, ".ledgerCodeHash")), "ledgerCodeHash");
            assertEq(co.calendarBound(), _u(j, _p(".checks", i, ".bound")), "bound");
            (,, uint256 watched) = co.schedule();
            assertEq(watched, vm.parseJsonUint(j, _p(".checks", i, ".watched")), "watched");
            assertEq(co.seatCount(), c.seats);
            vm.chainId(1);
        }
    }

    function test_proposalDigests() public {
        string memory j = vm.readFile("test/vectors/proposals.json");
        // a company whose shortest window is one second admits every vector's window
        CharterValues memory cv = defaultCharter();
        cv.window = 1;
        Chelek co = foundCompany(cv);
        uint256 n = vm.parseJsonUint(j, ".n");
        assertGt(n, 20);
        for (uint256 i = 0; i < n; i++) {
            vm.chainId(vm.parseJsonUint(j, _p(".proposals", i, ".chain")));
            uint256 cn = vm.parseJsonUint(j, _p(".proposals", i, ".n_calls"));
            Chelek.Call[] memory calls = new Chelek.Call[](cn);
            for (uint256 k = 0; k < cn; k++) {
                string memory q = _p(_p(".proposals", i, ".calls"), k, "");
                calls[k] = Chelek.Call(
                    vm.parseJsonAddress(j, string(abi.encodePacked(q, ".to"))),
                    _u(j, string(abi.encodePacked(q, ".value"))),
                    vm.parseJsonBytes(j, string(abi.encodePacked(q, ".data")))
                );
            }
            uint256 inn = vm.parseJsonUint(j, _p(".proposals", i, ".n_issue"));
            Chelek.Issue[] memory issue = new Chelek.Issue[](inn);
            for (uint256 k = 0; k < inn; k++) {
                string memory q = _p(_p(".proposals", i, ".issue"), k, "");
                issue[k] = Chelek.Issue(
                    vm.parseJsonAddress(j, string(abi.encodePacked(q, ".holder"))),
                    vm.parseJsonAddress(j, string(abi.encodePacked(q, ".payer"))),
                    vm.parseJsonUint(j, string(abi.encodePacked(q, ".seats"))),
                    _u(j, string(abi.encodePacked(q, ".amount")))
                );
            }
            vm.prank(A);
            uint256 id = co.propose(
                vm.parseJsonUint(j, _p(".proposals", i, ".window")),
                calls,
                vm.parseJsonAddress(j, _p(".proposals", i, ".token")),
                _u(j, _p(".proposals", i, ".share")),
                issue,
                keccak256("f")
            );
            (,, bool s,,,, bytes32 digest,,,,) = co.proposalOf(id);
            assertEq(digest, vm.parseJsonBytes32(j, _p(".proposals", i, ".digest")), "digest");
            assertEq(s, vm.parseJsonBool(j, _p(".proposals", i, ".structural")), "structural");
        }
        vm.chainId(1);
    }
}
