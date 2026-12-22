// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {SpendingGuard} from "../src/SpendingGuard.sol";

contract SpendingGuardTest is Test {
    SpendingGuard guard;
    address agent = makeAddr("agent");
    address stranger = makeAddr("stranger");
    address payee = makeAddr("payee");

    function setUp() public {
        guard = new SpendingGuard(agent);
        guard.setLimits(5, 20, 50);
        guard.setPayee(payee, true);
    }

    //agent requests payment (helper)
    function request(address to, uint256 amount) internal returns (SpendingGuard.Decision) {
        vm.prank(agent);
        return guard.requestPayment(to, amount);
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

    function test_SmallPaymentIsPaid() public {
        assertEq(uint256(request(payee, 5)), uint256(SpendingGuard.Decision.Paid));
        assertEq(guard.spentOnDay(block.timestamp / 1 days), 5);
    }

    function test_MediumPaymentNeedsApproval() public {
        assertEq(uint256(request(payee, 10)), uint256(SpendingGuard.Decision.Pending));
    }

    function test_AboveMaximumIsBlocked() public {
        assertEq(uint256(request(payee, 51)), uint256(SpendingGuard.Decision.Blocked));
    }

    function test_UnknownPayeeIsBlocked() public {
        assertEq(uint256(request(stranger, 1)), uint256(SpendingGuard.Decision.Blocked));
    }

    function test_PauseBlocksPayments() public {
        guard.setPaused(true);
        assertEq(uint256(request(payee, 1)), uint256(SpendingGuard.Decision.Blocked));
    }

    function test_DailyLimitTriggersApproval() public {
        for (uint256 i=0; i < 4; i++) request(payee, 5); // 4x5=20, limit reached
        assertEq(uint256(request(payee, 5)), uint256(SpendingGuard.Decision.Pending));
    }

    function test_NewDayResetsLimit() public {
        for (uint256 i=0; i<4; i++) request(payee, 5);
        vm.warp(block.timestamp + 1 days); // jump one day ahead
        assertEq(uint256(request(payee, 5)), uint256(SpendingGuard.Decision.Paid));
    }

    function test_OnlyAgentCanRequest() public {
        vm.prank(stranger);
        vm.expectRevert(SpendingGuard.NotAgent.selector);
        guard.requestPayment(payee, 1);
    }

    function test_InvalidLimitsRejected() public {
        vm.expectRevert(SpendingGuard.InvalidLimits.selector);
        guard.setLimits(60, 20, 50); //auto-apprive above maximum
    }
}