// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {SpendingGuard} from "../src/SpendingGuard.sol";
import {TestUSD} from "../src/TestUSD.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract SpendingGuardTest is Test {
    SpendingGuard guard;
    TestUSD token;
    address agent = makeAddr("agent");
    address stranger = makeAddr("stranger");
    address payee = makeAddr("payee");

    function setUp() public {
        token = new TestUSD();
        guard = new SpendingGuard(agent, address(token));
        token.mint(address(guard), 1000); //fill the guard
        guard.setLimits(5, 20, 50);
        guard.setPayee(payee, true);
    }

    //agent requests payment (helper)
    uint256 nonce;

    function request(address to, uint256 amount) internal returns (SpendingGuard.Decision) {
        nonce++;
        vm.prank(agent);
        return guard.requestPayment(bytes32(nonce), to, amount);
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
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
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
        for (uint256 i = 0; i < 4; i++) request(payee, 5); // 4x5=20, limit reached
        assertEq(uint256(request(payee, 5)), uint256(SpendingGuard.Decision.Pending));
    }

    function test_NewDayResetsLimit() public {
        for (uint256 i = 0; i < 4; i++) request(payee, 5);
        vm.warp(block.timestamp + 1 days); // jump one day ahead
        assertEq(uint256(request(payee, 5)), uint256(SpendingGuard.Decision.Paid));
    }

    function test_OnlyAgentCanRequest() public {
        vm.prank(stranger);
        vm.expectRevert(SpendingGuard.NotAgent.selector);
        guard.requestPayment("x", payee, 1);
    }

    function test_InvalidLimitsRejected() public {
        vm.expectRevert(SpendingGuard.InvalidLimits.selector);
        guard.setLimits(60, 20, 50); //auto-approve above maximum
    }

    function test_PendingRequestIsStored() public {
        request(payee, 10);
        (address to, uint256 amount,, SpendingGuard.Decision status) = guard.requests(bytes32(uint256(1)));
        assertEq(to, payee);
        assertEq(amount, 10);
        assertEq(uint256(status), uint256(SpendingGuard.Decision.Pending));
    }

    function test_SameIdCannotBeUsedTwice() public {
        vm.prank(agent);
        guard.requestPayment("order-1", payee, 3);

        vm.expectRevert(SpendingGuard.DuplicateRequest.selector);
        vm.prank(agent);
        guard.requestPayment("order-1", payee, 3);
    }

    bytes32 constant FIRST = bytes32(uint256(1)); //ID of first request

    function statusOf(bytes32 id) internal view returns (SpendingGuard.Decision status) {
        (,,, status) = guard.requests(id);
    }

    function test_OwnerCanApprove() public {
        request(payee, 10);
        guard.approve(FIRST);
        assertEq(uint256(statusOf(FIRST)), uint256(SpendingGuard.Decision.Paid));
        assertEq(guard.spentOnDay(block.timestamp / 1 days), 10);
    }

    function test_OwnerCanReject() public {
        request(payee, 10);
        guard.reject(FIRST);
        assertEq(uint256(statusOf(FIRST)), uint256(SpendingGuard.Decision.Rejected));
    }

    function test_CannotApproveTwice() public {
        request(payee, 10);
        guard.approve(FIRST);
        vm.expectRevert(SpendingGuard.NotPending.selector);
        guard.approve(FIRST);
    }

    function test_CannotApproveAfter24Hours() public {
        request(payee, 10);
        vm.warp(block.timestamp + 25 hours);
        vm.expectRevert(SpendingGuard.Expired.selector);
        guard.approve(FIRST);
    }

    function test_StrangerCannotApprove() public {
        request(payee, 10);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        guard.approve(FIRST);
    }

    function test_SmallPaymentMovesMoney() public {
        request(payee, 5);
        assertEq(token.balanceOf(payee), 5);
        assertEq(token.balanceOf(address(guard)), 995);
    }

    function test_PendingMovesNothing() public {
        request(payee, 10);
        assertEq(token.balanceOf(payee), 0);
    }

    function test_ApprovalMovesMoney() public {
        request(payee, 10);
        guard.approve(FIRST);
        assertEq(token.balanceOf(payee), 10);
    }

    function test_OwnerCanWithdraw() public {
        guard.withdraw(1000);
        assertEq(token.balanceOf(address(this)), 1000);
    }

    function test_StrangerCannotWithdraw() public {
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        guard.withdraw(1);
    }

    function test_ZeroAmountRejected() public {
        vm.expectRevert(SpendingGuard.ZeroAmount.selector);
        vm.prank(agent);
        guard.requestPayment("zero", payee, 0);
    }

    function test_UnknownIdHasNoStatus() public view {
        assertEq(uint256(statusOf("does-not-exist")), uint256(SpendingGuard.Decision.None));
    }

    function test_OwnerCanReplaceAgent() public {
        address newAgent = makeAddr("newAgent");
        guard.setAgent(newAgent);

        vm.expectRevert(SpendingGuard.NotAgent.selector);
        vm.prank(agent);
        guard.requestPayment("old", payee, 1);

        vm.prank(newAgent);
        guard.requestPayment("new", payee, 1);
        assertEq(token.balanceOf(payee), 1);
    }

    function test_StrangerCannotReplaceAgent() public {
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        guard.setAgent(stranger);
    }

    function test_NewOwnerMustAccept() public {
        address newOwner = makeAddr("newOwner");
        guard.transferOwnership(newOwner);
        assertEq(guard.owner(), address(this));

        vm.prank(newOwner);
        guard.acceptOwnership();
        assertEq(guard.owner(), newOwner);
    }

    function test_OwnershipCannotBeRenounced() public {
        vm.expectRevert(SpendingGuard.RenounceDisabled.selector);
        guard.renounceOwnership();
    }

    function test_CannotApproveWhilePaused() public {
        request(payee, 10);
        guard.setPaused(true);
        vm.expectRevert(SpendingGuard.ContractPaused.selector);
        guard.approve(FIRST);
    }

    function test_CannotApproveRemovedPayee() public {
        request(payee, 10);
        guard.setPayee(payee, false);
        vm.expectRevert(SpendingGuard.NotAllowed.selector);
        guard.approve(FIRST);
    }

    function test_CannotApproveAboveLoweredMaximum() public {
        request(payee, 10);
        guard.setLimits(5, 20, 8);
        vm.expectRevert(SpendingGuard.NotAllowed.selector);
        guard.approve(FIRST);
    }

    function test_StrangerCannotReject() public {
        request(payee, 10);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        guard.reject(FIRST);
    }

    function test_EmitsDecision() public {
        vm.expectEmit(true, true, true, true, address(guard));
        emit SpendingGuard.PaymentDecided("order-1", payee, 3, SpendingGuard.Decision.Paid, "auto-approved");

        vm.prank(agent);
        guard.requestPayment("order-1", payee, 3);
    }

    // Rule 1: above auto limit, the agent can never move money alone
    function testFuzz_NoAutoPayAboveLimit(uint256 amount) public {
        amount = bound(amount, 6, 1000);
        request(payee, amount);
        assertEq(token.balanceOf(payee), 0);
    }

    // Rule 2: 20 random requests in one day never exceed the daily limit
    function testFuzz_DailyLimitHolds(uint256[20] memory amounts) public {
        for (uint256 i = 0; i < amounts.length; i++) {
            request(payee, bound(amounts[i], 1, 100));
        }
        assertLe(token.balanceOf(payee), 20);
    }

    // Rule 3: an unlisted address never receives anything
    function testFuzz_UnlistedNeverPaid(address to, uint256 amount) public {
        amount = bound(amount, 1, type(uint256).max);
        vm.assume(to != payee && to != address(guard));
        request(to, amount);
        assertEq(token.balanceOf(to), 0);
    }
}
