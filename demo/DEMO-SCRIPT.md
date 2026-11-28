# Demo video script — Payday (60–90 seconds)

Goal: prove the loop works end-to-end on testnet, on camera, with no cuts
that hide waiting. Total runtime target: 60–90 seconds + 30 s architecture
walkthrough (can be a second video or the tail of the same one).

## Assets needed before recording

- [ ] Contracts deployed (Lasna + Sepolia), schedule #0 registered with
      `TICKS_PER_PERIOD=1`, vault funded with 10,000 PAYD.
- [ ] At least TWO `Paid` events already visible on the Sepolia explorer
      (proof the loop ran before recording; the video then shows a third one live).
- [ ] Explorer tabs open: Lasna `PaydayReactive`, Sepolia `PaydayVault`,
      Sepolia `PaydayToken` (recipient balance).
- [ ] Terminal ready with `cast` commands (see below).
- [ ] Screen recorder (any), 1080p, microphone for narration.

## Shot list

### 0:00–0:10 — The problem (face to camera or title card)
Narration: "Paying someone every month on-chain still needs a bot, a keeper,
or a cron job. Payday removes all three — fund once, and Reactive Network
pays on schedule, forever."

### 0:10–0:25 — Architecture (single diagram, 15 s)
Show the diagram (also in README):
`Cron100 tick (Lasna) → react() → callback → PaydayVault.pay() (Sepolia) → PAYD to recipient`.
Narration: "A reactive contract on Lasna listens to the network's own Cron
ticks. When a payment is due, it asks for a callback to a vault on Sepolia,
which pays out. No off-chain code anywhere."

### 0:25–0:45 — Show the setup on-chain (explorer, no cuts)
- Lasna explorer: `PaydayReactive` contract, `PaymentRequested` events.
- Sepolia explorer: `PaydayVault`, schedule #0 (recipient, 100 PAYD per
  period), vault balance 10,000 PAYD.
- Narration: "Schedule zero: one hundred PAYD to this address, every Cron
  tick — about every two minutes on testnet."

### 0:45–1:20 — The live payment (the proof — wait on camera)
- Terminal: `cast call` the recipient's PAYD balance (show: e.g. 200 PAYD
  from two earlier payments).
- Wait on camera for the next Cron100 tick (~2 min — speed up this segment
  4× in editing WITH an on-screen timer so the wait stays honest).
- Terminal again: recipient balance is now 300 PAYD. Cut to the Sepolia
  explorer: a new `Paid` event with the transaction hash on screen.
- Narration: "No one sent that transaction. A Cron event fired on Lasna,
  the reactive contract asked for a callback, and the vault paid — by itself."

### 1:20–1:30 — Close (face to camera or title card)
Narration: "Payday — set it and forget it. Built on Reactive Network.
Repo and deployment links in the submission."

## Commands for the recording

```bash
# Recipient PAYD balance (Sepolia)
cast call $TOKEN "balanceOf(address)" $RECIPIENT --rpc-url $SEPOLIA_RPC_URL
# Latest Paid events (Sepolia vault)
cast logs --from-block <start> --to-block latest --address $VAULT \
  "Paid(uint256,address,uint256,uint256)" --rpc-url $SEPOLIA_RPC_URL
# Latest PaymentRequested events (Lasna reactive)
cast logs --from-block <start> --to-block latest --address $REACTIVE \
  "PaymentRequested(uint256,uint256)" --rpc-url $LASNA_RPC_URL
```

## Editing notes

- Keep the waiting segment honest: if sped up, show a visible timer and
  the text "sped up 4× — one Cron100 tick ≈ 2 min".
- Burn the two transaction hashes (Lasna `PaymentRequested` + Sepolia
  `Paid`) into the final frame and into the video description.
- No background music that drowns the narration; captions on.
