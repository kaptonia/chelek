// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {MockERC20} from "./MockERC20.sol";
import {Test} from "forge-std/Test.sol";

/// Random bookings, transfers, withdrawals, sweeps and mintings over one
/// company; the accounting identities hold after every step.
contract Handler is Test {
    Chelek public co;
    ChelekWallet public w;
    MockERC20 public tok;
    address[] public actors;

    constructor(Chelek co_, MockERC20 tok_, address[] memory actors_) {
        co = co_;
        w = ChelekWallet(co_.wallet());
        tok = tok_;
        actors = actors_;
    }

    function _actor(uint256 i) internal view returns (address) {
        return actors[i % actors.length];
    }

    function book(uint256 amount) external {
        amount = bound(amount, 0, 1e24);
        tok.mint(co.ledger(), amount);
        vm.prank(actors[0]);
        co.book(address(tok));
    }

    function transfer(uint256 from, uint256 to, uint256 n) external {
        address f = _actor(from);
        address t = _actor(to);
        uint256 have = co.seatsOf(f);
        if (have == 0 || f == t) return;
        n = bound(n, 1, have);
        vm.prank(f);
        co.transferSeats(t, n);
    }

    function withdraw(uint256 who) external {
        co.withdrawFor(_actor(who), address(tok));
    }

    function sweep(uint256 who, uint256 amount) external {
        amount = bound(amount, 0, 1e24);
        tok.mint(address(w), amount);
        address h = _actor(who);
        if (!co.holds(h)) return;
        vm.prank(h);
        w.sweep(address(tok));
    }

    function mint(uint256 who, uint256 seats) external {
        address h = _actor(who);
        address anyHolder;
        for (uint256 i = 0; i < actors.length; i++) {
            if (co.holds(actors[i])) {
                anyHolder = actors[i];
                break;
            }
        }
        seats = bound(seats, 1, 5);
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(h, address(uint160(h) + 1), seats, 0);
        Chelek.Call[] memory calls;
        vm.prank(anyHolder);
        uint256 id = co.propose(0, calls, address(tok), 0, issue, 0);
        // every holder affirms: unanimous, executes at once
        address[] memory hs = co.holders();
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            co.affirm(id);
        }
        co.executeProposal(id);
    }
}

contract ChelekInvariants is ChelekBase {
    Chelek internal co;
    Handler internal h;
    address[] internal actors;

    function setUp() public {
        setUpBase();
        vm.chainId(1);
        co = foundDefault();
        actors.push(A);
        actors.push(B);
        actors.push(C);
        actors.push(address(0xD1));
        actors.push(address(0xD2));
        h = new Handler(co, tok, actors);
        targetContract(address(h));
    }

    function invariant_seatsSumToCount() public view {
        address[] memory hs = co.holders();
        uint256 sum;
        for (uint256 i = 0; i < hs.length; i++) {
            sum += co.seatsOf(hs[i]);
            assertTrue(co.holds(hs[i]));
        }
        assertEq(sum, co.seatCount());
    }

    function invariant_owedIsCoveredAndAttributed() public view {
        uint256 owed = co.owed(address(tok));
        assertLe(owed, tok.balanceOf(co.ledger()));
        uint256 sum;
        for (uint256 i = 0; i < actors.length; i++) {
            sum += co.attributed(actors[i], address(tok));
        }
        // former holders keep what was attributed while they held; actors cover every address that ever held.
        // Each booking adds the whole arrival to owed and floors the per-seat increment once per claim, so
        // the holders' sum is at most owed and short of it by dust that stays in the ledger and is never anyone's.
        assertLe(sum, owed);
        assertLe(owed - sum, 64 * 64);
    }
}
