// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {SpendingGuard} from "../src/SpendingGuard.sol";

contract SpendingGuardTest is Test {
    SpendingGuard guard;
    address agent = makeAddr("agent");
    address stranger = makeAddr("stranger");

    function setUp() public {
        guard = new SpendingGuard(agent);
    }

    function test_DeployerIsOwner() public view {
        assertEq(guard.owner(), address(this));
        assertEq(guard.agent(), agent);
    }

    function test_OwnerCanPause() public {
        guard.setPaused(true);
        assertTrue(guard.paused());
    }

    function test_StrangerCannotPause() public {
        vm.prank(stranger);
        vm.expectRevert(SpendingGuard.NotOwner.selector);
        guard.setPaused(true);
    }
}