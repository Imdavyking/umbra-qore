// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Poseidon2} from "./libraries/Poseidon2.sol";

/// @title Incremental Merkle tree (Poseidon2 / BN254)
/// @notice Solidity port of `IncrementalMerkleTreeComponent` from the Cairo contracts.
///         Append-only, fixed depth, with a 30-root history so proofs generated against a
///         slightly older root remain valid after new deposits land.
abstract contract IncrementalMerkleTree {
    uint32 public constant ROOT_HISTORY_SIZE = 30;

    error DepthZero();
    error DepthTooLarge();
    error TreeFull();

    uint32 private _depth;
    uint32 private _currentRootIndex;
    uint32 private _nextLeafIndex;

    uint256[30] private _roots; // circular buffer of the last ROOT_HISTORY_SIZE roots
    uint256[32] private _cachedSubtrees; // cached left siblings per level

    // Precomputed Poseidon2 zero subtrees (BN254):
    //   zeros(0) = Poseidon2(0),  zeros(i) = Poseidon2(zeros(i-1), zeros(i-1))
    bytes private constant ZEROS = hex"0d823319708ab99ec915efd4f7e03d11ca1790918e8f04cd14100aceca2aa9ff170a9598425eb05eb8dc06986c6afc717811e874326a79576c02d338bdf14f13273b1a40397b618dac2fc66ceb71399a3e1a60341e546e053cbfa5995e824caf16bf9b1fb2dfa9d88cfb1752d6937a1594d257c2053dff3cb971016bfcffe2a1"
        hex"1288271e1f93a29fa6e748b7468a77a9b8fc3db6b216ce5fc2601fc3e9bd6b361d47548adec1068354d163be4ffa348ca89f079b039c9191378584abd79edeca0b98a89e6827ef697b8fb2e280a2342d61db1eb5efc229f5f4a77fb333b80bef231555e37e6b206f43fdcd4d660c47442d76aab1ef552aef6db45f3f9cf2e955"
        hex"03d0dc8c92e2844abcc5fdefe8cb67d93034de0862943990b09c6b8e3fa27a861d51ac275f47f10e592b8e690fd3b28a76106893ac3e60cd7b2a3a443f4e835516b671eb844a8e4e463e820e26560357edee4ecfdbf5d7b0a28799911505088d115ea0c2f132c5914d5bb737af6eed04115a3896f0d65e12e761ca560083da15"
        hex"139a5b42099806c76efb52da0ec1dde06a836bf6f87ef7ab4bac7d00637e28f00804853482335a6533eb6a4ddfc215a08026db413d247a7695e807e38debea8e2f0b264ab5f5630b591af93d93ec2dfed28eef017b251e40905cdf7983689803170fc161bf1b9610bf196c173bdae82c4adfd93888dc317f5010822a3ba9ebee"
        hex"0b2e7665b17622cc0243b6fa35110aa7dd0ee3cc9409650172aa786ca597143912d5a033cbeff854c5ba0c5628ac4628104be6ab370699a1b2b4209e518b0ac51bc59846eb7eafafc85ba9a99a89562763735322e4255b7c1788a8fe8b90bf5d1b9421fbd79f6972a348a3dd4721781ec25a5d8d27342942ae00aba80a3904d4"
        hex"087fde1c4c9c27c347f347083139eee8759179d255ec8381c02298d3d6ccd2331e26b1884cb500b5e6bbfdeedbdca34b961caf3fa9839ea794bfc7f87d10b3f109fc1a538b88bda55a53253c62c153e67e8289729afd9b8bfd3f46f5eecd5a7214cd0edec3423652211db5210475a230ca4771cd1e45315bcd6ea640f14077e2"
        hex"1d776a76bc76f4305ef0b0b27a58a9565864fe1b9f2a198e8247b3e599e036ca1f93e3103fed2d3bd056c3ac49b4a0728578be33595959788fa25514cdb5d42f138b0576ee7346fb3f6cfb632f92ae206395824b9333a183c15470404c977a3b0745de8522abfcd24bd50875865592f73a190070b4cb3d8976e3dbff8fdb7f3d"
        hex"2ffb8c798b9dd2645e9187858cb92a86c86dcd1138f5d610c33df2696f5f68602612a1395168260c9999287df0e3c3f1b0d8e008e90cd15941e4c2df08a68a5a10ebedce66a910039c8edb2cd832d6a9857648ccff5e99b5d08009b44b088edf213fb841f9de06958cf4403477bdbff7c59d6249daabfee147f853db7c808082";

    // -------------------------------------------------------
    // Views
    // -------------------------------------------------------

    function currentRoot() public view returns (bytes32) {
        return bytes32(_roots[_currentRootIndex]);
    }

    function nextLeafIndex() public view returns (uint32) {
        return _nextLeafIndex;
    }

    function treeDepth() public view returns (uint32) {
        return _depth;
    }

    /// @notice True if `root` is one of the last ROOT_HISTORY_SIZE roots.
    function isKnownRoot(bytes32 root) public view returns (bool) {
        if (root == bytes32(0)) return false;

        uint32 current = _currentRootIndex;
        uint32 i = current;
        uint256 r = uint256(root);
        do {
            if (_roots[i] == r) return true;
            // walk backwards through the circular buffer
            i = i == 0 ? ROOT_HISTORY_SIZE - 1 : i - 1;
        } while (i != current);
        return false;
    }

    // -------------------------------------------------------
    // Internal
    // -------------------------------------------------------

    /// @dev Call once from the constructor.
    function _initTree(uint32 depth) internal {
        if (depth == 0) revert DepthZero();
        if (depth >= 32) revert DepthTooLarge();
        _depth = depth;
        _roots[0] = _zero(ZEROS, depth); // root of the empty tree
    }

    /// @dev Inserts a leaf and returns its index.
    function _insert(bytes32 leaf) internal returns (uint32) {
        uint32 next = _nextLeafIndex;
        uint32 depth = _depth;
        if (next >= (uint32(1) << depth)) revert TreeFull();

        bytes memory zs = ZEROS;
        uint256 currentIndex = next;
        uint256 currentHash = uint256(leaf);

        for (uint256 i = 0; i < depth; ++i) {
            uint256 left;
            uint256 right;
            if (currentIndex & 1 == 0) {
                // left child: right sibling is an empty subtree
                _cachedSubtrees[i] = currentHash;
                left = currentHash;
                right = _zero(zs, i);
            } else {
                // right child: left sibling was cached when it was inserted
                left = _cachedSubtrees[i];
                right = currentHash;
            }
            currentHash = Poseidon2.hash2(left, right);
            currentIndex >>= 1;
        }

        uint32 newRootIndex = (_currentRootIndex + 1) % ROOT_HISTORY_SIZE;
        _currentRootIndex = newRootIndex;
        _roots[newRootIndex] = currentHash;
        _nextLeafIndex = next + 1;

        return next;
    }

    function _zero(bytes memory zs, uint256 level) private pure returns (uint256 z) {
        assembly ("memory-safe") {
            z := mload(add(add(zs, 32), mul(level, 32)))
        }
    }
}
