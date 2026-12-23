// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// ADV, audit round four: the sentences of the book's document rewritten
/// in this round, read against the code.
contract AdvA4Text is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
    }

    // ------------------------------------------------------------------
    // §4: a minting posted ahead of its subscription
    // ------------------------------------------------------------------

    /// The company posts a minting for X ahead of X's subscription, naming
    /// the deal of the next lock; a stranger Y takes that lock first. X then
    /// subscribes as §4 says, at the count it read and one. The minting
    /// posted ahead mints nobody (`BadNote`), but X is minted by the
    /// company's next proposal, and its money is not free from that
    /// proposal: §4's "minted by no proposal, its money free from the
    /// company's next proposal" holds for a subscriber that wrote the count
    /// it read, and not for one that wrote that count and one.
    function test_s4_mintingAhead_lockTaken_subscriberAtReadPlusOne_isMintedByTheNextProposal() public {
        uint256 until = now_() + 12 * WINDOW;
        bytes32 predicted = specDeal(block.chainid, address(book), book.lockCount() + 1);
        uint256 ahead = postMint(X, 2, predicted, noSigners(), until);
        // Y takes the lock number first
        (bytes32 dY,) = subscribeAsP(Y, 1, 1, until, co.proposalCount() + 1);
        assertEq(dY, predicted);
        // X at the count it read and one
        (bytes32 dX, uint256 LX) = subscribeAsP(X, P, 2, until, co.proposalCount() + 1);
        affirmAB(co, ahead);
        warpPast(co, ahead);
        co.finalize(ahead);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(ahead, noSigs());
        // the company's next proposal
        vm.warp(_exp(co, ahead) + 1);
        uint256 next = postMint(X, 2, dX, noSigners(), until);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(LX); // not free from the company's next proposal
        affirmAB(co, next);
        warpPast(co, next);
        book.mint(next, noSigs());
        assertEq(co.seatsOf(X), 2, "minted by the company's next proposal");
    }

    /// The same, X writing the count it read: no proposal mints it, and its
    /// money is free from the company's next proposal, as §4 says.
    function test_s4_mintingAhead_lockTaken_subscriberAtTheCountRead_freedByTheNextProposal() public {
        uint256 until = now_() + 12 * WINDOW;
        bytes32 predicted = specDeal(block.chainid, address(book), book.lockCount() + 1);
        postMint(X, 2, predicted, noSigners(), until);
        subscribeAsP(Y, 1, 1, until, co.proposalCount() + 1);
        (, uint256 LX) = subscribeAsP(X, P, 2, until, co.proposalCount());
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(LX);
        post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
        book.unlock(LX);
    }

    // ------------------------------------------------------------------
    // §12: what the gate's read costs against what posting cost
    // ------------------------------------------------------------------

    /// The extra cost of `collect` beside a standing minting that carries
    /// `n` more bytes of calls, against the extra cost of posting those
    /// bytes: about a ninth where the bytes are not zero, and most of it
    /// where they are all zero (posting a zero word stores nothing new).
    /// Either way below one, so a proposal that fit one transaction never
    /// puts a payment past one.
    function test_s12_gateReadAgainstPosting_zeroAndNonzeroData() public {
        uint256 n = 20_000;
        (uint256 p0, uint256 c0) = _measure(0, false);
        (uint256 pz, uint256 cz) = _measure(n, false);
        (uint256 pr, uint256 cr) = _measure(n, true);
        uint256 rz = ((cz - c0) * 1000) / (pz - p0);
        uint256 rr = ((cr - c0) * 1000) / (pr - p0);
        emit log_named_uint("posting, no extra bytes", p0);
        emit log_named_uint("collect beside it", c0);
        emit log_named_uint("posting, 20,000 zero bytes more", pz);
        emit log_named_uint("collect beside it", cz);
        emit log_named_uint("posting, 20,000 nonzero bytes more", pr);
        emit log_named_uint("collect beside it", cr);
        emit log_named_uint("read/post per mille, zero bytes", rz);
        emit log_named_uint("read/post per mille, nonzero bytes", rr);
        assertLt(rr, 150, "about a ninth for nonzero bytes");
        assertGt(rz, 500, "far above a ninth for zero bytes");
        assertLt(rz, 1000, "below one");
    }

    function _measure(uint256 n, bool random) internal returns (uint256 posting, uint256 collecting) {
        uint256 s0 = vm.snapshotState();
        uint256 t0 = now_();
        (bytes32 dealY,) = subscribeAs(Y, P, 1, l1(S2), t0 + 10 * WINDOW);
        (bytes32 dealX, uint256 lockX) = subscribeAs(X, P, 1, l1(S1), t0 + 10 * WINDOW);
        bytes memory big = new bytes(n);
        if (random) {
            for (uint256 i = 0; i < n; i += 32) {
                bytes32 w = keccak256(abi.encode(i)) | bytes32(uint256(0x0101010101010101010101010101010101010101010101010101010101010101));
                assembly ("memory-safe") {
                    mstore(add(add(big, 32), i), w)
                }
            }
        }
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(book), 0, noteData(dealY, l1(S2), t0 + 5 * WINDOW));
        calls[1] = Chelek.Call(address(0xBEEF), 0, big);
        bytes memory post_ = abi.encodeCall(
            Chelek.propose, (0, calls, address(tok), 0, oneIssue(Y, address(book), 1, 0), keccak256("fat"))
        );
        uint256 pid = co.proposalCount();
        _coolAll();
        vm.prank(A);
        uint256 g0 = gasleft();
        (bool ok,) = address(co).call(post_);
        posting = g0 - gasleft() + _calldataGas(post_) + 21000;
        assertTrue(ok);
        affirmAB(co, pid);
        warpPast(co, pid);
        co.finalize(pid);
        bytes memory col = abi.encodeCall(ChelekBook.collect, (lockX, r1(k1, dealX)));
        _coolAll();
        g0 = gasleft();
        (ok,) = address(book).call{gas: 30_000_000}(col);
        collecting = g0 - gasleft() + _calldataGas(col) + 21000;
        assertTrue(ok);
        vm.revertToStateAndDelete(s0);
    }

    function _coolAll() internal {
        vm.cool(address(co));
        vm.cool(co.wallet());
        vm.cool(co.ledger());
        vm.cool(address(tok));
        vm.cool(address(book));
        vm.cool(address(bookLogic));
        vm.cool(address(logic));
        vm.cool(SUCCESSION);
        vm.cool(COPIES);
    }

    function _calldataGas(bytes memory d) internal pure returns (uint256 g) {
        for (uint256 i = 0; i < d.length; i++) {
            g += d[i] == 0 ? 4 : 16;
        }
    }

    function _exp(Chelek c, uint256 pid) internal view returns (uint256 e) {
        (,,,, e,,,,,,) = c.proposalOf(pid);
    }
}
