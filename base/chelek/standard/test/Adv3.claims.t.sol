// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {MockERC20} from "./MockERC20.sol";

/// A contract that stands as its own company toward a wallet of another
/// wallet logic, placed at the contract's own CREATE2 address under salt 0.
contract Adv3OtherGen {
    function make(address wl) external returns (address w) {
        bytes memory init =
            abi.encodePacked(hex"3d602d80600a3d3981f3363d3d373d3d3d363d73", wl, hex"5af43d82803e903d91602b57fd5bf3");
        assembly {
            w := create2(0, add(init, 0x20), mload(init), 0)
        }
        require(w != address(0), "create2");
        ChelekWallet(w).init();
    }

    function allowAt(address w, address token, address spender, uint256 amount) external {
        ChelekWallet(w).allow(token, spender, amount);
    }

    function admitAt(Chelek co) external {
        co.bindWallet(address(this), address(0));
        co.acceptFunding(address(this));
    }

    function bid(ChelekBook b, address token, uint256 price, uint256 seats, address payer) external returns (uint256) {
        return b.bid(token, price, seats, payer, block.timestamp + 400 days, Chelek(b.company()).proposalCount());
    }
}

/// A book copy whose creation code writes the book's storage (its company and
/// one standing bid of the maker's, already past its last second) and then returns
/// the book proxy's 45 bytes: `bookCodeHash` over storage of its maker's choosing.
contract Adv3BookForge {
    constructor(address logic_, address company_, address maker, address token, uint256 price) {
        bytes32 base = keccak256(abi.encode(uint256(7), uint256(3))); // _bids[7]
        assembly {
            sstore(1, company_) // _company
            sstore(base, maker) // bidder
            sstore(add(base, 1), maker) // payer
            sstore(add(base, 2), token)
            sstore(add(base, 3), price)
            sstore(add(base, 4), 1) // seats
            sstore(add(base, 5), 1) // until: second 1
        }
        bytes memory rt = abi.encodePacked(hex"363d3d373d3d3d363d73", logic_, hex"5af43d82803e903d91602b57fd5bf3");
        assembly {
            return(add(rt, 0x20), mload(rt))
        }
    }
}

/// A contract that forwards any call for anyone.
contract Adv3Forwarder {
    function run(address target, bytes calldata data) external returns (bytes memory ret) {
        bool ok;
        (ok, ret) = target.call(data);
        require(ok, "forwarded call failed");
    }
}

/// ADV, third round, group one: the sentences the second round's fold rewrote,
/// each held against the compiled bytes at its edges.
contract Adv3Claims is BookBase {
    function setUp() public {
        setUpBook();
    }

    // ------------------------------------------------------------------
    // s12 and CODEHASH.md: a company whose wallet runs another wallet logic
    // names that wallet as no payer at a book of this generation
    // ------------------------------------------------------------------

    function test_anotherWalletLogic_namesNoPayer() public {
        address wl2 = deployThrough(keccak256("chelek/2/wallet"), type(ChelekWallet).creationCode);
        assertTrue(wl2 != address(walletLogic));
        Adv3OtherGen g = new Adv3OtherGen();
        address w2 = g.make(wl2);
        assertEq(ChelekWallet(w2).company(), address(g));
        g.admitAt(co);
        tok.mint(w2, 1000);
        g.allowAt(w2, address(tok), address(book), 1000);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        g.bid(book, address(tok), 100, 1, w2);
        // the address the book derives for it under the wallet logic of this generation stands empty
        address derived = create2Address(address(g), bytes32(0), keccak256(proxyInitcode(address(walletLogic))));
        assertEq(derived.code.length, 0);
        vm.expectRevert(ChelekBook.PullFailed.selector);
        g.bid(book, address(tok), 100, 1, derived);
        assertEq(tok.balanceOf(w2), 1000);
    }

    // ------------------------------------------------------------------
    // book s2: "The caller is whoever commands the calling address: a contract
    // that forwards any call for anyone is everyone's caller"
    // ------------------------------------------------------------------

    function test_aForwardersAllowance_isEveryonesToSpend() public {
        Adv3Forwarder f = new Adv3Forwarder();
        // the forwarder is admitted and leaves the book an allowance of its own money
        f.run(address(co), abi.encodeCall(Chelek.bindWallet, (address(f), address(0))));
        f.run(address(co), abi.encodeCall(Chelek.acceptFunding, (address(f))));
        tok.mint(address(f), 5000);
        f.run(address(tok), abi.encodeCall(MockERC20.approve, (address(book), type(uint256).max)));
        // C, one holder among strangers, has it bid 5,000 for one seat and sells its seat into the bid
        vm.prank(C);
        bytes memory ret = f.run(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 5000, 1, address(f), vm.getBlockTimestamp() + LIFE, postedOf(book))));
        uint256 id = abi.decode(ret, (uint256));
        vm.prank(C);
        co.approveSeats(address(book), 1);
        vm.prank(C);
        book.sell(address(tok), 1, 0, nobody(), one(id), C);
        assertEq(tok.balanceOf(C), 5000);
        assertEq(tok.balanceOf(address(f)), 0);
        assertEq(co.seatsOf(address(f)), 1);
    }

    // ------------------------------------------------------------------
    // book s1: two kinds of copy carrying bookCodeHash
    // ------------------------------------------------------------------

    function test_aCopyByThe55Bytes_refusesEveryWrite() public {
        ChelekBook cp = ChelekBook(deployThrough(keccak256("a copy of the book"), proxyInitcode(address(bookLogic))));
        assertEq(address(cp).codehash, address(book).codehash);
        assertEq(cp.company(), address(0));
        address[] memory none = new address[](0);
        uint256[] memory ids = new uint256[](0);
        vm.startPrank(X);
        vm.expectRevert(ChelekBook.NotBook.selector);
        cp.bid(address(tok), 1, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(cp));
        vm.expectRevert(ChelekBook.NotBook.selector);
        cp.sell(address(tok), 1, 0, none, ids, X);
        vm.expectRevert(ChelekBook.NotBook.selector);
        cp.withdraw(1);
        vm.expectRevert(ChelekBook.NotBook.selector);
        cp.bidAcross(address(tok), 1, 1, X, none, vm.getBlockTimestamp() + LIFE);
        vm.expectRevert(ChelekBook.NotBook.selector);
        cp.sellAcross(1, 1, X, vm.getBlockTimestamp() + 1);
        vm.expectRevert(ChelekBook.NotBook.selector);
        cp.subscribe(address(tok), 1, 1, X, vm.getBlockTimestamp() + 1, postedOf(cp) + 1);
        vm.expectRevert(ChelekBook.NotBook.selector);
        cp.freeze(bytes32(0), X, 1, none, vm.getBlockTimestamp() + 1);
        vm.expectRevert(ChelekBook.NotBook.selector);
        cp.release(1, new bytes[](0));
        vm.expectRevert(ChelekBook.NotBook.selector);
        cp.thaw(1);
        vm.expectRevert(ChelekBook.NotBook.selector);
        cp.collect(1, new bytes[](0));
        vm.expectRevert(ChelekBook.NotBook.selector);
        cp.unlock(1);
        vm.expectRevert(ChelekBook.NotBook.selector);
        cp.mint(1, new bytes[](0));
        vm.expectRevert(ChelekBook.NotLogic.selector);
        cp.open(address(co));
        vm.expectRevert(ChelekBook.NotLogic.selector);
        cp.init(address(co));
        vm.stopPrank();
    }

    function test_aCopyThatWroteItsStorage_keepsWhatIsDepositedThere() public {
        address maker = address(0xBAD0);
        Adv3BookForge f = new Adv3BookForge(address(bookLogic), address(co), maker, address(tok), 1000);
        ChelekBook fb = ChelekBook(address(f));
        assertEq(address(f).codehash, address(book).codehash, "the book's code hash");
        assertEq(fb.company(), address(co), "answers for the company");
        assertTrue(book.bookOf(address(co)) != address(f), "not the derived address");
        // a victim whose client took the copy for the company's book deposits there
        address V = address(0x5151);
        admit(co, V);
        give(tok, V, address(f), 1000);
        vm.prank(V);
        fb.bid(address(tok), 1000, 1, V, vm.getBlockTimestamp() + LIFE, postedOf(fb));
        // the maker's own written bid, past its last second, takes the deposit out
        fb.withdraw(7);
        assertEq(tok.balanceOf(maker), 1000);
        assertEq(tok.balanceOf(V), 0);
        assertEq(tok.balanceOf(address(f)), 0);
    }

    // ------------------------------------------------------------------
    // book s3: the passing-over rule, every kind in one sale
    // ------------------------------------------------------------------

    function test_oneSale_passesOverEveryDeadCandidate_andFillsTheRest() public {
        MockERC20 other = new MockERC20();
        give(other, Y, address(book), 1e30);
        give(tok, A, address(book), 1e30);
        vm.prank(A);
        co.approveSeats(address(book), 10);
        uint256 good = placeBid(X, 100, 2);
        vm.prank(Y);
        uint256 otherToken = book.bid(address(other), 200, 2, Y, vm.getBlockTimestamp() + LIFE, postedOf(book));
        uint256 cheap = placeBid(Z, 50, 2);
        uint256 own = placeBid(A, 300, 2);
        uint256 unnamed = placeBid(W, 150, 2);
        uint256 lapsed = placeBidUntil(Y, 250, 2, vm.getBlockTimestamp() + 10);
        address[] memory signers = new address[](1);
        signers[0] = address(0x5161);
        vm.prank(Z);
        uint256 signed = book.bidAcross(address(tok), 400, 2, Z, signers, vm.getBlockTimestamp() + LIFE);
        vm.warp(vm.getBlockTimestamp() + 11);
        address[] memory buyers = new address[](4);
        buyers[0] = Y;
        buyers[1] = Z;
        buyers[2] = A;
        buyers[3] = X;
        uint256[] memory ids = new uint256[](9);
        ids[0] = 999;
        ids[1] = otherToken;
        ids[2] = cheap;
        ids[3] = own;
        ids[4] = unnamed;
        ids[5] = lapsed;
        ids[6] = signed;
        ids[7] = good;
        ids[8] = good;
        vm.prank(A);
        (uint256 sold, uint256 proceeds) = book.sell(address(tok), 5, 60, buyers, ids, OUT);
        assertEq(sold, 2);
        assertEq(proceeds, 200);
        assertEq(co.seatsOf(X), 2);
        assertEq(tok.balanceOf(OUT), 200);
        assertEq(co.seatAllowance(A, address(book)), 8);
        // the proceeds paid to the book itself: its count of what left refuses the sale whole
        uint256 again = placeBid(X, 100, 1);
        vm.prank(A);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.sell(address(tok), 1, 0, nobody(), one(again), address(book));
    }

    // ------------------------------------------------------------------
    // book s3: a bid fills through its last second and is withdrawn after it
    // ------------------------------------------------------------------

    function test_theLastSecond_fillsThrough_andWithdrawsAfter() public {
        vm.prank(A);
        co.approveSeats(address(book), 10);
        uint256 t = vm.getBlockTimestamp();
        uint256 id = placeBidUntil(X, 100, 3, t + 7);
        assertEq(untilOfBid(book, id), t + 7);
        vm.warp(t + 7);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        sellInto(A, 1, 0, one(id));
        vm.warp(t + 8);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), OUT);
        book.withdraw(id);
        assertEq(tok.balanceOf(X), 1e30 - 100);
    }
}
