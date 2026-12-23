// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";

/// @title SpendingGuard
/// @notice Holds ERC-20 funds that an agent can spend only within rules set by the owner.
/// @dev The agent can never change rules or withdraw funds.
contract SpendingGuard is Ownable2Step {
    using SafeERC20 for IERC20;

    /// @notice State of a payment request. None means the ID is unknown.
    enum Decision {
        None,
        Paid,
        Pending,
        Blocked,
        Rejected
    }

    /// @notice A stored payment request.
    struct Request {
        address payee;
        uint256 amount;
        uint256 createdAt;
        Decision status;
    }

    /// @notice Token used for all payments.
    IERC20 public immutable token;

    /// @notice Address allowed to request payments.
    address public agent;
    /// @notice While true, no payment can be made.
    bool public paused;

    /// @notice Largest single payment made without owner approval.
    uint256 public autoApproveLimit;
    /// @notice Daily total up to which payments are made without owner approval.
    uint256 public dailyLimit;
    /// @notice Largest single payment allowed at all.
    uint256 public maxPerPayment;

    /// @notice Addresses that can receive payments.
    mapping(address => bool) public isPayee;
    /// @notice Total paid per day, keyed by days since the Unix epoch.
    mapping(uint256 => uint256) public spentOnDay;
    /// @notice Stored requests by ID. Blocked requests are not stored.
    mapping(bytes32 => Request) public requests;

    error NotAgent();
    error ZeroAmount();
    error DuplicateRequest();
    error InvalidLimits();
    error NotPending();
    error Expired();
    error ContractPaused();
    error NotAllowed();
    error RenounceDisabled();

    event Paused(bool paused);
    event AgentSet(address indexed agent);
    event PayeeSet(address indexed payee, bool allowed);
    event LimitsSet(uint256 autoApproveLimit, uint256 dailyLimit, uint256 maxPerPayment);
    event PaymentDecided(bytes32 indexed id, address indexed payee, uint256 amount, Decision decision, string reason);

    /// @param agent_ Address allowed to request payments.
    /// @param token_ ERC-20 token used for payments.
    constructor(address agent_, address token_) Ownable(msg.sender) {
        agent = agent_;
        token = IERC20(token_);
    }

    /// @notice Stops or resumes all payments.
    /// @param paused_ True to stop payments.
    function setPaused(bool paused_) external onlyOwner {
        paused = paused_;
        emit Paused(paused_);
    }

    /// @notice Replaces the agent, for example after a leaked key.
    /// @param agent_ New agent. The zero address disables requests.
    function setAgent(address agent_) external onlyOwner {
        agent = agent_;
        emit AgentSet(agent_);
    }

    /// @notice Adds or removes a payee.
    /// @param payee Address to update.
    /// @param allowed True to allow payments to it.
    function setPayee(address payee, bool allowed) external onlyOwner {
        isPayee[payee] = allowed;
        emit PayeeSet(payee, allowed);
    }

    /// @notice Sets the spending limits, in the smallest token unit.
    /// @param autoApprove_ Largest payment made without approval.
    /// @param daily_ Daily total made without approval.
    /// @param max_ Largest payment allowed.
    function setLimits(uint256 autoApprove_, uint256 daily_, uint256 max_) external onlyOwner {
        if (autoApprove_ > max_) revert InvalidLimits();
        autoApproveLimit = autoApprove_;
        dailyLimit = daily_;
        maxPerPayment = max_;
        emit LimitsSet(autoApprove_, daily_, max_);
    }

    /// @notice Requests a payment. It is paid, held for approval or blocked.
    /// @dev State is written before the transfer to prevent reentrancy.
    /// @param id Unique request ID chosen by the agent.
    /// @param payee Receiver of the payment.
    /// @param amount Amount in the smallest token unit.
    /// @return The decision taken.
    function requestPayment(bytes32 id, address payee, uint256 amount) external returns (Decision) {
        if (msg.sender != agent) revert NotAgent();
        if (amount == 0) revert ZeroAmount();
        if (requests[id].createdAt != 0) revert DuplicateRequest();
        if (paused) return _decide(id, payee, amount, Decision.Blocked, "paused");
        if (!isPayee[payee]) return _decide(id, payee, amount, Decision.Blocked, "unknown payee");
        if (amount > maxPerPayment) return _decide(id, payee, amount, Decision.Blocked, "above maximum");

        uint256 today = block.timestamp / 1 days;
        if (amount <= autoApproveLimit && spentOnDay[today] + amount <= dailyLimit) {
            spentOnDay[today] += amount;
            requests[id] = Request(payee, amount, block.timestamp, Decision.Paid);
            _decide(id, payee, amount, Decision.Paid, "auto-approved");
            token.safeTransfer(payee, amount);
            return Decision.Paid;
        }

        requests[id] = Request(payee, amount, block.timestamp, Decision.Pending);
        return _decide(id, payee, amount, Decision.Pending, "needs owner approval");
    }

    /// @notice Pays a pending request within 24 hours of its creation.
    /// @dev Rules are checked again because they may have changed since the request.
    /// @param id Request to approve.
    function approve(bytes32 id) external onlyOwner {
        Request storage r = requests[id];
        if (r.status != Decision.Pending) revert NotPending();
        if (paused) revert ContractPaused();
        if (block.timestamp > r.createdAt + 24 hours) revert Expired();
        if (!isPayee[r.payee] || r.amount > maxPerPayment) revert NotAllowed();

        r.status = Decision.Paid;
        spentOnDay[block.timestamp / 1 days] += r.amount;
        _decide(id, r.payee, r.amount, Decision.Paid, "approved by owner");
        token.safeTransfer(r.payee, r.amount);
    }

    /// @notice Rejects a pending request.
    /// @param id Request to reject.
    function reject(bytes32 id) external onlyOwner {
        Request storage r = requests[id];
        if (r.status != Decision.Pending) revert NotPending();

        r.status = Decision.Rejected;
        _decide(id, r.payee, r.amount, Decision.Rejected, "rejected by owner");
    }

    /// @notice Returns funds to the owner.
    /// @param amount Amount in the smallest token unit.
    function withdraw(uint256 amount) external onlyOwner {
        token.safeTransfer(owner(), amount);
    }

    /// @dev Disabled because a contract without an owner would lock its funds.
    function renounceOwnership() public pure override {
        revert RenounceDisabled();
    }

    /// @dev Logs a decision and returns it.
    function _decide(bytes32 id, address payee, uint256 amount, Decision decision, string memory reason)
        private
        returns (Decision)
    {
        emit PaymentDecided(id, payee, amount, decision, reason);
        return decision;
    }
}
