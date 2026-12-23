# agent-spend-controls

![CI](https://github.com/sddnav/agent-spend-controls/actions/workflows/test.yml/badge.svg)

On-chain spending controls for AI agents. A smart contract holds the funds; an agent can request payments, and the contract pays, holds or blocks them according to rules set by the owner.

## How it works

| Request | Result |
|---|---|
| Contract paused, payee not listed, or amount above maximum | Blocked |
| Amount within the auto-approve and daily limits | Paid |
| Otherwise | Pending owner approval |

| Role | Can |
|---|---|
| Agent | Request payments |
| Owner | Set payees and limits, approve, reject, withdraw, pause, replace the agent |

- Pending requests can be approved for 24 hours.
- Each request ID can be paid only once. Zero amounts are rejected.
- Owner-approved payments may exceed the daily limit and count towards it.
- Every decision on a valid request is emitted as an event with its reason.

## Demo

Requires [Foundry](https://book.getfoundry.sh/).

```bash
git clone --recurse-submodules https://github.com/sddnav/agent-spend-controls
cd agent-spend-controls
forge script script/Demo.s.sol
```

The script runs locally with limits of 5 USD (auto-approve), 20 USD (daily) and 50 USD (maximum):

| Step | Result |
|---|---|
| Agent requests 3 USD | Paid |
| Agent requests 30 USD | Pending |
| Agent requests 60 USD | Blocked |
| Owner approves the 30 USD request | Paid |

## Security

| Risk | Control |
|---|---|
| Leaked agent key | Payee list and limits; owner can pause or replace the agent |
| Duplicate request | Stored request IDs |
| Rules change while a request is pending | Payee, maximum and pause are checked again at approval |
| Reentrancy | State is updated before tokens are transferred |
| Token returns `false` instead of reverting | OpenZeppelin `SafeERC20` |
| Ownership sent to a wrong address | `Ownable2Step`: the new owner must accept |
| Funds locked without an owner | Renouncing ownership is disabled |

## Design

- **Daily spend** is stored per day number, so no scheduled reset is needed.
- **Blocked requests are not stored**, so the same ID can be retried after the rules change.
- **Unknown request IDs** return the status `None`.

## Tests

```bash
forge test
```

Unit tests cover access control, limits, approval, expiry, duplicates, transfers and events. Fuzz tests check three properties:

- A request above the auto-approve limit moves no funds.
- Agent requests alone do not exceed the daily limit.
- Unlisted addresses receive nothing.

## Limitations

- Not audited and not deployed.
- `TestUSD` has open minting and is for testing only.
- A single owner key controls the funds.
- The daily limit follows the UTC calendar day, so twice the limit can be spent around midnight.
- Expired requests keep the status `Pending` but can no longer be approved.

## Future work

- Testnet deployment with a verified contract.
- Multi-signature owner.
- Rolling 24-hour limit instead of calendar days.
