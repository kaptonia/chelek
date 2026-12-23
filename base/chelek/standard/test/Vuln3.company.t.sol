// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

interface ISendHook {
    function onSend(address token, address to, uint256 v) external;
}

/// An ERC-777-shaped token over ERC-20 calls: an address that registered
/// itself is called back as the sender of every transferFrom out of it,
/// before the balances move (tokensToSend). Only the address itself
/// registers, as ERC-1820 has it.
contract SendHookTok is MockERC20 {
    mapping(address => bool) public hooked;

    function register() external {
        hooked[msg.sender] = true;
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        if (hooked[from]) ISendHook(from).onSend(address(this), to, value);
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - value;
        _move(from, to, value);
        return true;
    }
}

/// A holder of `co` that funds itself and, as the sender of its own
/// contribution, tries every write of the table, the book and the wallet
/// that could change who is pulled or what: each attempt is caught and
/// counted, and the contribution goes on.
contract HookedHolder is ISendHook {
    Chelek public co;
    ChelekBook public book;
    address public tok;
    uint256 public bidId;
    address public bidTok;
    uint256 public pid;
    uint256 public landed;
    uint256 public tried;
    bytes4[] public refusals;

    constructor(Chelek co_, ChelekBook book_) {
        co = co_;
        book = book_;
    }

    function setup(address tok_, address bidTok_, uint256 bidId_, uint256 pid_) external {
        tok = tok_;
        bidTok = bidTok_;
        bidId = bidId_;
        pid = pid_;
        SendHookTok(tok_).register();
        SendHookTok(tok_).approve(co.wallet(), type(uint256).max);
        co.bindWallet(address(this), address(0));
        co.acceptFunding(address(this));
        co.approveSeats(address(book), type(uint256).max);
    }

    function _try(address to, bytes memory data) internal {
        tried++;
        (bool ok, bytes memory ret) = to.call(data);
        if (ok) landed++;
        else refusals.push(ret.length >= 4 ? bytes4(ret) : bytes4(0));
    }

    function onSend(address, address, uint256) external {
        if (msg.sender != tok) return;
        uint256[] memory ids = new uint256[](1);
        ids[0] = bidId;
        address[] memory nobody = new address[](0);
        _try(address(co), abi.encodeCall(Chelek.transferSeats, (address(0xB0B), 1)));
        _try(address(book), abi.encodeCall(ChelekBook.sell, (bidTok, 1, 0, nobody, ids, address(this))));
        _try(address(co), abi.encodeCall(Chelek.bindWallet, (address(0xFB0B), address(0))));
        _try(address(co), abi.encodeCall(Chelek.acceptFunding, (address(0xB0B))));
        _try(address(co), abi.encodeCall(Chelek.approveSeats, (address(0x0909), 1)));
        _try(address(co), abi.encodeCall(Chelek.object, (pid)));
        _try(address(co), abi.encodeCall(Chelek.executeProposal, (pid)));
        _try(address(co), abi.encodeCall(Chelek.withdraw, (tok)));
        _try(address(co), abi.encodeCall(Chelek.book, (tok)));
        _try(co.wallet(), abi.encodeCall(ChelekWallet.sweep, (tok)));
        _try(co.wallet(), abi.encodeCall(ChelekWallet.pull, (tok, address(this), 1)));
    }

    function refusalCount() external view returns (uint256) {
        return refusals.length;
    }
}

/// Answers every call and records the last caller, value and data.
contract Recorder {
    address public lastFrom;
    uint256 public lastValue;
    bytes public lastData;
    uint256 public calls;

    fallback() external payable {
        lastFrom = msg.sender;
        lastValue = msg.value;
        lastData = msg.data;
        calls++;
    }
}

/// A venue logic's face with the same `acceptFunding(address)` a CHELEK
/// table has (ERAVON's logic has this shape): the caller binds itself as a
/// funder of `seller`, nothing more.
contract FunderRegistry {
    mapping(address => mapping(address => bool)) public funds;

    function acceptFunding(address seller) external {
        funds[seller][msg.sender] = true;
    }
}

/// VULN round 3, the company's side: the seat allowance and who it reaches;
/// a contribution's pull with a sender hook that tries to rearrange the
/// table mid-loop; affirmations through seat moves; a manager's silent
/// shapes outside the nine selectors; what one holder's `objectUpstream`
/// makes the company say to an arbitrary address.
contract Vuln3Company is VulnBase {
    address internal constant OP = address(0x0909);

    function setUp() public {
        setUpVuln();
    }

    /// An allowance reaches its grantor's seats and nobody else's: it stands
    /// when the grantor holds none and answers again when seats come back,
    /// it never reaches the seats' new holder, and a grant made before
    /// holding reaches only what the grantor later holds.
    function test_v3c_anAllowanceReachesItsGrantorsSeatsAlone() public {
        vm.prank(A);
        co.approveSeats(OP, 5);
        vm.prank(A);
        co.transferSeats(B, 10);
        assertEq(co.seatAllowance(A, OP), 5);
        vm.prank(OP);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(A, OP, 1);
        vm.prank(OP);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(B, OP, 1);
        assertEq(co.seatAllowance(A, OP), 5, "a refusal spends nothing");

        // S, a stranger, grants OP three seats before it holds any; it buys two through the book
        vm.prank(S);
        co.approveSeats(OP, 3);
        uint256 id = placeBid(S, 1e18, 2);
        vm.prank(B);
        co.approveSeats(address(book), 2);
        sellInto(B, 2, 0, one(id));
        assertEq(co.seatsOf(S), 2);
        uint256 bBefore = co.seatsOf(B);
        vm.prank(OP);
        co.transferSeatsFrom(S, OP, 2);
        assertEq(co.seatsOf(OP), 2);
        assertEq(co.seatAllowance(S, OP), 1);
        assertEq(co.seatsOf(B), bBefore, "the seller's seats answer nobody's grant but its own");
        assertEq(co.seatAllowance(B, address(book)), 0);

        // the book's allowance is no stranger's: OP's direct move and OP's sale both fail on B's seats
        vm.prank(B);
        co.approveSeats(address(book), type(uint256).max);
        vm.prank(OP);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(B, OP, 1);
        uint256 id2 = placeBid(X, 1e18, 1);
        vm.prank(OP);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id2), OP);
        assertEq(co.seatsOf(B), bBefore);
    }

    /// A contribution's pull with a sender hook (ERC-777 tokensToSend): the
    /// holder being pulled tries, from inside its own pull, every write that
    /// could reorder or rebind the table, sell into a standing bid, object,
    /// fire the act again, withdraw, book, sweep, pull; none lands, and
    /// every holder is pulled exactly share x seats, the hooked one too.
    function test_v3c_aContributionsSenderHook_cannotReorderTheTable() public {
        SendHookTok ht = new SendHookTok();
        HookedHolder h = new HookedHolder(co, book);
        vm.prank(A);
        co.transferSeats(address(h), 2); // A 8, B 6, C 4, h 2
        address w = co.wallet();
        address[3] memory funders = [FA, FB, FC];
        for (uint256 i = 0; i < 3; i++) {
            ht.mint(funders[i], 1e21);
            vm.prank(funders[i]);
            ht.approve(w, type(uint256).max);
        }
        ht.mint(address(h), 1e21);
        vm.prank(A);
        uint256 pid = co.propose(0, noCalls(), address(ht), 1e18, noIssue(), keccak256("contribution"));
        // the bid stands on the contribution: a sale into it reaches the company
        uint256 bidX = placeBid(X, 1e18, 5);
        h.setup(address(ht), address(tok), bidX, pid);
        address[] memory before = co.holders();
        warpPast(co, pid);
        co.executeProposal(pid);

        assertEq(h.landed(), 0, "no write landed from inside the pull");
        assertEq(h.tried(), 11);
        for (uint256 i = 0; i < h.refusalCount(); i++) {
            bytes4 r = h.refusals(i);
            assertTrue(r == Chelek.Reentered.selector || r == ChelekWallet.NotCompany.selector, "locked or not the company");
        }
        assertEq(ht.balanceOf(w), 20e18, "share x seats from each of the twenty seats");
        assertEq(ht.balanceOf(FA), 1e21 - 8e18);
        assertEq(ht.balanceOf(FB), 1e21 - 6e18);
        assertEq(ht.balanceOf(FC), 1e21 - 4e18);
        assertEq(ht.balanceOf(address(h)), 1e21 - 2e18);
        address[] memory afterH = co.holders();
        assertEq(afterH.length, before.length);
        for (uint256 i = 0; i < before.length; i++) {
            assertEq(afterH[i], before[i]);
        }
        assertEq(co.seatsOf(address(h)), 2);
        (,, address bt,, uint256 left,,) = book.bidOf(bidX);
        assertEq(bt, address(tok));
        assertEq(left, 5, "the standing bid was not filled from inside the pull");
    }

    /// Affirmations through seat moves, fuzzed over twenty-four random moves
    /// and affirmations among five addresses: the affirmed seats are always
    /// the seats the affirmed addresses hold now, never above the count, and
    /// the structural gate opens exactly at more than half.
    function testFuzz_v3c_anAffirmationCountsTheSeatsOnce(uint256 seed) public {
        address[5] memory who = [A, B, C, X, Y];
        string[] memory tags = new string[](0);
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.appoint, (address(0xBEEF), tags))));
        bool[5] memory aff;
        uint256 expect;
        for (uint256 step = 0; step < 24; step++) {
            uint256 r = uint256(keccak256(abi.encode(seed, step)));
            uint256 i = r % 5;
            uint256 j = (r >> 8) % 5;
            if ((r >> 16) % 3 == 0) {
                if (co.seatsOf(who[i]) != 0 && !aff[i]) {
                    vm.prank(who[i]);
                    co.affirm(id);
                    aff[i] = true;
                }
            } else {
                uint256 have = co.seatsOf(who[i]);
                if (have != 0 && i != j) {
                    uint256 n = 1 + (r >> 24) % have;
                    vm.prank(who[i]);
                    co.transferSeats(who[j], n);
                }
            }
            expect = 0;
            for (uint256 k = 0; k < 5; k++) {
                if (aff[k]) expect += co.seatsOf(who[k]);
            }
            (,,,,,,,,,, uint256 got) = co.proposalOf(id);
            assertEq(got, expect);
            assertLe(got, co.seatCount());
        }
        warpPast(co, id);
        (bool ok,) = address(co).call(abi.encodeCall(Chelek.executeProposal, (id)));
        assertEq(ok, 2 * expect > co.seatCount());
    }

    /// The same seats sold through the book to an affirmer are counted once:
    /// A affirms with ten, sells five to X, X affirms; five and five.
    function test_v3c_seatsSoldToAnAffirmer_countOnce() public {
        string[] memory tags = new string[](0);
        uint256 id = post(co, B, oneCall(address(co), abi.encodeCall(Chelek.appoint, (address(0xBEEF), tags))));
        vm.prank(A);
        co.affirm(id);
        uint256 bidX = placeBid(X, 1e18, 5);
        vm.prank(A);
        co.approveSeats(address(book), 5);
        sellInto(A, 5, 0, one(bidX));
        vm.prank(X);
        co.affirm(id);
        (,,,,,,,,,, uint256 got) = co.proposalOf(id);
        assertEq(got, 10, "A's five and X's five, the ten A affirmed with counted once");
        warpPast(co, id);
        vm.expectRevert(Chelek.NoMajority.selector);
        co.executeProposal(id);
    }

    /// A manager's silent act outside the nine selectors at P, which holds
    /// four seats at `co`: P's own address as the payer of a priced issue
    /// `co`'s majority passed (pay to itself, approve, consent, fire). It
    /// lands, and it is a spend on silence like the plain `pay` to anyone,
    /// which lands too; it reaches no seat and no allowance of anyone else.
    function test_v3c_aManagersSilentEntry_isASpendOnSilence() public {
        vm.prank(A);
        co.transferSeats(address(P), 4);
        appointMgrAtP();
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(address(P), address(P), 2, 2e18);
        vm.prank(A);
        uint256 qid = co.propose(0, noCalls(), address(tok), 0, issue, keccak256("q"));
        affirmMajority(qid);

        Chelek.Call[] memory calls = new Chelek.Call[](4);
        calls[0] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.pay, (address(tok), address(P), 2e18)));
        calls[1] = Chelek.Call(address(tok), 0, abi.encodeCall(MockERC20.approve, (co.wallet(), 2e18)));
        calls[2] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.consentIssue, (qid)));
        calls[3] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.executeProposal, (qid)));
        uint256 pwBefore = tok.balanceOf(address(pw));
        warpPast(co, qid);
        (uint256 mid, bool ok,) = silentAtP(calls);
        assertTrue(ok, "a silent act may spend, and this spend buys what co's majority sold");
        (, Chelek.State st, bool structural,,,,,,,,) = P.proposalOf(mid);
        assertEq(uint8(st), uint8(Chelek.State.Executed));
        assertFalse(structural);
        assertEq(co.seatsOf(address(P)), 6);
        assertEq(tok.balanceOf(address(pw)), pwBefore - 2e18);
        assertEq(tok.balanceOf(address(P)), 0, "the company's own address holds nothing after");
        assertEq(tok.allowance(address(P), co.wallet()), 0);
        // the plain spend, for comparison: the same manager pays itself on silence
        (, bool ok2,) = silentAtP(oneCall(address(pw), abi.encodeCall(ChelekWallet.pay, (address(tok), MGR, 1e18))));
        assertTrue(ok2);
        assertEq(tok.balanceOf(MGR), 1e18);
    }

    /// A manager's silent `fund` at an arbitrary table, here a venue
    /// registry with the same `acceptFunding(address)` (ERAVON's logic's
    /// shape): the wallet binds itself as a funder of its company there and
    /// moves nothing; no balance and no allowance of the wallet changes.
    function test_v3c_aSilentFund_atAnyTable_movesNothing() public {
        appointMgrAtP();
        FunderRegistry reg = new FunderRegistry();
        uint256 bal = tok.balanceOf(address(pw));
        (, bool ok,) = silentAtP(oneCall(address(pw), abi.encodeCall(ChelekWallet.fund, (address(reg)))));
        assertTrue(ok);
        assertTrue(reg.funds(address(P), address(pw)));
        assertEq(tok.balanceOf(address(pw)), bal);
        assertEq(tok.allowance(address(pw), address(reg)), 0);
        // aimed at the token itself: the token has no such entry, the act fails whole
        (, bool ok2,) = silentAtP(oneCall(address(pw), abi.encodeCall(ChelekWallet.fund, (address(tok)))));
        assertFalse(ok2);
    }

    /// What one holder's `objectUpstream` makes the company say to an
    /// arbitrary address: `object(uint256)` (0x860c1e83), with no value,
    /// once; aimed at the company's own wallet, ledger, book or a token the
    /// company holds strays of, the call is refused and nothing moves.
    function test_v3c_oneHoldersObjectUpstream_saysObjectAlone() public {
        Recorder rec = new Recorder();
        address[] memory path = new address[](0);
        vm.prank(C);
        co.objectUpstream(address(rec), 123, path);
        assertEq(rec.calls(), 1);
        assertEq(rec.lastFrom(), address(co));
        assertEq(rec.lastValue(), 0);
        assertEq(rec.lastData(), abi.encodeWithSelector(bytes4(0x860c1e83), uint256(123)));
        assertEq(bytes4(keccak256("object(uint256)")), bytes4(0x860c1e83));

        tok.mint(address(co), 5e18); // a stray at the company
        address[4] memory targets = [co.wallet(), co.ledger(), address(book), address(tok)];
        for (uint256 i = 0; i < 4; i++) {
            vm.prank(C);
            (bool ok,) = address(co).call(abi.encodeCall(Chelek.objectUpstream, (targets[i], 0, path)));
            assertFalse(ok);
        }
        assertEq(tok.balanceOf(address(co)), 5e18);
        // a stranger speaks through nothing
        vm.prank(address(0xDEAD));
        vm.expectRevert(Chelek.NotHolder.selector);
        co.objectUpstream(address(rec), 1, path);
    }
}
