// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";
import {UUPSUpgradeable} from "@openzeppelin/contracts/proxy/utils/UUPSUpgradeable.sol";

/// @title RewardsVault
/// @notice Fixed version of VulnerableRewardsVault: initialize() can run only once,
///         and the bare implementation can never be initialized.
contract RewardsVault is Initializable, UUPSUpgradeable {
    address public owner;

    event Paid(address indexed to, uint256 amount);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        // Locks the implementation itself so nobody can initialize it directly.
        _disableInitializers();
    }

    // FIX: `initializer` makes this callable exactly once (through the proxy).
    function initialize(address owner_) external initializer {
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
