# agent-spend-controls

A smart contract that limits what an AI agent can spend. The agent requests payments; the contract pays, holds or blocks them according to rules set by the owner.

## Rules

| Request | Result |
|---|---|
| Contract paused, payee not listed, or amount above maximum | Blocked |
| Amount within auto-approve and daily limit | Paid |
| Otherwise | Pending owner approval |

- Only the agent can request payments. Only the owner can change rules, approve, reject, withdraw or pause.
- Pending requests can be approved for 24 hours. Payee and maximum are checked again at approval.
- Each request ID can be paid only once. Zero amounts are rejected.
- Owner-approved payments may exceed the daily limit and count towards it.
- Every decision on a valid request is emitted as an event with its reason.

## Design

- **ERC-20 transfers** through OpenZeppelin `SafeERC20`.
- **Checks, effects, interactions:** state is updated before tokens move.
- **Daily spend** is stored per day number, so no scheduled reset is needed.
- **Blocked requests are not stored**, so the same ID can be retried after the owner changes the rules.

## Run

Requires [Foundry](https://book.getfoundry.sh/).

```bash
git clone --recurse-submodules https://github.com/sddnav/agent-spend-controls
cd agent-spend-controls
forge test
```

## Tests

Unit tests cover access control, limits, approval, expiry, duplicates and transfers. Fuzz tests check three properties:

- The agent cannot move more than the auto-approve limit in a single request.
- Agent requests alone cannot exceed the daily limit.
- Unlisted addresses receive nothing.

## Limitations

- Not audited and not deployed.
- `TestUSD` has open minting and is for testing only.
- Owner and agent addresses cannot be changed.
- The daily limit follows the UTC calendar day, so twice the limit can be spent around midnight.
- Expired requests keep the status `Pending` but can no longer be approved.
