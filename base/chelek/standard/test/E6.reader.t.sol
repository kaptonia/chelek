// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {IChelekWallet} from "../src/interfaces.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// A token whose issuer can stop `approve`.
contract StopTok {
    bool public stopped;
    mapping(address => mapping(address => uint256)) public allowance;

    function stop() external {
        stopped = true;
    }

    function approve(address s, uint256 v) external returns (bool) {
        require(!stopped, "stopped");
        allowance[msg.sender][s] = v;
        return true;
    }
}

/// Three ways a client may read the bytes of a note after the selector.
contract NoteReaders {
    /// Solidity's decoder, as `mint` uses it.
    function strict(bytes memory t) external pure returns (bytes32, address[] memory, uint256) {
        return abi.decode(t, (bytes32, address[], uint256));
    }

    /// A lenient decoder: follows the offset, keeps the low 20 bytes of each element, ignores what trails.
    function lenient(bytes calldata t) external pure returns (bytes32 deal, address[] memory s, uint256 until) {
        return _at(t, uint256(bytes32(t[32:64])));
    }

    /// A reader by fixed place: the list taken at 0x60 whatever the offset word says.
    function fixedPlace(bytes calldata t) external pure returns (bytes32 deal, address[] memory s, uint256 until) {
        return _at(t, 0x60);
    }

    function _at(bytes calldata t, uint256 off) internal pure returns (bytes32 deal, address[] memory s, uint256 until) {
        require(t.length >= 96 && off <= t.length && t.length - off >= 32);
        deal = bytes32(t[0:32]);
        until = uint256(bytes32(t[64:96]));
        uint256 n = uint256(bytes32(t[off:off + 32]));
        require(n <= (t.length - off - 32) / 32);
        s = new address[](n);
        for (uint256 i = 0; i < n; i++) {
            uint256 at = off + 32 + 32 * i;
            s[i] = address(uint160(uint256(bytes32(t[at:at + 32]))));
        }
    }
}

/// Reader E, k6: the five sentences the fifth fold wrote, run against the contracts.
contract E6Reader is AcrossBase {
    NoteReaders internal rd;

    function setUp() public {
        setUpAcross();
        rd = new NoteReaders();
    }

    // ------------------------------------------------------------------
    // 1. the book's §8: a client reads a note as the book does
    // ------------------------------------------------------------------

    function _tail(bytes memory data) internal pure returns (bytes memory t) {
        t = new bytes(data.length - 4);
        for (uint256 i = 0; i < t.length; i++) {
            t[i] = data[i + 4];
        }
    }

    /// The rule: decode after the selector; a note only where the bytes are the encoding of what was decoded.
    function _takes(bytes memory data, bool lenientDecoder)
        internal
        view
        returns (bool ok, bytes32 deal, address[] memory s, uint256 until)
    {
        if (data.length < 4 || bytes4(data) != ChelekBook.note.selector) return (false, deal, s, until);
        bytes memory t = _tail(data);
        if (lenientDecoder) {
            try rd.lenient(t) returns (bytes32 d, address[] memory l, uint256 u) {
                (deal, s, until) = (d, l, u);
            } catch {
                return (false, deal, s, until);
            }
        } else {
            try rd.strict(t) returns (bytes32 d, address[] memory l, uint256 u) {
                (deal, s, until) = (d, l, u);
            } catch {
                return (false, deal, s, until);
            }
        }
        ok = keccak256(abi.encode(deal, s, until)) == keccak256(t);
    }

    function _same(address[] memory a, address[] memory b) internal pure returns (bool) {
        return keccak256(abi.encode(a)) == keccak256(abi.encode(b));
    }

    function test_e6_note_theTwoNoncanonicalNotes_areNoNotes_underEitherDecoder() public view {
        bytes32 deal = keccak256("a subscription's deal");
        uint256 until = 1e9;
        bytes memory decoy = abi.encodePacked(
            ChelekBook.note.selector, deal, uint256(0xa0), until, uint256(1), uint256(uint160(S3)), uint256(1), uint256(uint160(S1))
        );
        bytes memory dirty = abi.encodePacked(
            ChelekBook.note.selector, deal, uint256(0x60), until, uint256(1), uint256(uint160(S1)) | (uint256(1) << 200)
        );
        (bool ok,,,) = _takes(decoy, false);
        assertFalse(ok, "decoy, strict");
        (ok,,,) = _takes(decoy, true);
        assertFalse(ok, "decoy, lenient");
        (ok,,,) = _takes(dirty, false);
        assertFalse(ok, "dirty, strict");
        (ok,,,) = _takes(dirty, true);
        assertFalse(ok, "dirty, lenient");
        // the canonical note of either list is a note under both
        (ok,,,) = _takes(noteData(deal, l1(S1), until), false);
        assertTrue(ok);
        (ok,,,) = _takes(noteData(deal, l1(S1), until), true);
        assertTrue(ok);
    }

    /// A canonical note mutated in one place (a byte, the offset word, bytes
    /// appended): wherever the rule takes it, under either decoder, every
    /// reader reads the same three values, the company's call to `note`
    /// passes, and the bytes are the canonical note of those values.
    function testFuzz_e6_note_whateverTheRuleTakes_noReaderReadsOtherwise(
        bytes32 deal,
        uint8 n,
        uint256 until,
        uint256 pos,
        uint8 val,
        bytes calldata extra,
        uint8 mode
    ) public {
        address[] memory s = new address[](n % 4);
        for (uint256 i = 0; i < s.length; i++) {
            s[i] = address(uint160(uint256(keccak256(abi.encode(deal, i)))));
        }
        bytes memory t = abi.encode(deal, s, until);
        mode %= 3;
        if (mode == 0) {
            t[pos % t.length] = bytes1(val);
        } else if (mode == 1) {
            t = bytes.concat(t, extra);
        } else {
            uint256 off = pos % (t.length + 64);
            assembly {
                mstore(add(t, 64), off)
            }
        }
        bytes memory data = bytes.concat(ChelekBook.note.selector, t);
        (bool okS, bytes32 dS, address[] memory sS, uint256 uS) = _takes(data, false);
        (bool okL, bytes32 dL, address[] memory sL, uint256 uL) = _takes(data, true);
        assertEq(okS, okL, "the rule decides alike under both decoders");
        if (!okS) return;
        assertEq(dS, dL);
        assertEq(uS, uL);
        assertTrue(_same(sS, sL));
        (bytes32 dF, address[] memory sF, uint256 uF) = rd.fixedPlace(t);
        assertEq(dF, dS);
        assertEq(uF, uS);
        assertTrue(_same(sF, sS), "the fixed place holds the list");
        assertEq(keccak256(data), keccak256(noteData(dS, sS, uS)));
        (bool called,) = address(book).call(data);
        assertTrue(called, "the company's call to note passes");
    }

    /// The rule reads the call's data and not its value: a note call that
    /// carries a value has data the rule takes, and the minting never fires
    /// (`note` takes no ether); while it stands `collect` waits, and past its
    /// window the same receipt pays the subscription.
    function test_e6_note_aValueOnTheCall_dataPassesTheRule_mintNeverFires_collectPaysPastItsWindow() public {
        (bytes32 dW, uint256 lW) = subscribeAs(W, 500, l1(S2), now_() + 100_000);
        bytes memory data = noteData(dW, l1(S2), now_() + 50_000);
        (bool ok,, address[] memory sig,) = _takes(data, false);
        assertTrue(ok);
        assertEq(sig[0], S2);
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(address(book), 1, data);
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(W, address(book), 2, 0);
        vm.prank(A);
        uint256 pid = co.propose(0, calls, address(tok), 0, issue, keccak256("a note with a value"));
        passAndFinalize(co, pid);
        vm.expectRevert(abi.encodeWithSelector(Chelek.CallFailed.selector, uint256(0), bytes("")));
        book.mint(pid, r1(k2, dW));
        vm.deal(address(co), 1 ether);
        vm.expectRevert(abi.encodeWithSelector(Chelek.CallFailed.selector, uint256(0), bytes("")));
        book.mint(pid, r1(k2, dW));
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lW, r1(k2, dW));
        vm.warp(expiryOf(co, pid) + 1);
        assertEq(co.standing(), 0);
        uint256 w0 = tok.balanceOf(co.wallet());
        book.collect(lW, r1(k2, dW));
        assertEq(tok.balanceOf(co.wallet()) - w0, 500);
        assertEq(co.seatsOf(W), 0);
    }

    // ------------------------------------------------------------------
    // 2. the book's §9: a closed company's book
    // ------------------------------------------------------------------

    function _close() internal {
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0xBEEF)))));
        affirmMajority(id);
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(co.successor(), address(0xBEEF));
    }

    /// A subscription taken after the closing: its signers' receipt pays it to
    /// the wallet and mints nothing; it comes back only where no receipt is shown.
    function test_e6_closed_aSubscriptionPaidOnItsReceipt_mintsNothing() public {
        _close();
        (bytes32 dW, uint256 lW) = subscribeAs(W, 500, l1(S2), now_() + 1000);
        uint256 w0 = tok.balanceOf(co.wallet());
        book.collect(lW, r1(k2, dW));
        assertEq(tok.balanceOf(co.wallet()) - w0, 500);
        assertEq(co.seatsOf(W), 0);
    }

    /// A bid across chains placed after the closing is taken and filled on
    /// the buyer's receipt: the contract fills it as before.
    function test_e6_closed_aBidAcrossPlacedAfter_isFilledOnTheReceipt() public {
        _close();
        approveBook(co, book, A, 3);
        uint256 bidId = bidAcrossAs(X, 4, 3, l1(S1), 1000);
        (bytes32 deal, uint256 fid,) = sellAcrossAs(A, bidId, 3, OUT);
        book.release(fid, r1(k1, deal));
        assertEq(co.seatsOf(X), 3);
        assertEq(tok.balanceOf(OUT), 12);
    }

    // ------------------------------------------------------------------
    // 3. the book's §9: a company as seller acts twice
    // ------------------------------------------------------------------

    function _act(Chelek c) internal returns (uint256 id) {
        id = post(c, A, oneCall(address(c), abi.encodeCall(Chelek.setRetention, (address(tok), 0, 0, 0))));
        vm.prank(A);
        c.affirm(id);
        vm.prank(B);
        c.affirm(id);
        vm.prank(C);
        c.affirm(id);
    }

    /// Unanimity executes at once on a copy where no finalized issue stands,
    /// waits on the copy where one stands, and executes at once there too
    /// once the standing issue's expiry second has passed.
    function test_e6_unanimity_heldPerCopy_byAnIssueInsideItsWindow() public {
        Chelek co2 = foundCompany(allWeekCharter(keccak256("another copy")));
        uint256 pid = postMint(W, 2, keccak256("a deal"), l1(S1), now_() + 100_000);
        passAndFinalize(co, pid);
        assertEq(co.standing(), pid + 1);
        vm.warp(now_() + 1400);
        uint256 a1 = _act(co);
        uint256 a2 = _act(co2);
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(a1);
        co2.executeProposal(a2);
        vm.warp(expiryOf(co, pid) + 1);
        assertEq(co.standing(), 0);
        assertLt(now_(), deadlineOf(co, a1));
        co.executeProposal(a1);
    }

    // ------------------------------------------------------------------
    // 4. the standard's §8: the closing road
    // ------------------------------------------------------------------

    /// An allowance withdrawn in the closing proposal calls the token's
    /// `approve`; a token that refuses it at execution fails the whole
    /// proposal, refusing after the posting as well as before. The road
    /// without it, `declare` and `setSuccessor`, executes.
    function test_e6_closing_aRefusedApproveFailsTheProposalWhole_theRoadWithoutItPasses() public {
        putFamily();
        StopTok st = new StopTok();
        address w = co.wallet();
        uint256 g = post(co, A, oneCall(w, abi.encodeCall(IChelekWallet.allow, (address(st), X, 100))));
        affirmMajority(g);
        warpPast(co, g);
        co.executeProposal(g);
        assertEq(st.allowance(w, X), 100);

        address next = address(0x5CC5);
        Chelek.Call[] memory calls = new Chelek.Call[](3);
        calls[0] = Chelek.Call(w, 0, abi.encodeCall(IChelekWallet.allow, (address(st), X, 0)));
        calls[1] = Chelek.Call(SUCCESSION, 0, abi.encodeCall(GaleedSuccessionBook.declare, (next)));
        calls[2] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setSuccessor, (next)));
        vm.prank(A);
        uint256 p1 = co.propose(0, calls, address(0), 0, noIssue(), keccak256("closing"));
        affirmMajority(p1);
        st.stop(); // after the posting
        warpPast(co, p1);
        vm.expectRevert();
        co.executeProposal(p1);
        assertEq(co.successor(), address(0));

        Chelek.Call[] memory road = new Chelek.Call[](2);
        road[0] = calls[1];
        road[1] = calls[2];
        vm.prank(A);
        uint256 p2 = co.propose(0, road, address(0), 0, noIssue(), keccak256("the road"));
        affirmMajority(p2);
        warpPast(co, p2);
        co.executeProposal(p2);
        assertEq(co.successor(), next);
        assertEq(GaleedSuccessionBook(SUCCESSION).pending(address(co)), next);
        assertEq(st.allowance(w, X), 100, "the allowance left out stands");
    }
}
