// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// A contract whose runtime code is, byte for byte, the standard's company
/// proxy, and whose storage its own constructor wrote: every seat to
/// `holder`, a schedule under which the holder's acts fire at once, and
/// `wallet()` answering whatever address its maker chose. Nothing ties a
/// code hash to the code that ran at creation, so a code hash is no
/// company's credential.
contract Counterfeit {
    constructor(address logic, address wallet_, address holder) {
        // the company's storage layout, checked against a founded company below:
        // 5 _window, 6 _offset, 7..46 _mask, 47 _watched, 48 _wallet, 49 _ledger,
        // 51 _seatCount, 52 _seats, 53 _holders, 54 _holderIndex
        bytes32 seatsSlot = keccak256(abi.encode(holder, uint256(52)));
        bytes32 holdersData = keccak256(abi.encode(uint256(53)));
        bytes32 indexSlot = keccak256(abi.encode(holder, uint256(54)));
        assembly {
            sstore(5, 60)
            sstore(6, 0)
            for { let k := 0 } lt(k, 39) { k := add(k, 1) } { sstore(add(7, k), not(0)) }
            sstore(46, sub(shl(96, 1), 1))
            sstore(47, 10080)
            sstore(48, wallet_)
            sstore(49, address())
            sstore(51, 1)
            sstore(seatsSlot, 1)
            sstore(53, 1)
            sstore(holdersData, holder)
            sstore(indexSlot, 1)
        }
        bytes memory rt = abi.encodePacked(hex"363d3d373d3d3d363d73", logic, hex"5af43d82803e903d91602b57fd5bf3");
        assembly {
            return(add(rt, 32), mload(rt))
        }
    }
}

/// The book knows a company by where it stands and a company's wallet by
/// the company's address: a counterfeit of the company's code opens no book
/// and names nobody's address as its payer.
contract BookCounterfeit is BookBase {
    address internal MAL = address(0xBAD);
    Chelek internal f;

    function setUp() public {
        setUpBook();
        // MAL holds one real seat at `co`, bought honestly
        admit(co, MAL);
        give(tok, MAL, address(book), 50);
        uint256 mid = placeBid(MAL, 50, 1);
        vm.prank(A);
        co.approveSeats(address(book), 1);
        sellInto(A, 1, 0, one(mid));
        // its counterfeit: the company's code hash, MAL its one holder, X its "wallet"
        f = Chelek(address(new Counterfeit(address(logic), X, MAL)));
        // the counterfeit binds at `co` by an act of its own, MAL's address giving the funding word
        _fire(address(co), abi.encodeCall(Chelek.bindWallet, (MAL, address(0))));
        vm.prank(MAL);
        co.acceptFunding(address(f));
    }

    function _post(address to, bytes memory data) internal returns (uint256 id) {
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(to, 0, data);
        vm.prank(MAL);
        id = f.propose(0, calls, address(0), 0, noIssue(), 0);
        vm.prank(MAL);
        f.affirm(id); // every seat: fires at once
    }

    function _fire(address to, bytes memory data) internal {
        f.executeProposal(_post(to, data));
    }

    function test_theCounterfeit_isWhatItClaims() public view {
        // the layout its constructor wrote is the company's
        assertEq(address(uint160(uint256(vm.load(address(co), bytes32(uint256(48)))))), co.wallet());
        assertEq(address(uint160(uint256(vm.load(address(co), bytes32(uint256(49)))))), co.ledger());
        assertEq(uint256(vm.load(address(co), bytes32(uint256(51)))), co.seatCount());
        assertEq(uint256(vm.load(address(co), keccak256(abi.encode(A, uint256(52))))), co.seatsOf(A));
        assertEq(uint256(vm.load(address(co), bytes32(uint256(5)))), co.window());
        // it runs the company's code under the company's code hash, answers as a founded company, and is admitted
        assertEq(address(f).codehash, address(co).codehash);
        assertEq(address(f).code, address(co).code);
        assertEq(f.wallet(), X);
        assertTrue(f.holds(MAL));
        assertEq(f.seatCount(), 1);
        (,, bool accepted) = co.bindingOf(address(f));
        assertTrue(accepted);
    }

    function test_theCounterfeit_opensNoBook() public {
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(address(f));
        // nor with a founding salt forged into its storage: no salt derives the address it stands at
        vm.store(address(f), bytes32(uint256(4)), co.foundingSalt());
        assertEq(f.foundingSalt(), co.foundingSalt());
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(address(f));
        assertEq(bookLogic.bookOf(address(f)).code.length, 0);
    }

    /// X bid at the book and left it an approval without limit, as most
    /// wallets do. The counterfeit names X as its wallet and bids with X as
    /// payer: refused, on a standing bid and on a subscription.
    function test_theCounterfeit_namesNobodysAddressAsItsPayer() public {
        placeBid(X, 10, 1);
        assertEq(tok.allowance(X, address(book)), type(uint256).max);
        uint256 xBefore = tok.balanceOf(X);
        uint256 held = tok.balanceOf(address(book));
        uint256 id = _post(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), xBefore, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book))));
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekBook.BadPayer.selector))
        );
        f.executeProposal(id);
        id = _post(
            address(book),
            abi.encodeCall(ChelekBook.subscribe, (address(tok), 100, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book) + 1))
        );
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekBook.BadPayer.selector))
        );
        f.executeProposal(id);
        assertEq(tok.balanceOf(X), xBefore);
        assertEq(tok.balanceOf(address(book)), held);
    }

    /// Nor a company wallet's standing allowance: a counterfeit that names a
    /// founded company's wallet is not that company.
    function test_theCounterfeit_reachesNoCompanyWallet() public {
        CharterValues memory c = allWeekCharter(keccak256("an investing company"));
        c.holders = new Chelek.Holder[](1);
        c.holders[0] = Chelek.Holder(A, 20);
        Chelek P = foundCompany(c);
        address pw = P.wallet();
        tok.mint(pw, 5000);
        uint256 id = post(P, A, oneCall(pw, abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 5000))));
        vm.prank(A);
        P.affirm(id);
        P.executeProposal(id);
        assertEq(tok.allowance(pw, address(book)), 5000);
        Chelek g = Chelek(address(new Counterfeit(address(logic), pw, MAL)));
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.bindWallet, (MAL, address(0))));
        vm.prank(MAL);
        id = g.propose(0, calls, address(0), 0, noIssue(), 0);
        vm.prank(MAL);
        g.affirm(id);
        g.executeProposal(id);
        vm.prank(MAL);
        co.acceptFunding(address(g));
        calls[0] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.bid, (address(tok), 5000, 1, pw, vm.getBlockTimestamp() + LIFE, postedOf(book))));
        vm.prank(MAL);
        id = g.propose(0, calls, address(0), 0, noIssue(), 0);
        vm.prank(MAL);
        g.affirm(id);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekBook.BadPayer.selector))
        );
        g.executeProposal(id);
        assertEq(tok.balanceOf(pw), 5000);
    }

    /// What the counterfeit may name is the address derived from its own:
    /// nothing stands there, and whatever its maker put there would be its
    /// maker's own.
    function test_theCounterfeit_mayNameOnlyTheAddressDerivedFromItsOwn() public {
        address derived = create2Address(address(f), bytes32(0), keccak256(proxyInitcode(address(walletLogic))));
        assertEq(derived.code.length, 0);
        uint256 id = _post(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, derived, vm.getBlockTimestamp() + LIFE, postedOf(book))));
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekBook.PullFailed.selector))
        );
        f.executeProposal(id); // the payer passes; nothing there approved the book
    }

    /// A plain contract that answers `wallet()` and `foundingSalt()` is no company either way.
    function test_anAnsweringContract_isNoCompany() public {
        Answering a = new Answering(X, co.foundingSalt());
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(address(a));
        admit(co, address(a));
        (bool ok, bytes memory ret) = a.run(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book))));
        assertFalse(ok);
        assertEq(bytes4(ret), ChelekBook.BadPayer.selector);
    }
}

contract Answering {
    address public wallet;
    bytes32 public foundingSalt;

    constructor(address w, bytes32 s) {
        wallet = w;
        foundingSalt = s;
    }

    function run(address target, bytes calldata data) external returns (bool ok, bytes memory ret) {
        (ok, ret) = target.call(data);
    }

    function bindWallet(address, address) external {}
}
