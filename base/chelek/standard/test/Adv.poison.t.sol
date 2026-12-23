// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// A bidder that is a contract and refuses everything sent its way.
contract AdvHostileBidder {
    function admit(Chelek co) external {
        co.bindWallet(address(this), address(0));
        co.acceptFunding(address(this));
    }

    function placeBid(ChelekBook book, MockERC20 t, uint256 price, uint256 seats, uint256 until)
        external
        returns (uint256)
    {
        t.approve(address(book), type(uint256).max);
        return book.bid(address(t), price, seats, address(this), until, Chelek(book.company()).proposalCount());
    }

    receive() external payable {
        revert("no");
    }

    fallback() external payable {
        revert("no");
    }
}

/// ADV: no candidate makes a sale revert. Bidders of every kind, after
/// placing, do whatever they can on their own (unbind, rebind to a wallet that
/// never accepts, let the bid lapse, take seats and give them away, become the
/// seller's buyer list or not), and the seller sends one sale through every
/// candidate in random order with one live candidate among them: the sale
/// never reverts and sells at least one seat.
contract AdvPoison is BookBase {
    MockERC20 internal other;
    AdvHostileBidder internal hb;

    function setUp() public {
        setUpBook();
        other = new MockERC20();
        hb = new AdvHostileBidder();
        hb.admit(co);
        tok.mint(address(hb), 1e30);
        give(other, X, address(book), 1e30);
        vm.prank(A);
        co.approveSeats(address(book), type(uint256).max);
        // A, the seller, is also admitted, so that it can place a bid of its own
        admit(co, A);
        give(tok, A, address(book), 1e30);
    }

    function _actor(uint256 k) internal view returns (address) {
        address[6] memory as_ = [X, Y, Z, W, address(hb), A];
        return as_[k % 6];
    }

    function testFuzz_noCandidateRevertsASale(uint256 seed) public {
        uint256 nBids = 6 + (seed % 20);
        uint256[] memory ids = new uint256[](nBids + 3);
        uint256 good = uint256(keccak256(abi.encode(seed, "good"))) % nBids;
        uint256 minPrice = 100;
        address goodBidder;
        for (uint256 i = 0; i < nBids; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, i)));
            address who = _actor(r);
            if (i == good) {
                who = _actor(r % 4); // an outsider
                goodBidder = who;
            }
            uint256 price = i == good ? 500 : 1 + (r >> 8) % 1000;
            uint256 seats = 1 + (r >> 20) % 5;
            uint256 id;
            uint256 act = (r >> 60) % 6;
            // a bid that lapses: its last second soon, inside or past it at the sale
            uint256 until = i != good && act == 1 ? vm.getBlockTimestamp() + 5 : vm.getBlockTimestamp() + LIFE;
            (,, bool ok) = co.bindingOf(who);
            if (!ok) {
                if (who == address(hb)) hb.admit(co);
                else admit(co, who);
            }
            if (i != good && (r >> 40) % 7 == 0 && who == X) {
                vm.prank(X);
                id = book.bid(address(other), price, seats, X, until, postedOf(book)); // another token
            } else if (who == address(hb)) {
                id = hb.placeBid(book, tok, price, seats, until);
            } else {
                vm.prank(who);
                id = book.bid(address(tok), price, seats, who, until, postedOf(book));
            }
            ids[i] = id;
            if (i == good) continue;
            // what the bidder does afterwards, on its own
            if (act == 0) {
                vm.prank(who);
                co.bindWallet(address(0xD00D), address(0)); // unbinds
            } else if (act == 1) {
                vm.warp(vm.getBlockTimestamp() + (r >> 70) % 10); // inside or past its last second
            } else if (act == 2 && who != A && co.seatsOf(B) > 0) {
                vm.prank(B);
                co.transferSeats(who, 1); // the bidder becomes a holder
            } else if (act == 3) {
                // a bid that is filled to nothing by another seller first
                vm.prank(C);
                co.approveSeats(address(book), type(uint256).max);
                if (who != C) {
                    vm.prank(C);
                    try book.sell(address(tok), seats, 0, nobody(), one(id), C) {} catch {}
                }
            }
        }
        // candidates that are no bid at all
        ids[nBids] = 0;
        ids[nBids + 1] = 10_000;
        ids[nBids + 2] = ids[good]; // a candidate named twice
        // shuffle
        for (uint256 i = ids.length - 1; i > 0; i--) {
            uint256 j = uint256(keccak256(abi.encode(seed, "shuffle", i))) % (i + 1);
            (ids[i], ids[j]) = (ids[j], ids[i]);
        }
        // directed or open
        address[] memory buyers;
        if (seed % 2 == 0) {
            buyers = new address[](3);
            buyers[0] = goodBidder;
            buyers[1] = address(hb);
            buyers[2] = address(0xBEEF);
        }
        uint256 n = 1 + (seed >> 128) % 9;
        vm.prank(A);
        (uint256 sold,) = book.sell(address(tok), n, minPrice, buyers, ids, OUT);
        assertGe(sold, 1);
    }
}
