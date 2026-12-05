# DoraHacks Submission Draft — DO NOT SUBMIT YET

> Status: DRAFT. `forge test` is green (13/13, 28 Nov 2026). Deployment is
> pending funding — the deployer needs ~0.02 Sepolia ETH from a faucet
> (browser step, see README). Do not submit until the contracts are deployed
> and the on-chain reaction (Cron100 tick → PaymentRequested → Paid) is
> verified with explorer links. Submission is the owner's step (needs the
> owner's DoraHacks login).

## Title

**Payday — Recurring Payments That Run Themselves on Reactive Network**

## Track

Set It and Forget It

## Short description

Payday makes recurring payments truly automatic. Fund a vault once, pick a
recipient and an amount, and Reactive Network pays on schedule — no keeper,
no bot, no cron job, no polling. A reactive contract on Reactive Lasna
listens to the network's own Cron100 ticks and, when a payment is due,
requests a callback to a vault on Ethereum Sepolia that pays out demo tokens
to the recipient. Everything is on-chain and event-driven.

## Long description

Paying someone regularly on-chain still means someone — or something — has to
send a transaction every period. Keepers, bots and cron jobs are the usual
answer, and they are exactly the trusted, always-online middlemen that
on-chain automation was supposed to remove.

Payday removes them. A reactive smart contract on Reactive Lasna subscribes
to the network's own `Cron100` events (every 100 blocks, ~2 minutes). Each
tick it counts time for every registered schedule; when a schedule is due it
asks the system contract for a callback to the PaydayVault on Ethereum
Sepolia. The vault authenticates the callback twice — the caller must be the
Sepolia callback proxy, and the injected sender address must be the
authorized reactive contract — then transfers the period amount to the
recipient.

Use cases: salaries, subscriptions, allowances, recurring donations, DCA
purchases. Each schedule has a `ticksPerPeriod` (1 = every ~2 min for demo,
720 = ~daily, 21600 = ~monthly). The vault holds the funds, the reactive
contract holds only timing state, and either side can be paused or cancelled
by its owner. No off-chain component exists anywhere in the loop.

## How it is genuinely reactive (not polling / not a cron job)

- The trigger is a `Cron100` event emitted by Reactive Network itself — the
  contract never polls, never runs a keeper, and no external service calls it.
- `react()` only runs when the network delivers a subscribed event.
- The payout is a real cross-chain callback (Lasna → Sepolia) executed by
  the network's callback proxy, authenticated on both sides.

## Repository

https://github.com/taufik52/reactive-omni-payday

## Live deployment (testnet) — v2 (Omni), TBD until redeploy

| Contract | Chain | Address |
|---|---|---|
| PaydayReactive | Reactive Lasna (5318007) | _TBD_ |
| PaydayVault | Ethereum Sepolia (11155111) | _TBD_ |
| PaydayToken (PAYD) | Ethereum Sepolia (11155111) | _TBD_ |

v1 (legacy library) was deployed 5 Dec 2026 ~09:01 WIB
(Reactive 0x10F4BC99A4F766a789a49BFDAb6F32a8e979189E, Vault
0x88B3B8FD7DA91555A479Eac57007B5fc98d23860, Token
0x8ca23525D4079fd21D2c571c010884c5B4665394) but DIED on its first Cron100
tick: Lasna is on the Omni fork since 2026-10-07 and v1 authenticated
against the legacy system contract. Do not use v1 addresses as proof.

Verification (to fill after deploy):
- Lasna `PaymentRequested` tx: _TBD_
- Sepolia `Paid` tx: _TBD_
- Recipient PAYD balance before/after: _TBD_

## Demo video

_TBD — see demo/DEMO-SCRIPT.md. Planned: 60–90 seconds showing the vault
balance, waiting for two Cron100 ticks, and the recipient balance growing on
the Sepolia explorer, plus a 30-second architecture walkthrough._

## How to reproduce

```bash
git clone https://github.com/taufik52/reactive-omni-payday
cd reactive-omni-payday
forge test -vv
cp .env.example .env   # fresh testnet key only
bash script/deploy.sh  # needs Sepolia ETH + lREACT (see README)
```

## Team

Solo builder — Taufik Fahtur Rahman (@taufik52).
