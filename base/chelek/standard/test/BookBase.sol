// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";
import {Vm} from "forge-std/Vm.sol";

/// The proposals an order with no signers stands on, read from storage
/// rather than by a call, so that the read may stand between a prank or an
/// expected revert and the call they are for. Mixed into the book's
/// fixture and into the handlers of its stateful suites.
abstract contract ProposalsRead {
    Vm private constant VM_ = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    /// The slot of a company's `_proposals`: its length is `proposalCount()`.
    uint256 internal constant POSTED_SLOT = 64;

    /// The proposals company `c` has posted.
    function postedAt(address c) internal view returns (uint256) {
        return uint256(VM_.load(c, bytes32(POSTED_SLOT)));
    }

    /// What a buyer that follows the rule writes into an order with no
    /// signers at book `b` (`_company` at slot 1): the proposals its company
    /// has posted now. A subscriber writes one more, its own minting.
    function postedOf(ChelekBook b) internal view returns (uint256) {
        return postedAt(address(uint160(uint256(VM_.load(address(b), bytes32(uint256(1)))))));
    }
}

/// Shared fixture of the book's suites: a company that watches every minute
/// (so that a window is a span of seconds), the book's logic deployed
/// through the public deployer under keccak256("chelek/1/book"), the
/// company's book opened, and a handful of outsiders bound and funded.
abstract contract BookBase is ChelekBase, ProposalsRead {
    uint256 internal constant WINDOW = 3600;
    /// How long a bid the helpers place stands where a suite names no time:
    /// longer than any span a suite warps through.
    uint256 internal constant LIFE = 400 days;

    ChelekBook internal bookLogic;
    ChelekBook internal book;
    Chelek internal co;

    address internal X = address(0x1001);
    address internal Y = address(0x1002);
    address internal Z = address(0x1003);
    address internal W = address(0x1004);
    address internal OUT = address(0x7777); // where a seller is paid

    event Opened(address indexed company, address book);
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

    function allWeekCharter(bytes32 name) internal view returns (CharterValues memory c) {
        c = defaultCharter();
        c.charterHash = name;
        c.window = WINDOW;
        c.offset = 0;
        c.mask = allWeekMask();
    }

    function setUpBook() internal {
        setUpBase();
        bookLogic = ChelekBook(deployThrough(keccak256("chelek/1/book"), type(ChelekBook).creationCode));
        co = foundCompany(allWeekCharter(keccak256("the book's company"))); // A 10, B 6, C 4
        bind(co, A, FA);
        bind(co, B, FB);
        bind(co, C, FC);
        book = ChelekBook(bookLogic.open(address(co)));
        address[4] memory outs = [X, Y, Z, W];
        for (uint256 i = 0; i < outs.length; i++) {
            admit(co, outs[i]);
            give(tok, outs[i], address(book), 1e30);
        }
        vm.label(X, "X");
        vm.label(Y, "Y");
        vm.label(Z, "Z");
        vm.label(W, "W");
    }

    /// Both halves of a binding, the bidder funding itself.
    function admit(Chelek c, address who) internal {
        vm.startPrank(who);
        c.bindWallet(who, address(0));
        c.acceptFunding(who);
        vm.stopPrank();
    }

    function give(MockERC20 t, address who, address spender, uint256 amount) internal {
        t.mint(who, amount);
        vm.prank(who);
        t.approve(spender, type(uint256).max);
    }

    /// A bid with no signers in `tok`, paid by its bidder, standing for LIFE.
    function placeBid(address who, uint256 price, uint256 seats) internal returns (uint256 id) {
        id = placeBidUntil(who, price, seats, vm.getBlockTimestamp() + LIFE);
    }

    /// A bid as a buyer that follows the rule places it: on the proposals
    /// the company has posted now.
    function placeBidUntil(address who, uint256 price, uint256 seats, uint256 until) internal returns (uint256 id) {
        id = placeBidPosted(who, price, seats, until, postedOf(book));
    }

    function placeBidPosted(address who, uint256 price, uint256 seats, uint256 until, uint256 posted)
        internal
        returns (uint256 id)
    {
        vm.prank(who);
        id = book.bid(address(tok), price, seats, who, until, posted);
    }


    /// The last second bid `id` of book `b` stands, read from the book's
    /// storage (`_bids` at slot 3, `until` its sixth word) rather than by a
    /// call, so that it may stand between a prank or an expected revert and
    /// the call they are for.
    function untilOfBid(ChelekBook b, uint256 id) internal view returns (uint256) {
        return uint256(vm.load(address(b), bytes32(uint256(keccak256(abi.encode(id, uint256(3)))) + 5)));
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

    function nobody() internal pure returns (address[] memory r) {
        r = new address[](0);
    }

    function sellInto(address seller, uint256 n, uint256 minPrice, uint256[] memory ids)
        internal
        returns (uint256 sold, uint256 proceeds)
    {
        vm.prank(seller);
        (sold, proceeds) = book.sell(address(tok), n, minPrice, nobody(), ids, OUT);
    }

    // ---- proposals ----

    function postIssue(Chelek.Issue[] memory issue) internal returns (uint256 id) {
        vm.prank(A);
        id = co.propose(0, noCalls(), address(tok), 0, issue, keccak256("issue file"));
    }

    function affirmMajority(uint256 id) internal {
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
    }

    /// What the book owes in `tok` by its own views: every standing bid's
    /// escrow and every lock that still stands.
    function owed() internal view returns (uint256 sum) {
        sum = owedAt(book, address(tok));
    }

    function owedAt(ChelekBook b, address token) internal view returns (uint256 sum) {
        uint256 nb = b.bidCount();
        for (uint256 i = 1; i <= nb; i++) {
            (,, address t, uint256 price, uint256 seats,,) = b.bidOf(i);
            if (t == token) sum += price * seats;
        }
        uint256 nl = b.lockCount();
        for (uint256 i = 1; i <= nl; i++) {
            (, address t, uint256 amount,,,,, bool live,) = b.lockOf(i);
            if (live && t == token) sum += amount;
        }
    }
}
