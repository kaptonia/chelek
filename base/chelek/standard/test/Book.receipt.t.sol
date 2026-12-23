// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// The receipt (revision s1.2.3) and the deal's name: the digest recomputed
/// from the specification's formula, every malformed or misplaced signature
/// refused at each entry that reads a receipt, one receipt good at another
/// chain id and another company's book, signers that do not follow the
/// succession book, the lists of signers refused where they are written,
/// and a deal no seller can choose.
contract BookReceipt is AcrossBase {
    Chelek internal co2;
    ChelekBook internal book2;

    function setUp() public {
        setUpAcross();
        co2 = foundCompany(allWeekCharter(keccak256("a second company")));
        book2 = ChelekBook(bookLogic.open(address(co2)));
        admit(co2, X);
        give(tok, X, address(book2), 1e30);
    }

    /// X subscribes 1000 with the signers given, the lock open for an hour.
    function _lockWith(address[] memory signers) internal returns (bytes32 deal, uint256 lockId) {
        (deal, lockId) = subscribeAs(X, 1000, signers, now_() + WINDOW);
    }

    // ---- the digest ----

    function test_theDigestAndTheDomain_areTheSpecsFormula() public view {
        assertEq(book.RECEIPT_DOMAIN(), specDomain(), "the book's domain");
        assertEq(bookLogic.RECEIPT_DOMAIN(), specDomain(), "the logic's domain");
        assertEq(book2.RECEIPT_DOMAIN(), specDomain(), "another book's domain");
        bytes32[4] memory deals = [bytes32(0), bytes32(uint256(1)), keccak256("a deal"), bytes32(type(uint256).max)];
        for (uint256 i = 0; i < deals.length; i++) {
            assertEq(book.receiptDigest(deals[i]), specDigest(deals[i]), "the digest");
            assertEq(book2.receiptDigest(deals[i]), specDigest(deals[i]), "the digest at another book");
        }
    }

    function testFuzz_theDigest_isTheSpecsFormula_atEveryChain(bytes32 deal, uint64 chain) public {
        vm.assume(chain != 0);
        vm.chainId(chain);
        assertEq(book.receiptDigest(deal), specDigest(deal));
        assertEq(bookLogic.receiptDigest(deal), specDigest(deal));
    }

    // ---- what a receipt is not ----

    function test_aReceiptOutOfShape_isRefused_atCollect() public {
        (bytes32 deal, uint256 lockId) = _lockWith(l2(S1, S2));
        bytes[] memory s;
        // the deal one byte off
        bytes32 off = deal ^ bytes32(uint256(1) << 7);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, r2(k1, k2, off));
        off = deal ^ bytes32(uint256(0xff) << 248);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, r2(k1, k2, off));
        // one signer short
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, r1(k1, deal));
        // a signature more
        s = new bytes[](3);
        s[0] = sig(k1, deal);
        s[1] = sig(k2, deal);
        s[2] = sig(k3, deal);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, s);
        s[2] = sig(k2, deal);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, s);
        // the order reversed
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, r2(k2, k1, deal));
        // one key twice for two signers
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, r2(k1, k1, deal));
        // a stranger's key in a signer's place
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, r2(k1, k3, deal));
        // none at all
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, new bytes[](0));
        // and the receipt itself pays
        uint256 before = tok.balanceOf(co.wallet());
        book.collect(lockId, r2(k1, k2, deal));
        assertEq(tok.balanceOf(co.wallet()), before + 1000);
    }

    function test_aSignatureOutOfShape_isRefused() public {
        (bytes32 deal, uint256 lockId) = _lockWith(l1(S1));
        bytes memory good = sig(k1, deal);
        (bytes32 r, bytes32 s, uint8 v) = _split(good);
        bytes[] memory one_ = new bytes[](1);
        // s in the upper half: the same signer recovers, and the book refuses it
        bytes32 hs = bytes32(ORDER - uint256(s));
        uint8 hv = v == 27 ? 28 : 27;
        assertEq(ecrecover(specDigest(deal), hv, r, hs), S1, "the malleated twin recovers the signer");
        one_[0] = abi.encodePacked(r, hs, hv);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, one_);
        // v other than 27 and 28
        uint8[5] memory vs = [uint8(0), 1, 26, 29, 255];
        for (uint256 i = 0; i < vs.length; i++) {
            one_[0] = abi.encodePacked(r, s, vs[i]);
            vm.expectRevert(ChelekBook.BadReceipt.selector);
            book.collect(lockId, one_);
        }
        one_[0] = abi.encodePacked(r, s, v == 27 ? uint8(28) : uint8(27)); // the other parity: another address
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, one_);
        // a length other than 65
        one_[0] = abi.encodePacked(r, s); // 64
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, one_);
        one_[0] = abi.encodePacked(r, s, v, uint8(0)); // 66
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, one_);
        one_[0] = abi.encodePacked(r, _compact(s, v)); // the 64-byte compact form of the same signature
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, one_);
        one_[0] = "";
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, one_);
        // the good one
        one_[0] = good;
        book.collect(lockId, one_);
        (,,,,,,, bool live,) = book.lockOf(lockId);
        assertFalse(live);
    }

    /// A signature that recovers no address names no signer, not even a zero
    /// one a company wrote into a note: the zero recovery is refused as such.
    function test_aSignatureRecoveringZero_isNoReceipt_evenForAZeroSignerInANote() public {
        bytes32 deal = keccak256("a deal with a zero signer");
        address[] memory zero = l1(address(0));
        uint256 until = now_() + 3 * WINDOW;
        uint256 pid = postMint(Y, 2, deal, zero, until);
        passAndFinalize(co, pid);
        bytes[] memory one_ = new bytes[](1);
        one_[0] = abi.encodePacked(bytes32(0), bytes32(uint256(1)), uint8(27)); // r = 0: ecrecover answers zero
        assertEq(ecrecover(specDigest(deal), 27, bytes32(0), bytes32(uint256(1))), address(0));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, one_);
        one_[0] = abi.encodePacked(bytes32(uint256(1)), bytes32(uint256(1)), uint8(28));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, one_);
        assertEq(co.seatsOf(Y), 0);
    }

    function test_theSameShapes_areRefused_atReleaseAndMint() public {
        bytes32 deal = keccak256("an outside deal");
        approveBook(co, book, A, 3);
        uint256 f = freezeAs(A, deal, X, 3, l2(S1, S2), now_() + WINDOW);
        uint256 pid = postMint(Y, 2, deal, l2(S1, S2), now_() + 3 * WINDOW);
        passAndFinalize(co, pid);
        bytes[][5] memory bad;
        bad[0] = r2(k1, k2, deal ^ bytes32(uint256(1)));
        bad[1] = r1(k1, deal);
        bad[2] = r2(k2, k1, deal);
        bad[3] = r2(k1, k1, deal);
        bad[4] = new bytes[](3);
        bad[4][0] = sig(k1, deal);
        bad[4][1] = sig(k2, deal);
        bad[4][2] = sig(k2, deal);
        for (uint256 i = 0; i < bad.length; i++) {
            vm.expectRevert(ChelekBook.BadReceipt.selector);
            book.release(f, bad[i]);
            vm.expectRevert(ChelekBook.BadReceipt.selector);
            book.mint(pid, bad[i]);
        }
        book.release(f, r2(k1, k2, deal));
        book.mint(pid, r2(k1, k2, deal));
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatsOf(Y), 2);
    }

    // ---- one receipt, every chain, every book ----

    function test_oneReceipt_passesAtAnotherChainId_andAnotherCompanysBook() public {
        (bytes32 deal, uint256 lockId) = _lockWith(l2(S1, S2));
        bytes[] memory receipt = r2(k1, k2, deal); // signed once
        // the same deal held at a second company's book, with the same signers
        approveBook(co2, book2, A, 2);
        vm.prank(A);
        uint256 f2 = book2.freeze(deal, X, 2, l2(S1, S2), now_() + WINDOW);
        // ... and at the first company's own book
        approveBook(co, book, B, 1);
        uint256 f1 = freezeAs(B, deal, X, 1, l2(S1, S2), now_() + WINDOW);
        // under another chain id the same bytes still release and pay
        vm.chainId(10);
        book2.release(f2, receipt);
        assertEq(co2.seatsOf(X), 2);
        vm.chainId(137);
        book.release(f1, receipt);
        assertEq(co.seatsOf(X), 1);
        vm.chainId(31337);
        book.collect(lockId, receipt);
        (,,,,,,, bool live,) = book.lockOf(lockId);
        assertFalse(live);
    }

    // ---- signers are the addresses written ----

    function _signersStayPut(bool family) internal {
        (address S1n, uint256 k1n) = makeAddrAndKey("signer one, its next key");
        if (family) {
            putFamily();
            handOnFamily(S1, S1n);
        } else {
            putStub().handOn(S1, S1n);
        }
        // the record now acts by S1n everywhere a caller is read
        (bool ok, bytes memory ret) = SUCCESSION.staticcall(abi.encodeWithSignature("current(address)", S1));
        assertTrue(ok);
        assertEq(abi.decode(ret, (address)), S1n);
        bytes32 deal = keccak256("a deal signed before and after the key changed");
        approveBook(co, book, A, 4);
        uint256 f = freezeAs(A, deal, X, 4, l1(S1), now_() + WINDOW);
        // the new key's signature is no receipt: the list names S1
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(f, r1(k1n, deal));
        // the old key's still is
        book.release(f, r1(k1, deal));
        assertEq(co.seatsOf(X), 4);
        // and a lock written after the change, naming S1, waits on S1's key alone
        (bytes32 d2, uint256 lockId) = _lockWith(l1(S1));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, r1(k1n, d2));
        book.collect(lockId, r1(k1, d2));
    }

    function test_signersDoNotFollowTheSuccessionBook_stub() public {
        _signersStayPut(false);
    }

    function test_signersDoNotFollowTheSuccessionBook_family() public {
        _signersStayPut(true);
    }

    // ---- lists of signers, where they are written ----

    function _nine() internal pure returns (address[] memory r) {
        r = new address[](9);
        for (uint256 i = 0; i < 9; i++) {
            r[i] = address(uint160(0x5100 + i));
        }
    }

    function _badLists() internal view returns (address[][4] memory bad) {
        bad[0] = noSigners();
        bad[1] = _nine();
        bad[2] = l2(S1, address(0));
        bad[3] = l3(S1, S2, S1);
    }

    function test_aListOfSigners_isRefused_whereverItIsWritten() public {
        assertEq(book.MAX_SIGNERS(), 8);
        address[][4] memory bad = _badLists();
        approveBook(co, book, A, 10);
        uint256 bidId = bidAcrossAs(Y, 10, 2, l1(S1), 600);
        for (uint256 i = 0; i < bad.length; i++) {
            vm.prank(X);
            vm.expectRevert(ChelekBook.BadList.selector);
            book.bidAcross(address(tok), 10, 1, X, bad[i], vm.getBlockTimestamp() + 600);
            if (i != 0) {
                // a subscription that names none is the form with no signers
                vm.prank(X);
                vm.expectRevert(ChelekBook.BadList.selector);
                book.subscribeAcross(address(tok), 100, 1, X, bad[i], now_() + 600);
            }
            vm.prank(A);
            vm.expectRevert(ChelekBook.BadList.selector);
            book.freeze(keccak256("d"), X, 1, bad[i], now_() + 600);
        }
        // the bid's list is the hold's: nothing to write at the sale, and the lock names none
        (bytes32 deal, uint256 freezeId, uint256 lockId) = sellAcrossAs(A, bidId, 1, OUT);
        FreezeV memory f = freezeV(book, freezeId);
        assertEq(f.signers.length, 1);
        assertEq(f.signers[0], S1);
        assertEq(lockV(book, lockId).signers.length, 0);
        assertTrue(deal != bytes32(0));
    }

    function test_eightSigners_isTheMost_andEachSigns() public {
        address[] memory eight = new address[](8);
        uint256[] memory pks = new uint256[](8);
        for (uint256 i = 0; i < 8; i++) {
            (eight[i], pks[i]) = makeAddrAndKey(string(abi.encodePacked("eight ", vm.toString(i))));
        }
        (bytes32 deal, uint256 lockId) = _lockWith(eight);
        bytes[] memory s = receiptOf(pks, deal);
        bytes[] memory seven = new bytes[](7);
        for (uint256 i = 0; i < 7; i++) {
            seven[i] = s[i];
        }
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, seven);
        book.collect(lockId, s);
        (,,,,,,, bool live,) = book.lockOf(lockId);
        assertFalse(live);
    }

    // ---- the deal's name ----

    function test_theDeal_isChainBookAndLock_atEveryLockOfTheBook() public {
        approveBook(co, book, A, 10);
        uint256 bidId = bidAcrossAs(Y, 10, 5, l1(S1), 600);
        (bytes32 d1,, uint256 l1_) = sellAcrossAs(A, bidId, 1, OUT);
        (bytes32 d2, uint256 l2_) = _lockWith(l1(S2));
        (bytes32 d3,, uint256 l3_) = sellAcrossAs(A, bidId, 2, OUT);
        assertEq(l1_, 1);
        assertEq(l2_, 2);
        assertEq(l3_, 3);
        assertEq(d1, specDeal(31337, address(book), 1));
        assertEq(d2, specDeal(31337, address(book), 2));
        assertEq(d3, specDeal(31337, address(book), 3));
        assertEq(lockV(book, 1).deal, d1);
        assertEq(lockV(book, 2).deal, d2);
        assertEq(lockV(book, 3).deal, d3);
        assertTrue(d1 != d2 && d2 != d3 && d1 != d3);
        // a subscription with no signers names its deal the same way
        (bytes32 d4, uint256 l4_) = subscribeAs(X, 12, 4, noSigners(), now_() + 600);
        assertEq(l4_, 4);
        assertEq(d4, specDeal(31337, address(book), 4));
        assertEq(lockV(book, 4).deal, d4);
    }

    function test_theDeal_differsBetweenTwoBooks_andTwoChains() public {
        (bytes32 a1,) = _lockWith(l1(S1));
        vm.prank(X);
        (bytes32 b1,) = book2.subscribeAcross(address(tok), 1000, 1, X, l1(S1), now_() + WINDOW);
        assertEq(b1, specDeal(31337, address(book2), 1));
        assertTrue(a1 != b1, "the same lock number at two books");
        // the same book and the same lock number under another chain id
        uint256 snap = vm.snapshotState();
        vm.chainId(10);
        (bytes32 c1,) = _lockWith(l1(S1));
        vm.revertToState(snap);
        (bytes32 a2,) = _lockWith(l1(S1));
        assertEq(c1, specDeal(10, address(book), 2));
        assertEq(a2, specDeal(31337, address(book), 2));
        assertTrue(c1 != a2, "the same lock number at two chains");
    }

    /// The sale takes no name: a buyer's new bid, sold into after an old
    /// receipt of the same signers is public, waits on a deal no old
    /// receipt names.
    function test_aSellerCannotLockABidUnderANameAlreadyReceipted() public {
        approveBook(co, book, A, 10);
        uint256 first = bidAcrossAs(Y, 10, 1, l1(S1), 600);
        (bytes32 d1, uint256 f1, uint256 lk1) = sellAcrossAs(A, first, 1, OUT);
        bytes[] memory old = r1(k1, d1);
        book.release(f1, old); // the old receipt is now public, and the release paid its lock
        assertEq(tok.balanceOf(OUT), 10);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lk1, old);
        uint256 second = bidAcrossAs(Y, 10, 3, l1(S1), 600);
        (bytes32 d2, uint256 f2, uint256 lk2) = sellAcrossAs(A, second, 3, OUT);
        assertTrue(d2 != d1);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(f2, old);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk2, old);
        // nor can a hold borrow the old name to take what a lock under a new one waits on
        assertEq(co.seatsOf(Y), 1);
        assertEq(tok.balanceOf(OUT), 10);
    }

    // ---- helpers ----

    function _split(bytes memory s) internal pure returns (bytes32 r, bytes32 ss, uint8 v) {
        assembly {
            r := mload(add(s, 32))
            ss := mload(add(s, 64))
            v := byte(0, mload(add(s, 96)))
        }
    }

    /// EIP-2098: the parity folded into the top bit of s.
    function _compact(bytes32 s, uint8 v) internal pure returns (bytes32) {
        return v == 28 ? bytes32(uint256(s) | (uint256(1) << 255)) : s;
    }
}
