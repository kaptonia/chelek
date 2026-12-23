// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {SuccessionStub, GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// Shared fixture of the suites over the book's entries across chains: the
/// receipt recomputed from the specification's formula and signed by keys
/// made in the test, lists of signers, holds and locks read back as
/// records, the succession book (a stub and the family's own code) put at
/// its address, and the proposal of a minting on a receipt.
abstract contract AcrossBase is BookBase {
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;
    /// The order of secp256k1.
    uint256 internal constant ORDER = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;

    address internal S1;
    uint256 internal k1;
    address internal S2;
    uint256 internal k2;
    address internal S3;
    uint256 internal k3;
    address internal OP = address(0x0909); // another operator
    address internal T = address(0x7E7E); // a third party, holding nothing and bound nowhere

    event Frozen(
        uint256 indexed freezeId, bytes32 indexed deal, address indexed seller, address to, uint256 seats, uint256 until
    );
    event Released(uint256 indexed freezeId, bytes32 indexed deal);
    event Thawed(uint256 indexed freezeId, bytes32 indexed deal);
    event Locked(
        uint256 indexed lockId,
        bytes32 indexed deal,
        address payer,
        address token,
        uint256 amount,
        address payee,
        uint256 until
    );
    event Collected(uint256 indexed lockId, bytes32 indexed deal);
    event Unlocked(uint256 indexed lockId, bytes32 indexed deal);
    event MintFired(uint256 indexed proposalId, bytes32 indexed deal);

    struct LockV {
        address payer;
        address token;
        uint256 amount;
        address payee;
        bytes32 deal;
        address[] signers;
        uint256 until;
        bool live;
        bool paid;
    }

    struct TermsV {
        uint256 seats;
        address buyer;
        uint256 bidId;
        uint256 posted;
    }

    struct FreezeV {
        address seller;
        address to;
        uint256 seats;
        bytes32 deal;
        address[] signers;
        uint256 until;
        bool live;
    }

    function setUpAcross() internal {
        setUpBook();
        (S1, k1) = makeAddrAndKey("signer one");
        (S2, k2) = makeAddrAndKey("signer two");
        (S3, k3) = makeAddrAndKey("signer three");
    }

    function now_() internal view returns (uint256) {
        return vm.getBlockTimestamp();
    }

    // ---- the receipt, as the specification writes it ----

    function specDomain() internal pure returns (bytes32) {
        return keccak256(
            abi.encode(keccak256("EIP712Domain(string name,string version)"), keccak256("chelek.book"), keccak256("1"))
        );
    }

    function specDigest(bytes32 deal) internal pure returns (bytes32) {
        return keccak256(
            abi.encodePacked(
                bytes1(0x19), bytes1(0x01), specDomain(), keccak256(abi.encode(keccak256("Receipt(bytes32 deal)"), deal))
            )
        );
    }

    /// The deal a lock opens, as the specification writes it.
    function specDeal(uint256 chainid, address book_, uint256 lockId) internal pure returns (bytes32) {
        return keccak256(abi.encode(chainid, book_, lockId));
    }

    /// A 65-byte r || s || v signature of the receipt of `deal`, s in the lower half.
    function sig(uint256 pk, bytes32 deal) internal pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, specDigest(deal));
        if (uint256(s) > ORDER / 2) {
            s = bytes32(ORDER - uint256(s));
            v = v == 27 ? 28 : 27;
        }
        return abi.encodePacked(r, s, v);
    }

    function r1(uint256 pk, bytes32 deal) internal pure returns (bytes[] memory s) {
        s = new bytes[](1);
        s[0] = sig(pk, deal);
    }

    function r2(uint256 pa, uint256 pb, bytes32 deal) internal pure returns (bytes[] memory s) {
        s = new bytes[](2);
        s[0] = sig(pa, deal);
        s[1] = sig(pb, deal);
    }

    function receiptOf(uint256[] memory pks, bytes32 deal) internal pure returns (bytes[] memory s) {
        s = new bytes[](pks.length);
        for (uint256 i = 0; i < pks.length; i++) {
            s[i] = sig(pks[i], deal);
        }
    }

    function l1(address a) internal pure returns (address[] memory r) {
        r = new address[](1);
        r[0] = a;
    }

    function l2(address a, address b) internal pure returns (address[] memory r) {
        r = new address[](2);
        r[0] = a;
        r[1] = b;
    }

    function l3(address a, address b, address c) internal pure returns (address[] memory r) {
        r = new address[](3);
        r[0] = a;
        r[1] = b;
        r[2] = c;
    }

    function l4(address a, address b, address c, address d) internal pure returns (address[] memory r) {
        r = new address[](4);
        (r[0], r[1], r[2], r[3]) = (a, b, c, d);
    }

    function noSigners() internal pure returns (address[] memory r) {
        r = new address[](0);
    }

    // ---- the records ----

    function lockV(ChelekBook b, uint256 lockId) internal view returns (LockV memory k) {
        (k.payer, k.token, k.amount, k.payee, k.deal, k.signers, k.until, k.live, k.paid) = b.lockOf(lockId);
    }

    function termsV(ChelekBook b, uint256 lockId) internal view returns (TermsV memory t) {
        (t.seats, t.buyer, t.bidId, t.posted) = b.termsOf(lockId);
    }

    function freezeV(ChelekBook b, uint256 freezeId) internal view returns (FreezeV memory f) {
        (f.seller, f.to, f.seats, f.deal, f.signers, f.until, f.live) = b.freezeOf(freezeId);
    }

    function heldBy(Chelek c, address holder, address operator) internal view returns (uint256 mine, uint256 all) {
        (mine, all) = c.heldSeats(holder, operator);
    }

    // ---- the entries, by who calls them ----

    function approveBook(Chelek c, ChelekBook b, address holder, uint256 n) internal {
        vm.prank(holder);
        c.approveSeats(address(b), n);
    }

    /// A bid with signers in `tok`, paid by its bidder, standing `life` seconds from now.
    function bidAcrossAs(address who, uint256 price, uint256 seats, address[] memory signers, uint256 life)
        internal
        returns (uint256 id)
    {
        vm.prank(who);
        id = book.bidAcross(address(tok), price, seats, who, signers, now_() + life);
    }

    /// A sale into a bid with signers that holds the seats and the price for
    /// as long as the bid stands: the longest term the seller may choose.
    function sellAcrossAs(address seller, uint256 bidId, uint256 n, address to)
        internal
        returns (bytes32 deal, uint256 freezeId, uint256 lockId)
    {
        (deal, freezeId, lockId) = sellAcrossAs(seller, bidId, n, to, untilOfBid(book, bidId));
    }

    function sellAcrossAs(address seller, uint256 bidId, uint256 n, address to, uint256 until)
        internal
        returns (bytes32 deal, uint256 freezeId, uint256 lockId)
    {
        vm.prank(seller);
        (deal, freezeId, lockId) = book.sellAcross(bidId, n, to, until);
    }

    /// A subscription of `amount` in `tok` taken as the price of one seat.
    function subscribeAs(address who, uint256 amount, address[] memory signers, uint256 until)
        internal
        returns (bytes32 deal, uint256 lockId)
    {
        (deal, lockId) = subscribeAs(who, amount, 1, signers, until);
    }

    function subscribeAs(address who, uint256 price, uint256 seats, address[] memory signers, uint256 until)
        internal
        returns (bytes32 deal, uint256 lockId)
    {
        (deal, lockId) = subscribeAsPosted(who, price, seats, signers, until, postedOf(book) + 1);
    }

    /// A subscription with signers through `subscribeAcross`; with none
    /// through `subscribe` on `posted` (a subscriber that follows the rule
    /// writes the proposals posted now and one, its minting).
    function subscribeAsPosted(
        address who,
        uint256 price,
        uint256 seats,
        address[] memory signers,
        uint256 until,
        uint256 posted
    ) internal returns (bytes32 deal, uint256 lockId) {
        vm.prank(who);
        if (signers.length == 0) {
            (deal, lockId) = book.subscribe(address(tok), price, seats, who, until, posted);
        } else {
            (deal, lockId) = book.subscribeAcross(address(tok), price, seats, who, signers, until);
        }
    }

    function freezeAs(address seller, bytes32 deal, address to, uint256 n, address[] memory signers, uint256 until)
        internal
        returns (uint256 freezeId)
    {
        vm.prank(seller);
        freezeId = book.freeze(deal, to, n, signers, until);
    }

    // ---- the succession book at its address ----

    function putStub() internal returns (SuccessionStub s) {
        vm.etch(SUCCESSION, address(new SuccessionStub()).code);
        s = SuccessionStub(SUCCESSION);
    }

    function putFamily() internal returns (GaleedSuccessionBook s) {
        vm.etch(SUCCESSION, address(new GaleedSuccessionBook()).code);
        s = GaleedSuccessionBook(SUCCESSION);
    }

    /// `from`'s record passes to `to` at the family's book: a declaration, then the accession.
    function handOnFamily(address from, address to) internal {
        vm.prank(from);
        GaleedSuccessionBook(SUCCESSION).declare(to);
        vm.prank(to);
        GaleedSuccessionBook(SUCCESSION).accede(from);
    }

    // ---- proposals ----

    function noteData(bytes32 deal, address[] memory signers, uint256 until) internal pure returns (bytes memory) {
        return abi.encodeCall(ChelekBook.note, (deal, signers, until));
    }

    /// The minting across chains as the specification shapes it: `token`
    /// present, no share, every issue paid by the local book at no price,
    /// and one call, the book's `note`.
    function postMintAt(
        Chelek c,
        ChelekBook b,
        address poster,
        address holder,
        uint256 seats,
        bytes32 deal,
        address[] memory signers,
        uint256 until
    ) internal returns (uint256 pid) {
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(holder, address(b), seats, 0);
        vm.prank(poster);
        pid = c.propose(0, oneCall(address(b), noteData(deal, signers, until)), address(tok), 0, issue, keccak256("mint"));
    }

    function postMint(address holder, uint256 seats, bytes32 deal, address[] memory signers, uint256 until)
        internal
        returns (uint256 pid)
    {
        pid = postMintAt(co, book, A, holder, seats, deal, signers, until);
    }

    /// A and B (16 of 20) affirm, the window runs out, and anyone finalizes.
    function passAndFinalize(Chelek c, uint256 pid) internal {
        vm.prank(A);
        c.affirm(pid);
        vm.prank(B);
        c.affirm(pid);
        warpPast(c, pid);
        c.finalize(pid);
    }

    function stateOf(Chelek c, uint256 pid) internal view returns (Chelek.State st) {
        (, st,,,,,,,,,) = c.proposalOf(pid);
    }

    function expiryOf(Chelek c, uint256 pid) internal view returns (uint256 e) {
        (,,,, e,,,,,,) = c.proposalOf(pid);
    }

    function deadlineOf(Chelek c, uint256 pid) internal view returns (uint256 d) {
        (,,, d,,,,,,,) = c.proposalOf(pid);
    }

    /// One seat given to `who` by a gift every holder affirms: the seat count moves at once.
    function growBy(Chelek c, address who) internal {
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(who, who, 1, 0);
        address[] memory hs = c.holders();
        vm.prank(hs[0]);
        uint256 id = c.propose(0, noCalls(), address(tok), 0, issue, keccak256("gift"));
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            c.affirm(id);
        }
        c.executeProposal(id);
    }
}
