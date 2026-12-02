// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Interface of the Solidity verifier emitted by Barretenberg for the Umbra Noir circuit:
///           bb write_solidity_verifier -k vk -t evm -o HonkVerifier.sol   (ultra_keccak_zk_honk)
///         Public inputs, in circuit order: [root, nullifier_hash, recipient_hash].
///         Replaces the Garaga-generated Cairo verifier. bb's verifier may revert on a bad proof
///         instead of returning false; either way the calling transaction fails.
interface IVerifier {
    function verify(bytes calldata proof, bytes32[] calldata publicInputs) external view returns (bool);
}
