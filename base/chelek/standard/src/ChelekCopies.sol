// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// CHELEK's copies book (docs/chelek-standard-v1.md, Chains): where a
/// company that stands on several chains says which company on each other
/// chain is a copy of itself.
///
/// One contract, no proxy, no owner, no upgrade, no value, deployed through
/// the public CREATE2 deployer under keccak256("chelek/1/copies") and so at
/// one address on every chain. A record stands under its caller and under
/// no one else: whoever calls records for itself, and what a record means
/// is the reader's to decide. The reading the standard's clients apply:
/// company X on chain A and company Y on chain B are copies of one another
/// iff this book on A answers copyOf(X, B) == Y and this book on B answers
/// copyOf(Y, A) == X; a record only one side has made is a claim and
/// nothing more.
///
/// Constraints in comments only.
contract ChelekCopies {
    mapping(address => mapping(uint256 => address)) internal _copy;
    mapping(address => uint256[]) internal _chains;
    /// The place of a chain in its company's list, counted from 1.
    mapping(address => mapping(uint256 => uint256)) internal _place;

    event Recorded(address indexed company, uint256 indexed chain, address copy);
    event Struck(address indexed company, uint256 indexed chain, address copy);

    error OwnChain();
    error ZeroCopy();
    error AlreadyRecorded();
    error NotRecorded();

    /// Records, under the caller, `copy` as the caller's copy on `chain`:
    /// another chain than this one, a nonzero address, and no record yet
    /// under the caller for that chain. A copy is replaced by a strike and
    /// a record.
    function record(uint256 chain, address copy) external {
        if (chain == block.chainid) revert OwnChain();
        if (copy == address(0)) revert ZeroCopy();
        if (_copy[msg.sender][chain] != address(0)) revert AlreadyRecorded();
        _copy[msg.sender][chain] = copy;
        uint256[] storage list = _chains[msg.sender];
        list.push(chain);
        _place[msg.sender][chain] = list.length;
        emit Recorded(msg.sender, chain, copy);
    }

    /// Strikes the caller's record for `chain`.
    function strike(uint256 chain) external {
        address copy = _copy[msg.sender][chain];
        if (copy == address(0)) revert NotRecorded();
        delete _copy[msg.sender][chain];
        uint256[] storage list = _chains[msg.sender];
        uint256 place = _place[msg.sender][chain];
        uint256 last = list[list.length - 1];
        if (last != chain) {
            list[place - 1] = last;
            _place[msg.sender][last] = place;
        }
        list.pop();
        delete _place[msg.sender][chain];
        emit Struck(msg.sender, chain, copy);
    }

    /// The copy `company` has recorded for `chain`; zero where it has none.
    function copyOf(address company, uint256 chain) external view returns (address) {
        return _copy[company][chain];
    }

    /// The chains `company` holds a record for, in no promised order.
    function chainsOf(address company) external view returns (uint256[] memory) {
        return _chains[company];
    }
}
