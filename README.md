# Payday — Set It and Forget It (Reactive Omni Buildathon)

**Payday makes recurring payments truly automatic: fund once, and Reactive
Network pays on schedule — no keeper, no bot, no cron job, no polling.**

A reactive smart contract on Reactive Lasna listens to the network's own
`Cron100` ticks (every 100 blocks, ~2 minutes) and, when a payment is due,
requests a callback to a vault on Ethereum Sepolia that pays demo tokens to
the recipient. The whole loop is on-chain and event-driven.

## Demo video

`demo/payday-demo.mp4` — 71.5 seconds, 1920×1080. A captioned walkthrough
of the loop: problem → architecture → setup → live proof (9 ticks,
9 payments, 900 PAYD to the recipient, no human transaction).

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

## Implementation note — library version (Omni)

The reactive contract is built against **reactive-lib-omni**
(`forge install Reactive-Network/reactive-lib-omni`), the library for the
Omni fork. Lasna migrated to Omni on 2026-10-07: subscriptions and `react()`
calls go through the Omni system contract `SYSTEM` at
`0x8888888888888888888888888888888888888888`, and callbacks are requested via
`SYSTEM.requestCallbackV_1_0()`. The legacy system contract at
`0x0000…fffFfF` still *emits* the Cron events, so it stays as the event-source
criterion in the subscription — but nothing subscribes or authenticates
through it anymore.

A v1 built on reactive-lib v0.2.0 (legacy) was deployed 2026-12-05 and died
on its first tick: `react()` reverted (its guard demanded the legacy caller),
the subscription went INACTIVE, and the contract was blacklisted — see
Reactscan for `0x10F4BC99A4F766a789a49BFDAb6F32a8e979189E`. Do not go back to
the legacy library on Lasna.

- Subscriptions go through `SYSTEM` (Omni, `0x8888…`) inherited from
  `AbstractReactive`.
- Callbacks are requested with `SYSTEM.requestCallbackV_1_0()` — the old
  `Callback` event is deprecated.
- `LogRecord` fields are `chainId`, `topic0`, `blockNumber`, etc.
- `PaydayVault` inherits `AbstractPayer` directly and implements the two
  callback guards itself, because v0.2.0's `AbstractCallback` records
  `msg.sender` as the authorized RVM id, which cannot be the reactive
  contract. (The vault lives on Sepolia and is unaffected by the Omni
  migration; it still builds against reactive-lib v0.2.0.)

## Status

- [x] `forge test` green (14/14, 5 Dec 2026 — Omni rewrite, incl. a regression test that the legacy system caller cannot drive `react()`)
- [x] Deployed to Lasna + Sepolia (v3 — Omni, gas limit 1M, 5 Dec 2026 ~10:12 WIB — addresses below)
- [x] On-chain reaction verified (Cron100 tick → `PaymentRequested` → `Paid`): first payment landed 10:18 WIB — recipient +100 PAYD, `Paid` tx `0x9198af8fef29b53ea3090166460fac1652ba9d44a04d2826b8b08f80ae1c6059` (Sepolia block 12273496)
- [ ] Demo video recorded
- [ ] Submitted to DoraHacks (owner's step — not done by the agent)

### Deployed addresses (v3 — Omni, current)

| Contract | Address |
|---|---|
| PaydayReactive (Lasna) | 0xe34077dEf6BF9D789a270387595BC2a68c69Ef73 |
| PaydayVault (Sepolia) | 0xbFB5efe6102aAF2CF65b3075c62EA73eCd9e65b4 |
| PaydayToken (Sepolia) | 0x97bC9a19153a87F62c06Ab1c5c3e32dF75150953 |

Schedule #0: recipient = deployer 0x2F5b5D6Ce7d5EA9d919D68d3804E8E140A5f6A39, 100 PAYD per period, vault holds 10,000 PAYD (9,900 after the first payment), ticks per period 1. v3 funding: reactive fund 0.15 lREACT (0.003 Sepolia ETH bridged 10:14 WIB, tx `0xc9f4a774bcdf844bebfe00111cb0d1b21dbcafaa8d6944b6b6f2f4e2bfec3597`), vault fund 0.001 Sepolia ETH. v3 changes `CALLBACK_GAS_LIMIT` 500k → 1M (see below); commit `2378d6d`.

### v2 (Omni, gas limit 500k — SUPERSEDED, never paid)

Deployed 5 Dec 2026 ~09:35 WIB (Reactive 0x05734c512F22cEeD44fC3881346b93E870419945, Vault 0xB46D752A4ff26Ee9BB43aa1523842C7E3Ae4645A, Token 0xb456b657288655e57210E65a1D296A30dd4c6249). Lasna side worked (20 ticks, `PaymentRequested` every tick, subscription ACTIVE) and callbacks reached the Sepolia proxy 8 times — but `vault.pay()` never executed: the relayer submits the destination tx with gas = the requested gas limit (500k), the proxy could only forward ~58k gas to `pay()`, and the token transfer ran out of gas (`pay()` reverted → `CallbackFailure`). Proven by replaying the exact callback calldata with `cast call --trace`: 500k gas fails, 1M gas succeeds end-to-end. v3 is the fix. Do not use v2 addresses as proof.

### v1 (legacy library — DEAD, do not use)

Deployed 5 Dec 2026 ~09:01 WIB but died on its first Cron100 tick
(09:01:17 WIB): `react()` reverted because v1 authenticated against the
legacy system contract while Omni drives it via `0x8888…`; subscription went
INACTIVE. 1 lREACT is stuck in the contract (no withdraw).

| Contract | Address |
|---|---|
| PaydayReactive (Lasna) | 0x10F4BC99A4F766a789a49BFDAb6F32a8e979189E |
| PaydayVault (Sepolia) | 0x88B3B8FD7DA91555A479Eac57007B5fc98d23860 |
| PaydayToken (Sepolia) | 0x8ca23525D4079fd21D2c571c010884c5B4665394 |

v1 funding: Google Cloud faucet 0.05 Sepolia ETH (tx 0x468afedc1fcd07f7c13adafd0c5436ed1e88858502d2c053625d608f62d68dc7) + 2× 0.01 ETH bridged to lREACT. Schedule #0: recipient = deployer 0x2F5b5D6Ce7d5EA9d919D68d3804E8E140A5f6A39, 100 PAYD per period, vault holds 10,000 PAYD, ticks per period 1 (~2 min).

## License

MIT
