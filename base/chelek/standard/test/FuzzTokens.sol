// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/// FUZZ seat's tokens: one core with a log of every transfer that touches a
/// watched address (so a handler can audit who paid in and who was paid
/// out), and four faces over it: plain, mute (no return values, an approval
/// only through zero), hook (calls a target back on every transfer) and fee
/// (a toggled one per cent kept from the amount the recipient receives).
abstract contract TokCore {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    uint256 public totalSupply;
    mapping(address => bool) public watched;

    struct Flow {
        address from;
        address to;
        uint256 amount;
    }

    Flow[] internal _flows;

    function flowCount() external view returns (uint256) {
        return _flows.length;
    }

    function flowAt(uint256 i) external view returns (address, address, uint256) {
        Flow storage f = _flows[i];
        return (f.from, f.to, f.amount);
    }

    function watch(address a) external {
        watched[a] = true;
    }

    function mint(address to, uint256 v) external {
        totalSupply += v;
        balanceOf[to] += v;
    }

    function _approveCore(address spender, uint256 v) internal {
        allowance[msg.sender][spender] = v;
    }

    function _received(uint256 v) internal view virtual returns (uint256) {
        return v;
    }

    function _after() internal virtual {}

    function _move(address from, address to, uint256 v) internal {
        require(balanceOf[from] >= v, "balance");
        balanceOf[from] -= v;
        uint256 got = _received(v);
        balanceOf[to] += got;
        totalSupply -= v - got;
        if (watched[from] || watched[to]) _flows.push(Flow(from, to, v));
        _after();
    }

    function _moveFrom(address from, address to, uint256 v) internal {
        uint256 a = allowance[from][msg.sender];
        require(a >= v, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - v;
        _move(from, to, v);
    }
}

contract PlainTok is TokCore {
    function approve(address s, uint256 v) external returns (bool) {
        _approveCore(s, v);
        return true;
    }

    function transfer(address to, uint256 v) external returns (bool) {
        _move(msg.sender, to, v);
        return true;
    }

    function transferFrom(address f, address t, uint256 v) external returns (bool) {
        _moveFrom(f, t, v);
        return true;
    }
}

/// USDT's shape: nothing returned, and no approval from nonzero to nonzero.
contract MuteTok is TokCore {
    function approve(address s, uint256 v) external {
        require(v == 0 || allowance[msg.sender][s] == 0, "through zero");
        _approveCore(s, v);
    }

    function transfer(address to, uint256 v) external {
        _move(msg.sender, to, v);
    }

    function transferFrom(address f, address t, uint256 v) external {
        _moveFrom(f, t, v);
    }
}

/// Calls `target` with `data` after every transfer; any call that lands is recorded.
contract HookTok is PlainTok {
    address public target;
    bytes public data;
    bool public landed;
    uint256 public tries;

    function setHook(address t, bytes calldata d) external {
        target = t;
        data = d;
    }

    function _after() internal override {
        if (target == address(0)) return;
        tries++;
        (bool ok,) = target.call(data);
        if (ok) landed = true;
    }
}

/// Keeps one per cent of what is sent while the fee is on; the sender pays the whole amount.
contract FeeTok is PlainTok {
    bool public feeOn;

    function setFee(bool on) external {
        feeOn = on;
    }

    function _received(uint256 v) internal view override returns (uint256) {
        return feeOn ? v - v / 100 : v;
    }
}
