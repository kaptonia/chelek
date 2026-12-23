// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// VULN k5: the bytes of a note. `mint` reads the note with Solidity's ABI
/// decoder, which follows the offset word wherever it points and checks
/// each address's upper bytes; the company's call to `note` checks the
/// offset and the length and nothing of the elements. Two notes the
/// canonical encoding does not produce: one whose list sits away from its
/// canonical place, a decoy at that place (mint follows the offset), and
/// one whose signer carries dirty upper bytes (the company's call to `note`
/// passes, `mint` never fires it). Both are posted by a holder and voted by
/// the table; what they bear on is how a client reads «the signers the note
/// says» before it affirms or signs.
contract VulnK5Note is AcrossBase {
    function setUp() public {
        setUpAcross();
    }

    function _post(bytes memory data) internal returns (uint256 pid) {
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(W, address(book), 2, 0);
        vm.prank(A);
        pid = co.propose(0, oneCall(address(book), data), address(tok), 0, issue, keccak256("note file"));
        passAndFinalize(co, pid);
    }

    function test_k5_note_listAwayFromItsCanonicalPlace_mintFollowsTheOffset() public {
        bytes32 deal = keccak256("a subscription's deal");
        uint256 until = now_() + 50_000;
        bytes memory data = abi.encodePacked(
            ChelekBook.note.selector,
            deal,
            uint256(0xa0), // the list's offset: two words further than the canonical 0x60
            until,
            uint256(1),
            uint256(uint160(S3)), // a decoy at the canonical place
            uint256(1),
            uint256(uint160(S1)) // the list mint reads
        );
        // a reader that takes the list from the canonical place reads [S3]
        (bytes32 dd, address[] memory canon, uint256 uu) = abi.decode(_tail(data), (bytes32, address[], uint256));
        assertEq(dd, deal);
        assertEq(uu, until);
        assertEq(canon.length, 1);
        assertEq(canon[0], S1, "the decoder follows the offset");
        uint256 pid = _post(data);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, r1(k3, deal));
        book.mint(pid, r1(k1, deal));
        assertEq(co.seatsOf(W), 2);
    }

    function test_k5_note_dirtySignerBytes_companyCallPasses_mintNeverFires() public {
        bytes32 deal = keccak256("another deal");
        uint256 until = now_() + 50_000;
        bytes memory data = abi.encodePacked(
            ChelekBook.note.selector, deal, uint256(0x60), until, uint256(1), uint256(uint160(S1)) | (uint256(1) << 200)
        );
        // the call the company makes passes
        (bool ok,) = address(book).call(data);
        assertTrue(ok, "note takes it");
        uint256 pid = _post(data);
        vm.expectRevert();
        book.mint(pid, r1(k1, deal));
        // the minting stands, gated to the book, until its expiry; nobody else fires it
        assertEq(co.standing(), pid + 1);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(pid);
        vm.warp(expiryOf(co, pid) + 1);
        assertEq(co.standing(), 0);
    }

    function _tail(bytes memory data) internal pure returns (bytes memory t) {
        t = new bytes(data.length - 4);
        for (uint256 i = 0; i < t.length; i++) {
            t[i] = data[i + 4];
        }
    }
}
