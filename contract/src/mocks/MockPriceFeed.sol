// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IPriceFeed} from "../interfaces/IPriceFeed.sol";

/// @title MockPriceFeed
/// @notice Owner-settable price feed for tests and demos. Always reports `block.timestamp` as the
///         update time, so prices never go stale. Defaults (8 decimals):
///           BTC/USD  = $100,000
///           FETH/USD = $0.40 (mock value)
contract MockPriceFeed is IPriceFeed, Ownable {
    struct Feed {
        uint256 price;
        uint8 decimals;
    }

    bytes32 public constant BTC_USD = "BTC/USD";
    bytes32 public constant FETH_USD = "FETH/USD";

    mapping(bytes32 => Feed) private _feeds;

    error FeedNotSet(bytes32 assetKey);

    event PriceSet(bytes32 indexed assetKey, uint256 price, uint8 decimals);

    constructor() Ownable(msg.sender) {
        _setPrice(BTC_USD, 100_000 * 1e8, 8);
        _setPrice(FETH_USD, 40_000_000, 8);
    }

    function setPrice(bytes32 assetKey, uint256 price, uint8 decimals) external onlyOwner {
        _setPrice(assetKey, price, decimals);
    }

    function getPrice(bytes32 assetKey) external view returns (uint256 price, uint8 decimals, uint256 updatedAt) {
        Feed memory f = _feeds[assetKey];
        if (f.decimals == 0 && f.price == 0) revert FeedNotSet(assetKey);
        return (f.price, f.decimals, block.timestamp);
    }

    function _setPrice(bytes32 assetKey, uint256 price, uint8 decimals) private {
        _feeds[assetKey] = Feed(price, decimals);
        emit PriceSet(assetKey, price, decimals);
    }
}