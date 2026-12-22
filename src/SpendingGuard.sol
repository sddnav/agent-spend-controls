// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract SpendingGuard {
    address public owner;
    address public agent;
    bool public paused;

    error NotOwner();


    event Paused(bool paused);


    constructor(address agent_)  {
        owner = msg.sender;
        agent = agent_;
    }


    modifier onlyOwner ()  {
        if (msg.sender != owner) revert NotOwner() ;
        _;
    }

    function setPaused(bool paused_) external onlyOwner {
        paused = paused_;
        emit Paused(paused_);
    }
}