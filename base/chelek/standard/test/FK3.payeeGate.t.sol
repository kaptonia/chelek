// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

interface IFK3Recipient {
    function tokensReceived(address operator, address from, address to, uint256 amount) external;
}

/// An ERC-20 with the recipient hook of ERC-777: any address names, for
/// itself, a contract the token calls on every transfer to it (the ERC-1820
/// registry lets any address, a key among them, name its
/// ERC777TokensRecipient), and a hook that reverts refuses the transfer.
contract FK3HookedTok is MockERC20 {
    mapping(address => address) public recipientHookOf;

    function setRecipientHook(address impl) external {
        recipientHookOf[msg.sender] = impl;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        _move(msg.sender, to, value);
        _hook(msg.sender, to, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - value;
        _move(from, to, value);
        _hook(from, to, value);
        return true;
    }

    function _hook(address from, address to, uint256 value) internal {
        address impl = recipientHookOf[to];
        if (impl != address(0)) IFK3Recipient(impl).tokensReceived(msg.sender, from, to, value);
    }
}

/// The seller's recipient hook: shut, it refuses whatever comes; its owner opens and shuts it.
contract FK3PayeeGate is IFK3Recipient {
    address public immutable owner;
    bool public open;

    constructor(address owner_) {
        owner = owner_;
    }

    function setOpen(bool o) external {
        require(msg.sender == owner, "owner");
        open = o;
    }

    function tokensReceived(address, address, address, uint256) external view {
        require(open, "shut");
    }
}

/// FUZZ seat, round 3. On the chain of the money the release of a hold
/// `sellAcross` made pays that hold's lock in the same call, and nothing
/// else pays that lock: `collect` refuses it. Where the token lets a
/// recipient refuse what comes to it (the recipient hook of ERC-777,
/// ERC-223's call to a receiving contract, a cap on what one address may
/// hold), the seller's gate refuses every release while it is shut; the
/// seller is paid only by opening it to a release, which moves the seats
/// in the same call, and where it never does, after `until` the hold thaws
/// to the seller and the lock returns the price to the buyer. No key
/// changes anywhere in the play; every step is the seller's own, the payee
/// being the address it named.
contract FK3PayeeGate_Test is AcrossBase {
    FK3HookedTok internal ht;
    FK3PayeeGate internal gate;
    address internal PAYEE = address(0x5E11);

    function setUp() public {
        setUpAcross();
        ht = new FK3HookedTok();
        ht.mint(X, 1e24);
        vm.prank(X);
        ht.approve(address(book), type(uint256).max);
        // the seller's payee names the seller's gate as its recipient hook
        gate = new FK3PayeeGate(A);
        vm.prank(PAYEE);
        ht.setRecipientHook(address(gate));
    }

    /// X bids 7 a seat for three across chains in the hooked token, S1 its
    /// signer; A sells three into it, paid to its gated payee.
    function _sale() internal returns (bytes32 deal, uint256 fid, uint256 lid, uint256 until) {
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(ht), 7, 3, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        approveBook(co, book, A, 3);
        until = now_() + WINDOW;
        (deal, fid, lid) = sellAcrossAs(A, bidId, 3, PAYEE);
    }

    function test_fk3_theSellersGate_takesNothing_andBothGoBack() public {
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale();
        // the buyer reads the hold, signs, and sends its release: refused while the gate is shut
        bytes[] memory rc = r1(k1, deal);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, rc);
        // `collect` names no receipt for the lock of a sale
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, rc);
        // the buyer keeps trying up to the last second
        vm.warp(until);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, rc);
        // the last move of the last second: the seller opens its gate and collects, refused
        vm.prank(A);
        gate.setOpen(true);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, rc);
        // the next second the hold is past its time and thaws to the seller; the lock returns the price
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fid, rc);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(ht.balanceOf(PAYEE), 0, "the seller took nothing");
        assertEq(co.seatsOf(A), 10, "and kept every seat");
        (, uint256 held) = co.heldSeats(A, address(book));
        assertEq(held, 0, "free to move again");
        assertEq(co.seatsOf(X), 0, "the buyer has no seat");
        assertEq(ht.balanceOf(X), 1e24, "and has its money back");
        assertEq(ht.balanceOf(address(book)), 0);
    }

    /// In the last second the seller's collect is refused whether its gate
    /// is open or shut; a release meets the gate as it stands, and once the
    /// gate is open the release pays the price and moves the seats in one
    /// call.
    function test_fk3_inTheLastSecond_onlyTheReleasePays_andItMovesTheSeats() public {
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale();
        bytes[] memory rc = r1(k1, deal);
        vm.warp(until);
        vm.prank(A);
        gate.setOpen(true);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, rc);
        vm.prank(A);
        gate.setOpen(false);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, rc);
        assertEq(co.seatsOf(X), 0);
        assertEq(ht.balanceOf(PAYEE), 0);
        vm.prank(A);
        gate.setOpen(true);
        book.release(fid, rc);
        assertEq(co.seatsOf(X), 3);
        assertEq(ht.balanceOf(PAYEE), 21);
        assertFalse(lockV(book, lid).live);
    }

    /// With a token whose recipient has no say, the buyer's release goes
    /// through at once and pays the seller in the same call.
    function test_fk3_contrast_aPlainToken_theReleaseGoesThrough() public {
        uint256 bidId = bidAcrossAs(X, 7, 3, l1(S1), WINDOW);
        approveBook(co, book, A, 3);
        (bytes32 deal, uint256 fid,) = sellAcrossAs(A, bidId, 3, PAYEE);
        uint256 p0 = tok.balanceOf(PAYEE);
        book.release(fid, r1(k1, deal));
        assertEq(co.seatsOf(X), 3);
        assertEq(tok.balanceOf(PAYEE) - p0, 21);
    }

    /// The same course on two chains, as book document s9 walks a transfer:
    /// the buyer releases on chain 10 first (the seats move there), then on
    /// the chain of the money, where the seller's gate refuses through the
    /// last second and the seller's collect is refused. On the chain of the
    /// money the seats stay with the seller and the price returns to the
    /// buyer; the seats of chain 10, which the seller let go there, stay
    /// the buyer's.
    function test_fk3_twoChains_aShutGate_paysTheSellerNothing_andTheBuyerHasItsMoneyBack() public {
        // chain 1: the money
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale();
        bytes[] memory rc = r1(k1, deal);
        // chain 10: a copy of the company, the seller's hold under the same deal, an earlier until
        uint256 ch0 = block.chainid;
        vm.chainId(10);
        (Chelek co10, ChelekBook book10) = _copyOn10();
        vm.prank(A);
        co10.approveSeats(address(book10), 3);
        vm.prank(A);
        uint256 fid10 = book10.freeze(deal, X, 3, l1(S1), until - 600);
        book10.release(fid10, rc);
        assertEq(co10.seatsOf(X), 3, "the seats move on chain 10");
        vm.chainId(ch0);
        // back on the chain of the money: refused through the last second, and the seller's collect too
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, rc);
        vm.warp(until);
        vm.prank(A);
        gate.setOpen(true);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, rc);
        vm.warp(until + 1);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(ht.balanceOf(PAYEE), 0, "the seller has no price");
        assertEq(ht.balanceOf(X), 1e24, "the buyer has its money back");
        assertEq(co.seatsOf(A), 10, "the seats of the chain of the money stay with the seller");
        assertEq(co.seatsOf(X), 0);
        vm.chainId(10);
        assertEq(co10.seatsOf(X), 3, "the seats of chain 10 stay the buyer's");
    }

    function _copyOn10() internal returns (Chelek c, ChelekBook b) {
        c = foundCompany(allWeekCharter(keccak256("the company, chain 10")));
        bind(c, A, FA);
        bind(c, B, FB);
        bind(c, C, FC);
        admit(c, X);
        b = ChelekBook(bookLogic.open(address(c)));
    }
}
