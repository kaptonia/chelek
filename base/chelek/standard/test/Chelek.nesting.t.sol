// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";

/// Nesting: a company holding a seat at another table, the three rails
/// (money up on silence, voice up by proposal, the veto down direct).
contract ChelekNesting is ChelekBase {
    Chelek internal upper; // holders: A, sub
    Chelek internal sub; // holders: B, subsub
    Chelek internal subsub; // holders: C, D
    address internal D = address(0xD);

    function _found(bytes32 name, address h1, uint256 n1, address h2, uint256 n2) internal returns (Chelek) {
        CharterValues memory c = defaultCharter();
        c.charterHash = name;
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(h1, n1);
        c.holders[1] = Chelek.Holder(h2, n2);
        return foundCompany(c);
    }

    function setUp() public {
        setUpBase();
        vm.chainId(1);
        // bottom up: subsub, then sub holding a seat at... no: upper holds nothing; sub holds at upper, subsub at sub
        subsub = _found(keccak256("subsub"), C, 10, D, 10);
        sub = _found(keccak256("sub"), B, 10, address(subsub), 10);
        upper = _found(keccak256("upper"), A, 10, address(sub), 10);
    }

    /// A binding or an allowance at an upper table is structural: every
    /// holder affirms, a company holder by a structural act of its own
    /// (the voice goes up by proposal), down to the natural holders.
    function _pass(Chelek co, address poster, Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(co, poster, calls);
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural);
        _affirmAll(co, id);
        warpPast(co, id);
        co.executeProposal(id);
    }

    function _affirmAll(Chelek co, uint256 id) internal {
        address[] memory hs = co.holders();
        for (uint256 i = 0; i < hs.length; i++) {
            if (hs[i].code.length == 0) {
                vm.prank(hs[i]);
                co.affirm(id);
            } else {
                Chelek h = Chelek(hs[i]);
                address[] memory hh = h.holders();
                address natural;
                for (uint256 j = 0; j < hh.length; j++) {
                    if (hh[j].code.length == 0) natural = hh[j];
                }
                uint256 inner = post(h, natural, oneCall(address(co), abi.encodeCall(Chelek.affirm, (id))));
                _affirmAll(h, inner);
                h.executeProposal(inner); // unanimous: executes at once
            }
        }
    }

    function test_vetoComesDownDirect() public {
        // an act at upper; C, two tables down, objects in sub's name by one transaction
        uint256 id = post(upper, A, oneCall(address(0x1), hex""));
        address[] memory path = new address[](1);
        path[0] = address(subsub);
        vm.prank(C);
        sub.objectUpstream(address(upper), id, path);
        (, Chelek.State st,,,,,,,,,) = upper.proposalOf(id);
        assertTrue(st == Chelek.State.Objected);
    }

    function test_vetoOneLevel_emptyPath() public {
        uint256 id = post(upper, A, oneCall(address(0x1), hex""));
        address[] memory path;
        vm.prank(B);
        sub.objectUpstream(address(upper), id, path);
        (, Chelek.State st,,,,,,,,,) = upper.proposalOf(id);
        assertTrue(st == Chelek.State.Objected);
    }

    function test_veto_refusesABrokenChain() public {
        uint256 id = post(upper, A, oneCall(address(0x1), hex""));
        address[] memory path = new address[](1);
        path[0] = address(subsub);
        vm.prank(address(0xBAD)); // holds nothing at subsub
        vm.expectRevert(Chelek.NotHolder.selector);
        sub.objectUpstream(address(upper), id, path);
        path[0] = address(0xBAD); // no code: answers no `holds`, so it is no link
        vm.prank(C);
        vm.expectRevert(Chelek.NotHolder.selector);
        sub.objectUpstream(address(upper), id, path);
        // a contract that answers no `holds` is no link either; nothing asks what code it runs
        path[0] = address(tok);
        vm.prank(C);
        vm.expectRevert(Chelek.NotHolder.selector);
        sub.objectUpstream(address(upper), id, path);
        // a contract holding a seat here that answers `holds` for anyone lets that anyone speak: a veto its holder had already
        Liar liar = new Liar();
        vm.prank(B);
        sub.transferSeats(address(liar), 1);
        path[0] = address(liar);
        vm.prank(address(0xBAD));
        sub.objectUpstream(address(upper), id, path);
        (, Chelek.State st0,,,,,,,,,) = upper.proposalOf(id);
        assertTrue(st0 == Chelek.State.Objected);
        id = post(upper, A, oneCall(address(0x1), hex""));
        vm.prank(address(liar));
        sub.transferSeats(B, 1);
        path[0] = address(subsub);
        vm.prank(C);
        vm.expectRevert(); // an upper that is no company answers no `object`; it is called, never trusted
        sub.objectUpstream(address(tok), id, path);
        // a real holder of sub but not in the path's position
        address[] memory p2;
        vm.prank(C); // C holds at subsub, not at sub
        vm.expectRevert(Chelek.NotHolder.selector);
        sub.objectUpstream(address(upper), id, p2);
        (, Chelek.State st,,,,,,,,,) = upper.proposalOf(id);
        assertTrue(st == Chelek.State.Pending);
    }

    function test_voiceGoesUpByProposal() public {
        // a structural act at upper needs sub's affirmation, which sub gives by a structural act of its own
        uint256 up = post(upper, A, oneCall(address(upper), abi.encodeCall(Chelek.setSuccessor, (address(0x5)))));
        vm.prank(A);
        upper.affirm(up);
        // sub's act: affirm at upper, structural at sub
        uint256 id = post(sub, B, oneCall(address(upper), abi.encodeCall(Chelek.affirm, (up))));
        (,, bool structural,,,,,,,,) = sub.proposalOf(id);
        assertTrue(structural);
        vm.prank(B);
        sub.affirm(id);
        // subsub must affirm at sub too: 10 of 20 is no majority
        warpPast(sub, id);
        vm.expectRevert(Chelek.NoMajority.selector);
        sub.executeProposal(id);
        uint256 id2 = post(subsub, C, oneCall(address(sub), abi.encodeCall(Chelek.affirm, (id))));
        vm.prank(C);
        subsub.affirm(id2);
        vm.prank(D);
        subsub.affirm(id2);
        subsub.executeProposal(id2); // unanimous at subsub
        sub.executeProposal(id); // now 20 of 20 at sub
        (,,,,,,,,,, uint256 aff) = upper.proposalOf(up);
        assertEq(aff, 20);
        upper.executeProposal(up); // unanimous at upper, before the deadline
        assertEq(upper.successor(), address(0x5));
    }

    function test_moneyGoesUpOnSilence() public {
        // sub binds its wallet at upper, gives the allowance and speaks its wallet's word, in one structural act
        ChelekWallet sw = ChelekWallet(sub.wallet());
        Chelek.Call[] memory calls = new Chelek.Call[](3);
        calls[0] = Chelek.Call(address(upper), 0, abi.encodeCall(Chelek.bindWallet, (address(sw), address(0))));
        calls[1] = Chelek.Call(address(sw), 0, abi.encodeCall(ChelekWallet.allow, (address(tok), upper.wallet(), 1000)));
        calls[2] = Chelek.Call(address(sw), 0, abi.encodeCall(ChelekWallet.fund, (address(upper))));
        _pass(sub, B, calls);
        (address f,, bool accepted) = upper.bindingOf(address(sub));
        assertEq(f, address(sw));
        assertTrue(accepted); // the wallet's own word, read from no code
        // sub's wallet holds the share; A's wallet too
        tok.mint(address(sw), 1000);
        fund(FA, 1000, address(upper));
        bind(upper, A, FA);
        // a contribution at upper passes on silence all the way up: no transaction at sub
        vm.prank(A);
        uint256 id = upper.propose(0, noCalls(), address(tok), 100, noIssue(), 0);
        warpPast(upper, id);
        upper.executeProposal(id);
        assertEq(tok.balanceOf(upper.wallet()), 2000);
        assertEq(tok.balanceOf(address(sw)), 0);
    }

    function test_dividendComesHomeToTheWalletOrTheAddress() public {
        // upper earns; sub's payout is its wallet where it bound so
        ChelekWallet sw = ChelekWallet(sub.wallet());
        _pass(sub, B, oneCall(address(upper), abi.encodeCall(Chelek.bindWallet, (address(sw), address(0)))));
        tok.mint(upper.ledger(), 2000);
        vm.prank(A);
        upper.book(address(tok));
        upper.withdrawFor(address(sub), address(tok));
        assertEq(tok.balanceOf(address(sw)), 1000);
        // any holder of sub sweeps it home as revenue
        vm.prank(B);
        sw.sweep(address(tok));
        assertEq(sub.attributed(B, address(tok)), 500);
        assertEq(sub.attributed(address(subsub), address(tok)), 500);
    }
}

contract ChelekNesting2 is ChelekNesting {
    /// An upper majority cannot charge a lower company's wallet for a stranger's seats: the payer's word is the wallet's own act, which a company wallet never gives.
    function test_upperIssueCannotChargeOurWallet() public {
        ChelekWallet sw = ChelekWallet(sub.wallet());
        tok.mint(address(sw), 1000);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(upper), 0, abi.encodeCall(Chelek.bindWallet, (address(sw), address(0))));
        calls[1] = Chelek.Call(address(sw), 0, abi.encodeCall(ChelekWallet.allow, (address(tok), upper.wallet(), 1000)));
        _pass(sub, B, calls);
        assertEq(upper.fundsFor(address(sw)), address(0)); // no word yet: the wallet's `fund` gives it, never the code
        // A, the majority at upper, issues a stranger 5 seats to be paid by sub's wallet
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(address(0xE), address(sw), 5, 600);
        vm.prank(A);
        uint256 id = upper.propose(0, noCalls(), address(tok), 0, issue, 0);
        _affirmAll(upper, id); // even unanimous, the payer's own word is missing and no payer can fire it
        warpPast(upper, id);
        vm.expectRevert(Chelek.NotPayer.selector);
        upper.executeProposal(id);
        assertEq(tok.balanceOf(address(sw)), 1000);
        // a zero-amount issue naming sub's wallet as its payer is gated too: the wallet alone
        // could fire it, and a wallet fires nothing; no stranger and no seat fires it for it
        issue[0] = Chelek.Issue(address(0xE), address(sw), 5, 0);
        vm.prank(A);
        id = upper.propose(0, noCalls(), address(tok), 0, issue, 0);
        _affirmAll(upper, id);
        warpPast(upper, id);
        vm.expectRevert(Chelek.NotPayer.selector);
        upper.executeProposal(id);
        vm.prank(A);
        vm.expectRevert(Chelek.NotPayer.selector);
        upper.executeProposal(id);
        assertEq(tok.balanceOf(address(sw)), 1000);
        // and a gift (its payer writes its holder) binds nobody: sub's wallet stays sub's alone
        issue[0] = Chelek.Issue(address(0xE), address(0xE), 5, 0);
        vm.prank(A);
        id = upper.propose(0, noCalls(), address(tok), 0, issue, 0);
        _affirmAll(upper, id);
        warpPast(upper, id);
        upper.executeProposal(id);
        assertEq(upper.seatsOf(address(0xE)), 5);
        assertEq(tok.balanceOf(address(sw)), 1000);
        (address f,, bool acc) = upper.bindingOf(address(0xE));
        assertEq(f, address(0));
        assertFalse(acc);
        assertEq(upper.fundsFor(address(sw)), address(0));
    }

    /// A company funds an upper table by its wallet's word, in the same structural act as the binding and the allowance; no code is read on either side, so the tables may run different generations.
    function test_companyFundsUpper_byItsWalletsWord() public {
        ChelekWallet sw = ChelekWallet(sub.wallet());
        tok.mint(address(sw), 1000);
        fund(FA, 1000, address(upper));
        bind(upper, A, FA);
        // the binding and the allowance without the word: the contribution dies at sub's seat
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(upper), 0, abi.encodeCall(Chelek.bindWallet, (address(sw), address(0))));
        calls[1] = Chelek.Call(address(sw), 0, abi.encodeCall(ChelekWallet.allow, (address(tok), upper.wallet(), 1000)));
        _pass(sub, B, calls);
        vm.prank(A);
        uint256 id = upper.propose(0, noCalls(), address(tok), 10, noIssue(), 0);
        warpPast(upper, id);
        vm.expectRevert(Chelek.PullFailed.selector);
        upper.executeProposal(id);
        // the word, a plain call of a proposal (it moves nothing; the allowance was the majority's act)
        uint256 w = post(sub, B, oneCall(address(sw), abi.encodeCall(ChelekWallet.fund, (address(upper)))));
        (,, bool structural,,,,,,,,) = sub.proposalOf(w);
        assertFalse(structural);
        warpPast(sub, w);
        sub.executeProposal(w);
        assertEq(upper.fundsFor(address(sw)), address(sub));
        (,, bool acc) = upper.bindingOf(address(sub));
        assertTrue(acc);
        upper.executeProposal(id);
        assertEq(tok.balanceOf(address(sw)), 900);
        assertEq(tok.balanceOf(upper.wallet()), 200);
        // the word is the company's alone
        vm.prank(B);
        vm.expectRevert(ChelekWallet.NotCompany.selector);
        sw.fund(address(upper));
    }

    /// An allowance is the majority's to give to any address, a wallet of any generation among them: a spend given away, which a silent act can do already.
    function test_allowToAnyAddress_byMajority() public {
        Mimic mimic = new Mimic(address(logic), address(walletLogic), address(sub));
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] =
            Chelek.Call(sub.wallet(), 0, abi.encodeCall(ChelekWallet.allow, (address(tok), mimic.fakeWallet(), 1)));
        _pass(sub, B, calls);
        assertEq(tok.allowance(sub.wallet(), mimic.fakeWallet()), 1);
    }
}

/// A seat holder that answers `holds` for anyone.
contract Liar {
    function holds(address) external pure returns (bool) {
        return true;
    }
}

/// A contract carrying the standard's proxy runtime, its storage written by its own constructor, and a wallet proxy it created.
contract Mimic {
    address public fakeWallet;

    constructor(address logic_, address walletLogic, address victim) {
        // a wallet proxy created from this address under the zero salt, bound to this contract
        bytes memory init = abi.encodePacked(
            hex"3d602d80600a3d3981f3363d3d373d3d3d363d73", walletLogic, hex"5af43d82803e903d91602b57fd5bf3"
        );
        address w;
        assembly {
            w := create2(0, add(init, 0x20), mload(init), 0)
        }
        ChelekWallet(w).init();
        fakeWallet = w;
        victim;
        logic_;
    }
}
