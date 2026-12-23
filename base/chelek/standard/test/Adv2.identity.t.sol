// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// Deployed through the public deployer itself, under a salt of its maker's
/// choosing: its creation code writes the company's `_salt` slot (4) and a
/// seat count (51), then returns the company proxy's runtime, byte for byte.
contract SaltWriter {
    constructor(address logic, bytes32 claimed) {
        assembly {
            sstore(4, claimed)
            sstore(51, 1)
        }
        bytes memory rt = abi.encodePacked(hex"363d3d373d3d3d363d73", logic, hex"5af43d82803e903d91602b57fd5bf3");
        assembly {
            return(add(rt, 32), mload(rt))
        }
    }
}

/// `foundingSalt()` that answers a mebibyte.
contract ReturnBomb {
    fallback() external {
        assembly {
            mstore(0, 1)
            return(0, 0x100000)
        }
    }
}

/// `foundingSalt()` that burns every unit of gas it is given.
contract GasBurner {
    fallback() external {
        while (true) {}
    }
}

/// A contract that makes a company wallet's proxy at the address derived from
/// its own (CREATE2 under word(0) with the wallet logic's initcode), binds it
/// to itself, and acts through it: the one maker that address can have.
contract WalletMaker {
    address public w;

    function make(address walletLogic) external returns (address a) {
        bytes memory init = abi.encodePacked(
            hex"3d602d80600a3d3981f3363d3d373d3d3d363d73", walletLogic, hex"5af43d82803e903d91602b57fd5bf3"
        );
        assembly {
            a := create2(0, add(init, 0x20), mload(init), 0)
        }
        require(a != address(0), "create2");
        ChelekWallet(a).init();
        w = a;
    }

    function run(address target, bytes calldata data) external returns (bool ok, bytes memory ret) {
        (ok, ret) = target.call(data);
    }
}

/// ADV round 2: the identity and payer guarantees of docs/chelek-book-v1.md §1 and §2, each
/// attacked at its edges.
contract Adv2Identity is BookBase {
    function setUp() public {
        setUpBook();
    }

    function _walletOf(address a) internal view returns (address) {
        return create2Address(a, bytes32(0), keccak256(proxyInitcode(address(walletLogic))));
    }

    /// "a contract of the same code hash made any other way, whatever its storage says, is none":
    /// made through the public deployer itself, under any salt, claiming that salt or a real
    /// company's, it carries `proxyCodeHash` and reports a nonzero salt, and opens no book.
    function test_viaThePublicDeployer_otherInitcode_sameRuntime_isNoCompany() public {
        bytes32[3] memory claims = [keccak256("any"), co.foundingSalt(), bytes32(0)];
        for (uint256 i = 0; i < claims.length; i++) {
            // the first claims the very salt the deployer used
            bytes32 dsalt = i == 0 ? claims[0] : keccak256(abi.encode("deployer salt", i));
            address f = deployThrough(dsalt, abi.encodePacked(type(SaltWriter).creationCode, abi.encode(address(logic), claims[i])));
            assertEq(f.codehash, address(co).codehash, "the company's code hash");
            assertEq(Chelek(f).foundingSalt(), claims[i]);
            vm.expectRevert(ChelekBook.NotCompany.selector);
            bookLogic.open(f);
            assertEq(bookLogic.bookOf(f).code.length, 0);
        }
    }

    /// The true proxy initcode under any salt that is no founding digest: never founded, salt zero.
    function testFuzz_theTrueInitcode_underAnySalt_opensNoBookUntilFounded(bytes32 s) public {
        vm.assume(s != co.foundingSalt());
        address p = create2Address(DEPLOYER, s, keccak256(proxyInitcode(address(logic))));
        vm.assume(p.code.length == 0);
        deployThrough(s, proxyInitcode(address(logic)));
        assertEq(Chelek(p).foundingSalt(), bytes32(0));
        vm.expectRevert(ChelekBook.NotCompany.selector);
        bookLogic.open(p);
        // and no charter founds it: `found` proves the address from the values it is handed
        CharterValues memory c = allWeekCharter(keccak256("another"));
        vm.expectRevert(Chelek.WrongAddress.selector);
        Chelek(p).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
    }

    /// Precompiles, empty addresses, the logics, the organs and the book itself: none is a company.
    function test_whatIsNoCompany_opensNoBook() public {
        address[] memory as_ = new address[](26);
        for (uint256 i = 0; i < 17; i++) {
            as_[i] = address(uint160(i + 1)); // 0x01..0x11, the precompiles among them
        }
        as_[17] = address(0);
        as_[18] = address(0xBEEF);
        as_[19] = address(logic);
        as_[20] = address(walletLogic);
        as_[21] = address(ledgerLogic);
        as_[22] = co.wallet();
        as_[23] = co.ledger();
        as_[24] = address(book);
        as_[25] = address(bookLogic);
        for (uint256 i = 0; i < as_.length; i++) {
            vm.expectRevert(ChelekBook.NotCompany.selector);
            bookLogic.open(as_[i]);
        }
    }

    /// A hostile `company` argument costs its caller and no one else: a mebibyte of answer
    /// and an endless loop each end in `NotCompany`, the logic's lock released.
    function test_open_aHostileArgument_costsOnlyItsCaller() public {
        ReturnBomb bomb = new ReturnBomb();
        GasBurner burner = new GasBurner();
        uint256 g0 = gasleft();
        (bool ok, bytes memory ret) = address(bookLogic).call{gas: 10_000_000}(abi.encodeCall(ChelekBook.open, (address(bomb))));
        uint256 usedBomb = g0 - gasleft();
        assertFalse(ok);
        assertEq(bytes4(ret), ChelekBook.NotCompany.selector);
        g0 = gasleft();
        (ok, ret) = address(bookLogic).call{gas: 10_000_000}(abi.encodeCall(ChelekBook.open, (address(burner))));
        uint256 usedBurn = g0 - gasleft();
        assertFalse(ok);
        assertEq(bytes4(ret), ChelekBook.NotCompany.selector, "1/64 is left to refuse with");
        emit log_named_uint("open(a contract answering 1 MiB), gas used of 10M", usedBomb);
        emit log_named_uint("open(a contract burning all gas), gas used of 10M", usedBurn);
        // the logic is not left locked: a real company opens after both
        address other = address(foundCompany(allWeekCharter(keccak256("after the hostile calls"))));
        assertEq(bookLogic.open(other), bookLogic.bookOf(other));
    }

    /// "no caller names another's address as its wallet": an admitted caller tries every
    /// address but its own and the one derived from its own, at every entry that pulls.
    function test_payer_everyOtherAddress_isRefused_atEveryPullingEntry() public {
        address[] memory signers = new address[](1);
        signers[0] = address(0x5161);
        uint256 until = vm.getBlockTimestamp() + LIFE;
        // Y left its allowance at the book; the company's wallet holds money and an allowance too
        tok.mint(co.wallet(), 1000);
        vm.prank(co.wallet());
        tok.approve(address(book), type(uint256).max);
        assertEq(_walletOf(address(co)), co.wallet());
        address[7] memory others = [Y, co.wallet(), _walletOf(Y), address(0), address(book), address(co), co.ledger()];
        for (uint256 i = 0; i < others.length; i++) {
            vm.prank(X);
            vm.expectRevert(ChelekBook.BadPayer.selector);
            book.bid(address(tok), 1, 1, others[i], until, postedOf(book));
            vm.prank(X);
            vm.expectRevert(ChelekBook.BadPayer.selector);
            book.bidAcross(address(tok), 1, 1, others[i], signers, until);
            vm.prank(X);
            vm.expectRevert(ChelekBook.BadPayer.selector);
            book.subscribeAcross(address(tok), 1, 1, others[i], signers, until);
            vm.prank(X);
            vm.expectRevert(ChelekBook.BadPayer.selector);
            book.subscribe(address(tok), 1, 1, others[i], until, postedOf(book) + 1);
        }
        assertEq(tok.balanceOf(co.wallet()), 1000);
    }

    /// A contract that puts a wallet's proxy at the address derived from its own is the one
    /// that address's money can come from; a stranger naming it is refused, though the
    /// wallet's allowance to the book stands unlimited.
    function test_payer_aContractsDerivedWallet_isItsOwnAlone() public {
        WalletMaker k = new WalletMaker();
        address kw = k.make(address(walletLogic));
        assertEq(kw, _walletOf(address(k)));
        assertEq(kw.codehash, co.wallet().codehash, "the code hash of a company's wallet");
        admit(co, address(k));
        tok.mint(kw, 500);
        (bool ok,) = k.run(kw, abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), type(uint256).max)));
        assertTrue(ok);
        (ok,) = k.run(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 5, 10, kw, vm.getBlockTimestamp() + LIFE, postedOf(book))));
        assertTrue(ok, "its own derived wallet pays");
        assertEq(tok.balanceOf(kw), 450);
        // every stranger is refused the address, admitted or not
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.bid(address(tok), 5, 10, kw, vm.getBlockTimestamp() + LIFE, postedOf(book));
        // and the derivation of the stranger's own address holds nothing
        vm.prank(X);
        vm.expectRevert(ChelekBook.PullFailed.selector);
        book.bid(address(tok), 5, 10, _walletOf(X), vm.getBlockTimestamp() + LIFE, postedOf(book));
        assertEq(tok.balanceOf(kw), 450);
    }

    /// A second real company, acting by its own passed proposal, names the first company's
    /// wallet (which left an allowance at the book): refused; its own wallet alone serves.
    function test_payer_aSecondCompany_reachesNotTheFirstsWallet() public {
        tok.mint(co.wallet(), 1000);
        vm.prank(co.wallet());
        tok.approve(address(book), type(uint256).max); // as if left standing
        // a second company P holding nothing at `co`, admitted there by its own acts
        Chelek p = foundCompany(allWeekCharter(keccak256("the second company")));
        _act(p, address(co), abi.encodeCall(Chelek.bindWallet, (p.wallet(), address(0))));
        _act(p, p.wallet(), abi.encodeCall(ChelekWallet.fund, (address(co))));
        (,, bool accepted) = co.bindingOf(address(p));
        assertTrue(accepted);
        // its act names the first company's wallet: the whole act fails at the book
        Chelek.Call[] memory calls = oneCall(address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 1, 1, co.wallet(), vm.getBlockTimestamp() + LIFE, postedOf(book))));
        uint256 id = _post(p, calls);
        vm.expectRevert(abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekBook.BadPayer.selector)));
        p.executeProposal(id);
        assertEq(tok.balanceOf(co.wallet()), 1000);
    }

    function _post(Chelek p, Chelek.Call[] memory calls) internal returns (uint256 id) {
        vm.prank(A);
        id = p.propose(0, calls, address(0), 0, noIssue(), 0);
        vm.prank(A);
        p.affirm(id);
        vm.prank(B);
        p.affirm(id);
        vm.prank(C);
        p.affirm(id);
    }

    function _act(Chelek p, address to, bytes memory data) internal {
        p.executeProposal(_post(p, oneCall(to, data)));
    }
}
