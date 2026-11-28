# Payday — Set It and Forget It (Reactive Omni Buildathon)

**Payday makes recurring payments truly automatic: fund once, and Reactive
Network pays on schedule — no keeper, no bot, no cron job, no polling.**

A reactive smart contract on Reactive Lasna listens to the network's own
`Cron100` ticks (every 100 blocks, ~2 minutes) and, when a payment is due,
requests a callback to a vault on Ethereum Sepolia that pays demo tokens to
the recipient. The whole loop is on-chain and event-driven.

## Track

**Set It and Forget It** — personal automation (recurring payments) that
anyone can use without contract experience.

## How it works

```
Cron100 tick (Lasna) ──▶ PaydayReactive.react() ──▶ emit Callback event
      ──▶ Callback Proxy (Sepolia) ──▶ PaydayVault.pay() ──▶ PAYD → recipient
```

1. `PaydayReactive` (Lasna) subscribes to `Cron100` from the legacy system
   contract (`0x0000…fffFfF`, topic
   `0xb49937fb…`). Each tick it counts time per registered schedule.
2. When a schedule is due, it requests a callback to `PaydayVault.pay()`
   on Ethereum Sepolia. The first payload argument is a placeholder address
   the network overwrites with the reactive contract's address — that is how
   the vault authenticates the call.
3. `PaydayVault` verifies the call twice (`onlyServiceProvider` — the caller
   must be the Sepolia callback proxy; `onlyCallbackSender` — the injected
   address must be the authorized reactive contract) and transfers the
   period amount of `PaydayToken` (PAYD, a demo ERC-20) to the recipient.

Each schedule has a `ticksPerPeriod`: `1` = every ~2 min (demo), `720` =
~daily, `21600` = ~monthly. The vault holds the funds; the reactive contract
holds only timing state. Either side can be paused/cancelled by the owner.

## Contracts

| Contract | Chain | Role |
|---|---|---|
| `PaydayReactive` | Reactive Lasna (5318007) | Subscribes to Cron100, requests payment callbacks |
| `PaydayVault` | Ethereum Sepolia (11155111) | Holds PAYD, pays recipients on authenticated callbacks |
| `PaydayToken` | Ethereum Sepolia (11155111) | Demo ERC-20 (PAYD), owner-minted for the vault |

## Deployment (testnet only — no mainnet funds anywhere)

Prerequisites: Foundry (`forge`, `cast`), a fresh testnet-only deployer key.

```bash
cp .env.example .env   # fill PRIVATE_KEY with a FRESH testnet key
# 1. Fund the deployer with Sepolia ETH (any public Sepolia faucet).
# 2. Get lREACT: send Sepolia ETH to 0x9b9BB25f1A81078C544C829c5EB7822d747Cf434
#    (1 ETH -> 100 lREACT; 0.05 ETH is plenty for this demo).
bash script/deploy.sh
```

`deploy.sh` runs, in order: deploy `PaydayReactive` on Lasna → deploy
`PaydayToken` + `PaydayVault` on Sepolia, create schedule #0, fund the vault
→ wire the reactive contract to the vault and register the schedule.
Deployment logs are saved as `deployments-*.log`.

### Verify the reaction on-chain

1. Lasna explorer — `PaydayReactive` should emit `PaymentRequested` on
   every due tick:
   `https://lasna.reactscan.net/address/<REACTIVE_ADDRESS>`
2. Sepolia explorer — `PaydayVault` should emit `Paid` and the recipient's
   PAYD balance should grow by `AMOUNT_PER_PERIOD` per payment:
   `https://sepolia.etherscan.io/address/<VAULT_ADDRESS>`
3. With `TICKS_PER_PERIOD=1` the first payment lands ~2 minutes after
   wiring; a second one ~2 minutes later.

## Tests

```bash
forge test -vv
```

Unit tests cover: schedule creation, funding, authenticated `pay()` (proxy
only, correct reactive address only), underfunded/cancelled reverts, Cron100
tick counting, due detection, non-Cron filtering, and access control. The
tests run against a local EVM with no live network.

## Project layout

```
src/
  PaydayReactive.sol   # reactive contract (Lasna)
  PaydayVault.sol      # callback contract (Sepolia)
  PaydayToken.sol      # demo ERC-20 (Sepolia)
test/
  Payday.t.sol         # unit tests
script/
  DeployLasna.s.sol    # deploy reactive
  DeploySepolia.s.sol  # deploy token + vault, create + fund schedule
  WireUp.s.sol         # setTarget + registerSchedule
  deploy.sh            # full pipeline
RESEARCH.md            # verified Reactive Network facts used by this build
SUBMISSION-DRAFT.md    # DoraHacks submission draft (NOT submitted)
demo/DEMO-SCRIPT.md    # demo video shot list + narration
```

## Implementation note — library version

The contracts are built against **reactive-lib v0.2.0**, the published
library (`forge install Reactive-Network/reactive-lib`). Its API differs
from the current docs site, which documents a newer, unpublished API
(`SYSTEM`, `requestCallbackV_1_0`, two-argument `AbstractCallback`,
`LogRecord` fields `topic0`/`chainId`/`blockNumber`). The v0.2.0 reality,
verified by reading the installed library source:

- Subscriptions go through `service` (legacy system contract
  `0x0000…fffFfF`) inherited from `AbstractReactive`.
- Callbacks are requested by emitting the `Callback` event declared in
  `IReactive` — the network executes the payload on the destination chain.
  (This is the live mechanism on Lasna: other deployed projects use the
  same `Callback(...)` emission pattern.)
- `LogRecord` fields are `chain_id`, `topic_0`, `block_number`, etc.
- `PaydayVault` inherits `AbstractPayer` directly and implements the two
  callback guards itself, because v0.2.0's `AbstractCallback` records
  `msg.sender` as the authorized RVM id, which cannot be the reactive
  contract.

## Status

- [x] `forge test` green (13/13, 28 Nov 2026)
- [ ] Deployed to Lasna + Sepolia (addresses below once deployed — **blocked:
  deployer needs Sepolia ETH from a faucet; no scriptable faucet works from
  this VM, see RESEARCH.md**)
- [ ] On-chain reaction verified (Cron100 tick → `PaymentRequested` → `Paid`)
- [ ] Demo video recorded
- [ ] Submitted to DoraHacks (owner's step — not done by the agent)

### Deployed addresses

| Contract | Address |
|---|---|
| PaydayReactive (Lasna) | _TBD_ |
| PaydayVault (Sepolia) | _TBD_ |
| PaydayToken (Sepolia) | _TBD_ |

## License

MIT
