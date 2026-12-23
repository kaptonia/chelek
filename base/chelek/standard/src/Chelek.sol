// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IERC20, IChelek, IChelekWallet, IChelekLedger} from "./interfaces.sol";
import {ChelekWallet} from "./ChelekWallet.sol";
import {ChelekLedger} from "./ChelekLedger.sol";
import {ChelekClock} from "./ChelekClock.sol";

/// CHELEK, the company contract standard (concept volume,
/// docs/company-contract.md; the two document laws chelek.charter/1 and
/// chelek.proposal/1; the map docs/chelek-standard-v1.md).
///
/// Three immutable logic contracts; one EIP-1167 minimal proxy per company,
/// deployed by anyone through the public CREATE2 deployer at the address the
/// charter determines (charter/1 s6), founded once by `found`; a wallet
/// proxy and a ledger proxy per company, created by `found`. No owner, no
/// upgrade, no pause, no allow-list, no selfdestruct, no privileged address
/// anywhere; the only authority is a seat, and the only act is a proposal
/// the whole table let pass. The company's own address holds nothing and
/// receives nothing: revenue lands at the ledger and is booked there, capital
/// waits in the wallet, and every pull is the wallet's, so that no call an
/// executing proposal makes can reach a wei that is anyone's.
///
/// Constraints in comments only. Section numbers refer to the charter law
/// (charter/1) and the proposal law (proposal/1); prose passages to the
/// concept volume.
contract Chelek is IChelek {
    // ------------------------------------------------------------------
    // constants
    // ------------------------------------------------------------------

    /// The public keyless CREATE2 deployer (charter/1 s1).
    address internal constant DEPLOYER = 0x4e59b44847b379578588920cA78FbF26c0B4956C;
    uint256 internal constant WEEK = 10080;
    /// The per-seat accumulator's scale: an arrival of at most 2^96 over at
    /// least one seat, summed over fewer than 2^40 bookings, times a seat
    /// count under 2^64, stays under 2^256.
    uint256 internal constant SCALE = 1 << 40;
    uint256 internal constant MAX_ARRIVAL = 1 << 96;
    uint256 internal constant MAX_SEATS = (1 << 64) - 1;
    /// A schedule's window is an integer of the charter's universe (charter/1 s4).
    uint256 internal constant MAX_WINDOW = (1 << 53) - 1;
    /// The family's succession book: the same address on every chain it stands on.
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;

    // charter/1 s6.1
    bytes32 internal constant TH_HOLDER = keccak256("Holder(address holder,uint256 seats)");
    bytes32 internal constant TH_FOUNDING = keccak256(
        "Founding(uint256 chain,bytes32 charterHash,uint256 seats,uint256 window,uint256 offset,uint256[40] mask,Holder[] holders)Holder(address holder,uint256 seats)"
    );
    // proposal/1 s4.1
    bytes32 internal constant TH_CALL = keccak256("Call(address to,uint256 value,bytes data)");
    bytes32 internal constant TH_ISSUE = keccak256("Issue(address holder,address payer,uint256 seats,uint256 amount)");
    bytes32 internal constant TH_PROPOSAL = keccak256(
        "Proposal(uint256 chain,uint256 window,Call[] calls,address token,uint256 share,Issue[] issue)Call(address to,uint256 value,bytes data)Issue(address holder,address payer,uint256 seats,uint256 amount)"
    );

    // proxy initcode (charter/1 s1): 0x3d602d80600a3d3981f3363d3d373d3d3d363d73 || LOGIC || 0x5af43d82803e903d91602b57fd5bf3
    bytes10 internal constant INIT_PREFIX = 0x3d602d80600a3d3981f3;
    bytes10 internal constant RUNTIME_PREFIX = 0x363d3d373d3d3d363d73;
    bytes15 internal constant RUNTIME_SUFFIX = 0x5af43d82803e903d91602b57fd5bf3;

    /// The logic's own address.
    address public immutable LOGIC;
    bytes32 internal immutable PROXY_INITCODE_HASH;
    /// keccak256 of the company proxy's runtime code: the standard's identity.
    bytes32 public immutable PROXY_CODEHASH;
    /// The wallet logic, deployed through the same deployer under keccak256("chelek/1/wallet").
    address public immutable WALLET_LOGIC;
    /// keccak256 of the wallet proxy's runtime code.
    bytes32 public immutable WALLET_CODEHASH;
    /// The ledger logic, deployed through the same deployer under keccak256("chelek/1/ledger").
    address public immutable LEDGER_LOGIC;
    /// keccak256 of the ledger proxy's runtime code.
    bytes32 public immutable LEDGER_CODEHASH;
    /// The schedule's calculator (ChelekClock), deployed through the same deployer under keccak256("chelek/1/clock").
    address internal immutable CLOCK;

    // ------------------------------------------------------------------
    // types
    // ------------------------------------------------------------------

    struct Holder {
        address holder;
        uint256 seats;
    }

    struct Call {
        address to;
        uint256 value;
        bytes data;
    }

    struct Issue {
        address holder;
        address payer;
        uint256 seats;
        uint256 amount;
    }

    enum State {
        Pending,
        Executed,
        Objected,
        Final
    }

    struct Proposal {
        address proposer;
        uint32 managerEpoch; // nonzero iff posted by a manager: the epoch of the appointment
        State state;
        bool structural;
        uint256 deadline;
        uint256 expiry;
        uint256 window;
        bytes32 digest;
        bytes32 fileHash;
        address token;
        uint256 share;
        uint256 seatsAtPosting;
        Call[] calls;
        Issue[] issue;
        address[] affirmers;
        mapping(address => bool) affirmed;
    }

    struct Manager {
        bool active;
        uint32 epoch;
        string[] tags;
    }

    /// A holder's seats from a clock tick on.
    struct Checkpoint {
        uint64 clock;
        uint192 seats;
    }

    /// A booking of a token: the running sum of per-seat increments up to it.
    struct Booking {
        uint64 clock;
        uint256 cum;
    }

    // ------------------------------------------------------------------
    // storage (one proxy = one company)
    // ------------------------------------------------------------------

    uint256 internal _entered;
    /// 1 while the wallet's pulls of a contribution run; 0 otherwise.
    uint256 internal _pulling;
    /// 1 while the ledger pays a withdrawal or the retention's share; 0 otherwise.
    uint256 internal _paying;

    // the charter's founding values and the current schedule (charter/1 s3, s4)
    bytes32 internal _charterHash;
    bytes32 internal _salt;
    uint256 internal _window;
    uint256 internal _offset;
    uint256[40] internal _mask;
    uint256 internal _watched;
    address internal _wallet;
    address internal _ledger;
    address internal _successor;

    // the registry
    uint256 internal _seatCount;
    mapping(address => uint256) internal _seats;
    address[] internal _holders;
    mapping(address => uint256) internal _holderIndex; // 1-based
    mapping(address => address) internal _funding; // holder -> the wallet named
    mapping(address => address) internal _fundsFor; // wallet -> the holder it accepted
    mapping(address => address) internal _payout;

    // attribution (concept volume, The flow): seats by checkpoint, bookings by running sum
    uint64 internal _clock;
    mapping(address => Checkpoint[]) internal _seatHistory;
    mapping(address => Booking[]) internal _bookings; // per token
    mapping(address => mapping(address => uint64)) internal _claimedAt; // holder, token -> clock
    mapping(address => uint256) internal _owed; // per token: booked to the ledger and unwithdrawn

    /// The retention, a rule per token: a cap is a quantity of one token.
    struct Retention {
        uint16 bps;
        uint32 period;
        uint64 periodStart;
        uint256 cap;
        uint256 retained;
    }

    mapping(address => Retention) internal _retention;

    Proposal[] internal _proposals;
    mapping(address => Manager) internal _managers;
    /// proposal id -> payer -> the payer's own word for that issue
    mapping(uint256 => mapping(address => bool)) internal _issueConsent;
    mapping(address => mapping(address => uint256)) internal _seatAllowance; // holder, operator -> seats
    /// id + 1 of the finalized issue that stands unexecuted; 0 where none.
    uint256 internal _standing;
    mapping(address => mapping(address => uint256)) internal _heldBy; // holder, operator -> seats on hold
    mapping(address => uint256) internal _held; // holder -> seats on hold

    // ------------------------------------------------------------------
    // events
    // ------------------------------------------------------------------

    event Founded(
        bytes32 indexed charterHash, uint256 seats, uint256 window, uint256 offset, address wallet, address ledger
    );
    event Proposed(
        uint256 indexed id,
        address indexed proposer,
        bytes32 digest,
        bytes32 fileHash,
        uint256 deadline,
        uint256 expiry,
        bool structural
    );
    event Objected(uint256 indexed id, address indexed by);
    event Finalized(uint256 indexed id);
    event Affirmed(uint256 indexed id, address indexed by);
    event Executed(uint256 indexed id, address indexed by);
    event Booked(address indexed token, uint256 attributed, uint256 retained);
    event Withdrawn(address indexed holder, address indexed token, address to, uint256 amount);
    event Transferred(address indexed from, address indexed to, uint256 seats);
    event SeatsApproved(address indexed holder, address indexed operator, uint256 seats);
    event SeatsHeld(address indexed holder, address indexed operator, uint256 seats);
    event Minted(address indexed holder, uint256 seats, address payer, uint256 amount);
    event Bound(address indexed holder, address funding, address payout);
    event FundingAccepted(address indexed wallet, address indexed holder);
    event ScheduleSet(uint256 window, uint256 offset);
    event IssueConsented(uint256 indexed id, address indexed payer);
    event SuccessorSet(address indexed successor);
    event Appointed(address indexed manager, uint32 epoch, string[] tags);
    event Dismissed(address indexed manager, address indexed by);
    event RetentionSet(address indexed token, uint16 bps, uint256 cap, uint32 period);
    event Rescued(address indexed token, uint256 amount);

    // ------------------------------------------------------------------
    // errors
    // ------------------------------------------------------------------

    error Reentered();
    error AlreadyFounded();
    error NotFounded();
    error WrongAddress();
    error BadWindow();
    error BadOffset();
    error BadMask();
    error BadHolders();
    error NotHolder();
    error NotPoster();
    error NotSelf();
    error ManagerStructural();
    error BadProposal();
    error BadCall();
    error BadIssue();
    error NoProposal();
    error NotPending();
    error BeforeDeadline();
    error AfterExpiry();
    error NoMajority();
    error ManagerGone();
    error AlreadyAffirmed();
    error CallFailed(uint256 index, bytes reason);
    error PullFailed();
    error TransferFailed();
    error ZeroAddress();
    error SuccessorSet_();
    error BadRetention();
    error BadSeats();
    error OrganFailed();
    error SeatsChanged();
    error NotPayer();
    error SeatsNotApproved();
    error NotCurrent();
    error Closed();
    error AfterDeadline();
    error Held();

    modifier nonReentrant() {
        if (_entered != 0) revert Reentered();
        _entered = 1;
        _;
        _entered = 0;
    }

    modifier founded() {
        if (_seatCount == 0) revert NotFounded();
        _;
    }

    /// The key that acts for `a`: the succession book's `current(a)`, and
    /// `a` itself on a chain where the book does not stand or does not answer.
    function _current(address a) internal view returns (address) {
        return _ask(0xdc9d067b, a);
    }

    /// The root of `a`'s record, the book's `root(a)`: what an appointment
    /// is kept under, so that it follows the record from key to key.
    function _root(address a) internal view returns (address) {
        return _ask(0x6e5ac882, a);
    }

    function _ask(bytes4 sel, address a) internal view returns (address) {
        (bool ok, bytes memory ret) = SUCCESSION.staticcall(abi.encodeWithSelector(sel, a));
        if (!ok || ret.length != 32) return a;
        return address(uint160(uint256(bytes32(ret))));
    }

    /// Every entry that reads its caller admits a current key alone.
    function _acting() internal view {
        if (_current(msg.sender) != msg.sender) revert NotCurrent();
    }

    // ------------------------------------------------------------------
    // construction
    // ------------------------------------------------------------------

    constructor() {
        LOGIC = address(this);
        bytes memory runtime = abi.encodePacked(RUNTIME_PREFIX, address(this), RUNTIME_SUFFIX);
        PROXY_CODEHASH = keccak256(runtime);
        PROXY_INITCODE_HASH = keccak256(abi.encodePacked(INIT_PREFIX, runtime));
        address wl = _create2(DEPLOYER, keccak256("chelek/1/wallet"), keccak256(type(ChelekWallet).creationCode));
        WALLET_LOGIC = wl;
        WALLET_CODEHASH = keccak256(abi.encodePacked(RUNTIME_PREFIX, wl, RUNTIME_SUFFIX));
        address ll = _create2(DEPLOYER, keccak256("chelek/1/ledger"), keccak256(type(ChelekLedger).creationCode));
        LEDGER_LOGIC = ll;
        LEDGER_CODEHASH = keccak256(abi.encodePacked(RUNTIME_PREFIX, ll, RUNTIME_SUFFIX));
        CLOCK = _create2(DEPLOYER, keccak256("chelek/1/clock"), keccak256(type(ChelekClock).creationCode));
    }

    // ------------------------------------------------------------------
    // founding (charter/1 s3, s6)
    // ------------------------------------------------------------------

    /// Founds the company at this proxy from the charter's values: proves the
    /// address from the founding digest under this chain's id, stores the
    /// schedule, seeds the registry, creates the wallet and the ledger. Once.
    function found(
        bytes32 charterHash_,
        uint256 seats,
        uint256 window_,
        uint256 offset_,
        uint256[40] calldata mask_,
        Holder[] calldata holders_
    ) external nonReentrant {
        if (_seatCount != 0) revert AlreadyFounded();
        if (WALLET_LOGIC.code.length == 0 || LEDGER_LOGIC.code.length == 0) revert OrganFailed();
        if (holders_.length == 0 || seats == 0 || seats > MAX_SEATS) revert BadHolders();
        bytes32 hs;
        {
            bytes memory hb;
            uint256 sum;
            for (uint256 i = 0; i < holders_.length; i++) {
                address h = holders_[i].holder;
                uint256 n = holders_[i].seats;
                if (h == address(0) || n == 0) revert BadHolders();
                for (uint256 j = 0; j < i; j++) {
                    if (holders_[j].holder == h) revert BadHolders();
                }
                sum += n;
                hb = abi.encodePacked(hb, keccak256(abi.encodePacked(TH_HOLDER, uint256(uint160(h)), n)));
            }
            if (sum != seats) revert BadHolders();
            hs = keccak256(hb);
        }
        // charter/1 s6.1: the founding digest under this chain's id is the salt; s6.2: the address proves the charter
        bytes32 salt = keccak256(
            abi.encodePacked(
                TH_FOUNDING,
                block.chainid,
                charterHash_,
                seats,
                window_,
                offset_,
                keccak256(abi.encodePacked(mask_)),
                hs
            )
        );
        if (address(this) != _create2(DEPLOYER, salt, PROXY_INITCODE_HASH)) revert WrongAddress();
        _charterHash = charterHash_;
        _salt = salt;
        _setSchedule(window_, offset_, mask_);
        for (uint256 i = 0; i < holders_.length; i++) {
            address h = holders_[i].holder;
            if (h == address(this)) revert BadHolders();
            _seats[h] = holders_[i].seats;
            _holders.push(h);
            _holderIndex[h] = _holders.length;
            _checkpoint(h);
        }
        _seatCount = seats;
        // the two organs (charter/1 s6.2): CREATE2 from this address, the wallet under the zero salt
        address w = _organ(WALLET_LOGIC, bytes32(0));
        IChelekWallet(w).init();
        if (IChelekWallet(w).company() != address(this)) revert OrganFailed();
        _wallet = w;
        address l = _organ(LEDGER_LOGIC, bytes32(uint256(1)));
        IChelekLedger(l).init();
        if (IChelekLedger(l).company() != address(this)) revert OrganFailed();
        _ledger = l;
        emit Founded(charterHash_, seats, window_, offset_, w, l);
    }

    function _organ(address impl, bytes32 salt) internal returns (address a) {
        bytes memory init = abi.encodePacked(INIT_PREFIX, RUNTIME_PREFIX, impl, RUNTIME_SUFFIX);
        assembly {
            a := create2(0, add(init, 0x20), mload(init), salt)
        }
        if (a == address(0)) revert OrganFailed();
    }

    // ------------------------------------------------------------------
    // the schedule and the walk (charter/1 s4, s5)
    // ------------------------------------------------------------------

    function _setSchedule(uint256 window_, uint256 offset_, uint256[40] calldata mask_) internal {
        if (window_ == 0 || window_ > MAX_WINDOW) revert BadWindow();
        if (offset_ >= WEEK) revert BadOffset();
        if (mask_[39] >> 96 != 0) revert BadMask();
        for (uint256 k = 0; k < 40; k++) {
            _mask[k] = mask_[k];
        }
        uint256 watched = _calc(abi.encodeCall(ChelekClock.count, (mask_)));
        if (watched == 0) revert BadMask();
        _window = window_;
        _offset = offset_;
        _watched = watched;
        emit ScheduleSet(window_, offset_);
    }

    function _loadMask() internal view returns (uint256[40] memory m) {
        for (uint256 k = 0; k < 40; k++) {
            m[k] = _mask[k];
        }
    }

    /// charter/1 s5.2: the least T with A(t, T) = w, asked of the calculator over the current schedule.
    function _walk(uint256 t, uint256 w) internal view returns (uint256) {
        return _calc(abi.encodeCall(ChelekClock.walk, (_loadMask(), _offset, _watched, t, w)));
    }

    /// The schedule's arithmetic stands apart, at the calculator: one static
    /// call, and no company where the calculator does not stand.
    function _calc(bytes memory data) internal view returns (uint256) {
        (bool ok, bytes memory ret) = CLOCK.staticcall(data);
        if (!ok || ret.length != 32) revert OrganFailed();
        return uint256(bytes32(ret));
    }

    /// charter/1 s5.5: the greatest span over the starts of unwatched minutes
    /// whose predecessor is watched; w where every minute is watched.
    /// Computed on demand by one pass over the watched minutes by rank and
    /// stored nowhere, since nothing on the chain reads it: a founding and a
    /// schedule change cost at most about 1.5 M whatever the mask, and the pass costs
    /// about 1.6k gas per watched minute, under 17 M for any mask.
    function _calendarBound(uint256 w) internal view returns (uint256) {
        if (_watched == WEEK) return w;
        return _calc(abi.encodeCall(ChelekClock.bound, (_loadMask(), _watched, w)));
    }

    // ------------------------------------------------------------------
    // proposals (proposal/1; concept volume, Governance)
    // ------------------------------------------------------------------

    /// A holder's or an appointed manager's act. `window_` is the file's own
    /// window, zero where the file names none; the digest is computed over
    /// the arguments and this chain's id exactly as proposal/1 s4.1 computes
    /// it over the file.
    function propose(
        uint256 window_,
        Call[] calldata calls,
        address token,
        uint256 share,
        Issue[] calldata issue,
        bytes32 fileHash
    ) external founded nonReentrant returns (uint256 id) {
        _acting();
        if (_successor != address(0)) revert Closed();
        uint32 epoch;
        if (_seats[msg.sender] == 0) {
            Manager storage m = _managers[_root(msg.sender)];
            if (!m.active) revert NotPoster();
            epoch = m.epoch;
        }
        uint256 effective = window_ == 0 ? _window : window_;
        if (effective < _window || effective > MAX_WINDOW) revert BadWindow();
        // proposal/1 s3.3's relations, decided here as the file law decides them
        if (token == address(0) && (share != 0 || issue.length != 0)) revert BadProposal();
        if (token != address(0) && share == 0 && issue.length == 0) revert BadProposal();
        if (calls.length == 0 && token == address(0)) revert BadProposal();
        bool structural = issue.length != 0;
        bytes memory ch;
        for (uint256 i = 0; i < calls.length; i++) {
            if (calls[i].to == address(0)) revert BadCall();
            bytes calldata d = calls[i].data;
            if (d.length >= 4 && _isStructural(bytes4(d[:4]))) structural = true;
            ch = abi.encodePacked(
                ch, keccak256(abi.encodePacked(TH_CALL, uint256(uint160(calls[i].to)), calls[i].value, keccak256(d)))
            );
        }
        bytes memory ih;
        for (uint256 i = 0; i < issue.length; i++) {
            Issue calldata e = issue[i];
            if (e.holder == address(0) || e.payer == address(0) || e.seats == 0) revert BadIssue();
            for (uint256 j = 0; j < i; j++) {
                if (issue[j].holder == e.holder) revert BadIssue();
            }
            ih = abi.encodePacked(
                ih,
                keccak256(
                    abi.encodePacked(TH_ISSUE, uint256(uint160(e.holder)), uint256(uint160(e.payer)), e.seats, e.amount)
                )
            );
        }
        if (structural && epoch != 0) revert ManagerStructural();
        bytes32 digest = keccak256(
            abi.encodePacked(
                TH_PROPOSAL, block.chainid, window_, keccak256(ch), uint256(uint160(token)), share, keccak256(ih)
            )
        );
        id = _proposals.length;
        Proposal storage p = _proposals.push();
        p.proposer = msg.sender;
        p.managerEpoch = epoch;
        p.structural = structural;
        p.window = effective;
        uint256 dl = _walk(block.timestamp, effective);
        p.deadline = dl;
        p.expiry = _walk(dl, effective);
        p.digest = digest;
        p.fileHash = fileHash;
        p.token = token;
        p.share = share;
        p.seatsAtPosting = _seatCount;
        for (uint256 i = 0; i < calls.length; i++) {
            p.calls.push(calls[i]);
        }
        for (uint256 i = 0; i < issue.length; i++) {
            p.issue.push(issue[i]);
        }
        emit Proposed(id, msg.sender, digest, fileHash, p.deadline, p.expiry, structural);
    }

    /// proposal/1 s4.2: the thirteen structural selectors. The last four
    /// are the succession book's `declare(address)` and `accede(address)`
    /// and the copies book's `record(uint256,address)` and `strike(uint256)`.
    function _isStructural(bytes4 s) internal pure returns (bool) {
        return s == this.setSchedule.selector || s == this.setSuccessor.selector || s == this.appoint.selector
            || s == this.affirm.selector || s == this.transferSeats.selector || s == this.approveSeats.selector
            || s == this.bindWallet.selector
            || s == this.setRetention.selector || s == IChelekWallet.allow.selector
            || s == 0xa8788022 || s == 0x2e3eadf8 || s == 0x83ac0c57 || s == 0x4674dce3;
    }

    /// One objection kills, inside the window: from the deadline second on none is admitted.
    function object(uint256 id) external founded nonReentrant {
        _acting();
        if (_seats[msg.sender] == 0) revert NotHolder();
        Proposal storage p = _proposal(id);
        if (p.state != State.Pending) revert NotPending();
        if (block.timestamp >= p.deadline) revert AfterDeadline();
        p.state = State.Objected;
        emit Objected(id, msg.sender);
    }

    /// The veto comes down direct (concept volume, The company wallet): a
    /// natural holder below this table, however many companies stand
    /// between, objects at `upper` in this company's name. `path` runs from
    /// this company's registry down to the caller: path[0] holds a seat
    /// here, path[i+1] holds a seat at path[i], and the caller holds a seat
    /// at the last element (or here, where the path is empty). Each link is
    /// read from that element's own registry by `holds` and nothing else:
    /// no element and not `upper` is asked what code it runs, so a chain
    /// crosses generations of the standard. An element that answers no
    /// `holds` is no link; a seat holder that lets strangers speak through
    /// it gives away a veto it already has.
    function objectUpstream(address upper, uint256 id, address[] calldata path) external founded nonReentrant {
        _acting();
        address at = address(this);
        for (uint256 i = 0; i < path.length; i++) {
            if (!_holdsAt(at, path[i])) revert NotHolder();
            at = path[i];
        }
        if (!_holdsAt(at, msg.sender)) revert NotHolder();
        IChelek(upper).object(id);
    }

    function _holdsAt(address company_, address who) internal view returns (bool) {
        if (company_ == address(this)) return _seats[who] != 0;
        (bool ok, bytes memory ret) = company_.staticcall(abi.encodeWithSelector(IChelek.holds.selector, who));
        return ok && ret.length == 32 && abi.decode(ret, (bool));
    }

    /// Open on every proposal; counted at execution by the seats the affirmer holds then.
    function affirm(uint256 id) external founded nonReentrant {
        _acting();
        if (_seats[msg.sender] == 0) revert NotHolder();
        Proposal storage p = _proposal(id);
        if (p.state != State.Pending) revert NotPending();
        if (p.affirmed[msg.sender]) revert AlreadyAffirmed();
        p.affirmed[msg.sender] = true;
        p.affirmers.push(msg.sender);
        emit Affirmed(id, msg.sender);
    }

    function _affirmedSeats(Proposal storage p) internal view returns (uint256 n) {
        for (uint256 i = 0; i < p.affirmers.length; i++) {
            n += _seats[p.affirmers[i]];
        }
    }

    /// Passage is execution: refused before the deadline unless every seat
    /// has affirmed, after the expiry, on an objection, without a majority
    /// on a structural act, and for a manager's act after the dismissal;
    /// the token of every `pay` the wallet is ordered to make is booked,
    /// the wallet pulls the contribution, the seats are minted, the calls
    /// are performed as the company, all or none.
    function executeProposal(uint256 id) external founded nonReentrant {
        // a vessel that has named its successor performs no further act:
        // what arrives there is its holders' to claim, and nothing leaves otherwise
        if (_successor != address(0)) revert Closed();
        Proposal storage p = _proposal(id);
        State st = p.state;
        if (st != State.Pending && st != State.Final) revert NotPending();
        if (block.timestamp > p.expiry) revert AfterExpiry();
        bool waiting = _waiting();
        if (st == State.Pending) {
            // unanimity completes consent on any clock, except while a
            // finalized issue stands: then every act waits out its window
            bool early = block.timestamp < p.deadline;
            uint256 aff = early || p.structural ? _affirmedSeats(p) : 0;
            if (early && (waiting || aff != _seatCount)) revert BeforeDeadline();
            _passed(p, aff);
        }
        if (p.issue.length != 0) {
            // the seat count stands still under a finalized issue
            if (_standing == id + 1) _standing = 0;
            else if (waiting) revert Held();
        }
        p.state = State.Executed;
        // a spend books first: what arrived at the ledger in the token of a
        // `pay` is booked before any call runs, so that the retention's share
        // stands in the wallet the spend draws on and the rest is the seats'
        for (uint256 i = 0; i < p.calls.length; i++) {
            Call storage c = p.calls[i];
            if (c.to != _wallet || c.data.length < 36) continue;
            bytes memory d = c.data;
            uint256 first;
            assembly {
                first := mload(add(d, 36))
            }
            if (bytes4(d) == IChelekWallet.pay.selector) _book(address(uint160(first)), false);
        }
        if (p.token != address(0)) {
            _pulling = 1;
            if (p.share != 0) {
                uint256 n = _holders.length;
                for (uint256 i = 0; i < n; i++) {
                    address h = _holders[i];
                    address f = _funding[h];
                    if (f == address(0) || !_accepted(f, h)) revert PullFailed();
                    IChelekWallet(_wallet).pull(p.token, f, p.share * _seats[h]);
                }
            }
            // a priced issue is a price against the table it was offered on,
            // and its payer decides when it is paid: a seat count changed since
            // the posting voids the word, and the act is fired by the payer of
            // every priced issue in it (so a priced act has one payer), who has
            // read the table's seats and capital in the same transaction; the
            // gate reads the proposal, never who has spoken
            bool gated;
            for (uint256 i = 0; i < p.issue.length; i++) {
                Issue storage g = p.issue[i];
                if (g.amount != 0 || g.payer != g.holder) {
                    if (_seatCount != p.seatsAtPosting) revert SeatsChanged();
                    if (g.payer != msg.sender) revert NotPayer();
                    gated = true;
                }
            }
            if (gated) _acting();
            for (uint256 i = 0; i < p.issue.length; i++) {
                Issue storage e = p.issue[i];
                if (e.amount != 0) {
                    if (!_issueConsent[id][e.payer]) revert PullFailed();
                    IChelekWallet(_wallet).pull(p.token, e.payer, e.amount);
                }
                _mint(e.holder, e.seats);
                emit Minted(e.holder, e.seats, e.payer, e.amount);
            }
            _pulling = 0;
        }
        for (uint256 i = 0; i < p.calls.length; i++) {
            Call storage c = p.calls[i];
            (bool ok, bytes memory ret) = c.to.call{value: c.value}(c.data);
            if (!ok) revert CallFailed(i, ret);
        }
        emit Executed(id, msg.sender);
    }

    /// Passage without execution, by anyone from the deadline second to the
    /// expiry: the checks of passage are made once and never again, so that
    /// what the seats do afterwards unmakes nothing. A finalized issue
    /// stands alone: no other issue is finalized or minted, and no act runs
    /// ahead of its window, until it is executed or its expiry has passed.
    function finalize(uint256 id) external founded nonReentrant {
        Proposal storage p = _proposal(id);
        if (p.state != State.Pending) revert NotPending();
        if (block.timestamp < p.deadline) revert BeforeDeadline();
        if (block.timestamp > p.expiry) revert AfterExpiry();
        _passed(p, p.structural ? _affirmedSeats(p) : 0);
        if (p.issue.length != 0) {
            // a finalized issue is one that will mint: the table it was posted against still stands
            if (_seatCount != p.seatsAtPosting) revert SeatsChanged();
            if (_waiting()) revert Held();
            _standing = id + 1;
        }
        p.state = State.Final;
        emit Finalized(id);
    }

    function _passed(Proposal storage p, uint256 aff) internal view {
        if (p.structural && 2 * aff <= _seatCount) revert NoMajority();
        if (p.managerEpoch != 0) {
            Manager storage m = _managers[_root(p.proposer)];
            if (!m.active || m.epoch != p.managerEpoch) revert ManagerGone();
        }
    }

    /// Whether a finalized issue stands unexecuted inside its execution window.
    function _waiting() internal view returns (bool) {
        uint256 h = _standing;
        return h != 0 && block.timestamp <= _proposals[h - 1].expiry;
    }

    /// The payer's own word for an issue: a payment named in a pending
    /// proposal's issue is pulled from `msg.sender` only once it has said so
    /// for that proposal, so that no majority names a wallet not theirs or
    /// sets a price its owner did not accept. An issue writes no binding; a
    /// new holder binds as any holder does.
    function consentIssue(uint256 id) external founded nonReentrant {
        _acting();
        Proposal storage p = _proposal(id);
        if (p.state != State.Pending && p.state != State.Final) revert NotPending();
        _issueConsent[id][msg.sender] = true;
        emit IssueConsented(id, msg.sender);
    }

    /// Whether wallet `f` funds holder `h`: its own word by `acceptFunding`,
    /// a company's wallet speaking it through the wallet's `fund`.
    function _accepted(address f, address h) internal view returns (bool) {
        return _fundsFor[f] == h;
    }

    /// The wallet reads this before it pulls (IChelek).
    function pulling() external view returns (bool) {
        return _pulling == 1;
    }

    /// The ledger reads this before it pays (IChelek).
    function paying() external view returns (bool) {
        return _paying == 1;
    }

    function _proposal(uint256 id) internal view returns (Proposal storage) {
        if (id >= _proposals.length) revert NoProposal();
        return _proposals[id];
    }

    // ------------------------------------------------------------------
    // structural acts: the company calling itself from an executing proposal
    // ------------------------------------------------------------------

    modifier onlySelf() {
        if (msg.sender != address(this)) revert NotSelf();
        _;
    }

    /// The window and the schedule change together.
    function setSchedule(uint256 window_, uint256 offset_, uint256[40] calldata mask_) external onlySelf {
        _setSchedule(window_, offset_, mask_);
    }

    /// The succession pointer: aimed once, and the vessel's last act. From
    /// then on it posts and performs no proposal; booking, withdrawals and
    /// the wallet's sweep go on as before.
    function setSuccessor(address successor_) external onlySelf {
        if (successor_ == address(0)) revert ZeroAddress();
        if (_successor != address(0)) revert SuccessorSet_();
        _successor = successor_;
        emit SuccessorSet(successor_);
    }

    /// A manager: the pen without the seat, with the department tags of the
    /// appointment stored and never read. The appointment is kept under the
    /// root of the appointee's record and so is its current key's.
    function appoint(address manager, string[] calldata tags) external onlySelf {
        if (manager == address(0)) revert ZeroAddress();
        Manager storage m = _managers[_root(manager)];
        m.active = true;
        m.epoch += 1;
        delete m.tags;
        for (uint256 i = 0; i < tags.length; i++) {
            m.tags.push(tags[i]);
        }
        emit Appointed(manager, m.epoch, tags);
    }

    /// The retention: so much of every arrival to the wallet, or so much per
    /// period up to a cap; a structural act, since it diverts a share of
    /// every holder's income. What a sweep brings home is never retained,
    /// the sweep being the veto.
    function setRetention(address token, uint16 bps, uint256 cap, uint32 period) external onlySelf {
        if (bps > 10000) revert BadRetention();
        if (cap != 0 && period == 0) revert BadRetention();
        _retention[token] = Retention(bps, period, uint64(block.timestamp), cap, 0);
        emit RetentionSet(token, bps, cap, period);
    }

    /// Any holder, at once: the appointment ends and every unexecuted
    /// proposal posted under it dies (its epoch no longer matches).
    function dismiss(address manager) external founded nonReentrant {
        _acting();
        if (_seats[msg.sender] == 0) revert NotHolder();
        Manager storage m = _managers[_root(manager)];
        m.active = false;
        m.epoch += 1;
        emit Dismissed(manager, msg.sender);
    }

    // ------------------------------------------------------------------
    // the registry
    // ------------------------------------------------------------------

    /// Names the wallet the caller's contributions are pulled from and,
    /// where nonzero, the address the caller's revenue is paid to. Open to
    /// anyone, holder or not, since it binds the caller alone; the wallet
    /// named funds the caller only once it has accepted.
    function bindWallet(address funding, address payout) external founded nonReentrant {
        _acting();
        if (funding == address(0)) revert ZeroAddress();
        _funding[msg.sender] = funding;
        _payout[msg.sender] = payout;
        emit Bound(msg.sender, funding, payout);
    }

    /// A wallet's word that it funds `holder`: the second half of a binding,
    /// so that nobody binds a wallet that is not theirs. A company's wallet
    /// speaks it through its `fund`, whatever generation of the standard
    /// either table runs.
    function acceptFunding(address holder) external founded nonReentrant {
        _acting();
        _fundsFor[msg.sender] = holder;
        emit FundingAccepted(msg.sender, holder);
    }

    /// Whole seats only; attribution binds at each booking to the holder of record at that booking.
    function transferSeats(address to, uint256 n) external founded nonReentrant {
        _acting();
        _transferSeats(msg.sender, to, n);
    }

    /// A holder's allowance to `operator`, in seats: what `operator` may
    /// move out of the holder's seats by `transferSeatsFrom`. Set, never
    /// added to; zero withdraws it. Structural where a company speaks it
    /// (proposal/1 s4.2).
    function approveSeats(address operator, uint256 n) external founded nonReentrant {
        _acting();
        if (operator == address(0)) revert ZeroAddress();
        _seatAllowance[msg.sender][operator] = n;
        emit SeatsApproved(msg.sender, operator, n);
    }

    /// The operator's move, within the allowance and under every refusal
    /// of `transferSeats`; and, with no allowance asked, the move by which
    /// the current key of a record takes a former key's seats to itself.
    function transferSeatsFrom(address from, address to, uint256 n) external founded nonReentrant {
        _acting();
        // the current key of `from`'s record takes into its own name what
        // stands under a former key of it; every other move asks the allowance
        if (to != msg.sender || from == msg.sender || _current(from) != msg.sender) {
            uint256 a = _seatAllowance[from][msg.sender];
            if (a < n) revert SeatsNotApproved();
            _seatAllowance[from][msg.sender] = a - n;
        }
        _transferSeats(from, to, n);
    }

    /// The operator's hold, out of its allowance: `n` of `from`'s seats stay
    /// `from`'s in every respect (its voice, its income, its share of a
    /// contribution) and are moved by this operator alone until it moves
    /// them or lets them go. Nothing else at the table changes.
    function holdSeats(address from, uint256 n) external founded nonReentrant {
        _acting();
        uint256 a = _seatAllowance[from][msg.sender];
        if (a < n) revert SeatsNotApproved();
        if (n == 0 || n > _seats[from] - _held[from]) revert BadSeats();
        _seatAllowance[from][msg.sender] = a - n;
        _held[from] += n;
        emit SeatsHeld(from, msg.sender, _heldBy[from][msg.sender] += n);
    }

    /// The operator ends its hold on `n` of `from`'s seats: to `from` they
    /// are free again, to another they move, under every refusal of
    /// `transferSeats`.
    function releaseSeats(address from, address to, uint256 n) external founded nonReentrant {
        _acting();
        uint256 h = _heldBy[from][msg.sender];
        if (n == 0 || n > h) revert BadSeats();
        _heldBy[from][msg.sender] = h - n;
        _held[from] -= n;
        emit SeatsHeld(from, msg.sender, h - n);
        if (to != from) _transferSeats(from, to, n);
    }

    function _transferSeats(address from, address to, uint256 n) internal {
        if (to == address(0) || to == from || to == address(this) || to == _wallet || to == _ledger) {
            revert ZeroAddress();
        }
        uint256 have = _seats[from];
        // seats on an operator's hold move by that operator's release alone
        if (n == 0 || n > have - _held[from]) revert BadSeats();
        _seats[from] = have - n;
        if (have == n) _removeHolder(from);
        if (_seats[to] == 0) _addHolder(to);
        _seats[to] += n;
        _checkpoint(from);
        _checkpoint(to);
        emit Transferred(from, to, n);
    }

    function _mint(address holder, uint256 n) internal {
        if (holder == address(this) || holder == _wallet || holder == _ledger) revert BadIssue();
        if (_seatCount + n > MAX_SEATS) revert BadSeats();
        if (_seats[holder] == 0) _addHolder(holder);
        _seats[holder] += n;
        _seatCount += n;
        _checkpoint(holder);
    }

    function _addHolder(address h) internal {
        _holders.push(h);
        _holderIndex[h] = _holders.length;
    }

    function _removeHolder(address h) internal {
        uint256 idx = _holderIndex[h];
        uint256 last = _holders.length;
        if (idx != last) {
            address moved = _holders[last - 1];
            _holders[idx - 1] = moved;
            _holderIndex[moved] = idx;
        }
        _holders.pop();
        _holderIndex[h] = 0;
    }

    /// Records the holder's seats from the next tick of the clock on.
    function _checkpoint(address h) internal {
        _clock += 1;
        _seatHistory[h].push(Checkpoint(_clock, uint192(_seats[h])));
    }

    // ------------------------------------------------------------------
    // attribution (concept volume, The flow)
    // ------------------------------------------------------------------

    /// Anyone: what stands at the ledger above what is owed is the arrival,
    /// attributed to the seats of this moment: the retention's share is paid
    /// to the wallet first unless the wallet itself brought the money home,
    /// and the rest is booked. Revenue is paid to the ledger, and a booking
    /// reads nothing else. A booking records the running sum of the
    /// per-seat increment against the clock; each holder's share is read
    /// from the seats it held between bookings. An arrival above 2^96 is
    /// booked in parts. Every withdrawal and every spend books its token
    /// first, so this entry is a poke and never a need.
    function book(address token) external founded nonReentrant {
        _book(token, msg.sender == _wallet);
    }

    function _book(address token, bool swept) internal {
        uint256 have = IERC20(token).balanceOf(_ledger);
        uint256 owedNow = _owed[token];
        if (have <= owedNow) return;
        uint256 arrival = have - owedNow;
        if (arrival > MAX_ARRIVAL) arrival = MAX_ARRIVAL;
        uint256 r = swept ? 0 : _retain(token, arrival);
        if (r != 0) {
            _paying = 1;
            IChelekLedger(_ledger).pay(token, _wallet, r);
            _paying = 0;
        }
        uint256 rest = arrival - r;
        _clock += 1;
        Booking[] storage bs = _bookings[token];
        uint256 cum = bs.length == 0 ? 0 : bs[bs.length - 1].cum;
        bs.push(Booking(_clock, cum + rest * SCALE / _seatCount));
        _owed[token] += rest;
        emit Booked(token, rest, r);
    }

    function _retain(address token, uint256 arrival) internal returns (uint256 r) {
        Retention storage R = _retention[token];
        if (R.bps == 0) return 0;
        r = arrival * R.bps / 10000;
        if (R.cap != 0) {
            if (block.timestamp >= R.periodStart + R.period) {
                uint256 periods = (block.timestamp - R.periodStart) / R.period;
                R.periodStart += uint64(periods * R.period);
                R.retained = 0;
            }
            uint256 room = R.cap > R.retained ? R.cap - R.retained : 0;
            if (r > room) r = room;
            R.retained += r;
        }
    }

    /// Anyone: what was sent to the company's own address by mistake goes
    /// to the ledger, where the next booking reads it. A stray is no part of
    /// an arrival, so it never gates a booking or a sweep.
    function rescue(address token) external founded nonReentrant {
        uint256 stray = IERC20(token).balanceOf(address(this));
        if (stray == 0) return;
        _transferOrRevert(token, _ledger, stray);
        emit Rescued(token, stray);
    }

    /// The running sum of per-seat increments of `token` over the bookings at or before clock `c`.
    function _cumAt(Booking[] storage bs, uint64 c) internal view returns (uint256) {
        uint256 lo = 0;
        uint256 hi = bs.length;
        while (lo < hi) {
            uint256 mid = (lo + hi) / 2;
            if (bs[mid].clock <= c) lo = mid + 1;
            else hi = mid;
        }
        return lo == 0 ? 0 : bs[lo - 1].cum;
    }

    /// The index of the last checkpoint at or before clock `c`, plus one; zero where none.
    function _cpAt(Checkpoint[] storage cps, uint64 c) internal view returns (uint256) {
        uint256 lo = 0;
        uint256 hi = cps.length;
        while (lo < hi) {
            uint256 mid = (lo + hi) / 2;
            if (cps[mid].clock <= c) lo = mid + 1;
            else hi = mid;
        }
        return lo;
    }

    /// What `h` is owed in `token` for the bookings since its last claim:
    /// the sum over the intervals of constant seats of seats times the
    /// increments booked inside the interval, floored once.
    /// The walk starts at the later of the last claim and the token's first
    /// booking, and stops after `limit` checkpoints where `limit` is nonzero,
    /// the claim then resuming from the last checkpoint walked.
    function _accrued(address h, address token, uint256 limit) internal view returns (uint256 total, uint64 upTo) {
        Booking[] storage bs = _bookings[token];
        Checkpoint[] storage cps = _seatHistory[h];
        uint64 from = _claimedAt[h][token];
        upTo = _clock;
        if (bs.length == 0 || cps.length == 0) return (0, upTo);
        if (from + 1 < bs[0].clock) from = bs[0].clock - 1;
        uint256 i = _cpAt(cps, from);
        uint256 seatsNow = i == 0 ? 0 : cps[i - 1].seats;
        uint256 cumPrev = _cumAt(bs, from);
        uint256 sum;
        uint256 steps;
        for (; i < cps.length; i++) {
            if (limit != 0 && steps == limit) {
                upTo = cps[i - 1].clock;
                total = sum / SCALE;
                return (total, upTo);
            }
            uint256 cumHere = _cumAt(bs, cps[i].clock);
            sum += seatsNow * (cumHere - cumPrev);
            cumPrev = cumHere;
            seatsNow = cps[i].seats;
            steps += 1;
        }
        sum += seatsNow * (bs[bs.length - 1].cum - cumPrev);
        total = sum / SCALE;
    }

    /// The holder's attributed balance, paid to the address the binding
    /// names; the token is booked first, so the share of what has arrived
    /// since the last booking is paid with it.
    function withdraw(address token) external founded nonReentrant {
        _withdraw(msg.sender, token, 0);
    }

    /// Anyone, for any holder of record, present or past.
    function withdrawFor(address holder, address token) external founded nonReentrant {
        _withdraw(holder, token, 0);
    }

    /// Anyone, for any holder: the claim over at most `checkpoints` of the
    /// holder's seat changes, so that no length of history locks a balance.
    function withdrawUpTo(address holder, address token, uint256 checkpoints) external founded nonReentrant {
        if (checkpoints == 0) revert BadSeats();
        _withdraw(holder, token, checkpoints);
    }

    function _withdraw(address h, address token, uint256 limit) internal {
        _book(token, false);
        (uint256 a, uint64 upTo) = _accrued(h, token, limit);
        _claimedAt[h][token] = upTo;
        if (a == 0) return;
        _owed[token] -= a;
        // paid as the current key of the holder's record has bound
        address k = _current(h);
        address to = _payout[k];
        if (to == address(0)) to = _funding[k];
        if (to == address(0)) to = k;
        _paying = 1;
        IChelekLedger(_ledger).pay(token, to, a);
        _paying = 0;
        emit Withdrawn(h, token, to, a);
    }

    function _transferOrRevert(address token, address to, uint256 v) internal {
        uint256 before = IERC20(token).balanceOf(address(this));
        (bool ok, bytes memory ret) = token.call(abi.encodeWithSelector(IERC20.transfer.selector, to, v));
        if (!ok || (ret.length != 0 && !abi.decode(ret, (bool)))) revert TransferFailed();
        if (IERC20(token).balanceOf(address(this)) != before - v) revert TransferFailed();
    }

    // ------------------------------------------------------------------
    // views
    // ------------------------------------------------------------------

    function seatCount() external view returns (uint256) {
        return _seatCount;
    }

    function holds(address who) external view returns (bool) {
        return _seats[who] != 0;
    }

    function seatsOf(address who) external view returns (uint256) {
        return _seats[who];
    }

    function holders() external view returns (address[] memory) {
        return _holders;
    }

    function wallet() external view returns (address) {
        return _wallet;
    }

    function ledger() external view returns (address) {
        return _ledger;
    }

    function charterHash() external view returns (bytes32) {
        return _charterHash;
    }

    function window() external view returns (uint256) {
        return _window;
    }

    function schedule() external view returns (uint256 offset_, uint256[40] memory mask_, uint256 watched_) {
        return (_offset, _mask, _watched);
    }

    /// The worst calendar span of the shortest window under the current
    /// schedule (charter/1 s5.5), computed on demand.
    function calendarBound() external view returns (uint256) {
        if (_seatCount == 0) return 0;
        return _calendarBound(_window);
    }

    /// The founding digest this company was founded under (charter/1 s6.1):
    /// with the deployer and the proxy initcode it proves the address.
    function foundingSalt() external view returns (bytes32) {
        return _salt;
    }

    function issueConsented(uint256 id, address payer) external view returns (bool) {
        return _issueConsent[id][payer];
    }

    /// The seat count a proposal was posted against; a priced issue executes only while it stands.
    function seatsAtPosting(uint256 id) external view returns (uint256) {
        return _proposal(id).seatsAtPosting;
    }

    /// The walk from now under a window (charter/1 s5.4).
    function attentionDeadline(uint256 window_) external view returns (uint256 deadline, uint256 expiry) {
        if (_seatCount == 0) revert NotFounded();
        uint256 w = window_ == 0 ? _window : window_;
        if (w < _window) revert BadWindow();
        deadline = _walk(block.timestamp, w);
        expiry = _walk(deadline, w);
    }

    /// The walk from any second (charter/1 s5.2, s5.3).
    function walk(uint256 from, uint256 window_) external view returns (uint256 deadline, uint256 expiry) {
        if (_seatCount == 0) revert NotFounded();
        if (window_ == 0) revert BadWindow();
        deadline = _walk(from, window_);
        expiry = _walk(deadline, window_);
    }

    function successor() external view returns (address) {
        return _successor;
    }

    function retention(address token)
        external
        view
        returns (uint16 bps, uint256 cap, uint32 period, uint64 periodStart, uint256 retained)
    {
        Retention storage R = _retention[token];
        return (R.bps, R.cap, R.period, R.periodStart, R.retained);
    }

    function proposalCount() external view returns (uint256) {
        return _proposals.length;
    }

    function proposalOf(uint256 id)
        external
        view
        returns (
            address proposer,
            State state,
            bool structural,
            uint256 deadline,
            uint256 expiry,
            uint256 window_,
            bytes32 digest,
            bytes32 fileHash,
            address token,
            uint256 share,
            uint256 affirmedSeats
        )
    {
        Proposal storage p = _proposal(id);
        return (
            p.proposer,
            p.state,
            p.structural,
            p.deadline,
            p.expiry,
            p.window,
            p.digest,
            p.fileHash,
            p.token,
            p.share,
            _affirmedSeats(p)
        );
    }

    function callsOf(uint256 id) external view returns (Call[] memory) {
        return _proposal(id).calls;
    }

    function issueOf(uint256 id) external view returns (Issue[] memory) {
        return _proposal(id).issue;
    }

    function affirmersOf(uint256 id) external view returns (address[] memory) {
        return _proposal(id).affirmers;
    }

    function hasAffirmed(uint256 id, address who) external view returns (bool) {
        return _proposal(id).affirmed[who];
    }

    function managerOf(address who) external view returns (bool active, uint32 epoch, string[] memory tags) {
        Manager storage m = _managers[_root(who)];
        return (m.active, m.epoch, m.tags);
    }

    function seatAllowance(address holder, address operator) external view returns (uint256) {
        return _seatAllowance[holder][operator];
    }

    /// The seats of `holder` on hold by `operator`, and all of `holder`'s seats on hold.
    function heldSeats(address holder, address operator) external view returns (uint256, uint256) {
        return (_heldBy[holder][operator], _held[holder]);
    }

    /// id + 1 of the finalized issue standing unexecuted inside its window; zero where none.
    function standing() external view returns (uint256) {
        return _waiting() ? _standing : 0;
    }

    function bindingOf(address holder) external view returns (address funding, address payout, bool accepted) {
        funding = _funding[holder];
        payout = _payout[holder];
        accepted = funding != address(0) && _accepted(funding, holder);
    }

    function fundsFor(address wallet_) external view returns (address) {
        return _fundsFor[wallet_];
    }

    /// The holder's attributed balance, settled to now.
    function attributed(address holder, address token) external view returns (uint256) {
        (uint256 a,) = _accrued(holder, token, 0);
        return a;
    }

    function owed(address token) external view returns (uint256) {
        return _owed[token];
    }

    function bookingCount(address token) external view returns (uint256) {
        return _bookings[token].length;
    }

    // ------------------------------------------------------------------
    // helpers
    // ------------------------------------------------------------------

    function _create2(address deployer, bytes32 salt, bytes32 initHash) internal pure returns (address) {
        return address(uint160(uint256(keccak256(abi.encodePacked(hex"ff", deployer, salt, initHash)))));
    }
}
