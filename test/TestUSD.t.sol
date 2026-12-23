// SPDX-License-Identifier: MIT 
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {TestUSD} from "../src/TestUSD.sol";

contract TestUSDTest is Test {
    TestUSD token;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    function setUp() public {
        token = new TestUSD();
        token.mint(alice, 100e6);
    }

    function test_TransferMovesMoney() public {
        vm.prank(alice);
        token.transfer(bob, 40e6);
        assertEq(token.balanceOf(alice), 60e6);
        assertEq(token.balanceOf(bob), 40e6);
    }
}