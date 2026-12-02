// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";

import {PrivateSwap} from "../src/PrivateSwap.sol";
import {IVerifier} from "../src/interfaces/IVerifier.sol";
import {IPriceFeed} from "../src/interfaces/IPriceFeed.sol";
import {IPqcVerify, IPqKeyRegistry} from "../src/interfaces/IPqcVerify.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";
import {MockPriceFeed} from "../src/mocks/MockPriceFeed.sol";
import {MockPqcVerify, MockPqKeyRegistry} from "../test/mocks/MockPqcVerify.sol";

/// @notice Deploys PrivateSwap. VERIFIER is required (generate it with `bb write_solidity_verifier`
///         and deploy it first). FBTC / FETH / FUSD / PRICE_FEED fall back to freshly deployed mocks
///         when unset; VTOKEN falls back to address(0), which disables the yield feature.
///
///         PQ_VERIFIER / PQ_REGISTRY point at QoreChain's PQC Verify (0x...0a01) and PQC Key Status
///         (0x...0a02) precompiles. They are required. Only for local demos, set USE_PQ_MOCKS=true to
///         deploy the insecure mocks.
///
///   forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast --slow
contract Deploy is Script {
    function run() external returns (PrivateSwap swap) {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address verifier = vm.envAddress("VERIFIER");

        vm.startBroadcast(pk);

        address fbtc = vm.envOr("FBTC", address(0));
        if (fbtc == address(0)) fbtc = address(new MockERC20("fBTC", "fBTC", 8));

        address FETH = vm.envOr("FETH", address(0));
        if (FETH == address(0)) FETH = address(new MockERC20("fETH", "fETH", 18));

        address fusd = vm.envOr("FUSD", address(0));
        if (fusd == address(0)) fusd = address(new MockERC20("fUSD", "fUSD", 6));

        address feed = vm.envOr("PRICE_FEED", address(0));
        if (feed == address(0)) feed = address(new MockPriceFeed());

        address vToken = vm.envOr("VTOKEN", address(0));

        address pqVerifier = vm.envOr("PQ_VERIFIER", address(0));
        address pqRegistry = vm.envOr("PQ_REGISTRY", address(0));
        if (vm.envOr("USE_PQ_MOCKS", false)) {
            if (pqVerifier == address(0)) pqVerifier = address(new MockPqcVerify());
            if (pqRegistry == address(0)) pqRegistry = address(new MockPqKeyRegistry());
        }
        require(pqVerifier != address(0) && pqRegistry != address(0), "set PQ_VERIFIER and PQ_REGISTRY");

        swap = new PrivateSwap(
            IVerifier(verifier),
            IERC20(fbtc),
            IERC20(FETH),
            IERC20(fusd),
            IERC4626(vToken),
            IPriceFeed(feed),
            IPqcVerify(pqVerifier),
            IPqKeyRegistry(pqRegistry)
        );

        vm.stopBroadcast();

        console.log("PrivateSwap :", address(swap));
        console.log("verifier    :", verifier);
        console.log("fBTC        :", fbtc);
        console.log("fETH        :", FETH);
        console.log("fUSD        :", fusd);
        console.log("priceFeed   :", feed);
        console.log("vToken      :", vToken);
        console.log("pqVerifier  :", pqVerifier);
        console.log("pqRegistry  :", pqRegistry);
    }
}