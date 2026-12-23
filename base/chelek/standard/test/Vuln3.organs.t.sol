// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekLedger} from "../src/ChelekLedger.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";
import {HookTok} from "./FuzzTokens.sol";

/// One balance sheet answering at two addresses: the core and a door that
/// forwards to it (the legacy-entry-point shape some tokens had).
contract TwinCore {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    address public door;

    function setDoor(address d) external {
        require(door == address(0));
        door = d;
    }

    function mint(address to, uint256 v) external {
        balanceOf[to] += v;
    }

    function approve(address s, uint256 v) external returns (bool) {
        allowance[msg.sender][s] = v;
        return true;
    }

    function transfer(address to, uint256 v) external returns (bool) {
        _move(msg.sender, to, v);
        return true;
    }

    function transferFrom(address f, address t, uint256 v) external returns (bool) {
        _spend(f, msg.sender, v);
        _move(f, t, v);
        return true;
    }

    function doorTransfer(address from, address to, uint256 v) external {
        require(msg.sender == door);
        _move(from, to, v);
    }

    function doorTransferFrom(address spender, address from, address to, uint256 v) external {
        require(msg.sender == door);
        _spend(from, spender, v);
        _move(from, to, v);
    }

    function doorApprove(address owner, address s, uint256 v) external {
        require(msg.sender == door);
        allowance[owner][s] = v;
    }

    function _spend(address owner, address spender, uint256 v) internal {
        uint256 a = allowance[owner][spender];
        require(a >= v, "allowance");
        if (a != type(uint256).max) allowance[owner][spender] = a - v;
    }

    function _move(address from, address to, uint256 v) internal {
        require(balanceOf[from] >= v, "balance");
        balanceOf[from] -= v;
        balanceOf[to] += v;
    }
}

contract TwinDoor {
    TwinCore public core;

    constructor(TwinCore c) {
        core = c;
    }

    function balanceOf(address a) external view returns (uint256) {
        return core.balanceOf(a);
    }

    function allowance(address o, address s) external view returns (uint256) {
        return core.allowance(o, s);
    }

    function approve(address s, uint256 v) external returns (bool) {
        core.doorApprove(msg.sender, s, v);
        return true;
    }

    function transfer(address to, uint256 v) external returns (bool) {
        core.doorTransfer(msg.sender, to, v);
        return true;
    }

    function transferFrom(address f, address t, uint256 v) external returns (bool) {
        core.doorTransferFrom(msg.sender, f, t, v);
        return true;
    }
}

interface IRecv {
    function onReceive(address from, uint256 v) external;
}

/// ERC-777-shaped receiving hook (tokensReceived) over ERC-20 calls: an
/// address that registered itself is called after it receives.
contract RecvHookTok is MockERC20 {
    mapping(address => bool) public hooked;

    function register() external {
        hooked[msg.sender] = true;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        _move(msg.sender, to, value);
        if (hooked[to]) IRecv(to).onReceive(msg.sender, value);
        return true;
    }
}

/// A payout that sends one unit back to whoever paid it.
contract Boomerang is IRecv {
    RecvHookTok public t;

    constructor(RecvHookTok t_) {
        t = t_;
        t_.register();
    }

    function onReceive(address from, uint256) external {
        if (msg.sender == address(t)) t.transfer(from, 1);
    }
}

/// VULN round 3, the wallet and the ledger: the wallet's `sweep` has no
/// lock of its own, so a seated token's callback re-enters it; a payout
/// whose receiving hook pays something back; and a token that answers at
/// two addresses against the ledger's booking by balance.
contract Vuln3Organs is VulnBase {
    ChelekWallet internal cw;
    address internal led;

    function setUp() public {
        setUpVuln();
        cw = ChelekWallet(co.wallet());
        led = co.ledger();
    }

    function _setRetention(address t, uint16 bps) internal {
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setRetention, (t, bps, 0, 0))));
        affirmMajority(id);
        warpPast(co, id);
        co.executeProposal(id);
    }

    /// A seated token's callback re-enters the unlocked `sweep`: inside the
    /// sweep of the hooked token it sweeps another token, and inside a
    /// second sweep of the hooked token it sweeps the same one; every
    /// booking is made once, owed equals what the ledger holds in each
    /// token, the wallet is empty, and nothing crosses into another token.
    function test_v3w_aReenteredSweep_booksEachArrivalOnce() public {
        HookTok ht = new HookTok();
        vm.prank(A);
        co.transferSeats(address(ht), 1); // the token holds a seat, so it may sweep
        _setRetention(address(tok), 1000);
        _setRetention(address(ht), 1000);
        ht.mint(address(cw), 100e18);
        tok.mint(address(cw), 50e18);
        ht.setHook(address(cw), abi.encodeCall(ChelekWallet.sweep, (address(tok))));
        vm.prank(A);
        cw.sweep(address(ht));
        assertTrue(ht.landed(), "the nested sweep of the other token landed");
        assertEq(co.owed(address(tok)), 50e18);
        assertEq(tok.balanceOf(led), 50e18);
        assertEq(co.owed(address(ht)), 100e18);
        assertEq(ht.balanceOf(led), 100e18);
        assertEq(tok.balanceOf(address(cw)), 0);
        assertEq(ht.balanceOf(address(cw)), 0);
        assertEq(co.bookingCount(address(tok)), 1);
        assertEq(co.bookingCount(address(ht)), 1);

        // the same token inside its own sweep: the inner one finds the wallet empty and books what arrived
        ht.mint(address(cw), 30e18);
        ht.setHook(address(cw), abi.encodeCall(ChelekWallet.sweep, (address(ht))));
        vm.prank(B);
        cw.sweep(address(ht));
        assertEq(co.owed(address(ht)), 130e18);
        assertEq(ht.balanceOf(led), 130e18);
        assertEq(co.bookingCount(address(ht)), 2, "the outer book found nothing new");
        ht.setHook(address(0), "");

        // every holder's claim is its share, and the claims add up to what the ledger holds
        uint256 paid;
        address[5] memory hs = [A, B, C, address(ht), S];
        for (uint256 i = 0; i < 5; i++) {
            paid += co.attributed(hs[i], address(ht));
        }
        assertLe(paid, 130e18);
        assertGe(paid + 5, 130e18);
    }

    /// A payout whose receiving hook pays one unit back to the ledger: the
    /// ledger's count refuses that one claim (`TransferFailed`) and nothing
    /// else; the others are paid, and the refused holder is paid in full
    /// once it names a plain payout.
    function test_v3w_aBoomerangPayout_failsItsOwnClaimAlone() public {
        RecvHookTok rt = new RecvHookTok();
        Boomerang boom = new Boomerang(rt);
        vm.prank(A);
        co.bindWallet(FA, address(boom));
        rt.mint(led, 1000e18);
        vm.prank(A);
        vm.expectRevert(ChelekLedger.TransferFailed.selector);
        co.withdraw(address(rt));
        vm.prank(B);
        co.withdraw(address(rt));
        assertEq(rt.balanceOf(FB), 300e18);
        co.withdrawFor(C, address(rt));
        assertEq(rt.balanceOf(FC), 200e18);
        assertEq(co.attributed(A, address(rt)), 500e18, "A's claim stands whole");
        vm.prank(A);
        co.bindWallet(FA, address(0xA0A0));
        co.withdrawFor(A, address(rt));
        assertEq(rt.balanceOf(address(0xA0A0)), 500e18);
        assertEq(co.owed(address(rt)), 0);
    }

    /// INFO: a token that answers at two addresses is booked once at each.
    /// The ledger books by balance over what it owes in that address, so the
    /// same arrival is booked under the core and again under the door, every
    /// holder is attributed twice, and the first holder to withdraw through
    /// both takes its share twice, out of the others' shares. The book's
    /// escrow, counted bid by bid, is not touched by the same token.
    function test_v3w_INFO_aTwoDoorToken_isBookedTwiceAtTheLedger() public {
        TwinCore core = new TwinCore();
        TwinDoor door = new TwinDoor(core);
        core.setDoor(address(door));
        core.mint(led, 1000e18);
        co.book(address(core));
        co.book(address(door));
        assertEq(co.owed(address(core)), 1000e18);
        assertEq(co.owed(address(door)), 1000e18, "the same thousand, owed twice");
        // A holds ten of twenty seats and withdraws through both doors
        vm.prank(A);
        co.withdraw(address(core));
        vm.prank(A);
        co.withdraw(address(door));
        assertEq(core.balanceOf(FA), 1000e18, "A took the whole arrival");
        assertEq(core.balanceOf(led), 0);
        vm.prank(B);
        vm.expectRevert(ChelekLedger.TransferFailed.selector);
        co.withdraw(address(core));
        vm.prank(C);
        vm.expectRevert(ChelekLedger.TransferFailed.selector);
        co.withdraw(address(door));

        // the book: a bid escrowed through each address goes back exactly, the escrow counted per bid
        core.mint(X, 10e18);
        core.mint(Y, 10e18);
        vm.prank(X);
        core.approve(address(book), type(uint256).max);
        vm.prank(Y);
        door.approve(address(book), type(uint256).max);
        vm.prank(X);
        uint256 b1 = book.bid(address(core), 1e18, 4, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.prank(Y);
        uint256 b2 = book.bid(address(door), 1e18, 3, Y, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.warp(untilOfBid(book, b2) + 1);
        book.withdraw(b2);
        book.withdraw(b1);
        assertEq(core.balanceOf(X), 10e18);
        assertEq(core.balanceOf(Y), 10e18);
        assertEq(core.balanceOf(address(book)), 0);
    }
}
