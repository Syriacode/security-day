// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";
import {VulnerableRewardsVault} from "../src/vulnerable/VulnerableRewardsVault.sol";
import {RewardsVault} from "../src/fixed/RewardsVault.sol";

contract VaultAttackTest is Test {
    address treasury;
    address mallory;

    function setUp() public {
        treasury = makeAddr("treasury");
        mallory = makeAddr("mallory");
    }

    function test_AttackWorksOnVulnerableVault() public {
        VulnerableRewardsVault implementation = new VulnerableRewardsVault();
        ERC1967Proxy proxy =
            new ERC1967Proxy(address(implementation), abi.encodeCall(VulnerableRewardsVault.initialize, (treasury)));
        VulnerableRewardsVault vault = VulnerableRewardsVault(payable(address(proxy)));

        deal(address(vault), 100 ether);

        vm.startPrank(mallory);
        vault.initialize(mallory);
        vault.pay(payable(mallory), 100 ether);
        vm.stopPrank();

        assertEq(vault.owner(), mallory, "mallory took ownership");
        assertEq(mallory.balance, 100 ether, "mallory drained the vault");
        assertEq(address(vault).balance, 0, "vault is empty");
    }

    function _deployFixed() internal returns (RewardsVault vault) {
        RewardsVault implementation = new RewardsVault();
        ERC1967Proxy proxy =
            new ERC1967Proxy(address(implementation), abi.encodeCall(RewardsVault.initialize, (treasury)));
        vault = RewardsVault(payable(address(proxy)));
        deal(address(vault), 100 ether);
    }

    function test_AttackFailsOnFixedVault() public {
        RewardsVault vault = _deployFixed();

        vm.startPrank(mallory);
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        vault.initialize(mallory);

        vm.expectRevert("not owner");
        vault.pay(payable(mallory), 100 ether);
        vm.stopPrank();

        assertEq(vault.owner(), treasury, "owner is still treasury");
        assertEq(address(vault).balance, 100 ether, "vault still holds 100 ether");
    }

    function test_ImplementationCannotBeInitialized() public {
        RewardsVault bare = new RewardsVault();

        vm.prank(mallory);
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        bare.initialize(mallory);
    }

    function test_OwnerCanStillPay() public {
        RewardsVault vault = _deployFixed();
        address alice = makeAddr("alice");

        vm.prank(treasury);
        vault.pay(payable(alice), 1 ether);

        assertEq(alice.balance, 1 ether, "alice was paid");
        assertEq(address(vault).balance, 99 ether, "vault paid out 1 ether");
    }
}
