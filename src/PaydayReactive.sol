// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {ISystemContract} from "@reactive/src/interfaces/ISystemContract.sol";
import {AbstractReactive} from "@reactive/src/base/AbstractReactive.sol";

/// @title PaydayReactive
/// @notice Reactive contract on Reactive Lasna that turns the network's own CRON
///         ticks into recurring payments — no keeper, no bot, no polling.
/// @dev Built against reactive-lib-omni (the Omni-fork library). Lasna migrated
///      to the Omni fork on 2026-10-07: subscriptions and react() calls now go
///      through the Omni system contract at
///      0x8888888888888888888888888888888888888888 (inherited as `SYSTEM` from
///      AbstractReactive), NOT the legacy 0x000...fffFfF. The legacy address is
///      still the *event source* for Cron ticks (it emits them), so it stays as
///      the `contract` criterion in SYSTEM.subscribe().
///      - `react()` is guarded by `onlySystem` (msg.sender == SYSTEM).
///      - Callbacks are requested via SYSTEM.requestCallbackV_1_0(), not the
///        deprecated `Callback` event.
///      - `LogRecord` fields use the Omni names (`chainId`, `topic0`,
///        `blockNumber`, ...).
///      - Debt settlement uses the inherited internal `_coverDebt()`.
///      A v1 built on reactive-lib v0.2.0 (legacy) was deployed 2026-12-05 and
///      DIED on its first tick: react() reverted (wrong system contract), the
///      subscription went INACTIVE and the contract was blacklisted. Do NOT
///      go back to the legacy library on Lasna.
///
///      Flow:
///        Cron100 tick (Lasna) ──▶ react() ──▶ requestCallbackV_1_0 ──▶
///        Callback Proxy (Sepolia) ──▶ PaydayVault.pay() ──▶ tokens to recipient
///
///      Funding: the reactive contract pays for its own execution in lREACT
///      (fund at deploy or top up later). The vault pays for callback execution in
///      Sepolia ETH. A contract in debt receives nothing, so keep both funded.
///
///      Deployment order: deploy this contract first, then the vault
///      (which needs this address as its callback sender), then set the vault as
///      the target here via setTarget().
contract PaydayReactive is AbstractReactive {
    /// @notice Legacy system contract that emits Cron events (docs: reactive-contracts).
    address internal constant LEGACY_SYSTEM_ADDR = 0x0000000000000000000000000000000000fffFfF;
    /// @notice Cron100: every 100 blocks, ~2 minutes. Topic 0 (docs: reactive-contracts).
    uint256 internal constant CRON100_TOPIC_0 = 0xb49937fb8970e19fd46d48f7e3fb00d659deac0347f79cd7cb542f0fc1503c70;

    /// @notice Gas limit requested for the destination-chain callback.
    /// @dev v3 (2026-12-05): raised from 500_000 to 1_000_000. At 500k the
    ///      Sepolia relayer submitted the destination tx with gas = 500k, the
    ///      callback proxy could only forward ~58k gas to vault.pay(), and the
    ///      token transfer ran out of gas (pay() reverted, CallbackFailure).
    ///      Replaying the exact callback calldata with a 1M gas limit
    ///      succeeds end-to-end (Paid + 100 PAYD transferred); a third-party
    ///      callback with a 1M-gas tx also executed fine on-chain.
    uint64 private constant CALLBACK_GAS_LIMIT = 1_000_000;

    address public owner;
    uint256 public destinationChainId;
    address public vault;

    struct RegisteredSchedule {
        uint256 ticksPerPeriod; // Cron100 ticks between payments (1 = every ~2 min)
        uint256 ticksElapsed;
        bool active;
    }

    mapping(uint256 => RegisteredSchedule) public registeredSchedules;
    uint256[] public scheduleIds;
    uint256 public ticksSeen;

    event TargetSet(uint256 indexed chainId, address indexed vault);
    event ScheduleRegistered(uint256 indexed scheduleId, uint256 ticksPerPeriod);
    event ScheduleUnregistered(uint256 indexed scheduleId);
    event PaymentRequested(uint256 indexed scheduleId, uint256 blockNumber);

    modifier onlyOwner() {
        require(msg.sender == owner, "PaydayReactive: not owner");
        _;
    }

    /// @notice Deploys funded (payable) and subscribes to Cron100 on this chain.
    constructor() payable {
        owner = msg.sender;
        SYSTEM.subscribe(
            block.chainid, LEGACY_SYSTEM_ADDR, CRON100_TOPIC_0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE
        );
    }

    /// @notice Point this contract at the deployed PaydayVault (owner-only).
    /// @dev Must be called after the vault is deployed; the vault was constructed
    ///      with this contract's address, so the two sides authenticate each other.
    function setTarget(uint256 chainId_, address vault_) external onlyOwner {
        require(vault_ != address(0), "PaydayReactive: vault zero");
        destinationChainId = chainId_;
        vault = vault_;
        emit TargetSet(chainId_, vault_);
    }

    /// @notice Register a vault schedule id so ticks start counting for it.
    /// @param scheduleId_ Id returned by PaydayVault.createSchedule().
    /// @param ticksPerPeriod_ Cron100 ticks between payments. 1 = every ~2 min
    ///        (demo), 720 = ~daily, 21600 = ~monthly (30 days x 24h x 30 ticks/h).
    function registerSchedule(uint256 scheduleId_, uint256 ticksPerPeriod_) external onlyOwner {
        require(ticksPerPeriod_ > 0, "PaydayReactive: ticksPerPeriod must be > 0");
        require(!registeredSchedules[scheduleId_].active, "PaydayReactive: already registered");
        registeredSchedules[scheduleId_] =
            RegisteredSchedule({ticksPerPeriod: ticksPerPeriod_, ticksElapsed: 0, active: true});
        scheduleIds.push(scheduleId_);
        emit ScheduleRegistered(scheduleId_, ticksPerPeriod_);
    }

    /// @notice Stop counting / requesting callbacks for a schedule (owner-only).
    function unregisterSchedule(uint256 scheduleId_) external onlyOwner {
        require(registeredSchedules[scheduleId_].active, "PaydayReactive: not registered");
        registeredSchedules[scheduleId_].active = false;
        emit ScheduleUnregistered(scheduleId_);
    }

    /// @notice Pause all automation by dropping the Cron100 subscription (owner-only).
    function pause() external onlyOwner {
        SYSTEM.unsubscribe(
            block.chainid, LEGACY_SYSTEM_ADDR, CRON100_TOPIC_0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE
        );
    }

    /// @notice Resume automation by re-subscribing to Cron100 (owner-only).
    /// @dev Cover any outstanding debt first: a contract in debt receives nothing.
    function resume() external onlyOwner {
        _coverDebt();
        SYSTEM.subscribe(
            block.chainid, LEGACY_SYSTEM_ADDR, CRON100_TOPIC_0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE
        );
    }

    /// @inheritdoc IReactive
    function react(LogRecord calldata log_) external onlySystem {
        // Ignore everything that is not our Cron100 tick. Never revert as a
        // filter: the network bills for reverted react() calls too.
        if (log_.topic0 != CRON100_TOPIC_0) return;
        if (vault == address(0) || destinationChainId == 0) return;

        ticksSeen += 1;

        for (uint256 i = 0; i < scheduleIds.length; i++) {
            uint256 id = scheduleIds[i];
            RegisteredSchedule storage s = registeredSchedules[id];
            if (!s.active) continue;
            s.ticksElapsed += 1;
            if (s.ticksElapsed >= s.ticksPerPeriod) {
                s.ticksElapsed = 0;
                // Emit our own event first so observers (and tests) see the
                // payment intent before the callback request that follows it.
                emit PaymentRequested(id, log_.blockNumber);
                _requestPayment(id);
            }
        }
    }

    /// @notice Ask the network to call PaydayVault.pay() on the destination chain.
    /// @dev Omni pattern: SYSTEM.requestCallbackV_1_0(). The first payload
    ///      argument MUST be an address placeholder: the network overwrites its
    ///      first 160 bits with this contract's address, which is how the vault
    ///      authenticates the callback.
    function _requestPayment(uint256 scheduleId_) internal {
        bytes memory payload = abi.encodeWithSignature("pay(address,uint256)", address(0), scheduleId_);
        SYSTEM.requestCallbackV_1_0(
            ISystemContract.CallbackConfiguration_V_1_0({
                chainId: destinationChainId,
                recipient: vault,
                gasLimit: CALLBACK_GAS_LIMIT,
                payload: payload
            })
        );
    }
}
