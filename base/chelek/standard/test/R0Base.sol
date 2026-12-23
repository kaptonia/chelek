// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {MockERC20} from "./MockERC20.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// Fixture of the R0 suites: the book's logic through the public deployer,
/// the family's succession book and the copies book at their addresses, a
/// company whose clock watches every minute (a window is 3600 seconds) with
/// its book open, a second company with its own book standing in for a copy
/// on another chain, outsiders bound and funded at both, signer keys made
/// here, receipts signed by the specification's formula, and the proposals
/// the book fires or the company passes.
abstract contract R0Base is ChelekBase {
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;
    address internal constant COPIES = 0x7a6d7d7404ff3b9A0B87A152abd1fA9567DeB000;
    uint256 internal constant ORDER = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
    uint256 internal constant WINDOW = 3600;
    uint256 internal constant OTHER_CHAIN = 10;

    ChelekBook internal bookLogic;
    ChelekBook internal book;
    ChelekBook internal book2;
    Chelek internal co;
    Chelek internal co2;
    ChelekCopies internal copies;
    MockERC20 internal tok2;

    address internal X = address(0x1001);
    address internal Y = address(0x1002);
    address internal Z = address(0x1003);
    address internal W = address(0x1004);
    address internal OUT = address(0x7777); // where a seller is paid
    address internal T = address(0x7E7E); // a third party, holding nothing and bound nowhere

    address internal S1;
    uint256 internal k1;
    address internal S2;
    uint256 internal k2;
    address internal S3;
    uint256 internal k3;

    event BidPlaced(
        uint256 indexed bidId,
        address indexed bidder,
        address token,
        uint256 price,
        uint256 seats,
        address payer,
        uint256 until
    );
    event Filled(uint256 indexed bidId, address indexed bidder, address indexed seller, uint256 seats, uint256 paid);
    event Withdrawn(uint256 indexed bidId, address indexed bidder, uint256 amount);
    event Restored(uint256 indexed bidId, uint256 indexed lockId, uint256 seats);
    event Subscribed(
        uint256 indexed lockId, bytes32 indexed deal, address indexed subscriber, uint256 price, uint256 seats
    );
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

    struct BidV {
        address bidder;
        address payer;
        address token;
        uint256 price;
        uint256 seats;
        uint256 until;
        uint256 posted;
    }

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

    function setUpR0() internal {
        setUpBase();
        bookLogic = ChelekBook(deployThrough(keccak256("chelek/1/book"), type(ChelekBook).creationCode));
        vm.etch(SUCCESSION, address(new GaleedSuccessionBook()).code);
        vm.etch(COPIES, address(new ChelekCopies()).code);
        copies = ChelekCopies(COPIES);
        tok2 = new MockERC20();
        co = foundCompany(allWeekCharter(keccak256("R0 company"))); // A 10, B 6, C 4
        co2 = foundCompany(allWeekCharter(keccak256("R0 copy on another chain")));
        Chelek[2] memory cs = [co, co2];
        for (uint256 i = 0; i < 2; i++) {
            bind(cs[i], A, FA);
            bind(cs[i], B, FB);
            bind(cs[i], C, FC);
        }
        book = ChelekBook(bookLogic.open(address(co)));
        book2 = ChelekBook(bookLogic.open(address(co2)));
        address[4] memory outs = [X, Y, Z, W];
        for (uint256 i = 0; i < outs.length; i++) {
            admit(co, outs[i]);
            admit(co2, outs[i]);
            give(tok, outs[i], 1e30);
            give(tok2, outs[i], 1e30);
        }
        address[3] memory hs = [A, B, C];
        for (uint256 i = 0; i < hs.length; i++) {
            approveBook(co, book, hs[i], type(uint256).max);
            approveBook(co2, book2, hs[i], type(uint256).max);
        }
        (S1, k1) = makeAddrAndKey("signer one");
        (S2, k2) = makeAddrAndKey("signer two");
        (S3, k3) = makeAddrAndKey("signer three");
        vm.label(X, "X");
        vm.label(Y, "Y");
        vm.label(Z, "Z");
        vm.label(W, "W");
        vm.label(address(book), "book");
        vm.label(address(book2), "book2");
    }

    function allWeekCharter(bytes32 name) internal view returns (CharterValues memory c) {
        c = defaultCharter();
        c.charterHash = name;
        c.window = WINDOW;
        c.offset = 0;
        c.mask = allWeekMask();
    }

    /// Both halves of a binding, the bidder funding itself.
    function admit(Chelek c, address who) internal {
        vm.startPrank(who);
        c.bindWallet(who, address(0));
        c.acceptFunding(who);
        vm.stopPrank();
    }

    /// Mints `amount` to `who` and grants both books an unlimited allowance.
    function give(MockERC20 t, address who, uint256 amount) internal {
        t.mint(who, amount);
        vm.startPrank(who);
        t.approve(address(book), type(uint256).max);
        t.approve(address(book2), type(uint256).max);
        vm.stopPrank();
    }

    function approveBook(Chelek c, ChelekBook b, address holder, uint256 n) internal {
        vm.prank(holder);
        c.approveSeats(address(b), n);
    }

    function now_() internal view returns (uint256) {
        return vm.getBlockTimestamp();
    }

    // ---- the receipt, as the specification writes it ----

    function specDigest(bytes32 deal) internal pure returns (bytes32) {
        bytes32 domain = keccak256(
            abi.encode(keccak256("EIP712Domain(string name,string version)"), keccak256("chelek.book"), keccak256("1"))
        );
        return keccak256(
            abi.encodePacked(bytes2(0x1901), domain, keccak256(abi.encode(keccak256("Receipt(bytes32 deal)"), deal)))
        );
    }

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

    function noSigs() internal pure returns (bytes[] memory s) {
        s = new bytes[](0);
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

    function noSigners() internal pure returns (address[] memory r) {
        r = new address[](0);
    }

    function nobody() internal pure returns (address[] memory r) {
        r = new address[](0);
    }

    function one(uint256 a) internal pure returns (uint256[] memory r) {
        r = new uint256[](1);
        r[0] = a;
    }

    function two(uint256 a, uint256 b) internal pure returns (uint256[] memory r) {
        r = new uint256[](2);
        r[0] = a;
        r[1] = b;
    }

    // ---- views read back as records ----

    function bidV(ChelekBook b, uint256 id) internal view returns (BidV memory v) {
        (v.bidder, v.payer, v.token, v.price, v.seats, v.until, v.posted) = b.bidOf(id);
    }

    function lockV(ChelekBook b, uint256 id) internal view returns (LockV memory k) {
        (k.payer, k.token, k.amount, k.payee, k.deal, k.signers, k.until, k.live, k.paid) = b.lockOf(id);
    }

    function termsV(ChelekBook b, uint256 id) internal view returns (TermsV memory t) {
        (t.seats, t.buyer, t.bidId, t.posted) = b.termsOf(id);
    }

    function freezeV(ChelekBook b, uint256 id) internal view returns (FreezeV memory f) {
        (f.seller, f.to, f.seats, f.deal, f.signers, f.until, f.live) = b.freezeOf(id);
    }

    function held(Chelek c, address holder) internal view returns (uint256 all) {
        (, all) = c.heldSeats(holder, address(book));
    }

    // ---- the entries, by who calls them ----

    /// A bid with no signers as the client places it: `posted` is the
    /// company's proposal count the bidder reads.
    function bidAs(address who, uint256 price, uint256 seats, uint256 until) internal returns (uint256 id) {
        id = bidAsP(who, price, seats, until, co.proposalCount());
    }

    function bidAsP(address who, uint256 price, uint256 seats, uint256 until, uint256 posted)
        internal
        returns (uint256 id)
    {
        vm.prank(who);
        id = book.bid(address(tok), price, seats, who, until, posted);
    }

    function bidAcrossAs(address who, uint256 price, uint256 seats, address[] memory signers, uint256 until)
        internal
        returns (uint256 id)
    {
        vm.prank(who);
        id = book.bidAcross(address(tok), price, seats, who, signers, until);
    }

    function sellAs(address seller, uint256 n, uint256[] memory ids) internal returns (uint256 sold, uint256 proceeds) {
        vm.prank(seller);
        (sold, proceeds) = book.sell(address(tok), n, 0, nobody(), ids, OUT);
    }

    function sellAcrossAs(address seller, uint256 bidId, uint256 n, uint256 until)
        internal
        returns (bytes32 deal, uint256 freezeId, uint256 lockId)
    {
        vm.prank(seller);
        (deal, freezeId, lockId) = book.sellAcross(bidId, n, OUT, until);
    }

    /// A subscription as the client makes it: with signers through
    /// `subscribeAcross`; with none through `subscribe`, `posted` the
    /// company's proposal count the subscriber reads and one, its minting.
    function subscribeAs(address who, uint256 price, uint256 seats, address[] memory signers, uint256 until)
        internal
        returns (bytes32 deal, uint256 lockId)
    {
        (deal, lockId) = subscribeAt(book, who, price, seats, signers, until);
    }

    function subscribeAt(ChelekBook b, address who, uint256 price, uint256 seats, address[] memory signers, uint256 until)
        internal
        returns (bytes32 deal, uint256 lockId)
    {
        if (signers.length == 0) {
            uint256 posted = Chelek(b.company()).proposalCount() + 1;
            vm.prank(who);
            (deal, lockId) = b.subscribe(address(tok), price, seats, who, until, posted);
        } else {
            vm.prank(who);
            (deal, lockId) = b.subscribeAcross(address(tok), price, seats, who, signers, until);
        }
    }

    /// A subscription with no signers naming `posted` as given.
    function subscribeAsP(address who, uint256 price, uint256 seats, uint256 until, uint256 posted)
        internal
        returns (bytes32 deal, uint256 lockId)
    {
        vm.prank(who);
        (deal, lockId) = book.subscribe(address(tok), price, seats, who, until, posted);
    }

    // ---- proposals ----

    function noteData(bytes32 deal, address[] memory signers, uint256 until) internal pure returns (bytes memory) {
        return abi.encodeCall(ChelekBook.note, (deal, signers, until));
    }

    function oneIssue(address holder, address payer, uint256 seats, uint256 amount)
        internal
        pure
        returns (Chelek.Issue[] memory issue)
    {
        issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(holder, payer, seats, amount);
    }

    /// A proposal of `issue` and `calls` with `share`, posted by A.
    function postRaw(Chelek c, Chelek.Call[] memory calls, uint256 share, Chelek.Issue[] memory issue)
        internal
        returns (uint256 pid)
    {
        vm.prank(A);
        pid = c.propose(0, calls, address(tok), share, issue, keccak256("mint"));
    }

    /// The minting as the specification shapes it: one issue paid by the
    /// book at no price, and one call, the book's `note`.
    function postMintAt(
        Chelek c,
        ChelekBook b,
        address holder,
        uint256 seats,
        bytes32 deal,
        address[] memory signers,
        uint256 until
    ) internal returns (uint256 pid) {
        pid = postRaw(c, oneCall(address(b), noteData(deal, signers, until)), 0, oneIssue(holder, address(b), seats, 0));
    }

    function postMint(address holder, uint256 seats, bytes32 deal, address[] memory signers, uint256 until)
        internal
        returns (uint256 pid)
    {
        pid = postMintAt(co, book, holder, seats, deal, signers, until);
    }

    /// A and B (16 of 20 at the founding) affirm, the window runs out, and anyone finalizes.
    function passAndFinalize(Chelek c, uint256 pid) internal {
        affirmAB(c, pid);
        warpPast(c, pid);
        c.finalize(pid);
    }

    function affirmAB(Chelek c, uint256 pid) internal {
        vm.prank(A);
        c.affirm(pid);
        vm.prank(B);
        c.affirm(pid);
    }

    /// One seat given to `who` by a gift every holder affirms: the seat count moves at once.
    function growBy(Chelek c, address who) internal {
        address[] memory hs = c.holders();
        vm.prank(hs[0]);
        uint256 id = c.propose(0, noCalls(), address(tok), 0, oneIssue(who, who, 1, 0), keccak256("gift"));
        for (uint256 i = 0; i < hs.length; i++) {
            vm.prank(hs[i]);
            c.affirm(id);
        }
        c.executeProposal(id);
    }

    /// A structural act of one call, passed by A and B and executed at its deadline.
    function actAt(Chelek c, address to, bytes memory data) internal {
        uint256 id = post(c, A, oneCall(to, data));
        affirmAB(c, id);
        warpPast(c, id);
        c.executeProposal(id);
    }

    /// The company records a copy of itself on another chain.
    function recordOther(Chelek c) internal {
        actAt(c, COPIES, abi.encodeCall(ChelekCopies.record, (OTHER_CHAIN, address(0xC0B1))));
    }

    function strikeOther(Chelek c) internal {
        actAt(c, COPIES, abi.encodeCall(ChelekCopies.strike, (OTHER_CHAIN)));
    }

    /// `from`'s record passes to `to` at the family's book: a declaration,
    /// then the accession; `from` is a former key from here on.
    function handOn(address from, address to) internal {
        vm.prank(from);
        GaleedSuccessionBook(SUCCESSION).declare(to);
        vm.prank(to);
        GaleedSuccessionBook(SUCCESSION).accede(from);
    }

    function bal(address who) internal view returns (uint256) {
        return tok.balanceOf(who);
    }
}
