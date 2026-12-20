// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title VulnerableCrowdfund
/// @notice DO NOT DEPLOY. This contract is broken on purpose for a security lab.
contract VulnerableCrowdfund {
    address public creator;
    uint256 public goal;
    uint256 public deadline;
    uint256 public totalRaised;
    mapping(address => uint256) public contributions;
    address[] public contributors;

    constructor(uint256 goal_, uint256 duration) {
        creator = msg.sender;
        goal = goal_;
        deadline = block.timestamp + duration;
    }

    function contribute() external payable {
        require(block.timestamp < deadline, "crowdfund closed");
        require(msg.value > 0, "send some ETH");

        if (contributions[msg.sender] == 0) {
            contributors.push(msg.sender);
        }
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

    function refundAll() external {
        require(block.timestamp >= deadline, "crowdfund open");
        require(totalRaised < goal, "goal reached");

        // BUG: unbounded loop over every contributor; gas cost grows with each new contributor,
        // so enough tiny contributions can make this call too expensive to ever run.
        for (uint256 i = 0; i < contributors.length; i++) {
            address contributor = contributors[i];
            uint256 amount = contributions[contributor];
            contributions[contributor] = 0;

            // BUG: push payment. One contributor whose receive() reverts makes the whole loop
            // revert, so nobody gets a refund and (goal not reached) the creator can't claim either.
            (bool ok,) = contributor.call{value: amount}("");
            require(ok, "refund failed");
        }
    }
}
