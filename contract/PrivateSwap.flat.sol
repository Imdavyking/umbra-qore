// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20 ^0.8.24;

// lib/openzeppelin-contracts/contracts/utils/Context.sol

// OpenZeppelin Contracts (last updated v5.0.1) (utils/Context.sol)

/**
 * @dev Provides information about the current execution context, including the
 * sender of the transaction and its data. While these are generally available
 * via msg.sender and msg.data, they should not be accessed in such a direct
 * manner, since when dealing with meta-transactions the account sending and
 * paying for execution may not be the actual sender (as far as an application
 * is concerned).
 *
 * This contract is only required for intermediate, library-like contracts.
 */
abstract contract Context {
    function _msgSender() internal view virtual returns (address) {
        return msg.sender;
    }

    function _msgData() internal view virtual returns (bytes calldata) {
        return msg.data;
    }

    function _contextSuffixLength() internal view virtual returns (uint256) {
        return 0;
    }
}

// lib/openzeppelin-contracts/contracts/utils/Errors.sol

// OpenZeppelin Contracts (last updated v5.1.0) (utils/Errors.sol)

/**
 * @dev Collection of common custom errors used in multiple contracts
 *
 * IMPORTANT: Backwards compatibility is not guaranteed in future versions of the library.
 * It is recommended to avoid relying on the error API for critical functionality.
 *
 * _Available since v5.1._
 */
library Errors {
    /**
     * @dev The ETH balance of the account is not enough to perform the operation.
     */
    error InsufficientBalance(uint256 balance, uint256 needed);

    /**
     * @dev A call to an address target failed. The target may have reverted.
     */
    error FailedCall();

    /**
     * @dev The deployment failed.
     */
    error FailedDeployment();

    /**
     * @dev A necessary precompile is missing.
     */
    error MissingPrecompile(address);
}

// lib/openzeppelin-contracts/contracts/utils/introspection/IERC165.sol

// OpenZeppelin Contracts (last updated v5.1.0) (utils/introspection/IERC165.sol)

/**
 * @dev Interface of the ERC-165 standard, as defined in the
 * https://eips.ethereum.org/EIPS/eip-165[ERC].
 *
 * Implementers can declare support of contract interfaces, which can then be
 * queried by others ({ERC165Checker}).
 *
 * For an implementation, see {ERC165}.
 */
interface IERC165 {
    /**
     * @dev Returns true if this contract implements the interface defined by
     * `interfaceId`. See the corresponding
     * https://eips.ethereum.org/EIPS/eip-165#how-interfaces-are-identified[ERC section]
     * to learn more about how these ids are created.
     *
     * This function call must use less than 30 000 gas.
     */
    function supportsInterface(bytes4 interfaceId) external view returns (bool);
}

// lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol

// OpenZeppelin Contracts (last updated v5.1.0) (token/ERC20/IERC20.sol)

/**
 * @dev Interface of the ERC-20 standard as defined in the ERC.
 */
interface IERC20 {
    /**
     * @dev Emitted when `value` tokens are moved from one account (`from`) to
     * another (`to`).
     *
     * Note that `value` may be zero.
     */
    event Transfer(address indexed from, address indexed to, uint256 value);

    /**
     * @dev Emitted when the allowance of a `spender` for an `owner` is set by
     * a call to {approve}. `value` is the new allowance.
     */
    event Approval(address indexed owner, address indexed spender, uint256 value);

    /**
     * @dev Returns the value of tokens in existence.
     */
    function totalSupply() external view returns (uint256);

    /**
     * @dev Returns the value of tokens owned by `account`.
     */
    function balanceOf(address account) external view returns (uint256);

    /**
     * @dev Moves a `value` amount of tokens from the caller's account to `to`.
     *
     * Returns a boolean value indicating whether the operation succeeded.
     *
     * Emits a {Transfer} event.
     */
    function transfer(address to, uint256 value) external returns (bool);

    /**
     * @dev Returns the remaining number of tokens that `spender` will be
     * allowed to spend on behalf of `owner` through {transferFrom}. This is
     * zero by default.
     *
     * This value changes when {approve} or {transferFrom} are called.
     */
    function allowance(address owner, address spender) external view returns (uint256);

    /**
     * @dev Sets a `value` amount of tokens as the allowance of `spender` over the
     * caller's tokens.
     *
     * Returns a boolean value indicating whether the operation succeeded.
     *
     * IMPORTANT: Beware that changing an allowance with this method brings the risk
     * that someone may use both the old and the new allowance by unfortunate
     * transaction ordering. One possible solution to mitigate this race
     * condition is to first reduce the spender's allowance to 0 and set the
     * desired value afterwards:
     * https://github.com/ethereum/EIPs/issues/20#issuecomment-263524729
     *
     * Emits an {Approval} event.
     */
    function approve(address spender, uint256 value) external returns (bool);

    /**
     * @dev Moves a `value` amount of tokens from `from` to `to` using the
     * allowance mechanism. `value` is then deducted from the caller's
     * allowance.
     *
     * Returns a boolean value indicating whether the operation succeeded.
     *
     * Emits a {Transfer} event.
     */
    function transferFrom(address from, address to, uint256 value) external returns (bool);
}

// src/interfaces/IPqcVerify.sol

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

// src/interfaces/IPriceFeed.sol

/// @notice Minimal price-oracle interface used by PrivateSwap. Replaces the Pragma / Chainlink
///         integration from the Cairo contracts. Implement an adapter around a real oracle
///         (Chainlink AggregatorV3, Pyth, ...) to go live; MockPriceFeed is used for testing.
interface IPriceFeed {
    /// @param assetKey e.g. bytes32("BTC/USD")
    /// @return price     USD price scaled by 10**decimals
    /// @return decimals  decimals of `price`
    /// @return updatedAt unix timestamp of the last update
    function getPrice(bytes32 assetKey) external view returns (uint256 price, uint8 decimals, uint256 updatedAt);
}

// src/interfaces/IVerifier.sol

/// @notice Interface of the Solidity verifier emitted by Barretenberg for the Umbra Noir circuit:
///           bb write_solidity_verifier -k vk -t evm -o HonkVerifier.sol   (ultra_keccak_zk_honk)
///         Public inputs, in circuit order: [root, nullifier_hash, recipient_hash].
///         Replaces the Garaga-generated Cairo verifier. bb's verifier may revert on a bad proof
///         instead of returning false; either way the calling transaction fails.
interface IVerifier {
    function verify(bytes calldata proof, bytes32[] calldata publicInputs) external view returns (bool);
}

// src/libraries/Poseidon2.sol

/// @title Poseidon2 hash over the BN254 scalar field
/// @notice Solidity port of `poseidon2lib.cairo` (itself a port of Noir's `bn254_blackbox_solver`
///         Poseidon2). Parameters: t = 4, rate = 3, 8 full + 56 partial rounds, x^5 s-box.
///         It is bit-compatible with `std::hash::poseidon2` inside the Noir circuit, which is
///         what lets the on-chain Merkle tree and recipient binding match the ZK proof.
/// @dev    All round constants were extracted programmatically from the Cairo source.
///         Inputs are reduced mod P, matching a field element's canonical form.
library Poseidon2 {
    /// @dev BN254 scalar field modulus.
    uint256 internal constant P = 0x30644e72e131a029b85045b68181585d2833e84879b9709143e1f593f0000001;

    // Partial-round constants for rounds 4..59 (56 words). Only state[0] receives a constant.
    bytes private constant INTERNAL_RC = hex"0c6f8f958be0e93053d7fd4fc54512855535ed1539f051dcb43a26fd926361cf123106a93cd17578d426e8128ac9d90aa9e8a00708e296e084dd57e69caaf81126e1ba52ad9285d97dd3ab52f8e840085e8fa83ff1e8f1877b074867cd2dee751cb55cad7bd133de18a64c5c47b9c97cbe4d8b7bf9e095864471537e6a4ae2c5"
        hex"1dcd73e46acd8f8e0e2c7ce04bde7f6d2a53043d5060a41c7143f08e6e9055d0011003e32f6d9c66f5852f05474a4def0cda294a0eb4e9b9b12b9bb4512e55742b1e809ac1d10ab29ad5f20d03a57dfebadfe5903f58bafed7c508dd2287ae8c2539de1785b735999fb4dac35ee17ed0ef995d05ab2fc5faeaa69ae87bcec0a5"
        hex"0c246c5a2ef8ee0126497f222b3e0a0ef4e1c3d41c86d46e43982cb11d77951d192089c4974f68e95408148f7c0632edbb09e6a6ad1a1c2f3f0305f5d03b527b1eae0ad8ab68b2f06a0ee36eeb0d0c058529097d91096b756d8fdc2fb5a60d85179190e5d0e22179e46f8282872abc88db6e2fdc0dee99e69768bd98c5d06bfb"
        hex"29bb9e2c9076732576e9a81c7ac4b83214528f7db00f31bf6cafe794a9b3cd1c225d394e42207599403efd0c2464a90d52652645882aac35b10e590e6e691e08064760623c25c8cf753d238055b444532be13557451c087de09efd454b23fd5910ba3a0e01df92e87f301c4b716d8a394d67f4bf42a75c10922910a78f6b5b87"
        hex"0e070bf53f8451b24f9c6e96b0c2a801cb511bc0c242eb9d361b77693f21471c1b94cd61b051b04dd39755ff93821a73ccd6cb11d2491d8aa7f921014de252fb1d7cb39bafb8c744e148787a2e70230f9d4e917d5713bb050487b5aa7d74070b2ec93189bd1ab4f69117d0fe980c80ff8785c2961829f701bb74ac1f303b17db"
        hex"2db366bfdd36d277a692bb825b86275beac404a19ae07a9082ea46bd83517926062100eb485db06269655cf186a68532985275428450359adc99cec6960711b80761d33c66614aaa570e7f1e8244ca1120243f92fa59e4f900c567bf41f5a59b20fc411a114d13992c2705aa034e3f315d78608a0f7de4ccf7a72e494855ad0d"
        hex"25b5c004a4bdfcb5add9ec4e9ab219ba102c67e8b3effb5fc3a30f317250bc5a23b1822d278ed632a494e58f6df6f5ed038b186d8474155ad87e7dff62b37f4b22734b4c5c3f9493606c4ba9012499bf0f14d13bfcfcccaa16102a29cc2f69e026c0c8fe09eb30b7e27a74dc33492347e5bdff409aa3610254413d3fad795ce5"
        hex"070dd0ccb6bd7bbae88eac03fa1fbb26196be3083a809829bbd626df348ccad912b6595bdb329b6fb043ba78bb28c3bec2c0a6de46d8c5ad6067c4ebfd4250da248d97d7f76283d63bec30e7a5876c11c06fca9b275c671c5e33d95bb7e8d7291a306d439d463b0816fc6fd64cc939318b45eb759ddde4aa106d15d9bd9baaaa"
        hex"28a8f8372e3c38daced7c00421cb4621f4f1b54ddc27821b0d62d3d6ec7c56cf0094975717f9a8a8bb35152f24d43294071ce320c829f388bc852183e1e2ce7e04d5ee4c3aa78f7d80fde60d716480d3593f74d4f653ae83f4103246db2e8d652a6cf5e9aa03d4336349ad6fb8ed2269c7bef54b8822cc76d08495c12efde187"
        hex"2304d31eaab960ba9274da43e19ddeb7f792180808fd6e43baae48d7efcba3f303fd9ac865a4b2a6d5e7009785817249bff08a7e0726fcb4e1c11d39d199f0b000b7258ded52bbda2248404d55ee5044798afc3a209193073f7954d4d63b0b64159f81ada0771799ec38fca2d4bf65ebb13d3a74f3298db36272c5ca65e92d9a"
        hex"1ef90e67437fbc8550237a75bc28e3bb9000130ea25f0c5471e144cf4264431f1e65f838515e5ff0196b49aa41a2d2568df739bc176b08ec95a79ed82932e30d2b1b045def3a166cec6ce768d079ba74b18c844e570e1f826575c1068c94c33f0832e5753ceb0ff6402543b1109229c165dc2d73bef715e3f1c6e07c168bb173"
        hex"02f614e9cedfb3dc6b762ae0a37d41bab1b841c2e8b6451bc5a8e3c390b6ad160e2427d38bd46a60dd640b8e362cad967370ebb777bedff40f6a0be27e7ed7050493630b7c670b6deb7c84d414e7ce79049f0ec098c3c7c50768bbe29214a53a22ead100e8e482674decdab17066c5a26bb1515355d5461a3dc06cc85327cea9"
        hex"25b3e56e655b42cdaae2626ed2554d48583f1ae35626d04de5084e0b6d2a6f161e32752ada8836ef5837a6cde8ff13dbb599c336349e4c584b4fdc0a0cf6f9d02fa2a871c15a387cc50f68f6f3c3455b23c00995f05078f672a9864074d412e52f569b8a9a4424c9278e1db7311e889f54ccbf10661bab7fcd18e7c7a7d83505"
        hex"044cb455110a8fdd531ade530234c518a7df93f7332ffd2144165374b246b43d227808de93906d5d420246157f2e42b191fe8c90adfe118178ddc723a531902502fcca2934e046bc623adead873579865d03781ae090ad4a8579d2e7a68003550ef915f0ac120b876abccceb344a1d36bad3f3c5ab91a8ddcbec2e060d8befac";

    // Full-round constants (4 words per round) for rounds 0..3 followed by rounds 60..63 (32 words).
    bytes private constant EXTERNAL_RC = hex"19b849f69450b06848da1d39bd5e4a4302bb86744edc26238b0878e269ed23e5265ddfe127dd51bd7239347b758f0a1320eb2cc7450acc1dad47f80c8dcf34d6199750ec472f1809e0f66a545e1e51624108ac845015c2aa3dfc36bab497d8aa157ff3fe65ac7208110f06a5f74302b14d743ea25067f0ffd032f787c7f1cdf8"
        hex"2e49c43c4569dd9c5fd35ac45fca33f10b15c590692f8beefe18f4896ac949020e35fb89981890520d4aef2b6d6506c3cb2f0b6973c24fa82731345ffa2d1f1e251ad47cb15c4f1105f109ae5e944f1ba9d9e7806d667ffec6fe723002e0b99613da07dc64d428369873e97160234641f8beb56fdd05e5f3563fa39d9c22df4e"
        hex"0c009b84e650e6d23dc00c7dccef7483a553939689d350cd46e7b89055fd4738011f16b1c63a854f01992e3956f42d8b04eb650c6d535eb0203dec74befdca060ed69e5e383a688f209d9a561daa79612f3f78d0467ad45485df07093f36754904dba94a7b0ce9e221acad41472b6bbe3aec507f5eb3d33f463672264c9f789b"
        hex"0a3f2637d840f3a16eb094271c9d237b6036757d4bb50bf7ce732ff1d4fa28e8259a666f129eea198f8a1c502fdb38fa39b1f075569564b6e54a485d1182323f28bf7459c9b2f4c6d8e7d06a4ee3a47f7745d4271038e5157a32fdf7ede0d6a10a1ca941f057037526ea200f489be8d4c37c85bbcce6a2aeec91bd6941432447"
        hex"1797130f4b7a3e1777eb757bc6f287f6ab0fb85f6be63b09f3b16ef2b1405d380a76225dc04170ae3306c85abab59e608c7f497c20156d4d36c668555decc6e51fffb9ec1992d66ba1e77a7b93209af6f8fa76d48acb664796174b5326a31a5c25721c4fc15a3f2853b57c338fa538d85f8fbba6c6b9c6090611889b797b9c5f"
        hex"0c817fd42d5f7a41215e3d07ba197216adb4c3790705da95eb63b982bfcaf75a13abe3f5239915d39f7e13c2c24970b6df8cf86ce00a22002bc15866e52b5a962106feea546224ea12ef7f39987a46c85c1bc3dc29bdbd7a92cd60acb4d391ce21ca859468a746b6aaa79474a37dab49f1ca5a28c748bc7157e1b3345bb0f959"
        hex"05ccd6255c1e6f0c5cf1f0df934194c62911d14d0321662a8f1a48999e34185b0f0e34a64b70a626e464d846674c4c8816c4fb267fe44fe6ea28678cb09490a40558531a4e25470c6157794ca36d0e9647dbfcfe350d64838f5b1a8a2de0d4bf09d3dca9173ed2faceea125157683d18924cadad3f655a60b72f5864961f1455"
        hex"0328cbd54e8c0913493f866ed03d218bf23f92d68aaec48617d4c722e5bd43352bf07216e2aff0a223a487b1a7094e07e79e7bcc9798c648ee3347dd5329d34b1daf345a58006b736499c583cb76c316d6f78ed6a6dffc82111e11a63fe412df176563472456aaa746b694c60e1823611ef39039b2edc7ff391e6f2293d2c404";

    // Diagonal of the internal (partial-round) matrix.
    uint256 private constant D0 = 0x10dc6e9c006ea38b04b1e03b4bd9490c0d03f98929ca1d7fb56821fd19d3b6e7;
    uint256 private constant D1 = 0x0c28145b6a44df3e0149b3d0a30b3bb599df9756d4dd9b84a86b38cfb45a740b;
    uint256 private constant D2 = 0x00544b8338791518b2c7645a50392798b21f75bb60e3596170067d00141cac15;
    uint256 private constant D3 = 0x222c01175718386f2e2e82eb122789e352e105a3b8fa852613bc534433ee428b;

    // -------------------------------------------------------
    // Public API
    // -------------------------------------------------------

    /// @notice Poseidon2(a) — used for `nullifier_hash` and `recipient_hash` in the circuit.
    function hash1(uint256 a) internal pure returns (uint256) {
        return _permute(a % P, 0, 0, uint256(1) << 64);
    }

    /// @notice Poseidon2(a, b) — used for Merkle tree nodes and `commitment`.
    function hash2(uint256 a, uint256 b) internal pure returns (uint256) {
        return _permute(a % P, b % P, 0, uint256(2) << 64);
    }

    /// @notice Poseidon2(a, b, c).
    function hash3(uint256 a, uint256 b, uint256 c) internal pure returns (uint256) {
        return _permute(a % P, b % P, c % P, uint256(3) << 64);
    }

    // -------------------------------------------------------
    // Permutation
    // -------------------------------------------------------

    // Sponge absorb + single duplex + squeeze collapses to: state = [a, b, c, iv]; permute;
    // output state[0]. (Fixed-length inputs of at most `rate` elements never trigger a 2nd duplex.)
    function _permute(uint256 s0, uint256 s1, uint256 s2, uint256 s3) private pure returns (uint256) {
        bytes memory ext = EXTERNAL_RC;
        bytes memory inner = INTERNAL_RC;

        // initial linear layer
        (s0, s1, s2, s3) = _mdsExternal(s0, s1, s2, s3);

        // first 4 full rounds
        for (uint256 r = 0; r < 4; ++r) {
            (s0, s1, s2, s3) = _fullRound(s0, s1, s2, s3, ext, r * 4);
        }

        // 56 partial rounds
        for (uint256 r = 0; r < 56; ++r) {
            s0 = _sbox(addmod(s0, _word(inner, r), P));

            uint256 sum = addmod(addmod(s0, s1, P), addmod(s2, s3, P), P);
            s0 = addmod(mulmod(s0, D0, P), sum, P);
            s1 = addmod(mulmod(s1, D1, P), sum, P);
            s2 = addmod(mulmod(s2, D2, P), sum, P);
            s3 = addmod(mulmod(s3, D3, P), sum, P);
        }

        // last 4 full rounds (constants live at words 16..31 of EXTERNAL_RC)
        for (uint256 r = 4; r < 8; ++r) {
            (s0, s1, s2, s3) = _fullRound(s0, s1, s2, s3, ext, r * 4);
        }

        return s0;
    }

    function _fullRound(uint256 s0, uint256 s1, uint256 s2, uint256 s3, bytes memory ext, uint256 base)
        private
        pure
        returns (uint256, uint256, uint256, uint256)
    {
        s0 = _sbox(addmod(s0, _word(ext, base), P));
        s1 = _sbox(addmod(s1, _word(ext, base + 1), P));
        s2 = _sbox(addmod(s2, _word(ext, base + 2), P));
        s3 = _sbox(addmod(s3, _word(ext, base + 3), P));
        return _mdsExternal(s0, s1, s2, s3);
    }

    /// @dev Reads the `i`-th 32-byte word of a `bytes` blob.
    function _word(bytes memory data, uint256 i) private pure returns (uint256 w) {
        assembly ("memory-safe") {
            w := mload(add(add(data, 32), mul(i, 32)))
        }
    }

    /// @dev x^5 mod P
    function _sbox(uint256 x) private pure returns (uint256) {
        uint256 x2 = mulmod(x, x, P);
        uint256 x4 = mulmod(x2, x2, P);
        return mulmod(x4, x, P);
    }

    /// @dev External (full-round) 4x4 MDS layer; output order is [t6, t5, t7, t4].
    function _mdsExternal(uint256 a, uint256 b, uint256 c, uint256 d)
        private
        pure
        returns (uint256, uint256, uint256, uint256)
    {
        uint256 t0 = addmod(a, b, P); // A + B
        uint256 t1 = addmod(c, d, P); // C + D
        uint256 t2 = addmod(addmod(b, b, P), t1, P); // 2B + C + D
        uint256 t3 = addmod(addmod(d, d, P), t0, P); // 2D + A + B
        uint256 t4 = addmod(mulmod(t1, 4, P), t3, P); // A + B + 4C + 6D
        uint256 t5 = addmod(mulmod(t0, 4, P), t2, P); // 4A + 6B + C + D
        uint256 t6 = addmod(t3, t5, P); // 5A + 7B + C + 3D
        uint256 t7 = addmod(t2, t4, P); // A + 3B + 5C + 7D
        return (t6, t5, t7, t4);
    }
}

// lib/openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol

// OpenZeppelin Contracts (last updated v5.1.0) (utils/ReentrancyGuard.sol)

/**
 * @dev Contract module that helps prevent reentrant calls to a function.
 *
 * Inheriting from `ReentrancyGuard` will make the {nonReentrant} modifier
 * available, which can be applied to functions to make sure there are no nested
 * (reentrant) calls to them.
 *
 * Note that because there is a single `nonReentrant` guard, functions marked as
 * `nonReentrant` may not call one another. This can be worked around by making
 * those functions `private`, and then adding `external` `nonReentrant` entry
 * points to them.
 *
 * TIP: If EIP-1153 (transient storage) is available on the chain you're deploying at,
 * consider using {ReentrancyGuardTransient} instead.
 *
 * TIP: If you would like to learn more about reentrancy and alternative ways
 * to protect against it, check out our blog post
 * https://blog.openzeppelin.com/reentrancy-after-istanbul/[Reentrancy After Istanbul].
 */
abstract contract ReentrancyGuard {
    // Booleans are more expensive than uint256 or any type that takes up a full
    // word because each write operation emits an extra SLOAD to first read the
    // slot's contents, replace the bits taken up by the boolean, and then write
    // back. This is the compiler's defense against contract upgrades and
    // pointer aliasing, and it cannot be disabled.

    // The values being non-zero value makes deployment a bit more expensive,
    // but in exchange the refund on every call to nonReentrant will be lower in
    // amount. Since refunds are capped to a percentage of the total
    // transaction's gas, it is best to keep them low in cases like this one, to
    // increase the likelihood of the full refund coming into effect.
    uint256 private constant NOT_ENTERED = 1;
    uint256 private constant ENTERED = 2;

    uint256 private _status;

    /**
     * @dev Unauthorized reentrant call.
     */
    error ReentrancyGuardReentrantCall();

    constructor() {
        _status = NOT_ENTERED;
    }

    /**
     * @dev Prevents a contract from calling itself, directly or indirectly.
     * Calling a `nonReentrant` function from another `nonReentrant`
     * function is not supported. It is possible to prevent this from happening
     * by making the `nonReentrant` function external, and making it call a
     * `private` function that does the actual work.
     */
    modifier nonReentrant() {
        _nonReentrantBefore();
        _;
        _nonReentrantAfter();
    }

    function _nonReentrantBefore() private {
        // On the first call to nonReentrant, _status will be NOT_ENTERED
        if (_status == ENTERED) {
            revert ReentrancyGuardReentrantCall();
        }

        // Any calls to nonReentrant after this point will fail
        _status = ENTERED;
    }

    function _nonReentrantAfter() private {
        // By storing the original value once again, a refund is triggered (see
        // https://eips.ethereum.org/EIPS/eip-2200)
        _status = NOT_ENTERED;
    }

    /**
     * @dev Returns true if the reentrancy guard is currently set to "entered", which indicates there is a
     * `nonReentrant` function in the call stack.
     */
    function _reentrancyGuardEntered() internal view returns (bool) {
        return _status == ENTERED;
    }
}

// lib/openzeppelin-contracts/contracts/utils/Address.sol

// OpenZeppelin Contracts (last updated v5.1.0) (utils/Address.sol)

/**
 * @dev Collection of functions related to the address type
 */
library Address {
    /**
     * @dev There's no code at `target` (it is not a contract).
     */
    error AddressEmptyCode(address target);

    /**
     * @dev Replacement for Solidity's `transfer`: sends `amount` wei to
     * `recipient`, forwarding all available gas and reverting on errors.
     *
     * https://eips.ethereum.org/EIPS/eip-1884[EIP1884] increases the gas cost
     * of certain opcodes, possibly making contracts go over the 2300 gas limit
     * imposed by `transfer`, making them unable to receive funds via
     * `transfer`. {sendValue} removes this limitation.
     *
     * https://consensys.net/diligence/blog/2019/09/stop-using-soliditys-transfer-now/[Learn more].
     *
     * IMPORTANT: because control is transferred to `recipient`, care must be
     * taken to not create reentrancy vulnerabilities. Consider using
     * {ReentrancyGuard} or the
     * https://solidity.readthedocs.io/en/v0.8.20/security-considerations.html#use-the-checks-effects-interactions-pattern[checks-effects-interactions pattern].
     */
    function sendValue(address payable recipient, uint256 amount) internal {
        if (address(this).balance < amount) {
            revert Errors.InsufficientBalance(address(this).balance, amount);
        }

        (bool success, ) = recipient.call{value: amount}("");
        if (!success) {
            revert Errors.FailedCall();
        }
    }

    /**
     * @dev Performs a Solidity function call using a low level `call`. A
     * plain `call` is an unsafe replacement for a function call: use this
     * function instead.
     *
     * If `target` reverts with a revert reason or custom error, it is bubbled
     * up by this function (like regular Solidity function calls). However, if
     * the call reverted with no returned reason, this function reverts with a
     * {Errors.FailedCall} error.
     *
     * Returns the raw returned data. To convert to the expected return value,
     * use https://solidity.readthedocs.io/en/latest/units-and-global-variables.html?highlight=abi.decode#abi-encoding-and-decoding-functions[`abi.decode`].
     *
     * Requirements:
     *
     * - `target` must be a contract.
     * - calling `target` with `data` must not revert.
     */
    function functionCall(address target, bytes memory data) internal returns (bytes memory) {
        return functionCallWithValue(target, data, 0);
    }

    /**
     * @dev Same as {xref-Address-functionCall-address-bytes-}[`functionCall`],
     * but also transferring `value` wei to `target`.
     *
     * Requirements:
     *
     * - the calling contract must have an ETH balance of at least `value`.
     * - the called Solidity function must be `payable`.
     */
    function functionCallWithValue(address target, bytes memory data, uint256 value) internal returns (bytes memory) {
        if (address(this).balance < value) {
            revert Errors.InsufficientBalance(address(this).balance, value);
        }
        (bool success, bytes memory returndata) = target.call{value: value}(data);
        return verifyCallResultFromTarget(target, success, returndata);
    }

    /**
     * @dev Same as {xref-Address-functionCall-address-bytes-}[`functionCall`],
     * but performing a static call.
     */
    function functionStaticCall(address target, bytes memory data) internal view returns (bytes memory) {
        (bool success, bytes memory returndata) = target.staticcall(data);
        return verifyCallResultFromTarget(target, success, returndata);
    }

    /**
     * @dev Same as {xref-Address-functionCall-address-bytes-}[`functionCall`],
     * but performing a delegate call.
     */
    function functionDelegateCall(address target, bytes memory data) internal returns (bytes memory) {
        (bool success, bytes memory returndata) = target.delegatecall(data);
        return verifyCallResultFromTarget(target, success, returndata);
    }

    /**
     * @dev Tool to verify that a low level call to smart-contract was successful, and reverts if the target
     * was not a contract or bubbling up the revert reason (falling back to {Errors.FailedCall}) in case
     * of an unsuccessful call.
     */
    function verifyCallResultFromTarget(
        address target,
        bool success,
        bytes memory returndata
    ) internal view returns (bytes memory) {
        if (!success) {
            _revert(returndata);
        } else {
            // only check if target is a contract if the call was successful and the return data is empty
            // otherwise we already know that it was a contract
            if (returndata.length == 0 && target.code.length == 0) {
                revert AddressEmptyCode(target);
            }
            return returndata;
        }
    }

    /**
     * @dev Tool to verify that a low level call was successful, and reverts if it wasn't, either by bubbling the
     * revert reason or with a default {Errors.FailedCall} error.
     */
    function verifyCallResult(bool success, bytes memory returndata) internal pure returns (bytes memory) {
        if (!success) {
            _revert(returndata);
        } else {
            return returndata;
        }
    }

    /**
     * @dev Reverts with returndata if present. Otherwise reverts with {Errors.FailedCall}.
     */
    function _revert(bytes memory returndata) private pure {
        // Look for revert reason and bubble it up if present
        if (returndata.length > 0) {
            // The easiest way to bubble the revert reason is using memory via assembly
            assembly ("memory-safe") {
                let returndata_size := mload(returndata)
                revert(add(32, returndata), returndata_size)
            }
        } else {
            revert Errors.FailedCall();
        }
    }
}

// lib/openzeppelin-contracts/contracts/token/ERC20/extensions/IERC20Metadata.sol

// OpenZeppelin Contracts (last updated v5.1.0) (token/ERC20/extensions/IERC20Metadata.sol)

/**
 * @dev Interface for the optional metadata functions from the ERC-20 standard.
 */
interface IERC20Metadata is IERC20 {
    /**
     * @dev Returns the name of the token.
     */
    function name() external view returns (string memory);

    /**
     * @dev Returns the symbol of the token.
     */
    function symbol() external view returns (string memory);

    /**
     * @dev Returns the decimals places of the token.
     */
    function decimals() external view returns (uint8);
}

// src/IncrementalMerkleTree.sol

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

// lib/openzeppelin-contracts/contracts/access/Ownable.sol

// OpenZeppelin Contracts (last updated v5.0.0) (access/Ownable.sol)

/**
 * @dev Contract module which provides a basic access control mechanism, where
 * there is an account (an owner) that can be granted exclusive access to
 * specific functions.
 *
 * The initial owner is set to the address provided by the deployer. This can
 * later be changed with {transferOwnership}.
 *
 * This module is used through inheritance. It will make available the modifier
 * `onlyOwner`, which can be applied to your functions to restrict their use to
 * the owner.
 */
abstract contract Ownable is Context {
    address private _owner;

    /**
     * @dev The caller account is not authorized to perform an operation.
     */
    error OwnableUnauthorizedAccount(address account);

    /**
     * @dev The owner is not a valid owner account. (eg. `address(0)`)
     */
    error OwnableInvalidOwner(address owner);

    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

    /**
     * @dev Initializes the contract setting the address provided by the deployer as the initial owner.
     */
    constructor(address initialOwner) {
        if (initialOwner == address(0)) {
            revert OwnableInvalidOwner(address(0));
        }
        _transferOwnership(initialOwner);
    }

    /**
     * @dev Throws if called by any account other than the owner.
     */
    modifier onlyOwner() {
        _checkOwner();
        _;
    }

    /**
     * @dev Returns the address of the current owner.
     */
    function owner() public view virtual returns (address) {
        return _owner;
    }

    /**
     * @dev Throws if the sender is not the owner.
     */
    function _checkOwner() internal view virtual {
        if (owner() != _msgSender()) {
            revert OwnableUnauthorizedAccount(_msgSender());
        }
    }

    /**
     * @dev Leaves the contract without owner. It will not be possible to call
     * `onlyOwner` functions. Can only be called by the current owner.
     *
     * NOTE: Renouncing ownership will leave the contract without an owner,
     * thereby disabling any functionality that is only available to the owner.
     */
    function renounceOwnership() public virtual onlyOwner {
        _transferOwnership(address(0));
    }

    /**
     * @dev Transfers ownership of the contract to a new account (`newOwner`).
     * Can only be called by the current owner.
     */
    function transferOwnership(address newOwner) public virtual onlyOwner {
        if (newOwner == address(0)) {
            revert OwnableInvalidOwner(address(0));
        }
        _transferOwnership(newOwner);
    }

    /**
     * @dev Transfers ownership of the contract to a new account (`newOwner`).
     * Internal function without access restriction.
     */
    function _transferOwnership(address newOwner) internal virtual {
        address oldOwner = _owner;
        _owner = newOwner;
        emit OwnershipTransferred(oldOwner, newOwner);
    }
}

// src/PqAuth.sol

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

// lib/openzeppelin-contracts/contracts/interfaces/IERC4626.sol

// OpenZeppelin Contracts (last updated v5.1.0) (interfaces/IERC4626.sol)

/**
 * @dev Interface of the ERC-4626 "Tokenized Vault Standard", as defined in
 * https://eips.ethereum.org/EIPS/eip-4626[ERC-4626].
 */
interface IERC4626 is IERC20, IERC20Metadata {
    event Deposit(address indexed sender, address indexed owner, uint256 assets, uint256 shares);

    event Withdraw(
        address indexed sender,
        address indexed receiver,
        address indexed owner,
        uint256 assets,
        uint256 shares
    );

    /**
     * @dev Returns the address of the underlying token used for the Vault for accounting, depositing, and withdrawing.
     *
     * - MUST be an ERC-20 token contract.
     * - MUST NOT revert.
     */
    function asset() external view returns (address assetTokenAddress);

    /**
     * @dev Returns the total amount of the underlying asset that is “managed” by Vault.
     *
     * - SHOULD include any compounding that occurs from yield.
     * - MUST be inclusive of any fees that are charged against assets in the Vault.
     * - MUST NOT revert.
     */
    function totalAssets() external view returns (uint256 totalManagedAssets);

    /**
     * @dev Returns the amount of shares that the Vault would exchange for the amount of assets provided, in an ideal
     * scenario where all the conditions are met.
     *
     * - MUST NOT be inclusive of any fees that are charged against assets in the Vault.
     * - MUST NOT show any variations depending on the caller.
     * - MUST NOT reflect slippage or other on-chain conditions, when performing the actual exchange.
     * - MUST NOT revert.
     *
     * NOTE: This calculation MAY NOT reflect the “per-user” price-per-share, and instead should reflect the
     * “average-user’s” price-per-share, meaning what the average user should expect to see when exchanging to and
     * from.
     */
    function convertToShares(uint256 assets) external view returns (uint256 shares);

    /**
     * @dev Returns the amount of assets that the Vault would exchange for the amount of shares provided, in an ideal
     * scenario where all the conditions are met.
     *
     * - MUST NOT be inclusive of any fees that are charged against assets in the Vault.
     * - MUST NOT show any variations depending on the caller.
     * - MUST NOT reflect slippage or other on-chain conditions, when performing the actual exchange.
     * - MUST NOT revert.
     *
     * NOTE: This calculation MAY NOT reflect the “per-user” price-per-share, and instead should reflect the
     * “average-user’s” price-per-share, meaning what the average user should expect to see when exchanging to and
     * from.
     */
    function convertToAssets(uint256 shares) external view returns (uint256 assets);

    /**
     * @dev Returns the maximum amount of the underlying asset that can be deposited into the Vault for the receiver,
     * through a deposit call.
     *
     * - MUST return a limited value if receiver is subject to some deposit limit.
     * - MUST return 2 ** 256 - 1 if there is no limit on the maximum amount of assets that may be deposited.
     * - MUST NOT revert.
     */
    function maxDeposit(address receiver) external view returns (uint256 maxAssets);

    /**
     * @dev Allows an on-chain or off-chain user to simulate the effects of their deposit at the current block, given
     * current on-chain conditions.
     *
     * - MUST return as close to and no more than the exact amount of Vault shares that would be minted in a deposit
     *   call in the same transaction. I.e. deposit should return the same or more shares as previewDeposit if called
     *   in the same transaction.
     * - MUST NOT account for deposit limits like those returned from maxDeposit and should always act as though the
     *   deposit would be accepted, regardless if the user has enough tokens approved, etc.
     * - MUST be inclusive of deposit fees. Integrators should be aware of the existence of deposit fees.
     * - MUST NOT revert.
     *
     * NOTE: any unfavorable discrepancy between convertToShares and previewDeposit SHOULD be considered slippage in
     * share price or some other type of condition, meaning the depositor will lose assets by depositing.
     */
    function previewDeposit(uint256 assets) external view returns (uint256 shares);

    /**
     * @dev Mints shares Vault shares to receiver by depositing exactly amount of underlying tokens.
     *
     * - MUST emit the Deposit event.
     * - MAY support an additional flow in which the underlying tokens are owned by the Vault contract before the
     *   deposit execution, and are accounted for during deposit.
     * - MUST revert if all of assets cannot be deposited (due to deposit limit being reached, slippage, the user not
     *   approving enough underlying tokens to the Vault contract, etc).
     *
     * NOTE: most implementations will require pre-approval of the Vault with the Vault’s underlying asset token.
     */
    function deposit(uint256 assets, address receiver) external returns (uint256 shares);

    /**
     * @dev Returns the maximum amount of the Vault shares that can be minted for the receiver, through a mint call.
     * - MUST return a limited value if receiver is subject to some mint limit.
     * - MUST return 2 ** 256 - 1 if there is no limit on the maximum amount of shares that may be minted.
     * - MUST NOT revert.
     */
    function maxMint(address receiver) external view returns (uint256 maxShares);

    /**
     * @dev Allows an on-chain or off-chain user to simulate the effects of their mint at the current block, given
     * current on-chain conditions.
     *
     * - MUST return as close to and no fewer than the exact amount of assets that would be deposited in a mint call
     *   in the same transaction. I.e. mint should return the same or fewer assets as previewMint if called in the
     *   same transaction.
     * - MUST NOT account for mint limits like those returned from maxMint and should always act as though the mint
     *   would be accepted, regardless if the user has enough tokens approved, etc.
     * - MUST be inclusive of deposit fees. Integrators should be aware of the existence of deposit fees.
     * - MUST NOT revert.
     *
     * NOTE: any unfavorable discrepancy between convertToAssets and previewMint SHOULD be considered slippage in
     * share price or some other type of condition, meaning the depositor will lose assets by minting.
     */
    function previewMint(uint256 shares) external view returns (uint256 assets);

    /**
     * @dev Mints exactly shares Vault shares to receiver by depositing amount of underlying tokens.
     *
     * - MUST emit the Deposit event.
     * - MAY support an additional flow in which the underlying tokens are owned by the Vault contract before the mint
     *   execution, and are accounted for during mint.
     * - MUST revert if all of shares cannot be minted (due to deposit limit being reached, slippage, the user not
     *   approving enough underlying tokens to the Vault contract, etc).
     *
     * NOTE: most implementations will require pre-approval of the Vault with the Vault’s underlying asset token.
     */
    function mint(uint256 shares, address receiver) external returns (uint256 assets);

    /**
     * @dev Returns the maximum amount of the underlying asset that can be withdrawn from the owner balance in the
     * Vault, through a withdraw call.
     *
     * - MUST return a limited value if owner is subject to some withdrawal limit or timelock.
     * - MUST NOT revert.
     */
    function maxWithdraw(address owner) external view returns (uint256 maxAssets);

    /**
     * @dev Allows an on-chain or off-chain user to simulate the effects of their withdrawal at the current block,
     * given current on-chain conditions.
     *
     * - MUST return as close to and no fewer than the exact amount of Vault shares that would be burned in a withdraw
     *   call in the same transaction. I.e. withdraw should return the same or fewer shares as previewWithdraw if
     *   called
     *   in the same transaction.
     * - MUST NOT account for withdrawal limits like those returned from maxWithdraw and should always act as though
     *   the withdrawal would be accepted, regardless if the user has enough shares, etc.
     * - MUST be inclusive of withdrawal fees. Integrators should be aware of the existence of withdrawal fees.
     * - MUST NOT revert.
     *
     * NOTE: any unfavorable discrepancy between convertToShares and previewWithdraw SHOULD be considered slippage in
     * share price or some other type of condition, meaning the depositor will lose assets by depositing.
     */
    function previewWithdraw(uint256 assets) external view returns (uint256 shares);

    /**
     * @dev Burns shares from owner and sends exactly assets of underlying tokens to receiver.
     *
     * - MUST emit the Withdraw event.
     * - MAY support an additional flow in which the underlying tokens are owned by the Vault contract before the
     *   withdraw execution, and are accounted for during withdraw.
     * - MUST revert if all of assets cannot be withdrawn (due to withdrawal limit being reached, slippage, the owner
     *   not having enough shares, etc).
     *
     * Note that some implementations will require pre-requesting to the Vault before a withdrawal may be performed.
     * Those methods should be performed separately.
     */
    function withdraw(uint256 assets, address receiver, address owner) external returns (uint256 shares);

    /**
     * @dev Returns the maximum amount of Vault shares that can be redeemed from the owner balance in the Vault,
     * through a redeem call.
     *
     * - MUST return a limited value if owner is subject to some withdrawal limit or timelock.
     * - MUST return balanceOf(owner) if owner is not subject to any withdrawal limit or timelock.
     * - MUST NOT revert.
     */
    function maxRedeem(address owner) external view returns (uint256 maxShares);

    /**
     * @dev Allows an on-chain or off-chain user to simulate the effects of their redeemption at the current block,
     * given current on-chain conditions.
     *
     * - MUST return as close to and no more than the exact amount of assets that would be withdrawn in a redeem call
     *   in the same transaction. I.e. redeem should return the same or more assets as previewRedeem if called in the
     *   same transaction.
     * - MUST NOT account for redemption limits like those returned from maxRedeem and should always act as though the
     *   redemption would be accepted, regardless if the user has enough shares, etc.
     * - MUST be inclusive of withdrawal fees. Integrators should be aware of the existence of withdrawal fees.
     * - MUST NOT revert.
     *
     * NOTE: any unfavorable discrepancy between convertToAssets and previewRedeem SHOULD be considered slippage in
     * share price or some other type of condition, meaning the depositor will lose assets by redeeming.
     */
    function previewRedeem(uint256 shares) external view returns (uint256 assets);

    /**
     * @dev Burns exactly shares from owner and sends assets of underlying tokens to receiver.
     *
     * - MUST emit the Withdraw event.
     * - MAY support an additional flow in which the underlying tokens are owned by the Vault contract before the
     *   redeem execution, and are accounted for during redeem.
     * - MUST revert if all of shares cannot be redeemed (due to withdrawal limit being reached, slippage, the owner
     *   not having enough shares, etc).
     *
     * NOTE: some implementations will require pre-requesting to the Vault before a withdrawal may be performed.
     * Those methods should be performed separately.
     */
    function redeem(uint256 shares, address receiver, address owner) external returns (uint256 assets);
}

// lib/openzeppelin-contracts/contracts/interfaces/IERC1363.sol

// OpenZeppelin Contracts (last updated v5.1.0) (interfaces/IERC1363.sol)

/**
 * @title IERC1363
 * @dev Interface of the ERC-1363 standard as defined in the https://eips.ethereum.org/EIPS/eip-1363[ERC-1363].
 *
 * Defines an extension interface for ERC-20 tokens that supports executing code on a recipient contract
 * after `transfer` or `transferFrom`, or code on a spender contract after `approve`, in a single transaction.
 */
interface IERC1363 is IERC20, IERC165 {
    /*
     * Note: the ERC-165 identifier for this interface is 0xb0202a11.
     * 0xb0202a11 ===
     *   bytes4(keccak256('transferAndCall(address,uint256)')) ^
     *   bytes4(keccak256('transferAndCall(address,uint256,bytes)')) ^
     *   bytes4(keccak256('transferFromAndCall(address,address,uint256)')) ^
     *   bytes4(keccak256('transferFromAndCall(address,address,uint256,bytes)')) ^
     *   bytes4(keccak256('approveAndCall(address,uint256)')) ^
     *   bytes4(keccak256('approveAndCall(address,uint256,bytes)'))
     */

    /**
     * @dev Moves a `value` amount of tokens from the caller's account to `to`
     * and then calls {IERC1363Receiver-onTransferReceived} on `to`.
     * @param to The address which you want to transfer to.
     * @param value The amount of tokens to be transferred.
     * @return A boolean value indicating whether the operation succeeded unless throwing.
     */
    function transferAndCall(address to, uint256 value) external returns (bool);

    /**
     * @dev Moves a `value` amount of tokens from the caller's account to `to`
     * and then calls {IERC1363Receiver-onTransferReceived} on `to`.
     * @param to The address which you want to transfer to.
     * @param value The amount of tokens to be transferred.
     * @param data Additional data with no specified format, sent in call to `to`.
     * @return A boolean value indicating whether the operation succeeded unless throwing.
     */
    function transferAndCall(address to, uint256 value, bytes calldata data) external returns (bool);

    /**
     * @dev Moves a `value` amount of tokens from `from` to `to` using the allowance mechanism
     * and then calls {IERC1363Receiver-onTransferReceived} on `to`.
     * @param from The address which you want to send tokens from.
     * @param to The address which you want to transfer to.
     * @param value The amount of tokens to be transferred.
     * @return A boolean value indicating whether the operation succeeded unless throwing.
     */
    function transferFromAndCall(address from, address to, uint256 value) external returns (bool);

    /**
     * @dev Moves a `value` amount of tokens from `from` to `to` using the allowance mechanism
     * and then calls {IERC1363Receiver-onTransferReceived} on `to`.
     * @param from The address which you want to send tokens from.
     * @param to The address which you want to transfer to.
     * @param value The amount of tokens to be transferred.
     * @param data Additional data with no specified format, sent in call to `to`.
     * @return A boolean value indicating whether the operation succeeded unless throwing.
     */
    function transferFromAndCall(address from, address to, uint256 value, bytes calldata data) external returns (bool);

    /**
     * @dev Sets a `value` amount of tokens as the allowance of `spender` over the
     * caller's tokens and then calls {IERC1363Spender-onApprovalReceived} on `spender`.
     * @param spender The address which will spend the funds.
     * @param value The amount of tokens to be spent.
     * @return A boolean value indicating whether the operation succeeded unless throwing.
     */
    function approveAndCall(address spender, uint256 value) external returns (bool);

    /**
     * @dev Sets a `value` amount of tokens as the allowance of `spender` over the
     * caller's tokens and then calls {IERC1363Spender-onApprovalReceived} on `spender`.
     * @param spender The address which will spend the funds.
     * @param value The amount of tokens to be spent.
     * @param data Additional data with no specified format, sent in call to `spender`.
     * @return A boolean value indicating whether the operation succeeded unless throwing.
     */
    function approveAndCall(address spender, uint256 value, bytes calldata data) external returns (bool);
}

// lib/openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol

// OpenZeppelin Contracts (last updated v5.1.0) (token/ERC20/utils/SafeERC20.sol)

/**
 * @title SafeERC20
 * @dev Wrappers around ERC-20 operations that throw on failure (when the token
 * contract returns false). Tokens that return no value (and instead revert or
 * throw on failure) are also supported, non-reverting calls are assumed to be
 * successful.
 * To use this library you can add a `using SafeERC20 for IERC20;` statement to your contract,
 * which allows you to call the safe operations as `token.safeTransfer(...)`, etc.
 */
library SafeERC20 {
    /**
     * @dev An operation with an ERC-20 token failed.
     */
    error SafeERC20FailedOperation(address token);

    /**
     * @dev Indicates a failed `decreaseAllowance` request.
     */
    error SafeERC20FailedDecreaseAllowance(address spender, uint256 currentAllowance, uint256 requestedDecrease);

    /**
     * @dev Transfer `value` amount of `token` from the calling contract to `to`. If `token` returns no value,
     * non-reverting calls are assumed to be successful.
     */
    function safeTransfer(IERC20 token, address to, uint256 value) internal {
        _callOptionalReturn(token, abi.encodeCall(token.transfer, (to, value)));
    }

    /**
     * @dev Transfer `value` amount of `token` from `from` to `to`, spending the approval given by `from` to the
     * calling contract. If `token` returns no value, non-reverting calls are assumed to be successful.
     */
    function safeTransferFrom(IERC20 token, address from, address to, uint256 value) internal {
        _callOptionalReturn(token, abi.encodeCall(token.transferFrom, (from, to, value)));
    }

    /**
     * @dev Increase the calling contract's allowance toward `spender` by `value`. If `token` returns no value,
     * non-reverting calls are assumed to be successful.
     *
     * IMPORTANT: If the token implements ERC-7674 (ERC-20 with temporary allowance), and if the "client"
     * smart contract uses ERC-7674 to set temporary allowances, then the "client" smart contract should avoid using
     * this function. Performing a {safeIncreaseAllowance} or {safeDecreaseAllowance} operation on a token contract
     * that has a non-zero temporary allowance (for that particular owner-spender) will result in unexpected behavior.
     */
    function safeIncreaseAllowance(IERC20 token, address spender, uint256 value) internal {
        uint256 oldAllowance = token.allowance(address(this), spender);
        forceApprove(token, spender, oldAllowance + value);
    }

    /**
     * @dev Decrease the calling contract's allowance toward `spender` by `requestedDecrease`. If `token` returns no
     * value, non-reverting calls are assumed to be successful.
     *
     * IMPORTANT: If the token implements ERC-7674 (ERC-20 with temporary allowance), and if the "client"
     * smart contract uses ERC-7674 to set temporary allowances, then the "client" smart contract should avoid using
     * this function. Performing a {safeIncreaseAllowance} or {safeDecreaseAllowance} operation on a token contract
     * that has a non-zero temporary allowance (for that particular owner-spender) will result in unexpected behavior.
     */
    function safeDecreaseAllowance(IERC20 token, address spender, uint256 requestedDecrease) internal {
        unchecked {
            uint256 currentAllowance = token.allowance(address(this), spender);
            if (currentAllowance < requestedDecrease) {
                revert SafeERC20FailedDecreaseAllowance(spender, currentAllowance, requestedDecrease);
            }
            forceApprove(token, spender, currentAllowance - requestedDecrease);
        }
    }

    /**
     * @dev Set the calling contract's allowance toward `spender` to `value`. If `token` returns no value,
     * non-reverting calls are assumed to be successful. Meant to be used with tokens that require the approval
     * to be set to zero before setting it to a non-zero value, such as USDT.
     *
     * NOTE: If the token implements ERC-7674, this function will not modify any temporary allowance. This function
     * only sets the "standard" allowance. Any temporary allowance will remain active, in addition to the value being
     * set here.
     */
    function forceApprove(IERC20 token, address spender, uint256 value) internal {
        bytes memory approvalCall = abi.encodeCall(token.approve, (spender, value));

        if (!_callOptionalReturnBool(token, approvalCall)) {
            _callOptionalReturn(token, abi.encodeCall(token.approve, (spender, 0)));
            _callOptionalReturn(token, approvalCall);
        }
    }

    /**
     * @dev Performs an {ERC1363} transferAndCall, with a fallback to the simple {ERC20} transfer if the target has no
     * code. This can be used to implement an {ERC721}-like safe transfer that rely on {ERC1363} checks when
     * targeting contracts.
     *
     * Reverts if the returned value is other than `true`.
     */
    function transferAndCallRelaxed(IERC1363 token, address to, uint256 value, bytes memory data) internal {
        if (to.code.length == 0) {
            safeTransfer(token, to, value);
        } else if (!token.transferAndCall(to, value, data)) {
            revert SafeERC20FailedOperation(address(token));
        }
    }

    /**
     * @dev Performs an {ERC1363} transferFromAndCall, with a fallback to the simple {ERC20} transferFrom if the target
     * has no code. This can be used to implement an {ERC721}-like safe transfer that rely on {ERC1363} checks when
     * targeting contracts.
     *
     * Reverts if the returned value is other than `true`.
     */
    function transferFromAndCallRelaxed(
        IERC1363 token,
        address from,
        address to,
        uint256 value,
        bytes memory data
    ) internal {
        if (to.code.length == 0) {
            safeTransferFrom(token, from, to, value);
        } else if (!token.transferFromAndCall(from, to, value, data)) {
            revert SafeERC20FailedOperation(address(token));
        }
    }

    /**
     * @dev Performs an {ERC1363} approveAndCall, with a fallback to the simple {ERC20} approve if the target has no
     * code. This can be used to implement an {ERC721}-like safe transfer that rely on {ERC1363} checks when
     * targeting contracts.
     *
     * NOTE: When the recipient address (`to`) has no code (i.e. is an EOA), this function behaves as {forceApprove}.
     * Opposedly, when the recipient address (`to`) has code, this function only attempts to call {ERC1363-approveAndCall}
     * once without retrying, and relies on the returned value to be true.
     *
     * Reverts if the returned value is other than `true`.
     */
    function approveAndCallRelaxed(IERC1363 token, address to, uint256 value, bytes memory data) internal {
        if (to.code.length == 0) {
            forceApprove(token, to, value);
        } else if (!token.approveAndCall(to, value, data)) {
            revert SafeERC20FailedOperation(address(token));
        }
    }

    /**
     * @dev Imitates a Solidity high-level call (i.e. a regular function call to a contract), relaxing the requirement
     * on the return value: the return value is optional (but if data is returned, it must not be false).
     * @param token The token targeted by the call.
     * @param data The call data (encoded using abi.encode or one of its variants).
     *
     * This is a variant of {_callOptionalReturnBool} that reverts if call fails to meet the requirements.
     */
    function _callOptionalReturn(IERC20 token, bytes memory data) private {
        uint256 returnSize;
        uint256 returnValue;
        assembly ("memory-safe") {
            let success := call(gas(), token, 0, add(data, 0x20), mload(data), 0, 0x20)
            // bubble errors
            if iszero(success) {
                let ptr := mload(0x40)
                returndatacopy(ptr, 0, returndatasize())
                revert(ptr, returndatasize())
            }
            returnSize := returndatasize()
            returnValue := mload(0)
        }

        if (returnSize == 0 ? address(token).code.length == 0 : returnValue != 1) {
            revert SafeERC20FailedOperation(address(token));
        }
    }

    /**
     * @dev Imitates a Solidity high-level call (i.e. a regular function call to a contract), relaxing the requirement
     * on the return value: the return value is optional (but if data is returned, it must not be false).
     * @param token The token targeted by the call.
     * @param data The call data (encoded using abi.encode or one of its variants).
     *
     * This is a variant of {_callOptionalReturn} that silently catches all reverts and returns a bool instead.
     */
    function _callOptionalReturnBool(IERC20 token, bytes memory data) private returns (bool) {
        bool success;
        uint256 returnSize;
        uint256 returnValue;
        assembly ("memory-safe") {
            success := call(gas(), token, 0, add(data, 0x20), mload(data), 0, 0x20)
            returnSize := returndatasize()
            returnValue := mload(0)
        }
        return success && (returnSize == 0 ? address(token).code.length > 0 : returnValue == 1);
    }
}

// src/PrivateSwap.sol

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
