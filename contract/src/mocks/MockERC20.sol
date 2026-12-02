// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @title MockERC20
/// @notice Test token with configurable decimals and a public `mint`, so anyone can fund themselves.
///         Replaces `MockUSDC` from the Cairo contracts and also covers test fBTC (8) and fETH (18):
///           new MockERC20("fUSD", "fUSD", 6)
///           new MockERC20("fBTC", "fBTC", 8)
///           new MockERC20("fETH", "fETH", 18)
contract MockERC20 is ERC20 {
    uint8 private immutable _decimals;

    constructor(string memory name_, string memory symbol_, uint8 decimals_) ERC20(name_, symbol_) {
        _decimals = decimals_;
    }

    function decimals() public view override returns (uint8) {
        return _decimals;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}