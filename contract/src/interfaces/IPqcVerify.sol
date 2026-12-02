// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice QoreChain PQC Verify precompile (0x...0A01): ML-DSA-87 (Dilithium-5) signature verification.
/// @dev ABI taken from the QoreChain docs (EVM Precompiles). NOTE the argument order: signature BEFORE message.
///      Active on the qorechain-diana testnet; NOT active on mainnet (a call to an inactive address returns
///      empty data, which makes this typed call revert).
interface IPqcVerify {
    /// @param pubkey    2592-byte ML-DSA-87 public key
    /// @param signature 4627-byte ML-DSA-87 signature
    /// @param message   signed message (here: a 32-byte domain-separated digest)
    function pqcVerify(bytes calldata pubkey, bytes calldata signature, bytes calldata message)
        external
        view
        returns (bool valid);
}

/// @notice QoreChain PQC Key Status precompile (0x...0A02): the ML-DSA-87 key an account has registered.
/// @dev `algorithmId` 1 = ML-DSA-87. `possessionProven` is true only if the key was registered with a verified
///      proof of possession; a contract that trusts the key MUST check it (registration alone proves nothing).
interface IPqKeyRegistry {
    function pqcKeyStatus(address account)
        external
        view
        returns (bool registered, uint8 algorithmId, bytes memory pubkey, bool possessionProven);
}