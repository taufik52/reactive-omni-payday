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

## Live deployment (testnet) — v3 (Omni, gas limit 1M), deployed 5 Dec 2026 ~10:12 WIB

| Contract | Chain | Address |
|---|---|---|
| PaydayReactive | Reactive Lasna (5318007) | 0xe34077dEf6BF9D789a270387595BC2a68c69Ef73 |
| PaydayVault | Ethereum Sepolia (11155111) | 0xbFB5efe6102aAF2CF65b3075c62EA73eCd9e65b4 |
| PaydayToken (PAYD) | Ethereum Sepolia (11155111) | 0x97bC9a19153a87F62c06Ab1c5c3e32dF75150953 |

v2 (Omni, gas limit 500k) was deployed 5 Dec 2026 ~09:35 WIB
(Reactive 0x05734c512F22cEeD44fC3881346b93E870419945, Vault
0xB46D752A4ff26Ee9BB43aa1523842C7E3Ae4645A, Token
0xb456b657288655e57210E65a1D296A30dd4c6249) and v1 (legacy library) 5 Dec
2026 ~09:01 WIB (Reactive 0x10F4BC99A4F766a789a49BFDAb6F32a8e979189E, Vault
0x88B3B8FD7DA91555A479Eac57007B5fc98d23860, Token
0x8ca23525D4079fd21D2c571c010884c5B4665394). v1 died on its first Cron100
tick (legacy system contract on the Omni fork); v2's Lasna side worked but
its callbacks never executed `pay()` — the 500k gas limit starved the vault
call. Do not use v1/v2 addresses as proof; v3 is the working deployment.

Verification (live, 5 Dec 2026 ~10:18–11:44 WIB):
- Lasna `ticksSeen` 0 → 9 across nine Cron100 ticks after wiring; `PaymentRequested` emitted per tick.
- Sepolia `Paid` tx #1: `0x9198af8fef29b53ea3090166460fac1652ba9d44a04d2826b8b08f80ae1c6059` (block 12273496) — `Paid(scheduleId 0, recipient 0x2F5b5D6Ce7d5EA9d919D68d3804E8E140A5f6A39, amount 100 PAYD, paymentsCount 1)`, topic `0x59e5c638e8e7ab669e805847b18203cf00e4ab4d0688c3da8e486aba4cc4fed2`.
- Nine `Paid` events in total (blocks 12273496–12273564, counts 1–9; last tx `0xa419235aa154e70089917ca28f87d56ae418dbc233ad94efe083ddcf5b2eb90b`, block 12273564). Recipient PAYD balance 0 → 900; vault PAYD 10,000 → 9,100. The loop then stopped on its own: the v3 reactive contract ran its 0.15 lREACT funding down to ~0.004 lREACT after 9 ticks (no top-up — 0.24 lREACT remains with the deployer if a demo rerun is ever needed).

## Demo video

Done: `demo/payday-demo.mp4` — 71.5 seconds, 1920×1080, 30 fps, H.264 +
AAC. Built with `demo/build_demo.py` (per-frame PIL animation; no camera
or screen capture). Content: the problem (bot/keeper/cron job) → the
architecture (Cron100 tick → react() → callback → PaydayVault.pay() →
100 PAYD) → the on-chain setup (schedule #0, 100 PAYD/period, vault
10,000 PAYD, all three contract addresses) → the live proof (ticksSeen 9,
recipient 900 PAYD, vault 9,100 PAYD, 9 Paid events, first Paid tx
`0x9198af8f…c6059` block 12273496 and latest Paid tx `0xa419235a…b90b`
block 12273564) → close. Narration text is shown as on-slide captions;
the audio track is silent — the planned cloned-voice narration (F5-TTS)
could not be rendered on this VM (one sentence took 13 min 23 s on CPU,
and writing the clip then hit the VM's disk-quota wall), so the video
ships captioned instead of narrated. The narration script is
`demo/narrate.py` and the builder re-uses it automatically if the clips
exist (`demo/audio/s01..s06.wav`), so a voiced rebuild is a single
`python3 demo/build_demo.py` run on a machine with room to write.
For the DoraHacks form the video needs a hosted link (e.g. unlisted
YouTube) — the file itself is in the repo at `demo/payday-demo.mp4`.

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
