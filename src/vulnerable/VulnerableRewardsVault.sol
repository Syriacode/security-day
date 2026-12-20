// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {UUPSUpgradeable} from "@openzeppelin/contracts/proxy/utils/UUPSUpgradeable.sol";

/// @title VulnerableRewardsVault
/// @notice DO NOT DEPLOY. This contract is broken on purpose for a security lab.
contract VulnerableRewardsVault is UUPSUpgradeable {
    address public owner;

    event Paid(address indexed to, uint256 amount);

    // BUG: no `initializer` modifier, so initialize() can be called again by anyone, any time.
    // Whoever calls it last becomes owner (and can then pay out everything or upgrade the proxy).
    function initialize(address owner_) external {
        owner = owner_;
    }

    receive() external payable {}

    function pay(address payable to, uint256 amount) external {
        require(msg.sender == owner, "not owner");
        emit Paid(to, amount);
        (bool ok,) = to.call{value: amount}("");
        require(ok, "payment failed");
    }

    function _authorizeUpgrade(address) internal view override {
        require(msg.sender == owner, "not owner");
    }
}
