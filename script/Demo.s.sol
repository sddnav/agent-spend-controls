// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {SpendingGuard} from "../src/SpendingGuard.sol";
import {TestUSD} from "../src/TestUSD.sol";

/// @notice Local walkthrough of the payment flow. Nothing is sent to a network.
contract Demo is Script {
    function run() external {
        address agent = makeAddr("agent");
        address shop = makeAddr("shop");

        // Owner: deploy, fund and set the rules.
        TestUSD token = new TestUSD();
        SpendingGuard guard = new SpendingGuard(agent, address(token));
        token.mint(address(guard), 100e6);
        guard.setLimits(5e6, 20e6, 50e6);
        guard.setPayee(shop, true);

        // Agent: three requests.
        vm.startPrank(agent);
        _print("Agent requests 3 USD: ", guard.requestPayment("order-1", shop, 3e6));
        _print("Agent requests 30 USD:", guard.requestPayment("order-2", shop, 30e6));
        _print("Agent requests 60 USD:", guard.requestPayment("order-3", shop, 60e6));
        vm.stopPrank();

        // Owner: approve the pending request.
        guard.approve("order-2");
        console.log("Owner approves the 30 USD request");

        console.log("Shop received (USD):", token.balanceOf(shop) / 1e6);
        console.log("Guard holds (USD):", token.balanceOf(address(guard)) / 1e6);
    }

    function _print(string memory label, SpendingGuard.Decision decision) private pure {
        string[5] memory names = ["None", "Paid", "Pending", "Blocked", "Rejected"];
        console.log(label, names[uint256(decision)]);
    }
}
