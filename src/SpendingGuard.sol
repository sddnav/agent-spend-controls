// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract SpendingGuard {
    enum Decision { Paid, Pending, Blocked }

    address public owner;
    address public agent;
    bool public paused;

    uint256 public autoApproveLimit;
    uint256 public dailyLimit;
    uint256 public maxPerPayment;

    mapping(address => bool) public isPayee;
    mapping(uint256 => uint256) public spentOnDay; // day number => total paid

    error NotOwner();
    error NotAgent();
    error InvalidLimits();


    event Paused(bool paused);
    event PayeeSet(address indexed payee, bool allowed);
    event LimitsSet(uint256 autoApproveLimit, uint256 dailyLimit,uint256 maxPerPayment);
    event PaymentDecided(address indexed payee, uint256 amount, Decision decision, string reason);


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
    
    function setPayee(address payee, bool allowed) external onlyOwner {
        isPayee[payee] = allowed;
        emit PayeeSet(payee, allowed);
    }

    function setLimits(uint256 autoApprove_, uint256 daily_, uint256 max_) external onlyOwner {
        if (autoApprove_ > max_) revert InvalidLimits();
        autoApproveLimit = autoApprove_;
        dailyLimit = daily_;
        maxPerPayment = max_;
        emit LimitsSet(autoApprove_, daily_, max_);
    }

    function requestPayment(address payee, uint256 amount) external returns (Decision) {
        if (msg.sender != agent) revert NotAgent();

        if (paused) return _decide(payee, amount, Decision.Blocked, "paused");
        if (!isPayee[payee]) return _decide(payee, amount, Decision.Blocked, "unknown payee");
        if (amount > maxPerPayment) return _decide(payee, amount, Decision.Blocked, "above maximum");

        uint256 today = block.timestamp / 1 days;
        if (amount <= autoApproveLimit && spentOnDay[today] + amount <= dailyLimit) {
            spentOnDay[today] += amount;
            return _decide(payee, amount, Decision.Paid, "auto-approved");
        }
        return _decide(payee, amount, Decision.Pending, "needs owner approval");
    }

    function _decide(address payee, uint256 amount, Decision decision, string memory reason)
        private
        returns (Decision)
    {
        emit PaymentDecided(payee, amount, decision, reason);
        return decision;
    }



}