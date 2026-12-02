// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {PrivateSwap} from "../src/PrivateSwap.sol";
import {Poseidon2} from "../src/libraries/Poseidon2.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";
import {MockPriceFeed} from "../src/mocks/MockPriceFeed.sol";
import {IVerifier} from "../src/interfaces/IVerifier.sol";
import {IPriceFeed} from "../src/interfaces/IPriceFeed.sol";
import {IPqcVerify, IPqKeyRegistry} from "../src/interfaces/IPqcVerify.sol";
import {PqAuth} from "../src/PqAuth.sol";
import {MockPqcVerify, MockPqKeyRegistry} from "./mocks/MockPqcVerify.sol";
import {IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import {MockVerifier} from "./mocks/MockVerifier.sol";
import {MockVault} from "./mocks/MockVault.sol";

contract PrivateSwapTest is Test {
    // Values copied verbatim from the Cairo `zeros()` table (incremental_merkle_tree.cairo)
    bytes32 constant Z0 = 0x0d823319708ab99ec915efd4f7e03d11ca1790918e8f04cd14100aceca2aa9ff;
    bytes32 constant Z1 = 0x170a9598425eb05eb8dc06986c6afc717811e874326a79576c02d338bdf14f13;
    bytes32 constant Z10 = 0x16b671eb844a8e4e463e820e26560357edee4ecfdbf5d7b0a28799911505088d;
    bytes32 constant Z31 = 0x213fb841f9de06958cf4403477bdbff7c59d6249daabfee147f853db7c808082;

    PrivateSwap swap;
    MockERC20 fbtc;
    MockERC20 FETH;
    MockERC20 fusd;
    MockPriceFeed feed;
    MockVerifier verifier;
    MockVault vault;
    MockPqcVerify pqv;
    MockPqKeyRegistry pqr;

    address alice = makeAddr("alice"); // depositor / seller
    address aliceDest = makeAddr("aliceDest"); // FETH destination (fresh address)
    address bob = makeAddr("bob");
    address bob2 = makeAddr("bob2");
    address carol = makeAddr("carol");
    address mallory = makeAddr("mallory"); // mempool copycat

    bytes constant PROOF = hex"c0ffee";
    bytes32 constant SECRET = bytes32(uint256(0xdeadbeef));

    function setUp() public {
        fbtc = new MockERC20("fBTC", "fBTC", 8);
        FETH = new MockERC20("fETH", "fETH", 18);
        fusd = new MockERC20("fUSD", "fUSD", 6);
        feed = new MockPriceFeed();
        verifier = new MockVerifier();
        vault = new MockVault(IERC20(address(fbtc)));
        pqv = new MockPqcVerify();
        pqr = new MockPqKeyRegistry();
        swap = new PrivateSwap(
            IVerifier(address(verifier)),
            IERC20(address(fbtc)),
            IERC20(address(FETH)),
            IERC20(address(fusd)),
            IERC4626(address(vault)),
            IPriceFeed(address(feed)),
            IPqcVerify(address(pqv)),
            IPqKeyRegistry(address(pqr))
        );

        // PQ keys: Alice's FETH destination, the withdraw/yield recipient, the owner (this contract)
        // and the attacker. Bob / alice (the tx senders) deliberately have none.
        pqr.register(aliceDest, _pk(aliceDest));
        pqr.register(carol, _pk(carol));
        pqr.register(address(this), _pk(address(this)));
        pqr.register(mallory, _pk(mallory));

        fbtc.mint(alice, 1_000_000);
        vm.prank(alice);
        fbtc.approve(address(swap), type(uint256).max);

        FETH.mint(bob, 1_000e18);
        FETH.mint(bob2, 1_000e18);
        vm.prank(bob);
        FETH.approve(address(swap), type(uint256).max);
        vm.prank(bob2);
        FETH.approve(address(swap), type(uint256).max);
    }

    // -------------------------------------------------------
    // helpers
    // -------------------------------------------------------

    function _deposit(uint256 c) internal returns (bytes32 root) {
        vm.prank(alice);
        swap.deposit(bytes32(c));
        return swap.currentRoot();
    }

    // PQ helpers. NOTE: compute signatures BEFORE vm.prank / vm.expectRevert — the helpers make
    // external calls that would otherwise consume the cheatcode.

    function _pk(address a) internal pure returns (bytes memory) {
        return abi.encodePacked("mock-ml-dsa-87-pk", a);
    }

    function _sign(address signer, bytes32 digest) internal view returns (bytes memory) {
        return pqv.mockSign(_pk(signer), digest);
    }

    function _orderSig(
        address signer,
        address sender,
        bytes32 nh,
        address dest,
        bytes32 hashlock,
        uint64 expiry,
        uint256 slippage
    ) internal view returns (bytes memory) {
        return _sign(signer, swap.orderDigest(sender, nh, dest, hashlock, expiry, slippage));
    }

    function _withdrawSig(address sender, bytes32 nh, address recipient) internal view returns (bytes memory) {
        return _sign(recipient, swap.withdrawDigest(sender, nh, recipient));
    }

    function _startSig(address sender, bytes32 nh, address recipient) internal view returns (bytes memory) {
        return _sign(recipient, swap.startEarningDigest(sender, nh, recipient));
    }

    function _stopSig(address sender, bytes32 nh, address recipient) internal view returns (bytes memory) {
        return _sign(recipient, swap.stopEarningDigest(sender, nh));
    }

    /// @dev owner (this contract) signature for the next admin call
    function _adminSig(bytes32 action, bytes memory params) internal view returns (bytes memory) {
        return _sign(address(this), swap.adminDigest(action, params, swap.adminNonce()));
    }

    function _post(bytes32 root, bytes32 nullifier, bytes32 secret, uint64 expiryIn, uint256 slippage) internal {
        bytes32 hashlock = swap.hashSecret(secret);
        uint64 expiry = uint64(block.timestamp) + expiryIn;
        bytes memory sig = _orderSig(aliceDest, alice, nullifier, aliceDest, hashlock, expiry, slippage);
        vm.prank(alice);
        swap.postFbtcOrder(PROOF, root, nullifier, aliceDest, hashlock, expiry, slippage, sig);
    }

    // -------------------------------------------------------
    // Poseidon2 / Merkle tree vs. the Cairo reference values
    // -------------------------------------------------------

    // Z0 is the table's empty-leaf base value (the Cairo comment calling it Poseidon2(0) is wrong);
    // every higher entry must equal Poseidon2(z, z) of the previous one.
    function test_poseidon2_matches_cairo_zero_table() public pure {
        uint256 h = uint256(Z0);
        for (uint256 i = 0; i < 31; ++i) {
            h = Poseidon2.hash2(h, h);
            if (i == 0) assertEq(bytes32(h), Z1, "zeros(1)");
            if (i == 9) assertEq(bytes32(h), Z10, "zeros(10)");
        }
        assertEq(bytes32(h), Z31, "zeros(31) after 31 chained hashes");
    }

    // Vectors produced by an independent Barretenberg-compatible implementation (npm zkpassport/poseidon2).
    function test_poseidon2_independent_vectors() public pure {
        assertEq(bytes32(Poseidon2.hash1(0)), 0x2710144414c3a5f2354f4c08d52ed655b9fe253b4bf12cb9ad3de693d9b1db11);
        assertEq(bytes32(Poseidon2.hash1(1)), 0x168758332d5b3e2d13be8048c8011b454590e06c44bce7f702f09103eef5a373);
        assertEq(bytes32(Poseidon2.hash1(0x1234)), 0x2532a1c7c76b3ca0fd43e3b6fefec2b45dc659b9cd4dd245c02aa4d6147c689f);
        assertEq(
            bytes32(Poseidon2.hash1(0xdeadbeef)), 0x0c043364994634a4c00076f8c5014a279138e11af041859cff6078845537e6ff
        );
        assertEq(
            bytes32(Poseidon2.hash1(uint256(uint160(0x328809Bc894f92807417D2dAD6b7C998c1aFdac6)))),
            0x03f594dfdfea7e464a05d021935205691b02e504fd8d195d4e36efd499cbedbc,
            "address as field (recipient binding)"
        );
        assertEq(bytes32(Poseidon2.hash2(0, 0)), 0x0b63a53787021a4a962a452c2921b3663aff1ffd8d5510540f8e659e782956f1);
        assertEq(bytes32(Poseidon2.hash2(111, 222)), 0x108eaa8ef803e964fa9de23e9dd8633cc2f6f82e8083b7a2d909756a2e5acd82);
        assertEq(bytes32(Poseidon2.hash3(1, 2, 3)), 0x23864adb160dddf590f1d3303683ebcb914f828e2635f6e85a32f0a1aecd3dd8);
    }

    function test_initial_root_is_empty_tree_root() public view {
        assertEq(swap.currentRoot(), Z10);
        assertEq(swap.nextLeafIndex(), 0);
        assertFalse(swap.isKnownRoot(bytes32(0)));
        assertTrue(swap.isKnownRoot(Z10));
    }

    function _zeros() internal pure returns (uint256[11] memory z) {
        z[0] = uint256(Z0);
        for (uint256 i = 1; i < 11; ++i) {
            z[i] = Poseidon2.hash2(z[i - 1], z[i - 1]);
        }
    }

    function test_tree_roots_match_manual_fold() public {
        uint256[11] memory z = _zeros();
        uint256 l0 = 111;
        uint256 l1 = 222;
        uint256 l2 = 333;

        // leaf 0
        uint256 h = l0;
        for (uint256 i = 0; i < 10; ++i) {
            h = Poseidon2.hash2(h, z[i]);
        }
        assertEq(_deposit(l0), bytes32(h), "root after leaf 0");

        // leaf 1: sibling at level 0 is leaf 0, empty subtrees above
        h = Poseidon2.hash2(l0, l1);
        for (uint256 i = 1; i < 10; ++i) {
            h = Poseidon2.hash2(h, z[i]);
        }
        assertEq(_deposit(l1), bytes32(h), "root after leaf 1");

        // leaf 2: level 0 even (empty sibling), level 1 odd (left = H(l0,l1))
        h = Poseidon2.hash2(l2, z[0]);
        h = Poseidon2.hash2(Poseidon2.hash2(l0, l1), h);
        for (uint256 i = 2; i < 10; ++i) {
            h = Poseidon2.hash2(h, z[i]);
        }
        assertEq(_deposit(l2), bytes32(h), "root after leaf 2");
        assertEq(swap.nextLeafIndex(), 3);
    }

    function test_root_history_keeps_30_roots() public {
        bytes32 first = _deposit(1);
        for (uint256 i = 2; i <= 29; ++i) {
            _deposit(i);
        }
        assertTrue(swap.isKnownRoot(first), "30th most recent root still known");
        _deposit(30);
        _deposit(31);
        assertFalse(swap.isKnownRoot(first), "evicted after enough deposits");
        assertTrue(swap.isKnownRoot(swap.currentRoot()));
    }

    function test_deposit_gas() public {
        uint256 g = gasleft();
        vm.prank(alice);
        swap.deposit(bytes32(uint256(7)));
        emit log_named_uint("deposit gas (depth 10, Poseidon2 in Solidity)", g - gasleft());
    }

    // -------------------------------------------------------
    // Deposit / ZK withdraw
    // -------------------------------------------------------

    function test_deposit_moves_denomination() public {
        _deposit(5);
        assertEq(fbtc.balanceOf(address(swap)), 1_000);
        assertEq(fbtc.balanceOf(alice), 999_000);
        assertTrue(swap.commitments(bytes32(uint256(5))));
    }

    function test_deposit_rejects_duplicate_and_non_field_commitment() public {
        _deposit(5);
        vm.prank(alice);
        vm.expectRevert(PrivateSwap.CommitmentUsed.selector);
        swap.deposit(bytes32(uint256(5)));

        vm.prank(alice);
        vm.expectRevert(PrivateSwap.CommitmentNotInField.selector);
        swap.deposit(bytes32(Poseidon2.P)); // == P, i.e. 0 mod P
    }

    function test_withdraw_passes_bound_public_inputs_and_pays_recipient() public {
        bytes32 root = _deposit(5);
        bytes32 nh = bytes32(uint256(0xabc));

        bytes32[] memory inputs = new bytes32[](3);
        inputs[0] = root;
        inputs[1] = nh;
        inputs[2] = bytes32(Poseidon2.hash1(uint256(uint160(carol))));
        bytes memory sig = _withdrawSig(bob, nh, carol);
        // the verifier must be called with [root, nullifierHash, Poseidon2(recipient)]
        vm.expectCall(address(verifier), abi.encodeCall(IVerifier.verify, (PROOF, inputs)));

        vm.prank(bob); // anyone can submit — unlinkable from the depositor
        swap.zkWithdrawFbtc(PROOF, root, nh, carol, sig);

        assertEq(fbtc.balanceOf(carol), 1_000);
        assertEq(swap.recipientHash(carol), inputs[2]);
    }

    function test_withdraw_reverts() public {
        bytes32 root = _deposit(5);
        bytes32 nh = bytes32(uint256(0xabc));
        bytes memory sig = _withdrawSig(address(this), nh, carol);

        vm.expectRevert(PrivateSwap.UnknownRoot.selector);
        swap.zkWithdrawFbtc(PROOF, bytes32(uint256(1234)), nh, carol, sig);

        vm.expectRevert(PrivateSwap.InvalidRecipient.selector);
        swap.zkWithdrawFbtc(PROOF, root, nh, address(0), sig);

        verifier.setOk(false);
        vm.expectRevert(PrivateSwap.InvalidProof.selector);
        swap.zkWithdrawFbtc(PROOF, root, nh, carol, sig);
        verifier.setOk(true);

        swap.zkWithdrawFbtc(PROOF, root, nh, carol, sig);
        vm.expectRevert(PrivateSwap.NullifierUsed.selector);
        swap.zkWithdrawFbtc(PROOF, root, nh, carol, sig);
    }

    function test_withdraw_works_against_older_root() public {
        bytes32 oldRoot = _deposit(1);
        _deposit(2);
        _deposit(3);
        bytes memory sig = _withdrawSig(address(this), bytes32(uint256(99)), carol);
        swap.zkWithdrawFbtc(PROOF, oldRoot, bytes32(uint256(99)), carol, sig);
        assertEq(fbtc.balanceOf(carol), 1_000);
    }

    // -------------------------------------------------------
    // Price maths (mock feed: BTC $100k, FETH $4,000, 8 decimals each)
    // -------------------------------------------------------


    function test_rate_math() public view {
        assertEq(swap.getBtcFETHRate(), 25e18, "1 BTC = 25 FETH");
        assertEq(swap.getQuotedFETHAmount(), 0.00025e18, "1000 sat = 0.00025 FETH");
        assertEq(swap.previewBtcForFusd(100_000e6), 1e8);

        (uint256 p, uint8 d) = swap.getBtcUsdPrice();
        assertEq(p, 100_000e8);
        assertEq(d, 8);
    }

    // -------------------------------------------------------
    // HTLC swap
    // -------------------------------------------------------

    function test_swap_happy_path() public {
        bytes32 root = _deposit(5);
        bytes32 orderId = bytes32(uint256(0xa11ce));
        _post(root, orderId, SECRET, 4 hours, 100);

        PrivateSwap.FbtcOrder memory o = swap.getFbtcOrder(orderId);
        assertEq(o.fbtcSeller, alice);
        assertEq(o.quotedFETHAmount, 0.00025e18);
        assertEq(o.fbtcAmount, 1_000);

        vm.prank(bob);
        swap.fillFbtcOrder(orderId, uint64(block.timestamp) + 2 hours);
        bytes32 sid = swap.FETHOrderIdFor(orderId);
        assertEq(FETH.balanceOf(address(swap)), 0.00025e18);
        assertEq(swap.totalFETHLocked(), 0.00025e18);
        assertEq(swap.getFETHOrder(sid).FETHSeller, bob);

        // Bob cannot take the fBTC before the secret is public
        vm.prank(bob);
        vm.expectRevert(PrivateSwap.SecretUnknown.selector);
        swap.withdrawFbtc(orderId);

        // wrong caller / wrong secret
        vm.prank(carol);
        vm.expectRevert(PrivateSwap.NotTheBuyer.selector);
        swap.withdrawFETH(sid, SECRET);
        vm.prank(aliceDest);
        vm.expectRevert(PrivateSwap.InvalidSecret.selector);
        swap.withdrawFETH(sid, bytes32(uint256(1)));

        // Alice claims FETH, revealing the secret
        vm.prank(aliceDest);
        swap.withdrawFETH(sid, SECRET);
        assertEq(FETH.balanceOf(aliceDest), 0.00025e18);
        assertEq(swap.totalFETHLocked(), 0);
        assertEq(swap.getFbtcOrder(orderId).secret, SECRET);
        assertTrue(swap.getFbtcOrder(orderId).swapInitiated);

        // Alice can no longer refund; Bob claims the fBTC even after Alice's expiry
        vm.warp(block.timestamp + 10 hours);
        vm.expectRevert(PrivateSwap.SwapStarted.selector);
        swap.refundFbtc(orderId);

        vm.prank(bob);
        swap.withdrawFbtc(orderId);
        assertEq(fbtc.balanceOf(bob), 1_000);

        vm.prank(bob);
        vm.expectRevert(PrivateSwap.AlreadyWithdrawn.selector);
        swap.withdrawFbtc(orderId);
    }

    function test_post_order_validations() public {
        bytes32 root = _deposit(5);
        bytes32 nh = bytes32(uint256(1));
        bytes32 hl = swap.hashSecret(SECRET);
        bytes32 zeroHl = swap.hashSecret(bytes32(0));
        uint64 ts = uint64(block.timestamp);

        // These cheap input checks run before the PQ check, so an empty signature is fine here.
        vm.expectRevert(PrivateSwap.SecretCannotBeZero.selector);
        swap.postFbtcOrder(PROOF, root, nh, aliceDest, zeroHl, ts + 4 hours, 100, "");

        vm.expectRevert(PrivateSwap.InvalidRecipient.selector);
        swap.postFbtcOrder(PROOF, root, nh, address(0), hl, ts + 4 hours, 100, "");

        // Remaining checks run after the PQ check, so they need a valid signature over the exact params.
        bytes memory sigSoon = _orderSig(aliceDest, address(this), nh, aliceDest, hl, ts + 30 minutes, 100);
        vm.expectRevert(PrivateSwap.ExpiryTooSoon.selector);
        swap.postFbtcOrder(PROOF, root, nh, aliceDest, hl, ts + 30 minutes, 100, sigSoon);

        bytes memory sigLow = _orderSig(aliceDest, address(this), nh, aliceDest, hl, ts + 4 hours, 5);
        vm.expectRevert(PrivateSwap.SlippageOutOfRange.selector);
        swap.postFbtcOrder(PROOF, root, nh, aliceDest, hl, ts + 4 hours, 5, sigLow);
        bytes memory sigHigh = _orderSig(aliceDest, address(this), nh, aliceDest, hl, ts + 4 hours, 1_001);
        vm.expectRevert(PrivateSwap.SlippageOutOfRange.selector);
        swap.postFbtcOrder(PROOF, root, nh, aliceDest, hl, ts + 4 hours, 1_001, sigHigh);

        // FETH amount below the 0.0001 FETH minimum
        feed.setPrice("BTC/USD", 10_000e8, 8); // 1000 sat = $0.10 = 0.000025 FETH
        bytes memory sigOk = _orderSig(aliceDest, address(this), nh, aliceDest, hl, ts + 4 hours, 100);
        vm.expectRevert(PrivateSwap.FETHAmountTooLow.selector);
        swap.postFbtcOrder(PROOF, root, nh, aliceDest, hl, ts + 4 hours, 100, sigOk);
    }

    function test_fill_validations() public {
        bytes32 root = _deposit(5);
        bytes32 orderId = bytes32(uint256(1));
        _post(root, orderId, SECRET, 4 hours, 100);
        uint64 ts = uint64(block.timestamp);

        vm.prank(bob);
        vm.expectRevert(PrivateSwap.NotAFbtcOrder.selector);
        swap.fillFbtcOrder(bytes32(uint256(777)), ts + 2 hours);

        // Bob's expiry must be strictly before Alice's, and at least 1h out
        vm.prank(bob);
        vm.expectRevert(PrivateSwap.BobExpiryTooLong.selector);
        swap.fillFbtcOrder(orderId, ts + 4 hours);
        vm.prank(bob);
        vm.expectRevert(PrivateSwap.ExpiryTooSoon.selector);
        swap.fillFbtcOrder(orderId, ts + 30 minutes);

        // stale quote
        vm.warp(ts + 1 hours + 1);
        vm.prank(bob);
        vm.expectRevert(PrivateSwap.QuotedRateExpired.selector);
        swap.fillFbtcOrder(orderId, ts + 3 hours);
    }

    function test_fill_slippage_guard() public {
        bytes32 root = _deposit(5);
        bytes32 orderId = bytes32(uint256(1));
        _post(root, orderId, SECRET, 4 hours, 100); // 1% tolerance
        uint64 bobExp = uint64(block.timestamp) + 2 hours;

        // BTC drops 5% -> fewer FETH than Alice's floor
        feed.setPrice("BTC/USD", 95_000e8, 8);
        vm.prank(bob);
        vm.expectRevert(PrivateSwap.SlippageTooHigh.selector);
        swap.fillFbtcOrder(orderId, bobExp);

        // BTC down 0.5% -> within tolerance; Bob locks the *live* amount
        feed.setPrice("BTC/USD", 99_500e8, 8);
        vm.prank(bob);
        swap.fillFbtcOrder(orderId, bobExp);
        assertEq(swap.getFETHOrder(swap.FETHOrderIdFor(orderId)).FETHAmount, 0.00024875e18);

        vm.prank(bob2);
        vm.expectRevert(PrivateSwap.OrderAlreadyFilled.selector);
        swap.fillFbtcOrder(orderId, bobExp);
    }

    function test_refund_fbtc_when_never_filled() public {
        bytes32 root = _deposit(5);
        bytes32 orderId = bytes32(uint256(1));
        _post(root, orderId, SECRET, 4 hours, 100);

        vm.expectRevert(PrivateSwap.NotExpiredYet.selector);
        swap.refundFbtc(orderId);

        vm.warp(block.timestamp + 4 hours);
        vm.prank(carol); // anyone can trigger; funds go to the seller
        swap.refundFbtc(orderId);
        assertEq(fbtc.balanceOf(alice), 999_000 + 1_000);

        vm.expectRevert(PrivateSwap.AlreadyRefunded.selector);
        swap.refundFbtc(orderId);
    }

    function test_both_sides_refund_when_secret_never_revealed() public {
        bytes32 root = _deposit(5);
        bytes32 orderId = bytes32(uint256(1));
        _post(root, orderId, SECRET, 4 hours, 100);
        uint64 t0 = uint64(block.timestamp);

        vm.prank(bob);
        swap.fillFbtcOrder(orderId, t0 + 2 hours);
        bytes32 sid = swap.FETHOrderIdFor(orderId);

        vm.expectRevert(PrivateSwap.NotExpiredYet.selector);
        swap.refundFETH(sid);

        // Bob's window closes first: he gets his FETH back, Alice can no longer claim it
        vm.warp(t0 + 2 hours);
        swap.refundFETH(sid);
        assertEq(FETH.balanceOf(bob), 1_000e18);
        assertEq(swap.totalFETHLocked(), 0);
        vm.prank(aliceDest);
        vm.expectRevert(PrivateSwap.AlreadyRefunded.selector);
        swap.withdrawFETH(sid, SECRET);

        // then Alice's fBTC
        vm.warp(t0 + 4 hours);
        swap.refundFbtc(orderId);
        assertEq(fbtc.balanceOf(alice), 1_000_000);
    }

    /// Regression for the Cairo bug: FETH order id was `pedersen(hashlock, 'fill')`, so two fBTC
    /// orders sharing a hashlock overwrote each other's FETH lock and stranded the first Bob's funds.
    function test_orders_sharing_a_hashlock_do_not_collide() public {
        bytes32 r1 = _deposit(5);
        bytes32 id1 = bytes32(uint256(1));
        _post(r1, id1, SECRET, 4 hours, 100);

        bytes32 r2 = _deposit(6);
        bytes32 id2 = bytes32(uint256(2));
        _post(r2, id2, SECRET, 4 hours, 100); // same hashlock

        uint64 bobExp = uint64(block.timestamp) + 2 hours;
        vm.prank(bob);
        swap.fillFbtcOrder(id1, bobExp);
        vm.prank(bob2);
        swap.fillFbtcOrder(id2, bobExp);

        bytes32 s1 = swap.FETHOrderIdFor(id1);
        bytes32 s2 = swap.FETHOrderIdFor(id2);
        assertTrue(s1 != s2);
        assertEq(swap.getFETHOrder(s1).FETHSeller, bob);
        assertEq(swap.getFETHOrder(s2).FETHSeller, bob2);

        vm.warp(bobExp);
        swap.refundFETH(s1);
        swap.refundFETH(s2);
        assertEq(FETH.balanceOf(bob), 1_000e18);
        assertEq(FETH.balanceOf(bob2), 1_000e18);
    }

    // -------------------------------------------------------
    // Yield (ERC-4626)
    // -------------------------------------------------------

    function test_yield_start_and_stop() public {
        bytes32 root = _deposit(5);
        bytes32 nh = bytes32(uint256(0x9));

        bytes memory startSig = _startSig(address(this), nh, carol);
        swap.startEarning(PROOF, root, nh, carol, startSig);
        assertTrue(swap.isEarning(nh));
        assertEq(swap.getYieldRecipient(nh), carol);
        assertEq(fbtc.balanceOf(address(swap)), 0);
        assertEq(swap.activeEarningPositions(), 1);
        assertEq(swap.getYieldBalance(nh), 1_000);

        bytes memory vSig = _adminSig(swap.ACT_SET_VTOKEN(), abi.encode(address(0)));
        vm.expectRevert(PrivateSwap.EarningPositionsExist.selector);
        swap.setVToken(IERC4626(address(0)), vSig);

        // vault earns interest (donation raises assets per share)
        fbtc.mint(address(vault), 500);
        assertGt(swap.getYieldBalance(nh), 1_000);

        vm.prank(alice);
        vm.expectRevert(PrivateSwap.NotRecipient.selector);
        swap.stopEarning(nh, "");

        bytes memory stopSig = _stopSig(carol, nh, carol);
        vm.prank(carol);
        swap.stopEarning(nh, stopSig);
        assertGt(fbtc.balanceOf(carol), 1_000, "principal + yield");
        assertFalse(swap.isEarning(nh));
        assertEq(swap.activeEarningPositions(), 0);

        vm.prank(carol);
        vm.expectRevert(PrivateSwap.NotEarning.selector);
        swap.stopEarning(nh, "");
    }

    function test_yield_requires_vault() public {
        bytes memory vSig = _adminSig(swap.ACT_SET_VTOKEN(), abi.encode(address(0)));
        swap.setVToken(IERC4626(address(0)), vSig);
        bytes32 root = _deposit(5);
        bytes memory startSig = _startSig(address(this), bytes32(uint256(9)), carol);
        vm.expectRevert(PrivateSwap.VesuNotConfigured.selector);
        swap.startEarning(PROOF, root, bytes32(uint256(9)), carol, startSig);
    }

    // -------------------------------------------------------
    // Admin
    // -------------------------------------------------------

    function test_admin_cannot_touch_locked_FETH() public {
        bytes32 root = _deposit(5);
        bytes32 orderId = bytes32(uint256(1));
        _post(root, orderId, SECRET, 4 hours, 100);
        vm.prank(bob);
        swap.fillFbtcOrder(orderId, uint64(block.timestamp) + 2 hours);

        bytes memory sig1 = _adminSig(swap.ACT_WITHDRAW_FETH_ADMIN(), abi.encode(uint256(1), carol));
        vm.expectRevert(PrivateSwap.ExceedsUnlockedBalance.selector);
        swap.withdrawFETHAdmin(1, carol, sig1);

        FETH.mint(address(swap), 10e18); // stray funds are sweepable
        bytes memory sig2 = _adminSig(swap.ACT_WITHDRAW_FETH_ADMIN(), abi.encode(uint256(10e18), carol));
        swap.withdrawFETHAdmin(10e18, carol, sig2);
        assertEq(FETH.balanceOf(carol), 10e18);
        bytes memory sig3 = _adminSig(swap.ACT_WITHDRAW_FETH_ADMIN(), abi.encode(uint256(1), carol));
        vm.expectRevert(PrivateSwap.ExceedsUnlockedBalance.selector);
        swap.withdrawFETHAdmin(1, carol, sig3);
    }

    function test_admin_access_control_and_guards() public {
        vm.prank(carol);
        vm.expectRevert();
        swap.setPriceFeed(IPriceFeed(address(feed)), "");
        vm.prank(carol);
        vm.expectRevert();
        swap.withdrawFETHAdmin(0, carol, "");

        MockERC20 other = new MockERC20("W2", "W2", 8);
        bytes memory s1 = _adminSig(swap.ACT_SET_FBTC(), abi.encode(address(other)));
        swap.setFbtc(IERC20(address(other)), s1); // fine before any deposit
        bytes memory s2 = _adminSig(swap.ACT_SET_FBTC(), abi.encode(address(fbtc)));
        swap.setFbtc(IERC20(address(fbtc)), s2);
        MockERC20 wrong = new MockERC20("W3", "W3", 18);
        bytes memory s3 = _adminSig(swap.ACT_SET_FBTC(), abi.encode(address(wrong)));
        vm.expectRevert(PrivateSwap.BadDecimals.selector);
        swap.setFbtc(IERC20(address(wrong)), s3);

        _deposit(5);
        bytes memory s4 = _adminSig(swap.ACT_SET_FBTC(), abi.encode(address(other)));
        vm.expectRevert(PrivateSwap.DepositsExist.selector);
        swap.setFbtc(IERC20(address(other)), s4);
    }

    function test_price_feed_failures_surface() public {
        feed.setPrice("BTC/USD", 0, 8);
        vm.expectRevert(PrivateSwap.InvalidPrice.selector);
        swap.getBtcFETHRate();
    }

    // -------------------------------------------------------
    // Post-quantum layer (ML-DSA-87 via pqcVerify)
    // -------------------------------------------------------

    /// @dev The headline fix. The ZK proof binds only the recipient, so a mempool copycat can reuse
    ///      Alice's proof with their own hashlock / expiry / seller. The PQ signature over every order
    ///      parameter, by the key registered to `aliceFETHDestination`, makes each variant revert.
    function test_order_hijack_is_blocked() public {
        bytes32 root = _deposit(5);
        bytes32 nh = bytes32(uint256(0xa11ce));
        bytes32 aliceHl = swap.hashSecret(SECRET);
        bytes32 malloryHl = swap.hashSecret(bytes32(uint256(0xbad)));
        uint64 aliceExp = uint64(block.timestamp) + 4 hours;
        uint64 malloryExp = uint64(block.timestamp) + 2 hours;

        // what Alice broadcasts
        bytes memory aliceSig = _orderSig(aliceDest, alice, nh, aliceDest, aliceHl, aliceExp, 100);
        bytes memory expected = abi.encodeWithSelector(PqAuth.InvalidPqSignature.selector, aliceDest);

        // (a) copycat keeps Alice's proof + destination, swaps hashlock/expiry, signs with their own key
        bytes memory mallorySig = _orderSig(mallory, mallory, nh, aliceDest, malloryHl, malloryExp, 100);
        vm.prank(mallory);
        vm.expectRevert(expected);
        swap.postFbtcOrder(PROOF, root, nh, aliceDest, malloryHl, malloryExp, 100, mallorySig);

        // (b) copycat reuses Alice's signature but swaps the hashlock/expiry
        vm.prank(mallory);
        vm.expectRevert(expected);
        swap.postFbtcOrder(PROOF, root, nh, aliceDest, malloryHl, malloryExp, 100, aliceSig);

        // (c) copycat replays Alice's exact parameters from their own address (to become `fbtcSeller`)
        vm.prank(mallory);
        vm.expectRevert(expected);
        swap.postFbtcOrder(PROOF, root, nh, aliceDest, aliceHl, aliceExp, 100, aliceSig);

        // none of that burned the note: Alice's own transaction still lands, with her parameters
        assertFalse(swap.nullifierHashes(nh));
        vm.prank(alice);
        swap.postFbtcOrder(PROOF, root, nh, aliceDest, aliceHl, aliceExp, 100, aliceSig);
        PrivateSwap.FbtcOrder memory o = swap.getFbtcOrder(nh);
        assertEq(o.fbtcSeller, alice);
        assertEq(o.hashlock, aliceHl);
        assertEq(o.expiry, aliceExp);
    }

    function test_order_requires_registered_destination_key() public {
        bytes32 root = _deposit(5);
        address noKey = makeAddr("noKey");
        bytes32 nh = bytes32(uint256(1));
        bytes32 hl = swap.hashSecret(SECRET);
        uint64 exp = uint64(block.timestamp) + 4 hours;

        vm.expectRevert(abi.encodeWithSelector(PqAuth.PqKeyNotRegistered.selector, noKey));
        swap.postFbtcOrder(PROOF, root, nh, noKey, hl, exp, 100, "");
    }

    function test_unproven_or_wrong_algorithm_key_is_rejected() public {
        bytes32 root = _deposit(5);
        bytes32 nh = bytes32(uint256(1));
        bytes32 hl = swap.hashSecret(SECRET);
        uint64 exp = uint64(block.timestamp) + 4 hours;
        address unproven = makeAddr("unproven");
        address wrongAlgo = makeAddr("wrongAlgo");
        pqr.registerUnproven(unproven, _pk(unproven));
        pqr.registerWithAlgorithm(wrongAlgo, _pk(wrongAlgo), 2);

        vm.expectRevert(abi.encodeWithSelector(PqAuth.PqKeyNotProven.selector, unproven));
        swap.postFbtcOrder(PROOF, root, nh, unproven, hl, exp, 100, "");

        vm.expectRevert(abi.encodeWithSelector(PqAuth.PqUnsupportedAlgorithm.selector, wrongAlgo, uint8(2)));
        swap.postFbtcOrder(PROOF, root, nh, wrongAlgo, hl, exp, 100, "");
    }

    function test_withdraw_pq_guards() public {
        bytes32 root = _deposit(5);
        bytes32 nh = bytes32(uint256(0xabc));
        address noKey = makeAddr("noKey");
        bytes memory invalid = abi.encodeWithSelector(PqAuth.InvalidPqSignature.selector, carol);

        // signature from someone else's key
        bytes memory wrongKey = _sign(mallory, swap.withdrawDigest(address(this), nh, carol));
        vm.expectRevert(invalid);
        swap.zkWithdrawFbtc(PROOF, root, nh, carol, wrongKey);

        // signature bound to a different submitter (bob), used by someone else
        bytes memory forBob = _withdrawSig(bob, nh, carol);
        vm.expectRevert(invalid);
        swap.zkWithdrawFbtc(PROOF, root, nh, carol, forBob);

        // signature for another note
        bytes memory otherNote = _withdrawSig(address(this), bytes32(uint256(0xdef)), carol);
        vm.expectRevert(invalid);
        swap.zkWithdrawFbtc(PROOF, root, nh, carol, otherNote);

        // a withdrawal signature cannot be reused for startEarning (action tags are distinct)
        bytes memory startSig = _startSig(address(this), nh, carol);
        vm.expectRevert(invalid);
        swap.zkWithdrawFbtc(PROOF, root, nh, carol, startSig);

        // recipient without a registered PQ key cannot withdraw at all
        vm.expectRevert(abi.encodeWithSelector(PqAuth.PqKeyNotRegistered.selector, noKey));
        swap.zkWithdrawFbtc(PROOF, root, nh, noKey, "");

        assertFalse(swap.nullifierHashes(nh));
        assertEq(fbtc.balanceOf(carol), 0);
    }

    function test_stop_earning_needs_recipient_pq_signature() public {
        bytes32 root = _deposit(5);
        bytes32 nh = bytes32(uint256(0x9));
        bytes memory startSig = _startSig(address(this), nh, carol);
        swap.startEarning(PROOF, root, nh, carol, startSig);

        // msg.sender is the recipient but the signature is forged
        bytes memory forged = _sign(mallory, swap.stopEarningDigest(carol, nh));
        vm.prank(carol);
        vm.expectRevert(abi.encodeWithSelector(PqAuth.InvalidPqSignature.selector, carol));
        swap.stopEarning(nh, forged);
        assertTrue(swap.isEarning(nh));

        bytes memory good = _stopSig(carol, nh, carol);
        vm.prank(carol);
        swap.stopEarning(nh, good);
        assertFalse(swap.isEarning(nh));
    }

    function test_admin_needs_owner_pq_signature_and_is_one_shot() public {
        MockPriceFeed feed2 = new MockPriceFeed();
        MockPriceFeed feed3 = new MockPriceFeed();
        bytes memory invalid = abi.encodeWithSelector(PqAuth.InvalidPqSignature.selector, address(this));

        // owner's ECDSA key alone is not enough: signature from another PQ key
        bytes memory forged = _sign(mallory, swap.adminDigest(swap.ACT_SET_PRICE_FEED(), abi.encode(address(feed2)), 0));
        vm.expectRevert(invalid);
        swap.setPriceFeed(IPriceFeed(address(feed2)), forged);
        assertEq(swap.adminNonce(), 0);

        // valid owner signature works and consumes the nonce
        bytes memory good = _adminSig(swap.ACT_SET_PRICE_FEED(), abi.encode(address(feed2)));
        swap.setPriceFeed(IPriceFeed(address(feed2)), good);
        assertEq(address(swap.priceFeed()), address(feed2));
        assertEq(swap.adminNonce(), 1);

        // replaying the same signature fails (nonce moved on)
        vm.expectRevert(invalid);
        swap.setPriceFeed(IPriceFeed(address(feed2)), good);

        // a signature for feed2 cannot authorize feed3 (params are signed)
        bytes memory forFeed2 = _adminSig(swap.ACT_SET_PRICE_FEED(), abi.encode(address(feed2)));
        vm.expectRevert(invalid);
        swap.setPriceFeed(IPriceFeed(address(feed3)), forFeed2);

        // a signature for one admin action cannot authorize another
        bytes memory fusdSig = _adminSig(swap.ACT_SET_FUSD(), abi.encode(address(fusd)));
        vm.expectRevert(invalid);
        swap.setPriceFeed(IPriceFeed(address(feed3)), fusdSig);

        // a valid PQ signature does not let a non-owner in
        bytes memory valid = _adminSig(swap.ACT_SET_PRICE_FEED(), abi.encode(address(feed3)));
        vm.prank(carol);
        vm.expectRevert();
        swap.setPriceFeed(IPriceFeed(address(feed3)), valid);
    }

    function test_pq_digests_are_domain_separated() public {
        bytes32 nh = bytes32(uint256(7));
        bytes32 w = swap.withdrawDigest(alice, nh, carol);
        bytes32 st = swap.startEarningDigest(alice, nh, carol);
        assertTrue(w != st, "action tag separates digests");

        vm.chainId(block.chainid + 1);
        assertTrue(swap.withdrawDigest(alice, nh, carol) != w, "chain id separates digests");
    }
}