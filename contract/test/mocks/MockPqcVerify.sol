// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IPqcVerify, IPqKeyRegistry} from "../../src/interfaces/IPqcVerify.sol";

/// @notice Test double for the PQC Verify precompile. A "signature" is keccak256(pubkey ++ message).
///         Uses the real argument order: pqcVerify(pubkey, signature, message).
contract MockPqcVerify is IPqcVerify {
    function mockSign(bytes memory pk, bytes32 digest) external pure returns (bytes memory) {
        return abi.encodePacked(keccak256(abi.encodePacked(pk, digest)));
    }

    function pqcVerify(bytes calldata pubkey, bytes calldata signature, bytes calldata message)
        external
        pure
        returns (bool)
    {
        if (signature.length != 32) return false;
        return keccak256(abi.encodePacked(pubkey, message)) == bytes32(signature);
    }
}

/// @notice Test double for the PQC Key Status precompile.
contract MockPqKeyRegistry is IPqKeyRegistry {
    mapping(address => bytes) private _keys;
    mapping(address => bool) private _proven;
    mapping(address => uint8) private _algo;

    /// @dev registers an ML-DSA-87 key with a verified proof of possession
    function register(address account, bytes memory pk) external {
        _keys[account] = pk;
        _proven[account] = true;
        _algo[account] = 1;
    }

    /// @dev registers a key WITHOUT proof of possession (must be rejected by PqAuth)
    function registerUnproven(address account, bytes memory pk) external {
        _keys[account] = pk;
        _proven[account] = false;
        _algo[account] = 1;
    }

    function registerWithAlgorithm(address account, bytes memory pk, uint8 algorithmId) external {
        _keys[account] = pk;
        _proven[account] = true;
        _algo[account] = algorithmId;
    }

    function pqcKeyStatus(address account)
        external
        view
        returns (bool registered, uint8 algorithmId, bytes memory pubkey, bool possessionProven)
    {
        pubkey = _keys[account];
        registered = pubkey.length > 0;
        algorithmId = registered ? _algo[account] : 0;
        possessionProven = _proven[account];
    }
}