// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {MockERC20} from "./MockERC20.sol";

interface IOnMove {
    function onMove() external;
}

/// A token whose transfer out of one watched address calls a hook once:
/// the shape of a token whose administrator can run code inside a transfer.
contract HookToken is MockERC20 {
    address public hook;
    address public watched;

    function setHook(address h, address w) external {
        hook = h;
        watched = w;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        _move(msg.sender, to, value);
        if (hook != address(0) && msg.sender == watched) {
            address h = hook;
            hook = address(0);
            IOnMove(h).onMove();
        }
        return true;
    }
}

/// The only holder of a company, a contract: inside the token's hook it
/// posts a spend of the wallet, affirms it with every seat and executes it.
contract SoleHolder {
    Chelek internal co;
    address internal token;
    uint256 internal take;

    function arm(Chelek c, address t, uint256 amount) external {
        co = c;
        token = t;
        take = amount;
    }

    function act(address to, bytes calldata data) external returns (bytes memory r) {
        bool ok;
        (ok, r) = to.call(data);
        require(ok, "act");
    }

    function onMove() external {
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(co.wallet(), 0, abi.encodeCall(ChelekWallet.pay, (token, address(this), take)));
        uint256 q = co.propose(0, calls, address(0), 0, new Chelek.Issue[](0), keccak256("inside the transfer"));
        co.affirm(q);
        co.executeProposal(q);
    }
}

/// VULN, second round: behaviour outside the threat model or as written,
/// recorded at the informational level.
contract VulnA2Info is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
    }

    /// I-1. A seller writes its own key as the payee of a sale with signers;
    /// the key is replaced at the family's book before the receipt lands
    /// (each step after `sellAcross` is after the replacement). The release
    /// pays the former key, which the thief of that key commands; a refund
    /// of the same lock would have gone to the current key.
    function test_info_saleProceedsGoToTheAddressWritten_afterItsKeyIsReplaced() public {
        address A2 = address(0xA222);
        uint256 until = now_() + 3 days;
        uint256 bidId = bidAcrossAs(Y, P, 5, l1(S1), until);
        vm.prank(A);
        (bytes32 deal, uint256 freezeId,) = book.sellAcross(bidId, 3, A, until - 1);
        handOn(A, A2); // A is a former key from here on
        uint256 a0 = bal(A);
        book.release(freezeId, r1(k1, deal));
        assertEq(bal(A) - a0, 3 * P, "the former key is paid");
        assertEq(bal(A2), 0, "the current key is not");
    }

    /// I-2. A subscription with no signers in a token that runs its
    /// administrator's code inside a transfer. The company's only holder is
    /// that administrator. Inside the book's payment to the wallet, before
    /// the minting executes, it posts a spend of the wallet, affirms it with
    /// every seat (the subscriber holds none yet) and executes it: the price
    /// leaves the wallet, then the subscriber's seats are minted, and the
    /// proposal the book read as the last posted is not the last when the
    /// call ends. With a plain token nothing runs between the payment and
    /// the minting; with signers the subscriber signs once its minting
    /// stands, and no act runs early while it does.
    function test_info_hookTokenInsideTheUnsignedMinting() public {
        SoleHolder h = new SoleHolder();
        HookToken ht = new HookToken();
        CharterValues memory cv = allWeekCharter(keccak256("one holder"));
        cv.holders = new Chelek.Holder[](1);
        cv.holders[0] = Chelek.Holder(address(h), 20);
        Chelek co3 = foundCompany(cv);
        ChelekBook book3 = ChelekBook(bookLogic.open(address(co3)));
        admit(co3, X);
        ht.mint(X, 100 * P);
        vm.prank(X);
        ht.approve(address(book3), type(uint256).max);

        uint256 until = now_() + 3 days;
        uint256 posted = co3.proposalCount() + 1;
        vm.prank(X);
        (bytes32 deal,) = book3.subscribe(address(ht), P, 10, X, until, posted);

        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(address(book3), 0, noteData(deal, noSigners(), until));
        Chelek.Issue[] memory issue = oneIssue(X, address(book3), 10, 0);
        uint256 pid = abi.decode(
            h.act(address(co3), abi.encodeCall(Chelek.propose, (0, calls, address(ht), 0, issue, keccak256("m")))),
            (uint256)
        );
        h.act(address(co3), abi.encodeCall(Chelek.affirm, (pid)));
        h.arm(co3, address(ht), 10 * P);
        ht.setHook(address(h), address(book3));

        book3.mint(pid, noSigs());

        assertEq(co3.seatsOf(X), 10, "the subscriber's seats are minted");
        assertEq(ht.balanceOf(co3.wallet()), 0, "the price is gone from the wallet");
        assertEq(ht.balanceOf(address(h)), 10 * P, "to the holder, by an act the subscriber never read");
        assertEq(co3.proposalCount(), posted + 1, "more proposals than the subscription names");
    }
}
