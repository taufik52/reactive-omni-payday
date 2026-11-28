# Research notes — Reactive Network (verified 28 Nov 2026)

Sources: https://dev.reactive.network (reactive-contracts, callback-contracts,
origins-and-destinations, reactive-mainnet, legacy/subscriptions,
legacy/events-&-callbacks) + buildathon pages on DoraHacks.

## Networks (verified live via eth_chainId)

| Network | Chain ID | RPC | Explorer |
|---|---|---|---|
| Reactive Lasna (testnet) | 5318007 (`0x512577`) | https://lasna-rpc.rnk.dev/ | https://lasna.reactscan.net/ |
| Reactive Mainnet | 1597 | https://mainnet-rpc.rnk.dev/ | https://reactscan.net/ |
| Ethereum Sepolia | 11155111 (`0xaa36a7`) | https://ethereum-sepolia-rpc.publicnode.com | https://sepolia.etherscan.io/ |
| Base Sepolia | 84532 (`0x14a34`) | https://sepolia.base.org | https://sepolia.basescan.org/ |
| Unichain Sepolia | 1301 (`0x515`) | https://sepolia.unichain.org | https://sepolia.uniscan.xyz/ |

System contract (Lasna + Mainnet): `0x8888888888888888888888888888888888888888`.

## Callback proxies (docs: origins-and-destinations)

| Destination | Proxy |
|---|---|
| Ethereum Sepolia | `0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4` |
| Base Sepolia | `0x476F44b11F5C942c58f4c8E3d0300E5710743585` |
| Unichain Sepolia | `0x775c9B990ADe401060B78D0e98684eEf8d2466C1` |
| Reactive Lasna | `0x8888888888888888888888888888888888888888` |

Lasna can deliver callbacks to Sepolia, Base Sepolia, Unichain Sepolia and
Lasna itself. Mainnets and testnets must not be mixed.

## Reactive contract pattern (current docs)

- Inherit `AbstractReactive`; it supplies `SYSTEM`, `REACTIVE_IGNORE`,
  `onlySystem`, and brings `AbstractPayer` (funding / debt).
- Implement `react(LogRecord memory log_) external onlySystem`. `onlySystem`
  checks `msg.sender == SYSTEM` (`0x8888…`).
- Subscribe in the constructor:
  `SYSTEM.subscribe(chainId, contract, topic0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE)`.
- At least one subscription criterion must be specific; no ranges, only equality.
- Never revert as a filter inside `react()` — the network bills for reverted
  `react()` calls too.
- Request callbacks with `SYSTEM.requestCallbackV_1_0(CallbackConfiguration_V_1_0({
  chainId, recipient, gasLimit, payload }))`. The network overwrites the first
  160 bits of the payload with the requesting reactive contract's address, so
  the payload's first argument MUST be an `address` placeholder (`address(0)`).
- Callbacks are billed to the **recipient** in the destination chain's native
  token. A contract in debt receives nothing. Failed callbacks still cost.
- Deployment order: deploy reactive → deploy callback (needs reactive address
  + proxy address) → set recipient on reactive via owner setter → fund both.

## Callback contract pattern (current docs)

- Inherit `AbstractCallback(callbackProxy_, callbackSender_)`.
- Guard callback methods with BOTH `onlyServiceProvider` (caller is the
  proxy) and `onlyCallbackSender(reactive_)` (injected address is the
  authorized reactive contract).
- A contract cannot be both reactive and callback (single `_SERVICE_PROVIDER`).

## CRON events (docs: reactive-contracts, "Subscribing To CRON Events")

The legacy system contract `0x0000000000000000000000000000000000fffFfF`
emits `Cron` events at fixed block intervals — scheduled execution with no
polling and no external automation.

| Event | Interval | ~Time | Topic 0 |
|---|---|---|---|
| Cron1 | every block | ~1 s | `0xf02d6ea5c22a71cffe930a4523fcb4f129be6c804db50e4202fb4e0b07ccb514` |
| Cron10 | every 10 blocks | ~10 s | `0x04463f7c1651e6b9774d7f85c85bb94654e3c46ca79b0c16fb16d4183307b687` |
| Cron100 | every 100 blocks | ~2 min | `0xb49937fb8970e19fd46d48f7e3fb00d659deac0347f79cd7cb542f0fc1503c70` |
| Cron1000 | every 1000 blocks | ~17 min | `0xe20b31294d84c3661ddc8f423abb9c70310d0cf172aa2714ead78029b325e3f4` |
| Cron10000 | every 10000 blocks | ~3 h | `0xd214e1d84db704ed42d37f538ea9bf71e44ba28bc1cc088b2f5deca654677a56` |

Subscribe with `block.chainid` as the chain id and the legacy address as the
contract. Cron subscriptions bill on every tick whether or not `react()` does
anything — pick the longest interval that fits and provide a way to switch off.

## Funding / faucets

- lREACT (Lasna gas): send Sepolia ETH to
  `0x9b9BB25f1A81078C544C829c5EB7822d747Cf434` — 1 ETH → 100 lREACT, max 5 ETH
  per tx. Also callable as `request(address)` with value. (Base Sepolia
  equivalent: `0x2afaFD298b23b62760711756088F75B7409f5967`.)
- Sepolia ETH (no account, no mainnet balance): pk910 PoW faucet
  (https://sepolia-faucet.pk910.de) — browser mining, payout scales with time.
  QuickNode faucet (https://faucet.quicknode.com/ethereum/sepolia) — one drip
  per 12 h, address-only form. Alchemy faucet — 0.1 ETH/24 h but requires
  ≥0.001 mainnet ETH + mainnet activity on the address (fresh wallets fail).
- FUNDING STATUS 28 Nov 2026: deployer `0x2F5b…f6A39` holds 0 Sepolia ETH and
  0 lREACT. NO scriptable faucet works from this VM (verified): pk910 is a
  WebSocket + JS client (VM egress proxy timed out on WS; minified client
  needs reverse-engineering); QuickNode is a browser form (no API in the
  page); sepoliafaucet.io is RETIRED; faucet.sepolia.dev returns empty
  replies; faucet.trade requires reCAPTCHA; Chainlink/Google faucets need
  account login. lREACT has NO direct faucet — the only source is Sepolia /
  Base Sepolia ETH sent to the faucet contracts. **Funding must come from a
  live browser: QuickNode drip and/or pk910 PoW mining tab for
  `0x2F5b5D6Ce7d5EA9d919D68d3804E8E140A5f6A39`.** Needed: ~0.02 Sepolia ETH
  total (0.01 → 1 lREACT for Lasna deploy + reactive funding; ~0.005 vault
  callback gas; ~0.005 Sepolia deploy gas).
- Base Sepolia ETH (no login): thirdweb faucet, up to 0.01 ETH/day.
- Destination used by this project: **Ethereum Sepolia**, so only Sepolia ETH
  is needed (for lREACT + vault funding + callback gas).

## Library

- `forge install Reactive-Network/reactive-lib` → tag v0.2.0.
- Import paths used by this repo (v0.2.0 layout, confirmed by directory listing):
  `reactive-lib/abstract-base/AbstractReactive.sol`,
  `reactive-lib/abstract-base/AbstractCallback.sol`,
  `reactive-lib/interfaces/ISystemContract.sol`,
  `reactive-lib/interfaces/IReactive.sol`,
  `reactive-lib/interfaces/IPayable.sol`.
- NOTE: the current docs show `@reactive/src/base/...` import paths, which do
  NOT match the v0.2.0 directory layout (`src/abstract-base/...`). The API
  surface (subscribe / requestCallbackV_1_0 / LogRecord fields / modifiers)
  is taken from the docs; `forge build` will confirm whether v0.2.0 matches.

## CORRECTION (28 Nov 2026 — verified by reading lib source + `forge build`)

The docs' "current API" does **NOT** match published reactive-lib v0.2.0
(latest tag; repo HEAD Dec 2024). The code was rewritten to the actual v0.2.0
API; `forge build` is clean and `forge test` is 13/13 green. Differences:

- `SYSTEM` / `onlySystem` / `requestCallbackV_1_0` /
  `CallbackConfiguration_V_1_0` do NOT exist in v0.2.0.
- Subscriptions: `service.subscribe(...)` on `AbstractReactive.service`
  (legacy system contract `0x0000…fffFfF`).
- Callbacks: emit the `Callback(chainId, contract, gasLimit, payload)` event
  declared in `IReactive` — the network executes it on the destination chain.
  Confirmed live on Lasna by a third-party project (DobProtocol docs:
  "the contract emits `Callback(...)`, which the Reactive Callback Proxy
  delivers as a call").
- `LogRecord` fields: `chain_id`, `_contract`, `topic_0..3`, `data`,
  `block_number`, `op_code`, `block_hash`, `tx_hash`, `log_index`.
- `react()` is authenticated by `msg.sender == address(service)` (the legacy
  system contract).
- `AbstractCallback` (v0.2.0) takes ONE constructor arg and records
  `msg.sender` as the authorized RVM id — unusable for our pattern, so
  `PaydayVault` inherits `AbstractPayer` directly and implements
  `onlyServiceProvider` / `onlyCallbackSender` itself. Debt settlement uses
  the inherited `coverDebt()` / `pay(uint256)` with the proxy as `vendor`.
- Test fix: this Foundry version reverts high-level calls to code-less
  addresses, so the test mocks `subscribe`/`unsubscribe` on the legacy
  system address with `vm.mockCall` (on Lasna the real contract answers).
- Test fix 2: `PaydayVault.pay()` now emits `Paid` before the token transfer
  (checks-effects-interactions; silences the reentrancy-events lint).

## Hackathon facts (DoraHacks, verified 28 Nov 09:43 WIB)

- Reactive Omni Buildathon, Reactive Network, virtual.
- Prize pool $5,500 paid in REACT (Details vs Tracks pages disagree on the
  per-track split — do not rely on one version).
- Deadline: 6 Dec 2026 03:00 WIB per timeline (banner says 5 Dec). Target:
  done by 5 Dec noon WIB.
- Tracks: (1) Every Second Counts, (2) Set It and Forget It, (3) Reactive
  Meets AI. This project enters **(2) Set It and Forget It**.
- Submission requires: RSC code + track + deployment details + demo video +
  public repo link. Judging (equal weight): Execution, Integration,
  Usefulness, Craft. No KYC / region restriction found.
