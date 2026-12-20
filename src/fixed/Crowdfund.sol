// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title Crowdfund
contract Crowdfund {
    address public creator;
    uint256 public goal;
    uint256 public deadline;
    uint256 public totalRaised;
    mapping(address => uint256) public contributions;

    constructor(uint256 goal_, uint256 duration) {
        creator = msg.sender;
        goal = goal_;
        deadline = block.timestamp + duration;
    }

    function contribute() external payable {
        require(block.timestamp < deadline, "crowdfund closed");
        require(msg.value > 0, "send some ETH");

        contributions[msg.sender] += msg.value;
        totalRaised += msg.value;
    }

    function claimFunds() external {
        require(msg.sender == creator, "not creator");
        require(block.timestamp >= deadline, "crowdfund open");
        require(totalRaised >= goal, "goal not reached");

        (bool ok,) = creator.call{value: address(this).balance}("");
        require(ok, "transfer failed");
    }

    /// @notice If the goal was missed, each contributor pulls their own refund.
    function claimRefund() external {
        require(block.timestamp >= deadline, "crowdfund open");
        require(totalRaised < goal, "goal reached");
        uint256 amount = contributions[msg.sender];
        require(amount > 0, "nothing to refund");
        contributions[msg.sender] = 0;
        (bool ok,) = msg.sender.call{value: amount}("");
        require(ok, "refund failed");
    }
}
