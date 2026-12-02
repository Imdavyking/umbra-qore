// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IPqcVerify, IPqKeyRegistry} from "./interfaces/IPqcVerify.sol";

/// @title PqAuth
/// @notice Post-quantum authorization for sensitive actions. An action is authorized only if an
///         ML-DSA-87 signature over a domain-separated digest verifies (via QoreChain's `pqcVerify`)
///         against the key that the PQC Key Status precompile (`pqRegistry`) holds for a named signer.
///
///         Digests commit to the chain id and this contract's address, so a signature cannot be replayed
///         on another chain or deployment. Replay within the contract is prevented by the caller: user
///         actions commit to a one-shot `nullifierHash`; admin actions commit to `adminNonce`.
abstract contract PqAuth {
    IPqcVerify public immutable pqVerifier;
    IPqKeyRegistry public immutable pqRegistry;

    /// @dev Domain tag mixed into every digest.
    bytes32 internal constant PQ_DOMAIN = keccak256("UmbraSwap.PQ.v1");

    // Action tags (one per protected entry point).
    bytes32 public constant ACT_POST_ORDER = keccak256("postFbtcOrder");
    bytes32 public constant ACT_WITHDRAW = keccak256("zkWithdrawFbtc");
    bytes32 public constant ACT_START_EARNING = keccak256("startEarning");
    bytes32 public constant ACT_STOP_EARNING = keccak256("stopEarning");
    bytes32 public constant ACT_SET_FBTC = keccak256("setFbtc");
    bytes32 public constant ACT_SET_VTOKEN = keccak256("setVToken");
    bytes32 public constant ACT_SET_FUSD = keccak256("setFusd");
    bytes32 public constant ACT_SET_PRICE_FEED = keccak256("setPriceFeed");
    bytes32 public constant ACT_WITHDRAW_FETH_ADMIN = keccak256("withdrawFETHAdmin");

    error PqKeyNotRegistered(address signer);
    error PqKeyNotProven(address signer);
    error PqUnsupportedAlgorithm(address signer, uint8 algorithmId);
    error InvalidPqSignature(address signer);

    /// @dev PQC Key Status `algorithmId` for ML-DSA-87.
    uint8 internal constant PQ_ALGO_ML_DSA_87 = 1;
    error PqZeroAddress();

    constructor(IPqcVerify pqVerifier_, IPqKeyRegistry pqRegistry_) {
        if (address(pqVerifier_) == address(0) || address(pqRegistry_) == address(0)) revert PqZeroAddress();
        pqVerifier = pqVerifier_;
        pqRegistry = pqRegistry_;
    }

    /// @dev Reverts unless `signature` is a valid ML-DSA-87 signature by `signer`'s registered key over `digest`.
    ///      The key must be registered, be ML-DSA-87, and have a verified proof of possession.
    function _requirePq(address signer, bytes32 digest, bytes calldata signature) internal view {
        (bool registered, uint8 algorithmId, bytes memory pk, bool possessionProven) = pqRegistry.pqcKeyStatus(signer);
        if (!registered || pk.length == 0) revert PqKeyNotRegistered(signer);
        if (algorithmId != PQ_ALGO_ML_DSA_87) revert PqUnsupportedAlgorithm(signer, algorithmId);
        if (!possessionProven) revert PqKeyNotProven(signer);
        // precompile argument order: (pubkey, signature, message)
        if (!pqVerifier.pqcVerify(pk, signature, abi.encodePacked(digest))) revert InvalidPqSignature(signer);
    }

    /// @dev Domain-separated digest: keccak256(domain, chainid, this, action, payload).
    function _pqDigest(bytes32 action, bytes memory payload) internal view returns (bytes32) {
        return keccak256(abi.encode(PQ_DOMAIN, block.chainid, address(this), action, payload));
    }
}