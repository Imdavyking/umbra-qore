// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

import {IncrementalMerkleTree} from "./IncrementalMerkleTree.sol";
import {Poseidon2} from "./libraries/Poseidon2.sol";
import {IVerifier} from "./interfaces/IVerifier.sol";
import {IPriceFeed} from "./interfaces/IPriceFeed.sol";
import {IPqcVerify, IPqKeyRegistry} from "./interfaces/IPqcVerify.sol";
import {PqAuth} from "./PqAuth.sol";

/// @title PrivateSwap (Umbra)
/// @notice Solidity port of the Cairo `PrivateSwap` contract.
///         - Fixed-denomination private pool: deposit a commitment, withdraw with a ZK proof.
///         - Optional yield: park a note's funds in an ERC-4626 vault (Vesu vToken on Starknet).
///         - HTLC swap: fBTC (from the private pool) <-> FETH at an oracle-quoted rate.
///
/// Differences from the Cairo version (all marked `PORT:` below):
///   * hashlock = sha256(secret) instead of Starknet Pedersen (no Pedersen on the EVM)
///   * Pragma / Chainlink replaced by a single `IPriceFeed` (use `MockPriceFeed` for testing)
///   * the ZK verifier takes `(proof, publicInputs)` — Barretenberg's Solidity verifier ABI
///   * FETH order ids are derived from the fBTC order id (the Cairo version derived them from the
///     hashlock alone, so two orders sharing a hashlock overwrote each other's FETH lock)
///   * small owner-power / input hardening: see `withdrawFETHAdmin`, `setFbtc`, `setVToken`, `deposit`
///
/// Post-quantum layer (QoreChain `pqcVerify`, see `PqAuth`):
///   * `postFbtcOrder` requires an ML-DSA-87 signature, by the key registered to `aliceFETHDestination`,
///     over every order parameter. The ZK proof binds only the recipient, so without this anyone could
///     copy a mempool proof and post the order with their own hashlock / expiry / seller (order hijack).
///   * `zkWithdrawFbtc` / `startEarning` / `stopEarning` require the recipient's ML-DSA-87 signature.
///   * every admin function requires the owner's ML-DSA-87 signature (one-shot `adminNonce`) on top of
///     `onlyOwner`.
/// The UltraHonk/BN254 membership proof itself is NOT post-quantum; this layer protects authorization.
contract PrivateSwap is IncrementalMerkleTree, Ownable, ReentrancyGuard, PqAuth {
    using SafeERC20 for IERC20;

    // -------------------------------------------------------
    // Types
    // -------------------------------------------------------

    struct FbtcOrder {
        address fbtcSeller;
        address fbtcBuyer;
        address aliceFETHDestination;
        bytes32 hashlock;
        uint256 fbtcAmount;
        uint256 quotedFETHAmount;
        uint256 slippageToleranceBps;
        uint64 expiry;
        uint64 rateExpiry;
        bool isFilled;
        bool isWithdrawn;
        bool isRefunded;
        bool swapInitiated;
        bytes32 secret;
    }

    struct FETHOrder {
        address FETHSeller;
        address FETHBuyer;
        bytes32 hashlock;
        uint256 FETHAmount;
        uint64 expiry;
        bool isWithdrawn;
        bool isRefunded;
        bytes32 fbtcOrderId;
    }

    // -------------------------------------------------------
    // Constants
    // -------------------------------------------------------

    /// @notice Fixed deposit size: 1,000 sat of fBTC (8 decimals).
    uint256 public constant BTC_DENOMINATION = 1_000;

    uint256 public constant FBTC_PRECISION = 1e8;
    uint256 public constant FETH_PRECISION = 1e18;
    uint256 public constant FUSD_PRECISION = 1e6;

    uint32 public constant TREE_DEPTH = 10;

    bytes32 public constant BTC_USD = "BTC/USD";
    bytes32 public constant FETH_USD = "FETH/USD";

    /// @notice 2 weeks — generous for testnet; tighten to 1h for mainnet with a real oracle.
    uint256 public constant MAX_ORACLE_AGE_SECS = 14 days;

    uint64 public constant MIN_EXPIRY_DURATION_SECS = 1 hours;
    uint64 public constant RATE_VALID_FOR_SECS = 1 hours;

    uint256 public constant MIN_SLIPPAGE_BPS = 10;
    uint256 public constant MAX_SLIPPAGE_BPS = 1_000;
    uint256 public constant BPS_DENOMINATOR = 10_000;

    /// @dev 0.0001 FETH. One lot is only 1,000 sat (~$1), so a 1 FETH floor would reject every order at FETH = $4k.
    uint256 public constant MIN_FETH_AMOUNT = 1e14;

    // -------------------------------------------------------
    // Errors
    // -------------------------------------------------------

    error InvalidProof();
    error UnknownRoot();
    error NullifierUsed();
    error CommitmentUsed();
    error CommitmentNotInField();
    error InvalidRecipient();
    error ZeroAddress();
    error BadDecimals();
    error NotAFbtcOrder();
    error NotAFETHOrder();
    error OrderAlreadyFilled();
    error OrderExpired();
    error NotExpiredYet();
    error AlreadyWithdrawn();
    error AlreadyRefunded();
    error SwapStarted();
    error ExpiryTooSoon();
    error BobExpiryTooLong();
    error QuotedRateExpired();
    error SlippageTooHigh();
    error SlippageOutOfRange();
    error FETHAmountTooLow();
    error SecretCannotBeZero();
    error SecretUnknown();
    error InvalidSecret();
    error NotTheBuyer();
    error AlreadyEarning();
    error NotEarning();
    error NotRecipient();
    error VesuNotConfigured();
    error VesuDepositFailed();
    error VaultAssetMismatch();
    error DepositsExist();
    error EarningPositionsExist();
    error ExceedsUnlockedBalance();
    error InvalidPrice();
    error StalePrice();

    // -------------------------------------------------------
    // Storage
    // -------------------------------------------------------

    /// @notice Barretenberg-generated UltraHonk verifier for the Noir membership circuit.
    IVerifier public immutable verifier;
    IERC20 public immutable FETH;

    IERC20 public fbtc;
    IERC20 public fusd;
    /// @notice ERC-4626 vault used for yield (Vesu vToken on Starknet). May be unset (zero).
    IERC4626 public vToken;
    IPriceFeed public priceFeed;

    /// @notice FETH currently locked in unfilled/unsettled FETH orders (never withdrawable by admin).
    uint256 public totalFETHLocked;
    /// @notice Number of notes currently parked in the yield vault.
    uint256 public activeEarningPositions;

    mapping(bytes32 => bool) public commitments;
    mapping(bytes32 => bool) public nullifierHashes;

    mapping(bytes32 => FbtcOrder) private _fbtcOrders;
    mapping(bytes32 => FETHOrder) private _FETHOrders;

    mapping(bytes32 => bool) private _earning;
    mapping(bytes32 => uint256) private _nullifierShares;
    mapping(bytes32 => address) private _yieldRecipient;

    /// @notice Next admin nonce; each PQ-signed admin call consumes one.
    uint256 public adminNonce;

    // -------------------------------------------------------
    // Events
    // -------------------------------------------------------

    event Deposit(bytes32 indexed commitment, uint32 leafIndex, uint64 timestamp);
    event Withdrawal(address indexed recipient, bytes32 indexed nullifierHash, uint256 amount);
    event YieldStarted(bytes32 indexed nullifierHash, address recipient, uint256 shares);
    event YieldStopped(bytes32 indexed nullifierHash, address recipient, uint256 amount);
    event YieldRedeemed(bytes32 indexed nullifierHash, uint256 shares, uint256 fbtcReturned);
    event FbtcOrderPosted(
        bytes32 indexed orderId,
        address fbtcSeller,
        address aliceFETHDestination,
        uint256 fbtcAmount,
        uint256 quotedFETHAmount,
        bytes32 hashlock,
        uint64 expiry,
        uint64 rateExpiry
    );
    event FbtcOrderFilled(
        bytes32 indexed fbtcOrderId,
        bytes32 indexed FETHOrderId,
        address bob,
        uint256 FETHAmountLocked,
        uint64 bobExpiry
    );
    event FbtcWithdrawn(bytes32 indexed orderId, address fbtcBuyer);
    event FETHWithdrawn(bytes32 indexed orderId, address FETHBuyer);
    event FbtcRefunded(bytes32 indexed orderId, address fbtcSeller);
    event FETHRefunded(bytes32 indexed orderId, address FETHSeller);
    event PriceFeedUpdated(address indexed priceFeed);

    // -------------------------------------------------------
    // Constructor
    // -------------------------------------------------------

    /// @param verifier_  Barretenberg UltraHonk verifier (see IVerifier)
    /// @param fbtc_      8-decimal fBTC
    /// @param FETH_      18-decimal token swapped against fBTC
    /// @param fusd_      6-decimal fUSD (only used by `previewBtcForFusd`)
    /// @param vToken_    ERC-4626 vault over fBTC; address(0) disables yield
    /// @param priceFeed_ price source; use MockPriceFeed for testing
    /// @param pqVerifier_ QoreChain `pqcVerify` (ML-DSA-87) verifier
    /// @param pqRegistry_ registry mapping an account to its ML-DSA-87 public key
    constructor(
        IVerifier verifier_,
        IERC20 fbtc_,
        IERC20 FETH_,
        IERC20 fusd_,
        IERC4626 vToken_,
        IPriceFeed priceFeed_,
        IPqcVerify pqVerifier_,
        IPqKeyRegistry pqRegistry_
    ) Ownable(msg.sender) PqAuth(pqVerifier_, pqRegistry_) {
        if (
            address(verifier_) == address(0) || address(fbtc_) == address(0) || address(FETH_) == address(0)
                || address(fusd_) == address(0) || address(priceFeed_) == address(0)
        ) revert ZeroAddress();
        _requireDecimals(fbtc_, 8);
        _requireDecimals(FETH_, 18);
        _requireDecimals(fusd_, 6);

        verifier = verifier_;
        fbtc = fbtc_;
        FETH = FETH_;
        fusd = fusd_;
        vToken = vToken_;
        priceFeed = priceFeed_;

        _initTree(TREE_DEPTH);
    }

    // -------------------------------------------------------
    // DEPOSIT
    // -------------------------------------------------------

    /// @notice Lock BTC_DENOMINATION fBTC against `commitment = Poseidon2(nullifier, secret)`.
    function deposit(bytes32 commitment) external nonReentrant {
        // PORT: reject non-canonical field elements, otherwise `c` and `c + P` would share one leaf.
        if (uint256(commitment) >= Poseidon2.P) revert CommitmentNotInField();
        if (commitments[commitment]) revert CommitmentUsed();

        commitments[commitment] = true;
        uint32 leafIndex = _insert(commitment);
        fbtc.safeTransferFrom(msg.sender, address(this), BTC_DENOMINATION);

        emit Deposit(commitment, leafIndex, uint64(block.timestamp));
    }

    // -------------------------------------------------------
    // ZK WITHDRAW fBTC
    // -------------------------------------------------------

    /// @param proof         UltraHonk proof
    /// @param root          Merkle root the proof was generated against (must be in the root history)
    /// @param nullifierHash Poseidon2(nullifier) — public input
    /// @param recipient     Receives the fBTC; bound to the proof via Poseidon2(recipient)
    /// @param pqSig         ML-DSA-87 signature by `recipient`'s registered key over `withdrawDigest`
    function zkWithdrawFbtc(
        bytes calldata proof,
        bytes32 root,
        bytes32 nullifierHash,
        address recipient,
        bytes calldata pqSig
    ) external nonReentrant {
        if (recipient == address(0)) revert InvalidRecipient();
        _requirePq(recipient, withdrawDigest(msg.sender, nullifierHash, recipient), pqSig);
        _verifyAndConsume(proof, root, nullifierHash, recipient);

        fbtc.safeTransfer(recipient, BTC_DENOMINATION);

        emit Withdrawal(recipient, nullifierHash, BTC_DENOMINATION);
    }

    // -------------------------------------------------------
    // YIELD (ERC-4626 vault)
    // -------------------------------------------------------

    /// @notice Consume a note and park its fBTC in the yield vault. Only `recipient` can later exit.
    ///         `pqSig` is the recipient's ML-DSA-87 signature over `startEarningDigest`.
    function startEarning(
        bytes calldata proof,
        bytes32 root,
        bytes32 nullifierHash,
        address recipient,
        bytes calldata pqSig
    ) external nonReentrant {
        if (recipient == address(0)) revert InvalidRecipient();
        _requirePq(recipient, startEarningDigest(msg.sender, nullifierHash, recipient), pqSig);
        _verifyAndConsume(proof, root, nullifierHash, recipient);
        if (_earning[nullifierHash]) revert AlreadyEarning();

        IERC4626 vault = vToken;
        if (address(vault) == address(0)) revert VesuNotConfigured();
        if (vault.asset() != address(fbtc)) revert VaultAssetMismatch();

        fbtc.forceApprove(address(vault), BTC_DENOMINATION);
        uint256 shares = vault.deposit(BTC_DENOMINATION, address(this));
        if (shares == 0) revert VesuDepositFailed();

        _earning[nullifierHash] = true;
        _nullifierShares[nullifierHash] = shares;
        _yieldRecipient[nullifierHash] = recipient;
        ++activeEarningPositions;

        emit YieldStarted(nullifierHash, recipient, shares);
    }

    /// @notice Redeem the vault position and send principal + yield to the locked-in recipient.
    ///         Requires the recipient's ML-DSA-87 signature over `stopEarningDigest` in addition to `msg.sender`.
    function stopEarning(bytes32 nullifierHash, bytes calldata pqSig) external nonReentrant {
        address recipient = _yieldRecipient[nullifierHash];
        if (recipient == address(0)) revert NotEarning();
        if (msg.sender != recipient) revert NotRecipient();
        if (!_earning[nullifierHash]) revert NotEarning();
        _requirePq(recipient, stopEarningDigest(msg.sender, nullifierHash), pqSig);

        uint256 shares = _nullifierShares[nullifierHash];
        _earning[nullifierHash] = false;
        _nullifierShares[nullifierHash] = 0;
        _yieldRecipient[nullifierHash] = address(0);
        --activeEarningPositions;

        uint256 amount = vToken.redeem(shares, address(this), address(this));
        emit YieldRedeemed(nullifierHash, shares, amount);

        fbtc.safeTransfer(recipient, amount);
        emit YieldStopped(nullifierHash, recipient, amount);
    }

    // -------------------------------------------------------
    // HTLC SWAP: fBTC (Alice) -> FETH (Bob)
    // -------------------------------------------------------

    /// @notice Alice consumes a note and posts a fBTC sell order at the current oracle rate.
    ///         The order id is `nullifierHash`.
    /// @param aliceFETHDestination Receives the FETH; bound to the proof like a withdrawal recipient
    /// @param hashlock             sha256(secret) — see `hashSecret`
    /// @param expiry               Alice's refund time; Bob's expiry must be strictly earlier
    /// @param slippageToleranceBps Max price drop between quote and fill, 10..1000 bps
    /// @param pqSig                ML-DSA-87 signature by `aliceFETHDestination`'s registered key over
    ///                             `orderDigest(msg.sender, nullifierHash, aliceFETHDestination, hashlock,
    ///                             expiry, slippageToleranceBps)`. The proof binds only the destination, so
    ///                             this is what stops a mempool copycat from posting the order with their own
    ///                             hashlock / expiry / seller. The attacker cannot sign for Alice's destination.
    function postFbtcOrder(
        bytes calldata proof,
        bytes32 root,
        bytes32 nullifierHash,
        address aliceFETHDestination,
        bytes32 hashlock,
        uint64 expiry,
        uint256 slippageToleranceBps,
        bytes calldata pqSig
    ) external nonReentrant {
        if (hashlock == _hashSecret(bytes32(0))) revert SecretCannotBeZero();
        if (aliceFETHDestination == address(0)) revert InvalidRecipient();
        _requirePq(
            aliceFETHDestination,
            orderDigest(msg.sender, nullifierHash, aliceFETHDestination, hashlock, expiry, slippageToleranceBps),
            pqSig
        );

        uint64 nowTs = uint64(block.timestamp);
        if (expiry < nowTs + MIN_EXPIRY_DURATION_SECS) revert ExpiryTooSoon();
        if (slippageToleranceBps < MIN_SLIPPAGE_BPS || slippageToleranceBps > MAX_SLIPPAGE_BPS) {
            revert SlippageOutOfRange();
        }

        uint256 quoted = getQuotedFETHAmount();
        if (quoted < MIN_FETH_AMOUNT) revert FETHAmountTooLow();

        _verifyAndConsume(proof, root, nullifierHash, aliceFETHDestination);

        FbtcOrder storage o = _fbtcOrders[nullifierHash];
        o.fbtcSeller = msg.sender;
        o.aliceFETHDestination = aliceFETHDestination;
        o.hashlock = hashlock;
        o.fbtcAmount = BTC_DENOMINATION;
        o.quotedFETHAmount = quoted;
        o.slippageToleranceBps = slippageToleranceBps;
        o.expiry = expiry;
        o.rateExpiry = nowTs + RATE_VALID_FOR_SECS;

        emit FbtcOrderPosted(
            nullifierHash,
            msg.sender,
            aliceFETHDestination,
            BTC_DENOMINATION,
            quoted,
            hashlock,
            expiry,
            nowTs + RATE_VALID_FOR_SECS
        );
    }

    /// @notice Bob locks FETH at the live rate against Alice's order. Needs a prior FETH approval.
    function fillFbtcOrder(bytes32 fbtcOrderId, uint64 bobExpiry) external nonReentrant {
        FbtcOrder storage order = _fbtcOrders[fbtcOrderId];
        uint64 nowTs = uint64(block.timestamp);

        if (order.fbtcAmount == 0) revert NotAFbtcOrder();
        if (order.isFilled) revert OrderAlreadyFilled();
        if (order.isRefunded) revert AlreadyRefunded();
        if (order.isWithdrawn) revert AlreadyWithdrawn();
        if (nowTs >= order.expiry) revert OrderExpired();
        if (nowTs > order.rateExpiry) revert QuotedRateExpired();
        if (bobExpiry >= order.expiry) revert BobExpiryTooLong();
        if (bobExpiry < nowTs + MIN_EXPIRY_DURATION_SECS) revert ExpiryTooSoon();

        uint256 liveFETHAmount = (getBtcFETHRate() * order.fbtcAmount) / FBTC_PRECISION;
        if (liveFETHAmount < MIN_FETH_AMOUNT) revert FETHAmountTooLow();

        uint256 minAcceptable =
            (order.quotedFETHAmount * (BPS_DENOMINATOR - order.slippageToleranceBps)) / BPS_DENOMINATOR;
        if (liveFETHAmount < minAcceptable) revert SlippageTooHigh();

        order.fbtcBuyer = msg.sender;
        order.isFilled = true;

        // PORT: derived from the fBTC order id (unique per order), not the hashlock alone.
        bytes32 FETHOrderId = FETHOrderIdFor(fbtcOrderId);
        FETHOrder storage s = _FETHOrders[FETHOrderId];
        s.FETHSeller = msg.sender;
        s.FETHBuyer = order.aliceFETHDestination;
        s.hashlock = order.hashlock;
        s.FETHAmount = liveFETHAmount;
        s.expiry = bobExpiry;
        s.fbtcOrderId = fbtcOrderId;

        totalFETHLocked += liveFETHAmount;
        FETH.safeTransferFrom(msg.sender, address(this), liveFETHAmount);

        emit FbtcOrderFilled(fbtcOrderId, FETHOrderId, msg.sender, liveFETHAmount, bobExpiry);
    }

    /// @notice Bob claims the fBTC once Alice has revealed the secret via `withdrawFETH`.
    function withdrawFbtc(bytes32 fbtcOrderId) external nonReentrant {
        FbtcOrder storage order = _fbtcOrders[fbtcOrderId];

        if (order.isWithdrawn) revert AlreadyWithdrawn();
        if (order.isRefunded) revert AlreadyRefunded();
        if (order.fbtcBuyer != msg.sender) revert NotTheBuyer();
        if (order.secret == bytes32(0)) revert SecretUnknown();
        if (block.timestamp >= order.expiry && !order.swapInitiated) revert OrderExpired();
        if (_hashSecret(order.secret) != order.hashlock) revert InvalidSecret();

        order.isWithdrawn = true;
        fbtc.safeTransfer(msg.sender, order.fbtcAmount);

        emit FbtcWithdrawn(fbtcOrderId, msg.sender);
    }

    /// @notice Alice claims the FETH, which publishes `secret` on-chain for Bob.
    function withdrawFETH(bytes32 FETHOrderId, bytes32 secret) external nonReentrant {
        FETHOrder storage order = _FETHOrders[FETHOrderId];

        if (secret == bytes32(0)) revert SecretCannotBeZero();
        if (order.isWithdrawn) revert AlreadyWithdrawn();
        if (order.isRefunded) revert AlreadyRefunded();
        if (order.FETHBuyer != msg.sender) revert NotTheBuyer();
        if (block.timestamp >= order.expiry) revert OrderExpired();
        if (_hashSecret(secret) != order.hashlock) revert InvalidSecret();

        FbtcOrder storage fbtcOrder = _fbtcOrders[order.fbtcOrderId];
        fbtcOrder.swapInitiated = true;
        fbtcOrder.secret = secret;

        order.isWithdrawn = true;
        totalFETHLocked -= order.FETHAmount;
        FETH.safeTransfer(msg.sender, order.FETHAmount);

        emit FETHWithdrawn(FETHOrderId, msg.sender);
    }

    /// @notice Alice's fBTC returns to the seller after expiry, unless the secret was revealed.
    function refundFbtc(bytes32 fbtcOrderId) external nonReentrant {
        FbtcOrder storage order = _fbtcOrders[fbtcOrderId];

        if (order.fbtcAmount == 0) revert NotAFbtcOrder();
        if (order.isWithdrawn) revert AlreadyWithdrawn();
        if (order.isRefunded) revert AlreadyRefunded();
        if (order.swapInitiated) revert SwapStarted();
        if (block.timestamp < order.expiry) revert NotExpiredYet();

        order.isRefunded = true;
        fbtc.safeTransfer(order.fbtcSeller, order.fbtcAmount);

        emit FbtcRefunded(fbtcOrderId, order.fbtcSeller);
    }

    /// @notice Bob's FETH returns to him after his expiry if Alice never claimed it.
    function refundFETH(bytes32 FETHOrderId) external nonReentrant {
        FETHOrder storage order = _FETHOrders[FETHOrderId];

        if (order.FETHAmount == 0) revert NotAFETHOrder();
        if (order.isWithdrawn) revert AlreadyWithdrawn();
        if (order.isRefunded) revert AlreadyRefunded();
        if (block.timestamp < order.expiry) revert NotExpiredYet();

        order.isRefunded = true;
        totalFETHLocked -= order.FETHAmount;
        FETH.safeTransfer(order.FETHSeller, order.FETHAmount);

        emit FETHRefunded(FETHOrderId, order.FETHSeller);
    }

    // -------------------------------------------------------
    // Views
    // -------------------------------------------------------

    function getFbtcOrder(bytes32 orderId) external view returns (FbtcOrder memory) {
        return _fbtcOrders[orderId];
    }

    function getFETHOrder(bytes32 orderId) external view returns (FETHOrder memory) {
        return _FETHOrders[orderId];
    }

    /// @notice FETH order id for a given fBTC order id.
    function FETHOrderIdFor(bytes32 fbtcOrderId) public pure returns (bytes32) {
        return keccak256(abi.encodePacked(fbtcOrderId, "fill"));
    }

    /// @notice Hashlock for a secret: sha256(secret). Alice's `hashlock` must equal this.
    function hashSecret(bytes32 secret) external pure returns (bytes32) {
        return _hashSecret(secret);
    }

    /// @notice Poseidon2(recipient) as the circuit computes it (address interpreted as a field element).
    function recipientHash(address recipient) external pure returns (bytes32) {
        return bytes32(Poseidon2.hash1(uint256(uint160(recipient))));
    }

    // -------------------------------------------------------
    // PQ digests (what clients sign with ML-DSA-87)
    // -------------------------------------------------------

    function orderDigest(
        address sender,
        bytes32 nullifierHash,
        address aliceFETHDestination,
        bytes32 hashlock,
        uint64 expiry,
        uint256 slippageToleranceBps
    ) public view returns (bytes32) {
        return _pqDigest(
            ACT_POST_ORDER,
            abi.encode(sender, nullifierHash, aliceFETHDestination, hashlock, expiry, slippageToleranceBps)
        );
    }

    function withdrawDigest(address sender, bytes32 nullifierHash, address recipient) public view returns (bytes32) {
        return _pqDigest(ACT_WITHDRAW, abi.encode(sender, nullifierHash, recipient));
    }

    function startEarningDigest(address sender, bytes32 nullifierHash, address recipient)
        public
        view
        returns (bytes32)
    {
        return _pqDigest(ACT_START_EARNING, abi.encode(sender, nullifierHash, recipient));
    }

    function stopEarningDigest(address sender, bytes32 nullifierHash) public view returns (bytes32) {
        return _pqDigest(ACT_STOP_EARNING, abi.encode(sender, nullifierHash));
    }

    /// @param action one of the ACT_* admin tags; `params` is `abi.encode` of the call's arguments
    ///               (setFbtc/setFusd: token, setVToken: vault, setPriceFeed: feed,
    ///               withdrawFETHAdmin: amount, recipient)
    function adminDigest(bytes32 action, bytes memory params, uint256 nonce) public view returns (bytes32) {
        return _pqDigest(action, abi.encode(params, nonce));
    }

    function isEarning(bytes32 nullifierHash) external view returns (bool) {
        return _earning[nullifierHash];
    }

    function getYieldRecipient(bytes32 nullifierHash) external view returns (address) {
        return _yieldRecipient[nullifierHash];
    }

    function getYieldBalance(bytes32 nullifierHash) external view returns (uint256) {
        if (!_earning[nullifierHash]) return 0;
        IERC4626 vault = vToken;
        if (address(vault) == address(0)) return 0;
        return vault.convertToAssets(_nullifierShares[nullifierHash]);
    }

    function getBtcUsdPrice() external view returns (uint256 price, uint8 decimals) {
        return _fetchPrice(BTC_USD);
    }

    function getFETHUsdPrice() external view returns (uint256 price, uint8 decimals) {
        return _fetchPrice(FETH_USD);
    }

    /// @notice FETH (18 decimals) per 1 BTC, scaled by 1e18.
    function getBtcFETHRate() public view returns (uint256) {
        (uint256 btcUsd, uint8 btcDec) = _fetchPrice(BTC_USD);
        (uint256 FETHUsd, uint8 FETHDec) = _fetchPrice(FETH_USD);
        return (btcUsd * 10 ** uint256(FETHDec) * FETH_PRECISION) / (FETHUsd * 10 ** uint256(btcDec));
    }

    /// @notice FETH owed for one lot (BTC_DENOMINATION) at the current price.
    function getQuotedFETHAmount() public view returns (uint256) {
        return (getBtcFETHRate() * BTC_DENOMINATION) / FBTC_PRECISION;
    }

    /// @notice How much fBTC (8 decimals) a FUSD amount (6 decimals) buys at the current price.
    function previewBtcForFusd(uint256 fusdAmount) external view returns (uint256) {
        (uint256 btcUsd, uint8 btcDec) = _fetchPrice(BTC_USD);
        return (fusdAmount * FBTC_PRECISION * 10 ** uint256(btcDec)) / (btcUsd * FUSD_PRECISION);
    }

    // -------------------------------------------------------
    // Admin
    // -------------------------------------------------------

    /// @dev PORT: only before the first deposit — swapping the pool token afterwards would strand funds.
    function setFbtc(IERC20 token, bytes calldata pqSig) external onlyOwner {
        _requireAdminPq(ACT_SET_FBTC, abi.encode(token), pqSig);
        if (nextLeafIndex() != 0) revert DepositsExist();
        if (address(token) == address(0)) revert ZeroAddress();
        _requireDecimals(token, 8);
        fbtc = token;
    }

    /// @dev PORT: only while no note is parked in the current vault. Pass address(0) to disable yield.
    function setVToken(IERC4626 vault, bytes calldata pqSig) external onlyOwner {
        _requireAdminPq(ACT_SET_VTOKEN, abi.encode(vault), pqSig);
        if (activeEarningPositions != 0) revert EarningPositionsExist();
        vToken = vault;
    }

    function setFusd(IERC20 token, bytes calldata pqSig) external onlyOwner {
        _requireAdminPq(ACT_SET_FUSD, abi.encode(token), pqSig);
        if (address(token) == address(0)) revert ZeroAddress();
        _requireDecimals(token, 6);
        fusd = token;
    }

    function setPriceFeed(IPriceFeed feed, bytes calldata pqSig) external onlyOwner {
        _requireAdminPq(ACT_SET_PRICE_FEED, abi.encode(feed), pqSig);
        if (address(feed) == address(0)) revert ZeroAddress();
        priceFeed = feed;
        emit PriceFeedUpdated(address(feed));
    }

    /// @notice Sweep FETH that is not locked in an order.
    /// @dev PORT: capped at balance - totalFETHLocked, so the owner cannot touch Bob's locked FETH.
    function withdrawFETHAdmin(uint256 amount, address recipient, bytes calldata pqSig)
        external
        onlyOwner
        nonReentrant
    {
        _requireAdminPq(ACT_WITHDRAW_FETH_ADMIN, abi.encode(amount, recipient), pqSig);
        if (recipient == address(0)) revert ZeroAddress();
        uint256 bal = FETH.balanceOf(address(this));
        uint256 free = bal > totalFETHLocked ? bal - totalFETHLocked : 0;
        if (amount > free) revert ExceedsUnlockedBalance();
        FETH.safeTransfer(recipient, amount);
    }

    // -------------------------------------------------------
    // Internal
    // -------------------------------------------------------

    /// @dev Admin calls need the owner's ML-DSA-87 signature over (action, params, adminNonce); the nonce
    ///      is consumed first so a signature works exactly once.
    function _requireAdminPq(bytes32 action, bytes memory params, bytes calldata pqSig) private {
        uint256 nonce = adminNonce++;
        _requirePq(owner(), adminDigest(action, params, nonce), pqSig);
    }

    /// @dev Checks root + nullifier, marks the nullifier spent, then verifies the proof against the
    ///      public inputs [root, nullifierHash, Poseidon2(recipient)]. Binding the recipient hash
    ///      prevents anyone from replaying a mempool proof with a different destination.
    function _verifyAndConsume(bytes calldata proof, bytes32 root, bytes32 nullifierHash, address recipient) private {
        if (!isKnownRoot(root)) revert UnknownRoot();
        if (nullifierHashes[nullifierHash]) revert NullifierUsed();
        nullifierHashes[nullifierHash] = true;

        bytes32[] memory publicInputs = new bytes32[](3);
        publicInputs[0] = root;
        publicInputs[1] = nullifierHash;
        publicInputs[2] = bytes32(Poseidon2.hash1(uint256(uint160(recipient))));

        if (!verifier.verify(proof, publicInputs)) revert InvalidProof();
    }

    function _fetchPrice(bytes32 assetKey) private view returns (uint256 price, uint8 decimals) {
        uint256 updatedAt;
        (price, decimals, updatedAt) = priceFeed.getPrice(assetKey);
        if (price == 0) revert InvalidPrice();
        if (updatedAt + MAX_ORACLE_AGE_SECS < block.timestamp) revert StalePrice();
    }

    /// @dev PORT: sha256 replaces Starknet's Pedersen hash.
    function _hashSecret(bytes32 secret) private pure returns (bytes32) {
        return sha256(abi.encodePacked(secret));
    }

    function _requireDecimals(IERC20 token, uint8 expected) private view {
        if (IERC20Metadata(address(token)).decimals() != expected) revert BadDecimals();
    }
}