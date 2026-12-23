// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IERC20, IChelek} from "./interfaces.sol";

/// The attribution ledger: where revenue waits once it is booked to the
/// seats, apart from the company's own address so that no call an
/// executing proposal makes can reach it. One exit: `pay` by the company
/// while its paying phase is raised, which its withdrawals (`withdraw`,
/// `withdrawFor`, `withdrawUpTo`) and the retention's share at a booking
/// alone open. One EIP-1167 proxy per company, created by `found` by
/// CREATE2 from the company's own address under the salt `bytes32(uint256(1))`
/// and bound by `init` in the same transaction.
contract ChelekLedger {
    address internal _company;

    error Bound();
    error NotCompany();
    error NotPaying();
    error TransferFailed();

    function init() external {
        if (_company != address(0)) revert Bound();
        _company = msg.sender;
    }

    function company() external view returns (address) {
        return _company;
    }

    /// The company alone, and only while it pays a holder's withdrawal, never
    /// as a call of an executing proposal: sends `amount` of `token` to `to`,
    /// counted by the balance that left.
    function pay(address token, address to, uint256 amount) external {
        if (msg.sender != _company) revert NotCompany();
        if (!IChelek(_company).paying()) revert NotPaying();
        uint256 before = IERC20(token).balanceOf(address(this));
        (bool ok, bytes memory ret) = token.call(abi.encodeWithSelector(IERC20.transfer.selector, to, amount));
        if (!ok || (ret.length != 0 && !abi.decode(ret, (bool)))) revert TransferFailed();
        if (IERC20(token).balanceOf(address(this)) != before - amount) revert TransferFailed();
    }
}
