// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IERC20, IChelek, IChelekWallet} from "./interfaces.sol";

/// The company wallet (concept volume, The company wallet): the one place
/// the table's capital waits, and the one address that pulls. Four exits
/// for money and no fifth: `pay` and `allow` by the company alone, as calls
/// of an executing proposal; `pull` by the company alone while it executes
/// a contribution, which draws a holder's share into this wallet; `sweep`
/// by any holder of a seat at the company, read from its registry, which
/// sends the whole balance in a token to the company's ledger and has it
/// booked as revenue. One word and no money: `fund`, by the company alone,
/// tells a table this company holds at that this wallet funds the
/// company there. No owner, no key, no other function moves a wei. Every
/// allowance a holder grants is granted to this wallet, never to the
/// company, so that no call an executing proposal makes can spend one.
///
/// One EIP-1167 proxy per company, created by the company's `found` by
/// CREATE2 under the zero salt from the company's own address, and bound to
/// it by `init` in the same transaction.
contract ChelekWallet {
    address internal _company;

    event Paid(address indexed token, address indexed to, uint256 amount);
    event Pulled(address indexed token, address indexed from, uint256 amount);
    event Allowed(address indexed token, address indexed spender, uint256 amount);
    event Swept(address indexed who, address indexed token, uint256 amount);
    event Funded(address indexed table);

    error Bound();
    error NotCompany();
    error NotPulling();
    error NotHolder();
    error TransferFailed();
    error PullFailed();
    error ApproveFailed();

    /// Binds the wallet to its creator; once.
    function init() external {
        if (_company != address(0)) revert Bound();
        _company = msg.sender;
    }

    function company() external view returns (address) {
        return _company;
    }

    /// The company alone, executing a passed proposal: sends `amount` of
    /// `token` to `to`, counted by the balance that left.
    function pay(address token, address to, uint256 amount) external {
        if (msg.sender != _company) revert NotCompany();
        _transferOrRevert(token, to, amount);
        emit Paid(token, to, amount);
    }

    /// The company alone, and only while it executes a contribution's
    /// pulls: draws `amount` of `token` from `from` against the allowance
    /// `from` granted this wallet, counted by the balance that arrived.
    function pull(address token, address from, uint256 amount) external {
        if (msg.sender != _company) revert NotCompany();
        if (!IChelek(_company).pulling()) revert NotPulling();
        uint256 before = IERC20(token).balanceOf(address(this));
        (bool ok, bytes memory ret) =
            token.call(abi.encodeWithSelector(IERC20.transferFrom.selector, from, address(this), amount));
        if (!ok || (ret.length != 0 && !abi.decode(ret, (bool)))) revert PullFailed();
        if (IERC20(token).balanceOf(address(this)) != before + amount) revert PullFailed();
        emit Pulled(token, from, amount);
    }

    /// The company alone, by a structural act: gives the wallet of a table at
    /// which the company holds a seat the allowance a contribution there
    /// will pull against. The spender is whoever the majority named: an
    /// allowance given away is a spend given away, which a silent act can
    /// do already, so no credential stands between a majority and its
    /// choice, and a table of any generation may be named. A zero amount
    /// revokes.
    function allow(address token, address spender, uint256 amount) external {
        if (msg.sender != _company) revert NotCompany();
        (bool ok, bytes memory ret) = token.call(abi.encodeWithSelector(IERC20.approve.selector, spender, amount));
        if (!ok || (ret.length != 0 && !abi.decode(ret, (bool)))) revert ApproveFailed();
        emit Allowed(token, spender, amount);
    }

    /// The company alone, as a call of an executing proposal: this wallet's
    /// word at `table` that it funds the company there, the second half of
    /// the binding the company made there by `bindWallet`. Moves nothing;
    /// what a contribution there pulls is bounded by `allow`.
    function fund(address table) external {
        if (msg.sender != _company) revert NotCompany();
        IChelek(table).acceptFunding(_company);
        emit Funded(table);
    }

    /// Any holder of a seat at the company: the whole balance in `token`
    /// goes to the company's ledger and is booked as revenue, the retention
    /// not applying to what a sweep brings home.
    function sweep(address token) external {
        if (!IChelek(_company).holds(msg.sender)) revert NotHolder();
        uint256 bal = IERC20(token).balanceOf(address(this));
        if (bal != 0) _transferOrRevert(token, IChelek(_company).ledger(), bal);
        IChelek(_company).book(token);
        emit Swept(msg.sender, token, bal);
    }

    function _transferOrRevert(address token, address to, uint256 v) internal {
        uint256 before = IERC20(token).balanceOf(address(this));
        (bool ok, bytes memory ret) = token.call(abi.encodeWithSelector(IERC20.transfer.selector, to, v));
        if (!ok || (ret.length != 0 && !abi.decode(ret, (bool)))) revert TransferFailed();
        if (IERC20(token).balanceOf(address(this)) != before - v) revert TransferFailed();
    }
}
