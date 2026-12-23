// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";

/// The client's reading of the copies book (s1.3, s1.4): X on chain a and Y
/// on chain b are copies iff a's book answers copyOf(X, b) == Y and b's
/// answers copyOf(Y, a) == X; X's copies are X and every Y so recorded with
/// it; they are aligned when every two of them are. The four cases (both
/// sides recorded, one side only, a different address recorded, three
/// copies with one pair unrecorded), a strike and a replacement, and the
/// adding of a chain by structural proposals of real companies.
///
/// How two chains are played in one test EVM: the book stands at one
/// address on every chain, each chain with its own storage. Here the book of
/// chain A is the instance at the deployer's address under
/// keccak256("chelek/1/copies"); the books of chains B and C are further
/// instances of the same code at other addresses. Every write to the book
/// of a chain is made under `vm.chainId` of that chain, so that its
/// own-chain refusal reads that chain; the reading takes the book of each
/// chain from `bookOn`, as a client takes the same address on each chain's
/// endpoint.
contract CopiesReading is ChelekBase {
    uint256 internal constant CA = 1;
    uint256 internal constant CB = 10;
    uint256 internal constant CC = 8453;

    mapping(uint256 => ChelekCopies) internal bookOn;

    address internal XA = address(0xA0001); // a company on chain A
    address internal YB = address(0xB0001); // a company on chain B
    address internal ZC = address(0xC0001); // a company on chain C
    address internal YB2 = address(0xB0002); // another company on chain B

    function setUp() public {
        setUpBase();
        vm.chainId(CA);
        bookOn[CA] = ChelekCopies(deployThrough(keccak256("chelek/1/copies"), type(ChelekCopies).creationCode));
        bookOn[CB] = new ChelekCopies();
        bookOn[CC] = new ChelekCopies();
        assertEq(address(bookOn[CB]).code, address(bookOn[CA]).code);
        assertEq(address(bookOn[CC]).code, address(bookOn[CA]).code);
    }

    // ---- the reading, as a client applies it ----

    /// `x` on chain `a` and `y` on chain `b` are copies of one another.
    function _mutual(uint256 a, address x, uint256 b, address y) internal view returns (bool) {
        if (a == b || x == address(0) || y == address(0)) return false;
        if (address(bookOn[a]) == address(0) || address(bookOn[b]) == address(0)) return false;
        return bookOn[a].copyOf(x, b) == y && bookOn[b].copyOf(y, a) == x;
    }

    /// From `x` on `a`: x itself, then every copy x records whose own book records x back.
    function _copiesFrom(uint256 a, address x) internal view returns (uint256[] memory chains, address[] memory cos) {
        uint256[] memory listed = bookOn[a].chainsOf(x);
        chains = new uint256[](listed.length + 1);
        cos = new address[](listed.length + 1);
        chains[0] = a;
        cos[0] = x;
        uint256 n = 1;
        for (uint256 i = 0; i < listed.length; i++) {
            address y = bookOn[a].copyOf(x, listed[i]);
            if (_mutual(a, x, listed[i], y)) {
                chains[n] = listed[i];
                cos[n] = y;
                n++;
            }
        }
        assembly {
            mstore(chains, n)
            mstore(cos, n)
        }
    }

    /// Every two of x's copies are copies of one another.
    function _aligned(uint256 a, address x) internal view returns (bool) {
        (uint256[] memory chains, address[] memory cos) = _copiesFrom(a, x);
        for (uint256 i = 0; i < chains.length; i++) {
            for (uint256 j = i + 1; j < chains.length; j++) {
                if (!_mutual(chains[i], cos[i], chains[j], cos[j])) return false;
            }
        }
        return true;
    }

    function _record(uint256 chain, address who, uint256 other, address copy) internal {
        vm.chainId(chain);
        vm.prank(who);
        bookOn[chain].record(other, copy);
    }

    function _strike(uint256 chain, address who, uint256 other) internal {
        vm.chainId(chain);
        vm.prank(who);
        bookOn[chain].strike(other);
    }

    // ---- the four cases ----

    function test_reading_bothSidesRecorded_areCopies() public {
        _record(CA, XA, CB, YB);
        _record(CB, YB, CA, XA);
        assertTrue(_mutual(CA, XA, CB, YB));
        assertTrue(_mutual(CB, YB, CA, XA), "the reading is symmetric");
        (, address[] memory cos) = _copiesFrom(CA, XA);
        assertEq(cos.length, 2);
        assertEq(cos[1], YB);
        assertTrue(_aligned(CA, XA));
        assertTrue(_aligned(CB, YB));
    }

    function test_reading_oneSideOnly_isNoCopy() public {
        _record(CA, XA, CB, YB);
        assertFalse(_mutual(CA, XA, CB, YB));
        assertFalse(_mutual(CB, YB, CA, XA));
        (, address[] memory cos) = _copiesFrom(CA, XA);
        assertEq(cos.length, 1, "a claim and nothing more");
        // and the other way round
        _strike(CA, XA, CB);
        _record(CB, YB, CA, XA);
        assertFalse(_mutual(CA, XA, CB, YB));
        (, cos) = _copiesFrom(CB, YB);
        assertEq(cos.length, 1);
    }

    function test_reading_aDifferentAddressRecorded_isNoCopy() public {
        _record(CA, XA, CB, YB2); // X names another company on B
        _record(CB, YB, CA, XA); // Y names X
        assertFalse(_mutual(CA, XA, CB, YB));
        assertFalse(_mutual(CA, XA, CB, YB2), "YB2 has recorded nothing");
        assertFalse(_mutual(CB, YB, CA, XA));
        (, address[] memory cos) = _copiesFrom(CA, XA);
        assertEq(cos.length, 1);
        (, cos) = _copiesFrom(CB, YB);
        assertEq(cos.length, 1);
        // the same company's address on the wrong chain is no copy either
        _record(CC, ZC, CA, XA);
        _record(CB, YB2, CC, XA);
        assertFalse(_mutual(CB, YB2, CC, XA));
    }

    function test_reading_threeCopiesWithOnePairUnrecorded_areNotAligned() public {
        // X <-> Y and X <-> Z both ways; Y names Z, Z does not name Y
        _record(CA, XA, CB, YB);
        _record(CB, YB, CA, XA);
        _record(CA, XA, CC, ZC);
        _record(CC, ZC, CA, XA);
        _record(CB, YB, CC, ZC);
        assertTrue(_mutual(CA, XA, CB, YB));
        assertTrue(_mutual(CA, XA, CC, ZC));
        assertFalse(_mutual(CB, YB, CC, ZC));
        // from X: three copies, not aligned
        (uint256[] memory chains, address[] memory cos) = _copiesFrom(CA, XA);
        assertEq(cos.length, 3);
        assertFalse(_aligned(CA, XA));
        // from Y: Z is no copy of Y's; what Y sees is X and itself
        (chains, cos) = _copiesFrom(CB, YB);
        assertEq(cos.length, 2);
        assertEq(chains[1], CA);
        // from Z: the same
        (, cos) = _copiesFrom(CC, ZC);
        assertEq(cos.length, 2);
        // Z records Y: now aligned from every one of them
        _record(CC, ZC, CB, YB);
        assertTrue(_aligned(CA, XA));
        assertTrue(_aligned(CB, YB));
        assertTrue(_aligned(CC, ZC));
        (, cos) = _copiesFrom(CB, YB);
        assertEq(cos.length, 3);
    }

    // ---- what moves the reading ----

    function test_reading_aStrikeOnEitherSideEndsIt() public {
        _record(CA, XA, CB, YB);
        _record(CB, YB, CA, XA);
        assertTrue(_mutual(CA, XA, CB, YB));
        _strike(CB, YB, CA);
        assertFalse(_mutual(CA, XA, CB, YB));
        _record(CB, YB, CA, XA);
        assertTrue(_mutual(CA, XA, CB, YB));
        _strike(CA, XA, CB);
        assertFalse(_mutual(CA, XA, CB, YB));
    }

    function test_reading_aReplacementMovesTheCopyOnThatChain() public {
        _record(CA, XA, CB, YB);
        _record(CB, YB, CA, XA);
        // X replaces its copy on B: a strike, then a record
        _strike(CA, XA, CB);
        _record(CA, XA, CB, YB2);
        assertFalse(_mutual(CA, XA, CB, YB), "the old copy's record alone is a claim");
        assertFalse(_mutual(CA, XA, CB, YB2), "until the new copy records back");
        _record(CB, YB2, CA, XA);
        assertTrue(_mutual(CA, XA, CB, YB2));
        (, address[] memory cos) = _copiesFrom(CA, XA);
        assertEq(cos.length, 2);
        assertEq(cos[1], YB2);
    }

    /// Each chain's book refuses its own chain's id, read under that chain's id.
    function test_eachBookRefusesItsOwnChain() public {
        vm.chainId(CB);
        vm.prank(YB);
        vm.expectRevert(ChelekCopies.OwnChain.selector);
        bookOn[CB].record(CB, XA);
        vm.chainId(CA);
        vm.prank(XA);
        vm.expectRevert(ChelekCopies.OwnChain.selector);
        bookOn[CA].record(CA, YB);
        vm.chainId(CC);
        vm.prank(ZC);
        bookOn[CC].record(CA, XA); // A is another chain from C
        assertEq(bookOn[CC].copyOf(ZC, CA), XA);
    }

    // ---- adding a chain with real companies ----

    function _salt(CharterValues memory c, uint256 chain) internal pure returns (bytes32) {
        bytes memory hb;
        for (uint256 i = 0; i < c.holders.length; i++) {
            hb = abi.encodePacked(
                hb, keccak256(abi.encodePacked(TH_HOLDER, uint256(uint160(c.holders[i].holder)), c.holders[i].seats))
            );
        }
        return keccak256(
            abi.encodePacked(
                TH_FOUNDING, chain, c.charterHash, c.seats, c.window, c.offset, keccak256(abi.encodePacked(c.mask)), keccak256(hb)
            )
        );
    }

    /// Founds the charter as it reads on `chain`, under that chain's id.
    function _foundOn(CharterValues memory c, uint256 chain) internal returns (Chelek co) {
        vm.chainId(chain);
        co = Chelek(deployThrough(_salt(c, chain), proxyInitcode(address(logic))));
        co.found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
    }

    /// A structural proposal of one call, affirmed by A and B (16 of 20), fired at its deadline, on `chain`.
    function _pass(Chelek co, uint256 chain, address to, bytes memory data) internal {
        vm.chainId(chain);
        uint256 id = post(co, A, oneCall(to, data));
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural, "a record or a strike reads structural");
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
    }

    function test_addingAChain_byStructuralProposalsOnBothSides() public {
        CharterValues memory c = defaultCharter();
        Chelek onA = _foundOn(c, CA);
        Chelek onB = _foundOn(c, CB); // the same charter and register, written for chain B
        assertTrue(address(onA) != address(onB), "the address differs from chain to chain");
        _pass(onA, CA, address(bookOn[CA]), abi.encodeCall(ChelekCopies.record, (CB, address(onB))));
        assertTrue(!_mutual(CA, address(onA), CB, address(onB)), "one side only");
        _pass(onB, CB, address(bookOn[CB]), abi.encodeCall(ChelekCopies.record, (CA, address(onA))));
        assertTrue(_mutual(CA, address(onA), CB, address(onB)));
        assertTrue(_aligned(CA, address(onA)));
        // leaving chain B: A strikes it; B is still a company on its own chain, a claim no one answers
        _pass(onA, CA, address(bookOn[CA]), abi.encodeCall(ChelekCopies.strike, (CB)));
        assertFalse(_mutual(CA, address(onA), CB, address(onB)));
        assertEq(bookOn[CB].copyOf(address(onB), CA), address(onA));
        assertEq(onB.seatCount(), 20);
    }
}
