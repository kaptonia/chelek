// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IERC20} from "./interfaces.sol";

/// The face of a company the book reads and calls: the founding salt its
/// address is proved by, admission by a binding both halves of which
/// stand, the wallet a subscription pays, the count of proposals an
/// order stands on, the finalized issue that stands, the operator's move
/// and its hold, and the proposal the book fires
/// (docs/chelek-standard-v1.md).
interface IChelekTable {
    struct Issue {
        address holder;
        address payer;
        uint256 seats;
        uint256 amount;
    }

    struct Call {
        address to;
        uint256 value;
        bytes data;
    }

    function foundingSalt() external view returns (bytes32);
    function bindingOf(address holder) external view returns (address funding, address payout, bool accepted);
    function wallet() external view returns (address);
    function proposalCount() external view returns (uint256);
    function standing() external view returns (uint256);
    function transferSeatsFrom(address from, address to, uint256 n) external;
    function holdSeats(address from, uint256 n) external;
    function releaseSeats(address from, address to, uint256 n) external;
    function proposalOf(uint256 id)
        external
        view
        returns (
            address proposer,
            uint8 state,
            bool structural,
            uint256 deadline,
            uint256 expiry,
            uint256 window_,
            bytes32 digest,
            bytes32 fileHash,
            address token,
            uint256 share,
            uint256 affirmedSeats
        );
    function issueOf(uint256 id) external view returns (Issue[] memory);
    function callsOf(uint256 id) external view returns (Call[] memory);
    function executeProposal(uint256 id) external;
}

/// The face of the copies book the book reads (ChelekCopies.sol).
interface IChelekCopies {
    function chainsOf(address company) external view returns (uint256[] memory);
}

/// CHELEK's book of bids (docs/chelek-book-v1.md): the place a seat
/// changes hands for money, and the place a table takes money for new
/// seats, each buyer answering for itself.
///
/// One immutable logic, deployed through the public CREATE2 deployer under
/// keccak256("chelek/1/book"); one EIP-1167 proxy per company, created by
/// the logic itself by CREATE2 under the company's address as the salt and
/// bound to that company in the same transaction, by anyone's `open`. No
/// owner, no upgrade, no pause, no fee, no native value. The logic knows a
/// company by where it stands and takes no code hash and no caller's word:
/// a company is an address the public deployer derives from the nonzero
/// founding salt that address itself reports under the standard's proxy
/// initcode, and a company's wallet is the address CREATE2 derives from
/// the company's own (chelek.charter/1 s6.2).
///
/// Two standing orders live in a book, both in escrowed ERC-20. Each
/// states a price a seat, a number of seats and a last second, and its
/// money stays through that second whether or not anyone takes it:
///
/// - A bid, for seats that exist. A holder sells into it; the price goes
///   to the seller.
/// - A subscription, for seats to be minted. The company mints into it by
///   a proposal of its own; the price goes to the company's wallet.
///
/// Each takes one of two forms, by whether its buyer names signers:
///
/// - No signers: the order settles in the call that takes it, seats and
///   money moving together, only at a company that records no copy of
///   itself on another chain, and only while the company has posted no
///   more proposals than the order names: the buyer read the table and
///   every proposal on it, and a proposal posted past that count leaves
///   the order void and its money free.
/// - Signers: taking the order sets its money apart for one deal; the
///   seats are put in place on every chain, the buyer's signers sign one
///   receipt, and each chain settles on that receipt, the chain of the
///   money moving seats and money in one call. No receipt by the deal's
///   last second, and seats and money go back where they stood.
///
/// Two bounds hold the standing allowances others give a book: it moves no
/// seats but the caller's own, and it pulls no money but the caller's own
/// or that of the wallet address derived from the caller's. Every write
/// but `init` is under one lock, and each step writes its state before
/// the call it makes.
///
/// Constraints in comments only.
contract ChelekBook {
    // ------------------------------------------------------------------
    // constants
    // ------------------------------------------------------------------

    /// The public keyless CREATE2 deployer (charter/1 s1).
    address internal constant DEPLOYER = 0x4e59b44847b379578588920cA78FbF26c0B4956C;
    /// The standard's company logic and wallet logic: `logic` and
    /// `walletLogic` of chelek/standard/CODEHASH.md.
    address public constant COMPANY_LOGIC = 0xfd7a30a6E27B91e3d40e1D8Bb720a84E1Ddd1F76;
    address public constant WALLET_LOGIC = 0x292B0e78b1cdB4De8255B8697b3F707729e84eEB;

    /// The most candidates and the most named buyers one sale reads.
    uint256 public constant MAX_CANDIDATES = 32;
    /// The family's succession book, the one the company reads: the same
    /// address on every chain it stands on.
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;
    /// The standard's copies book (`copies` of chelek/standard/CODEHASH.md):
    /// the same address on every chain.
    address internal constant COPIES = 0x7a6d7d7404ff3b9A0B87A152abd1fA9567DeB000;
    /// The most signers one buyer or subscriber names.
    uint256 public constant MAX_SIGNERS = 8;
    /// keccak256("Receipt(bytes32 deal)").
    bytes32 internal constant RECEIPT_TYPEHASH = keccak256("Receipt(bytes32 deal)");
    /// Half the order of secp256k1: a signature's `s` is at most this.
    uint256 internal constant HALF_ORDER = 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;

    bytes10 internal constant INIT_PREFIX = 0x3d602d80600a3d3981f3;
    bytes10 internal constant RUNTIME_PREFIX = 0x363d3d373d3d3d363d73;
    bytes15 internal constant RUNTIME_SUFFIX = 0x5af43d82803e903d91602b57fd5bf3;

    /// The logic's own address.
    address public immutable LOGIC;
    bytes32 internal immutable BOOK_INITCODE_HASH;
    /// keccak256 of the 55-byte initcode of a company's proxy and of a
    /// company wallet's proxy (charter/1 s1, s6.2).
    bytes32 internal immutable COMPANY_INITCODE_HASH;
    bytes32 internal immutable WALLET_INITCODE_HASH;
    /// keccak256 of a book proxy's runtime code.
    bytes32 public immutable BOOK_CODEHASH;
    /// The receipt's domain: the name `chelek.book` and the version `1`,
    /// with no chain and no contract, so that one receipt reads alike at
    /// every book on every chain.
    bytes32 public immutable RECEIPT_DOMAIN;

    // ------------------------------------------------------------------
    // types
    // ------------------------------------------------------------------

    /// A standing bid: its money stays through `until`, taken or not.
    struct Bid {
        address bidder;
        address payer;
        address token;
        uint256 price;
        uint256 seats; // unfilled
        uint256 until; // the last second it stands; a bid with signers is taken before it
        uint256 set; // its signers; 0 where it names none and a sale into it settles at once
        uint256 posted; // with no signers: the most proposals the company may have posted when it is sold into
    }

    /// Seats of `seller` on the book's hold at the company: they go to `to`
    /// on the receipt of `deal` through `until`, and back to `seller` after.
    struct Freeze {
        address seller;
        address to;
        bool live;
        uint256 seats;
        bytes32 deal;
        uint256 set;
        uint256 until;
    }

    /// Money set apart for one deal through `until`. A subscription
    /// (`bidId` zero) pays the company's wallet for `seats` new seats to
    /// `buyer` and returns to its payer's current key after; it names the
    /// subscriber's signers, or none, and then `posted` is the most
    /// proposals the company may have posted when it is minted. The price
    /// of a sale into a bid with signers
    /// (`bidId` nonzero) pays the seller's `payee` and names no signers of
    /// its own: the release of the hold made with it pays it, and nothing
    /// else does; unpaid, it returns to the bid it left.
    struct Lock {
        address payer;
        address token;
        address payee;
        bool live;
        bool paid;
        uint256 amount;
        bytes32 deal;
        uint256 set;
        uint256 until;
        uint256 seats;
        uint256 bidId;
        address buyer;
        uint256 posted;
    }

    // ------------------------------------------------------------------
    // storage (one proxy = one company's book)
    // ------------------------------------------------------------------

    uint256 internal _entered;
    address internal _company;
    uint256 internal _bidCount;
    mapping(uint256 => Bid) internal _bids;
    uint256 internal _lockCount;
    uint256 internal _freezeCount;
    uint256 internal _setCount;
    mapping(uint256 => Lock) internal _locks;
    mapping(uint256 => Freeze) internal _freezes;
    mapping(uint256 => address[]) internal _sets;
    /// A hold that `sellAcross` made: the lock its release pays, which
    /// nothing else pays.
    mapping(uint256 => uint256) internal _tied;
    /// The subscription a deal names, on the chain of its money.
    mapping(bytes32 => uint256) internal _subscribed;

    // ------------------------------------------------------------------
    // events
    // ------------------------------------------------------------------

    event Opened(address indexed company, address book);
    event BidPlaced(
        uint256 indexed bidId,
        address indexed bidder,
        address token,
        uint256 price,
        uint256 seats,
        address payer,
        uint256 until
    );
    event Filled(uint256 indexed bidId, address indexed bidder, address indexed seller, uint256 seats, uint256 paid);
    event Withdrawn(uint256 indexed bidId, address indexed bidder, uint256 amount);
    event Restored(uint256 indexed bidId, uint256 indexed lockId, uint256 seats);
    event Subscribed(
        uint256 indexed lockId, bytes32 indexed deal, address indexed subscriber, uint256 price, uint256 seats
    );
    event Frozen(
        uint256 indexed freezeId, bytes32 indexed deal, address indexed seller, address to, uint256 seats, uint256 until
    );
    event Released(uint256 indexed freezeId, bytes32 indexed deal);
    event Thawed(uint256 indexed freezeId, bytes32 indexed deal);
    event Locked(
        uint256 indexed lockId,
        bytes32 indexed deal,
        address payer,
        address token,
        uint256 amount,
        address payee,
        uint256 until
    );
    event Collected(uint256 indexed lockId, bytes32 indexed deal);
    event Unlocked(uint256 indexed lockId, bytes32 indexed deal);
    event MintFired(uint256 indexed proposalId, bytes32 indexed deal);

    // ------------------------------------------------------------------
    // errors
    // ------------------------------------------------------------------

    error Reentered();
    error NotLogic();
    error NotBook();
    error NotCompany();
    error OpenFailed();
    error NotAdmitted();
    error BadPayer();
    error BadBid();
    error BadSale();
    error NothingSold();
    error NotWithdrawable();
    error TooEarly();
    error TooLate();
    error TransferFailed();
    error PullFailed();
    error NotCurrent();
    error BadList();
    error BadReceipt();
    error NotLive();
    error BadNote();
    error NotAlone();

    modifier nonReentrant() {
        if (_entered != 0) revert Reentered();
        _entered = 1;
        _;
        _entered = 0;
    }

    /// Every write but `open` answers on a company's book and nowhere else.
    modifier onBook() {
        if (_company == address(0)) revert NotBook();
        _;
    }

    constructor() {
        LOGIC = address(this);
        bytes memory runtime = abi.encodePacked(RUNTIME_PREFIX, address(this), RUNTIME_SUFFIX);
        BOOK_CODEHASH = keccak256(runtime);
        BOOK_INITCODE_HASH = keccak256(abi.encodePacked(INIT_PREFIX, runtime));
        COMPANY_INITCODE_HASH = keccak256(abi.encodePacked(INIT_PREFIX, RUNTIME_PREFIX, COMPANY_LOGIC, RUNTIME_SUFFIX));
        WALLET_INITCODE_HASH = keccak256(abi.encodePacked(INIT_PREFIX, RUNTIME_PREFIX, WALLET_LOGIC, RUNTIME_SUFFIX));
        RECEIPT_DOMAIN = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version)"), keccak256("chelek.book"), keccak256("1")
            )
        );
    }

    function _create2(address from, bytes32 salt, bytes32 initHash) internal pure returns (address) {
        return address(uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), from, salt, initHash)))));
    }

    // ------------------------------------------------------------------
    // one book per company
    // ------------------------------------------------------------------

    /// The address of `company_`'s book, opened or not:
    /// create2(LOGIC, pad32(company_), keccak256(initcode(LOGIC))).
    function bookOf(address company_) public view returns (address) {
        return _create2(LOGIC, bytes32(uint256(uint160(company_))), BOOK_INITCODE_HASH);
    }

    /// Whether `a` is a company of the standard: the address the public
    /// deployer derives, under the standard's proxy initcode, from the
    /// nonzero founding salt `a` itself reports. No other contract stands
    /// at such an address, and the proxy there holds a nonzero salt only
    /// once `found` has proved the address from the charter (charter/1
    /// s6.2); what code `a` runs is never read.
    function _isCompany(address a) internal view returns (bool) {
        (bool ok, bytes memory ret) = a.staticcall(abi.encodeWithSelector(IChelekTable.foundingSalt.selector));
        if (!ok || ret.length != 32) return false;
        bytes32 salt = abi.decode(ret, (bytes32));
        return salt != bytes32(0) && a == _create2(DEPLOYER, salt, COMPANY_INITCODE_HASH);
    }

    /// Opens the book of a company: on the logic's own address, by anyone.
    /// The book is created at the derived address and bound in this call.
    /// Opened already, it answers the address and changes nothing.
    function open(address company_) external nonReentrant returns (address book) {
        if (address(this) != LOGIC) revert NotLogic();
        if (!_isCompany(company_)) revert NotCompany();
        book = bookOf(company_);
        if (book.code.length != 0) return book;
        bytes memory code = abi.encodePacked(INIT_PREFIX, RUNTIME_PREFIX, LOGIC, RUNTIME_SUFFIX);
        bytes32 salt = bytes32(uint256(uint160(company_)));
        address made;
        assembly ("memory-safe") {
            made := create2(0, add(code, 0x20), mload(code), salt)
        }
        if (made != book) revert OpenFailed();
        emit Opened(company_, made);
        ChelekBook(made).init(company_);
    }

    /// Binds a book to its company: the logic alone, in the call that
    /// creates the book, once.
    function init(address company_) external {
        if (msg.sender != LOGIC || _company != address(0)) revert NotLogic();
        _company = company_;
    }

    // ------------------------------------------------------------------
    // admission, payers, money
    // ------------------------------------------------------------------

    /// The key that acts for `a`: the succession book's `current(a)`, and
    /// `a` itself on a chain where the book does not stand or does not answer.
    function _current(address a) internal view returns (address) {
        (bool ok, bytes memory ret) = SUCCESSION.staticcall(abi.encodeWithSelector(0xdc9d067b, a));
        if (!ok || ret.length != 32) return a;
        return address(uint160(uint256(bytes32(ret))));
    }

    /// Every entry that reads its caller admits a current key alone.
    function _acting() internal view {
        if (_current(msg.sender) != msg.sender) revert NotCurrent();
    }

    /// A bidder, a subscriber, and whoever a hold names to receive seats, is
    /// anyone but the company whose binding at the company stands on both
    /// halves, so that a seat it takes leaves no contribution unpullable.
    /// Read when the order is placed or the hold is made and never again.
    function _admit(address who) internal view {
        if (who == _company) revert NotAdmitted();
        (,, bool accepted) = IChelekTable(_company).bindingOf(who);
        if (!accepted) revert NotAdmitted();
    }

    /// The payer is the caller, or the address a company wallet of the
    /// caller stands at, `walletOf(caller)` of charter/1 s6.2. The address
    /// is computed from the caller's and never asked of the caller, so no
    /// caller names another's address; only the caller can have put a
    /// contract there, and the book pulls from no one else.
    function _checkPayer(address payer) internal view {
        if (payer != msg.sender && payer != _create2(msg.sender, bytes32(0), WALLET_INITCODE_HASH)) revert BadPayer();
    }

    function _pull(address token, address from, uint256 amount) internal {
        uint256 before = IERC20(token).balanceOf(address(this));
        (bool ok, bytes memory ret) =
            token.call(abi.encodeWithSelector(IERC20.transferFrom.selector, from, address(this), amount));
        if (!ok || (ret.length != 0 && !abi.decode(ret, (bool)))) revert PullFailed();
        if (IERC20(token).balanceOf(address(this)) != before + amount) revert PullFailed();
    }

    function _send(address token, address to, uint256 amount) internal {
        uint256 before = IERC20(token).balanceOf(address(this));
        (bool ok, bytes memory ret) = token.call(abi.encodeWithSelector(IERC20.transfer.selector, to, amount));
        if (!ok || (ret.length != 0 && !abi.decode(ret, (bool)))) revert TransferFailed();
        if (IERC20(token).balanceOf(address(this)) != before - amount) revert TransferFailed();
    }

    /// An order that names no signers settles only at a company that
    /// records no copy of itself on another chain: the copies book answers
    /// no chain for it, or does not stand on this chain.
    function _alone() internal view {
        (bool ok, bytes memory ret) =
            COPIES.staticcall(abi.encodeWithSelector(IChelekCopies.chainsOf.selector, _company));
        if (!ok) revert NotAlone();
        if (ret.length >= 64) {
            uint256 n;
            assembly ("memory-safe") {
                n := mload(add(ret, 0x40))
            }
            if (n != 0) revert NotAlone();
        }
    }

    /// Whether the company has posted more proposals than `posted`: an
    /// order with no signers is void from then on, the count never falling.
    function _past(uint256 posted) internal view returns (bool) {
        return IChelekTable(_company).proposalCount() > posted;
    }

    // ------------------------------------------------------------------
    // standing bids
    // ------------------------------------------------------------------

    /// Escrows `price` times `seats` of `token` from `payer` and stands,
    /// through `until`, as a bid for that many seats at that price each.
    /// It names no signers: a sale into it settles in the seller's call,
    /// while the company has posted no more than `posted` proposals, the
    /// count its buyer read or one it chose above that (`BadBid` where the
    /// company has posted more already). The money stays through `until`,
    /// sold into or not, and is free before it only once the company has
    /// posted more.
    function bid(address token, uint256 price, uint256 seats, address payer, uint256 until, uint256 posted)
        external
        onBook
        nonReentrant
        returns (uint256 bidId)
    {
        bidId = _bid(token, price, seats, payer, until, 0, posted);
    }

    /// The same bid with signers: a sale into it sets its price apart for
    /// one deal, and the seats change hands on the receipt of the signers
    /// named here, on every chain the company stands on. `sell` passes such
    /// a bid over; `sellAcross` takes it.
    function bidAcross(
        address token,
        uint256 price,
        uint256 seats,
        address payer,
        address[] calldata signers,
        uint256 until
    ) external onBook nonReentrant returns (uint256 bidId) {
        bidId = _bid(token, price, seats, payer, until, _newSet(signers), 0);
    }

    function _bid(
        address token,
        uint256 price,
        uint256 seats,
        address payer,
        uint256 until,
        uint256 set,
        uint256 posted
    ) internal returns (uint256 bidId) {
        _acting();
        _admit(msg.sender);
        _checkPayer(payer);
        if (price == 0 || seats == 0 || until <= block.timestamp || (set == 0 && _past(posted))) revert BadBid();
        uint256 amount = price * seats;
        bidId = ++_bidCount;
        Bid storage b = _bids[bidId];
        b.bidder = msg.sender;
        b.payer = payer;
        b.token = token;
        b.price = price;
        b.seats = seats;
        b.until = until;
        b.set = set;
        b.posted = posted;
        emit BidPlaced(bidId, msg.sender, token, price, seats, payer, until);
        _pull(token, payer, amount);
    }

    /// Sells up to `n` of the caller's seats into the bids named, in the
    /// order given, each at its own price, the proceeds to `to`. `buyers`
    /// non-empty confines the sale to bids those addresses placed. A
    /// candidate is passed over where it is gone, is in another token, asks
    /// below `minPrice`, was placed by the caller's address, names signers,
    /// is outside `buyers`, is past its last second, or names fewer
    /// proposals than the company has posted; every other candidate fills.
    /// One seat sold is a sale; none is a revert. The company records no
    /// copy of itself on another chain (`NotAlone` otherwise).
    function sell(
        address token,
        uint256 n,
        uint256 minPrice,
        address[] calldata buyers,
        uint256[] calldata bidIds,
        address to
    ) external onBook nonReentrant returns (uint256 sold, uint256 proceeds) {
        _acting();
        _alone();
        if (n == 0 || to == address(0) || buyers.length > MAX_CANDIDATES || bidIds.length > MAX_CANDIDATES) {
            revert BadSale();
        }
        uint256 count = IChelekTable(_company).proposalCount();
        for (uint256 i = 0; i < bidIds.length && sold < n; i++) {
            Bid storage b = _bids[bidIds[i]];
            address bidder = b.bidder;
            if (
                bidder == address(0) || bidder == msg.sender || b.token != token || b.price < minPrice || b.set != 0
                    || block.timestamp > b.until || count > b.posted
            ) continue;
            if (buyers.length != 0) {
                bool named;
                for (uint256 j = 0; j < buyers.length; j++) {
                    if (buyers[j] == bidder) {
                        named = true;
                        break;
                    }
                }
                if (!named) continue;
            }
            uint256 k = n - sold;
            uint256 left = b.seats;
            if (k > left) k = left;
            uint256 paid = b.price * k;
            if (k == left) delete _bids[bidIds[i]];
            else b.seats = left - k;
            sold += k;
            proceeds += paid;
            emit Filled(bidIds[i], bidder, msg.sender, k, paid);
            IChelekTable(_company).transferSeatsFrom(msg.sender, bidder, k);
        }
        if (sold == 0) revert NothingSold();
        _send(token, to, proceeds);
    }

    /// After the bid's last second, by anyone: what the bid still holds
    /// goes back to the current key of its payer's record. A bid with no
    /// signers leaves so before that second as well, once the company has
    /// posted more proposals than it names.
    function withdraw(uint256 bidId) external onBook nonReentrant {
        Bid storage b = _bids[bidId];
        address bidder = b.bidder;
        if (bidder == address(0) || (block.timestamp <= b.until && (b.set != 0 || !_past(b.posted)))) {
            revert NotWithdrawable();
        }
        address payer = b.payer;
        address token = b.token;
        uint256 amount = b.price * b.seats;
        delete _bids[bidId];
        emit Withdrawn(bidId, bidder, amount);
        if (amount != 0) _send(token, _current(payer), amount);
    }

    // ------------------------------------------------------------------
    // receipts
    // ------------------------------------------------------------------

    /// Writes a list of signers: one to MAX_SIGNERS of them, none zero, no
    /// two alike. A list is written once and read by its number, from 1.
    function _newSet(address[] calldata signers) internal returns (uint256 id) {
        uint256 n = signers.length;
        if (n == 0 || n > MAX_SIGNERS) revert BadList();
        for (uint256 i = 0; i < n; i++) {
            address s = signers[i];
            if (s == address(0)) revert BadList();
            for (uint256 j = 0; j < i; j++) {
                if (signers[j] == s) revert BadList();
            }
        }
        id = ++_setCount;
        _sets[id] = signers;
    }

    /// The name of the deal a lock of this book opens: no other chain, book
    /// or lock makes the same, and none exists before its money is locked.
    function _deal(uint256 lockId) internal view returns (bytes32) {
        return keccak256(abi.encode(block.chainid, address(this), lockId));
    }

    /// What a signer signs to say `deal` is received: the same 32 bytes at
    /// every book on every chain.
    function receiptDigest(bytes32 deal) public view returns (bytes32) {
        return keccak256(abi.encodePacked(bytes2(0x1901), RECEIPT_DOMAIN, keccak256(abi.encode(RECEIPT_TYPEHASH, deal))));
    }

    /// The receipt of `deal`: one signature of each signer, in the list's
    /// order, 65 bytes as r, s, v with s in the lower half and v 27 or 28,
    /// recovering that signer's address exactly. The signers are the
    /// addresses written, whatever the succession book says of them: a
    /// receipt means the same on every chain once it is seen on one.
    function _receipt(bytes32 deal, address[] memory signers, bytes[] calldata sigs) internal view {
        uint256 n = signers.length;
        if (n == 0 || sigs.length != n) revert BadReceipt();
        bytes32 digest = receiptDigest(deal);
        for (uint256 i = 0; i < n; i++) {
            bytes calldata sig = sigs[i];
            if (sig.length != 65) revert BadReceipt();
            bytes32 s = bytes32(sig[32:64]);
            uint8 v = uint8(sig[64]);
            if (uint256(s) > HALF_ORDER || (v != 27 && v != 28)) revert BadReceipt();
            address got = ecrecover(digest, v, bytes32(sig[0:32]), s);
            if (got == address(0) || got != signers[i]) revert BadReceipt();
        }
    }

    // ------------------------------------------------------------------
    // holds: seats that wait on a receipt
    // ------------------------------------------------------------------

    /// Puts `n` of the caller's seats on hold for `deal`: they stay the
    /// caller's, and the company lets no one move them but this book, which
    /// sends them to `to` on the receipt of `signers` through `until` and
    /// releases them to the caller after. `to` is admitted as a bidder is.
    function freeze(bytes32 deal, address to, uint256 n, address[] calldata signers, uint256 until)
        external
        onBook
        nonReentrant
        returns (uint256 freezeId)
    {
        _acting();
        _admit(to);
        if (until <= block.timestamp) revert TooLate();
        freezeId = _freeze(deal, msg.sender, to, n, _newSet(signers), until);
    }

    function _freeze(bytes32 deal, address seller, address to, uint256 n, uint256 set, uint256 until)
        internal
        returns (uint256 freezeId)
    {
        freezeId = ++_freezeCount;
        _freezes[freezeId] = Freeze(seller, to, true, n, deal, set, until);
        emit Frozen(freezeId, deal, seller, to, n, until);
        IChelekTable(_company).holdSeats(seller, n);
    }

    /// By anyone, through `until`, with the receipt: the seats go to `to`.
    /// A hold that `sellAcross` made pays its lock in the same call, and
    /// nothing else pays that lock: on the chain of the money the seats and
    /// their price move together or not at all.
    function release(uint256 freezeId, bytes[] calldata sigs) external onBook nonReentrant {
        Freeze storage f = _freezes[freezeId];
        if (!f.live) revert NotLive();
        if (block.timestamp > f.until) revert TooLate();
        bytes32 deal = f.deal;
        _receipt(deal, _sets[f.set], sigs);
        f.live = false;
        emit Released(freezeId, deal);
        uint256 lockId = _tied[freezeId];
        Lock storage k = _locks[lockId];
        if (k.live) _pay(lockId, k, deal);
        IChelekTable(_company).releaseSeats(f.seller, f.to, f.seats);
    }

    /// By anyone, after `until`: the hold ends and the seats are the seller's to move again.
    function thaw(uint256 freezeId) external onBook nonReentrant {
        Freeze storage f = _freezes[freezeId];
        if (!f.live) revert NotLive();
        if (block.timestamp <= f.until) revert TooEarly();
        f.live = false;
        emit Thawed(freezeId, f.deal);
        address seller = f.seller;
        IChelekTable(_company).releaseSeats(seller, seller, f.seats);
    }

    // ------------------------------------------------------------------
    // locks: money that waits on a receipt
    // ------------------------------------------------------------------

    function _lock(uint256 lockId, Lock memory k) internal {
        _locks[lockId] = k;
        emit Locked(lockId, k.deal, k.payer, k.token, k.amount, k.payee, k.until);
    }

    /// Sells `n` of the caller's seats into a bid that names signers. In
    /// this one call the deal is named, the seats go on hold for the
    /// bidder, and `price` times `n` leaves the bid for a lock that pays
    /// `to`; both last through `until`, the seller's to choose and no later
    /// than the bid's own. The hold waits on the receipt of the bid's
    /// signers and its release pays the lock; the lock names no signers of
    /// its own, so `collect` never pays it. Nothing else can take the lock
    /// or the hold.
    function sellAcross(uint256 bidId, uint256 n, address to, uint256 until)
        external
        onBook
        nonReentrant
        returns (bytes32 deal, uint256 freezeId, uint256 lockId)
    {
        _acting();
        Bid storage b = _bids[bidId];
        address bidder = b.bidder;
        uint256 set = b.set;
        uint256 left = b.seats;
        if (
            bidder == address(0) || bidder == msg.sender || set == 0 || to == address(0) || n == 0 || n > left
                || until <= block.timestamp || until > b.until
        ) revert BadSale();
        lockId = ++_lockCount;
        deal = _deal(lockId);
        _lock(lockId, Lock(b.payer, b.token, to, true, false, b.price * n, deal, 0, until, n, bidId, bidder, 0));
        // the hold made below is tied to the lock before the company is called
        _tied[_freezeCount + 1] = lockId;
        b.seats = left - n;
        freezeId = _freeze(deal, msg.sender, bidder, n, set, until);
    }

    /// Locks `price` times `seats` of `token` from `payer` for the
    /// company's wallet, through `until`: a subscription for that many new
    /// seats at that price each, taken whole or not at all, and not to be
    /// withdrawn before `until`. It names no signers: the minting that
    /// names its deal pays it, while the company has posted no more than
    /// `posted` proposals, that minting the last of them (`BadBid` where
    /// the company has posted more already): a subscriber that read the
    /// table writes the count it read and one, the one its minting. The
    /// money is free before `until` only once the company has posted more.
    /// The deal is the one the company's proposals carry in their `note`.
    function subscribe(address token, uint256 price, uint256 seats, address payer, uint256 until, uint256 posted)
        external
        onBook
        nonReentrant
        returns (bytes32 deal, uint256 lockId)
    {
        (deal, lockId) = _subscribe(token, price, seats, payer, until, 0, posted);
    }

    /// The same subscription with signers: their receipt pays it, in the
    /// minting that names its deal on this chain or by `collect`, and while
    /// a finalized issue that names the deal stands at the company only in
    /// the call that fires that issue.
    function subscribeAcross(
        address token,
        uint256 price,
        uint256 seats,
        address payer,
        address[] calldata signers,
        uint256 until
    ) external onBook nonReentrant returns (bytes32 deal, uint256 lockId) {
        (deal, lockId) = _subscribe(token, price, seats, payer, until, _newSet(signers), 0);
    }

    function _subscribe(
        address token,
        uint256 price,
        uint256 seats,
        address payer,
        uint256 until,
        uint256 set,
        uint256 posted
    ) internal returns (bytes32 deal, uint256 lockId) {
        _acting();
        _admit(msg.sender);
        _checkPayer(payer);
        if (price == 0 || seats == 0 || until <= block.timestamp || (set == 0 && _past(posted))) revert BadBid();
        address payee = IChelekTable(_company).wallet();
        uint256 amount = price * seats;
        lockId = ++_lockCount;
        deal = _deal(lockId);
        _subscribed[deal] = lockId;
        _lock(lockId, Lock(payer, token, payee, true, false, amount, deal, set, until, seats, 0, msg.sender, posted));
        emit Subscribed(lockId, deal, msg.sender, price, seats);
        _pull(token, payer, amount);
    }

    /// By anyone, through `until`, with the receipt of the lock's signers,
    /// while no finalized issue that names the lock's deal stands at the
    /// company (`TooEarly` while one does): the lock pays its payee. A lock
    /// that names no signers is answered by no receipt here: the price of a
    /// sale is paid by the release of its hold, and a subscription without
    /// signers by the minting that names it.
    function collect(uint256 lockId, bytes[] calldata sigs) external onBook nonReentrant {
        Lock storage k = _locks[lockId];
        if (!k.live) revert NotLive();
        if (block.timestamp > k.until) revert TooLate();
        bytes32 deal = k.deal;
        _unheld(0, deal);
        _receipt(deal, _sets[k.set], sigs);
        _pay(lockId, k, deal);
    }

    /// The gate of every payment of a subscription: while a finalized
    /// issue whose first call is this book's note of `deal` stands at the
    /// company, the price leaves the book only in the call that fires that
    /// issue (`firing` is its id and one), so that it reaches the wallet
    /// together with the seats that issue mints and by no proposal of
    /// another shape. An issue that names another deal, or none, holds
    /// nothing of this one back. Only the deal is read, the first word
    /// after the selector, whatever follows it.
    function _unheld(uint256 firing, bytes32 deal) internal view {
        IChelekTable c = IChelekTable(_company);
        uint256 h = c.standing();
        if (h == 0 || h == firing) return;
        IChelekTable.Call[] memory calls = c.callsOf(h - 1);
        if (calls.length == 0 || calls[0].to != address(this)) return;
        bytes memory d = calls[0].data;
        if (d.length < 36 || bytes4(d) != this.note.selector) return;
        bytes32 named;
        assembly ("memory-safe") {
            named := mload(add(d, 36))
        }
        if (named == deal) revert TooEarly();
    }

    /// Ends a lock that stands and pays its payee.
    function _pay(uint256 lockId, Lock storage k, bytes32 deal) internal {
        k.live = false;
        k.paid = true;
        emit Collected(lockId, deal);
        _send(k.token, k.payee, k.amount);
    }

    /// By anyone, after `until`: the lock ends unpaid. A subscription
    /// returns to the current key of its payer's record; one that names no
    /// signers returns so before `until` as well, once the company has
    /// posted more proposals than it names. The price of a sale
    /// returns to the bid it left, which stands again for those seats while
    /// its own time lasts, and to the payer's current key once that time is
    /// over.
    function unlock(uint256 lockId) external onBook nonReentrant {
        Lock storage k = _locks[lockId];
        if (!k.live) revert NotLive();
        uint256 bidId = k.bidId;
        if (block.timestamp <= k.until && (bidId != 0 || k.set != 0 || !_past(k.posted))) revert TooEarly();
        k.live = false;
        emit Unlocked(lockId, k.deal);
        Bid storage b = _bids[bidId];
        if (bidId != 0 && block.timestamp <= b.until) {
            uint256 n = k.seats;
            b.seats += n;
            emit Restored(bidId, lockId, n);
        } else {
            _send(k.token, _current(k.payer), k.amount);
        }
    }

    // ------------------------------------------------------------------
    // minting on a receipt
    // ------------------------------------------------------------------

    /// Does nothing, reads nothing and takes no lock: a proposal's first
    /// call names here the deal its minting waits on, the signers whose
    /// receipt fires it, and the last second it may be fired, so that all
    /// three are part of what the table votes.
    function note(bytes32 deal, address[] calldata signers, uint256 until) external pure {}

    /// By anyone, through the `until` of the proposal's note: the book
    /// fires the proposal, on the receipt the note names, or with none
    /// where the note names no signers. On the chain where the deal's
    /// subscription stands the same call pays it, on the receipt of the
    /// subscription's own signers, and while a finalized issue that names
    /// the deal stands at the company only where that issue is the proposal
    /// fired (`TooEarly` otherwise); a subscription already returned fires
    /// nothing. A note
    /// with no signers fires a subscription with no signers and no other,
    /// only there, only at a company that records no copy of itself on
    /// another chain, and only where the book itself reads that the
    /// proposal is the minting its subscriber asked for: one call, this
    /// note; no share pulled; one issue, the subscription's seats to its
    /// subscriber with this book as payer at no price; and the proposal
    /// the last the company has posted, the company having posted no more
    /// than the subscription names. A minting whose every element names
    /// this book as payer at no price is fired by no one else. The
    /// company's refusal reverts the call and nothing has happened.
    function mint(uint256 proposalId, bytes[] calldata sigs) external onBook nonReentrant {
        IChelekTable c = IChelekTable(_company);
        IChelekTable.Call[] memory calls = c.callsOf(proposalId);
        if (calls.length == 0 || calls[0].to != address(this)) revert BadNote();
        bytes memory d = calls[0].data;
        if (d.length < 4 || bytes4(d) != this.note.selector) revert BadNote();
        uint256 len = d.length - 4;
        assembly ("memory-safe") {
            d := add(d, 4)
            mstore(d, len)
        }
        (bytes32 deal, address[] memory signers, uint256 until) = abi.decode(d, (bytes32, address[], uint256));
        if (block.timestamp > until) revert TooLate();
        uint256 lockId = _subscribed[deal];
        if (signers.length == 0) {
            _alone();
            if (lockId == 0 || calls.length != 1) revert BadNote();
            Lock storage q = _locks[lockId];
            (,,,,,,,,, uint256 share,) = c.proposalOf(proposalId);
            IChelekTable.Issue[] memory issue = c.issueOf(proposalId);
            // the last proposal posted, and no more posted than the subscription names
            uint256 count = c.proposalCount();
            if (share != 0 || issue.length != 1 || count != proposalId + 1 || count > q.posted) revert BadNote();
            IChelekTable.Issue memory e = issue[0];
            if (e.holder != q.buyer || e.payer != address(this) || e.seats != q.seats || e.amount != 0) {
                revert BadNote();
            }
        } else {
            _receipt(deal, signers, sigs);
        }
        emit MintFired(proposalId, deal);
        if (lockId != 0) {
            Lock storage k = _locks[lockId];
            if (k.live) {
                if (block.timestamp > k.until) revert TooLate();
                uint256 set = k.set;
                if (set == 0) {
                    if (signers.length != 0) revert BadReceipt();
                } else {
                    _receipt(deal, _sets[set], sigs);
                }
                _unheld(proposalId + 1, deal);
                _pay(lockId, k, deal);
            } else if (!k.paid) {
                revert NotLive();
            }
        }
        c.executeProposal(proposalId);
    }

    // ------------------------------------------------------------------
    // views
    // ------------------------------------------------------------------

    /// The company this book belongs to; zero on the logic.
    function company() external view returns (address) {
        return _company;
    }

    function bidCount() external view returns (uint256) {
        return _bidCount;
    }

    /// A standing bid; a zero `bidder` where it is gone. `until` is the
    /// last second it stands, and `posted`, for a bid with no signers, the
    /// most proposals the company may have posted when it is sold into.
    function bidOf(uint256 bidId)
        external
        view
        returns (
            address bidder,
            address payer,
            address token,
            uint256 price,
            uint256 seats,
            uint256 until,
            uint256 posted
        )
    {
        Bid storage b = _bids[bidId];
        return (b.bidder, b.payer, b.token, b.price, b.seats, b.until, b.posted);
    }

    /// The signers a bid names; none where a sale into it settles at once.
    function signersOf(uint256 bidId) external view returns (address[] memory) {
        return _sets[_bids[bidId].set];
    }

    function lockCount() external view returns (uint256) {
        return _lockCount;
    }

    function freezeCount() external view returns (uint256) {
        return _freezeCount;
    }

    /// A hold: whose seats, for whom, how many, the deal and the signers it
    /// waits on, its last second, and whether it still stands.
    function freezeOf(uint256 freezeId)
        external
        view
        returns (
            address seller,
            address to,
            uint256 seats,
            bytes32 deal,
            address[] memory signers,
            uint256 until,
            bool live
        )
    {
        Freeze storage f = _freezes[freezeId];
        return (f.seller, f.to, f.seats, f.deal, _sets[f.set], f.until, f.live);
    }

    /// A lock: its payer, token, amount and payee, the deal and the signers
    /// it waits on (none on the price of a sale, and none on a subscription
    /// that names none), its last second, whether it still stands, and
    /// whether it was paid.
    function lockOf(uint256 lockId)
        external
        view
        returns (
            address payer,
            address token,
            uint256 amount,
            address payee,
            bytes32 deal,
            address[] memory signers,
            uint256 until,
            bool live,
            bool paid
        )
    {
        Lock storage k = _locks[lockId];
        return (k.payer, k.token, k.amount, k.payee, k.deal, _sets[k.set], k.until, k.live, k.paid);
    }

    /// What a lock is for: the seats, whose they will be (the subscriber,
    /// or the bidder of the bid a sale was made into), the bid it left
    /// (zero for a subscription), and, for a subscription with no signers,
    /// the most proposals the company may have posted when it is minted.
    function termsOf(uint256 lockId)
        external
        view
        returns (uint256 seats, address buyer, uint256 bidId, uint256 posted)
    {
        Lock storage k = _locks[lockId];
        return (k.seats, k.buyer, k.bidId, k.posted);
    }

    /// The subscription a deal names on this chain; zero where it names none here.
    function subscriptionOf(bytes32 deal) external view returns (uint256) {
        return _subscribed[deal];
    }
}
