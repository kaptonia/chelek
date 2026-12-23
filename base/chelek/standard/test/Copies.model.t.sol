// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";

/// The copies book against a plain model: under any order of `record` and
/// `strike` by several callers over a handful of chain ids (this chain's
/// among them), `chainsOf(caller)` is exactly the set of chains the caller
/// has a record for, each once, `copyOf` answers the model, a call goes
/// through exactly where s1.3 admits it, and a refusal is one of the
/// refusals s1.3 names for that call. Played by a seeded fuzz and by an
/// invariant run over a handler.
abstract contract CopiesModelBase is Test {
    uint256 internal constant HERE = 1;
    uint256 internal constant NCHAINS = 6;
    uint256 internal constant NCALLERS = 3;

    function _chain(uint256 i) internal pure returns (uint256) {
        uint256[NCHAINS] memory ids = [HERE, 10, 8453, 0, 11155111, type(uint256).max];
        return ids[i];
    }

    function _caller(uint256 i) internal pure returns (address) {
        return address(uint160(0xC0 + i));
    }

    /// Whether `cs` is exactly the chains among the universe whose model copy is nonzero, each once.
    function _sameSet(uint256[] memory cs, address[NCHAINS] memory model) internal pure returns (bool) {
        uint256 want;
        for (uint256 j = 0; j < NCHAINS; j++) {
            if (model[j] != address(0)) want++;
        }
        if (cs.length != want) return false;
        for (uint256 i = 0; i < cs.length; i++) {
            bool inModel;
            for (uint256 j = 0; j < NCHAINS; j++) {
                if (cs[i] == _chain(j) && model[j] != address(0)) inModel = true;
            }
            if (!inModel) return false;
            for (uint256 k = 0; k < i; k++) {
                if (cs[k] == cs[i]) return false;
            }
        }
        return true;
    }
}

/// The book's calls with the model kept beside them; used by the fuzz and by the invariant run.
contract CopiesHandler is CopiesModelBase {
    ChelekCopies internal immutable copies;
    address[NCHAINS][NCALLERS] internal _model;
    uint256 public calls;
    uint256 public refusals;
    bool public broken;
    string public why;

    constructor(ChelekCopies c) {
        copies = c;
    }

    function modelOf(uint256 w) external view returns (address[NCHAINS] memory) {
        return _model[w];
    }

    function _fail(string memory s) internal {
        if (!broken) {
            broken = true;
            why = s;
        }
    }

    function record(uint256 w, uint256 ci, uint256 copySeed) public {
        w %= NCALLERS;
        ci %= NCHAINS;
        address copy = copySeed % 5 == 0 ? address(0) : address(uint160(uint256(keccak256(abi.encode(copySeed)))));
        uint256 chain = _chain(ci);
        bool own = chain == HERE;
        bool zero = copy == address(0);
        bool already = _model[w][ci] != address(0);
        vm.prank(_caller(w));
        (bool ok, bytes memory ret) = address(copies).call(abi.encodeCall(ChelekCopies.record, (chain, copy)));
        calls++;
        if (own || zero || already) {
            refusals++;
            if (ok) return _fail("a record s1.3 refuses went through");
            bytes4 e = bytes4(ret);
            bool named = (own && e == ChelekCopies.OwnChain.selector) || (zero && e == ChelekCopies.ZeroCopy.selector)
                || (already && e == ChelekCopies.AlreadyRecorded.selector);
            if (!named) _fail("a record refused by a refusal its case does not have");
        } else {
            if (!ok) return _fail("a record s1.3 admits was refused");
            _model[w][ci] = copy;
        }
    }

    function strike(uint256 w, uint256 ci) public {
        w %= NCALLERS;
        ci %= NCHAINS;
        uint256 chain = _chain(ci);
        bool none = _model[w][ci] == address(0);
        vm.prank(_caller(w));
        (bool ok, bytes memory ret) = address(copies).call(abi.encodeCall(ChelekCopies.strike, (chain)));
        calls++;
        if (none) {
            refusals++;
            if (ok) return _fail("a strike of no record went through");
            if (bytes4(ret) != ChelekCopies.NotRecorded.selector) _fail("a strike of no record refused otherwise");
        } else {
            if (!ok) return _fail("a strike of a record was refused");
            _model[w][ci] = address(0);
        }
    }

    /// Whether the book answers the model for every caller and chain.
    function agrees() public view returns (bool) {
        for (uint256 w = 0; w < NCALLERS; w++) {
            address[NCHAINS] memory m = _model[w];
            if (!_sameSet(copies.chainsOf(_caller(w)), m)) return false;
            for (uint256 j = 0; j < NCHAINS; j++) {
                if (copies.copyOf(_caller(w), _chain(j)) != m[j]) return false;
            }
        }
        return true;
    }
}

contract CopiesModel is CopiesModelBase {
    ChelekCopies internal copies;
    CopiesHandler internal handler;

    function setUp() public {
        vm.chainId(HERE);
        copies = new ChelekCopies();
        handler = new CopiesHandler(copies);
        targetContract(address(handler));
        bytes4[] memory sels = new bytes4[](2);
        sels[0] = CopiesHandler.record.selector;
        sels[1] = CopiesHandler.strike.selector;
        targetSelector(FuzzSelector(address(handler), sels));
    }

    /// A seeded play of 96 calls, the model checked after each.
    function testFuzz_chainsOf_isExactlyTheRecordsChains_underAnyOrder(uint256 seed) public {
        for (uint256 step = 0; step < 96; step++) {
            uint256 r = uint256(keccak256(abi.encode(seed, step)));
            // strikes a little less often than records, so that lists grow and shrink
            if (r % 7 < 4) handler.record(r >> 8, r >> 16, r >> 24);
            else handler.strike(r >> 8, r >> 16);
            assertFalse(handler.broken(), handler.why());
            assertTrue(handler.agrees(), "the book answers the model");
        }
    }

    /// A strike from the middle, the front and the back of a list leaves the others, each once.
    function test_chainsOf_strikesAnywhereInTheList() public {
        address c = address(0xC0);
        vm.startPrank(c);
        copies.record(10, address(1));
        copies.record(8453, address(2));
        copies.record(0, address(3));
        copies.record(11155111, address(4));
        copies.strike(8453); // the middle
        copies.strike(10); // the front
        copies.strike(11155111); // the back
        vm.stopPrank();
        uint256[] memory cs = copies.chainsOf(c);
        assertEq(cs.length, 1);
        assertEq(cs[0], 0);
        assertEq(copies.copyOf(c, 0), address(3));
        assertEq(copies.copyOf(c, 10), address(0));
        vm.prank(c);
        copies.record(10, address(5));
        cs = copies.chainsOf(c);
        assertEq(cs.length, 2);
    }

    function invariant_theBookAnswersTheModel() public view {
        assertFalse(handler.broken(), handler.why());
        assertTrue(handler.agrees(), "the book answers the model");
    }
}
