// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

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
