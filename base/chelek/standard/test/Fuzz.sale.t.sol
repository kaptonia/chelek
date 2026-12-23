// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// FUZZ seat: the sale against a reference model written from the text
/// (docs/chelek-book-v1.md s3). A random book (two tokens, bids by
/// outsiders, by holders and by the seller itself, some lapsing at
/// different seconds, some withdrawn, some partly filled by an earlier sale)
/// and a random sale (candidates with repeats and ids never placed, named
/// buyers or none, a least price, a count, the seller's seat allowance)
/// are fed to both; whether it reverts, what sells, at what proceeds, what
/// each bid has left, every party's seats and every balance must agree.
contract FuzzSale is BookBase {
    struct MB {
        address bidder;
        address token;
        uint256 price;
        uint256 seats;
        uint256 until;
    }

    MockERC20 internal tok2;
    MB[] internal mb;
    address[8] internal who;
    mapping(address => uint256) internal mSeats;

    function setUp() public {
        setUpBook();
        tok2 = new MockERC20();
        who = [X, Y, Z, W, A, B, C, address(0x1005)];
        admit(co, address(0x1005));
        for (uint256 i = 0; i < who.length; i++) {
            give(tok2, who[i], address(book), 1e30);
            if (tok.balanceOf(who[i]) == 0) give(tok, who[i], address(book), 1e30);
        }
        mSeats[A] = 10;
        mSeats[B] = 6;
        mSeats[C] = 4;
    }

    struct Sale {
        address seller;
        address token;
        uint256 n;
        uint256 minPrice;
        address[] buyers;
        uint256[] ids;
        uint256 allowance;
    }

    /// The text's sale: returns whether it goes through, what sells, the
    /// proceeds, and each candidate bid's seats left (index = bid id - 1).
    function _mSell(Sale memory s)
        internal
        view
        returns (bool ok, uint256 sold, uint256 proceeds, uint256[] memory left, uint256[] memory gotBy)
    {
        left = new uint256[](mb.length);
        gotBy = new uint256[](mb.length); // seats each bid received
        for (uint256 i = 0; i < mb.length; i++) {
            left[i] = mb[i].seats;
        }
        if (s.n == 0 || s.buyers.length > 32 || s.ids.length > 32) return (false, 0, 0, left, gotBy);
        for (uint256 c = 0; c < s.ids.length && sold < s.n; c++) {
            uint256 id = s.ids[c];
            if (id == 0 || id > mb.length) continue; // never placed
            MB memory b = mb[id - 1];
            if (left[id - 1] == 0) continue; // gone
            if (b.bidder == s.seller) continue;
            if (b.token != s.token) continue;
            if (b.price < s.minPrice) continue;
            if (vm.getBlockTimestamp() > b.until) continue;
            if (s.buyers.length != 0) {
                bool named;
                for (uint256 j = 0; j < s.buyers.length; j++) {
                    if (s.buyers[j] == b.bidder) named = true;
                }
                if (!named) continue;
            }
            uint256 k = s.n - sold;
            if (k > left[id - 1]) k = left[id - 1];
            left[id - 1] -= k;
            gotBy[id - 1] += k;
            sold += k;
            proceeds += k * b.price;
        }
        ok = sold != 0 && sold <= mSeats[s.seller] && sold <= s.allowance;
        if (!ok) {
            for (uint256 i = 0; i < mb.length; i++) {
                left[i] = mb[i].seats;
                gotBy[i] = 0;
            }
            sold = 0;
            proceeds = 0;
        }
    }

    function _placeAll(uint256 seed) internal {
        uint256 nb = 8 + seed % 9;
        for (uint256 i = 0; i < nb; i++) {
            uint256 x = uint256(keccak256(abi.encode(seed, "bid", i)));
            address b = who[x % who.length];
            address t = (x >> 8) % 3 == 0 ? address(tok2) : address(tok);
            uint256 price = 1 + (x >> 16) % 25;
            uint256 seats = 1 + (x >> 32) % 6;
            vm.prank(b);
            uint256 until = (x >> 48) % 4 == 0 ? vm.getBlockTimestamp() + 1 + (x >> 40) % 10 : vm.getBlockTimestamp() + LIFE;
            uint256 id = book.bid(t, price, seats, b, until, postedOf(book));
            assertEq(id, mb.length + 1);
            mb.push(MB(b, t, price, seats, until));
            vm.warp(vm.getBlockTimestamp() + (x >> 56) % 3);
        }
        vm.warp(vm.getBlockTimestamp() + seed % 9);
        // some of what is withdrawable is withdrawn
        for (uint256 i = 0; i < mb.length; i++) {
            if (vm.getBlockTimestamp() > mb[i].until && (seed >> i) & 1 == 1) {
                book.withdraw(i + 1);
                mb[i].seats = 0;
            }
        }
    }

    function _saleOf(uint256 seed, address seller) internal view returns (Sale memory s) {
        uint256 x = uint256(keccak256(abi.encode(seed, "sale", seller)));
        s.seller = seller;
        s.token = (x >> 8) % 3 == 0 ? address(tok2) : address(tok);
        s.n = 1 + (x >> 16) % 12;
        s.minPrice = (x >> 24) % 3 == 0 ? 0 : (x >> 32) % 26;
        uint256 nc = (x >> 40) % 11;
        s.ids = new uint256[](nc);
        for (uint256 i = 0; i < nc; i++) {
            s.ids[i] = uint256(keccak256(abi.encode(x, i))) % (mb.length + 3); // 0 and ids never placed occur
        }
        uint256 nbuy = (x >> 48) % 2 == 0 ? 0 : 1 + (x >> 52) % 3;
        s.buyers = new address[](nbuy);
        for (uint256 i = 0; i < nbuy; i++) {
            s.buyers[i] = who[uint256(keccak256(abi.encode(x, "buyer", i))) % who.length];
        }
        s.allowance = (x >> 60) % 4 == 0 ? (x >> 64) % 13 : 12;
    }

    function _doSale(Sale memory s) internal {
        (bool ok, uint256 sold, uint256 proceeds, uint256[] memory left, uint256[] memory got) = _mSell(s);
        vm.prank(s.seller);
        co.approveSeats(address(book), s.allowance);
        uint256 outBefore = MockERC20(s.token).balanceOf(OUT);
        uint256 heldBefore = MockERC20(s.token).balanceOf(address(book));
        vm.prank(s.seller);
        (bool cok, bytes memory ret) = address(book).call(
            abi.encodeCall(ChelekBook.sell, (s.token, s.n, s.minPrice, s.buyers, s.ids, OUT))
        );
        assertEq(cok, ok, "goes through");
        if (cok) {
            (uint256 cs, uint256 cp) = abi.decode(ret, (uint256, uint256));
            assertEq(cs, sold, "sold");
            assertEq(cp, proceeds, "proceeds");
        }
        assertEq(MockERC20(s.token).balanceOf(OUT), outBefore + proceeds, "paid to");
        assertEq(MockERC20(s.token).balanceOf(address(book)), heldBefore - proceeds, "held");
        assertEq(co.seatAllowance(s.seller, address(book)), s.allowance - sold, "allowance");
        for (uint256 i = 0; i < mb.length; i++) {
            (address bidder,,, uint256 price, uint256 seats, uint256 until,) = book.bidOf(i + 1);
            if (left[i] == 0) {
                assertEq(bidder, address(0), "gone");
            } else {
                assertEq(bidder, mb[i].bidder);
                assertEq(price, mb[i].price);
                assertEq(seats, left[i], "left");
                assertEq(until, mb[i].until);
            }
            mb[i].seats = left[i];
            mSeats[mb[i].bidder] += got[i];
        }
        mSeats[s.seller] -= sold;
        for (uint256 i = 0; i < who.length; i++) {
            assertEq(co.seatsOf(who[i]), mSeats[who[i]], "seats");
        }
        vm.prank(s.seller);
        co.approveSeats(address(book), 0);
    }

    function testFuzz_saleAgainstModel(uint256 seed) public {
        _placeAll(seed);
        _doSale(_saleOf(seed, B)); // an earlier sale leaves some bids part filled
        _doSale(_saleOf(seed, A));
        _doSale(_saleOf(seed >> 1, C));
        _doSale(_saleOf(seed >> 2, A));
    }
}
