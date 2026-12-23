// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

interface IERC20 {
    function balanceOf(address) external view returns (uint256);
    function transfer(address to, uint256 value) external returns (bool);
    function transferFrom(address from, address to, uint256 value) external returns (bool);
    function approve(address spender, uint256 value) external returns (bool);
}

/// The face of a company another contract reads: whether an address holds
/// a seat (the upstream objection's credential, the wallet's sweep right),
/// the objection itself, the booking poke the wallet sends after a sweep,
/// the phases the organs check before they move money, the ledger a sweep
/// sends to, and the word a wallet gives that it funds a holder. No
/// contract of the standard asks another what code it runs: any
/// generation holds at any generation.
interface IChelek {
    function holds(address who) external view returns (bool);
    function object(uint256 id) external;
    function book(address token) external;
    function pulling() external view returns (bool);
    function paying() external view returns (bool);
    function ledger() external view returns (address);
    function acceptFunding(address holder) external;
    function approveSeats(address operator, uint256 n) external;
    function seatAllowance(address holder, address operator) external view returns (uint256);
    function transferSeatsFrom(address from, address to, uint256 n) external;
}

/// The wallet's face toward its company and the tables above.
interface IChelekWallet {
    function init() external;
    function pay(address token, address to, uint256 amount) external;
    function pull(address token, address from, uint256 amount) external;
    function allow(address token, address spender, uint256 amount) external;
    function fund(address table) external;
    function sweep(address token) external;
    function company() external view returns (address);
}

/// The ledger's face: attributed revenue leaves it by the company's order alone.
interface IChelekLedger {
    function init() external;
    function pay(address token, address to, uint256 amount) external;
    function company() external view returns (address);
}
