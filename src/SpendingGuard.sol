// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";

contract SpendingGuard is Ownable2Step {
    using SafeERC20 for IERC20;
    IERC20 public immutable token;

    enum Decision {
        None,
        Paid,
        Pending,
        Blocked,
        Rejected
    }

    address public agent;
    bool public paused;

    uint256 public autoApproveLimit;
    uint256 public dailyLimit;
    uint256 public maxPerPayment;

    mapping(address => bool) public isPayee;
    mapping(uint256 => uint256) public spentOnDay; // day number => total paid

    struct Request {
        address payee;
        uint256 amount;
        uint256 createdAt;
        Decision status;
    }

    mapping(bytes32 => Request) public requests;

    error DuplicateRequest();

    error NotAgent();
    error InvalidLimits();

    error NotPending();
    error Expired();
    error ContractPaused();
    error NotAllowed();

    error ZeroAmount();
    error RenounceDisabled();

    event Paused(bool paused);
    event PayeeSet(address indexed payee, bool allowed);
    event LimitsSet(uint256 autoApproveLimit, uint256 dailyLimit, uint256 maxPerPayment);
    event PaymentDecided(bytes32 indexed id, address indexed payee, uint256 amount, Decision decision, string reason);
    event AgentSet(address indexed agent);

    constructor(address agent_, address token_) Ownable(msg.sender) {
        agent = agent_;
        token = IERC20(token_);
    }

    function setPaused(bool paused_) external onlyOwner {
        paused = paused_;
        emit Paused(paused_);
    }

    function setAgent(address agent_) external onlyOwner {
        agent = agent_;
        emit AgentSet(agent_);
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

    function reject(bytes32 id) external onlyOwner {
        Request storage r = requests[id];
        if (r.status != Decision.Pending) revert NotPending();

        r.status = Decision.Rejected;
        _decide(id, r.payee, r.amount, Decision.Rejected, "rejected by owner");
    }

    function withdraw(uint256 amount) external onlyOwner {
        token.safeTransfer(owner(), amount);
    }

    function _decide(bytes32 id, address payee, uint256 amount, Decision decision, string memory reason)
        private
        returns (Decision)
    {
        emit PaymentDecided(id, payee, amount, decision, reason);
        return decision;
    }

    function renounceOwnership() public pure override {
        revert RenounceDisabled();
    }
}
